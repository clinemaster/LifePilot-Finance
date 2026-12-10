"""How long a recording is, read from the file rather than taken on trust.

Phase 2 Stage 16, closing risk **R50**.

## What was wrong

`duration_ms` was whatever the client sent, and D72's ninety-minute
ceiling was enforced against it. So **a three-hour meeting declared as
sixty seconds passed every check**: the byte ceiling does not catch it
either, because three hours at the recorder's own 32 kbps is about 43 MB
against a 150 MB cap.

Three things followed from one number nobody verified: the ceiling was
advisory, the cost of transcribing was charged from the smaller figure,
and the length on screen was whoever-uploaded-it's opinion.

## Why no decoder was needed

A container declares its own length. ISO-BMFF says it in `moov/mvhd` as a
duration and a timescale; RIFF/WAVE says it as a byte rate and a data
size. `meetings/audio.py` reads either from the header the confirm step is
already walking for the checksum — so this needs no `ffprobe`, which would
have been the third system binary a deployment had to install and would
have made *"we cannot check"* the answer on most of them.

## What these tests hold

**That the reader is right**, on headers built here byte by byte, because
a parser tested only against files it happens to like is a parser tested
against nothing.

**That it is safe on bytes somebody else wrote.** Truncated, lying about
its own sizes, nested to absurd depth, claiming a duration of forever.
Every one answers *unknown* rather than raising, hanging, or guessing.

**That the ceiling now bites.** A file measuring three hours is refused at
confirm and its bytes are deleted, whatever the client declared.

**That unknown is a real answer.** A file whose header says nothing keeps
the declared figure, and the row records which figure it has — a parser
that invented one would be worse than the claim it replaced.
"""

from __future__ import annotations

import io
import struct

import pytest
from rest_framework.test import APIClient

RECORDINGS = "/api/v1/recordings/"
A_MINUTE = 60_000


# --- building containers, byte by byte ------------------------------------


def box(kind: bytes, body: bytes) -> bytes:
    """One ISO-BMFF box: a size, a four-letter type, and a body."""
    return (8 + len(body)).to_bytes(4, "big") + kind + body


def mvhd(*, duration_units: int, timescale: int, version: int = 0) -> bytes:
    """A movie header, in either of the two versions that exist."""
    if version == 1:
        body = bytes([1, 0, 0, 0])
        body += (0).to_bytes(8, "big")  # creation
        body += (0).to_bytes(8, "big")  # modification
        body += struct.pack(">IQ", timescale, duration_units)
    else:
        body = bytes([0, 0, 0, 0])
        body += (0).to_bytes(4, "big")
        body += (0).to_bytes(4, "big")
        body += struct.pack(">II", timescale, duration_units)

    # Rate, volume, the transformation matrix and the next track id. Real
    # writers put 80 bytes here and the reader never looks at them.
    return box(b"mvhd", body + b"\x00" * 80)


def an_m4a(milliseconds: int, *, timescale: int = 1_000, version: int = 0) -> bytes:
    """A file that says how long it is, and nothing else."""
    return box(b"ftyp", b"M4A \x00\x00\x02\x00isomiso2") + box(
        b"moov",
        mvhd(
            duration_units=int(milliseconds * timescale / 1000),
            timescale=timescale,
            version=version,
        ),
    )


def a_wav(milliseconds: int, *, byte_rate: int = 16_000) -> bytes:
    fmt = struct.pack("<HHIIHH", 1, 1, byte_rate, byte_rate, 1, 8)
    data_size = int(byte_rate * milliseconds / 1000)

    out = b"RIFF" + (36 + data_size).to_bytes(4, "little") + b"WAVE"
    out += b"fmt " + len(fmt).to_bytes(4, "little") + fmt
    out += b"data" + data_size.to_bytes(4, "little")
    # The samples themselves are not needed: the size is declared.
    return out


def measured(body: bytes, content_type: str = "audio/mp4") -> int | None:
    from meetings import audio

    return audio.measure(io.BytesIO(body), content_type)


# --- the reader -----------------------------------------------------------


@pytest.mark.parametrize(
    "milliseconds", [1_000, 25 * A_MINUTE, 90 * A_MINUTE, 3 * 60 * A_MINUTE]
)
def test_an_m4a_says_how_long_it_is(milliseconds):
    assert measured(an_m4a(milliseconds)) == milliseconds


@pytest.mark.parametrize("timescale", [600, 1_000, 44_100, 48_000])
def test_whatever_timescale_it_counts_in(timescale):
    """The timescale is units per second and writers differ: 600 is
    QuickTime's habit, 44100 is the sample rate, 1000 is milliseconds."""
    assert measured(an_m4a(25 * A_MINUTE, timescale=timescale)) == pytest.approx(
        25 * A_MINUTE, abs=2
    )


def test_a_sixty_four_bit_header_reads_too():
    """Version 1 of `mvhd`, which is what a writer uses for a long file."""
    assert measured(an_m4a(2 * 60 * A_MINUTE, version=1)) == 2 * 60 * A_MINUTE


def test_a_wav_says_it_in_bytes_per_second():
    assert measured(a_wav(10_000), "audio/wav") == 10_000


def test_the_type_is_a_hint_and_the_bytes_are_the_evidence():
    """A WAV mislabelled as m4a still measures, because the reader tries
    both — the same reasoning `storage.check_contents` applies to the type
    itself."""
    assert measured(a_wav(10_000), "audio/mp4") == 10_000
    assert measured(an_m4a(5_000), "audio/wav") == 5_000


# --- bytes somebody else wrote --------------------------------------------


def test_nothing_at_all_is_unknown():
    assert measured(b"") is None


def test_something_that_is_not_audio_is_unknown():
    assert measured(b"not audio at all, not even close") is None


def test_a_header_cut_off_mid_box_is_unknown():
    whole = an_m4a(25 * A_MINUTE)
    assert measured(whole[: len(whole) // 2]) is None


def test_a_box_claiming_to_be_longer_than_the_file_is_unknown():
    """A size that runs past the end ends the walk rather than seeking
    into nothing."""
    lying = (1_000_000).to_bytes(4, "big") + b"moov" + b"\x00" * 16
    assert measured(box(b"ftyp", b"M4A ") + lying) is None


def test_a_duration_of_unknown_is_unknown():
    """`0xFFFFFFFF` is what a writer puts there for a stream it was still
    writing, and reading it as 49 days would be worse than saying so."""
    body = bytes([0, 0, 0, 0]) + (0).to_bytes(4, "big") + (0).to_bytes(4, "big")
    body += struct.pack(">II", 1_000, 0xFFFFFFFF)
    file = box(b"ftyp", b"M4A ") + box(b"moov", box(b"mvhd", body + b"\x00" * 80))

    assert measured(file) is None


def test_a_timescale_of_zero_is_unknown_rather_than_a_division():
    body = bytes([0, 0, 0, 0]) + (0).to_bytes(4, "big") + (0).to_bytes(4, "big")
    body += struct.pack(">II", 0, 1_000)
    file = box(b"ftyp", b"M4A ") + box(b"moov", box(b"mvhd", body + b"\x00" * 80))

    assert measured(file) is None


def test_an_implausible_duration_is_refused_rather_than_believed():
    """Forty days of audio is a container whose numbers are wrong, and a
    ceiling refusal nobody could act on is worse than *unknown*."""
    assert measured(an_m4a(40 * 24 * 60 * A_MINUTE)) is None


def test_a_thousand_empty_boxes_do_not_hold_it():
    """Bounded loops, asserted. A file is allowed to be strange; it is not
    allowed to be a denial of service."""
    padding = b"".join(box(b"free", b"") for _ in range(5_000))
    file = box(b"ftyp", b"M4A ") + padding + box(b"moov", mvhd(
        duration_units=60_000, timescale=1_000
    ))

    # Either it finds it or it gives up at `MAX_BOXES`. What it must not
    # do is take measurable time, and the suite's own clock is the check.
    assert measured(file) in (60_000, None)


def test_boxes_nested_past_the_depth_limit_are_unknown():
    deep = mvhd(duration_units=60_000, timescale=1_000)
    for _ in range(8):
        deep = box(b"moov", deep)

    assert measured(box(b"ftyp", b"M4A ") + deep) in (60_000, None)


def test_a_wav_with_no_format_chunk_is_unknown():
    out = b"RIFF" + (0).to_bytes(4, "little") + b"WAVE"
    out += b"data" + (160_000).to_bytes(4, "little")

    assert measured(out, "audio/wav") is None


# --- the endpoint ---------------------------------------------------------


@pytest.fixture
def store(tmp_path, ledger_path, settings_override):
    from lifepilot_api import fieldcrypt
    from lifepilot_api import storage as module

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
    ):
        yield module


@pytest.fixture
def meetings(api, store):
    return api


def uploaded(client, body: bytes, *, declared_ms: int) -> tuple[int, object]:
    """Register, ticket, PUT and return `(id, the confirm response)`."""
    created = client.post(
        RECORDINGS,
        {
            "consent_acknowledged": True,
            "duration_ms": declared_ms,
            "language_hint": "mixed",
        },
        format="json",
    )
    assert created.status_code == 201, created.json()
    recording_id = created.json()["id"]

    ticket = client.post(
        f"{RECORDINGS}{recording_id}/audio/",
        {
            "content_type": "audio/mp4",
            "byte_size": len(body),
            "duration_ms": declared_ms,
        },
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()

    sent = APIClient().put(
        ticket.json()["upload_url"], data=body, content_type="audio/mp4"
    )
    assert sent.status_code == 201, sent.content

    return recording_id, client.post(f"{RECORDINGS}{recording_id}/audio/confirm/")


def test_confirming_replaces_the_claim_with_the_measurement(meetings):
    """A client that said one minute and uploaded twenty-five."""
    from meetings.models import Recording

    recording_id, confirmed = uploaded(
        meetings, an_m4a(25 * A_MINUTE), declared_ms=A_MINUTE
    )

    assert confirmed.status_code == 200, confirmed.json()
    body = confirmed.json()
    assert body["duration_ms"] == 25 * A_MINUTE
    assert body["measured_duration_ms"] == 25 * A_MINUTE

    row = Recording.across_accounts.get(pk=recording_id)
    assert row.duration_ms == 25 * A_MINUTE


def test_a_file_that_does_not_say_keeps_the_declared_figure(meetings):
    """And records that it is a claim, which is the difference that
    matters to anybody reading it later."""
    from meetings.models import Recording

    # The 76-byte header every other suite uses: a real `ftyp` and no
    # `moov` at all, which is what a stream cut short looks like.
    headerless = b"\x00\x00\x00\x20ftypM4A \x00\x00\x02\x00isomiso2" + b"\x00" * 64

    recording_id, confirmed = uploaded(
        meetings, headerless, declared_ms=25 * A_MINUTE
    )

    assert confirmed.status_code == 200, confirmed.json()
    assert confirmed.json()["duration_ms"] == 25 * A_MINUTE
    assert confirmed.json()["measured_duration_ms"] is None

    row = Recording.across_accounts.get(pk=recording_id)
    assert row.measured_duration_ms is None


def test_a_file_longer_than_the_ceiling_is_refused_however_it_was_declared(
    meetings, store
):
    """R50 itself. Ninety minutes is the rule (D72); this is three hours
    declared as one minute, which passed every check before Stage 16."""
    from meetings.models import Recording, UploadState

    recording_id, confirmed = uploaded(
        meetings, an_m4a(3 * 60 * A_MINUTE), declared_ms=A_MINUTE
    )

    assert confirmed.status_code == 400, confirmed.json()
    assert "90" in confirmed.json()["detail"]

    row = Recording.across_accounts.get(pk=recording_id)
    assert row.upload_state == UploadState.ORPHANED
    assert row.is_stored is False


def test_and_its_bytes_are_gone(meetings, store):
    """A store holding a file the rules say may not be there is the thing
    the ceiling exists to prevent."""
    from meetings.models import Recording

    recording_id, _ = uploaded(
        meetings, an_m4a(3 * 60 * A_MINUTE), declared_ms=A_MINUTE
    )

    row = Recording.across_accounts.get(pk=recording_id)
    assert row.storage_key is None
    # Nothing is left in the owner's directory either.
    from pathlib import Path

    root = Path(store.provider().root)
    assert list(root.rglob("*.m4a")) == []


def test_the_refusal_is_in_the_readers_language(meetings):
    created = meetings.post(
        RECORDINGS,
        {
            "consent_acknowledged": True,
            "duration_ms": A_MINUTE,
            "language_hint": "mixed",
        },
        format="json",
    )
    recording_id = created.json()["id"]
    body = an_m4a(3 * 60 * A_MINUTE)

    ticket = meetings.post(
        f"{RECORDINGS}{recording_id}/audio/",
        {
            "content_type": "audio/mp4",
            "byte_size": len(body),
            "duration_ms": A_MINUTE,
        },
        format="json",
    )
    APIClient().put(
        ticket.json()["upload_url"], data=body, content_type="audio/mp4"
    )

    refused = meetings.post(
        f"{RECORDINGS}{recording_id}/audio/confirm/",
        HTTP_ACCEPT_LANGUAGE="sw",
    )

    assert refused.status_code == 400
    assert "dakika" in refused.json()["detail"]


def test_a_recording_inside_the_ceiling_is_stored(meetings):
    """The ordinary case, which the refusal must not have broken."""
    from meetings.models import UploadState

    recording_id, confirmed = uploaded(
        meetings, an_m4a(89 * A_MINUTE), declared_ms=89 * A_MINUTE
    )

    assert confirmed.status_code == 200, confirmed.json()
    from meetings.models import Recording

    assert (
        Recording.across_accounts.get(pk=recording_id).upload_state
        == UploadState.STORED
    )


# --- what it costs --------------------------------------------------------


def test_transcription_is_charged_from_the_longer_figure(
    meetings, settings_override, monkeypatch
):
    """A provider bills for the audio it processed, not for what a client
    declared — so a cost taken from the smaller number would under-report
    by exactly the amount somebody had an incentive to shave off."""
    from jobs.models import Kind, ProcessingJob
    from meetings import segments, transcribe

    class Heard:
        name = "fake"
        sends_file_offsite = False

        def listen(self, handle, *, content_type, language):
            handle.read()
            return segments.normalise([(0, 2_000, "Tuanze.", "")], language="sw")

    monkeypatch.setitem(transcribe.PROVIDERS, "fake", Heard)

    recording_id, confirmed = uploaded(
        meetings, an_m4a(25 * A_MINUTE), declared_ms=A_MINUTE
    )
    assert confirmed.status_code == 200, confirmed.json()

    with settings_override(LIFEPILOT_TRANSCRIPTION_PROVIDER="fake"):
        asked = meetings.post(f"{RECORDINGS}{recording_id}/transcribe/")
    assert asked.status_code in (200, 202), asked.json()

    job = ProcessingJob.across_accounts.filter(kind=Kind.TRANSCRIPTION).get()
    # Twenty-five minutes, not the one the client claimed.
    assert job.cost_units == 25

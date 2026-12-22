"""The Smart Meeting Recorder over HTTP: consent, audio, and transcription.

Phase 2 Stage 9. Three things are being protected here, and they are not
the same three as any earlier stage's.

**Consent.** The directive prohibits covert recording, and this stage's
gate is *no recording row exists without consent*. Most of the first
section is that one sentence pushed at from every direction a client could
push from.

**A ceiling that has to bite early.** *A 90-minute file is refused at
ticket time* — before 150 MB crosses a mobile connection, which is the
only moment refusing is cheap.

**A state a client can act on.** *Transcription state is visible and
recoverable.* Which means the difference between *wait*, *there is nothing
to wait for*, *it failed and retrying may work* and *it failed and
retrying will not* has to reach the client as four distinguishable
answers.

The rule modules are `tests/test_meetings.py` — no database, no Django. The
real `local` provider cannot run here (no Whisper binary on this machine or
on CI), so the provider is installed by the tests through the registry's
own map, exactly as `tests/test_jobs.py` installs a handler. That is not a
workaround: a provider registers itself this way, and it means the job, the
states and the endpoints are tested without waiting for a model.
"""

from __future__ import annotations

import inspect
import re
from datetime import datetime
from datetime import timezone as tz
from pathlib import Path

import pytest

from lifepilot import refusals

RECORDINGS = "/api/v1/recordings/"

#: Four bytes of ISO-BMFF with an audio brand, which is what
#: `storage.sniff` looks at. Enough to be accepted as `audio/mp4`: the
#: bytes are never decoded by anything in this install.
M4A = b"\x00\x00\x00\x18ftypM4A " + b"\x00" * 64

WAV = b"RIFF\x24\x00\x00\x00WAVEfmt " + b"\x00" * 64

A_MINUTE = 60_000


@pytest.fixture
def store(tmp_path, ledger_path, settings_override):
    from lifepilot_api import fieldcrypt
    from lifepilot_api import storage as module

    # A field key, because since Stage 15 a transcript is encrypted at
    # rest (risk R49) and a server without one refuses to keep it. The
    # wallet's suites have configured one since Stage 2 for the same
    # reason; this is Module C joining them.
    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
    ):
        yield module


@pytest.fixture
def meetings(api, store):
    """An authenticated client with a working store behind it."""
    return api


@pytest.fixture
def heard(monkeypatch, settings_override):
    """A transcription provider that answers without a model.

    Installed through `PROVIDERS`, which is how a provider registers
    itself — exactly as `tests/test_jobs.py` installs a handler. The
    returned dict is both the dial and the record: set `raises` to make it
    fail, read `asked_language` to see what it was told.

    The real `local` provider needs a Whisper binary, which is not on this
    machine or on CI, so what runs for real here is everything *around*
    the model: the job's idempotence, the states, the cost, and the four
    answers a client can get.
    """
    from meetings import segments, transcribe

    answers: dict = {}

    class Fake:
        name = "fake"
        sends_file_offsite = False

        def listen(self, handle, *, content_type, language):
            answers["asked_language"] = language
            answers["content_type"] = content_type
            # Read, so a test can tell the bytes were actually opened.
            answers["bytes_read"] = len(handle.read())
            if "raises" in answers:
                raise answers["raises"]
            return answers.get("transcribed") or segments.normalise(
                [
                    (0, 2_500, "Habari za asubuhi.", ""),
                    (2_500, 5_000, "Tuanze kikao.", ""),
                ],
                language="sw",
            )

    monkeypatch.setitem(transcribe.PROVIDERS, "fake", Fake)
    with settings_override(LIFEPILOT_TRANSCRIPTION_PROVIDER="fake"):
        yield answers


# --- helpers ---------------------------------------------------------------


def a_recording(client, **extra) -> int:
    body = {
        "title": "Board meeting",
        "consent_acknowledged": True,
        "duration_ms": A_MINUTE,
    }
    body.update(extra)
    created = client.post(RECORDINGS, body, format="json")
    assert created.status_code == 201, created.json()
    return created.json()["id"]


def with_audio(client, body=M4A, content_type="audio/mp4", duration_ms=A_MINUTE):
    """A recording with stored audio. Returns its id."""
    from rest_framework.test import APIClient

    recording_id = a_recording(client, duration_ms=duration_ms)

    ticket = client.post(
        f"{RECORDINGS}{recording_id}/audio/",
        {
            "content_type": content_type,
            "byte_size": len(body),
            "duration_ms": duration_ms,
        },
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()

    sent = APIClient().put(
        ticket.json()["upload_url"], data=body, content_type=content_type
    )
    assert sent.status_code == 201, sent.content

    confirmed = client.post(f"{RECORDINGS}{recording_id}/audio/confirm/")
    assert confirmed.status_code == 200, confirmed.json()
    return recording_id


def transcribed(client, recording_id: int) -> dict:
    """Ask for a transcription and return the response body."""
    asked = client.post(f"{RECORDINGS}{recording_id}/transcribe/")
    assert asked.status_code in (200, 202), asked.json()
    return asked.json()


# --- consent: the gate ----------------------------------------------------


class TestNoRecordingExistsWithoutConsent:
    """The stage's first gate, and the directive's own prohibition.

    Pushed at from every direction a client could push from, because the
    one thing that must not be possible is a row with no acknowledgement
    behind it.
    """

    def test_a_recording_with_an_acknowledgement_is_created(self, meetings):
        created = meetings.post(
            RECORDINGS,
            {"title": "Board meeting", "consent_acknowledged": True},
            format="json",
        )

        assert created.status_code == 201
        assert created.json()["consent_acknowledged_at"]

    def test_without_the_flag_it_is_refused(self, meetings):
        from meetings.models import Recording

        refused = meetings.post(RECORDINGS, {"title": "Quiet one"}, format="json")

        assert refused.status_code == 400
        assert "consent_acknowledged" in refused.json()
        assert Recording.across_accounts.count() == 0

    @pytest.mark.parametrize("said", [False, "false", "no", 0, 1, "1", "yes", None])
    def test_and_nothing_that_is_not_yes_counts(self, meetings, said):
        """`1` is in this list on purpose: `1 == True` in Python, and the
        first version of `consent.given` read it as consent."""
        from meetings.models import Recording

        refused = meetings.post(
            RECORDINGS,
            {"title": "Quiet one", "consent_acknowledged": said},
            format="json",
        )

        assert refused.status_code == 400, refused.json()
        assert Recording.across_accounts.count() == 0

    def test_the_refusal_is_a_sentence_about_telling_people(self, meetings):
        """Not a field-is-required message. The person reading it is about
        to record other people, and the sentence has to say why."""
        refused = meetings.post(RECORDINGS, {}, format="json")

        said = str(refused.json()["consent_acknowledged"])
        assert "recorded" in said.lower()

    def test_and_in_Kiswahili_for_a_client_that_asked_in_Kiswahili(
        self, meetings
    ):
        """R42's lesson applied from the start: DRF's own field refusals
        are *raised* here rather than returned, so the exception handler
        words them from the catalogue."""
        refused = meetings.post(
            RECORDINGS, {}, format="json", HTTP_ACCEPT_LANGUAGE="sw"
        )

        said = str(refused.json()["consent_acknowledged"])
        assert "unarekodiwa" in said
        assert "recorded" not in said.lower()

    def test_consent_is_refused_before_anything_else_is(self, meetings):
        """A recording that was going to be refused for want of consent
        must not be refused for something else first — the client would fix
        the other thing and try again."""
        refused = meetings.post(
            RECORDINGS,
            # Two problems: no consent, and a language that is not one.
            {"language_hint": "klingon"},
            format="json",
        )

        assert refused.status_code == 400
        assert "consent_acknowledged" in refused.json()
        assert "language_hint" not in refused.json()

    def test_the_column_cannot_hold_nothing(self):
        """A schema constraint outlives a UI intention.

        The view's check is a sentence somebody can read; this is the
        thing that makes the sentence impossible to route around.
        """
        from meetings.models import Recording

        column = Recording._meta.get_field("consent_acknowledged_at")

        assert column.null is False
        assert column.has_default() is False

    def test_the_server_stamps_the_time_not_the_client(self, meetings):
        """A client-supplied one would let a recording claim consent was
        given last March, and evidence written by the party being
        evidenced is not evidence."""
        from datetime import timezone as tz

        from django.utils import timezone

        before = timezone.now()
        created = meetings.post(
            RECORDINGS,
            {
                "consent_acknowledged": True,
                # Ignored. There is no parameter for this.
                "consent_acknowledged_at": "2020-01-01T00:00:00Z",
            },
            format="json",
        )
        after = timezone.now()

        stamped = created.json()["consent_acknowledged_at"]
        from datetime import datetime

        settled = datetime.fromisoformat(stamped)
        if settled.tzinfo is None:
            settled = settled.replace(tzinfo=tz.utc)
        assert before.replace(microsecond=0) <= settled <= after

    def test_renaming_does_not_re_ask_and_cannot_rewrite_the_stamp(
        self, meetings
    ):
        """A recording that exists was consented to once. Asking again to
        change its name would be theatre; letting a client rewrite the
        stamp would destroy the only thing it is for."""
        recording_id = a_recording(meetings)
        was = meetings.get(f"{RECORDINGS}{recording_id}/").json()[
            "consent_acknowledged_at"
        ]

        renamed = meetings.patch(
            f"{RECORDINGS}{recording_id}/",
            {
                "title": "Renamed",
                "consent_acknowledged_at": "2020-01-01T00:00:00Z",
            },
            format="json",
        )

        assert renamed.status_code == 200
        assert renamed.json()["title"] == "Renamed"
        assert renamed.json()["consent_acknowledged_at"] == was

    def test_there_is_no_endpoint_that_starts_a_recording(self):
        """§8.6's fourth requirement is an **absence**, and an absence
        needs guarding rather than implementing.

        *No background start, no scheduled start, and no API that begins a
        recording.* Capture starts from a tap on a phone and from nowhere
        else. This reads the URL table and fails on a path that looks like
        one — which is what makes the absence survive somebody adding a
        convenience endpoint in a later stage.
        """
        from api import urls

        paths = [str(entry.pattern) for entry in urls.urlpatterns]
        recording_paths = [path for path in paths if path.startswith("recordings/")]

        assert recording_paths, "the recording paths are gone"
        for path in recording_paths:
            for forbidden in ("start", "begin", "capture", "record/", "listen"):
                assert forbidden not in path, path


# --- what a recording is --------------------------------------------------


class TestRegisteringOne:
    def test_an_unnamed_recording_gets_a_date_stamped_name(self, meetings):
        """A recording with no name is a recording nobody finds again, and
        somebody taps record in a meeting that has already started."""
        created = meetings.post(
            RECORDINGS,
            {"consent_acknowledged": True, "started_at": "2026-12-09T14:30:00Z"},
            format="json",
        )

        assert created.json()["title"].startswith("Meeting 2026-12-09")

    def test_the_default_name_is_an_identifier_and_not_a_sentence(
        self, meetings
    ):
        """So it is the same in both languages. A localised *"Mkutano wa 9
        Desemba"* would be a word written by the server, which is the one
        thing `LOCALIZATION.md` says an interface may not do — the app
        draws something friendlier from `started_at`, which is on the
        payload for exactly that.
        """
        english = meetings.post(
            RECORDINGS,
            {"consent_acknowledged": True, "started_at": "2026-12-09T14:30:00Z"},
            format="json",
        ).json()["title"]
        kiswahili = meetings.post(
            RECORDINGS,
            {"consent_acknowledged": True, "started_at": "2026-12-09T14:30:00Z"},
            format="json",
            HTTP_ACCEPT_LANGUAGE="sw",
        ).json()["title"]

        assert english == kiswahili

    def test_the_language_hint_defaults_to_unknown(self, meetings):
        created = meetings.post(
            RECORDINGS, {"consent_acknowledged": True}, format="json"
        )

        assert created.json()["language_hint"] == "unknown"

    @pytest.mark.parametrize("hint", ["en", "sw", "mixed", "unknown"])
    def test_each_hint_is_accepted(self, meetings, hint):
        created = meetings.post(
            RECORDINGS,
            {"consent_acknowledged": True, "language_hint": hint},
            format="json",
        )

        assert created.json()["language_hint"] == hint

    def test_an_unrecognised_hint_is_a_400_and_not_silence(self, meetings):
        refused = meetings.post(
            RECORDINGS,
            {"consent_acknowledged": True, "language_hint": "sw-TZ"},
            format="json",
        )

        assert refused.status_code == 400
        assert "language_hint" in refused.json()

    def test_a_recording_starts_with_no_audio_and_that_is_not_an_error(
        self, meetings
    ):
        """The row exists from the moment consent is given, which is
        before there are any bytes. That is the point."""
        created = meetings.post(
            RECORDINGS, {"consent_acknowledged": True}, format="json"
        ).json()

        assert created["has_audio"] is False
        assert created["transcription_state"] == "none"
        assert created["transcript"] is None

    def test_a_recording_can_be_put_in_the_bin_and_is_not_destroyed(
        self, meetings
    ):
        from meetings.models import Recording

        recording_id = a_recording(meetings)

        assert meetings.delete(f"{RECORDINGS}{recording_id}/").status_code == 204
        assert meetings.get(RECORDINGS).json()["count"] == 0
        # Soft: the row and its audio are still there until the purge.
        assert Recording.across_accounts.filter(pk=recording_id).exists()

    def test_the_list_orders_by_when_the_meeting_was_not_when_the_row_was(
        self, meetings
    ):
        """A meeting uploaded today that happened last week belongs below
        today's."""
        a_recording(meetings, title="Older meeting", started_at="2026-12-01T09:00:00Z")
        a_recording(meetings, title="Newer meeting", started_at="2026-12-08T09:00:00Z")

        listed = meetings.get(RECORDINGS).json()["results"]

        assert [row["title"] for row in listed] == ["Newer meeting", "Older meeting"]

    def test_an_unknown_ordering_is_refused(self, meetings):
        refused = meetings.get(RECORDINGS, {"ordering": "loudest"})

        assert refused.status_code == 400

    def test_another_accounts_recording_is_a_404_and_never_a_403(
        self, meetings
    ):
        """A 403 would confirm it exists — and that a meeting exists is
        itself information about one."""
        missing = meetings.get(f"{RECORDINGS}999999/")

        assert missing.status_code == 404


# --- audio: the ticket, and the ceiling that has to bite early ------------


class TestTheAudioTicket:
    """The stage's second gate: *a 90-minute file is refused at ticket
    time.*"""

    def test_a_ticket_is_issued_and_no_bytes_are_sent_to_it(self, meetings):
        recording_id = a_recording(meetings)

        ticket = meetings.post(
            f"{RECORDINGS}{recording_id}/audio/",
            {
                "content_type": "audio/mp4",
                "byte_size": len(M4A),
                "duration_ms": A_MINUTE,
            },
            format="json",
        )

        assert ticket.status_code == 201
        issued = ticket.json()
        assert issued["upload_url"]
        # The row knows what is coming and knows it is not there yet.
        assert issued["upload_state"] == "ticketed"
        assert issued["has_audio"] is True
        # And never the storage key: a client that held one is a client
        # that could be asked for one.
        assert "storage_key" not in issued

    def test_a_ninety_one_minute_meeting_is_refused_before_the_upload(
        self, meetings
    ):
        """The gate. Refusing after 150 MB has crossed a mobile connection
        is refusing at the one moment it is expensive."""
        recording_id = a_recording(meetings)

        refused = meetings.post(
            f"{RECORDINGS}{recording_id}/audio/",
            {
                "content_type": "audio/mp4",
                "byte_size": 1024,
                "duration_ms": 91 * 60 * 1000,
            },
            format="json",
        )

        assert refused.status_code == 400
        said = str(refused.json())
        assert "90" in said

    def test_exactly_ninety_minutes_is_allowed(self, meetings):
        recording_id = a_recording(meetings)

        ticket = meetings.post(
            f"{RECORDINGS}{recording_id}/audio/",
            {
                "content_type": "audio/mp4",
                "byte_size": 1024,
                "duration_ms": 90 * 60 * 1000,
            },
            format="json",
        )

        assert ticket.status_code == 201

    def test_the_duration_is_required_unlike_a_document_file_s_figures(
        self, meetings
    ):
        """It is the whole of the ceiling: at ticket time the only thing
        that knows how long the audio is, is the client that recorded
        it."""
        recording_id = a_recording(meetings)

        refused = meetings.post(
            f"{RECORDINGS}{recording_id}/audio/",
            {"content_type": "audio/mp4", "byte_size": 1024},
            format="json",
        )

        assert refused.status_code == 400
        assert "duration_ms" in refused.json()

    def test_a_zero_length_recording_is_refused(self, meetings):
        recording_id = a_recording(meetings)

        refused = meetings.post(
            f"{RECORDINGS}{recording_id}/audio/",
            {"content_type": "audio/mp4", "byte_size": 1024, "duration_ms": 0},
            format="json",
        )

        assert refused.status_code == 400

    @pytest.mark.parametrize("kind", ["audio/mp4", "audio/wav"])
    def test_the_two_formats_decision_D72_settled_are_accepted(
        self, meetings, kind
    ):
        recording_id = a_recording(meetings)

        ticket = meetings.post(
            f"{RECORDINGS}{recording_id}/audio/",
            {"content_type": kind, "byte_size": 1024, "duration_ms": A_MINUTE},
            format="json",
        )

        assert ticket.status_code == 201, ticket.json()

    @pytest.mark.parametrize(
        "kind", ["audio/mpeg", "audio/ogg", "audio/flac", "video/mp4", "image/jpeg"]
    )
    def test_and_nothing_else_is(self, meetings, kind):
        recording_id = a_recording(meetings)

        refused = meetings.post(
            f"{RECORDINGS}{recording_id}/audio/",
            {"content_type": kind, "byte_size": 1024, "duration_ms": A_MINUTE},
            format="json",
        )

        assert refused.status_code == 400, kind

    def test_audio_over_a_hundred_and_fifty_megabytes_is_refused(
        self, meetings
    ):
        recording_id = a_recording(meetings)

        refused = meetings.post(
            f"{RECORDINGS}{recording_id}/audio/",
            {
                "content_type": "audio/wav",
                "byte_size": 151 * 1024 * 1024,
                "duration_ms": A_MINUTE,
            },
            format="json",
        )

        assert refused.status_code == 400

    def test_a_second_audio_file_is_refused_once_one_is_stored(
        self, meetings
    ):
        """One recording, one audio file. A second would be a second
        meeting wearing the first one's consent stamp."""
        recording_id = with_audio(meetings)

        refused = meetings.post(
            f"{RECORDINGS}{recording_id}/audio/",
            {"content_type": "audio/mp4", "byte_size": 1024, "duration_ms": A_MINUTE},
            format="json",
        )

        assert refused.status_code == 409


class TestConfirmingTheAudio:
    def test_the_figures_become_the_stores_and_not_the_clients(
        self, meetings
    ):
        """A client could otherwise declare one megabyte, upload nine, and
        be charged for one."""
        from rest_framework.test import APIClient

        recording_id = a_recording(meetings)
        ticket = meetings.post(
            f"{RECORDINGS}{recording_id}/audio/",
            # A lie: it will send more than this.
            {"content_type": "audio/mp4", "byte_size": 10, "duration_ms": A_MINUTE},
            format="json",
        ).json()

        APIClient().put(
            ticket["upload_url"], data=M4A, content_type="audio/mp4"
        )
        confirmed = meetings.post(f"{RECORDINGS}{recording_id}/audio/confirm/")

        assert confirmed.status_code == 200
        assert confirmed.json()["byte_size"] == len(M4A)
        assert confirmed.json()["checksum_sha256"]

    def test_confirming_twice_is_not_an_error(self, meetings):
        """It is the ordinary consequence of a client retrying, and the row
        is already right."""
        recording_id = with_audio(meetings)

        again = meetings.post(f"{RECORDINGS}{recording_id}/audio/confirm/")

        assert again.status_code == 200
        assert again.json()["upload_state"] == "stored"

    def test_confirming_bytes_that_never_arrived_is_a_409(self, meetings):
        recording_id = a_recording(meetings)
        meetings.post(
            f"{RECORDINGS}{recording_id}/audio/",
            {"content_type": "audio/mp4", "byte_size": 1024, "duration_ms": A_MINUTE},
            format="json",
        )

        refused = meetings.post(f"{RECORDINGS}{recording_id}/audio/confirm/")

        assert refused.status_code == 409
        # And the row stays `ticketed` so the orphan sweep can deal with it.
        assert (
            meetings.get(f"{RECORDINGS}{recording_id}/").json()["upload_state"]
            == "ticketed"
        )

    def test_confirming_with_no_ticket_at_all_is_a_409(self, meetings):
        recording_id = a_recording(meetings)

        refused = meetings.post(f"{RECORDINGS}{recording_id}/audio/confirm/")

        assert refused.status_code == 409

    def test_a_checksum_that_does_not_match_is_refused(self, meetings):
        from rest_framework.test import APIClient

        recording_id = a_recording(meetings)
        ticket = meetings.post(
            f"{RECORDINGS}{recording_id}/audio/",
            {
                "content_type": "audio/mp4",
                "byte_size": len(M4A),
                "duration_ms": A_MINUTE,
                "checksum_sha256": "0" * 64,
            },
            format="json",
        ).json()

        APIClient().put(ticket["upload_url"], data=M4A, content_type="audio/mp4")
        refused = meetings.post(f"{RECORDINGS}{recording_id}/audio/confirm/")

        assert refused.status_code == 400
        assert "checksum_sha256" in refused.json()

    def test_confirming_does_not_start_transcription(self, meetings):
        """The directive's *"make expensive AI operations explicit and
        controllable by the user"*, as the absence of a trigger.

        This test is the whole of that absence. If a later stage ever makes
        confirm queue a transcription, this is what says so.
        """
        from jobs.models import ProcessingJob

        recording_id = with_audio(meetings)

        assert (
            meetings.get(f"{RECORDINGS}{recording_id}/").json()[
                "transcription_state"
            ]
            == "none"
        )
        assert ProcessingJob.across_accounts.count() == 0


class TestFetchingTheAudio:
    def test_the_answer_is_a_signed_expiring_url_and_not_the_bytes(
        self, meetings
    ):
        """Streaming 150 MB through a WSGI worker occupies it for the
        length of a mobile download."""
        recording_id = with_audio(meetings)

        answer = meetings.get(f"{RECORDINGS}{recording_id}/audio/download/")

        assert answer.status_code == 200
        body = answer.json()
        assert body["url"]
        assert body["expires_in_seconds"] > 0
        assert body["duration_ms"] == A_MINUTE

    def test_fetching_audio_that_is_not_there_is_a_409(self, meetings):
        recording_id = a_recording(meetings)

        refused = meetings.get(f"{RECORDINGS}{recording_id}/audio/download/")

        assert refused.status_code == 409

    def test_a_download_is_audited(self, meetings):
        """An owner asking *"what has been taken out of my account"* means
        the audio as well as the row."""
        from audit.models import AuditEntry

        recording_id = with_audio(meetings)
        meetings.get(f"{RECORDINGS}{recording_id}/audio/download/")

        events = list(
            AuditEntry.objects.values_list("event", flat=True)
        )
        assert "recording_downloaded" in events


# --- transcription: explicit, costed, and recoverable ---------------------


class TestAskingForATranscription:
    def test_it_answers_202_with_a_job(self, meetings, heard):
        """The answer is not ready, and holding the request open for
        twenty minutes of Whisper would be pretending otherwise."""
        recording_id = with_audio(meetings)

        asked = meetings.post(f"{RECORDINGS}{recording_id}/transcribe/")

        assert asked.status_code == 202, asked.json()
        assert asked.json()["job"]["id"]

    def test_the_transcript_is_there_afterwards(self, meetings, heard):
        """The default runner is `inline`, so by the time this returns the
        work is done."""
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)

        said = meetings.get(f"{RECORDINGS}{recording_id}/transcript/")

        assert said.status_code == 200
        body = said.json()
        assert body["count"] == 2
        assert [row["text"] for row in body["results"]] == [
            "Habari za asubuhi.",
            "Tuanze kikao.",
        ]
        assert body["transcript"]["language"] == "sw"
        assert body["transcript"]["provider"] == "fake"

    def test_the_segments_carry_their_times_and_their_index(
        self, meetings, heard
    ):
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)

        rows = meetings.get(f"{RECORDINGS}{recording_id}/transcript/").json()[
            "results"
        ]

        assert [row["index"] for row in rows] == [0, 1]
        assert rows[0]["start_ms"] == 0
        assert rows[0]["end_ms"] == 2_500
        assert rows[0]["duration_ms"] == 2_500

    def test_the_bytes_are_actually_opened_and_handed_over(
        self, meetings, heard
    ):
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)

        assert heard["bytes_read"] == len(M4A)
        assert heard["content_type"] == "audio/mp4"

    def test_a_mixed_meeting_tells_the_provider_no_language(
        self, meetings, heard
    ):
        """Which is the whole of `mixed`: a multilingual model given no
        language detects, and one told the wrong language produces
        confident nonsense."""
        recording_id = with_audio(meetings)
        meetings.patch(
            f"{RECORDINGS}{recording_id}/",
            {"language_hint": "mixed"},
            format="json",
        )

        transcribed(meetings, recording_id)

        assert heard["asked_language"] is None

    def test_and_a_kiswahili_one_says_so(self, meetings, heard):
        recording_id = with_audio(meetings)
        meetings.patch(
            f"{RECORDINGS}{recording_id}/", {"language_hint": "sw"}, format="json"
        )

        transcribed(meetings, recording_id)

        assert heard["asked_language"] == "sw"

    def test_the_transcripts_language_may_disagree_with_the_hint(
        self, meetings, heard
    ):
        """The hint was a guess; the audio is the evidence. A transcript
        saying `sw` for a recording hinted `en` is information rather than
        an error."""
        recording_id = with_audio(meetings)
        meetings.patch(
            f"{RECORDINGS}{recording_id}/", {"language_hint": "en"}, format="json"
        )

        transcribed(meetings, recording_id)

        body = meetings.get(f"{RECORDINGS}{recording_id}/").json()
        assert body["language_hint"] == "en"
        assert body["transcript"]["language"] == "sw"

    def test_asking_twice_does_not_transcribe_twice(self, meetings, heard):
        """A repeated transcription is a repeated **bill**, which is why
        this matters more here than it did for OCR."""
        from jobs.models import Kind, ProcessingJob

        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)
        again = meetings.post(f"{RECORDINGS}{recording_id}/transcribe/")

        assert again.status_code == 200
        assert (
            ProcessingJob.across_accounts.filter(kind=Kind.TRANSCRIPTION).count() == 1
        )
        # One transcript, not two answers about one meeting.
        from meetings.models import Transcript

        assert Transcript.objects.filter(recording_id=recording_id).count() == 1

    def test_transcribing_audio_that_is_not_there_is_a_409(self, meetings, heard):
        recording_id = a_recording(meetings)

        refused = meetings.post(f"{RECORDINGS}{recording_id}/transcribe/")

        assert refused.status_code == 409

    def test_a_request_is_audited_even_though_the_words_never_are(
        self, meetings, heard
    ):
        from audit.models import AuditEntry

        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)

        events = list(AuditEntry.objects.values_list("event", flat=True))
        assert "transcription_requested" in events

    def test_the_cost_is_recorded_in_minutes_of_audio(self, meetings, heard):
        """Not a count of jobs: a count cannot tell a two-minute voice note
        from an eighty-minute board meeting, and `cost_units` exists to
        make *"expensive AI operations explicit"* measurable."""
        from jobs.models import Kind, ProcessingJob

        recording_id = with_audio(meetings, duration_ms=25 * A_MINUTE)
        transcribed(meetings, recording_id)

        job = ProcessingJob.across_accounts.get(kind=Kind.TRANSCRIPTION)
        assert job.cost_units == 25
        assert job.provider == "fake"

    def test_a_part_minute_is_charged_as_a_minute(self, meetings, heard):
        """A provider billing by the minute charges for a part minute, and
        a cost column that under-reports is worse than none."""
        from jobs.models import Kind, ProcessingJob

        recording_id = with_audio(meetings, duration_ms=A_MINUTE + 1)
        transcribed(meetings, recording_id)

        assert (
            ProcessingJob.across_accounts.get(kind=Kind.TRANSCRIPTION).cost_units == 2
        )

    def test_a_daily_allowance_stops_the_eleventh(
        self, meetings, heard, settings_override
    ):
        """A cost ceiling and not a product tier — counted from the job
        table, the same way OCR's and the assistant's are. Much lower than
        OCR's fifty, because a transcription is minutes of billing where a
        reading is seconds of CPU."""
        with settings_override(LIFEPILOT_TRANSCRIPTION_DAILY_LIMIT=1):
            first = with_audio(meetings)
            transcribed(meetings, first)

            second = with_audio(meetings)
            refused = meetings.post(f"{RECORDINGS}{second}/transcribe/")

        assert refused.status_code == 429


class TestTheStateIsVisibleAndRecoverable:
    """The stage's third gate.

    Four answers, because a client that cannot tell *wait* from *never*
    either spins forever or gives up on something that is coming.
    """

    def test_never_asked_for_is_a_404(self, meetings):
        recording_id = with_audio(meetings)

        missing = meetings.get(f"{RECORDINGS}{recording_id}/transcript/")

        assert missing.status_code == 404

    def test_still_running_is_a_409_with_a_retry_after(self, meetings):
        """Longer than the wallet's three seconds: transcription is
        minutes, and a client polling every three would make four hundred
        requests for one answer."""
        from meetings.models import Recording, TranscriptionState

        recording_id = with_audio(meetings)
        Recording.across_accounts.filter(pk=recording_id).update(
            transcription_state=TranscriptionState.RUNNING
        )

        waiting = meetings.get(f"{RECORDINGS}{recording_id}/transcript/")

        assert waiting.status_code == 409
        assert int(waiting["Retry-After"]) >= 10

    def test_nothing_spoken_is_a_409_that_says_not_to_wait(
        self, meetings, heard
    ):
        """Silence, music, or ninety minutes of a microphone in a bag. The
        *job* succeeded — it did the work and the answer is "nothing was
        said" — and retrying will not help."""
        from meetings import transcribe
        from meetings.models import Recording

        heard["raises"] = transcribe.NothingSpoken("silence")
        recording_id = with_audio(meetings)
        meetings.post(f"{RECORDINGS}{recording_id}/transcribe/")

        assert (
            Recording.across_accounts.get(pk=recording_id).transcription_state
            == "unsupported"
        )
        answer = meetings.get(f"{RECORDINGS}{recording_id}/transcript/")
        assert answer.status_code == 409
        assert "Retry-After" not in answer

    def test_a_failure_says_failed_and_keeps_the_audio(self, meetings, heard):
        """It is somebody's meeting, and refusing to transcribe it is not a
        reason to lose it."""
        from meetings import transcribe
        from meetings.models import Recording

        heard["raises"] = transcribe.TranscriptionUnavailable()
        recording_id = with_audio(meetings)
        meetings.post(f"{RECORDINGS}{recording_id}/transcribe/")

        recording = Recording.across_accounts.get(pk=recording_id)
        assert recording.transcription_state == "failed"
        # The audio is untouched.
        assert recording.upload_state == "stored"
        assert meetings.get(
            f"{RECORDINGS}{recording_id}/audio/download/"
        ).status_code == 200

    def test_and_a_failure_can_be_asked_for_again(self, meetings, heard):
        """*Recoverable*, which is the half of the gate a state alone does
        not meet: a client tapping "try again" has to make something
        happen."""
        from meetings import transcribe
        from meetings.models import Recording

        heard["raises"] = transcribe.TranscriptionUnavailable()
        recording_id = with_audio(meetings)
        meetings.post(f"{RECORDINGS}{recording_id}/transcribe/")
        assert (
            Recording.across_accounts.get(pk=recording_id).transcription_state
            == "failed"
        )

        # Whatever was missing has been installed.
        heard.pop("raises")
        again = meetings.post(f"{RECORDINGS}{recording_id}/transcribe/")

        assert again.status_code == 202
        assert (
            Recording.across_accounts.get(pk=recording_id).transcription_state
            == "done"
        )

    def test_the_refusal_is_worded_in_the_readers_language(
        self, meetings, heard
    ):
        from meetings import transcribe

        heard["raises"] = transcribe.TranscriptionUnavailable()
        recording_id = with_audio(meetings)
        meetings.post(f"{RECORDINGS}{recording_id}/transcribe/")

        refused = meetings.get(
            f"{RECORDINGS}{recording_id}/transcript/", HTTP_ACCEPT_LANGUAGE="sw"
        )

        assert "kunakili" in str(refused.json())

    def test_a_filter_on_the_state_finds_what_is_waiting(self, meetings, heard):
        """*Visible* means a client can ask "what of mine is still being
        worked on" without reading every row."""
        done = with_audio(meetings)
        transcribed(meetings, done)
        a_recording(meetings, title="Not asked for")

        found = meetings.get(RECORDINGS, {"transcription_state": "done"}).json()

        assert found["count"] == 1
        assert found["results"][0]["id"] == done

    def test_an_unrecognised_state_filter_is_a_400(self, meetings):
        refused = meetings.get(RECORDINGS, {"transcription_state": "thinking"})

        assert refused.status_code == 400


class TestTheJobIsIdempotent:
    def test_running_it_twice_produces_one_transcript(self, meetings, heard):
        """A worker restarted mid-job leaves the row `running` and another
        re-claims it — and the second run must not produce a second answer
        about one meeting, or a second bill.

        The handler is called directly, which is exactly that scenario:
        `queue.retry` would refuse a job that succeeded, and what is being
        tested is the handler's own idempotence rather than the queue's.
        """
        from jobs.models import Kind, ProcessingJob
        from jobs.registry import HANDLERS
        from meetings.models import Recording, Transcript, TranscriptSegment

        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)
        segments_before = TranscriptSegment.objects.count()

        job = ProcessingJob.across_accounts.get(kind=Kind.TRANSCRIPTION)
        HANDLERS[Kind.TRANSCRIPTION](job)

        assert Transcript.objects.filter(recording_id=recording_id).count() == 1
        assert TranscriptSegment.objects.count() == segments_before
        # And the state is corrected rather than left wherever a crash put
        # it, which is what makes a re-run safe to *do*.
        assert (
            Recording.across_accounts.get(pk=recording_id).transcription_state
            == "done"
        )

    def test_a_crash_between_the_two_writes_is_corrected_on_the_re_run(
        self, meetings, heard
    ):
        """The handler checks for the **output**, not the state.

        A worker killed after writing the transcript and before setting
        `done` leaves a row saying `running` with a complete transcript
        behind it. Trusting the state would transcribe it again; looking
        for the transcript does not.
        """
        from jobs.models import Kind, ProcessingJob
        from jobs.registry import HANDLERS
        from meetings.models import Recording, Transcript, TranscriptionState

        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)
        Recording.across_accounts.filter(pk=recording_id).update(
            transcription_state=TranscriptionState.RUNNING
        )

        job = ProcessingJob.across_accounts.get(kind=Kind.TRANSCRIPTION)
        HANDLERS[Kind.TRANSCRIPTION](job)

        assert Transcript.objects.filter(recording_id=recording_id).count() == 1
        assert (
            Recording.across_accounts.get(pk=recording_id).transcription_state
            == "done"
        )

    def test_a_job_for_a_deleted_recording_is_not_a_failure(
        self, meetings, heard
    ):
        """The work is moot and nothing is wrong."""
        from jobs import queue
        from jobs.models import Kind, State
        from meetings.models import Recording

        recording_id = with_audio(meetings)
        job = queue.enqueue(
            owner=_owner_of(meetings),
            kind=Kind.TRANSCRIPTION,
            target_kind="recording",
            target_id=recording_id,
            start=False,
        )
        Recording.across_accounts.filter(pk=recording_id).update(
            deleted_at="2026-12-09T15:00:00Z"
        )

        ended = queue.execute(job.pk)

        assert ended.state == State.SUCCEEDED

    def test_a_job_carrying_another_accounts_target_finds_nothing(
        self, meetings, heard
    ):
        """Owner-scoped, which is `jobs/registry.py`'s second obligation.
        A job with somebody else's `target_id` must not transcribe their
        meeting and write the words where this account can see them."""
        from django.contrib.auth import get_user_model
        from jobs import queue
        from jobs.models import Kind, State
        from meetings.models import Transcript

        recording_id = with_audio(meetings)
        stranger = get_user_model().objects.create_user(email="juma.said@gmail.com")

        job = queue.enqueue(
            owner=stranger,
            kind=Kind.TRANSCRIPTION,
            target_kind="recording",
            target_id=recording_id,
            start=False,
        )
        ended = queue.execute(job.pk)

        assert ended.state == State.SUCCEEDED
        assert Transcript.objects.filter(recording_id=recording_id).count() == 0


def _owner_of(client):
    from django.contrib.auth import get_user_model

    return get_user_model().objects.get(email="amina.hassan@gmail.com")


# --- editing a transcript -------------------------------------------------


class TestEditingASegment:
    """The directive asks for *editable timestamped transcripts*."""

    @staticmethod
    def transcript_id(client, recording_id: int) -> int:
        return client.get(f"{RECORDINGS}{recording_id}/").json()["transcript"]["id"]

    def test_an_edit_is_stored_and_marked(self, meetings, heard):
        """A reader deciding whether to trust a sentence is entitled to
        know whether a human or a model wrote it."""
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)
        transcript = self.transcript_id(meetings, recording_id)

        edited = meetings.patch(
            f"/api/v1/transcripts/{transcript}/segments/0/",
            {"text": "Habari za asubuhi wote."},
            format="json",
        )

        assert edited.status_code == 200
        assert edited.json()["text"] == "Habari za asubuhi wote."
        assert edited.json()["is_edited"] is True

    def test_the_times_cannot_be_moved(self, meetings, heard):
        """A client that could move a timestamp could make Stage 10's
        citation point at the wrong sentence."""
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)
        transcript = self.transcript_id(meetings, recording_id)

        edited = meetings.patch(
            f"/api/v1/transcripts/{transcript}/segments/0/",
            {"text": "Corrected.", "start_ms": 999_000, "end_ms": 1_000_000},
            format="json",
        )

        assert edited.json()["start_ms"] == 0
        assert edited.json()["end_ms"] == 2_500

    def test_the_transcript_records_that_a_person_touched_it(
        self, meetings, heard
    ):
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)
        transcript = self.transcript_id(meetings, recording_id)

        assert (
            meetings.get(f"{RECORDINGS}{recording_id}/").json()["transcript"][
                "was_edited"
            ]
            is False
        )

        meetings.patch(
            f"/api/v1/transcripts/{transcript}/segments/0/",
            {"text": "Corrected."},
            format="json",
        )

        summary = meetings.get(f"{RECORDINGS}{recording_id}/").json()["transcript"]
        assert summary["was_edited"] is True
        assert summary["edited_at"]

    def test_the_character_count_moves_with_the_edit(self, meetings, heard):
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)
        transcript = self.transcript_id(meetings, recording_id)
        was = meetings.get(f"{RECORDINGS}{recording_id}/").json()["transcript"][
            "character_count"
        ]

        meetings.patch(
            f"/api/v1/transcripts/{transcript}/segments/0/",
            {"text": "Short."},
            format="json",
        )

        now = meetings.get(f"{RECORDINGS}{recording_id}/").json()["transcript"][
            "character_count"
        ]
        assert now == was - len("Habari za asubuhi.") + len("Short.")

    def test_emptying_a_segment_is_refused(self, meetings, heard):
        """Hollowing one out would leave a citation target with no evidence
        in it, and Stage 10's items cite segments."""
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)
        transcript = self.transcript_id(meetings, recording_id)

        refused = meetings.patch(
            f"/api/v1/transcripts/{transcript}/segments/0/",
            {"text": "   "},
            format="json",
        )

        assert refused.status_code == 400

    def test_a_segment_that_does_not_exist_is_a_404(self, meetings, heard):
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)
        transcript = self.transcript_id(meetings, recording_id)

        missing = meetings.patch(
            f"/api/v1/transcripts/{transcript}/segments/99/",
            {"text": "Nowhere."},
            format="json",
        )

        assert missing.status_code == 404

    def test_an_edit_is_audited(self, meetings, heard):
        """A transcript is evidence, and an edited transcript is evidence
        somebody changed."""
        from audit.models import AuditEntry

        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)
        transcript = self.transcript_id(meetings, recording_id)

        meetings.patch(
            f"/api/v1/transcripts/{transcript}/segments/0/",
            {"text": "Corrected."},
            format="json",
        )

        events = list(AuditEntry.objects.values_list("event", flat=True))
        assert "transcript_edited" in events


# --- the provider seam ----------------------------------------------------


class TestTheSeamIsShapedLikeTheOtherFour:
    """`api.extraction`, `api.assistant`, `lifepilot_api.storage`,
    `wallet.ocr` — and now this. The point of a seam is that the next one
    is recognisable."""

    def test_there_is_a_providers_map_and_a_factory(self):
        from meetings import transcribe

        assert isinstance(transcribe.PROVIDERS, dict)
        assert "local" in transcribe.PROVIDERS
        assert transcribe.provider().name == "local"

    def test_an_unknown_name_fails_loudly_rather_than_falling_back(
        self, settings_override
    ):
        """A server quietly transcribing meetings with something other than
        what it was told to use is worse than one that says it cannot."""
        from meetings import transcribe

        with settings_override(LIFEPILOT_TRANSCRIPTION_PROVIDER="magic"):
            with pytest.raises(transcribe.TranscriptionUnavailable):
                transcribe.provider()

    def test_no_provider_is_stubbed_in(self):
        """Present and working, or not present at all.

        ## This assertion was reversed in Release 2 Phase M, deliberately

        It read `set(PROVIDERS) == {"local"}` from Stage 9 until that
        phase, and it was right for fifty stages: a cloud provider was
        *deliberately absent rather than present and broken*, the same
        decision as `s3` in the storage map and `celery` in the runner
        map, because which engine may read a meeting — and what its terms
        allow — is **R5 and R13**.

        Phase M added `soniox` because a directive named it and its
        documentation was consulted. What has **not** changed is the
        reason the old assertion existed, so this is what is pinned now:
        every name in the map answers with something that can actually
        transcribe. A name that resolved to a stub is the failure the old
        test was really about — a server that accepts a configuration and
        then cannot honour it fails on somebody's first meeting.

        R5 and R13 are narrowed and not closed, and nothing in a test can
        close them: they are questions about a contract.
        """
        from meetings import transcribe

        assert set(transcribe.PROVIDERS) == {"local", "soniox"}

        for name, built in transcribe.PROVIDERS.items():
            # A class, not a factory and not an instance: the shape every
            # other seam in this project has.
            assert isinstance(built, type), name
            listen = getattr(built, "listen", None)
            assert callable(listen), name
            # A stub is a method with no body. Nothing here may be one.
            source = inspect.getsource(listen)
            assert "NotImplementedError" not in source, name
            assert len(source.strip().splitlines()) > 3, name

    def test_a_provider_that_sends_audio_away_needs_configuring_first(
        self, settings_override
    ):
        """Phase M. The disclosure is not enough on its own.

        `sends_file_offsite` tells a client what happened. What stops it
        happening by accident is that the only provider for which it is
        true needs a credential, and answers
        `meetings.transcription.unavailable` without one — so a
        deployment that sets `LIFEPILOT_TRANSCRIPTION_PROVIDER=soniox`
        and forgets the key sends nothing anywhere rather than failing
        open.
        """
        from meetings import soniox, transcribe

        with settings_override(
            LIFEPILOT_TRANSCRIPTION_PROVIDER="soniox",
            LIFEPILOT_SONIOX_API_KEY="",
        ):
            engine = transcribe.provider()
            assert engine.name == "soniox"
            assert engine.sends_file_offsite is True

            with pytest.raises(transcribe.TranscriptionUnavailable) as refused:
                engine.listen(None, content_type="audio/mp4", language=None)

        assert refused.value.code == "meetings.transcription.unavailable"
        assert not soniox.configured_key()

    def test_the_shipped_default_still_sends_nothing_anywhere(self):
        """The default is `local`, and that is the half Phase M did not
        change. Turning a cloud provider on is a decision about where a
        room full of people's voices may go, and a default that made it
        for every deployment would be the thing R5 is about."""
        from django.conf import settings

        from meetings import transcribe

        assert settings.LIFEPILOT_TRANSCRIPTION_PROVIDER == "local"
        assert transcribe.PROVIDERS["local"].sends_file_offsite is False

    def test_every_provider_discloses_whether_audio_leaves_the_server(self):
        """Sending a room full of people's voices to a third party is the
        owner's decision to understand."""
        from meetings import transcribe

        for built in transcribe.PROVIDERS.values():
            assert hasattr(built, "sends_file_offsite")
            assert isinstance(built.sends_file_offsite, bool)

    def test_the_default_provider_keeps_the_audio_on_this_machine(self):
        from meetings import transcribe

        assert transcribe.LocalWhisper.sends_file_offsite is False

    def test_a_server_with_no_binary_says_so_rather_than_pretending(
        self, monkeypatch
    ):
        """The Tesseract precedent exactly: a pip extra cannot install a
        system binary, so a provider claiming it could would fail on
        somebody's first meeting."""
        from meetings import transcribe

        monkeypatch.setattr(transcribe.shutil, "which", lambda name: None)

        with pytest.raises(transcribe.TranscriptionUnavailable) as refused:
            transcribe.LocalWhisper().listen(
                None, content_type="audio/mp4", language=None
            )

        assert refused.value.code == "meetings.transcription.unavailable"

    def test_the_handler_is_registered_by_the_app_and_not_by_a_view(self):
        """The worker is the process that has to run it, and a worker never
        imports a view."""
        from jobs.models import Kind
        from jobs.registry import HANDLERS

        assert Kind.TRANSCRIPTION in HANDLERS
        assert HANDLERS[Kind.TRANSCRIPTION].__module__ == "meetings.transcribe"


# --- privacy --------------------------------------------------------------


class TestWhatIsNeverWrittenDown:
    def test_no_transcript_reaches_the_log(self, meetings, heard, caplog):
        """Somebody reading the server log must not learn what was said in
        somebody's meeting — the same rule as OCR's, with more at stake,
        because a meeting holds other people's words."""
        import logging

        recording_id = with_audio(meetings)
        with caplog.at_level(logging.DEBUG):
            transcribed(meetings, recording_id)

        assert "Habari" not in caplog.text
        assert "kikao" not in caplog.text

    def test_no_title_reaches_the_log_either(self, meetings, heard, caplog):
        """A meeting's name says who was in it."""
        import logging

        with caplog.at_level(logging.DEBUG):
            meetings.post(
                RECORDINGS,
                {
                    "title": "Disciplinary hearing: Amina Hassan",
                    "consent_acknowledged": True,
                },
                format="json",
            )

        assert "Amina" not in caplog.text
        assert "Disciplinary" not in caplog.text

    def test_the_audit_trail_holds_no_words_either(self, meetings, heard):
        """The trail has no free-text column by design, and this is that
        design paying off in the feature with the most to leak."""
        from audit.models import AuditEntry

        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)

        assert not hasattr(AuditEntry, "details")
        for row in AuditEntry.objects.all():
            assert row.target_kind in ("recording", "transcript", "")

    def test_a_storage_key_never_reaches_a_client(self, meetings):
        recording_id = with_audio(meetings)

        body = meetings.get(f"{RECORDINGS}{recording_id}/").json()

        assert "storage_key" not in body
        assert "storage_key" not in str(body)


# --- the app and the server agree ----------------------------------------


def test_the_two_audio_formats_are_the_storage_seams_and_not_a_second_copy():
    """Decision D72, in one place. A wallet scan and a meeting recording go
    through the same ticket and must not disagree about what too big
    means."""
    from lifepilot_api import storage

    audio = {kind for kind in storage.MAX_BYTES if kind.startswith("audio/")}

    assert audio == {"audio/mp4", "audio/wav"}


# --- the app's side of the same rules -------------------------------------


class TestTheAppAgreesWithTheServer:
    """A test that reads the Dart, the way the wallet's and the notepad's do.

    Phase 2 Stage 11. The convention from `tests/test_api_documents.py`: a
    rule the app reproduces is held to the server's copy by a test that
    reads both sides. A mock quietly disagreeing with the server is worse
    than no mock, because every screen is then reviewed against behaviour
    that does not ship.

    Module C has more of these than any other feature, because the mock
    plays a transcription *and* an extractive draft — and because four of
    its refusal codes make a screen do something different, so a renamed
    code would quietly turn a *keep polling* screen into a *give up* one.
    """

    MOBILE = Path(__file__).resolve().parent.parent / "mobile/lib"

    def dart(self, path: str) -> str:
        return (self.MOBILE / path).read_text(encoding="utf-8")

    @property
    def mock(self) -> str:
        return self.dart("features/meetings/data/mock_meetings_repository.dart")

    @staticmethod
    def _int(source: str, name: str) -> int:
        """The value of a `static const int <name> = <arithmetic>;`."""
        found = re.search(rf"static const int {name} = ([0-9 */+]+);", source)
        assert found, f"{name} is no longer declared in the Dart"
        return int(eval(found.group(1), {"__builtins__": {}}))  # noqa: S307

    # --- the ceilings ----------------------------------------------------

    def test_the_mock_holds_the_same_ninety_minutes(self):
        from lifepilot_api import storage

        assert self._int(self.mock, "maxDurationMs") == storage.MAX_DURATION_MS

    def test_and_the_recorder_screen_shows_that_same_number(self):
        # It is on screen while recording — *up to 90 minutes* — so a
        # third copy of it would be the one somebody reads.
        from lifepilot_api import storage

        screen = self.dart(
            "features/meetings/presentation/screens/recorder_screen.dart"
        )
        assert self._int(screen, "maxDurationMs") == storage.MAX_DURATION_MS

    def test_the_mock_accepts_exactly_the_audio_the_store_accepts(self):
        from lifepilot_api import storage

        block = re.search(
            r"static const Map<String, int> maxFileBytes = \{(.*?)\};",
            self.mock,
            re.S,
        )
        assert block, "maxFileBytes is no longer declared in the Dart"

        dart = {
            found.group(1): int(eval(found.group(2), {"__builtins__": {}}))  # noqa: S307
            for found in re.finditer(
                r"'([\w/.+-]+)': ([0-9 */+]+),", block.group(1)
            )
        }

        assert dart == {
            kind: limit
            for kind, limit in storage.MAX_BYTES.items()
            if kind.startswith("audio/")
        }

    def test_the_other_ceilings_match_too(self):
        from meetings import limits

        assert self._int(self.mock, "maxRecordings") == (
            limits.MAX_RECORDINGS_PER_ACCOUNT
        )
        assert self._int(self.mock, "maxSegmentCharacters") == (
            limits.MAX_SEGMENT_CHARACTERS
        )
        assert self._int(self.mock, "maxTitle") == limits.MAX_TITLE

    def test_and_so_does_the_daily_allowance(self):
        from django.conf import settings as django_settings

        assert self._int(self.mock, "dailyLimit") == int(
            getattr(django_settings, "LIFEPILOT_TRANSCRIPTION_DAILY_LIMIT", 10)
        )

    def test_the_item_ceiling_matches(self):
        from meetings import minutes

        assert self._int(self.mock, "maxItemCharacters") == (
            minutes.MAX_ITEM_CHARACTERS
        )

    # --- the closed lists ------------------------------------------------

    def test_the_app_knows_every_language_hint_the_server_stores(self):
        from meetings import languages

        source = self.dart("features/meetings/domain/language_hint.dart")
        known = set(re.findall(r"\w+\('([a-z]+)'\)", source))

        assert set(languages.HINTS) == known

    def test_and_defaults_to_the_same_one(self):
        from meetings import languages

        source = self.dart("features/meetings/domain/language_hint.dart")

        assert languages.DEFAULT == "unknown"
        assert "initial = LanguageHint.unknown" in source

    def test_the_app_knows_every_transcription_state(self):
        from meetings.models import TranscriptionState

        source = self.dart("features/meetings/domain/recording.dart")
        known = set(re.findall(r"'([a-z]+)' => TranscriptionState\.", source))
        # `none` is the fallback arm rather than a named case.
        known.add("none")

        assert set(TranscriptionState.values) == known

    def test_the_app_knows_every_item_kind_and_state(self):
        from meetings import minutes

        source = self.dart("features/meetings/domain/minutes.dart")

        kinds = set(re.findall(r"'([a-z]+)' => ItemKind\.", source))
        kinds.add("decision")  # the fallback arm
        assert set(minutes.KINDS) == kinds

        states = set(re.findall(r"'([a-z]+)' => ItemState\.", source))
        states.add("open")
        assert set(minutes.STATES) == states

    def test_and_reads_them_in_the_same_order(self):
        from meetings import minutes

        source = self.dart("features/meetings/domain/minutes.dart")
        block = re.search(
            r"readingOrder = \[(.*?)\];", source, re.S
        )
        assert block, "readingOrder is no longer declared"

        order = re.findall(r"ItemKind\.(\w+)", block.group(1))
        assert tuple(order) == minutes.READING_ORDER

    def test_the_app_knows_both_export_formats(self):
        from meetings import export

        source = self.dart("features/meetings/domain/minutes.dart")
        known = set(re.findall(r"\w+\('(md|txt)'\)", source))

        assert set(export.FORMATS) == known

    # --- the codes a screen acts on --------------------------------------

    def test_every_code_the_app_switches_on_exists_in_the_catalogue(self):
        """The one that would break silently.

        `MeetingCode` names four refusals the app treats specially — keep
        polling, stop asking, transcribe first, out of allowance. A code
        renamed on the server would leave the app showing a sentence and
        offering the wrong next step, which is worse than showing nothing.
        """
        source = self.dart("features/meetings/domain/meetings_repository.dart")
        held = set(re.findall(r"= '(meetings\.[a-z_.]+)'", source))

        assert held, "MeetingCode no longer names any codes"
        for code in sorted(held):
            assert code in refusals.CATALOGUE, code

    def test_and_the_mock_refuses_with_codes_the_catalogue_has(self):
        # Every `code:` the mock raises. A mock refusing with a code the
        # server never sends would exercise a branch that cannot happen.
        held = set(re.findall(r"code: '([a-z_.]+)'", self.mock))

        assert held
        for code in sorted(held):
            assert code in refusals.CATALOGUE, code

    def test_the_default_recording_title_has_the_same_shape(self):
        """An identifier, not a sentence, and the same in both languages.

        The server fills in `Meeting <date> <time>`; the mock has to or a
        reviewer sees a different name from a user.
        """
        assert "Meeting $day $clock" in self.mock

        from api.recordings import _default_title

        made = _default_title(datetime(2026, 12, 9, 14, 30, tzinfo=tz.utc))
        assert made == "Meeting 2026-12-09 14:30"

    # --- the gate, read from the Dart ------------------------------------

    def test_the_app_has_no_path_that_starts_recording_on_its_own(self):
        """Section 8.6's fourth requirement, checked from this side too.

        `test/meetings/architecture_test.dart` holds it properly — one
        caller of `AudioRecorder.start`, guarded by the consent state.
        This is the cheap version that runs in the Python suite, so a
        change here fails even for somebody who only runs `pytest`.
        """
        recorder = self.dart(
            "features/meetings/presentation/providers/recorder.dart"
        )

        # The only call, and the guard above it.
        assert recorder.count("_recorder.start()") == 1
        assert "state.state != CaptureState.askingConsent" in recorder
        # And nothing schedules it.
        assert "Timer(" not in recorder.split("consentGiven")[0]


# --- how long the work may take (Stage 45, R88) --------------------------
#
# Three numbers decide whether a recording this product accepts can
# actually be transcribed, and they live in three modules:
#
#   storage.MAX_DURATION_MS      what the product accepts
#   transcribe.timeout_for()     how long the work may take
#   queue.stale_after(kind)      when the queue assumes the worker died
#
# They have to be **ordered**, and nothing related them. Stage 43 found
# the second and third inconsistent; this is the first and second.


def test_the_longest_recording_can_actually_be_transcribed():
    """The defect, as arithmetic (gate).

    `TIMEOUT_SECONDS` was a constant twenty minutes under a comment
    admitting it *"assumes a machine with some acceleration"*. D72
    permits 5400 seconds of audio and the budget was 1200 — **0.22x
    realtime**. A transcriber must read the audio at least once, so 1.0x
    is the floor for any implementation there could be: the longest
    recording this product accepts could not be transcribed by anything,
    on any machine, and the person who waited got
    `meetings.transcription.timeout`.

    This needs no benchmark, which is the point of writing it as a
    ratio.
    """
    from lifepilot_api import storage
    from meetings import transcribe

    longest = storage.MAX_DURATION_MS / 1000
    budget = transcribe.timeout_for(storage.MAX_DURATION_MS)

    assert budget >= longest, (
        f"{longest:.0f}s of audio is given {budget}s, which is "
        f"{budget / longest:.2f}x realtime — below the floor for any "
        "transcriber, since one has to read the audio once"
    )
    # And above the floor by the margin a CPU actually needs.
    assert budget >= transcribe.REALTIME_FACTOR * longest


def test_a_short_recording_still_fails_fast():
    """What a proportional budget is *for*.

    A constant generous enough for ninety minutes would give a
    ten-second voice note four and a half hours to go wrong in. The
    floor is the model's startup, not the audio's length.
    """
    from meetings import transcribe

    assert transcribe.timeout_for(10_000) == transcribe.TIMEOUT_FLOOR_SECONDS
    assert transcribe.timeout_for(10_000) < transcribe.timeout_for(90 * 60 * 1000)


def test_a_file_that_cannot_be_measured_gets_the_ceilings_budget():
    """Null is the ceiling, not the floor.

    A container that does not say how long it is may still be ninety
    minutes — the byte cap does not bound it, which is Stage 16's whole
    finding. Being generous to a file nobody can measure costs a worker
    that is already reclaimable; being stingy kills work that was going
    to succeed.
    """
    from lifepilot_api import storage
    from meetings import transcribe

    assert transcribe.timeout_for(None) == transcribe.timeout_for(
        storage.MAX_DURATION_MS
    )
    assert transcribe.timeout_for(0) == transcribe.timeout_for(
        storage.MAX_DURATION_MS
    )


def test_a_handler_gives_up_before_the_queue_gives_up_on_it():
    """The ordering nobody could see, because it spans three modules.

    If the queue's window were the shorter of the two, a transcription
    still inside its own budget would be reclaimed and run a second
    time — which is Stage 43's defect arriving from the other
    direction. So the handler's own timeout has to fire first, with room
    to spare for the failure to be recorded.
    """
    from jobs import queue
    from jobs.models import Kind
    from lifepilot_api import storage
    from meetings import transcribe

    budget = transcribe.timeout_for(storage.MAX_DURATION_MS)
    window = queue.stale_after(Kind.TRANSCRIPTION)

    assert budget < window, (
        f"a transcription may take {budget}s and the queue reclaims it "
        f"after {window}s, so the queue would start a second run while "
        "the first was still inside its own timeout"
    )


def test_the_provider_measures_the_file_it_is_about_to_read(monkeypatch, tmp_path):
    """The wiring, which the arithmetic above would pass without.

    `timeout_for` can be right and called by nobody. The provider is
    holding the file, so it measures it rather than taking anybody's
    word — the same reason Stage 16 reads `moov/mvhd` instead of
    trusting the uploader.
    """
    import struct

    from meetings import transcribe

    def mp4(seconds: int) -> bytes:
        body = bytes(4) + struct.pack(">II", 0, 0)
        body += struct.pack(">II", 1000, seconds * 1000) + bytes(60)
        mvhd = struct.pack(">I", 8 + len(body)) + b"mvhd" + body
        moov = struct.pack(">I", 8 + len(mvhd)) + b"moov" + mvhd
        return struct.pack(">I", 16) + b"ftyp" + b"M4A " + b"isom" + moov

    asked: dict = {}

    engine = transcribe.LocalWhisper()
    monkeypatch.setattr(engine, "_binary", lambda: "whisper")

    def record(binary, audio, workspace, language, *, timeout):
        asked["timeout"] = timeout
        raise transcribe.NothingSpoken("stop here; the budget is the subject")

    monkeypatch.setattr(engine, "_run", record)

    import io

    import pytest as _pytest

    with _pytest.raises(transcribe.NothingSpoken):
        engine.listen(
            io.BytesIO(mp4(40 * 60)), content_type="audio/mp4", language="sw"
        )

    assert asked["timeout"] == transcribe.timeout_for(40 * 60 * 1000), (
        "the provider did not size its budget from the file it was given"
    )


# --- Release 2 Phase P: what the list is narrowed to, and what it adds up to


class TestTheSummary:
    """`GET /recordings/summary/` — §3's four figures.

    What is being protected is that they are the **server's**: the app
    shows them above a list it holds one page of, and a screen that added
    up what it had been sent would be a screen whose totals changed as
    somebody scrolled.
    """

    def test_an_empty_account_gets_four_zeroes(self, meetings):
        answer = meetings.get(f"{RECORDINGS}summary/")

        assert answer.status_code == 200
        body = answer.json()
        assert body["total"] == 0
        assert body["total_duration_ms"] == 0
        assert body["awaiting_transcription"] == 0
        assert body["completed"] == 0

    def test_it_counts_every_meeting_and_sums_the_lengths(self, meetings):
        a_recording(meetings, duration_ms=A_MINUTE)
        a_recording(meetings, duration_ms=2 * A_MINUTE)

        body = meetings.get(f"{RECORDINGS}summary/").json()

        assert body["total"] == 2
        assert body["total_duration_ms"] == 3 * A_MINUTE

    def test_stored_audio_with_no_transcript_is_awaiting(self, meetings):
        with_audio(meetings)

        body = meetings.get(f"{RECORDINGS}summary/").json()

        assert body["awaiting_transcription"] == 1
        assert body["completed"] == 0

    def test_a_transcribed_meeting_moves_from_awaiting_to_completed(
        self, meetings, heard
    ):
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)

        body = meetings.get(f"{RECORDINGS}summary/").json()

        assert body["awaiting_transcription"] == 0
        assert body["completed"] == 1

    def test_it_takes_no_filter_parameters(self, meetings):
        """A total that moved when somebody typed would not be a total.

        Asserted rather than assumed, because adding a `search` clause
        here is exactly the kind of helpfulness that would look right in
        a diff.
        """
        a_recording(meetings, title="Board meeting")
        a_recording(meetings, title="Something else")

        narrowed = meetings.get(f"{RECORDINGS}summary/?search=Board&status=draft")

        assert narrowed.json()["total"] == 2

    def test_the_breakdown_agrees_with_every_row_in_the_list(
        self, meetings, heard
    ):
        """The gate on §3's own promise.

        The four figures and the chips on the filter sheet are two readings
        of the same rows, and this is the test that fails if they stop
        agreeing.
        """
        a_recording(meetings)
        with_audio(meetings)
        transcribed(meetings, with_audio(meetings))

        rows = meetings.get(f"{RECORDINGS}?limit=100").json()["results"]
        counted: dict[str, int] = {}
        for row in rows:
            counted[row["status"]] = counted.get(row["status"], 0) + 1

        by_status = meetings.get(f"{RECORDINGS}summary/").json()["by_status"]

        assert {k: v for k, v in by_status.items() if v} == counted


class TestFilteringByStatus:
    """`?status=` — §3, and the gate on `_status_clause`.

    `meetings.status.of` derives a status one row at a time; the list
    endpoint has to do it in SQL. Two expressions of one rule, and this is
    what makes the duplication safe rather than careful.
    """

    def test_every_status_returns_exactly_the_rows_that_show_it(
        self, meetings, heard
    ):
        """The whole point of the class.

        Builds one meeting in each of the states a client can reach, then
        asks for each status in turn and compares the ids against what the
        payload itself says.
        """
        a_recording(meetings)  # registered, nothing captured
        with_audio(meetings)  # stored, untranscribed
        transcribed(meetings, with_audio(meetings))

        archived_id = with_audio(meetings)
        meetings.patch(
            f"{RECORDINGS}{archived_id}/", {"archived": True}, format="json"
        )

        drafting = a_recording(meetings)
        meetings.patch(
            f"{RECORDINGS}{drafting}/",
            {"capture_state": "draft"},
            format="json",
        )

        recording_now = a_recording(meetings)
        meetings.patch(
            f"{RECORDINGS}{recording_now}/",
            {"capture_state": "recording"},
            format="json",
        )

        rows = meetings.get(f"{RECORDINGS}?limit=100").json()["results"]
        assert len({row["status"] for row in rows}) > 1, "nothing to compare"

        for status in meeting_statuses():
            expected = sorted(
                row["id"] for row in rows if row["status"] == status
            )
            answer = meetings.get(f"{RECORDINGS}?limit=100&status={status}")
            assert answer.status_code == 200, answer.json()
            found = sorted(row["id"] for row in answer.json()["results"])

            assert found == expected, f"{status} disagrees with the payload"

    def test_asking_for_the_bin_shows_the_bin(self, meetings):
        """`status=deleted` without `include_deleted` is a contradiction,
        and the answer is the rows rather than an empty list."""
        recording_id = a_recording(meetings)
        meetings.delete(f"{RECORDINGS}{recording_id}/")

        answer = meetings.get(f"{RECORDINGS}?status=deleted")

        assert [row["id"] for row in answer.json()["results"]] == [recording_id]

    def test_a_status_that_does_not_exist_is_refused_in_the_readers_language(
        self, meetings
    ):
        answer = meetings.get(
            f"{RECORDINGS}?status=finished", HTTP_ACCEPT_LANGUAGE="sw"
        )

        assert answer.status_code == 400
        # Field-keyed, which is what `refusal` answers with: the parameter
        # that was wrong is named, and the sentence is in the language the
        # request asked for.
        said = answer.json()["status"][0]
        assert "finished" in said
        assert said == refusals.written(
            "meetings.status.unknown",
            "sw",
            status="finished",
            options=", ".join(meeting_statuses()),
        )

    def test_the_narrower_transcription_filter_still_works(
        self, meetings, heard
    ):
        """A client from before this phase asks `transcription_state`, and
        it is a different question: *has anything listened*, not *what
        state is this meeting in*."""
        transcribed(meetings, with_audio(meetings))
        with_audio(meetings)

        answer = meetings.get(f"{RECORDINGS}?transcription_state=done")

        assert answer.json()["count"] == 1


class TestFilteringByWhenItHappened:
    """`?started_after=` and `?started_before=` — §3.

    Both bounds are whole days against `started_at`, which is when the
    meeting happened. `created_at` is when its row was written, and that is
    an audit fact nobody filters a list by.
    """

    def test_both_bounds_include_their_own_day(self, meetings):
        early = a_recording(
            meetings, started_at="2026-03-01T09:00:00Z", duration_ms=A_MINUTE
        )
        middle = a_recording(
            meetings, started_at="2026-03-05T23:30:00Z", duration_ms=A_MINUTE
        )
        late = a_recording(
            meetings, started_at="2026-03-09T00:30:00Z", duration_ms=A_MINUTE
        )

        answer = meetings.get(
            f"{RECORDINGS}?started_after=2026-03-05&started_before=2026-03-09"
        )
        found = {row["id"] for row in answer.json()["results"]}

        assert middle in found
        assert late in found, "the last day is inclusive, not up-to"
        assert early not in found

    def test_a_date_that_is_not_a_date_is_refused_rather_than_ignored(
        self, meetings
    ):
        answer = meetings.get(f"{RECORDINGS}?started_after=last-tuesday")

        assert answer.status_code == 400
        # The transactions list's own parser and the transactions list's
        # own refusal: a second spelling of *that is not a date* is a
        # second thing to translate.
        assert "started_after" in answer.json()

    def test_total_count_still_describes_the_whole_account(self, meetings):
        """What tells *nothing matches this filter* apart from *no
        meetings yet* — two different empty screens."""
        a_recording(meetings, started_at="2026-03-01T09:00:00Z")

        body = meetings.get(f"{RECORDINGS}?started_after=2027-01-01").json()

        assert body["count"] == 0
        assert body["total_count"] == 1


class TestSearchingATranscript:
    """`GET .../transcript/?search=` — §8.

    A segment is encrypted at rest, so this cannot be a `WHERE` clause and
    the matching happens after decryption. What is protected here is that a
    hit keeps its own `index`, because that is how the owner corrects the
    line they just found.
    """

    def test_it_returns_only_the_lines_holding_the_words(
        self, meetings, heard
    ):
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)

        answer = meetings.get(f"{RECORDINGS}{recording_id}/transcript/?search=kikao")

        assert answer.status_code == 200
        body = answer.json()
        assert body["count"] == 1
        assert [row["text"] for row in body["results"]] == ["Tuanze kikao."]

    def test_a_hit_keeps_the_index_it_has_in_the_transcript(
        self, meetings, heard
    ):
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)

        whole = meetings.get(f"{RECORDINGS}{recording_id}/transcript/").json()
        wanted = whole["results"][1]

        found = meetings.get(
            f"{RECORDINGS}{recording_id}/transcript/?search=kikao"
        ).json()["results"][0]

        assert found["index"] == wanted["index"]

    def test_matching_ignores_case(self, meetings, heard):
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)

        answer = meetings.get(
            f"{RECORDINGS}{recording_id}/transcript/?search=HABARI"
        )

        assert answer.json()["count"] == 1

    def test_no_match_is_an_empty_page_and_not_a_refusal(
        self, meetings, heard
    ):
        """And `total_count` still says how many lines there are, which is
        what tells *no line matches* apart from *this transcript is
        empty*."""
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)

        body = meetings.get(
            f"{RECORDINGS}{recording_id}/transcript/?search=zzzz"
        ).json()

        assert body["count"] == 0
        assert body["results"] == []
        assert body["total_count"] == 2

    def test_the_whole_transcript_is_searched_and_not_the_page(
        self, meetings, heard
    ):
        """A search that only looked at the page somebody was on would miss
        the line they were looking for and say it does not exist."""
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)

        body = meetings.get(
            f"{RECORDINGS}{recording_id}/transcript/?search=kikao&limit=1"
        ).json()

        # The hit is the second line, and the page holds one.
        assert body["count"] == 1
        assert body["results"][0]["text"] == "Tuanze kikao."


def meeting_statuses():
    """Every status `of()` can return. Read from the module, not listed."""
    from meetings import status as meeting_status

    return meeting_status.STATUSES


# --- Release 2 Phase Q, §10: searching everything a meeting holds --------


class TestSearchingEverything:
    """`GET /recordings/search/`.

    What is being protected is the thing a search must never get wrong:
    **answering *not found* about a meeting that is there.** Everything
    except the title is encrypted, so the matching happens in Python after
    decryption — which makes the ceilings real, and makes `complete` part
    of the contract rather than a diagnostic.
    """

    def test_an_empty_query_is_not_a_refusal(self, meetings):
        """An empty search box is the state every search screen starts in,
        and a 400 would make every client special-case it."""
        answer = meetings.get(f"{RECORDINGS}search/?q=")

        assert answer.status_code == 200
        body = answer.json()
        assert body["results"] == []
        assert body["complete"] is True

    def test_it_finds_a_meeting_by_its_title(self, meetings):
        a_recording(meetings, title="Board meeting")
        a_recording(meetings, title="Something else")

        body = meetings.get(f"{RECORDINGS}search/?q=board").json()

        assert body["count"] == 1
        assert body["results"][0]["where"] == ["title"]

    def test_and_by_what_was_said_in_it(self, meetings, heard):
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)

        body = meetings.get(f"{RECORDINGS}search/?q=kikao").json()

        assert body["count"] == 1
        assert "transcript" in body["results"][0]["where"]
        assert body["results"][0]["excerpt"] == "Tuanze kikao."

    def test_and_by_what_it_decided(self, meetings, heard):
        """§10's *decisions*. The item's words are encrypted, so this is
        the half that cannot be a `WHERE` clause."""
        # A transcript that **announces** things, so the extractive
        # drafter has something to find. The default fake says *"habari za
        # asubuhi"*, which is a greeting and not a decision — so without
        # this these tests skipped, and a test that skips reads as
        # coverage and is not.
        from meetings import segments as segment_rules

        heard["transcribed"] = segment_rules.normalise(
            [
                (0, 2_500, "Next item, the budget.", ""),
                (2_500, 5_000, "We agreed to cut the budget.", ""),
                (5_000, 7_500, "Action for Juma to send the quotation.", ""),
            ],
            language="en",
        )

        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)
        drafted = meetings.post(f"{RECORDINGS}{recording_id}/minutes/")
        assert drafted.status_code in (200, 202), drafted.json()

        found = meetings.get(f"{RECORDINGS}{recording_id}/minutes/").json()
        word = found["items"][0]["text"].split()[0].lower()
        body = meetings.get(f"{RECORDINGS}search/?q={word}").json()

        assert body["count"] >= 1

    def test_and_by_a_speaker_the_owner_named(self, meetings, heard):
        # A transcript with labelled voices: the default fake produces
        # none, and there is no speaker to name in a transcript that does
        # not tell them apart.
        from meetings import segments as segment_rules

        heard["transcribed"] = segment_rules.normalise(
            [
                (0, 2_500, "Habari za asubuhi.", "1"),
                (2_500, 5_000, "Tuanze kikao.", "2"),
            ],
            language="sw",
        )

        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)
        named = meetings.put(
            f"{RECORDINGS}{recording_id}/speakers/1/",
            {"name": "Asha"},
            format="json",
        )
        assert named.status_code in (200, 201), named.json()

        body = meetings.get(f"{RECORDINGS}search/?q=asha").json()

        assert body["count"] == 1
        assert "speakers" in body["results"][0]["where"]

    def test_a_second_word_narrows(self, meetings, heard):
        """The rule the notepad already has, and the only behaviour a
        person expects from typing another word."""
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)

        one = meetings.get(f"{RECORDINGS}search/?q=kikao").json()
        two = meetings.get(f"{RECORDINGS}search/?q=kikao%20zzzz").json()

        assert one["count"] == 1
        assert two["count"] == 0

    def test_terms_may_match_in_different_parts(self, meetings, heard):
        """*"Asha budget"* means the meeting where Asha talked about the
        budget, and nobody knows or cares which field each word is in."""
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)
        meetings.patch(
            f"{RECORDINGS}{recording_id}/", {"title": "Habari"}, format="json"
        )

        body = meetings.get(f"{RECORDINGS}search/?q=habari%20kikao").json()

        assert body["count"] == 1
        assert set(body["results"][0]["where"]) >= {"title", "transcript"}

    def test_a_rejected_item_is_never_searched(self, meetings, heard):
        """Somebody read it and said it was wrong. Returning a meeting
        because of it would be the product arguing with them."""
        # A transcript that **announces** things, so the extractive
        # drafter has something to find. The default fake says *"habari za
        # asubuhi"*, which is a greeting and not a decision — so without
        # this these tests skipped, and a test that skips reads as
        # coverage and is not.
        from meetings import segments as segment_rules

        heard["transcribed"] = segment_rules.normalise(
            [
                (0, 2_500, "Next item, the budget.", ""),
                (2_500, 5_000, "We agreed to cut the budget.", ""),
                (5_000, 7_500, "Action for Juma to send the quotation.", ""),
            ],
            language="en",
        )

        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)
        meetings.post(f"{RECORDINGS}{recording_id}/minutes/")
        found = meetings.get(f"{RECORDINGS}{recording_id}/minutes/").json()
        item = found["items"][0]
        word = item["text"].split()[0].lower()
        meetings.patch(
            f"/api/v1/minutes/{found['id']}/",
            {"items": [{"id": item["id"], "review": "rejected"}]},
            format="json",
        )

        body = meetings.get(f"{RECORDINGS}search/?q={word}").json()
        wheres = [
            one for row in body["results"] for one in row["where"]
        ]
        assert "decisions" not in wheres and "actions" not in wheres

    def test_one_character_is_not_a_term(self, meetings):
        """It matches almost everything and tells somebody nothing."""
        a_recording(meetings, title="Board meeting")

        body = meetings.get(f"{RECORDINGS}search/?q=a").json()

        assert body["results"] == []
        assert body["query"] == ""

    def test_it_says_when_it_stopped_looking(self, meetings, monkeypatch):
        """`complete` is the contract. A search that quietly read half an
        account and said *not found* would be wrong in the only way that
        matters."""
        from api.recordings import RecordingSearch

        a_recording(meetings, title="Board meeting")
        a_recording(meetings, title="Board papers")
        monkeypatch.setattr(RecordingSearch, "MAX_MEETINGS", 1)

        body = meetings.get(f"{RECORDINGS}search/?q=board").json()

        assert body["considered"] == 1
        assert body["complete"] is False

    def test_a_filter_makes_it_cheaper_and_more_complete(self, meetings):
        a_recording(meetings, title="Board meeting", language_hint="sw")
        a_recording(meetings, title="Board papers", language_hint="en")

        body = meetings.get(
            f"{RECORDINGS}search/?q=board&language_hint=sw"
        ).json()

        assert body["count"] == 1
        assert body["considered"] == 1

    def test_an_unknown_language_is_refused(self, meetings):
        answer = meetings.get(f"{RECORDINGS}search/?q=board&language_hint=xx")

        assert answer.status_code == 400
        assert "language_hint" in answer.json()


class TestFilteringByOutstandingActions:
    """§10's *outstanding action items*, which the database can answer.

    An action's **words** are encrypted and its **state** is not, which is
    what makes this one a `WHERE` clause where the search above cannot be.
    """

    def test_it_finds_a_meeting_with_an_open_action(self, meetings, heard):
        # A transcript that **announces** things, so the extractive
        # drafter has something to find. The default fake says *"habari za
        # asubuhi"*, which is a greeting and not a decision — so without
        # this these tests skipped, and a test that skips reads as
        # coverage and is not.
        from meetings import segments as segment_rules

        heard["transcribed"] = segment_rules.normalise(
            [
                (0, 2_500, "Next item, the budget.", ""),
                (2_500, 5_000, "We agreed to cut the budget.", ""),
                (5_000, 7_500, "Action for Juma to send the quotation.", ""),
            ],
            language="en",
        )

        with_audio(meetings)  # no minutes at all
        recording_id = with_audio(meetings)
        transcribed(meetings, recording_id)
        meetings.post(f"{RECORDINGS}{recording_id}/minutes/")

        found = meetings.get(f"{RECORDINGS}{recording_id}/minutes/").json()
        actions = [
            one for one in found.get("items", []) if one["kind"] == "action"
        ]
        body = meetings.get(f"{RECORDINGS}?open_actions=1").json()

        assert [row["id"] for row in body["results"]] == [recording_id]

    def test_a_meeting_with_none_is_not_in_it(self, meetings):
        a_recording(meetings)

        body = meetings.get(f"{RECORDINGS}?open_actions=1").json()

        assert body["results"] == []
        assert body["total_count"] == 1

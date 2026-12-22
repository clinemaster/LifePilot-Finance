"""What a meeting says is encrypted at rest, and what is not says why.

Phase 2 Stage 15, closing risk **R49**. Six stages ago Module C started
storing the most sensitive text in the product — everything anybody in a
room happened to say — in the clear, and `CLAUDE.md` recorded that as a
risk rather than a defect because the alternative had a cost nobody had
weighed yet.

The cost turned out to be small: **nothing searches a transcript**, which
is the only thing that kept a note's body readable (D128). So the
transcript, the reviewer's summary, every extracted statement and every
responsible name go through `lifepilot_api.fieldcrypt` now, the same
envelope a document number has used since Stage 2.

## What these tests hold

**That the text is not in the database.** Asserted against the raw column
rather than the API: an endpoint that decrypts correctly proves nothing
about what is on disk, and what is on disk is the whole point.

**That a server with no key keeps nothing.** The third time this product
has given that answer, and the one most likely to be softened by somebody
who finds it inconvenient in a test.

**That every content field is classified.** The gate, and the test that
would have caught R49 in Stage 9: it walks the `meetings` models for text
columns and fails on one that is neither encrypted nor named here as
deliberately clear. A field added later has to be classified.

**That an old row still reads.** The migration is additive, so rows
written before it keep their plaintext column and the readers fall back to
it. Without that, this release would have made every existing transcript
unreadable — which is a worse failure than the one it fixes.
"""

from __future__ import annotations

import pytest
from rest_framework.test import APIClient

RECORDINGS = "/api/v1/recordings/"
A_MINUTE = 60_000

#: A real ISO-BMFF header, so the store's content check passes.
M4A = b"\x00\x00\x00\x20ftypM4A \x00\x00\x02\x00isomiso2" + b"\x00" * 64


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
def keyless(tmp_path, ledger_path, settings_override):
    """A store that works and a server with no field key at all."""
    from lifepilot_api import storage as module

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS="",
    ):
        yield module


@pytest.fixture
def meetings(api, store):
    return api


def a_recording(client) -> int:
    created = client.post(
        RECORDINGS,
        {
            "consent_acknowledged": True,
            "duration_ms": 25 * A_MINUTE,
            "language_hint": "mixed",
            "title": "Board meeting",
        },
        format="json",
    )
    assert created.status_code == 201, created.json()
    recording_id = created.json()["id"]

    ticket = client.post(
        f"{RECORDINGS}{recording_id}/audio/",
        {
            "content_type": "audio/mp4",
            "byte_size": len(M4A),
            "duration_ms": 25 * A_MINUTE,
        },
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()
    APIClient().put(
        ticket.json()["upload_url"], data=M4A, content_type="audio/mp4"
    )
    assert (
        client.post(f"{RECORDINGS}{recording_id}/audio/confirm/").status_code
        == 200
    )
    return recording_id


#: What the fake provider hears.
#:
#: The same five lines `tests/test_api_minutes.py` uses, because the
#: extractive drafter has to find a decision, an action and a concern in
#: them — a transcript with nothing in it drafts nothing, and this file
#: needs items to check are encrypted.
SAID = [
    (0, 4_000, "Habari za asubuhi, tuanze kikao."),
    (4_000, 9_000, "So we agreed to use the Ubungo supplier."),
    (9_000, 14_000, "Action for Juma to send the quotation."),
    (14_000, 19_000, "The problem is the permit may not arrive in time."),
    (19_000, 23_000, "Asanteni sana, tuonane wiki ijayo."),
]


@pytest.fixture
def transcriber(monkeypatch):
    """A provider that hears `SAID`, registered in the seam's own map.

    Naming it in the setting is not enough: `transcribe.provider()` fails
    loudly on a name it does not know, which is the seam's whole point.
    """
    from meetings import segments, transcribe

    class Heard:
        name = "fake"
        sends_file_offsite = False

        def listen(self, handle, *, content_type, language):
            handle.read()
            return segments.normalise(
                [(start, end, text, "") for start, end, text in SAID],
                language="sw",
            )

    monkeypatch.setitem(transcribe.PROVIDERS, "fake", Heard)
    return Heard


def transcribed(client, settings_override) -> int:
    """A recording with a transcript, asserted rather than assumed.

    `POST /transcribe/` answers 202 whether or not the job it queued
    succeeded — the job's failure lives on the job row — so a helper that
    only checked the status would hand back a recording with no
    transcript and let the real assertion fail somewhere confusing. That
    happened once while this file was being written.
    """
    from meetings.models import Transcript

    recording_id = a_recording(client)
    with settings_override(LIFEPILOT_TRANSCRIPTION_PROVIDER="fake"):
        asked = client.post(f"{RECORDINGS}{recording_id}/transcribe/")
    assert asked.status_code in (200, 202), asked.json()
    assert Transcript.objects.filter(
        recording_id=recording_id
    ).exists(), "the transcription job did not produce a transcript"
    return recording_id


# --- what is on disk ------------------------------------------------------


def test_a_transcript_is_not_in_the_database_in_the_clear(
    meetings, transcriber, settings_override
):
    """The whole stage, in one assertion.

    Read from the column rather than through the endpoint: an endpoint
    that decrypts correctly says nothing about what somebody with the
    database file can read.
    """
    from meetings.models import TranscriptSegment

    transcribed(meetings, settings_override)

    rows = list(TranscriptSegment.objects.all())
    assert rows, "the fake provider produced no segments"

    for row in rows:
        assert row.text == "", "a segment kept its plaintext"
        assert bytes(row.text_cipher), "a segment has no cipher"
        assert row.text_key_id, "a segment does not say which key"


def test_and_it_reads_back_exactly(meetings, transcriber, settings_override):
    """Encrypted and still the same words, through the API a client uses."""
    from meetings.models import TranscriptSegment

    recording_id = transcribed(meetings, settings_override)

    served = meetings.get(f"{RECORDINGS}{recording_id}/transcript/")
    assert served.status_code == 200, served.json()

    said = [one["text"] for one in served.json()["results"]]
    assert said and all(said)

    from meetings import encrypted

    stored = [
        encrypted.said(row)
        for row in TranscriptSegment.objects.order_by("index")
    ]
    assert said == stored


def test_the_minutes_and_their_items_are_not_in_the_clear(
    meetings, transcriber, settings_override
):
    from meetings.models import Minutes, MinutesItem

    recording_id = transcribed(meetings, settings_override)
    asked = meetings.post(f"{RECORDINGS}{recording_id}/minutes/")
    assert asked.status_code in (200, 202), asked.json()

    minutes = Minutes.across_accounts.get()
    items = list(MinutesItem.objects.all())
    assert items, "the drafter produced no items"

    # The body is empty until a reviewer writes one, so it is checked
    # after an edit below. The items are written by the drafter.
    for item in items:
        assert item.text == "", "an item kept its plaintext"
        assert bytes(item.text_cipher)
        assert item.responsible_name == "", "a name kept its plaintext"

    assert minutes.body == ""


def test_a_reviewers_summary_is_not_in_the_clear(
    meetings, transcriber, settings_override
):
    from meetings.models import Minutes

    recording_id = transcribed(meetings, settings_override)
    assert meetings.post(
        f"{RECORDINGS}{recording_id}/minutes/"
    ).status_code in (200, 202)
    minutes_id = meetings.get(
        f"{RECORDINGS}{recording_id}/minutes/"
    ).json()["id"]

    written = "We agreed the bridge budget.\n\n- and the date\n"
    edited = meetings.patch(
        f"/api/v1/minutes/{minutes_id}/", {"body": written}, format="json"
    )
    assert edited.status_code == 200, edited.json()

    # The layout is kept exactly, which is Stage 10's rule and the reason
    # `fieldcrypt.encrypt` learned not to normalise.
    assert edited.json()["body"] == written

    row = Minutes.across_accounts.get()
    assert row.body == ""
    assert bytes(row.body_cipher)


def test_a_corrected_segment_is_stored_encrypted(meetings, transcriber, settings_override):
    from meetings.models import TranscriptSegment

    recording_id = transcribed(meetings, settings_override)
    transcript_id = meetings.get(
        f"{RECORDINGS}{recording_id}/transcript/"
    ).json()["transcript"]["id"]

    fixed = meetings.patch(
        f"/api/v1/transcripts/{transcript_id}/segments/0/",
        {"text": "Corrected by a person."},
        format="json",
    )
    assert fixed.status_code == 200, fixed.json()
    assert fixed.json()["text"] == "Corrected by a person."

    row = TranscriptSegment.objects.get(index=0)
    assert row.text == ""
    assert bytes(row.text_cipher)


# --- a server with no key -------------------------------------------------


def test_a_server_with_no_key_will_not_keep_a_transcript(
    api, keyless, transcriber, settings_override
):
    """A failure, not a quiet plaintext fallback.

    The same answer the document-number path and the OCR path give, and
    the one most likely to be softened by somebody who finds it
    inconvenient.
    """
    from jobs.models import Kind, ProcessingJob, State
    from meetings.models import TranscriptSegment

    recording_id = a_recording(api)
    with settings_override(LIFEPILOT_TRANSCRIPTION_PROVIDER="fake"):
        asked = api.post(f"{RECORDINGS}{recording_id}/transcribe/")

    assert asked.status_code in (200, 202, 409), asked.json()

    # Nothing was kept, which is the point.
    assert TranscriptSegment.objects.count() == 0

    job = (
        ProcessingJob.across_accounts.filter(kind=Kind.TRANSCRIPTION)
        .order_by("-requested_at")
        .first()
    )
    assert job is not None

    # The inline runner may leave the row queued for a retry rather than
    # failed outright — `max_attempts` is the queue's business. What this
    # test is about is that the failure is **worded** and that no
    # plaintext survived, so it asserts the code wherever the attempt
    # recorded one.
    assert job.attempts >= 1
    assert job.failure_code == "meetings.transcript.unstorable", job.state


def test_the_refusal_is_worded_in_both_languages():
    from lifepilot import refusals

    entry = refusals.CATALOGUE["meetings.transcript.unstorable"]
    assert entry[refusals.ENGLISH]
    assert entry[refusals.SWAHILI]
    assert entry[refusals.ENGLISH] != entry[refusals.SWAHILI]


# --- an old row still reads -----------------------------------------------


def test_a_row_written_before_the_migration_still_reads(
    meetings, transcriber, settings_override
):
    """The fallback, which is what makes the change additive.

    Without it this release would have made every existing transcript
    unreadable, which is a worse failure than the one it fixes.
    """
    from meetings import encrypted
    from meetings.models import TranscriptSegment

    recording_id = transcribed(meetings, settings_override)

    # Put one row back the way Stage 9 would have written it.
    TranscriptSegment.objects.filter(index=0).update(
        text="What a Stage 9 row looked like.",
        text_cipher=b"",
        text_key_id="",
    )

    row = TranscriptSegment.objects.get(index=0)
    assert encrypted.said(row) == "What a Stage 9 row looked like."

    served = meetings.get(f"{RECORDINGS}{recording_id}/transcript/")
    first = served.json()["results"][0]
    assert first["text"] == "What a Stage 9 row looked like."


def test_the_command_encrypts_what_predates_it(meetings, transcriber, settings_override, capsys):
    from django.core.management import call_command

    from meetings.models import TranscriptSegment

    transcribed(meetings, settings_override)
    TranscriptSegment.objects.filter(index=0).update(
        text="Older than Stage 15.", text_cipher=b"", text_key_id=""
    )

    call_command("encrypt_meeting_text")

    row = TranscriptSegment.objects.get(index=0)
    assert row.text == ""
    assert bytes(row.text_cipher)

    from meetings import encrypted

    assert encrypted.said(row) == "Older than Stage 15."
    assert "Encrypted 1 row" in capsys.readouterr().out


def test_the_command_reports_without_changing_anything(
    meetings, transcriber, settings_override, capsys
):
    from django.core.management import call_command

    from meetings.models import TranscriptSegment

    transcribed(meetings, settings_override)
    TranscriptSegment.objects.filter(index=0).update(
        text="Older than Stage 15.", text_cipher=b"", text_key_id=""
    )

    call_command("encrypt_meeting_text", "--dry-run")

    assert TranscriptSegment.objects.get(index=0).text == "Older than Stage 15."
    assert "Nothing was changed" in capsys.readouterr().out


def test_the_check_fails_while_plaintext_is_left(
    meetings, transcriber, settings_override
):
    """The deployment gate, like the backfill's and the retention sweep's."""
    from django.core.management import call_command
    from django.core.management.base import CommandError

    from meetings.models import TranscriptSegment

    transcribed(meetings, settings_override)
    TranscriptSegment.objects.filter(index=0).update(
        text="Older than Stage 15.", text_cipher=b"", text_key_id=""
    )

    with pytest.raises(CommandError, match="still in the clear"):
        call_command("encrypt_meeting_text", "--check")


def test_the_check_passes_on_a_migrated_database(
    meetings, transcriber, settings_override, capsys
):
    from django.core.management import call_command

    transcribed(meetings, settings_override)

    call_command("encrypt_meeting_text", "--check")

    assert "No meeting text is stored in the clear" in capsys.readouterr().out


def test_running_it_twice_changes_nothing_the_second_time(
    meetings, transcriber, settings_override, capsys
):
    from django.core.management import call_command

    from meetings.models import TranscriptSegment

    transcribed(meetings, settings_override)
    TranscriptSegment.objects.filter(index=0).update(
        text="Older than Stage 15.", text_cipher=b"", text_key_id=""
    )

    call_command("encrypt_meeting_text")
    capsys.readouterr()
    call_command("encrypt_meeting_text")

    assert "Nothing to do" in capsys.readouterr().out


# --- the gate -------------------------------------------------------------

#: What each model is called in the tables below.
#:
#: One map, read by both gates. It was written out twice until Release 2
#: Phase M, and the second copy was what failed when that phase added
#: three tables -- with a `KeyError` on a model name rather than a
#: sentence naming the columns nobody had classified. A gate whose own
#: failure is unreadable is a gate somebody will be tempted to delete.
SHORT_NAMES = {
    "Recording": "recording",
    "Transcript": "transcript",
    "TranscriptSegment": "segment",
    "Minutes": "minutes",
    "MinutesItem": "item",
    # Release 2 Phase M.
    "SegmentRevision": "revision",
    "SpeakerAlias": "speaker",
    "LiveSession": "live",
    # Release 2 Phase Q.
    "MeetingNote": "kept",
}

#: Text columns in `meetings` that are deliberately **not** encrypted,
#: each with the reason. The gate below reads this.
IN_THE_CLEAR = {
    "recording.title": (
        "a title is in the clear everywhere in this product — a document's, "
        "a note's — and encrypting one here would be inconsistent rather "
        "than safer"
    ),
    "recording.content_type": "a media type, which is not what was said",
    "recording.checksum_sha256": "a hash of bytes nobody can read from it",
    "recording.storage_key": "where the audio is, which is not what it says",
    "recording.language_hint": "a two-letter code the user chose",
    "recording.upload_state": "a state from a closed list",
    "recording.transcription_state": "a state from a closed list",
    "recording.source": "`device` or `upload`, from a closed list",
    "transcript.language": "what the provider heard it as",
    "transcript.provider": "which engine produced it, never a credential",
    "segment.speaker_label": (
        "`S1` names nobody, which is why Stage 9 refused to try to resolve "
        "one — an identifier rather than content"
    ),
    "minutes.state": "a state from a closed list",
    "minutes.provider": "which engine drafted it, never a credential",
    "minutes.model": "which model drafted it, never a credential",
    "minutes.language": "a two-letter language code, not content",
    "item.kind": "decision, action or risk — a value from a closed list",
    "item.state": "a state from a closed list",
    # Release 2 Phase M.
    "recording.description": (
        "the owner's own words about their own meeting, which is the same "
        "kind of value as the title above it — encrypting one and not the "
        "other would be inconsistent rather than safer, and a note's body "
        "is in the clear by D128 for a related reason. What this is *not* "
        "is a transcript: nothing a third party said reaches it"
    ),
    "recording.capture_state": "a state from a closed list",
    "revision.source": "`machine` or `person`, from a closed list",
    "speaker.label": (
        "the provider's own `S1`, which names nobody — the same reasoning "
        "as `segment.speaker_label`, and it is the join between this row "
        "and the segments"
    ),
    "live.state": "a state from a closed list",
    "live.provider": "which engine was asked, never a credential",
    "live.client_reference_id": (
        "an opaque identifier this server generated to reconcile a bill "
        "against — it holds nothing about the meeting, and is in the "
        "clear because the provider's usage log has it too"
    ),
    "live.failure_code": "a refusal code from this product's own catalogue",
    # Release 2 Phase Q.
    "item.priority": (
        "low, normal or high — a value from a closed list, and one no "
        "provider may set: `minutes.resolve` discards a priority a draft "
        "arrives with, so a value here was put there by the owner"
    ),
    "item.review": (
        "pending, confirmed or rejected — a value from a closed list. It "
        "says whether a person has *checked* an item and holds nothing "
        "about what the item says, which is the whole point of it being a "
        "second column beside `state`"
    ),
    "kept.keep": (
        "summary, items or excerpt — which of the three things was filed "
        "into the Notepad. A value from a closed list, and the note it "
        "points at is the Notepad's own row under the Notepad's own rules"
    ),
}

#: The encrypted ones, by their plaintext column's name.
ENCRYPTED = {
    "segment.text",
    "minutes.body",
    "item.text",
    "item.responsible_name",
    # Release 2 Phase Q. The short summary beside the detailed one, the
    # description under an item's title, and the heading it is filed
    # under — all three are words the meeting said or words a reviewer
    # wrote about what it said, which is the same thing `item.text` is.
    #
    # The topic label is the one worth a second's thought: it is short and
    # it is a heading, which makes it look like metadata. It is not.
    # *"Disciplinary hearing"* as a heading says as much about a room as
    # the sentences underneath it.
    "minutes.summary",
    "item.detail",
    "item.topic",
}

#: Encrypted columns with **no** plaintext column beside them.
#:
#: Release 2 Phase M. The four above are `*_cipher` plus a legacy
#: plaintext column kept because Rule 4 does not drop one -- these two
#: tables were born after Stage 15, so there has never been a plaintext
#: row to fall back to and there is no column for one.
#:
#: Named here rather than left out, because *absent from a table of text
#: columns* and *deliberately encrypted* look identical to a gate that
#: only walks `CharField` and `TextField`.
ENCRYPTED_WITHOUT_PLAINTEXT = {
    "revision.text_cipher": "what a sentence in a meeting used to say",
    "speaker.name_cipher": (
        "what the owner calls one of the voices — a person's name, and "
        "often somebody who has never used this product"
    ),
}


def test_the_new_tables_keep_no_plaintext_column():
    """Phase M's two encrypted tables have a cipher and nothing else.

    The thing this catches is a well-meant addition: somebody adding a
    `text` column beside `text_cipher` "for the legacy path" on a table
    that has no legacy, which would be a plaintext copy of a meeting's
    words with nothing to migrate away from.
    """
    from django.apps import apps

    for label, reason in ENCRYPTED_WITHOUT_PLAINTEXT.items():
        short, cipher = label.split(".")
        model = next(
            one
            for one in apps.get_app_config("meetings").get_models()
            if SHORT_NAMES[one.__name__] == short
        )
        names = {field.name for field in model._meta.get_fields()}

        assert cipher in names, label
        assert cipher.replace("_cipher", "") not in names, (
            f"{label} gained a plaintext column beside its cipher: {reason}"
        )


def test_every_text_column_in_meetings_is_classified():
    """The test that would have caught R49 in Stage 9.

    Walked from the models rather than listed, so it cannot agree with
    the code by construction: whatever columns exist, each one that holds
    text is either encrypted or named above with a reason.
    """
    from django.apps import apps

    found = set()
    for model in apps.get_app_config("meetings").get_models():
        short = SHORT_NAMES[model.__name__]

        for field in model._meta.get_fields():
            if not hasattr(field, "get_internal_type"):
                continue
            if field.get_internal_type() not in ("CharField", "TextField"):
                continue
            if field.name.endswith("_key_id"):
                # Which key, not what it protects.
                continue
            found.add(f"{short}.{field.name}")

    unclassified = found - ENCRYPTED - set(IN_THE_CLEAR)

    assert unclassified == set(), (
        "These columns hold text and nothing says whether they are "
        f"encrypted: {sorted(unclassified)}"
    )


def test_nothing_is_classified_that_does_not_exist():
    """A stale entry is a rule nobody is applying."""
    from django.apps import apps

    names = set()
    for model in apps.get_app_config("meetings").get_models():
        short = SHORT_NAMES[model.__name__]
        for field in model._meta.get_fields():
            if hasattr(field, "attname"):
                names.add(f"{short}.{field.name}")

    stale = (ENCRYPTED | set(IN_THE_CLEAR)) - names
    assert stale == set(), sorted(stale)


def test_every_exemption_says_why():
    for name, reason in IN_THE_CLEAR.items():
        assert len(reason) > 15, name


def test_each_encrypted_column_has_its_pair():
    """A cipher column and a key column, like the wallet's."""
    from django.apps import apps

    by_short = {
        "segment": "TranscriptSegment",
        "minutes": "Minutes",
        "item": "MinutesItem",
    }

    for name in ENCRYPTED:
        short, column = name.split(".")
        model = apps.get_model("meetings", by_short[short])
        fields = {field.name for field in model._meta.get_fields()}

        stem = "responsible" if column == "responsible_name" else column
        assert f"{stem}_cipher" in fields, name
        assert f"{stem}_key_id" in fields, name

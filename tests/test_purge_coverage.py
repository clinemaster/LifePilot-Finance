"""Leaving takes everything: one row in every table, and then none.

Phase 2 Stage 34.

## What this is for

`retention.purge_account` deletes **parents only** and lets the schema's
cascades take the rest — which is the right design, because listing the
children would be a second copy of the schema that could drift from it.
What nobody had checked is whether the cascades actually reach every
table, and one of them did not:

    ProtectedError: Cannot delete some instances of model 'Recording'
    because they are referenced through protected foreign keys:
    'Transcript.recording'. {<MinutesItem: decision #1>}

`MinutesItem.source_segment` was `on_delete=PROTECT` from Stage 10, and
Django's `PROTECT` raises **even when the citing row is itself being
deleted in the same operation**. So an account that had ever drafted
minutes could not be deleted at all, and `sweep_retention` died on the
first soft-deleted recording with minutes — taking every other account's
retention with it. `RESTRICT` is the on_delete that means what that
field's docstring always said.

The existing purge test built "one of each row" through the API, and the
API cannot draft minutes without a transcript, so the three tables that
matter here were never in it. Hence this file: it builds **one row in
every model we own**, through the ORM where the API cannot reach, purges,
and walks the models to see that nothing is left.

A test that asserted "no rows afterwards" would also pass if it had
created nothing, so the first half of the gate is that every table was
occupied before the purge.
"""

from __future__ import annotations

import pytest

JPEG = bytes.fromhex("ffd8ffe000104a46494600010100000100010000ffd9")

#: Models that are deliberately **not** emptied by a purge, with the
#: reason. Empty, and kept for the next person who finds a reason.
KEPT: dict[str, str] = {}

#: Models this file does not create a row for, with the reason. Empty:
#: every table we own is reachable, which is what makes the second half
#: of the gate meaningful.
NOT_BUILT: dict[str, str] = {}


def our_models():
    """Every model in our own apps, by label.

    The app list is derived rather than written down -- see
    `tests.conftest.our_apps`, which explains why five copies of that
    tuple was four too many.
    """
    from django.apps import apps

    from tests.conftest import our_apps

    return {
        f"{model._meta.app_label}.{model.__name__}": model
        for model in apps.get_models()
        if model._meta.app_label in our_apps()
    }


def rows(model) -> int:
    """How many rows there are, whatever the model's manager refuses."""
    manager = getattr(model, "across_accounts", None) or model._default_manager
    return manager.all().count()


@pytest.fixture
def everything(api, tmp_path, settings_override, owner_email):
    """One row in every table of ours, and the account that owns them."""
    from lifepilot_api import fieldcrypt

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
        LIFEPILOT_JOB_RUNNER="inline",
    ):
        from django.contrib.auth import get_user_model
        from django.utils import timezone
        from rest_framework.test import APIClient

        # --- accounts.User, audit.AuditEntry -------------------------
        api.get("/api/v1/transactions/")
        owner = get_user_model().objects.get(email=owner_email)

        # --- wallet.Document, DocumentFile, OcrResult ----------------
        document = api.post(
            "/api/v1/documents/",
            {"kind": "nida", "title": "National ID", "document_number": "123"},
            format="json",
        )
        assert document.status_code == 201, document.json()
        document_id = document.json()["id"]

        ticket = api.post(
            f"/api/v1/documents/{document_id}/files/",
            {"content_type": "image/jpeg", "byte_size": len(JPEG)},
            format="json",
        )
        assert ticket.status_code == 201, ticket.json()
        issued = ticket.json()

        sent = APIClient().put(
            issued["upload_url"], data=JPEG, content_type="image/jpeg"
        )
        assert sent.status_code == 201, sent.content
        assert (
            api.post(
                f"/api/v1/documents/{document_id}/files/{issued['id']}/confirm/"
            ).status_code
            == 200
        )

        from wallet.models import DocumentFile, OcrResult

        stored = DocumentFile.objects.get(pk=issued["id"])
        # The text is encrypted at rest (Stage 2), so the plain column
        # is not one of the fields — this row exists to be deleted, not
        # to be read.
        OcrResult.objects.create(
            document_file=stored,
            character_count=30,
            language="sw",
            provider="stub",
        )

        # --- wallet.DocumentShare ------------------------------------
        shared = api.post(
            f"/api/v1/documents/{document_id}/shares/",
            {"expires_in_hours": 24},
            format="json",
        )
        assert shared.status_code == 201, shared.json()

        # --- notes.Folder, Note, Tag, NoteDocument -------------------
        folder = api.post(
            "/api/v1/folders/", {"name": "Work"}, format="json"
        )
        assert folder.status_code == 201, folder.json()

        note = api.post(
            "/api/v1/notes/",
            {
                "title": "Bridge meeting",
                "body": "Tulikubaliana.",
                "folder": folder.json()["id"],
                "tags": ["kazi"],
            },
            format="json",
        )
        assert note.status_code == 201, note.json()
        note_id = note.json()["id"]

        attached = api.post(
            f"/api/v1/notes/{note_id}/documents/",
            {"document_id": document_id},
            format="json",
        )
        assert attached.status_code in (200, 201), attached.json()

        # --- jobs.ProcessingJob --------------------------------------
        asked = api.post(
            f"/api/v1/documents/{document_id}/files/{issued['id']}/ocr/"
        )
        assert asked.status_code in (200, 202), asked.json()

        # --- meetings: Recording, Transcript, Segment, Minutes, Item --
        #
        # Through the ORM from the transcript down: the API cannot draft
        # minutes without a transcription provider, and what this gate
        # is about is the **rows**, not how they were made.
        from meetings.models import (
            Minutes,
            MinutesItem,
            Recording,
            Transcript,
            TranscriptSegment,
        )
        from meetings.models import (
            LiveSession,
            LiveState,
            MeetingNote,
            SegmentRevision,
            SpeakerAlias,
        )

        recording = Recording.objects.create_for(
            owner,
            title="Bridge kick-off",
            storage_key=f"{owner.pk}/meeting.m4a",
            content_type="audio/mp4",
            byte_size=2048,
            duration_ms=60_000,
            consent_acknowledged_at=timezone.now(),
        )
        transcript = Transcript.objects.create(
            recording=recording, language="sw"
        )
        segment = TranscriptSegment.objects.create(
            transcript=transcript,
            index=0,
            start_ms=0,
            end_ms=4_000,
            text="Tuanze kikao.",
        )
        minutes = Minutes.objects.create_for(owner, recording=recording)
        MinutesItem.objects.create(
            minutes=minutes,
            kind="decision",
            text="The bridge budget rises by ten per cent.",
            source_segment=segment,
        )

        # --- Release 2 Phase M ---------------------------------------
        #
        # Three tables, and two of them reach an owner only through a
        # recording — so what this is really checking is that deleting an
        # account takes rows it has no foreign key to, two joins away.
        SegmentRevision.objects.create(
            segment=segment,
            index=0,
            source="machine",
            text_cipher=b"",
            text_key_id="",
        )
        SpeakerAlias.objects.create(
            recording=recording,
            label="1",
            name_cipher=b"",
            name_key_id="",
        )
        LiveSession.objects.create_for(
            owner,
            recording=recording,
            provider="soniox",
            client_reference_id="lp-purge-test",
            state=LiveState.FINISHED,
            expires_at=timezone.now(),
        )

        # --- Release 2 Phase Q ---------------------------------------
        #
        # A note made from a meeting. Two joins from the account in *two
        # directions* — through the recording and through the note — and
        # the row has an owner column of its own through neither, which is
        # exactly the shape this gate exists to catch.
        from notes.models import Note

        MeetingNote.objects.create(
            recording=recording,
            note=Note.objects.owned_by(owner).get(pk=note_id),
            keep="summary",
        )

        # --- the shared speech engine, Phase 1 ------------------------
        #
        # A session with an event under it. The event reaches an account
        # only through its session, which is `TranscriptSegment`'s shape
        # and the reason this gate walks the models rather than a list:
        # the purge has no statement naming either table and takes both
        # through the owner's own cascade.
        from speech.models import SessionState, SpeechSession, TranscriptEvent
        from speech.models import SessionType, TranscriptionState

        spoken = SpeechSession.objects.create_for(
            owner,
            session_type=SessionType.VOICE_INPUT,
            state=SessionState.COMPLETED,
            transcription_state=TranscriptionState.SETTLED,
            provider="soniox",
            client_reference_id="lp-purge-speech",
            language_hint="sw",
            expires_at=timezone.now(),
            ended_at=timezone.now(),
        )
        TranscriptEvent.objects.create(
            session=spoken,
            sequence=0,
            start_ms=0,
            end_ms=2_000,
            text_cipher=b"",
            text_key_id="",
            is_final=True,
        )

        # --- accounts.AccountExport ----------------------------------
        copy = api.post("/api/v1/account/export/")
        assert copy.status_code in (200, 202), copy.json()

        yield owner


def test_every_table_of_ours_has_a_row_to_lose(everything):
    """The half that stops the gate passing by building nothing."""
    empty = sorted(
        label
        for label, model in our_models().items()
        if label not in NOT_BUILT and rows(model) == 0
    )

    assert empty == [], (
        "this file is supposed to put one row in every table we own, and "
        f"these have none — build one, or name it in NOT_BUILT: {empty}"
    )


def test_a_purge_leaves_no_row_of_ours_behind(everything):
    """The gate. One account, everything it holds, and then nothing.

    This is what `PROTECT` on a citation broke: the purge raised rather
    than finishing, so an account that had drafted minutes could not
    leave. It fails loudly here rather than on somebody's own data.
    """
    from lifepilot_api import retention

    retention.purge_account(everything)

    survived = sorted(
        f"{label} ({rows(model)})"
        for label, model in our_models().items()
        if label not in KEPT and rows(model) > 0
    )

    assert survived == [], (
        "a purge that leaves rows behind is a deletion that did not "
        f"happen — fix the cascade, or name the table in KEPT: {survived}"
    )


def test_a_cited_segment_still_cannot_be_deleted_on_its_own(everything):
    """`RESTRICT` keeps the rule `PROTECT` was there for.

    The citation is the whole basis of the minutes (Stage 10): an item
    that pointed at nothing would be the one row a reader cannot check.
    So deleting a segment **on its own** while an item cites it is still
    refused — what changed is that deleting the recording, which takes
    the item too, is now allowed.
    """
    from django.db.models.deletion import ProtectedError, RestrictedError
    from meetings.models import TranscriptSegment

    segment = TranscriptSegment.objects.get()

    with pytest.raises((RestrictedError, ProtectedError)):
        segment.delete()

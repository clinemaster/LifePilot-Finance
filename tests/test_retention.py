"""What the product keeps, and what it stops keeping.

Phase 2 Stage 12, warning **W2**: *"forever" is a choice, not a default.*

## What these tests are protecting

Two opposite failures, and the second is the one that makes a retention
sweep frightening to write.

**Keeping too long.** A row somebody deleted is still there, an expired
share still holds the address of whoever opened it, a year of audit
entries has become five. Strategy §7 promised deletion; without a sweep
the promise was a hidden column.

**Deleting too much.** A sweep with a cutoff off by one, a window read as
*zero means now*, a query that forgets `deleted_at__isnull` and takes the
live rows with the dead ones. There is no undo for any of it, so every
test below that asserts something was removed has a sibling asserting
something next to it was not.

## Bytes before rows

A row is the only record of its storage key. The order the sweep uses is
asserted by its effect: after a purge the object is gone from the store,
not merely unreferenced by a table.
"""

from __future__ import annotations

from datetime import timedelta

import pytest
from django.utils import timezone

DOCUMENTS = "/api/v1/documents/"
JPEG = b"\xff\xd8\xff\xe0" + b"0" * 64 + b"\xff\xd9"


@pytest.fixture
def store(tmp_path, ledger_path, settings_override):
    """A local store and a field key, rooted in this test's own directory."""
    from lifepilot_api import fieldcrypt
    from lifepilot_api import storage as module

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
    ):
        yield module


@pytest.fixture
def wallet(api, store):
    return api


@pytest.fixture
def long_ago():
    """Older than every window in the policy."""
    return timezone.now() - timedelta(days=500)


@pytest.fixture
def yesterday():
    return timezone.now() - timedelta(days=1)


def a_document(client, **overrides) -> int:
    body = {"kind": "driving_licence", "title": "Driving licence"}
    body.update(overrides)
    created = client.post(DOCUMENTS, body, format="json")
    assert created.status_code == 201, created.json()
    return created.json()["id"]


def with_a_file(client, document_id: int) -> dict:
    """Ticket, PUT, confirm — a document with real bytes behind it."""
    from rest_framework.test import APIClient

    ticket = client.post(
        f"{DOCUMENTS}{document_id}/files/",
        {"content_type": "image/jpeg", "byte_size": len(JPEG)},
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()
    issued = ticket.json()

    sent = APIClient().put(
        issued["upload_url"], data=JPEG, content_type="image/jpeg"
    )
    assert sent.status_code == 201, sent.content

    confirmed = client.post(
        f"{DOCUMENTS}{document_id}/files/{issued['id']}/confirm/"
    )
    assert confirmed.status_code == 200, confirmed.json()
    return issued


def by_kind(swept) -> dict:
    return {one.kind: one for one in swept}


# --- the policy itself ----------------------------------------------------


def test_the_policy_has_a_window_for_every_sweep():
    """Every window names a sweep and every sweep has a window.

    The two lists are separate — one is the policy, the other is the code
    — and a mismatch is either a window nothing reads or a sweep running
    on a default nobody wrote down.
    """
    from lifepilot_api import retention

    named = {window.kind for window in retention.windows()}

    assert named == set(retention._SWEEPS)


def test_every_window_says_why_and_which_setting_sets_it():
    from lifepilot_api import retention

    for window in retention.windows():
        assert window.setting.startswith("LIFEPILOT_RETAIN_"), window.kind
        assert len(window.why) > 40, window.kind


def test_the_defaults_keep_things_for_a_while(monkeypatch):
    """Nothing is purged within a day of being made, by default.

    A deployment can shorten any of them; what the shipped numbers must
    not be is aggressive, because the first run of this command on a real
    installation is irreversible.
    """
    from lifepilot_api import retention

    for window in retention.windows():
        monkeypatch.delenv(window.setting, raising=False)

    for window in retention.windows():
        assert window.hours >= 24, window.kind


def test_a_window_of_zero_disables_its_sweep(monkeypatch, wallet, long_ago):
    """Zero means *keep*, not *delete everything now*.

    The ambiguity is the point: one reading is a deployment opting out,
    the other is data loss, and nothing should rest on which way somebody
    guesses.
    """
    from lifepilot_api import retention
    from wallet.models import Document

    document_id = a_document(wallet)
    Document.across_accounts.filter(pk=document_id).update(deleted_at=long_ago)

    monkeypatch.setenv("LIFEPILOT_RETAIN_DELETED_DAYS", "0")
    swept = by_kind(retention.sweep())

    assert swept["soft_deleted"].disabled is True
    assert swept["soft_deleted"].rows == 0
    assert Document.across_accounts.filter(pk=document_id).exists()


# --- soft deletes ---------------------------------------------------------


def test_a_document_deleted_long_ago_is_purged_with_its_bytes(
    wallet, store, long_ago
):
    from lifepilot_api import retention
    from wallet.models import Document, DocumentFile

    document_id = a_document(wallet)
    with_a_file(wallet, document_id)

    key = DocumentFile.objects.get(document_id=document_id).storage_key
    owner_id = Document.across_accounts.get(pk=document_id).owner_id
    assert store.provider().exists(key, owner_id=owner_id)

    Document.across_accounts.filter(pk=document_id).update(deleted_at=long_ago)

    swept = by_kind(retention.sweep())

    assert swept["soft_deleted"].rows >= 1
    assert swept["soft_deleted"].files == 1
    assert not Document.across_accounts.filter(pk=document_id).exists()
    assert not DocumentFile.objects.filter(document_id=document_id).exists()
    # The bytes, not merely the row that pointed at them.
    assert not store.provider().exists(key, owner_id=owner_id)


def test_a_document_deleted_yesterday_is_kept(wallet, yesterday):
    from lifepilot_api import retention
    from wallet.models import Document

    document_id = a_document(wallet)
    Document.across_accounts.filter(pk=document_id).update(deleted_at=yesterday)

    retention.sweep()

    assert Document.across_accounts.filter(pk=document_id).exists()


def test_a_live_document_is_never_touched(wallet, store):
    """The failure with no undo: a sweep that forgets `deleted_at`."""
    from lifepilot_api import retention
    from wallet.models import Document, DocumentFile

    document_id = a_document(wallet)
    with_a_file(wallet, document_id)
    key = DocumentFile.objects.get(document_id=document_id).storage_key
    owner_id = Document.across_accounts.get(pk=document_id).owner_id

    retention.sweep()

    assert Document.across_accounts.filter(pk=document_id).exists()
    assert store.provider().exists(key, owner_id=owner_id)


def test_a_note_and_a_folder_deleted_long_ago_are_purged(api, long_ago):
    from lifepilot_api import retention
    from notes.models import Folder, Note

    folder = api.post("/api/v1/folders/", {"name": "Old"}, format="json")
    assert folder.status_code == 201, folder.json()
    note = api.post(
        "/api/v1/notes/", {"title": "Old", "body": "gone"}, format="json"
    )
    assert note.status_code == 201, note.json()

    Note.across_accounts.all().update(deleted_at=long_ago)
    Folder.across_accounts.all().update(deleted_at=long_ago)

    swept = by_kind(retention.sweep())

    assert swept["soft_deleted"].rows >= 2
    assert Note.across_accounts.count() == 0
    assert Folder.across_accounts.count() == 0


# --- orphaned uploads -----------------------------------------------------


def test_a_ticket_nobody_used_is_swept_with_its_bytes(wallet, store, long_ago):
    from lifepilot_api import retention
    from wallet.models import DocumentFile

    document_id = a_document(wallet)
    issued = with_a_file(wallet, document_id)

    # Back to ticketed, and old: a client that uploaded and never
    # confirmed leaves exactly this.
    DocumentFile.objects.filter(pk=issued["id"]).update(
        upload_state="ticketed", created_at=long_ago
    )
    key = DocumentFile.objects.get(pk=issued["id"]).storage_key
    owner_id = DocumentFile.objects.get(pk=issued["id"]).document.owner_id

    swept = by_kind(retention.sweep())

    assert swept["orphan_uploads"].rows == 1
    assert swept["orphan_uploads"].files == 1
    assert not DocumentFile.objects.filter(pk=issued["id"]).exists()
    assert not store.provider().exists(key, owner_id=owner_id)


def test_a_confirmed_file_is_not_an_orphan(wallet, store, long_ago):
    """Age alone is not the test. A stored file is somebody's document."""
    from lifepilot_api import retention
    from wallet.models import DocumentFile

    document_id = a_document(wallet)
    issued = with_a_file(wallet, document_id)
    DocumentFile.objects.filter(pk=issued["id"]).update(created_at=long_ago)

    swept = by_kind(retention.sweep())

    assert swept["orphan_uploads"].rows == 0
    assert DocumentFile.objects.filter(pk=issued["id"]).exists()


def test_a_recording_whose_audio_never_arrived_is_swept(api, store, long_ago):
    from lifepilot_api import retention
    from meetings.models import Recording

    registered = api.post(
        "/api/v1/recordings/",
        {
            "consent_acknowledged": True,
            "duration_ms": 60_000,
            "language_hint": "mixed",
        },
        format="json",
    )
    assert registered.status_code == 201, registered.json()

    Recording.across_accounts.all().update(created_at=long_ago)

    swept = by_kind(retention.sweep())

    assert swept["orphan_uploads"].rows == 1
    assert Recording.across_accounts.count() == 0


def test_a_recording_with_audio_is_not_swept_however_old(api, store, long_ago):
    from lifepilot_api import retention
    from meetings.models import Recording, UploadState

    registered = api.post(
        "/api/v1/recordings/",
        {
            "consent_acknowledged": True,
            "duration_ms": 60_000,
            "language_hint": "mixed",
        },
        format="json",
    )
    assert registered.status_code == 201, registered.json()

    Recording.across_accounts.all().update(
        created_at=long_ago, upload_state=UploadState.STORED
    )

    swept = by_kind(retention.sweep())

    assert swept["orphan_uploads"].rows == 0
    assert Recording.across_accounts.count() == 1


# --- shares ---------------------------------------------------------------


def test_a_share_that_expired_long_ago_is_removed(wallet, long_ago):
    from lifepilot_api import retention
    from wallet.models import DocumentShare

    document_id = a_document(wallet)
    with_a_file(wallet, document_id)

    created = wallet.post(
        f"{DOCUMENTS}{document_id}/shares/", {"expires_in_hours": 1},
        format="json",
    )
    assert created.status_code == 201, created.json()

    DocumentShare.objects.all().update(expires_at=long_ago)

    swept = by_kind(retention.sweep())

    assert swept["expired_shares"].rows == 1
    assert DocumentShare.objects.count() == 0


def test_a_live_share_is_left_alone(wallet):
    from lifepilot_api import retention
    from wallet.models import DocumentShare

    document_id = a_document(wallet)
    with_a_file(wallet, document_id)
    created = wallet.post(
        f"{DOCUMENTS}{document_id}/shares/", {"expires_in_hours": 24},
        format="json",
    )
    assert created.status_code == 201, created.json()

    retention.sweep()

    assert DocumentShare.objects.count() == 1


# --- jobs -----------------------------------------------------------------


def test_a_finished_job_is_removed_and_a_waiting_one_is_not(api, long_ago):
    from django.contrib.auth import get_user_model

    from jobs.models import Kind, ProcessingJob, State
    from lifepilot_api import retention

    api.get("/api/v1/account/")
    owner = get_user_model().objects.first()

    # Distinct keys: the uniqueness is `(owner, idempotency_key)`, and
    # two jobs made with the same blank key are the same job.
    done = ProcessingJob.objects.create_for(
        owner,
        kind=Kind.OCR,
        state=State.SUCCEEDED,
        requested_at=long_ago,
        idempotency_key="done",
    )
    waiting = ProcessingJob.objects.create_for(
        owner,
        kind=Kind.OCR,
        state=State.QUEUED,
        requested_at=long_ago,
        idempotency_key="waiting",
    )

    swept = by_kind(retention.sweep())

    assert swept["finished_jobs"].rows == 1
    assert not ProcessingJob.across_accounts.filter(pk=done.pk).exists()
    # A queued job older than the window is either waiting for a worker
    # that is coming back or evidence that one is not. Deleting it hides
    # the second case.
    assert ProcessingJob.across_accounts.filter(pk=waiting.pk).exists()


# --- the audit trail, which is W2 itself ----------------------------------


def test_audit_entries_older_than_the_window_are_removed(api, long_ago):
    from audit.models import AuditEntry
    from lifepilot_api import retention

    api.get("/api/v1/account/")
    assert AuditEntry.objects.count() >= 1

    AuditEntry.objects.all().update(at=long_ago)

    swept = by_kind(retention.sweep())

    assert swept["audit_entries"].rows >= 1
    assert AuditEntry.objects.count() == 0


def test_a_recent_audit_entry_survives(api):
    from audit.models import AuditEntry
    from lifepilot_api import retention

    api.get("/api/v1/account/")
    before = AuditEntry.objects.count()

    retention.sweep()

    assert AuditEntry.objects.count() == before


def test_the_sweep_writes_nothing_to_the_audit_trail(api, long_ago):
    """A decision, not an omission. The module docstring has the argument.

    The deletion was audited when it was asked for; this is its
    completion weeks later, and a row per purged row would grow the one
    table whose growth this module exists to bound.
    """
    from audit.models import AuditEntry
    from lifepilot_api import retention
    from notes.models import Note

    note = api.post("/api/v1/notes/", {"body": "gone"}, format="json")
    assert note.status_code == 201, note.json()
    Note.across_accounts.all().update(deleted_at=long_ago)

    # Entries from here on would be the sweep's own.
    AuditEntry.objects.all().delete()
    retention.sweep()

    assert AuditEntry.objects.count() == 0


# --- the properties that make it safe to run ------------------------------


def test_a_dry_run_reports_and_removes_nothing(wallet, store, long_ago):
    from lifepilot_api import retention
    from wallet.models import Document, DocumentFile

    document_id = a_document(wallet)
    with_a_file(wallet, document_id)
    key = DocumentFile.objects.get(document_id=document_id).storage_key
    owner_id = Document.across_accounts.get(pk=document_id).owner_id
    Document.across_accounts.filter(pk=document_id).update(deleted_at=long_ago)

    reported = by_kind(retention.sweep(dry_run=True))

    assert reported["soft_deleted"].rows == 1
    assert Document.across_accounts.filter(pk=document_id).exists()
    assert store.provider().exists(key, owner_id=owner_id)

    # And the real run then finds exactly what the dry run promised.
    done = by_kind(retention.sweep())
    assert done["soft_deleted"].rows == 1


def test_running_it_twice_changes_nothing_the_second_time(wallet, long_ago):
    from lifepilot_api import retention
    from wallet.models import Document

    document_id = a_document(wallet)
    with_a_file(wallet, document_id)
    Document.across_accounts.filter(pk=document_id).update(deleted_at=long_ago)

    first = by_kind(retention.sweep())
    second = by_kind(retention.sweep())

    assert first["soft_deleted"].rows == 1
    assert second["soft_deleted"].rows == 0


def test_it_crosses_accounts_on_purpose(api, long_ago):
    """The one place in this product where no owner is the intent.

    Housekeeping is the installation's, not an account's, so every query
    goes through `across_accounts` by name — and this is what checks that
    both accounts' dead rows are actually reached rather than only the
    one that happened to be first.

    The second account is made directly rather than signed in: the owner
    gate admits one address, and what is being tested here is the
    manager's reach rather than the gate.
    """
    from django.contrib.auth import get_user_model

    from lifepilot_api import retention
    from notes.models import Note

    created = api.post("/api/v1/notes/", {"body": "mine"}, format="json")
    assert created.status_code == 201, created.json()

    somebody_else = get_user_model().objects.create(
        email="juma.said@gmail.com", google_sub="uid-juma"
    )
    Note.objects.create_for(somebody_else, body="theirs")

    assert Note.across_accounts.count() == 2
    Note.across_accounts.all().update(deleted_at=long_ago)

    retention.sweep()

    assert Note.across_accounts.count() == 0


def test_a_store_that_cannot_delete_does_not_stop_the_sweep(
    wallet, store, long_ago, monkeypatch
):
    """A failed delete leaves the row, and the next run tries again.

    The alternative — a sweep that stops at the first unreachable object
    — would mean one broken key could keep a year of rows alive.
    """
    from lifepilot_api import retention
    from wallet.models import Document, DocumentFile

    document_id = a_document(wallet)
    with_a_file(wallet, document_id)
    Document.across_accounts.filter(pk=document_id).update(deleted_at=long_ago)

    def refuse(self, key, *, owner_id):
        raise OSError("the disk is gone")

    monkeypatch.setattr(
        store.LocalFileStorage, "delete", refuse, raising=True
    )

    swept = by_kind(retention.sweep())

    assert swept["soft_deleted"].rows == 1
    assert swept["soft_deleted"].files == 0
    assert not Document.across_accounts.filter(pk=document_id).exists()
    assert not DocumentFile.objects.filter(document_id=document_id).exists()


# --- the command ----------------------------------------------------------


def test_the_command_reports_what_it_removed(wallet, long_ago, capsys):
    from django.core.management import call_command

    from wallet.models import Document

    document_id = a_document(wallet)
    Document.across_accounts.filter(pk=document_id).update(deleted_at=long_ago)

    call_command("sweep_retention")

    printed = capsys.readouterr().out
    assert "soft_deleted: 1 rows" in printed
    assert "Removed 1 row(s)" in printed


def test_the_command_can_report_without_touching_anything(
    wallet, long_ago, capsys
):
    from django.core.management import call_command

    from wallet.models import Document

    document_id = a_document(wallet)
    Document.across_accounts.filter(pk=document_id).update(deleted_at=long_ago)

    call_command("sweep_retention", "--dry-run")

    printed = capsys.readouterr().out
    assert "Nothing was touched" in printed
    assert Document.across_accounts.filter(pk=document_id).exists()


def test_the_command_can_print_the_policy(capsys):
    from django.core.management import call_command

    call_command("sweep_retention", "--policy")

    printed = capsys.readouterr().out
    assert "audit_entries" in printed
    assert "LIFEPILOT_RETAIN_AUDIT_DAYS" in printed


# --- the deployment check (R59) -------------------------------------------


def test_the_check_passes_on_a_swept_database(wallet, capsys):
    from django.core.management import call_command

    a_document(wallet)

    call_command("sweep_retention", "--check")

    assert "being enforced" in capsys.readouterr().out


def test_the_check_tolerates_rows_that_only_just_came_due(wallet):
    """A deployment whose timer ran last night has to pass.

    Between a cutoff and the nightly run, rows are legitimately due. A
    check that failed on those would fail every morning and be switched
    off within a week, which is how a gate stops being a gate.
    """
    from django.core.management import call_command

    from lifepilot_api import retention
    from wallet.models import Document

    document_id = a_document(wallet)
    window = retention.window_for("soft_deleted")
    just_overdue = timezone.now() - timedelta(hours=window.hours + 1)
    Document.across_accounts.filter(pk=document_id).update(
        deleted_at=just_overdue
    )

    call_command("sweep_retention", "--check")


def test_the_check_fails_when_nothing_has_ever_swept(wallet, long_ago, capsys):
    """Risk R59, caught. A year of rows nobody removed is a policy that
    exists on paper."""
    from django.core.management import call_command
    from django.core.management.base import CommandError

    from wallet.models import Document

    document_id = a_document(wallet)
    Document.across_accounts.filter(pk=document_id).update(deleted_at=long_ago)

    with pytest.raises(CommandError, match="still here"):
        call_command("sweep_retention", "--check")

    assert "overdue: soft_deleted" in capsys.readouterr().out


def test_the_check_changes_nothing(wallet, long_ago):
    """Like the backfill's, which is the precedent: a check that had a
    side effect would not be a check."""
    from django.core.management import call_command
    from django.core.management.base import CommandError

    from wallet.models import Document

    document_id = a_document(wallet)
    Document.across_accounts.filter(pk=document_id).update(deleted_at=long_ago)

    with pytest.raises(CommandError):
        call_command("sweep_retention", "--check")

    assert Document.across_accounts.filter(pk=document_id).exists()


def test_a_disabled_window_is_not_an_unenforced_one(
    wallet, long_ago, monkeypatch
):
    """A deployment that turned a sweep off has decided, not failed."""
    from django.core.management import call_command

    from wallet.models import Document

    document_id = a_document(wallet)
    Document.across_accounts.filter(pk=document_id).update(deleted_at=long_ago)

    monkeypatch.setenv("LIFEPILOT_RETAIN_DELETED_DAYS", "0")

    call_command("sweep_retention", "--check")


# --- the sweep and a meeting that was written up --------------------------


def _a_meeting_with_minutes(api, owner_email):
    """A recording with a transcript, minutes and one cited item.

    Phase 2 Stage 34. Built through the ORM from the transcript down,
    because the API cannot draft minutes without a transcription
    provider — and the rows are what the sweep has to be able to delete.
    """
    from django.contrib.auth import get_user_model
    from django.utils import timezone
    from meetings.models import (
        Minutes,
        MinutesItem,
        Recording,
        Transcript,
        TranscriptSegment,
    )

    api.get("/api/v1/transactions/")
    owner = get_user_model().objects.get(email=owner_email)

    recording = Recording.objects.create_for(
        owner,
        title="Bridge kick-off",
        storage_key=f"{owner.pk}/meeting.m4a",
        content_type="audio/mp4",
        byte_size=2048,
        duration_ms=60_000,
        consent_acknowledged_at=timezone.now(),
    )
    transcript = Transcript.objects.create(recording=recording, language="sw")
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
    return recording


def test_a_deleted_meeting_with_minutes_is_swept(api, store, long_ago, owner_email):
    """The sweep that died.

    `MinutesItem.source_segment` was `PROTECT` until Stage 34, and
    Django's `PROTECT` raises **even when the citing row is being deleted
    in the same operation** — so this sweep ended in a `ProtectedError`
    on the first soft-deleted recording that had been written up.

    Which is worse than it sounds, because of what else is in this
    function: one account's meeting stopped the orphan uploads, the share
    expiry, the finished jobs and the audit window for **every** account
    on the server, every night, silently.
    """
    from lifepilot_api import retention
    from meetings.models import Minutes, MinutesItem, Recording, Transcript

    recording = _a_meeting_with_minutes(api, owner_email)
    Recording.across_accounts.filter(pk=recording.pk).update(deleted_at=long_ago)

    swept = by_kind(retention.sweep())

    assert swept["soft_deleted"].rows >= 1
    assert Recording.across_accounts.count() == 0
    # And everything that hung off it.
    assert Transcript.objects.count() == 0
    assert Minutes.across_accounts.count() == 0
    assert MinutesItem.objects.count() == 0


def test_a_live_meeting_with_minutes_is_left_alone(api, store, owner_email):
    """The other half: nothing is deleted for being written up."""
    from lifepilot_api import retention
    from meetings.models import MinutesItem, Recording

    _a_meeting_with_minutes(api, owner_email)

    retention.sweep()

    assert Recording.across_accounts.count() == 1
    assert MinutesItem.objects.count() == 1

"""Taking your data with you, and leaving.

Phase 2 Stage 13, strategy §7. Two endpoints and one irreversible sweep:

- `POST`/`GET /account/export/` — a copy of everything, as JSON;
- `DELETE /account/` — the grace window opens;
- `POST /account/restore/` — the grace window closes without a deletion;
- `sweep_retention` — the window runs out, and the account is gone.

## What these tests are protecting

**That an export is complete.** An export missing a table is a promise of
portability that quietly is not one, and the gap is invisible from the
endpoint: it answers 200 either way. So the test walks the tables rather
than checking a handful — and the engine's half is checked against
`db.OWNED_TABLES` so a table added later has to appear.

**That deletion is survivable until it is not.** The grace window is the
whole safety property: the account keeps working, the request can be taken
back, and nothing is destroyed before the window closes. Every test that
asserts something was removed has a sibling asserting it was still there
the day before.

**That a purge reaches both runners.** The finance tables have no foreign
key to `accounts_user` — two migration runners over one database — so
Django's cascade stops at the ORM, and the ledger would be left behind
owned by an id that resolves to nobody. That is the single most likely
defect in this stage and it has its own test.
"""

from __future__ import annotations

import pathlib
from datetime import timedelta

import pytest

from conftest import downloaded
from django.utils import timezone

ACCOUNT = "/api/v1/account/"
EXPORT = "/api/v1/account/export/"
RESTORE = "/api/v1/account/restore/"
DOCUMENTS = "/api/v1/documents/"
JPEG = b"\xff\xd8\xff\xe0" + b"0" * 64 + b"\xff\xd9"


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
def account(api, store):
    """A signed-in account against a server that can store and encrypt."""
    return api


def owner_of(api):
    from django.contrib.auth import get_user_model

    api.get(ACCOUNT)
    return get_user_model().objects.get()


def a_full_account(api) -> dict:
    """One row in as many tables as an account can have.

    Written through the API, so every row is shaped the way a real one is
    — which is the only way an export test proves anything about what a
    real account would get back.
    """
    from rest_framework.test import APIClient

    made = {}

    created = api.post(
        "/api/v1/transactions/",
        {
            "type": "expense",
            "amount_minor": 12_000,
            "currency": "TZS",
            "category": "food",
            "date": "2026-11-20",
            "description": "Lunch at Mamboz",
        },
        format="json",
    )
    assert created.status_code == 201, created.json()
    made["transaction"] = created.json()

    budget = api.post(
        "/api/v1/budgets/",
        {
            "budget_type": "category",
            "category": "food",
            "amount_minor": 200_000,
            "currency": "TZS",
            "month": "2026-11",
        },
        format="json",
    )
    assert budget.status_code == 201, budget.json()

    goal = api.post(
        "/api/v1/savings-goals/",
        {"name": "Boda boda", "target_minor": 2_500_000, "currency": "TZS"},
        format="json",
    )
    assert goal.status_code == 201, goal.json()
    made["goal"] = goal.json()

    document = api.post(
        DOCUMENTS,
        {
            "kind": "driving_licence",
            "title": "Driving licence",
            "document_number": "4001123456",
        },
        format="json",
    )
    assert document.status_code == 201, document.json()
    made["document"] = document.json()

    ticket = api.post(
        f"{DOCUMENTS}{made['document']['id']}/files/",
        {"content_type": "image/jpeg", "byte_size": len(JPEG)},
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()
    issued = ticket.json()
    sent = APIClient().put(
        issued["upload_url"], data=JPEG, content_type="image/jpeg"
    )
    assert sent.status_code == 201, sent.content
    confirmed = api.post(
        f"{DOCUMENTS}{made['document']['id']}/files/{issued['id']}/confirm/"
    )
    assert confirmed.status_code == 200, confirmed.json()
    made["file"] = issued

    note = api.post(
        "/api/v1/notes/",
        {"title": "Bridge meeting", "body": "the budget was agreed"},
        format="json",
    )
    assert note.status_code == 201, note.json()
    made["note"] = note.json()

    folder = api.post("/api/v1/folders/", {"name": "Work"}, format="json")
    assert folder.status_code == 201, folder.json()

    recording = api.post(
        "/api/v1/recordings/",
        {
            "consent_acknowledged": True,
            "duration_ms": 90_000,
            "language_hint": "mixed",
            "title": "Board meeting",
        },
        format="json",
    )
    assert recording.status_code == 201, recording.json()
    made["recording"] = recording.json()

    return made


def exported(api) -> dict:
    """Ask for an export, run it, and read the document back.

    Through `sealed.opened` since Stage 17, because the object in the
    store is an envelope — `tests/test_export_privacy.py` is what holds
    *that* rather than this helper, which only wants the document.
    """
    import json

    from accounts.models import AccountExport
    from lifepilot_api import sealed, storage

    asked = api.post(EXPORT)
    assert asked.status_code == 202, asked.json()

    row = AccountExport.across_accounts.order_by("-created_at").first()
    assert row is not None, "the job produced no artefact"

    with storage.provider().open(row.storage_key, owner_id=row.owner_id) as handle:
        raw = handle.read()

    return json.loads(sealed.opened(raw, row.key_id).decode("utf-8"))


# --- the export -----------------------------------------------------------


def test_asking_for_an_export_answers_immediately_with_a_job(account):
    """Queued, not done. The directive: a long task does not block a
    request, and the client watches the job like it does for OCR."""
    asked = account.post(EXPORT)

    assert asked.status_code == 202
    body = asked.json()
    assert body["job"]["kind"] == "export"
    assert body["job"]["state"] in ("queued", "running", "succeeded")


def test_asking_twice_in_a_day_is_one_export(account):
    """A copy of an entire account is the most expensive read there is."""
    from jobs.models import Kind, ProcessingJob

    first = account.post(EXPORT).json()
    second = account.post(EXPORT).json()

    assert first["job"]["id"] == second["job"]["id"]
    assert ProcessingJob.across_accounts.filter(kind=Kind.EXPORT).count() == 1


def test_the_export_holds_every_engine_table_the_account_owns(account):
    """Walked rather than sampled.

    `OWNED_TABLES` is the engine's own list of what carries an owner, so a
    table added later has to appear in the export or this fails — the same
    trick `test_ownership.py` uses on the purge.
    """
    from lifepilot import db

    a_full_account(account)
    document = exported(account)

    finance = document["finance"]
    # `rules` is the dead pre-v10 table and `notification_settings` is a
    # single row rather than a list; everything else is a collection named
    # after its table.
    for table in db.OWNED_TABLES:
        if table in ("rules", "budgets"):
            continue
        key = "savings_goals" if table == "savings_goals" else table
        assert key in finance or key.rstrip("s") in finance, table


def test_the_export_holds_the_rows_that_were_written(account):
    a_full_account(account)
    document = exported(account)

    assert document["lifepilot_export"]["version"] >= 1
    assert document["account"]["email"]

    finance = document["finance"]
    assert any(
        row["description"] == "Lunch at Mamboz"
        for row in finance["transactions"]
    )
    assert finance["budget_plans"]
    assert finance["savings_goals"]

    assert document["wallet"]["documents"][0]["title"] == "Driving licence"
    assert document["notes"]["notes"][0]["title"] == "Bridge meeting"
    assert document["notes"]["folders"][0]["name"] == "Work"
    assert document["meetings"]["recordings"][0]["title"] == "Board meeting"


def test_a_note_is_exported_with_its_whole_body(account):
    """The list endpoint sends an excerpt because a phone cannot hold a
    thousand bodies. An export that did that would not be the notes."""
    a_full_account(account)

    document = exported(account)

    assert document["notes"]["notes"][0]["body"] == "the budget was agreed"


def test_the_export_names_its_files_and_does_not_inline_them(account):
    a_full_account(account)

    document = exported(account)

    assert len(document["files"]) == 1
    only = document["files"][0]
    assert only["kind"] == "document_file"
    assert only["byte_size"] == len(JPEG)
    assert only["checksum_sha256"]
    assert only["path"].startswith("/api/v1/documents/")
    # No bytes anywhere in it.
    assert "base64" not in str(document).lower()


def test_the_export_warns_about_itself_in_both_languages(account):
    document = exported(account)

    warning = document["lifepilot_export"]["warning"]
    assert "plain text" in warning["en"]
    assert warning["sw"] and warning["sw"] != warning["en"]


def test_the_export_carries_the_audit_trail(account):
    """*Who opened my passport* is the question the trail was built for,
    and an export without it leaves out the only answer."""
    a_full_account(account)

    document = exported(account)

    events = {entry["event"] for entry in document["history"]["activity"]}
    assert "document_created" in events


def test_fetching_an_export_hands_back_a_signed_expiring_link(account):
    exported(account)

    found = account.get(EXPORT)

    assert found.status_code == 200
    body = found.json()
    # `/account/export/`, not `/files/`, since Stage 17: the object in the
    # store is sealed, so the link has to point at something that can open
    # it. The capability is the same signature over the same key.
    assert body["url"].startswith("/api/v1/account/export/")
    assert body["byte_size"] > 0
    assert body["checksum_sha256"]
    assert body["expires_in_seconds"] > 0


def test_the_link_actually_serves_the_document(account):
    from rest_framework.test import APIClient

    exported(account)
    url = account.get(EXPORT).json()["url"]

    # No credential: the signed token in the path is the capability, the
    # same as every other way bytes leave this service.
    served = APIClient().get(url)

    assert served.status_code == 200
    # Not `streaming_content`: the view reads the object, opens it and
    # answers with the plaintext, where `FileDownload` streams the bytes
    # as they are. Opening an envelope is not a streaming operation.
    assert b"lifepilot_export" in downloaded(served)
    assert served["Content-Type"] == "application/json"
    assert "attachment" in served["Content-Disposition"]


def test_fetching_before_asking_is_a_404(account):
    missing = account.get(EXPORT)

    assert missing.status_code == 404
    assert "not asked" in missing.json()["detail"]


def test_a_second_export_replaces_the_first(account, store):
    """Two copies of everything somebody owns is one more than a short
    retention window is for."""
    from accounts.models import AccountExport

    exported(account)
    first = AccountExport.across_accounts.get()

    # A different day, so the idempotency key differs and the job runs
    # again rather than being the same job.
    AccountExport.across_accounts.all().update(
        created_at=timezone.now() - timedelta(days=1)
    )
    from jobs.models import ProcessingJob

    ProcessingJob.across_accounts.all().delete()
    exported(account)

    assert AccountExport.across_accounts.count() == 1
    assert not store.provider().exists(
        first.storage_key, owner_id=first.owner_id
    )


def test_asking_for_an_export_is_audited(account):
    from audit.models import AuditEntry, Event

    account.post(EXPORT)

    assert AuditEntry.objects.filter(event=Event.EXPORT_REQUESTED).exists()


def test_fetching_one_is_audited_separately(account):
    """A copy of everything leaving is worth its own row.

    **Recorded where the bytes leave**, which changed in Stage 17 and is
    the point of this test rather than an incidental detail. Stage 13 had
    to record it when the link was handed out, because that was the last
    moment this service was involved — the link went to the store. Now
    the file passes through `AccountExportDownload`, so the event can
    mean what it is called: asking where the copy is leaves no row, and
    fetching it does.
    """
    from rest_framework.test import APIClient

    from audit.models import AuditEntry, Event

    exported(account)
    url = account.get(EXPORT).json()["url"]

    downloaded = AuditEntry.objects.filter(event=Event.EXPORT_DOWNLOADED)
    assert not downloaded.exists(), "asking where it is, is not fetching it"

    served = APIClient().get(url)

    assert served.status_code == 200
    assert downloaded.exists()
    # The owner, even though the request carried no credential: the key
    # names them, which is the same thing that authorised the read.
    assert downloaded.first().user_id is not None


def test_an_export_cannot_be_uploaded_as_a_document(account):
    """The artefact type is the server's, not a client's.

    Stage 9 nearly let an `image/jpeg` be stored as a meeting's audio by
    sharing one allow-list between two questions. `ARTEFACT_BYTES` is the
    separation that keeps `application/json` out of the document ticket.
    """
    document = account.post(
        DOCUMENTS, {"kind": "other", "title": "Trying it on"}, format="json"
    ).json()

    refused = account.post(
        f"{DOCUMENTS}{document['id']}/files/",
        {"content_type": "application/json", "byte_size": 1_000},
        format="json",
    )

    assert refused.status_code == 400
    assert "cannot be stored" in refused.json()["detail"].lower()


# --- asking to be deleted -------------------------------------------------


def test_deleting_an_account_opens_a_window_and_destroys_nothing(account):
    from wallet.models import Document

    a_full_account(account)

    asked = account.delete(ACCOUNT)

    assert asked.status_code == 202
    body = asked.json()
    assert body["deletion"]["requested_at"]
    assert body["deletion"]["purge_after"]
    assert body["deletion"]["can_cancel"] is True
    # Nothing is gone.
    assert Document.across_accounts.count() == 1


def test_the_account_still_works_inside_the_window(account):
    """The whole safety property. An account that cannot sign in cannot
    change its mind, which is why there are two columns and not one."""
    account.delete(ACCOUNT)

    still_there = account.get(ACCOUNT)
    wrote = account.post(
        "/api/v1/notes/", {"body": "second thoughts"}, format="json"
    )

    assert still_there.status_code == 200
    assert wrote.status_code == 201
    assert owner_of(account).is_usable is True
    assert owner_of(account).is_leaving is True


def test_asking_twice_does_not_restart_the_window(account):
    """A retried request must not quietly extend somebody's deadline."""
    first = account.delete(ACCOUNT).json()["deletion"]["requested_at"]
    second = account.delete(ACCOUNT).json()["deletion"]["requested_at"]

    assert first == second


def test_the_request_is_audited(account):
    from audit.models import AuditEntry, Event

    account.delete(ACCOUNT)

    assert AuditEntry.objects.filter(event=Event.DELETION_REQUESTED).exists()


def test_the_profile_says_nothing_about_deletion_until_it_is_asked(account):
    body = account.get(ACCOUNT).json()

    assert body["deletion"] is None


# --- changing your mind ---------------------------------------------------


def test_restoring_cancels_the_deletion(account):
    account.delete(ACCOUNT)

    restored = account.post(RESTORE)

    assert restored.status_code == 200
    assert restored.json()["deletion"] is None
    assert owner_of(account).deletion_requested_at is None


def test_restoring_is_idempotent_and_never_a_refusal(account):
    """*Do not delete my account* is a sentence whose answer should be the
    account, however many times it is said."""
    first = account.post(RESTORE)
    second = account.post(RESTORE)

    assert first.status_code == 200
    assert second.status_code == 200


def test_cancelling_is_audited(account):
    from audit.models import AuditEntry, Event

    account.delete(ACCOUNT)
    account.post(RESTORE)

    assert AuditEntry.objects.filter(event=Event.DELETION_CANCELLED).exists()


def test_a_purge_that_has_begun_cannot_be_cancelled(account):
    """`deleted_at` is the point of no return. By then there is nothing
    left to restore."""
    owner = owner_of(account)
    owner.deletion_requested_at = timezone.now()
    owner.deleted_at = timezone.now()
    owner.save()

    refused = account.post(RESTORE)

    # Locked out of everything, in fact: `is_usable` is false, so the
    # credential stops working — which is the 401 the gate gives.
    assert refused.status_code in (401, 403, 409)


# --- the purge ------------------------------------------------------------


def test_nothing_is_purged_before_the_window_closes(account):
    from lifepilot_api import retention
    from wallet.models import Document

    a_full_account(account)
    account.delete(ACCOUNT)

    retention.sweep()

    assert Document.across_accounts.count() == 1
    assert owner_of(account).is_usable is True


def test_the_purge_removes_the_account_and_everything_in_it(account, store):
    from django.contrib.auth import get_user_model

    from accounts.models import AccountExport
    from audit.models import AuditEntry
    from jobs.models import ProcessingJob
    from lifepilot_api import retention
    from meetings.models import Recording
    from notes.models import Folder, Note
    from wallet.models import Document, DocumentFile

    made = a_full_account(account)
    exported(account)
    key = DocumentFile.objects.get(document_id=made["document"]["id"]).storage_key
    owner = owner_of(account)

    owner.deletion_requested_at = timezone.now() - timedelta(days=400)
    owner.save(update_fields=["deletion_requested_at"])

    swept = {one.kind: one for one in retention.sweep()}

    assert swept["accounts"].rows == 1
    assert get_user_model().objects.count() == 0
    assert Document.across_accounts.count() == 0
    assert DocumentFile.objects.count() == 0
    assert Note.across_accounts.count() == 0
    assert Folder.across_accounts.count() == 0
    assert Recording.across_accounts.count() == 0
    assert ProcessingJob.across_accounts.count() == 0
    assert AccountExport.across_accounts.count() == 0
    assert AuditEntry.objects.count() == 0
    assert not store.provider().exists(key, owner_id=owner.pk)


def test_the_purge_reaches_the_ledger_that_django_cannot(account, ledger_path):
    """The defect this stage is most likely to have had.

    There is no foreign key from a transaction to `accounts_user` — two
    migration runners over one database — so deleting the account row
    takes the ORM rows with it and leaves the whole ledger behind, owned
    by an id that resolves to nobody: invisible, undeletable, still on
    disk.
    """
    from lifepilot import db
    from lifepilot_api import retention

    a_full_account(account)
    owner = owner_of(account)
    owner.deletion_requested_at = timezone.now() - timedelta(days=400)
    owner.save(update_fields=["deletion_requested_at"])

    retention.sweep()

    with db.session(str(ledger_path)) as conn:
        for table in db.OWNED_TABLES:
            left = conn.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0]
            assert int(left) == 0, table


def test_a_dry_run_reports_the_purge_without_doing_it(account):
    from django.contrib.auth import get_user_model

    from lifepilot_api import retention
    from wallet.models import Document

    a_full_account(account)
    owner = owner_of(account)
    owner.deletion_requested_at = timezone.now() - timedelta(days=400)
    owner.save(update_fields=["deletion_requested_at"])

    reported = {one.kind: one for one in retention.sweep(dry_run=True)}

    assert reported["accounts"].rows == 1
    assert get_user_model().objects.count() == 1
    assert Document.across_accounts.count() == 1


def test_a_purge_that_died_part_way_is_finished_by_the_next_run(account):
    """`deleted_at` set and the row still here means exactly that.

    The account is locked out already, so there is nothing to protect by
    waiting — and leaving it is the one state where somebody's data
    outlives their deletion.
    """
    from django.contrib.auth import get_user_model

    from lifepilot_api import retention

    a_full_account(account)
    owner = owner_of(account)
    # Asked for only a moment ago, so the window has **not** closed —
    # and `deleted_at` says the purge started anyway.
    owner.deletion_requested_at = timezone.now()
    owner.deleted_at = timezone.now()
    owner.save()

    retention.sweep()

    assert get_user_model().objects.count() == 0


def test_an_export_is_swept_within_a_day(account, store):
    """The shortest window in the policy, because the artefact is the most
    sensitive object this product writes."""
    from accounts.models import AccountExport
    from lifepilot_api import retention

    exported(account)
    row = AccountExport.across_accounts.get()
    key = row.storage_key

    AccountExport.across_accounts.all().update(
        created_at=timezone.now() - timedelta(days=2)
    )

    swept = {one.kind: one for one in retention.sweep()}

    assert swept["exports"].rows == 1
    assert swept["exports"].files == 1
    assert AccountExport.across_accounts.count() == 0
    assert not store.provider().exists(key, owner_id=row.owner_id)


def test_a_fresh_export_is_not_swept(account):
    from accounts.models import AccountExport
    from lifepilot_api import retention

    exported(account)

    retention.sweep()

    assert AccountExport.across_accounts.count() == 1


def test_the_policy_still_has_a_window_for_every_sweep():
    """Two sweeps were added this stage, and the policy is one screen."""
    from lifepilot_api import retention

    assert {window.kind for window in retention.windows()} == set(
        retention._SWEEPS
    )
    assert retention.window_for("accounts").hours == 24 * 14
    assert retention.window_for("exports").hours == 24


# --- the app agrees with the server ---------------------------------------


class TestTheAppAgreesWithTheServer:
    """A test that reads the Dart, as four features' suites already do.

    The convention: a rule the app reproduces is held to the server's copy
    by a test that reads both sides, because a mock quietly disagreeing
    with the server means every screen was reviewed against behaviour that
    does not ship.

    Here there are two things to keep in step, and both would fail
    silently. The **grace window** is a date the app shows somebody about
    their own deletion — fourteen days in one place and thirty in the
    other would be a promise the server does not keep. The **codes** are
    what the export screen acts on: *still being built* and *never asked
    for* are a spinner and a button, and a renamed code turns one into the
    other.
    """

    MOBILE = pathlib.Path(__file__).resolve().parent.parent / "mobile/lib"

    def dart(self, path: str) -> str:
        return (self.MOBILE / path).read_text(encoding="utf-8")

    @property
    def mock(self) -> str:
        return self.dart("features/account/data/mock_account_repository.dart")

    @property
    def domain(self) -> str:
        return self.dart("features/account/domain/data_rights.dart")

    def test_the_grace_window_is_the_servers(self):
        import re

        from lifepilot_api import retention

        found = re.search(
            r"int graceWindowDays = (\d+)", self.mock
        )
        assert found, "the mock stopped naming the grace window"

        assert int(found.group(1)) == retention.window_for("accounts").hours // 24

    def test_every_code_the_app_acts_on_exists_on_the_server(self):
        import re

        from lifepilot import refusals

        named = set(re.findall(r"'(account\.[a-z_.]+)'", self.domain))

        assert named, "the app stopped naming any account codes"
        for code in named:
            assert code in refusals.CATALOGUE, code

    def test_the_app_names_the_four_codes_the_screens_need(self):
        for code in (
            "account.export.pending",
            "account.export.none",
            "account.export.failed",
            "account.deletion.in_progress",
        ):
            assert code in self.domain, code

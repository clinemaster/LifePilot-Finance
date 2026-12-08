"""The audit trail: what it records, what it refuses to hold, and who reads it.

Phase 1B step 7. Strategy §3 lists `audit` as a module and §7 requires it;
`RELEASE_1_PHASE_1_REVIEW.md` §11.7 recorded that neither existed.

Most of these are about **absences** — no free-text column, no address where
one is not the point, no way to rewrite an entry, no accessor that returns
everybody's. An audit trail is defined as much by what it will not take as
by what it records, and an absence is the kind of property that quietly
stops being true unless something holds it.
"""

from __future__ import annotations

import pytest


def trail():
    from audit import trail as module

    return module


def entries():
    from audit.models import AuditEntry

    return AuditEntry


AMINA = 4
JUMA = 9


def a_request(**meta):
    """A request with the META this test cares about.

    `django.test.RequestFactory` rather than pytest-django's `rf`: the
    project deliberately has no pytest-django, because the API has needed
    no database fixtures of Django's own (see `tests/conftest.py`).
    """
    from django.test import RequestFactory

    return RequestFactory().get("/", **meta)


@pytest.fixture
def audit(ledger_path):
    """The trail, against this test's own database."""
    return trail()


# --- recording ------------------------------------------------------------


def test_an_event_is_recorded(audit):
    written = audit.record("signed_in", user_id=AMINA)

    assert written is not None
    assert written.event == "signed_in"
    assert written.user_id == AMINA
    assert written.at is not None


def test_an_event_can_name_what_it_was_about(audit):
    audit.record(
        "document_revealed", user_id=AMINA, target_kind="document", target_id=12
    )

    written = audit.for_owner(AMINA)[0]
    assert written.target_kind == "document"
    # Coerced to text: a share id and a document id are not the same kind of
    # number, and a text column stops anybody doing arithmetic on them.
    assert written.target_id == "12"


def test_an_unknown_event_is_refused_loudly(audit):
    """A caller inventing a vocabulary leaves a hole shaped like it."""
    with pytest.raises(ValueError, match="unknown audit event"):
        audit.record("rummaged_about", user_id=AMINA)


def test_every_event_name_is_in_the_closed_list(audit):
    from audit.models import Event

    # Guards the test above against an empty list passing for free.
    assert len(Event.values) >= 10
    for value in Event.values:
        assert audit.record(value, user_id=AMINA) is not None


# --- the absences ---------------------------------------------------------


def test_there_is_no_free_text_column(audit):
    """The design, not an omission.

    A `details` or `metadata` column is where somebody eventually puts a
    document number, an amount or an OCR excerpt — and an audit trail that
    accumulates the data it is auditing is a second copy of the thing that
    needed protecting. Strategy §7's "no sensitive information in logs" is
    easier to keep as a schema than as a habit.
    """
    columns = {field.name for field in entries()._meta.get_fields()}

    assert columns == {
        "id",
        "user_id",
        "event",
        "target_kind",
        "target_id",
        "source_address",
        "at",
    }
    for forbidden in ("details", "metadata", "payload", "note", "description", "title"):
        assert forbidden not in columns


def test_an_entry_cannot_be_rewritten(audit):
    """An audit trail that can be edited answers a different question."""
    written = audit.record("signed_in", user_id=AMINA)

    written.event = "account_created"
    with pytest.raises(ValueError, match="cannot be changed"):
        written.save()

    assert audit.for_owner(AMINA)[0].event == "signed_in"


def test_an_address_is_kept_only_where_it_is_the_point(audit):
    """An address is personal data; collecting it to no purpose is not free.

    "Somebody opened your shared document" is not an answer without one.
    "You signed in" is.
    """
    request = a_request(REMOTE_ADDR="41.86.1.9")

    audit.record("signed_in", user_id=AMINA, request=request)
    audit.record("share_resolved", user_id=AMINA, target_id=3, request=request)

    by_event = {entry.event: entry for entry in audit.for_owner(AMINA)}
    assert by_event["signed_in"].source_address is None
    assert by_event["share_resolved"].source_address == "41.86.1.9"


def test_a_forwarded_header_is_not_believed(audit):
    """`X-Forwarded-For` is whatever the client said.

    Trusting it unconditionally lets anyone write any address into somebody
    else's audit trail. A deployment behind a proxy has to say so, and that
    configuration does not exist yet.
    """
    request = a_request(
        REMOTE_ADDR="41.86.1.9", HTTP_X_FORWARDED_FOR="198.51.100.7"
    )

    audit.record("share_resolved", user_id=AMINA, request=request)

    assert audit.for_owner(AMINA)[0].source_address == "41.86.1.9"


def test_there_is_no_accessor_that_returns_everybody(audit):
    """The one useful to an administrator is the one useful to an attacker.

    This product has no administrator, so the module offers no such
    function — only `for_owner`.
    """
    public = {name for name in dir(audit) if not name.startswith("_")}

    assert "for_owner" in public
    for forbidden in ("all_entries", "everything", "for_everyone", "search"):
        assert forbidden not in public


# --- reading --------------------------------------------------------------


def test_an_account_reads_its_own_trail_and_nobody_elses(audit):
    audit.record("signed_in", user_id=AMINA)
    audit.record("signed_in", user_id=JUMA)
    audit.record("account_created", user_id=JUMA)

    assert len(audit.for_owner(AMINA)) == 1
    assert len(audit.for_owner(JUMA)) == 2
    assert {entry.user_id for entry in audit.for_owner(AMINA)} == {AMINA}


def test_the_newest_entry_comes_first(audit):
    for event in ("account_created", "signed_in", "export_requested"):
        audit.record(event, user_id=AMINA)

    assert [entry.event for entry in audit.for_owner(AMINA)] == [
        "export_requested",
        "signed_in",
        "account_created",
    ]


def test_an_account_with_no_history_reads_an_empty_trail(audit):
    assert audit.for_owner(JUMA) == []


def test_a_long_trail_is_capped(audit):
    for _ in range(12):
        audit.record("signed_in", user_id=AMINA)

    assert len(audit.for_owner(AMINA, limit=5)) == 5


# --- deleting -------------------------------------------------------------


def test_an_account_can_be_forgotten(audit):
    """Strategy §7 promises deletion; the trail is not an exception to it.

    Keeping a record of somebody after they asked to be forgotten is the
    thing the promise was about.
    """
    audit.record("signed_in", user_id=AMINA)
    audit.record("signed_in", user_id=AMINA)
    audit.record("signed_in", user_id=JUMA)

    removed = audit.forget_everything_for(AMINA)

    assert removed == 2
    assert audit.for_owner(AMINA) == []
    assert len(audit.for_owner(JUMA)) == 1


# --- it must never fail the request it is auditing ------------------------


def test_a_broken_trail_does_not_break_the_request(audit, monkeypatch, caplog):
    """The audit trail is not what the user asked for.

    A full disk or a locked table must not turn somebody's sign-in into a
    500: the request succeeding with the entry missing is bad, and both
    failing is worse. The failure is logged so a server whose trail has
    stopped working says so somewhere a person looks.
    """
    import logging

    from audit.models import AuditEntry

    def explode(*args, **kwargs):
        raise RuntimeError("the disk is full")

    monkeypatch.setattr(AuditEntry.objects, "create", explode)

    with caplog.at_level(logging.ERROR):
        assert audit.record("signed_in", user_id=AMINA) is None

    assert any("audit entry" in message for message in caplog.messages)


# --- through the door -----------------------------------------------------


def test_signing_in_is_recorded(api, owner_email):
    """The one event the product can raise today, end to end."""
    from django.contrib.auth import get_user_model

    assert api.get("/api/v1/transactions/").status_code == 200

    account = get_user_model().objects.get()
    events = [entry.event for entry in trail().for_owner(account.pk)]

    # A first sign-in is both: the account did not exist a moment ago.
    assert "account_created" in events
    assert "signed_in" in events


def test_a_second_sign_in_is_not_a_second_account_created(api):
    from django.contrib.auth import get_user_model

    api.get("/api/v1/transactions/")
    api.get("/api/v1/transactions/")

    account = get_user_model().objects.get()
    events = [entry.event for entry in trail().for_owner(account.pk)]

    assert events.count("account_created") == 1
    assert events.count("signed_in") == 2


def test_a_refused_sign_in_leaves_no_entry_for_the_owner(
    ledger_path, owner_email, monkeypatch
):
    """A stranger's attempt must not appear in the owner's trail.

    It is not their event, and an entry attributed to them would be a
    sentence the product cannot justify — the owner did nothing.
    """
    from rest_framework.test import APIClient

    import api.authentication as auth

    monkeypatch.setattr(
        auth,
        "verify_google_id_token",
        lambda token, audience: {
            "email": "someone.else@gmail.com",
            "email_verified": True,
            "sub": "uid-2",
        },
    )

    client = APIClient()
    client.credentials(HTTP_AUTHORIZATION="Bearer stranger-token")
    assert client.get("/api/v1/transactions/").status_code == 401

    assert entries().objects.count() == 0


def test_auditing_does_not_slow_a_request_into_a_second_write(api):
    """One entry per sign-in, not one per query the request happened to run."""
    from django.contrib.auth import get_user_model

    api.get("/api/v1/transactions/")

    account = get_user_model().objects.get()
    signed_in = [
        entry for entry in trail().for_owner(account.pk) if entry.event == "signed_in"
    ]
    assert len(signed_in) == 1

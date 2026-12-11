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


def _owner_pk() -> int:
    """The one account there is, by primary key."""
    from django.contrib.auth import get_user_model

    return get_user_model().objects.get().pk


@pytest.fixture
def client_for_stranger(monkeypatch):
    """A client holding a verified token for somebody else's account."""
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
    return client


def test_a_refused_sign_in_is_recorded_on_the_owner_trail(api, owner_email):
    """Somebody else's verified token, and the owner can see that it happened.

    **Phase 2 Stage 30, and a reversal.** Step 7 declared
    `Event.SIGN_IN_REFUSED`, named it in `trail.ADDRESS_MATTERS` as one of
    the two events *where the caller's address is the point of the entry*,
    and then wrote a test that nothing may be recorded: *"a stranger's
    attempt must not appear in the owner's trail… the owner did nothing."*

    Two things were wrong with that. The trail is not a record of the
    owner's **actions** — `SHARE_RESOLVED`, the other half of that same
    frozenset, records somebody else opening a document the owner shared,
    because it is an event concerning the **account**. And the test only
    passed because no owner account existed in it: the case it claimed to
    be about had never run.

    What survives is the half that was right, which the next test holds:
    the attempted address is not stored.
    """
    api.get("/api/v1/transactions/")  # the owner signs in, so there is a trail

    api.credentials(HTTP_AUTHORIZATION="Bearer stranger-token")
    assert api.get("/api/v1/transactions/").status_code == 401

    refusals = [
        entry for entry in entries().objects.all() if entry.event == "sign_in_refused"
    ]
    assert len(refusals) == 1
    assert refusals[0].user_id == _owner_pk()
    # The address is the point of this entry, which is what
    # `ADDRESS_MATTERS` has said about it since the day it was declared.
    assert refusals[0].source_address == "127.0.0.1"


def test_a_refused_sign_in_keeps_nothing_about_who_tried(api):
    """Not the email, not a name, not a token. The address and the hour.

    `AuditEntry` has no free-text column by design, so there is nowhere to
    put an attempted address even if somebody wanted to — and this is the
    test that notices if somebody adds one.
    """
    api.get("/api/v1/transactions/")
    api.credentials(HTTP_AUTHORIZATION="Bearer stranger-token")
    api.get("/api/v1/transactions/")

    entry = [
        e for e in entries().objects.all() if e.event == "sign_in_refused"
    ][0]

    written = " ".join(
        str(value) for value in (entry.target_kind, entry.target_id, str(entry))
    )
    assert "someone.else" not in written
    assert "stranger-token" not in written


def test_a_flood_of_refusals_does_not_fill_the_trail(api):
    """The caller decides how many refusals happen; not how long the trail is.

    One entry per address per hour, the way `touch` writes `last_seen_at`
    at most once an hour. Without the ceiling, somebody looping over
    tokens would push the owner's own history out of the hundred entries
    `for_owner` returns — which would make the record useless at exactly
    the moment it mattered.
    """
    api.get("/api/v1/transactions/")
    api.credentials(HTTP_AUTHORIZATION="Bearer stranger-token")

    for _ in range(5):
        api.get("/api/v1/transactions/")

    refused = [
        e for e in entries().objects.all() if e.event == "sign_in_refused"
    ]
    assert len(refused) == 1


def test_an_hour_later_the_same_address_is_recorded_again(api, monkeypatch):
    """Bounded, not silenced. A second day of attempts is a second entry."""
    from datetime import timedelta

    api.get("/api/v1/transactions/")
    api.credentials(HTTP_AUTHORIZATION="Bearer stranger-token")
    api.get("/api/v1/transactions/")

    # The first entry recedes into the past rather than the clock moving,
    # which is the same thing from the ceiling's point of view.
    first = [e for e in entries().objects.all() if e.event == "sign_in_refused"][0]
    entries().objects.filter(pk=first.pk).update(
        at=first.at - timedelta(hours=2)
    )

    api.get("/api/v1/transactions/")

    refused = [e for e in entries().objects.all() if e.event == "sign_in_refused"]
    assert len(refused) == 2


def test_nothing_is_recorded_before_anybody_has_an_account(
    ledger_path, owner_email, client_for_stranger
):
    """A server nobody has signed in to records nothing about the knocking.

    This is what the old test was actually checking. An entry belongs to an
    account; there is no account; so there is nothing to attach it to, and
    inventing one would mean a stranger's attempt created the owner's row.
    """
    assert client_for_stranger.get("/api/v1/transactions/").status_code == 401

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


class TestTheVocabulary:
    """Every event the catalogue declares is written by something.

    Phase 2 Stage 30. `Event` is a closed list of thirty-four names, and
    nothing asked the question a dead ARB key has been asked since Phase 1:
    **is each of these ever said?**

    One was not. `SIGN_IN_REFUSED` was declared in step 7, named in
    `trail.ADDRESS_MATTERS` the same day, and written by nothing for
    twenty-three stages — while the test that should have noticed instead
    asserted that nothing may write it, and passed because the account it
    would have been written against did not exist.

    A declared event nobody writes is worse than a missing one, for the
    same reason a dead translation is: it reads as covered. Somebody
    looking at `Event` sees that refused sign-ins are audited.
    """

    #: Events deliberately declared and never written, with the reason.
    #:
    #: Empty. An event that reaches this table is one the product has
    #: decided not to say, and that decision should be written down here
    #: rather than inferred from a grep that finds nothing.
    NOT_WRITTEN: dict[str, str] = {}

    #: Functions that write an entry. The first argument of each is the
    #: event, whether spelled as a literal or as `Event.…`.
    WRITERS = frozenset({"record", "audited", "_audit"})

    def _backend(self):
        import pathlib

        root = pathlib.Path(__file__).resolve().parent.parent / "backend"
        return [
            path
            for path in root.rglob("*.py")
            # `audit/` declares the vocabulary and `migrations/` repeat it
            # in frozen copies; neither is a caller.
            if "migrations" not in path.parts and "audit" not in path.parts
        ]

    def _written(self) -> dict[str, list[str]]:
        """Every event name handed to a writer, and where."""
        import ast

        from audit.models import Event

        by_name = {member.name: member.value for member in Event}
        found: dict[str, list[str]] = {}

        for path in self._backend():
            tree = ast.parse(path.read_text(encoding="utf-8"))
            for node in ast.walk(tree):
                if not isinstance(node, ast.Call) or not node.args:
                    continue

                called = node.func
                name = (
                    called.attr
                    if isinstance(called, ast.Attribute)
                    else getattr(called, "id", "")
                )
                if name not in self.WRITERS:
                    continue

                event = node.args[0]
                if isinstance(event, ast.Constant) and isinstance(event.value, str):
                    spelled = event.value
                elif (
                    isinstance(event, ast.Attribute)
                    and getattr(event.value, "id", "") == "Event"
                ):
                    spelled = by_name.get(event.attr, f"Event.{event.attr}")
                else:
                    continue

                found.setdefault(spelled, []).append(path.name)
        return found

    def test_every_event_the_catalogue_declares_is_written_by_something(self):
        from audit.models import Event

        written = self._written()
        silent = sorted(
            value
            for value in Event.values
            if value not in written and value not in self.NOT_WRITTEN
        )

        assert silent == [], (
            "an audit event nothing records: write it where it happens, or "
            f"name it in NOT_WRITTEN with the reason — {silent}"
        )

    def test_every_event_a_caller_names_is_one_the_catalogue_has(self):
        """The other half, and the one that would 500 a sign-in.

        `trail.record` raises on an unknown event, deliberately — a caller
        inventing a vocabulary would leave the trail with a hole shaped
        like it. The call sites in `api/authentication.py` spell their
        events as **strings**, because that module is imported before
        `django.setup()` and cannot import the enum, so a typo there would
        be a `ValueError` discovered at somebody's sign-in. This is the
        check that makes it a failed build instead.
        """
        from audit.models import Event

        unknown = sorted(
            spelled
            for spelled in self._written()
            if spelled not in Event.values
        )

        assert unknown == [], f"a caller names an event that does not exist: {unknown}"

    def test_every_exemption_still_names_a_declared_event(self):
        from audit.models import Event

        for name in self.NOT_WRITTEN:
            assert name in Event.values, f"{name} is no longer an event"


class TestTheWords:
    """Every event has a sentence in the app, in both languages.

    Phase 2 Stage 31. `str(Event(value).label)` is **English** — a Django
    enum label, with no `Accept-Language` anywhere near it — and both
    activity endpoints send it. `GET /account/activity/` says so in its
    own documentation: *`event` is the machine value and `label` is the
    English, and the app writes the words from the first of those.*

    The wallet's activity list did not. It showed `label` under a comment
    claiming the sentence *"arrives from the server already written in the
    reader's language"*, which was never true, so a Kiswahili reader read
    an English history of their own documents from Stage 4 to Stage 31
    (risk R78).

    `EventLabels` now writes them, and this is the half that keeps it
    complete: the app's set has to cover every event the server can send.
    The reverse is allowed — the app may know a word for an event this
    server does not have yet, which is how a newer app on an older server
    behaves.
    """

    def labels(self) -> str:
        import pathlib

        root = pathlib.Path(__file__).resolve().parent.parent
        return (root / "mobile/lib/core/l10n/event_labels.dart").read_text(
            encoding="utf-8"
        )

    def test_the_app_has_a_sentence_for_every_event_the_server_sends(self):
        import re

        from audit.models import Event

        worded = set(re.findall(r"'([a-z_]+)' => strings\.", self.labels()))
        missing = sorted(set(Event.values) - worded)

        assert missing == [], (
            "an event the server records and the app has no words for: it "
            "would reach a Kiswahili screen in English — add it to "
            f"`EventLabels` and to both ARB files — {missing}"
        )

    def test_the_app_keeps_the_server_label_as_the_fallback(self):
        """And only as the fallback.

        A newer server's event has to read as its own English sentence
        rather than as `transcript_summarised`, and this build's own word
        has to win where it has one — which is the opposite of
        `DocumentKindLabels`, where the server is the authority on its own
        localised set.
        """
        source = self.labels()

        assert "fallback" in source
        # The order is the rule: this build's word, then the server's.
        assert source.index("EventLabels.known") < source.index(
            "final sent = fallback"
        )

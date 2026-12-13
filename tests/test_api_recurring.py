"""Repeating income and expenses, over HTTP.

Release 2 Phase C. Phases A and B built the arithmetic and the column;
this is the part that actually writes a transaction nobody typed, which
makes it the most consequential endpoint added since the export.

The test worth reading first is
`test_editing_a_generated_row_then_generating_again_writes_nothing`. It
is the gate this whole design exists to pass, and the two requirements it
holds together are incompatible under a content hash:

> Avoid duplicate transactions for the same scheduled occurrence.
>
> Allow users to review and correct automatically generated transactions.
"""

from datetime import date

import pytest

from lifepilot import db, models, recurrence
from lifepilot.models import Transaction

OWNER = 1

RECURRING = "/api/v1/recurring/"
GENERATE = "/api/v1/recurring/generate/"
TRANSACTIONS = "/api/v1/transactions/"
REPORTS = "/api/v1/reports/summary/"

#: The window every report assertion here uses.
#:
#: `period=custom` with `from`/`to`, because the endpoint defaults to the
#: current month and a schedule seeded in early 2026 would fall outside
#: it -- which is exactly how the first version of these tests passed for
#: the wrong reason, reading zeroes out of a window with nothing in it.
WINDOW = {"period": "custom", "from": "2026-01-01", "to": "2026-12-31"}

TODAY = "2026-03-31"


def make(api, **overrides):
    body = {
        "type": "expense",
        "name": "House rent",
        "category": "housing",
        "amount_minor": 400_000,
        "currency": "TZS",
        "frequency": "monthly",
        "start_date": "2026-01-31",
    }
    body.update(overrides)
    return api.post(RECURRING, body, format="json")


def generate(api, when=TODAY):
    return api.post(GENERATE, {"today": when}, format="json")


# --- the schedule -------------------------------------------------------


def test_a_schedule_can_be_created(api):
    made = make(api)

    assert made.status_code == 201
    body = made.json()
    assert body["name"] == "House rent"
    assert body["type"] == "expense"
    assert body["frequency"] == "monthly"
    assert body["status"] == "active"
    assert body["autoconfirm"] is False
    assert body["amount_minor"] == 400_000
    assert body["currency_digits"] == 0, "TZS has no minor unit"
    assert body["last_generated_date"] is None
    assert body["transaction_count"] == 0


def test_creating_one_generates_nothing_on_its_own(api):
    """A schedule is a plan. Nothing is written until a catch-up runs."""
    make(api)

    assert api.get(TRANSACTIONS, {"today": TODAY}).json()["results"] == []


def test_the_next_occurrence_is_computed_not_stored(api):
    body = make(api).json()
    assert body["next_occurrence"] is None or body["next_occurrence"]

    listed = api.get(RECURRING, {"today": "2026-04-01"}).json()["results"]
    assert listed[0]["next_occurrence"] == "2026-04-30"

    later = api.get(RECURRING, {"today": "2026-05-01"}).json()["results"]
    assert later[0]["next_occurrence"] == "2026-05-31"


def test_a_schedule_can_be_edited_without_touching_its_cursor(api):
    """"I corrected the amount" must not re-generate three months."""
    made = make(api).json()
    generate(api)

    carried = api.get(f"{RECURRING}{made['id']}/", {"today": TODAY}).json()
    assert carried["last_generated_date"] == "2026-03-31"

    edited = api.patch(
        f"{RECURRING}{made['id']}/", {"amount_minor": 425_000}, format="json"
    )

    assert edited.status_code == 200
    assert edited.json()["amount_minor"] == 425_000
    assert edited.json()["last_generated_date"] == "2026-03-31"
    assert generate(api).json()["created_count"] == 0


def test_deleting_a_schedule_cancels_it_and_keeps_its_transactions(api):
    """Nothing is deleted. A cancelled schedule is the only record of
    where its transactions came from."""
    made = make(api).json()
    generate(api)
    before = len(api.get(TRANSACTIONS, {"today": TODAY}).json()["results"])
    assert before == 3

    stopped = api.delete(f"{RECURRING}{made['id']}/")

    assert stopped.status_code == 200
    assert stopped.json()["status"] == "cancelled"
    assert api.get(f"{RECURRING}{made['id']}/").status_code == 200
    assert len(api.get(TRANSACTIONS, {"today": TODAY}).json()["results"]) == before


def test_a_cancelled_schedule_generates_nothing_more(api):
    made = make(api).json()
    api.delete(f"{RECURRING}{made['id']}/")

    assert generate(api, "2026-12-31").json()["created_count"] == 0


def test_a_cancelled_schedule_cannot_be_resumed(api):
    """It is over. Starting again is a new schedule with a start date
    somebody chose on purpose."""
    made = make(api).json()
    api.delete(f"{RECURRING}{made['id']}/")

    refused = api.post(f"{RECURRING}{made['id']}/resume/")

    assert refused.status_code == 400
    assert "status" in refused.json()


# --- pausing ------------------------------------------------------------


def test_pausing_stops_generation(api):
    made = make(api).json()
    generate(api, "2026-02-28")

    paused = api.post(f"{RECURRING}{made['id']}/pause/")

    assert paused.status_code == 200
    assert paused.json()["status"] == "paused"
    assert generate(api, "2026-06-30").json()["created_count"] == 0


def test_a_paused_schedule_still_projects_a_next_occurrence(api):
    """*Paused, would next be the 30th* is what somebody needs in order to
    decide whether to resume it."""
    made = make(api).json()
    api.post(f"{RECURRING}{made['id']}/pause/")

    listed = api.get(RECURRING, {"today": "2026-04-01"}).json()["results"]
    assert listed[0]["next_occurrence"] == "2026-04-30"


def test_resuming_does_not_deliver_the_months_that_were_paused(api):
    """The whole reason resuming is a verb and not a field write.

    Without the cursor moving, resuming in June would generate March,
    April and May — the rent nobody paid — and pausing would have meant
    nothing at all.
    """
    made = make(api).json()
    generate(api, "2026-01-31")
    api.post(f"{RECURRING}{made['id']}/pause/")

    api.post(f"{RECURRING}{made['id']}/resume/", {"today": "2026-06-15"}, format="json")

    assert generate(api, "2026-06-15").json()["created_count"] == 0
    assert generate(api, "2026-06-30").json()["created_count"] == 1


# --- generation ---------------------------------------------------------


def test_generation_writes_what_is_owed(api):
    make(api)

    produced = generate(api)

    assert produced.status_code == 200
    body = produced.json()
    assert body["created_count"] == 3
    assert body["more"] is False
    assert body["today"] == TODAY
    assert body["results"][0]["name"] == "House rent"
    assert body["results"][0]["carried_to"] == "2026-03-31"

    rows = api.get(TRANSACTIONS, {"today": TODAY}).json()["results"]
    assert [row["date"] for row in rows] == [
        "2026-03-31",
        "2026-02-28",
        "2026-01-31",
    ], "newest first, and February is the 28th rather than the 3rd of March"


def test_generating_twice_writes_nothing_the_second_time(api):
    make(api)

    assert generate(api).json()["created_count"] == 3
    assert generate(api).json()["created_count"] == 0
    assert len(api.get(TRANSACTIONS, {"today": TODAY}).json()["results"]) == 3


def test_editing_a_generated_row_then_generating_again_writes_nothing(api):
    """The gate this design exists to pass.

    Under a content hash these two requirements are incompatible: identify
    an occurrence by what it says, let the user change what it says, and
    the next run no longer recognises it. The occurrence key identifies
    *where a row came from*, and `db.update_transaction` deliberately
    never recomputes it.
    """
    make(api)
    generate(api)
    rows = api.get(TRANSACTIONS, {"today": TODAY}).json()["results"]
    first = rows[0]["id"]

    edited = api.patch(
        f"{TRANSACTIONS}{first}/",
        {"amount_minor": 425_000, "description": "Rent, ground floor"},
        format="json",
    )
    assert edited.status_code == 200

    again = generate(api)

    assert again.json()["created_count"] == 0
    kept = api.get(TRANSACTIONS, {"today": TODAY}).json()["results"]
    assert len(kept) == 3
    assert kept[0]["description"] == "Rent, ground floor"
    assert kept[0]["amount_minor"] == -425_000


def test_a_generated_row_says_which_schedule_wrote_it(api):
    """Section 5: *users should be able to identify recurring transactions
    separately from manually entered transactions.*"""
    made = make(api).json()
    api.post(
        TRANSACTIONS,
        {
            "type": "expense",
            "amount_minor": 12_000,
            "date": "2026-03-02",
            "category": "food",
            "currency": "TZS",
            "description": "Lunch",
        },
        format="json",
    )
    generate(api)

    rows = api.get(TRANSACTIONS, {"today": TODAY}).json()["results"]
    by_schedule = {row["description"]: row["schedule_id"] for row in rows}

    assert by_schedule["House rent"] == made["id"]
    assert by_schedule["Lunch"] is None, "a hand-entered row names no schedule"


def test_a_schedule_counts_its_own_transactions(api):
    made = make(api).json()
    generate(api)

    detail = api.get(f"{RECURRING}{made['id']}/", {"today": TODAY}).json()

    assert detail["transaction_count"] == 3


def crashed_before_carrying(ledger, schedule_id):
    """Put a schedule back where a crash mid-batch would have left it.

    Raw SQL, because the engine will not produce this state on purpose:
    `carry_recurring_schedule` is monotonic by design, so a cursor cannot
    be rewound through it. `tests/test_ownership.py` does the same thing
    for the same reason — *with raw SQL, because the engine's own writers
    will not produce it any more, which is itself the thing worth
    knowing.*

    The state is real, though. `generate_due` writes every occurrence and
    carries the cursor **once**, at the end, so a process killed between
    the last write and the carry leaves exactly this: rows in the ledger
    and a schedule that still believes it owes them.
    """
    with ledger:
        ledger.execute(
            "UPDATE recurring_schedules SET last_generated_date = NULL "
            "WHERE id = ?",
            (schedule_id,),
        )


def test_a_crash_before_the_cursor_moved_writes_nothing_twice(api, ledger):
    """The occurrence key's own property, which the cursor otherwise hides.

    This test exists because breaking the key did not fail anything: every
    other idempotency test here is satisfied by the cursor, which never
    offers the window a second time. Pull the cursor back and the key is
    the only thing standing between a restarted worker and three
    duplicate rents.
    """
    made = make(api).json()
    assert generate(api).json()["created_count"] == 3

    crashed_before_carrying(ledger, made["id"])

    again = generate(api)

    assert again.json()["created_count"] == 0
    assert len(api.get(TRANSACTIONS, {"today": TODAY}).json()["results"]) == 3


def test_and_an_edited_row_is_still_recognised_after_a_crash(api, ledger):
    """Both halves of the directive's duplicate rule, in the one place
    they can actually be tested together.

    The user corrected the amount; the schedule still thinks it owes the
    occurrence. If the key were the content, this would write a second
    row — which is the failure the whole design is arranged to prevent.
    """
    made = make(api).json()
    generate(api)
    row = api.get(TRANSACTIONS, {"today": TODAY}).json()["results"][0]
    api.patch(
        f"{TRANSACTIONS}{row['id']}/",
        {"amount_minor": 425_000, "description": "Rent, ground floor"},
        format="json",
    )

    crashed_before_carrying(ledger, made["id"])

    assert generate(api).json()["created_count"] == 0
    kept = api.get(TRANSACTIONS, {"today": TODAY}).json()["results"]
    assert len(kept) == 3
    assert kept[0]["description"] == "Rent, ground floor"


def test_the_cursor_is_what_stops_the_ordinary_second_run(api, ledger):
    """Stated so the division of labour is not lost again.

    The key and the cursor stop the same duplicate by different routes,
    and a test that cannot tell which one is working is a test that will
    pass when one of them is deleted.
    """
    made = make(api).json()
    generate(api)

    carried = api.get(f"{RECURRING}{made['id']}/", {"today": TODAY}).json()
    assert carried["last_generated_date"] == "2026-03-31"

    # Nothing is even offered on the second run, which is why removing
    # the occurrence key breaks no other test in this file.
    from lifepilot import recurrence as r

    stored = db.get_recurring_schedule(ledger, made["id"], owner_id=OWNER)
    assert r.due(stored, today=date(2026, 3, 31)).occurrences == ()


# --- what counts --------------------------------------------------------


def test_a_generated_expense_waits_to_be_confirmed(api):
    """The owner's decision Q6, answer C, over the wire."""
    make(api)
    generate(api)

    rows = api.get(TRANSACTIONS, {"today": TODAY}).json()["results"]
    assert [row["status"] for row in rows] == ["scheduled"] * 3

    counted = api.get(REPORTS, WINDOW).json()
    assert counted["totals"]["expense_minor"] == 0
    assert counted["totals"]["count"] == 0, (
        "the rows are in the ledger and in none of the figures"
    )


def test_a_schedule_the_owner_calls_reliable_confirms_itself(api):
    make(api, name="Salary", type="income", category="salary",
         amount_minor=1_500_000, start_date="2026-01-25", autoconfirm=True)

    generate(api)

    rows = api.get(TRANSACTIONS, {"today": TODAY}).json()["results"]
    assert [row["status"] for row in rows] == ["confirmed"] * 3

    counted = api.get(REPORTS, WINDOW).json()
    assert counted["totals"]["income_minor"] == 4_500_000


def test_confirming_brings_a_generated_row_into_the_figures(api):
    make(api)
    generate(api)
    rows = api.get(TRANSACTIONS, {"today": TODAY}).json()["results"]

    for row in rows:
        confirmed = api.post(f"{TRANSACTIONS}{row['id']}/confirm/")
        assert confirmed.status_code == 200
        assert confirmed.json()["status"] == "confirmed"

    counted = api.get(REPORTS, WINDOW).json()
    assert counted["totals"]["expense_minor"] == 1_200_000


def test_a_confirmation_can_be_undone(api):
    """Section 4: *users should be able to update their status
    accordingly* — which is two directions, not one."""
    make(api)
    generate(api)
    row = api.get(TRANSACTIONS, {"today": TODAY}).json()["results"][0]
    api.post(f"{TRANSACTIONS}{row['id']}/confirm/")

    back = api.post(
        f"{TRANSACTIONS}{row['id']}/confirm/", {"confirmed": False}, format="json"
    )

    assert back.status_code == 200
    assert back.json()["status"] == "scheduled"


def test_confirming_something_that_is_not_there(api):
    assert api.post(f"{TRANSACTIONS}9999/confirm/").status_code == 404


def test_a_nonsense_confirmation_flag_is_refused(api):
    make(api)
    generate(api)
    row = api.get(TRANSACTIONS, {"today": TODAY}).json()["results"][0]

    refused = api.post(
        f"{TRANSACTIONS}{row['id']}/confirm/", {"confirmed": "maybe"}, format="json"
    )

    assert refused.status_code == 400
    assert "confirmed" in refused.json()


# --- the cap ------------------------------------------------------------


def test_a_long_catch_up_is_capped_and_says_a_remainder_is_owed(api):
    """A start date a year back must not write 365 transactions inside one
    request and move every figure in the product at once."""
    make(api, name="Daily", frequency="daily", start_date="2026-01-01",
         amount_minor=1_000)

    produced = generate(api, "2026-12-31").json()

    assert produced["created_count"] == recurrence.MAX_CATCH_UP
    assert produced["more"] is True
    assert produced["results"][0]["more"] is True


def test_the_remainder_is_collected_by_the_next_run(api):
    make(api, name="Daily", frequency="daily", start_date="2026-01-01",
         amount_minor=1_000)

    first = generate(api, "2026-12-31").json()["created_count"]
    second = generate(api, "2026-12-31").json()["created_count"]

    assert first == second == recurrence.MAX_CATCH_UP
    assert len(api.get(TRANSACTIONS, {"today": TODAY, "limit": 500}).json()["results"]) == 120


# --- refusals, in the reader's language ---------------------------------


def test_an_interval_belongs_to_a_custom_repeat(api):
    refused = make(api, interval_days=10)

    assert refused.status_code == 400
    assert "interval_days" in refused.json()


def test_a_custom_repeat_needs_an_interval(api):
    refused = make(api, frequency="custom")

    assert refused.status_code == 400
    assert "interval_days" in refused.json()


def test_an_end_date_before_the_start_is_refused(api):
    refused = make(api, end_date="2025-12-01")

    assert refused.status_code == 400
    assert "end_date" in refused.json()


def test_an_income_category_is_not_an_expense_category(api):
    refused = make(api, category="salary")

    assert refused.status_code == 400
    assert "category" in refused.json()


def test_a_refusal_comes_back_in_the_language_that_asked(api):
    """`serializers.validated` is the only way this view reads a body, so
    a Kiswahili client gets Kiswahili — including for the refusals DRF
    raises on its own account."""
    english = api.post(
        RECURRING,
        {"type": "expense", "name": "", "category": "housing",
         "amount_minor": 400_000, "frequency": "monthly",
         "start_date": "2026-01-31"},
        format="json",
        HTTP_ACCEPT_LANGUAGE="en",
    )
    swahili = api.post(
        RECURRING,
        {"type": "expense", "name": "", "category": "housing",
         "amount_minor": 400_000, "frequency": "monthly",
         "start_date": "2026-01-31"},
        format="json",
        HTTP_ACCEPT_LANGUAGE="sw",
    )

    assert english.status_code == swahili.status_code == 400
    assert english.json() != swahili.json()


# --- ownership ----------------------------------------------------------


def test_a_schedule_belongs_to_one_account(api, ledger):
    """Rule 5 over HTTP. The row is written directly for another account,
    because the API has no way to create one for somebody else — which is
    itself the property."""
    mine = make(api).json()
    theirs = db.add_recurring_schedule(
        ledger,
        recurrence.validate(
            kind="expense", name="Someone else", category="housing",
            amount_minor=1, currency="TZS", frequency="monthly",
            start_date=date(2026, 1, 1),
        ),
        owner_id=99,
    )

    listed = api.get(RECURRING, {"today": TODAY}).json()
    assert [row["id"] for row in listed["results"]] == [mine["id"]]
    assert api.get(f"{RECURRING}{theirs}/").status_code == 404
    assert api.patch(
        f"{RECURRING}{theirs}/", {"amount_minor": 2}, format="json"
    ).status_code == 404
    assert api.post(f"{RECURRING}{theirs}/pause/").status_code == 404
    assert api.delete(f"{RECURRING}{theirs}/").status_code == 404


def test_generation_never_crosses_an_account(api, ledger):
    db.add_recurring_schedule(
        ledger,
        recurrence.validate(
            kind="expense", name="Someone else", category="housing",
            amount_minor=500_000, currency="TZS", frequency="monthly",
            start_date=date(2026, 1, 1),
        ),
        owner_id=99,
    )

    assert generate(api).json()["created_count"] == 0
    assert db.list_transactions(ledger, owner_id=99) == []


def test_a_404_rather_than_a_500_for_a_schedule_that_is_not_there(api):
    assert api.get(f"{RECURRING}9999/").status_code == 404
    assert api.post(f"{RECURRING}9999/pause/").status_code == 404


# --- the audit trail ----------------------------------------------------


def test_the_schedule_and_what_it_wrote_are_both_audited(api):
    """Section 7 asks for auditability of generated and modified
    transactions, and section 3 for a record of the schedule itself."""
    from audit.models import AuditEntry

    made = make(api).json()
    generate(api)
    row = api.get(TRANSACTIONS, {"today": TODAY}).json()["results"][0]
    api.post(f"{TRANSACTIONS}{row['id']}/confirm/")
    api.patch(f"{RECURRING}{made['id']}/", {"note": "ground floor"}, format="json")
    api.delete(f"{RECURRING}{made['id']}/")

    events = list(
        AuditEntry.objects.values_list("event", flat=True).order_by("id")
    )

    assert "recurring_created" in events
    assert "recurring_generated" in events
    assert "transaction_confirmed" in events
    assert "recurring_updated" in events
    assert "recurring_cancelled" in events


def test_a_run_that_wrote_nothing_is_not_audited(api):
    """An audit trail that records *nothing happened* is one nobody reads.

    The caller decides how often generation runs — the app calls it on
    every launch — so a notice-free run must cost no row, or opening the
    app twenty times would bury the entries that mean something.
    """
    from audit.models import AuditEntry

    make(api)
    generate(api)
    before = AuditEntry.objects.filter(event="recurring_generated").count()

    generate(api)
    generate(api)

    after = AuditEntry.objects.filter(event="recurring_generated").count()
    assert before == after == 1


# --- the worker's way in ------------------------------------------------
#
# There is no scheduler in this project, so these two are the whole of
# "reliable background scheduling" alongside the app's own call: a job the
# worker can run, and a command a timer could call if one existed.


def pin(monkeypatch, when=date(2026, 3, 31)):
    """Fix the server's day.

    The handler reads `timezone.localdate()` because it has no request to
    take an anchor from, and the command does the same so that what it
    reports and what it queues are measured against one day. Pinning the
    clock is therefore the only way to drive either from a test -- which
    is also the reason the command has no `--today` flag.
    """
    from django.utils import timezone

    monkeypatch.setattr(timezone, "localdate", lambda: when)


def a_schedule(ledger, *, owner=OWNER, **overrides):
    fields = dict(
        kind="expense",
        name="House rent",
        category="housing",
        amount_minor=400_000,
        currency="TZS",
        frequency="monthly",
        start_date=date(2026, 1, 31),
    )
    fields.update(overrides)
    return db.add_recurring_schedule(
        ledger, recurrence.validate(**fields), owner_id=owner
    )


def test_the_handler_writes_what_an_account_is_owed(api, ledger, monkeypatch):
    """`Kind.RECURRENCE`, run the way a worker runs it."""
    from django.utils import timezone

    from jobs import queue
    from jobs.models import Kind

    owner = an_account(api)
    a_schedule(ledger)
    monkeypatch.setattr(timezone, "localdate", lambda: date(2026, 3, 31))

    job = queue.enqueue(owner=owner, kind=Kind.RECURRENCE)
    done = queue.execute(job.pk)

    assert done is None or done.state in ("succeeded", "running")
    assert len(db.list_transactions(ledger, owner_id=owner.pk)) == 3


def test_the_handler_is_idempotent(api, ledger, monkeypatch):
    """Running it twice is free rather than merely safe.

    The only handler in the product whose idempotency is a property of the
    write itself rather than a guard placed before the work.
    """
    from django.utils import timezone

    from jobs import queue
    from jobs.models import Kind

    owner = an_account(api)
    a_schedule(ledger)
    monkeypatch.setattr(timezone, "localdate", lambda: date(2026, 3, 31))

    for _ in range(3):
        job = queue.enqueue(
            owner=owner, kind=Kind.RECURRENCE, idempotency_key=None
        )
        queue.execute(job.pk)

    assert len(db.list_transactions(ledger, owner_id=owner.pk)) == 3


def test_the_handler_does_nothing_for_an_account_that_is_gone(api, ledger):
    """Queued, then the account was deleted. Not a failure: the work is
    moot and nothing is wrong."""
    from lifepilot_api import recurrence_job

    class Gone:
        owner_id = 99_999
        target_id = None

    recurrence_job.generate_for_an_account(Gone())


def test_the_command_queues_one_job_per_account_with_something_owed(
    api, ledger, monkeypatch
):
    from io import StringIO

    from django.core.management import call_command
    from jobs.models import Kind, ProcessingJob

    pin(monkeypatch)
    an_account(api)
    a_schedule(ledger)
    out = StringIO()

    call_command("generate_recurring", stdout=out)

    assert "3 occurrence(s) owed" in out.getvalue()
    assert ProcessingJob.across_accounts.filter(kind=Kind.RECURRENCE).count() == 1


def test_the_command_writes_nothing_on_a_dry_run(api, ledger, monkeypatch):
    from io import StringIO

    from django.core.management import call_command
    from jobs.models import Kind, ProcessingJob

    pin(monkeypatch)
    an_account(api)
    a_schedule(ledger)
    out = StringIO()

    call_command(
        "generate_recurring", "--dry-run", stdout=out
    )

    assert "owed" in out.getvalue()
    assert ProcessingJob.across_accounts.filter(kind=Kind.RECURRENCE).count() == 0
    assert db.list_transactions(ledger, owner_id=OWNER) == []


def test_the_command_skips_an_account_with_nothing_owed(api, ledger, monkeypatch):
    from io import StringIO

    from django.core.management import call_command
    from jobs.models import Kind, ProcessingJob

    pin(monkeypatch)
    an_account(api)
    out = StringIO()
    call_command("generate_recurring", stdout=out)

    assert "0 account(s) queued" in out.getvalue()
    assert ProcessingJob.across_accounts.filter(kind=Kind.RECURRENCE).count() == 0


def test_running_the_command_twice_in_a_day_is_one_job(api, ledger, monkeypatch):
    """Generation is idempotent either way; this keeps the job table from
    filling with duplicates of work already done."""
    from io import StringIO

    from django.core.management import call_command
    from jobs.models import Kind, ProcessingJob

    pin(monkeypatch)
    an_account(api)
    a_schedule(ledger)

    call_command("generate_recurring", stdout=StringIO())
    call_command("generate_recurring", stdout=StringIO())

    assert ProcessingJob.across_accounts.filter(kind=Kind.RECURRENCE).count() == 1


def test_the_command_runs_the_work_when_asked(api, ledger, monkeypatch):
    from io import StringIO

    from django.core.management import call_command

    pin(monkeypatch)
    an_account(api)
    a_schedule(ledger)

    call_command(
        "generate_recurring", "--run", stdout=StringIO()
    )

    assert len(db.list_transactions(ledger, owner_id=OWNER)) == 3


def an_account(api):
    """The signed-in account's row, which its first request creates.

    `accounts.User` is written on first sign-in, so a test that only
    touches the ledger has no account to attribute anything to -- which
    is how the first version of these tests failed, with
    `UnscopedQuery: a query needs an owner; None is not one` from the
    handler and a cheerful "0 account(s) queued" from the command.

    Asserted rather than assumed, because `OWNER` is 1 everywhere in this
    file and a fixture that ever handed out a different id would make
    every schedule here belong to nobody.
    """
    api.get(RECURRING, {"today": TODAY})

    from django.contrib.auth import get_user_model

    owner = get_user_model().objects.first()
    assert owner is not None and owner.pk == OWNER
    return owner


# --- the notice ---------------------------------------------------------
#
# Release 2 Phase D. `generate_due` writes its own notices, which is a
# departure from `sweeps.py`'s *decide nothing* posture and is justified by
# there being two callers: a caller that forgot would produce the silent
# failure, transactions appearing in somebody's ledger with nothing to tell
# them. These are what hold that.


def notices(ledger, *, owner=OWNER):
    return db.list_notifications(ledger, owner_id=owner)


def test_generating_tells_the_owner_what_it_recorded(api, ledger):
    an_account(api)
    a_schedule(ledger)

    api.post(GENERATE, {"today": "2026-03-31"}, format="json")

    written = notices(ledger)
    assert len(written) == 1
    assert written[0]["kind"] == "recurring_generated"
    assert written[0]["template"] == "recurring_to_confirm"
    assert written[0]["target"] == "transactions"


def test_a_schedule_that_confirms_itself_says_so_differently(api, ledger):
    """Two templates, and the difference is whether the reader has to do
    anything. Wording them the same way would bury the ones that need
    attention."""
    an_account(api)
    a_schedule(ledger, autoconfirm=True)

    api.post(GENERATE, {"today": "2026-03-31"}, format="json")

    assert notices(ledger)[0]["template"] == "recurring_recorded"


def test_the_quiet_wording_names_no_amount_and_no_schedule(api, ledger):
    """A lock screen is read by whoever is holding the phone, which is not
    always its owner."""
    an_account(api)
    a_schedule(ledger)

    api.post(GENERATE, {"today": "2026-03-31"}, format="json")

    written = notices(ledger)[0]
    assert "House rent" not in written["quiet_title"]
    assert "House rent" not in written["quiet_body"]
    assert "400" not in written["quiet_body"]


def test_a_run_that_wrote_nothing_writes_no_notice(api, ledger):
    """The app calls generation on every launch. A notice per launch would
    bury the ones that mean something."""
    an_account(api)
    a_schedule(ledger)

    api.post(GENERATE, {"today": "2026-03-31"}, format="json")
    api.post(GENERATE, {"today": "2026-03-31"}, format="json")
    api.post(GENERATE, {"today": "2026-03-31"}, format="json")

    assert len(notices(ledger)) == 1


def test_a_later_run_that_reaches_further_is_a_new_notice(api, ledger):
    """Keyed on the date the run carried the schedule to, so *more arrived*
    is a different thing to say from *this arrived*."""
    an_account(api)
    a_schedule(ledger)

    api.post(GENERATE, {"today": "2026-03-31"}, format="json")
    api.post(GENERATE, {"today": "2026-05-31"}, format="json")

    written = notices(ledger)
    assert len(written) == 2
    assert len({row["key"] for row in written}) == 2


def test_a_channel_that_is_off_writes_nothing(api, ledger):
    """Generation writes the notice; the **preference** decides whether it
    is kept. An inbox that fills with things the user said they did not
    want is the same intrusion by a quieter route."""
    an_account(api)
    a_schedule(ledger)

    db.write_preferences(
        ledger,
        owner_id=OWNER,
        channels={"recurring_generated": False},
        quiet_content=True,
        reminder_minute=1200,
        reminder_days=(),
        enabled=True,
    )

    api.post(GENERATE, {"today": "2026-03-31"}, format="json")

    assert notices(ledger) == []
    assert len(db.list_transactions(ledger, owner_id=OWNER)) == 3, (
        "the transactions are still written — the preference is about "
        "being told, not about recording"
    )

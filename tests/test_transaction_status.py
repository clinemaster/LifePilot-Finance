"""Whether a transaction is a record of money that moved.

Release 2 Phase B, the owner's decision **Q6**. The directive asks for two
things that pull against each other:

> Automatically generated recurring expenses and income are initially
> system-recorded entries, **not proof that money has actually been
> received or paid.** (section 4)

> Automatically generated income should contribute to the relevant income
> summaries and reports. (section 5)

Both at once would put money nobody spent into every figure in the
product. The answer taken is **C**: a transaction says which it is, a
schedule says per schedule which kind it writes, and the engine answers
the two questions separately —

- **what happened** is `reports.py`, which counts `confirmed` only;
- **what is in my ledger** is `db.py`'s readers, which count everything,
  because a scheduled row the owner cannot see is one they can never
  confirm or correct.

The gate worth reading first is `test_adding_a_scheduled_row_changes_no
_report`. It does not check one figure against a number somebody typed
into a test: it photographs **every** report, adds a scheduled
transaction, photographs them again, and requires the two to be
identical. A report added later is covered the day it is written, and a
report that stopped counting *anything* would fail the test below it.
"""

from __future__ import annotations

import re
import tempfile
from datetime import date as Date
from pathlib import Path

import pytest

from lifepilot import db, models, reports, services
from lifepilot.filters import TransactionQuery
from lifepilot.models import Transaction

OWNER = 1


@pytest.fixture()
def ledger():
    path = Path(tempfile.mkdtemp()) / "status.db"
    with db.connect(path) as conn:
        db.migrate(conn)
        yield conn


def a_confirmed_expense(conn, *, amount=100_000, when="2026-12-01", category="food"):
    stored, _ = services.create_transaction(
        conn,
        kind="expense",
        amount_minor=amount,
        date=when,
        currency="TZS",
        category=category,
        description="Market",
        owner_id=OWNER,
    )
    return stored


def a_scheduled_expense(
    conn, *, amount=400_000, when="2026-12-01", category="housing", schedule_id=5
):
    stored, _ = services.create_transaction(
        conn,
        kind="expense",
        amount_minor=amount,
        date=when,
        currency="TZS",
        category=category,
        description="Rent",
        status=models.SCHEDULED,
        schedule_id=schedule_id,
        idempotency_key=f"recurring:{OWNER}:{schedule_id}:{when}",
        owner_id=OWNER,
    )
    return stored


#: Every figure this engine computes from the transactions table.
#:
#: Named by hand and then **counted against the module**, by
#: `test_every_statement_over_transactions_says_what_it_counts` — so this
#: list cannot quietly fall behind `reports.py`.
def every_report(conn) -> dict:
    window = ("2026-01-01", "2026-12-31")
    return {
        "summary": reports.summary(
            conn, owner_id=OWNER, start=window[0], end=window[1]
        ),
        "by_category": reports.by_category(
            conn, owner_id=OWNER, start=window[0], end=window[1]
        ),
        "monthly_trend": reports.monthly_trend(conn, owner_id=OWNER, months=12),
        "budget_report": reports.budget_report(conn, "2026-12", owner_id=OWNER),
        "available_years": reports.available_years(conn, owner_id=OWNER),
        "month_series": reports.month_series(conn, 2026, owner_id=OWNER),
        "yearly_summaries": reports.yearly_summaries(conn, owner_id=OWNER),
        "totals_by_currency": reports.totals_by_currency(
            conn, TransactionQuery(), owner_id=OWNER
        ),
        "bucket_series": reports.bucket_series(
            conn, [("2026-12-01", "2026-12-15"), ("2026-12-16", "2026-12-31")],
            owner_id=OWNER,
        ),
        "currencies_present": reports.currencies_present(conn, owner_id=OWNER),
    }


# --- the property ---------------------------------------------------------


def test_adding_a_scheduled_row_changes_no_report(ledger):
    """The whole of Phase B in one assertion.

    Photographed rather than asserted figure by figure, so a report added
    to `reports.py` later is covered without anybody remembering to cover
    it — the trick `test_isolation.py` uses on the engine.
    """
    a_confirmed_expense(ledger)
    before = every_report(ledger)

    a_scheduled_expense(ledger)
    after = every_report(ledger)

    assert after == before


def test_but_a_confirmed_row_does_change_them(ledger):
    """Guards the test above from passing because nothing counts anything.

    Without this, a `WHERE status = 'nonsense'` in all ten statements
    would make every report empty and the property above would hold
    perfectly.
    """
    a_confirmed_expense(ledger)
    before = every_report(ledger)

    a_confirmed_expense(ledger, amount=7_000, category="transport")
    after = every_report(ledger)

    assert after != before
    assert after["summary"].expense_cents == 107_000


def test_confirming_a_scheduled_row_brings_it_into_the_figures(ledger):
    a_confirmed_expense(ledger)
    scheduled = a_scheduled_expense(ledger)

    assert reports.summary(ledger, owner_id=OWNER).expense_cents == 100_000

    services.set_transaction_status(
        ledger, scheduled.id, status=models.CONFIRMED, owner_id=OWNER
    )

    counted = reports.summary(ledger, owner_id=OWNER)
    assert counted.expense_cents == 500_000
    assert counted.count == 2


def test_a_scheduled_expense_does_not_consume_a_budget(ledger):
    """Section 5 asks that recurring expenses show in budget consumption.
    They do — once they are confirmed, which for a schedule the owner
    marked as reliable is the moment they are written."""
    services.create_budget(
        ledger,
        kind="category",
        amount_minor=500_000,
        category="housing",
        month="2026-12",
        currency="TZS",
        owner_id=OWNER,
    )
    scheduled = a_scheduled_expense(ledger)

    held = reports.budget_report(ledger, "2026-12", owner_id=OWNER)
    assert [line.spent_cents for line in held] == [0]

    services.set_transaction_status(
        ledger, scheduled.id, status=models.CONFIRMED, owner_id=OWNER
    )

    spent = reports.budget_report(ledger, "2026-12", owner_id=OWNER)
    assert [line.spent_cents for line in spent] == [400_000]


# --- the ledger sees everything -------------------------------------------


def test_the_ledger_holds_a_scheduled_row(ledger):
    """A scheduled row the owner cannot see is one they can never confirm
    or correct, which is what section 4 asks them to be able to do."""
    a_confirmed_expense(ledger)
    scheduled = a_scheduled_expense(ledger)

    assert len(db.list_transactions(ledger, owner_id=OWNER)) == 2
    assert db.get_transaction(ledger, scheduled.id, owner_id=OWNER) is not None

    found = db.query_transactions(ledger, TransactionQuery(), owner_id=OWNER)
    assert len(found) == 2
    assert db.count_transactions(ledger, TransactionQuery(), owner_id=OWNER) == 2


def test_the_fingerprint_still_finds_a_scheduled_row(ledger):
    """The one that would be a duplicate-transaction defect if it broke.

    Generation asks "have I written this occurrence?" through the
    fingerprint. If that read skipped scheduled rows, every unconfirmed
    occurrence would be generated again on the next catch-up — the exact
    failure `recurrence.occurrence_key` exists to prevent, arriving
    through the back door.
    """
    key = f"recurring:{OWNER}:5:2026-12-01"
    a_scheduled_expense(ledger)

    again = db.get_by_fingerprint(
        ledger, services._fingerprint_for(key), owner_id=OWNER
    )
    assert again is not None
    assert again.is_scheduled


def test_generating_the_same_occurrence_twice_writes_one_row(ledger):
    """And the same through the front door, which is what Phase C will do."""
    first = a_scheduled_expense(ledger)
    second = a_scheduled_expense(ledger)

    assert first.id == second.id
    assert len(db.list_transactions(ledger, owner_id=OWNER)) == 1


def test_an_edited_generated_row_is_still_recognised(ledger):
    """The requirement that fights itself, resolved.

    Section 4 asks that generated transactions be correctable *and* that
    occurrences not be duplicated. `db.update_transaction` deliberately
    never recomputes the fingerprint, so correcting the amount leaves the
    occurrence identifiable.
    """
    stored = a_scheduled_expense(ledger)

    services.replace_transaction(
        ledger, stored.id, amount_minor=425_000, owner_id=OWNER
    )
    again = a_scheduled_expense(ledger)

    assert again.id == stored.id
    assert len(db.list_transactions(ledger, owner_id=OWNER)) == 1
    assert db.get_transaction(ledger, stored.id, owner_id=OWNER).amount_cents == -425_000


def test_a_schedules_own_transactions_can_be_listed(ledger):
    a_confirmed_expense(ledger)
    a_scheduled_expense(ledger, schedule_id=5)
    a_scheduled_expense(ledger, schedule_id=9, when="2026-12-05")

    assert len(db.list_schedule_transactions(ledger, 5, owner_id=OWNER)) == 1
    assert len(db.list_schedule_transactions(ledger, 9, owner_id=OWNER)) == 1
    assert db.list_schedule_transactions(ledger, 5, owner_id=2) == []


# --- changing a status ----------------------------------------------------


def test_a_status_change_is_idempotent(ledger):
    """The gesture that gets repeated is a tap on a slow connection."""
    scheduled = a_scheduled_expense(ledger)

    once = services.set_transaction_status(
        ledger, scheduled.id, status=models.CONFIRMED, owner_id=OWNER
    )
    twice = services.set_transaction_status(
        ledger, scheduled.id, status=models.CONFIRMED, owner_id=OWNER
    )

    assert once.id == twice.id == scheduled.id
    assert twice.is_confirmed


def test_a_confirmed_row_can_be_put_back(ledger):
    """Section 4: *users should be able to update their status
    accordingly* — which is two directions, not one."""
    stored = a_confirmed_expense(ledger)

    back = services.set_transaction_status(
        ledger, stored.id, status=models.SCHEDULED, owner_id=OWNER
    )

    assert back.is_scheduled
    assert reports.summary(ledger, owner_id=OWNER).count == 0


def test_an_unknown_status_is_refused(ledger):
    stored = a_confirmed_expense(ledger)

    with pytest.raises(services.InvalidTransaction) as refused:
        services.set_transaction_status(
            ledger, stored.id, status="maybe", owner_id=OWNER
        )

    assert refused.value.field == "status"
    assert refused.value.code == "transaction.status.invalid"


def test_a_status_cannot_be_changed_by_another_account(ledger):
    stored = a_scheduled_expense(ledger)

    assert (
        services.set_transaction_status(
            ledger, stored.id, status=models.CONFIRMED, owner_id=2
        )
        is None
    )
    assert db.get_transaction(ledger, stored.id, owner_id=OWNER).is_scheduled


def test_the_storage_layer_scopes_a_status_change_on_its_own_account(ledger):
    """Driven directly, because the service layer hid this.

    `services.set_transaction_status` reads the row with the owner before
    writing, so removing the `user_id` clause from the statement underneath
    it changed nothing observable and the gate above could not fail. Rule 5
    is per layer — every statement carries the owner — so the statement
    gets a test that reaches it.
    """
    stored = a_scheduled_expense(ledger)

    assert not db.set_transaction_status(
        ledger, stored.id, models.CONFIRMED, owner_id=2
    )
    assert db.get_transaction(ledger, stored.id, owner_id=OWNER).is_scheduled

    assert db.set_transaction_status(
        ledger, stored.id, models.CONFIRMED, owner_id=OWNER
    )
    assert db.get_transaction(ledger, stored.id, owner_id=OWNER).is_confirmed


def test_a_missing_transaction_answers_none(ledger):
    assert (
        services.set_transaction_status(
            ledger, 9999, status=models.CONFIRMED, owner_id=OWNER
        )
        is None
    )


def test_an_edit_does_not_change_a_status_or_a_schedule(ledger):
    """An edit is somebody correcting what a record says; confirming is
    somebody asserting that it happened. Two acts, and only one of them
    reaches these columns."""
    stored = a_scheduled_expense(ledger)

    services.replace_transaction(
        ledger, stored.id, description="Rent, ground floor", owner_id=OWNER
    )

    again = db.get_transaction(ledger, stored.id, owner_id=OWNER)
    assert again.description == "Rent, ground floor"
    assert again.is_scheduled
    assert again.schedule_id == 5


# --- the defaults are the migration ---------------------------------------


def test_a_transaction_written_the_ordinary_way_records_money_that_moved(ledger):
    """Every caller from before Phase B keeps writing what it wrote."""
    stored = a_confirmed_expense(ledger)

    assert stored.is_confirmed
    assert not stored.is_recurring
    assert stored.schedule_id == models.MANUAL


def test_a_row_from_before_the_columns_existed_reads_as_confirmed():
    """`Transaction.from_row` reads both defensively, the same way it reads
    `currency` and the timestamps, so a connection opened against a
    database the migration has not reached still produces a usable record.
    """

    class Row(dict):
        def keys(self):
            return super().keys()

    row = Row(
        id=1,
        date="2026-12-01",
        description="Lunch",
        amount_cents=-12_000,
        account="default",
        category="food",
        notes="",
    )

    stored = Transaction.from_row(row)

    assert stored.status == models.CONFIRMED
    assert stored.schedule_id == models.MANUAL


def a_v12_ledger(path) -> object:
    """A database built by the version before Phase B, with a row in it.

    Built the long way on purpose. The first attempt at the test below
    used the migrated fixture and re-ran `db.migrate`, which is a no-op on
    a database already at v13 — so the row was written *through* the new
    column with an explicit value and the migration's `DEFAULT` never
    applied to anything. The test passed with the default inverted, which
    is how that was found: **the most important decision in this phase was
    the one thing not being tested.**

    `tests/test_migrations.py` upgrades from the previous version for
    exactly this reason; this is the same move, narrowed to the one
    column.
    """
    from lifepilot import dialect

    conn = dialect.open_connection(path, tables_with_id=db.TABLES_WITH_ID)
    conn.executescript(db.SCHEMA)
    for version in range(2, 13):
        db.MIGRATIONS[version](conn)
    conn.dialect.set_schema_version(conn, 12)
    conn.commit()

    held = conn.dialect.table_columns(conn, "transactions")
    assert "status" not in held, "v12 has no status column, which is the point"

    # Raw SQL, because the engine's own writer now names a column this
    # database does not have — which is itself what an old database is.
    with conn:
        conn.execute(
            """INSERT INTO transactions
                   (user_id, date, description, amount_cents, account,
                    category, notes, fingerprint, currency, created_at,
                    updated_at)
               VALUES (?, '2026-12-01', 'Market', -100000, 'default',
                       'food', '', 'fp-v12', 'TZS', '', '')""",
            (OWNER,),
        )
    return conn


def test_upgrading_a_ledger_leaves_every_row_counting(tmp_path):
    """The difference between additive in schema and additive in meaning.

    A migration can be additive in schema and still change what existing
    rows **mean**. Defaulting `status` to `scheduled` would have turned a
    year of somebody's recorded spending into a forecast, and every figure
    in the product would have moved the moment the migration ran.
    """
    conn = a_v12_ledger(tmp_path / "v12.db")

    reached = db.migrate(conn)

    assert reached == db.SCHEMA_VERSION
    stored = db.list_transactions(conn, owner_id=OWNER)
    assert len(stored) == 1
    assert stored[0].is_confirmed, "an existing row stopped counting"
    assert stored[0].schedule_id == models.MANUAL

    counted = reports.summary(conn, owner_id=OWNER)
    assert counted.count == 1
    assert counted.expense_cents == 100_000
    conn.close()


def test_the_upgrade_can_be_interrupted_and_retried(tmp_path):
    """The trap v11 fell into: the runner stamps a version only after the
    step commits, so a bare `ALTER TABLE ADD COLUMN` on the retry fails
    with "duplicate column" and strands the database for good."""
    conn = a_v12_ledger(tmp_path / "retry.db")

    db.MIGRATIONS[13](conn)
    db.MIGRATIONS[13](conn)

    assert db.list_transactions(conn, owner_id=OWNER)[0].is_confirmed
    conn.close()


# --- the rule is stated once ----------------------------------------------


def test_the_clause_names_the_status_the_model_defines():
    """Two spellings of one rule is the thing this project keeps finding.

    The fragment is a literal rather than a `?` parameter, deliberately —
    see `reports._COUNTED` — so this is what stops it drifting from
    `models.CONFIRMED`.
    """
    assert reports._COUNTED == f" AND status = '{models.CONFIRMED}'"
    assert models.CONFIRMED in reports._COUNTED
    assert models.SCHEDULED not in reports._COUNTED


def test_every_statement_over_transactions_says_what_it_counts():
    """A query added to `reports.py` without the clause fails the build.

    Read from the source rather than trusted, because the failure it
    guards against is silent: a new report that counted scheduled rows
    would simply be wrong, with nothing to say so. The count also holds
    `every_report` above honest — ten statements, ten reports swept.
    """
    source = Path(reports.__file__).read_text(encoding="utf-8")

    statements = len(re.findall(r"FROM transactions", source))
    counted = source.count("{_COUNTED}")

    assert statements == 10, f"reports.py now has {statements} reads"
    assert counted == statements, (
        f"{statements} statements read the transactions table and {counted} "
        "say what they count — add `{_COUNTED}` to the new one, or move the "
        "read to db.py if it is meant to see the whole ledger"
    )

    # Release 2 Phase J. The second clause every statement needs, held
    # the same way and for the same reason: a report added later without
    # it would count a loan as income and an asset purchase as spending,
    # which §3 of that phase's directive forbids by name.
    transfers = source.count("{_EARNED_OR_SPENT}")
    assert transfers == statements, (
        f"{statements} statements read the transactions table and "
        f"{transfers} exclude transfers — add `{{_EARNED_OR_SPENT}}` to the "
        "new one"
    )
    assert len(every_report(_an_empty_ledger())) == statements


def _an_empty_ledger():
    path = Path(tempfile.mkdtemp()) / "sweep.db"
    conn = db.connect(path).__enter__()
    db.migrate(conn)
    return conn


def test_the_ledgers_readers_deliberately_do_not_carry_the_clause():
    """The other half of the rule, and it has to be asserted too.

    `db.py` holds the readers that answer *what is in my ledger*, and a
    `status` filter leaking into one of them would hide a scheduled row
    from the person who has to confirm it. Stated here rather than left
    as an absence, because an absence is what nobody notices changing.
    """
    source = Path(db.__file__).read_text(encoding="utf-8")

    # The writer sets it, the dedicated setter changes it, and the
    # migration creates it. Nothing else in this module may mention it.
    reads = [
        line.strip()
        for line in source.splitlines()
        if "status" in line and "SELECT" in line.upper()
    ]
    assert reads == [], reads

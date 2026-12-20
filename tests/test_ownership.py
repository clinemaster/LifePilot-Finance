"""Attributing a ledger to the account that owns it.

Step 4 added the column and the backfill; step 5 made every write carry its
owner. The second changed what the first could assert: **a record written the
ordinary way is no longer unowned**, so the only unowned rows left are the
ones an upgrade produces. `an_upgraded_ledger` builds that state
deliberately, with raw SQL, because the engine's own writers will not produce
it any more — which is itself the thing worth knowing.

The property worth protecting is narrow and important: the backfill may
**only** ever touch rows that belong to nobody. A backfill that could move an
owned record is not a backfill, it is a transfer.
"""

from __future__ import annotations

from datetime import date

import pytest

from lifepilot import db, recurrence, services
from lifepilot.models import Budget, Rule, Transaction

#: The account every record in these tests belongs to.
#:
#: Ownership is a required argument since step 5 (Rule 5), so a test names an
#: owner like any other caller. `test_isolation.py` passes its own ids.
OWNER = 1


def a_ledger(conn) -> None:
    """Records written the ordinary way, which since step 5 means owned."""
    db.add_transaction(
        conn,
        Transaction(date(2026, 11, 4), "Mamboz lunch", -12_000, currency="TZS"),
        owner_id=OWNER,
    )
    db.add_transaction(
        conn,
        Transaction(date(2026, 11, 5), "Salary", 250_000, currency="TZS"),
        owner_id=OWNER,
    )
    db.add_rule(conn, Rule(pattern="mamboz", category="food"), owner_id=OWNER)


def unowned_transaction(conn, fingerprint: str, description: str, amount: int) -> None:
    """One row as migration v9 leaves it: present, owned by nobody."""
    with conn:
        conn.execute(
            """INSERT INTO transactions
                   (user_id, date, description, amount_cents, account, category,
                    notes, fingerprint, currency, created_at, updated_at)
               VALUES (?, '2026-11-04', ?, ?, 'default', 'uncategorized', '',
                       ?, 'TZS', '', '')""",
            (db.UNASSIGNED_OWNER, description, amount, fingerprint),
        )


def an_upgraded_ledger(conn) -> None:
    """A ledger written before ownership existed, just upgraded.

    The only way unowned rows exist now, and so the only thing the backfill
    is for.
    """
    unowned_transaction(conn, "fp-upgraded-1", "Mamboz lunch", -12_000)
    unowned_transaction(conn, "fp-upgraded-2", "Salary", 250_000)
    with conn:
        conn.execute(
            """INSERT INTO rules (user_id, pattern, category, priority, is_regex)
               VALUES (?, 'mamboz', 'food', 100, 0)""",
            (db.UNASSIGNED_OWNER,),
        )


# --- what step 5 changed --------------------------------------------------


def test_a_written_record_carries_its_owner(conn):
    """Step 4's note that new records arrive unowned was true of step 4 only.

    It is now the opposite, which is what makes the backfill a one-time
    upgrade task rather than something to re-run before scoping is enabled.
    """
    a_ledger(conn)

    assert sum(db.count_unassigned(conn).values()) == 0
    assert db.owners_present(conn) == {OWNER}


def test_a_fresh_database_has_nothing_to_assign(conn):
    assert sum(db.count_unassigned(conn).values()) == 0


def test_an_upgraded_ledger_is_what_the_backfill_is_for(conn):
    an_upgraded_ledger(conn)

    pending = db.count_unassigned(conn)
    assert pending["transactions"] == 2
    assert pending["rules"] == 1


def test_an_unowned_record_belongs_to_nobody_not_to_everybody(conn):
    """Scoping makes step 4's sentinel argument observable.

    `DEFAULT 0` was chosen over `DEFAULT 1` so an un-attributed record would
    be invisible rather than somebody else's. Now that queries are scoped,
    that is a behaviour rather than an argument.
    """
    an_upgraded_ledger(conn)

    assert db.list_transactions(conn, owner_id=1) == []
    assert db.list_transactions(conn, owner_id=2) == []
    assert db.count_unassigned(conn)["transactions"] == 2


# --- the engine's half of the backfill ------------------------------------


def test_assigning_an_owner_claims_every_unowned_row(conn):
    an_upgraded_ledger(conn)

    changed = db.assign_owner(conn, 7)

    assert changed["transactions"] == 2
    assert changed["rules"] == 1
    assert sum(db.count_unassigned(conn).values()) == 0
    assert db.owners_present(conn) == {7}
    assert len(db.list_transactions(conn, owner_id=7)) == 2


def test_assigning_twice_changes_nothing_the_second_time(conn):
    an_upgraded_ledger(conn)

    db.assign_owner(conn, 7)
    again = db.assign_owner(conn, 7)

    assert sum(again.values()) == 0


def test_an_owned_record_is_never_moved(conn):
    """The property that makes this a backfill and not a transfer."""
    an_upgraded_ledger(conn)
    db.assign_owner(conn, 7)

    unowned_transaction(conn, "fp-upgraded-3", "Daladala", -1_500)
    changed = db.assign_owner(conn, 9)

    assert changed["transactions"] == 1
    held = {
        row[0]: row[1]
        for row in conn.execute(
            "SELECT user_id, COUNT(*) FROM transactions GROUP BY user_id"
        )
    }
    assert held == {7: 2, 9: 1}


def test_the_sentinel_cannot_own_anything(conn):
    an_upgraded_ledger(conn)

    with pytest.raises(ValueError):
        db.assign_owner(conn, db.UNASSIGNED_OWNER)

    assert db.count_unassigned(conn)["transactions"] == 2


def test_every_owned_table_is_covered(conn):
    """A table added to OWNED_TABLES must be counted and assigned.

    Both functions iterate the same tuple, so this asserts the tuple is the
    single source of truth rather than one of two lists that can drift.
    """
    assert set(db.count_unassigned(conn)) == set(db.OWNED_TABLES)
    assert set(db.assign_owner(conn, 1)) == set(db.OWNED_TABLES)


# --- forgetting an owner --------------------------------------------------
#
# The other direction, added in Stage 13 for account deletion. The backfill
# may only ever touch rows belonging to nobody; the purge may only ever
# touch rows belonging to **one** account, and must leave none of them.


def a_whole_ledger(conn, owner: int) -> None:
    """One row in every table a purge has to reach.

    Written through the engine's own writers, so the rows are shaped the
    way real ones are — except `rules`, which nothing has written since
    v10 replaced it with `categorization_rules` and which still carries a
    `user_id` a purge must clear.
    """
    db.add_transaction(
        conn,
        Transaction(date(2026, 11, 4), "Lunch", -12_000, currency="TZS"),
        owner_id=owner,
    )
    db.add_rule(conn, Rule("lunch", "food"), owner_id=owner)
    # The pattern carries the owner because this table's uniqueness does
    # not: `(pattern, category)` alone, which is the defect D40 replaced it
    # over and the reason two accounts cannot share a legacy rule.
    conn.execute(
        "INSERT INTO rules (user_id, pattern, category, priority, is_regex) "
        "VALUES (?, ?, 'food', 100, 0)",
        (owner, f"legacy-{owner}"),
    )
    conn.commit()
    db.set_budget(conn, Budget("food", 200_000), owner_id=owner)
    goal_id = db.add_savings_goal(
        conn, name="Boda", target=500_000, currency="TZS", owner_id=owner
    )
    db.add_goal_movement(
        conn,
        goal_id=goal_id,
        kind="contribution",
        amount=50_000,
        currency="TZS",
        date="2026-11-06",
        owner_id=owner,
    )
    db.add_recurring_schedule(
        conn,
        recurrence.validate(
            kind="expense",
            name="House rent",
            category="housing",
            amount_minor=400_000,
            currency="TZS",
            frequency=recurrence.MONTHLY,
            start_date=date(2026, 1, 1),
        ),
        owner_id=owner,
    )
    db.add_custom_category(
        conn, owner_id=owner, kind="expense", slug="shule", label="Shule"
    )
    # Release 2 Phase J. A rate somebody recorded is theirs -- two people
    # converting on the same day may hold different ones, because a rate
    # is what *they* were given -- so a purge has to take it.
    db.add_exchange_rate(
        conn,
        source="USD",
        target="TZS",
        from_minor=100,
        to_minor=2_550,
        effective_on="2026-11-01",
        owner_id=owner,
    )
    # Release 2 Phase K. A statement somebody issued holds the figures it
    # said at the time, so a purge that left one behind would leave a
    # deleted account's net worth readable.
    db.add_saved_statement(
        conn,
        kind="position",
        title="As at 30 June",
        as_of="2026-06-30",
        figures='{"TZS":{"net_worth_minor":1}}',
        owner_id=owner,
    )
    conversation_id = db.add_conversation(conn, title="Hello", owner_id=owner)
    db.add_message(
        conn,
        conversation_id=conversation_id,
        role="user",
        content="How much did I spend?",
        owner_id=owner,
    )
    db.add_notification(
        conn,
        owner_id=owner,
        key=f"{owner}-notice",
        kind="budget",
        title="Over budget",
        body="Food is over.",
    )
    db.write_preferences(
        conn,
        owner_id=owner,
        channels={"budget_alerts": True},
        quiet_content=True,
        reminder_minute=1200,
        reminder_days=(),
        enabled=True,
    )
    # Release 2 Phase I. One of each, because a purge that left a ledger
    # account behind would leave the journal lines pointing at it and the
    # account's net worth recoverable from a deleted account's books.
    #
    # Written through `services` rather than through `db`, deliberately:
    # the ledger account, the domain row and the opening entry are made
    # together there, so this fixture cannot drift into writing a
    # combination the product never produces.
    services.create_financial_account(
        conn,
        name="CRDB current",
        account_type="bank",
        institution="CRDB",
        currency="TZS",
        opened_on="2026-01-15",
        opening_balance_minor=400_000,
        owner_id=owner,
    )
    plot = services.create_asset(
        conn,
        name="Plot, Mbezi",
        category="land",
        currency="TZS",
        value_minor=25_000_000,
        valued_on="2026-02-01",
        owner_id=owner,
    )
    # The one cross-runner reference in the schema. It holds an id and no
    # foreign key, so nothing but the purge can clean it up.
    db.link_asset_document(conn, plot["id"], 7, owner_id=owner)
    services.create_liability(
        conn,
        name="NMB home loan",
        category="mortgage",
        lender="NMB",
        currency="TZS",
        original_minor=40_000_000,
        outstanding_minor=12_000_000,
        interest_rate_bp=1550,
        opened_on="2021-03-01",
        owner_id=owner,
    )


def rows_for(conn, owner: int) -> dict[str, int]:
    """How many rows each owned table holds for [owner], child rows too."""
    counts = {}
    for table in db.OWNED_TABLES:
        row = conn.execute(
            f"SELECT COUNT(*) FROM {table} WHERE user_id = ?", (owner,)
        ).fetchone()
        counts[table] = int(row[0])
    for table, (column, parent) in db.OWNED_THROUGH.items():
        row = conn.execute(
            f"SELECT COUNT(*) FROM {table} WHERE {column} IN "
            f"(SELECT id FROM {parent} WHERE user_id = ?)",
            (owner,),
        ).fetchone()
        counts[table] = int(row[0])
    return counts


def test_a_purge_leaves_nothing_of_the_account(conn):
    a_whole_ledger(conn, OWNER)
    assert all(count > 0 for count in rows_for(conn, OWNER).values())

    db.forget_owner(conn, owner_id=OWNER)

    assert rows_for(conn, OWNER) == dict.fromkeys(rows_for(conn, OWNER), 0)


def test_a_purge_reaches_the_child_tables(conn):
    """A movement or a message left behind is a deleted record still there.

    Neither carries `user_id` — they reach their owner through a parent —
    so a purge that only walked `OWNED_TABLES` would delete the goal and
    keep its history.
    """
    a_whole_ledger(conn, OWNER)

    removed = db.forget_owner(conn, owner_id=OWNER)

    assert removed["goal_movements"] == 1
    assert removed["conversation_messages"] == 1
    assert conn.execute("SELECT COUNT(*) FROM goal_movements").fetchone()[0] == 0
    assert (
        conn.execute("SELECT COUNT(*) FROM conversation_messages").fetchone()[0]
        == 0
    )


def test_a_purge_touches_nobody_else(conn):
    """The property with no undo. One account's deletion, not two."""
    a_whole_ledger(conn, OWNER)
    a_whole_ledger(conn, 7)

    db.forget_owner(conn, owner_id=OWNER)

    survived = rows_for(conn, 7)
    assert all(count > 0 for count in survived.values()), survived


def test_the_sentinel_cannot_be_purged(conn):
    """`forget_owner(0)` would delete every row that belongs to nobody.

    On a ledger mid-upgrade that is the whole file. The same guard
    `assign_owner` has, for the same reason and with more at stake.
    """
    an_upgraded_ledger(conn)

    with pytest.raises(ValueError):
        db.forget_owner(conn, owner_id=db.UNASSIGNED_OWNER)

    assert db.count_unassigned(conn)["transactions"] == 2


def test_every_table_carrying_an_owner_is_purged(conn):
    """A table added later cannot quietly survive a purge.

    Read from the schema rather than from a list, so the test does not
    agree with the code by construction: whatever tables exist, the ones
    with a `user_id` are the ones a purge has to report.
    """
    db.forget_owner(conn, owner_id=OWNER)
    reported = set(db.forget_owner(conn, owner_id=OWNER))

    named = {
        table
        for table in _tables(conn)
        if "user_id" in conn.dialect.table_columns(conn, table)
    }

    assert named <= reported, named - reported


def test_the_tables_that_predate_ownership_go_with_the_last_owner(conn):
    """`budgets` and `notification_prefs` carry no owner at all.

    Nothing reads either and neither can be attributed, so they are left
    alone while anybody else still owns anything — and cleared when the
    account being forgotten is the last one, where there is nobody they
    could belong to.
    """
    a_whole_ledger(conn, OWNER)
    conn.execute(
        "INSERT INTO budgets (category, monthly_cents) VALUES ('food', 100000)"
    )
    conn.commit()

    a_whole_ledger(conn, 7)
    removed = db.forget_owner(conn, owner_id=OWNER)
    assert "budgets" not in removed
    assert conn.execute("SELECT COUNT(*) FROM budgets").fetchone()[0] == 1

    removed = db.forget_owner(conn, owner_id=7)
    assert removed["budgets"] == 1
    assert conn.execute("SELECT COUNT(*) FROM budgets").fetchone()[0] == 0


def _tables(conn) -> list[str]:
    """Every table in this file, on either engine."""
    if conn.dialect.name == "postgres":
        rows = conn.execute(
            "SELECT table_name FROM information_schema.tables "
            "WHERE table_schema = current_schema()"
        ).fetchall()
    else:
        rows = conn.execute(
            "SELECT name FROM sqlite_master WHERE type = 'table'"
        ).fetchall()
    return [str(row[0]) for row in rows if not str(row[0]).startswith("sqlite_")]


# --- the command ----------------------------------------------------------


def run(*args) -> str:
    from io import StringIO

    from django.core.management import call_command

    out = StringIO()
    call_command("backfill_ownership", *args, stdout=out)
    return out.getvalue()


def test_the_command_reports_and_assigns(ledger, ledger_path):
    an_upgraded_ledger(ledger)

    output = run()

    assert "transactions" in output
    assert "3 rows now owned" in output
    assert sum(db.count_unassigned(ledger).values()) == 0


def test_a_dry_run_writes_nothing(ledger, ledger_path):
    an_upgraded_ledger(ledger)

    output = run("--dry-run")

    assert "3 rows left unchanged" in output
    assert db.count_unassigned(ledger)["transactions"] == 2


def test_the_command_creates_the_owner_account_if_it_is_missing(
    ledger, ledger_path, owner_email
):
    """A server migration cannot be made to wait for a phone to sign in."""
    from django.contrib.auth import get_user_model

    an_upgraded_ledger(ledger)
    assert get_user_model().objects.count() == 0

    output = run()

    assert "Created the owner account" in output
    account = get_user_model().objects.get()
    assert account.email == owner_email
    assert db.owners_present(ledger) == {account.pk}


def test_the_command_uses_an_existing_owner_account(ledger, ledger_path, owner_email):
    from django.contrib.auth import get_user_model

    existing = get_user_model().objects.create_user(email=owner_email)
    an_upgraded_ledger(ledger)

    run()

    assert get_user_model().objects.count() == 1
    assert db.owners_present(ledger) == {existing.pk}


def test_running_it_again_says_there_is_nothing_to_do(ledger, ledger_path):
    an_upgraded_ledger(ledger)
    run()

    assert "Nothing to do" in run()


def test_without_a_configured_owner_it_refuses(ledger, ledger_path, settings_override):
    from django.core.management.base import CommandError

    an_upgraded_ledger(ledger)

    with settings_override(LIFEPILOT_OWNER_EMAIL=""):
        with pytest.raises(CommandError, match="LIFEPILOT_OWNER_EMAIL"):
            run()

    assert db.count_unassigned(ledger)["transactions"] == 2


def test_an_explicit_email_overrides_the_setting(ledger, ledger_path):
    from django.contrib.auth import get_user_model

    an_upgraded_ledger(ledger)

    run("--email", "juma.said@gmail.com")

    account = get_user_model().objects.get()
    assert account.email == "juma.said@gmail.com"


# --- the deployment check (T13) -------------------------------------------
#
# The failure being guarded against is silent: an upgraded ledger whose
# backfill never ran answers every scoped query with nothing, so the owner
# opens the app to an empty ledger and no error anywhere says why.


def test_the_check_fails_when_records_belong_to_nobody(ledger, ledger_path):
    from django.core.management.base import CommandError

    an_upgraded_ledger(ledger)

    with pytest.raises(CommandError, match="belong to nobody"):
        run("--check")


def test_the_check_passes_once_the_backfill_has_run(ledger, ledger_path):
    an_upgraded_ledger(ledger)
    run()

    assert "Nothing to do" in run("--check")


def test_the_check_passes_on_a_fresh_ledger(ledger, ledger_path):
    """Nothing predates ownership, so there is nothing to attribute."""
    assert "Nothing to do" in run("--check")


def test_the_check_changes_nothing(ledger, ledger_path):
    from django.core.management.base import CommandError
    from django.contrib.auth import get_user_model

    an_upgraded_ledger(ledger)

    with pytest.raises(CommandError):
        run("--check")

    assert db.count_unassigned(ledger)["transactions"] == 2
    # And in particular it does not create the owner account the way a real
    # run does: a check that had a side effect would not be a check.
    assert get_user_model().objects.count() == 0


def test_the_check_works_without_a_configured_owner(ledger, ledger_path, settings_override):
    """A deployment gate has to run before the owner setting is in place.

    Reading the ledger needs no account, and refusing to answer "has the
    backfill run?" because nobody has been named yet would make the check
    useless on exactly the deployment most likely to need it.
    """
    from django.core.management.base import CommandError

    an_upgraded_ledger(ledger)

    with settings_override(LIFEPILOT_OWNER_EMAIL=""):
        with pytest.raises(CommandError, match="belong to nobody"):
            run("--check")

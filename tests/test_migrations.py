"""Upgrading a database that already has somebody's money in it.

The rule these protect (architecture Rule 4): migrations are additive and
versioned, and the upgrade path is tested against a database built by the
previous version rather than against a fresh one. A fresh database proves
only that the schema parses; the question that matters is whether a file
with three years of records in it survives the upgrade unchanged.
"""

import sqlite3

import pytest

import conftest
from lifepilot import currencies, db, dialect

#: The account every record in these tests belongs to.
#:
#: Ownership is a required argument since Phase 1B step 5 (Rule 5), so a
#: test has to name an owner like any other caller. One named constant
#: rather than a bare 1 at two hundred call sites, and the cross-account
#: tests in `test_isolation.py` pass their own ids instead.
OWNER = 1


V1_SCHEMA = """
CREATE TABLE transactions (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    date          TEXT    NOT NULL,
    description   TEXT    NOT NULL,
    amount_cents  INTEGER NOT NULL,
    account       TEXT    NOT NULL DEFAULT 'default',
    category      TEXT    NOT NULL DEFAULT 'uncategorized',
    notes         TEXT    NOT NULL DEFAULT '',
    fingerprint   TEXT    NOT NULL UNIQUE
);
CREATE TABLE rules (
    id        INTEGER PRIMARY KEY AUTOINCREMENT,
    pattern   TEXT    NOT NULL,
    category  TEXT    NOT NULL,
    priority  INTEGER NOT NULL DEFAULT 100,
    is_regex  INTEGER NOT NULL DEFAULT 0,
    UNIQUE(pattern, category)
);
CREATE TABLE budgets (
    category      TEXT    PRIMARY KEY,
    monthly_cents INTEGER NOT NULL
);
PRAGMA user_version = 1;
"""


def build_v1(path) -> None:
    """A database exactly as version 1 left it, with records in it."""
    conn = sqlite3.connect(path)
    conn.executescript(V1_SCHEMA)
    conn.executemany(
        """INSERT INTO transactions
               (date, description, amount_cents, account, category, notes, fingerprint)
           VALUES (?, ?, ?, ?, ?, ?, ?)""",
        [
            ("2024-03-01", "Salary", 450000, "default", "salary", "", "fp-1"),
            ("2024-03-04", "Groceries", -12345, "default", "food", "weekly", "fp-2"),
            ("2024-03-09", "Transfer to savings", -50000, "default", "transfers", "", "fp-3"),
        ],
    )
    conn.execute("INSERT INTO budgets (category, monthly_cents) VALUES ('food', 60000)")
    conn.execute(
        "INSERT INTO rules (pattern, category, priority, is_regex) VALUES ('tesco', 'food', 10, 0)"
    )
    conn.commit()
    conn.close()


class TestUpgradingFromV1:
    def test_reaches_the_current_version(self, tmp_path):
        path = tmp_path / "finance.db"
        build_v1(path)

        conn = db.connect(path)

        assert conn.execute("PRAGMA user_version").fetchone()[0] == db.SCHEMA_VERSION
        conn.close()

    def test_every_record_survives(self, tmp_path):
        path = tmp_path / "finance.db"
        build_v1(path)

        conn = db.connect(path)

        rows = conn.execute("SELECT * FROM transactions ORDER BY id").fetchall()
        assert [r["description"] for r in rows] == [
            "Salary",
            "Groceries",
            "Transfer to savings",
        ]
        assert [r["amount_cents"] for r in rows] == [450000, -12345, -50000]
        conn.close()

    def test_amounts_still_mean_what_they_meant(self, tmp_path):
        # The upgrade introduces TZS, which has no subunit. Defaulting old
        # rows to it would turn 12345 cents into 12,345 shillings — every
        # historical amount multiplied by a hundred, silently. They are
        # stamped with a two-decimal currency instead.
        path = tmp_path / "finance.db"
        build_v1(path)

        conn = db.connect(path)

        for row in conn.execute("SELECT currency FROM transactions"):
            assert currencies.get(row["currency"]).decimal_digits == 2
        conn.close()

    def test_the_legacy_currency_can_be_chosen(self, tmp_path, monkeypatch):
        # A database whose history is in shillings says so before upgrading.
        monkeypatch.setenv("LIFEPILOT_LEGACY_CURRENCY", "KES")
        path = tmp_path / "finance.db"
        build_v1(path)

        conn = db.connect(path)

        assert {r["currency"] for r in conn.execute("SELECT currency FROM transactions")} == {"KES"}
        conn.close()

    def test_budgets_and_rules_are_untouched(self, tmp_path):
        path = tmp_path / "finance.db"
        build_v1(path)

        conn = db.connect(path)
        # What a real upgrade does: v9 adds the column, the backfill says
        # whose the records are. Reading before that finds nothing — see
        # `test_an_unbackfilled_ledger_reads_as_empty_rather_than_as_someone_elses`.
        db.assign_owner(conn, OWNER)

        assert db.list_budgets(conn, owner_id=OWNER)[0].monthly_cents == 60000
        assert db.list_rules(conn, owner_id=OWNER)[0].pattern == "tesco"
        conn.close()

    def test_an_unbackfilled_ledger_reads_as_empty_rather_than_as_someone_elses(
        self, tmp_path
    ):
        """The safety property the sentinel was chosen for, now observable.

        Step 4 argued for `DEFAULT 0` over `DEFAULT 1` on the grounds that
        an un-attributed record must be invisible rather than somebody
        else's. Step 5 scoped the queries, so that argument is now a
        behaviour a test can hold: upgrade without backfilling and every
        account sees an empty ledger — which is loud and recoverable —
        rather than one account seeing another's money.
        """
        path = tmp_path / "finance.db"
        build_v1(path)

        conn = db.connect(path)
        try:
            assert db.list_transactions(conn, owner_id=1) == []
            assert db.list_transactions(conn, owner_id=2) == []
            # The rows are still there, waiting to be claimed.
            assert db.count_unassigned(conn)["transactions"] == 3
        finally:
            conn.close()

    def test_running_it_twice_changes_nothing(self, tmp_path):
        # Opening the database is what migrates it, and the application
        # opens it on every request.
        path = tmp_path / "finance.db"
        build_v1(path)

        first = db.connect(path)
        before = first.execute("SELECT * FROM transactions ORDER BY id").fetchall()
        first.close()

        second = db.connect(path)
        after = second.execute("SELECT * FROM transactions ORDER BY id").fetchall()
        second.close()

        assert [tuple(r) for r in before] == [tuple(r) for r in after]

    def test_the_new_columns_are_there(self, tmp_path):
        path = tmp_path / "finance.db"
        build_v1(path)

        conn = db.connect(path)

        columns = {r[1] for r in conn.execute("PRAGMA table_info(transactions)")}
        assert {"currency", "created_at", "updated_at"} <= columns
        conn.close()

    def test_an_upgraded_row_can_still_be_read_as_a_record(self, tmp_path):
        path = tmp_path / "finance.db"
        build_v1(path)

        conn = db.connect(path)
        db.assign_owner(conn, OWNER)

        transaction = db.get_transaction(conn, 2, owner_id=OWNER)
        assert transaction.description == "Groceries"
        assert transaction.amount_cents == -12345
        # Timestamps are empty on a row written before they existed; the
        # API falls back to the transaction date rather than showing a gap.
        assert transaction.created_at == ""
        conn.close()

    def test_old_rows_keep_their_fingerprints(self, tmp_path):
        # A changed fingerprint would make a re-import of an
        # already-imported statement insert every row a second time.
        path = tmp_path / "finance.db"
        build_v1(path)

        conn = db.connect(path)

        assert {r["fingerprint"] for r in conn.execute("SELECT fingerprint FROM transactions")} == {
            "fp-1",
            "fp-2",
            "fp-3",
        }
        conn.close()


class TestAFreshDatabase:
    def test_takes_the_same_path_as_an_upgraded_one(self, tmp_path):
        fresh = db.connect(tmp_path / "fresh.db")
        fresh_columns = [r[1] for r in fresh.execute("PRAGMA table_info(transactions)")]
        fresh.close()

        upgraded_path = tmp_path / "upgraded.db"
        build_v1(upgraded_path)
        upgraded = db.connect(upgraded_path)
        upgraded_columns = [r[1] for r in upgraded.execute("PRAGMA table_info(transactions)")]
        upgraded.close()

        assert fresh_columns == upgraded_columns

    def test_is_at_the_current_version(self, tmp_path):
        conn = db.connect(tmp_path / "fresh.db")

        assert conn.execute("PRAGMA user_version").fetchone()[0] == db.SCHEMA_VERSION
        conn.close()


class TestFingerprints:
    def test_a_record_without_a_currency_hashes_as_it_always_did(self):
        # The guarantee the import path depends on across the upgrade.
        from datetime import date

        from lifepilot.models import Transaction

        import hashlib

        tx = Transaction(date=date(2024, 3, 4), description="Groceries", amount_cents=-12345)
        raw = "2024-03-04|groceries|-12345|default"

        assert tx.fingerprint() == hashlib.sha256(raw.encode()).hexdigest()[:32]

    def test_two_amounts_differing_only_by_currency_are_different(self):
        from datetime import date

        from lifepilot.models import Transaction

        shillings = Transaction(
            date=date(2026, 11, 20), description="Coffee", amount_cents=-2000, currency="TZS"
        )
        dollars = Transaction(
            date=date(2026, 11, 20), description="Coffee", amount_cents=-2000, currency="USD"
        )

        assert shillings.fingerprint() != dollars.fingerprint()


class TestUpgradingToV4:
    """Savings goals arrive as two new tables and nothing else moves."""

    def test_a_v1_database_reaches_current_with_its_records_intact(self, tmp_path):
        # Asserted against SCHEMA_VERSION rather than a literal: what
        # this protects is that an old file carrying somebody's money
        # arrives at the current shape with everything still in it, and
        # that should not need editing every time a phase adds a table.
        path = tmp_path / "finance.db"
        build_v1(path)

        conn = db.connect(path)

        assert conn.execute("PRAGMA user_version").fetchone()[0] == db.SCHEMA_VERSION
        assert conn.execute("SELECT COUNT(*) FROM transactions").fetchone()[0] == 3
        assert conn.execute("SELECT COUNT(*) FROM budget_plans").fetchone()[0] == 1
        conn.close()

    def test_the_savings_tables_are_there(self, tmp_path):
        path = tmp_path / "finance.db"
        build_v1(path)

        conn = db.connect(path)
        names = {
            row[0]
            for row in conn.execute("SELECT name FROM sqlite_master WHERE type='table'")
        }

        assert {"savings_goals", "goal_movements"} <= names
        conn.close()

    def test_they_start_empty(self, tmp_path):
        """Nothing is invented for an account that has never saved.

        No goals is not zero progress, and a migration that seeded a
        demo goal would be a fiction in somebody's real database.
        """
        path = tmp_path / "finance.db"
        build_v1(path)

        conn = db.connect(path)

        assert conn.execute("SELECT COUNT(*) FROM savings_goals").fetchone()[0] == 0
        assert conn.execute("SELECT COUNT(*) FROM goal_movements").fetchone()[0] == 0
        conn.close()

    def test_deleting_a_goal_cascades_to_its_movements(self, tmp_path):
        path = tmp_path / "finance.db"
        build_v1(path)

        conn = db.connect(path)
        goal_id = db.add_savings_goal(conn, name="Emergency fund", target=100_000, currency="TZS",
                                      owner_id=OWNER)
        db.add_goal_movement(conn,
            goal_id=goal_id,
            kind="contribution",
            amount=25_000,
            currency="TZS",
            date="2026-11-01", owner_id=OWNER)

        db.delete_savings_goal(conn, goal_id, owner_id=OWNER)

        assert conn.execute("SELECT COUNT(*) FROM goal_movements").fetchone()[0] == 0
        conn.close()

    def test_running_it_twice_changes_nothing(self, tmp_path):
        path = tmp_path / "finance.db"
        build_v1(path)

        first = db.connect(path)
        goal_id = db.add_savings_goal(first, name="New laptop", target=1_500_000, currency="TZS",
                                      owner_id=OWNER)
        first.close()

        second = db.connect(path)

        assert second.execute("PRAGMA user_version").fetchone()[0] == db.SCHEMA_VERSION
        assert db.get_savings_goal(second, goal_id, owner_id=OWNER).name == "New laptop"
        second.close()

    def test_a_fresh_database_has_the_same_shape(self, tmp_path):
        fresh_path = tmp_path / "fresh.db"
        upgraded_path = tmp_path / "upgraded.db"
        build_v1(upgraded_path)

        def shape(path, table):
            conn = db.connect(path)
            columns = [row[1] for row in conn.execute(f"PRAGMA table_info({table})")]
            conn.close()
            return columns

        for table in ("savings_goals", "goal_movements"):
            assert shape(fresh_path, table) == shape(upgraded_path, table)

# --- version 9: ownership -------------------------------------------------


class TestOwnershipArrivesAdditively:
    """Migration v9, which is what step 5 will scope queries on.

    The property that matters is not that the column exists — a fresh
    database would prove that — but that a database with somebody's records
    in it gains the column without losing a row or changing a figure.
    """

    def test_every_owned_table_gains_the_column(self, tmp_path):
        path = tmp_path / "v1.db"
        build_v1(path)
        conn = db.connect(path)

        for table in db.OWNED_TABLES:
            columns = {row[1] for row in conn.execute(f"PRAGMA table_info({table})")}
            assert "user_id" in columns, table
        conn.close()

    def test_existing_records_arrive_unowned_not_misattributed(self, tmp_path):
        """The sentinel, which is the whole safety argument for v9.

        A default of 1 would attribute three years of somebody's records to
        whoever happens to hold account id 1. Zero matches no account, so an
        un-backfilled row can be invisible but never somebody else's.
        """
        path = tmp_path / "v1.db"
        build_v1(path)
        conn = db.connect(path)

        rows = conn.execute("SELECT user_id FROM transactions").fetchall()
        assert len(rows) == 3
        assert {row[0] for row in rows} == {db.UNASSIGNED_OWNER}
        assert db.count_unassigned(conn)["transactions"] == 3
        conn.close()

    def test_the_records_themselves_are_untouched(self, tmp_path):
        path = tmp_path / "v1.db"
        build_v1(path)
        conn = db.connect(path)

        rows = conn.execute(
            "SELECT date, description, amount_cents FROM transactions ORDER BY id"
        ).fetchall()
        assert [tuple(r) for r in rows] == [
            ("2024-03-01", "Salary", 450000),
            ("2024-03-04", "Groceries", -12345),
            ("2024-03-09", "Transfer to savings", -50000),
        ]
        conn.close()

    def test_the_dead_budgets_table_gains_nothing(self, tmp_path):
        """Nothing reads it, so it gets no column — and keeps its row.

        `budget_plans` superseded it in v3. It survives only because Rule 4
        forbids dropping a table that holds someone's data.
        """
        path = tmp_path / "v1.db"
        build_v1(path)
        conn = db.connect(path)

        columns = {row[1] for row in conn.execute("PRAGMA table_info(budgets)")}
        assert "user_id" not in columns
        assert conn.execute("SELECT COUNT(*) FROM budgets").fetchone()[0] == 1
        conn.close()

    def test_child_tables_reach_their_owner_through_a_parent(self, tmp_path):
        """One join to get wrong instead of three."""
        path = tmp_path / "v1.db"
        build_v1(path)
        conn = db.connect(path)

        for table in ("goal_movements", "conversation_messages"):
            columns = {row[1] for row in conn.execute(f"PRAGMA table_info({table})")}
            assert "user_id" not in columns, table
        conn.close()

    def test_the_unique_indexes_become_per_owner(self, tmp_path):
        """Otherwise two people could not both have a November food budget."""
        path = tmp_path / "v1.db"
        build_v1(path)
        conn = db.connect(path)

        names = {
            row[0]
            for row in conn.execute(
                "SELECT name FROM sqlite_master WHERE type = 'index'"
            )
        }
        assert "idx_budget_plan_unique_owner" in names
        assert "idx_notification_key_owner" in names
        # The single-user originals are gone: an index holds no data, so
        # replacing one is not what Rule 4's "no DROP" is about.
        assert "idx_budget_plan_unique" not in names
        assert "idx_notification_key" not in names
        conn.close()

    def test_the_step_survives_being_retried(self, tmp_path):
        """The runner's retry promise, which v9 nearly broke.

        A version is stamped only after its step has committed, so that an
        interrupted migration is retried rather than skipped. That makes
        "safe to run twice" a requirement, not a nicety: a bare
        `ALTER TABLE ADD COLUMN` on the retry fails with "duplicate column"
        and leaves the database stuck at the previous version for good.

        Simulated the way the interruption would present — the column
        added, the stamp not written — by rewinding the stamp.
        """
        path = tmp_path / "v1.db"
        build_v1(path)
        conn = db.connect(path)
        db.assign_owner(conn, 5)
        conn.dialect.set_schema_version(conn, db.SCHEMA_VERSION - 1)
        conn.close()

        again = db.connect(path)
        try:
            assert again.dialect.schema_version(again) == db.SCHEMA_VERSION
            # The retry neither failed nor undid the ownership already set.
            owners = {
                row[0]
                for row in again.execute("SELECT DISTINCT user_id FROM transactions")
            }
            assert owners == {5}
        finally:
            again.close()

    def test_a_second_upgrade_is_a_no_op(self, tmp_path):
        """v9 is reached once; running the runner again changes nothing."""
        path = tmp_path / "v1.db"
        build_v1(path)
        first = db.connect(path)
        assert first.dialect.schema_version(first) == db.SCHEMA_VERSION
        first.close()

        again = db.connect(path)
        assert again.dialect.schema_version(again) == db.SCHEMA_VERSION
        assert again.execute("SELECT COUNT(*) FROM transactions").fetchone()[0] == 3
        again.close()

# --- the same upgrade, on PostgreSQL --------------------------------------


V1_ROWS = [
    ("2024-03-01", "Salary", 450000, "default", "salary", "", "fp-1"),
    ("2024-03-04", "Groceries", -12345, "default", "food", "weekly", "fp-2"),
    ("2024-03-09", "Transfer to savings", -50000, "default", "transfers", "", "fp-3"),
]


def build_v1_postgres(scoped_url: str) -> None:
    """A version 1 database, in PostgreSQL, with records in it.

    Closes the gap `RELEASE_1_PHASE_1B_STEPS_1_2.md` §8 recorded as T2: there
    was no PostgreSQL "upgrade from the previous version" test, because no
    PostgreSQL database built by an earlier version had ever existed. One can
    be built by hand — the v1 DDL, translated by the dialect, stamped at
    version 1 — and that is what this does. The upgrade it then exercises is
    all eight migration steps, on the engine the API is served from.
    """
    import psycopg

    # The PRAGMA is SQLite's way of stamping the version and has no
    # PostgreSQL equivalent; the dialect's own `schema_version` table is
    # used below instead.
    ddl = V1_SCHEMA.replace("PRAGMA user_version = 1;", "")

    with psycopg.connect(scoped_url) as raw:
        raw.execute(dialect.to_postgres(ddl), ())
        raw.execute(dialect.to_postgres(db.dialect.PostgresDialect.VERSION_TABLE), ())
        raw.execute("INSERT INTO schema_version (id, version) VALUES (1, 1)")
        # `executemany` is a cursor method on psycopg, not a connection one —
        # the difference `dialect.Connection.executemany` exists to hide.
        with raw.cursor() as cursor:
            cursor.executemany(
                dialect.to_postgres(
                    """INSERT INTO transactions
                           (date, description, amount_cents, account, category,
                            notes, fingerprint)
                       VALUES (?, ?, ?, ?, ?, ?, ?)"""
                ),
                V1_ROWS,
            )
        raw.execute(
            "INSERT INTO budgets (category, monthly_cents) VALUES ('food', 60000)"
        )
        raw.execute(
            dialect.to_postgres(
                """INSERT INTO rules (pattern, category, priority, is_regex)
                   VALUES ('tesco', 'food', 10, 0)"""
            ),
            (),
        )
        raw.commit()


class TestTheUpgradeOnPostgres:
    """Rule 4 on the second engine: both runners need this test."""

    @pytest.fixture
    def v1_url(self):
        url = conftest.postgres_test_url()
        if url is None:
            pytest.skip(f"PostgreSQL not configured: set ${conftest.POSTGRES_URL_VAR}")
        with conftest._postgres_schema(url) as scoped:
            build_v1_postgres(scoped)
            yield scoped

    def test_a_v1_database_reaches_current_with_its_records_intact(self, v1_url):
        conn = db.connect(v1_url)
        try:
            assert conn.dialect.schema_version(conn) == db.SCHEMA_VERSION

            rows = conn.execute(
                "SELECT date, description, amount_cents FROM transactions ORDER BY id"
            ).fetchall()
            assert [tuple(r) for r in rows] == [
                (date, description, amount)
                for date, description, amount, *_ in V1_ROWS
            ]
        finally:
            conn.close()

    def test_the_legacy_currency_stamp_survives_the_upgrade(self, v1_url):
        """v2's rule: rows holding cents must not be restamped as TZS.

        Defaulting them to the current default would multiply every
        historical amount by a hundred. Asserted on PostgreSQL because a
        migration that is right on one engine and wrong on the other is
        exactly what two runners are for.
        """
        conn = db.connect(v1_url)
        try:
            stamped = {
                row[0]
                for row in conn.execute("SELECT DISTINCT currency FROM transactions")
            }
            assert stamped == {currencies.legacy_currency()}
        finally:
            conn.close()

    def test_ownership_arrives_unassigned(self, v1_url):
        conn = db.connect(v1_url)
        try:
            assert db.count_unassigned(conn)["transactions"] == len(V1_ROWS)
            assert db.count_unassigned(conn)["rules"] == 1
        finally:
            conn.close()

    def test_the_upgrade_is_idempotent(self, v1_url):
        first = db.connect(v1_url)
        first.close()
        again = db.connect(v1_url)
        try:
            assert again.dialect.schema_version(again) == db.SCHEMA_VERSION
            assert (
                again.execute("SELECT COUNT(*) FROM transactions").fetchone()[0]
                == len(V1_ROWS)
            )
        finally:
            again.close()

# --- version 10: the two tables that had to be replaced -------------------


class TestTheSuccessorTables:
    """Migration v10, decision D40.

    Two constraints could not be made per-account additively, so Rule 4's
    own remedy applied: a new table and a copy. What matters is that the
    copy is faithful — not just that the rows arrive, but that the one
    property depending on their order survives.
    """

    def test_rules_are_copied_with_their_precedence(self, tmp_path):
        """Ties on priority are broken by insertion order.

        `categorize` documents precedence as `(priority ASC, id ASC)`, so a
        copy that reordered two equal-priority rules would quietly change
        which category a description gets — the kind of regression nobody
        notices until a month of spending is filed wrongly.
        """
        path = tmp_path / "v1.db"
        build_v1(path)

        # Three rules at the same priority, inserted in a known order,
        # written straight into the old table as a v1 database had them.
        raw = sqlite3.connect(path)
        raw.executemany(
            "INSERT INTO rules (pattern, category, priority, is_regex) VALUES (?, ?, 50, 0)",
            [("first", "food"), ("second", "transport"), ("third", "bills")],
        )
        raw.commit()
        raw.close()

        conn = db.connect(path)
        try:
            db.assign_owner(conn, OWNER)
            order = [
                rule.pattern
                for rule in db.list_rules(conn, owner_id=OWNER)
                if rule.pattern in ("first", "second", "third")
            ]
            assert order == ["first", "second", "third"]
        finally:
            conn.close()

    def test_every_rule_arrives(self, tmp_path):
        path = tmp_path / "v1.db"
        build_v1(path)

        conn = db.connect(path)
        try:
            db.assign_owner(conn, OWNER)
            old = conn.execute("SELECT COUNT(*) FROM rules").fetchone()[0]
            new = conn.execute(
                "SELECT COUNT(*) FROM categorization_rules"
            ).fetchone()[0]
            assert new == old == 1
        finally:
            conn.close()

    def test_the_original_tables_are_kept(self, tmp_path):
        """Rule 4 forbids dropping a table that holds someone's data.

        Nothing reads them after v10; they are still there, with their rows.
        """
        path = tmp_path / "v1.db"
        build_v1(path)

        conn = db.connect(path)
        try:
            assert conn.execute("SELECT COUNT(*) FROM rules").fetchone()[0] == 1
            assert conn.execute("SELECT COUNT(*) FROM budgets").fetchone()[0] == 1
        finally:
            conn.close()

    def test_preferences_survive_an_upgrade_from_the_one_row_table(self, tmp_path):
        path = tmp_path / "v1.db"
        build_v1(path)

        conn = db.connect(path)
        conn.execute(
            """INSERT INTO notification_prefs
                   (id, budget_alerts, savings_milestones, quiet_content,
                    reminder_minute, reminder_days, enabled, updated_at)
               VALUES (1, 0, 1, 1, 930, '1,3', 1, '2026-01-01T00:00:00+00:00')
               ON CONFLICT(id) DO NOTHING"""
        )
        conn.execute("DELETE FROM notification_settings")
        conn.dialect.set_schema_version(conn, 9)
        conn.commit()
        conn.close()

        again = db.connect(path)
        try:
            carried = db.read_preferences(again, owner_id=db.LOCAL_OWNER)
            assert carried is not None
            assert carried["channels"]["budget_alerts"] is False
            assert carried["channels"]["savings_milestones"] is True
            assert carried["reminder_minute"] == 930
            assert carried["reminder_days"] == (1, 3)
        finally:
            again.close()

    def test_the_step_survives_being_retried(self, tmp_path):
        """A copy is the easiest migration to make non-idempotent.

        The version is stamped only after the step commits, so an
        interrupted upgrade retries it — and a second `INSERT … SELECT`
        would hit `UNIQUE(user_id, pattern, category)` and leave the
        database stuck at v9 for good.
        """
        path = tmp_path / "v1.db"
        build_v1(path)
        conn = db.connect(path)
        db.assign_owner(conn, OWNER)
        before = conn.execute("SELECT COUNT(*) FROM categorization_rules").fetchone()[0]
        conn.dialect.set_schema_version(conn, 9)
        conn.close()

        again = db.connect(path)
        try:
            assert again.dialect.schema_version(again) == db.SCHEMA_VERSION
            after = again.execute(
                "SELECT COUNT(*) FROM categorization_rules"
            ).fetchone()[0]
            assert after == before, "the retry duplicated the copied rules"
        finally:
            again.close()


class TestTwoMoreChannels:
    """Migration v11, Phase 2 Stage 8, decision D68.

    A document running out of time and a reminder on a note go through the
    existing notification pipeline, which means each needs the one thing
    every notice is keyed on: a preference channel. Two columns, additive,
    with defaults — Rule 4's whole shape, and the first schema change this
    phase has made to the engine.
    """

    def test_a_v10_database_gains_the_two_columns(self, tmp_path):
        """The stage's acceptance gate, spelled out.

        Built as v1 and walked up — which is how every other database in
        this suite is built — then rewound to v10 and upgraded again, so
        the step under test is v11 and nothing else.
        """
        path = tmp_path / "v1.db"
        build_v1(path)

        conn = db.connect(path)
        db.assign_owner(conn, OWNER)
        # Back to v10, with the columns removed the only way Rule 4 allows
        # anybody to remove one: by rebuilding the table without them.
        conn.execute("DROP TABLE notification_settings")
        conn.execute(
            """CREATE TABLE notification_settings (
                   user_id               INTEGER PRIMARY KEY,
                   budget_alerts         INTEGER NOT NULL DEFAULT 1,
                   savings_milestones    INTEGER NOT NULL DEFAULT 1,
                   savings_reminders     INTEGER NOT NULL DEFAULT 0,
                   transaction_reminders INTEGER NOT NULL DEFAULT 0,
                   monthly_summary       INTEGER NOT NULL DEFAULT 0,
                   quiet_content         INTEGER NOT NULL DEFAULT 1,
                   reminder_minute       INTEGER NOT NULL DEFAULT 1200,
                   reminder_days         TEXT    NOT NULL DEFAULT '',
                   enabled               INTEGER NOT NULL DEFAULT 1,
                   updated_at            TEXT    NOT NULL DEFAULT ''
               )"""
        )
        conn.execute(
            """INSERT INTO notification_settings
                   (user_id, budget_alerts, savings_milestones, quiet_content,
                    reminder_minute, reminder_days, enabled, updated_at)
               VALUES (?, 0, 1, 1, 930, '1,3', 1, '2026-01-01T00:00:00+00:00')""",
            (OWNER,),
        )
        conn.dialect.set_schema_version(conn, 10)
        conn.commit()
        conn.close()

        again = db.connect(path)
        try:
            assert again.dialect.schema_version(again) == db.SCHEMA_VERSION

            held = again.dialect.table_columns(again, "notification_settings")
            assert "document_expiry" in held
            assert "note_reminders" in held
        finally:
            again.close()

    def test_an_existing_row_gets_both_switched_on(self, tmp_path):
        """A column with a default is not only about new rows.

        Somebody who had set their preferences before this release should
        find the two new channels **on**, because one of them delivers a
        reminder they asked for and the other is about a licence expiring.
        """
        path = tmp_path / "v1.db"
        build_v1(path)

        conn = db.connect(path)
        db.assign_owner(conn, OWNER)
        db.write_preferences(
            conn,
            owner_id=OWNER,
            channels={"budget_alerts": False, "savings_milestones": True},
            quiet_content=True,
            reminder_minute=930,
            reminder_days=(1, 3),
            enabled=True,
        )
        conn.close()

        again = db.connect(path)
        try:
            carried = db.read_preferences(again, owner_id=OWNER)
            assert carried is not None
            # What was set is kept...
            assert carried["channels"]["budget_alerts"] is False
            assert carried["reminder_minute"] == 930
            # ...and the two new ones arrive on.
            assert carried["channels"]["document_expiry"] is True
            assert carried["channels"]["note_reminders"] is True
        finally:
            again.close()

    def test_the_preference_set_is_the_catalogue(self, tmp_path):
        """Every channel the engine names is a column somebody can set.

        A channel in `ALL_CHANNELS` with no column reads as a switch that
        does nothing, which is worse than a missing switch: it looks
        answered.
        """
        from lifepilot import notifications

        path = tmp_path / "v1.db"
        build_v1(path)

        conn = db.connect(path)
        try:
            db.assign_owner(conn, OWNER)
            held = conn.dialect.table_columns(conn, "notification_settings")

            missing = [
                channel
                for channel in notifications.ALL_CHANNELS
                if channel not in held
            ]
            assert missing == []
        finally:
            conn.close()

    def test_the_step_survives_being_retried(self, tmp_path):
        """`ALTER TABLE ADD COLUMN` is the easiest step to get wrong here.

        The version is stamped only after the step commits, so an
        interrupted upgrade retries it — and a bare `ADD COLUMN` fails the
        second time with "duplicate column" and leaves the database stuck
        at v10 for good. This caught exactly that before it shipped.
        """
        path = tmp_path / "v1.db"
        build_v1(path)

        conn = db.connect(path)
        db.assign_owner(conn, OWNER)
        conn.dialect.set_schema_version(conn, 10)
        conn.close()

        again = db.connect(path)
        try:
            # The whole property: the retry finished and the stamp moved.
            # A failed `ADD COLUMN` leaves the version at 10 for ever.
            assert again.dialect.schema_version(again) == db.SCHEMA_VERSION
            held = again.dialect.table_columns(again, "notification_settings")
            assert "document_expiry" in held
            assert "note_reminders" in held
        finally:
            again.close()


class TestThePositionTables:
    """Migration v17, Release 2 Phase I.

    Seven tables, all new. The thing worth testing is not that they parse
    -- a fresh database proves that -- but that a database **built by the
    previous version** reaches them with everything it already held
    intact, and that nothing else moved.
    """

    SEVEN = {
        "ledger_accounts",
        "journal_entries",
        "journal_lines",
        "financial_accounts",
        "assets",
        "liabilities",
        "asset_documents",
    }

    def test_a_v1_database_reaches_all_seven(self, tmp_path):
        path = tmp_path / "v1.db"
        build_v1(path)

        conn = db.connect(path)
        try:
            names = {
                row[0]
                for row in conn.execute(
                    "SELECT name FROM sqlite_master WHERE type='table'"
                )
            }
            assert self.SEVEN <= names
        finally:
            conn.close()

    def test_they_start_empty(self, tmp_path):
        """Nothing is invented for an account that has recorded nothing.

        No accounts is not a net worth of zero, and a migration that
        seeded a demo balance would be a fiction in somebody's real
        database -- the same property the savings tables are held to.
        """
        path = tmp_path / "v1.db"
        build_v1(path)

        conn = db.connect(path)
        try:
            for table in sorted(self.SEVEN):
                found = conn.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0]
                assert found == 0, table
        finally:
            conn.close()

    def test_nothing_a_report_reads_is_touched(self, tmp_path):
        """v17 is additive in **meaning** as well as in schema.

        The records a v1 database held are still there and still say what
        they said: no column was added to `transactions`, so no figure any
        report produces moves by a shilling because somebody upgraded.
        """
        path = tmp_path / "v1.db"
        build_v1(path)

        conn = db.connect(path)
        try:
            db.assign_owner(conn, OWNER)
            assert conn.execute("SELECT COUNT(*) FROM transactions").fetchone()[0] == 3
            assert conn.execute("SELECT COUNT(*) FROM budget_plans").fetchone()[0] == 1
        finally:
            conn.close()

    def test_a_line_cannot_outlive_its_entry(self, tmp_path):
        """`journal_lines` carries no owner of its own.

        It is owned *through* its entry, which is why every read of it
        joins -- and why the entry going means the lines go with it rather
        than becoming rows belonging to nobody.
        """
        path = tmp_path / "v1.db"
        build_v1(path)

        conn = db.connect(path)
        try:
            db.assign_owner(conn, OWNER)
            ledger_id = db.add_ledger_account(
                conn,
                name="CRDB current",
                classification="asset",
                currency="TZS",
                owner_id=OWNER,
            )
            equity_id = db.add_ledger_account(
                conn,
                name="opening_balances",
                classification="equity",
                currency="TZS",
                system_key="opening_balances",
                owner_id=OWNER,
            )
            entry_id = db.add_journal_entry(
                conn,
                entry_date="2026-01-15",
                currency="TZS",
                source="opening",
                # `(ledger_account_id, debit_minor, credit_minor, memo)`
                # -- the storage layer's shape. `positions.Line` is the
                # engine's, and `services._post` is what converts one to
                # the other after checking that they balance.
                lines=[
                    (ledger_id, 450_000, 0, ""),
                    (equity_id, 0, 450_000, ""),
                ],
                owner_id=OWNER,
            )

            assert len(db.journal_lines_of(conn, entry_id, owner_id=OWNER)) == 2

            conn.execute("DELETE FROM journal_entries WHERE id = ?", (entry_id,))
            conn.commit()

            assert db.journal_lines_of(conn, entry_id, owner_id=OWNER) == []
            assert (
                conn.execute("SELECT COUNT(*) FROM journal_lines").fetchone()[0] == 0
            )
        finally:
            conn.close()


# --- the other runner ------------------------------------------------------


def test_the_orm_has_no_migration_waiting_to_be_written():
    """The Django side of Rule 4, held the way the engine's side is.

    There are **two migration runners over one database** across disjoint
    tables, and until Stage 16 only one of them was tested. A model field
    changed without a migration is invisible: the suite builds its schema
    from the migrations, so it passes, and the mismatch surfaces on a
    deployment that runs `migrate` and gets nothing.

    Stage 16 found exactly that — Stage 13 added two audit event types to
    a closed `choices` list and left the `AlterField` unwritten. That one
    emitted no SQL, so nothing was broken; the next one might be a column.
    `makemigrations --check` is the command, and a check nobody runs is
    not a check, so this is it.
    """
    from django.apps import apps
    from django.db.migrations.autodetector import MigrationAutodetector
    from django.db.migrations.loader import MigrationLoader
    from django.db.migrations.questioner import NonInteractiveMigrationQuestioner
    from django.db.migrations.state import ProjectState

    # No connection: the question is whether the models and the migration
    # files agree, which is answerable without a database.
    loader = MigrationLoader(None, ignore_no_migrations=True)
    autodetector = MigrationAutodetector(
        loader.project_state(),
        ProjectState.from_apps(apps),
        NonInteractiveMigrationQuestioner(specified_apps=set(), dry_run=True),
    )

    outstanding = autodetector.changes(graph=loader.graph)

    described = {
        app: [operation.describe() for migration in migrations for operation in migration.operations]
        for app, migrations in outstanding.items()
    }
    assert described == {}, (
        "a model changed and the migration was never written: run "
        f"`python manage.py makemigrations` in backend/ — {described}"
    )

"""Upgrading a database that already has somebody's money in it.

The rule these protect (architecture Rule 4): migrations are additive and
versioned, and the upgrade path is tested against a database built by the
previous version rather than against a fresh one. A fresh database proves
only that the schema parses; the question that matters is whether a file
with three years of records in it survives the upgrade unchanged.
"""

import sqlite3

from lifepilot import currencies, db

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

        assert db.list_budgets(conn)[0].monthly_cents == 60000
        assert db.list_rules(conn)[0].pattern == "tesco"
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

        transaction = db.get_transaction(conn, 2)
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
        goal_id = db.add_savings_goal(
            conn, name="Emergency fund", target=100_000, currency="TZS"
        )
        db.add_goal_movement(
            conn,
            goal_id=goal_id,
            kind="contribution",
            amount=25_000,
            currency="TZS",
            date="2026-11-01",
        )

        db.delete_savings_goal(conn, goal_id)

        assert conn.execute("SELECT COUNT(*) FROM goal_movements").fetchone()[0] == 0
        conn.close()

    def test_running_it_twice_changes_nothing(self, tmp_path):
        path = tmp_path / "finance.db"
        build_v1(path)

        first = db.connect(path)
        goal_id = db.add_savings_goal(
            first, name="New laptop", target=1_500_000, currency="TZS"
        )
        first.close()

        second = db.connect(path)

        assert second.execute("PRAGMA user_version").fetchone()[0] == db.SCHEMA_VERSION
        assert db.get_savings_goal(second, goal_id).name == "New laptop"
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

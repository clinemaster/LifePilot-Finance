"""SQLite storage layer."""

from __future__ import annotations

import os
import sqlite3
from datetime import datetime, timezone
from collections.abc import Iterable, Iterator
from contextlib import contextmanager
from pathlib import Path

from . import budgets as plans
from . import currencies
from .filters import TransactionQuery
from .models import Budget, Rule, Transaction

SCHEMA_VERSION = 3

DEFAULT_DB_PATH = Path("data") / "finance.db"

SCHEMA = """
CREATE TABLE IF NOT EXISTS transactions (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    date          TEXT    NOT NULL,
    description   TEXT    NOT NULL,
    amount_cents  INTEGER NOT NULL,
    account       TEXT    NOT NULL DEFAULT 'default',
    category      TEXT    NOT NULL DEFAULT 'uncategorized',
    notes         TEXT    NOT NULL DEFAULT '',
    fingerprint   TEXT    NOT NULL UNIQUE
);

CREATE INDEX IF NOT EXISTS idx_tx_date     ON transactions(date);
CREATE INDEX IF NOT EXISTS idx_tx_category ON transactions(category);

CREATE TABLE IF NOT EXISTS rules (
    id        INTEGER PRIMARY KEY AUTOINCREMENT,
    pattern   TEXT    NOT NULL,
    category  TEXT    NOT NULL,
    priority  INTEGER NOT NULL DEFAULT 100,
    is_regex  INTEGER NOT NULL DEFAULT 0,
    UNIQUE(pattern, category)
);

CREATE TABLE IF NOT EXISTS budgets (
    category      TEXT    PRIMARY KEY,
    monthly_cents INTEGER NOT NULL
);
"""


def resolve_db_path(explicit: str | os.PathLike[str] | None = None) -> Path:
    """Pick the database file: CLI flag, then $LIFEPILOT_DB, then the default."""
    if explicit:
        return Path(explicit)
    env = os.environ.get("LIFEPILOT_DB")
    return Path(env) if env else DEFAULT_DB_PATH


def connect(path: str | os.PathLike[str] | None = None) -> sqlite3.Connection:
    """Open (creating if needed) the database and make sure the schema is current."""
    db_path = resolve_db_path(path)
    if str(db_path) != ":memory:":
        db_path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(db_path)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON")

    # Write-ahead logging lets the phone read while the browser or the CLI
    # is writing, instead of one blocking the other; the busy timeout turns
    # the brief contention that remains into a short wait rather than an
    # error. Both are no-ops on an in-memory database, which has no file to
    # journal.
    if str(db_path) != ":memory:":
        conn.execute("PRAGMA journal_mode = WAL")
    conn.execute("PRAGMA busy_timeout = 5000")

    init_db(conn)
    return conn


def init_db(conn: sqlite3.Connection) -> None:
    """Create the schema if it is absent, then migrate it to current.

    A brand-new database takes exactly the same path as an old one: SCHEMA
    builds the version 1 shape, and the migrations below carry it forward.
    One path means the upgrade is exercised every time a fresh database is
    created, which is a far better test of it than any test could be.
    """
    with conn:
        conn.executescript(SCHEMA)
    migrate(conn)


def migrate(conn: sqlite3.Connection) -> int:
    """Bring the schema up to [SCHEMA_VERSION]. Returns the version reached.

    Keyed on `PRAGMA user_version`, which SQLite stores in the file header,
    so the database says which migrations it has had rather than the
    application guessing. A database at 0 — either brand new, or written
    before versioning existed — is treated as version 1, because the SCHEMA
    above has just guaranteed that shape.

    Every migration here is additive: new columns with defaults, new
    indexes, new tables. No DROP, no rename, no type change, no destructive
    backfill (architecture Rule 4). A migration that cannot be written that
    way needs a new table and a copy, not an exception to the rule.
    """
    version = conn.execute("PRAGMA user_version").fetchone()[0] or 1

    while version < SCHEMA_VERSION:
        step = MIGRATIONS[version + 1]
        with conn:
            step(conn)
        version += 1
        # Set outside the transaction above: PRAGMA user_version is not
        # transactional, and writing it only after the step has committed
        # means an interrupted migration is retried rather than skipped.
        conn.execute(f"PRAGMA user_version = {version}")

    return version


def _to_v2(conn: sqlite3.Connection) -> None:
    """Add currency and timestamps to transactions.

    Currency, because an amount is uninterpretable without one once more
    than one currency exists — see `currencies` for what the stored integer
    means. Timestamps, because a client needs to show when a record was
    made and an incremental sync will need to ask what changed since.

    Existing rows are stamped with the legacy currency rather than the
    default one. Those rows hold cents, and the default is TZS, which has no
    subunit: defaulting them would silently multiply every historical amount
    by a hundred.
    """
    conn.execute("ALTER TABLE transactions ADD COLUMN currency   TEXT NOT NULL DEFAULT ''")
    conn.execute("ALTER TABLE transactions ADD COLUMN created_at TEXT NOT NULL DEFAULT ''")
    conn.execute("ALTER TABLE transactions ADD COLUMN updated_at TEXT NOT NULL DEFAULT ''")
    conn.execute(
        "UPDATE transactions SET currency = ? WHERE currency = ''",
        (currencies.legacy_currency(),),
    )
    conn.execute("CREATE INDEX IF NOT EXISTS idx_tx_currency ON transactions(currency)")


def _to_v3(conn: sqlite3.Connection) -> None:
    """Give budgets a shape the app can use.

    The original table is one row per category with one amount: a
    standing limit, which is what the CLI has always set. The app sets a
    budget for a named month, and can set an overall one covering every
    category — neither of which that table can hold.

    A new table rather than a rebuilt one, because architecture Rule 4
    forbids dropping and recreating a table that holds someone's data,
    and `budget_plans` can hold both shapes: `month` is null for a
    standing budget and "YYYY-MM" for one month's.

    Existing rows are copied in as standing category budgets, so a CLI
    user's budgets appear in the app unchanged. The old table is left
    exactly as it is — nothing reads it after this, and a migration that
    deletes the only copy of something is a migration nobody can undo.
    """
    conn.execute(
        """CREATE TABLE IF NOT EXISTS budget_plans (
               id           INTEGER PRIMARY KEY AUTOINCREMENT,
               kind         TEXT    NOT NULL,
               category     TEXT,
               amount_minor INTEGER NOT NULL,
               currency     TEXT    NOT NULL,
               period       TEXT    NOT NULL DEFAULT 'monthly',
               month        TEXT,
               note         TEXT    NOT NULL DEFAULT '',
               is_active    INTEGER NOT NULL DEFAULT 1,
               created_at   TEXT    NOT NULL DEFAULT '',
               updated_at   TEXT    NOT NULL DEFAULT ''
           )"""
    )

    # One budget per kind, category and month. A partial index rather than
    # a table constraint so that a deactivated plan does not block a new
    # one for the same month, and COALESCE so that the nulls — an overall
    # budget has no category, a standing one has no month — take part in
    # the uniqueness instead of defeating it. Both work the same way in
    # PostgreSQL.
    conn.execute(
        """CREATE UNIQUE INDEX IF NOT EXISTS idx_budget_plan_unique
               ON budget_plans (kind, COALESCE(category, ''), COALESCE(month, ''), currency)
               WHERE is_active = 1"""
    )
    conn.execute(
        "CREATE INDEX IF NOT EXISTS idx_budget_plan_month ON budget_plans(month)"
    )

    stamp = utc_now()
    existing = conn.execute(
        "SELECT category, monthly_cents FROM budgets ORDER BY category"
    ).fetchall()

    for row in existing:
        conn.execute(
            """INSERT OR IGNORE INTO budget_plans
                   (kind, category, amount_minor, currency, period, month,
                    created_at, updated_at)
               VALUES ('category', ?, ?, ?, 'monthly', NULL, ?, ?)""",
            (
                row["category"],
                row["monthly_cents"],
                currencies.legacy_currency(),
                stamp,
                stamp,
            ),
        )


#: version reached -> how to reach it
MIGRATIONS = {2: _to_v2, 3: _to_v3}


@contextmanager
def session(path: str | os.PathLike[str] | None = None) -> Iterator[sqlite3.Connection]:
    conn = connect(path)
    try:
        yield conn
    finally:
        conn.close()


# --- transactions ---------------------------------------------------------


def utc_now() -> str:
    """The timestamp written into created_at / updated_at."""
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def add_transaction(
    conn: sqlite3.Connection,
    tx: Transaction,
    *,
    fingerprint: str | None = None,
    now: str | None = None,
) -> int | None:
    """Insert one transaction. Returns its id, or None if it was a duplicate.

    `fingerprint` overrides the content hash the record computes for itself.
    The import path wants that hash — re-importing the same CSV row twice
    should be a no-op. A client writing a deliberate entry wants the
    opposite: two identical coffees on the same day are two coffees, not a
    duplicate. It passes its own idempotency key instead, which makes a
    retried request a no-op while leaving genuine repeats alone.

    A transaction that does not state a currency is stored in the legacy
    one, because an amount with no currency has always meant cents here.
    `LIFEPILOT_LEGACY_CURRENCY` sets which currency that is.
    """
    stamp = now or utc_now()
    with conn:
        cur = conn.execute(
            """INSERT OR IGNORE INTO transactions
                   (date, description, amount_cents, account, category, notes,
                    fingerprint, currency, created_at, updated_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            (
                tx.date.isoformat(),
                tx.description,
                tx.amount_cents,
                tx.account,
                tx.category,
                tx.notes,
                fingerprint or tx.fingerprint(),
                tx.currency or currencies.legacy_currency(),
                tx.created_at or stamp,
                tx.updated_at or stamp,
            ),
        )
    return cur.lastrowid if cur.rowcount else None


def add_transactions(conn: sqlite3.Connection, txs: Iterable[Transaction]) -> tuple[int, int]:
    """Bulk insert. Returns (inserted, skipped_as_duplicate)."""
    inserted = skipped = 0
    for tx in txs:
        if add_transaction(conn, tx) is None:
            skipped += 1
        else:
            inserted += 1
    return inserted, skipped


def list_transactions(
    conn: sqlite3.Connection,
    *,
    start: str | None = None,
    end: str | None = None,
    category: str | None = None,
    account: str | None = None,
    search: str | None = None,
    limit: int | None = None,
) -> list[Transaction]:
    sql = ["SELECT * FROM transactions WHERE 1=1"]
    params: list[object] = []
    if start:
        sql.append("AND date >= ?")
        params.append(start)
    if end:
        sql.append("AND date <= ?")
        params.append(end)
    if category:
        sql.append("AND category = ?")
        params.append(category)
    if account:
        sql.append("AND account = ?")
        params.append(account)
    if search:
        sql.append("AND description LIKE ?")
        params.append(f"%{search}%")
    sql.append("ORDER BY date DESC, id DESC")
    if limit:
        sql.append("LIMIT ?")
        params.append(limit)
    rows = conn.execute(" ".join(sql), params).fetchall()
    return [Transaction.from_row(r) for r in rows]


def set_category(conn: sqlite3.Connection, tx_id: int, category: str) -> bool:
    with conn:
        cur = conn.execute("UPDATE transactions SET category = ? WHERE id = ?", (category, tx_id))
    return cur.rowcount > 0


def delete_transaction(conn: sqlite3.Connection, tx_id: int) -> bool:
    with conn:
        cur = conn.execute("DELETE FROM transactions WHERE id = ?", (tx_id,))
    return cur.rowcount > 0


def get_transaction(conn: sqlite3.Connection, tx_id: int) -> Transaction | None:
    row = conn.execute("SELECT * FROM transactions WHERE id = ?", (tx_id,)).fetchone()
    return Transaction.from_row(row) if row else None


def get_by_fingerprint(conn: sqlite3.Connection, fingerprint: str) -> Transaction | None:
    """The row with this fingerprint, if any.

    What makes a retried write idempotent rather than a duplicate: the
    insert is ignored, and the caller returns the row that was already
    there instead of reporting a failure the client cannot act on.
    """
    row = conn.execute(
        "SELECT * FROM transactions WHERE fingerprint = ?", (fingerprint,)
    ).fetchone()
    return Transaction.from_row(row) if row else None


def update_transaction(
    conn: sqlite3.Connection,
    tx_id: int,
    tx: Transaction,
    *,
    now: str | None = None,
) -> bool:
    """Replace the mutable fields of one row. Returns False if it is gone.

    The fingerprint is deliberately not recomputed. It identifies where a
    row came from — an imported CSV line, or one client write — and that
    does not change because someone corrected a typo in the description.
    Recomputing it would also risk colliding with another row's, turning an
    edit into a constraint violation the user cannot do anything about.
    """
    with conn:
        cur = conn.execute(
            """UPDATE transactions
                  SET date = ?, description = ?, amount_cents = ?, account = ?,
                      category = ?, notes = ?, currency = ?, updated_at = ?
                WHERE id = ?""",
            (
                tx.date.isoformat(),
                tx.description,
                tx.amount_cents,
                tx.account,
                tx.category,
                tx.notes,
                tx.currency or currencies.legacy_currency(),
                now or utc_now(),
                tx_id,
            ),
        )
    return cur.rowcount > 0


# --- filtered reads (the API's list endpoint) -----------------------------
#
# Separate from list_transactions rather than bolted onto it: that function
# is the CLI's and the dashboard's, its behaviour is pinned by the existing
# tests, and widening its search semantics under them would be a change
# nobody asked for. These take a TransactionQuery instead, which the
# reporting layer also uses, so a page of rows and the totals printed above
# it are always selected by the same clause.


#: The orderings a caller may ask for, and the SQL each becomes.
#:
#: A whitelist rather than a sanitised column name: ORDER BY is one of the
#: two places an injection gets in, parameters cannot be bound there, and a
#: fixed map is both safer and clearer than escaping. Every entry breaks
#: ties on id so paging never shows the same row twice or skips one.
ORDERINGS = {
    "date": "date ASC, id ASC",
    "-date": "date DESC, id DESC",
    "amount": "amount_cents ASC, id ASC",
    "-amount": "amount_cents DESC, id DESC",
    "created_at": "created_at ASC, id ASC",
    "-created_at": "created_at DESC, id DESC",
}

DEFAULT_ORDERING = "-date"


def query_transactions(
    conn: sqlite3.Connection,
    query: TransactionQuery,
    *,
    limit: int | None = None,
    offset: int = 0,
    order: str = DEFAULT_ORDERING,
) -> list[Transaction]:
    clause, params = query.where()
    order_by = ORDERINGS.get(order, ORDERINGS[DEFAULT_ORDERING])
    sql = f"SELECT * FROM transactions WHERE 1=1{clause} ORDER BY {order_by}"

    if limit is not None:
        sql += " LIMIT ? OFFSET ?"
        params = [*params, limit, offset]
    elif offset:
        # SQLite will not take OFFSET without LIMIT; -1 means "no limit".
        sql += " LIMIT -1 OFFSET ?"
        params = [*params, offset]

    return [Transaction.from_row(r) for r in conn.execute(sql, params).fetchall()]


def count_transactions(
    conn: sqlite3.Connection, query: TransactionQuery | None = None
) -> int:
    clause, params = (query or TransactionQuery()).where()
    row = conn.execute(
        f"SELECT COUNT(*) AS n FROM transactions WHERE 1=1{clause}", params
    ).fetchone()
    return row["n"]


# --- rules ----------------------------------------------------------------


def add_rule(conn: sqlite3.Connection, rule: Rule) -> int | None:
    with conn:
        cur = conn.execute(
            """INSERT OR IGNORE INTO rules (pattern, category, priority, is_regex)
               VALUES (?, ?, ?, ?)""",
            (rule.pattern, rule.category, rule.priority, int(rule.is_regex)),
        )
    return cur.lastrowid if cur.rowcount else None


def list_rules(conn: sqlite3.Connection) -> list[Rule]:
    rows = conn.execute("SELECT * FROM rules ORDER BY priority ASC, id ASC").fetchall()
    return [
        Rule(
            id=r["id"],
            pattern=r["pattern"],
            category=r["category"],
            priority=r["priority"],
            is_regex=bool(r["is_regex"]),
        )
        for r in rows
    ]


def delete_rule(conn: sqlite3.Connection, rule_id: int) -> bool:
    with conn:
        cur = conn.execute("DELETE FROM rules WHERE id = ?", (rule_id,))
    return cur.rowcount > 0


# --- budgets --------------------------------------------------------------
#
# The CLI's three functions keep their signatures and their behaviour: a
# standing limit per category, set, listed and deleted by category name.
# What changed underneath is where they live — `budget_plans`, alongside
# the month-specific and overall budgets the app sets — so that both
# interfaces read and write one set of budgets rather than two.


def set_budget(conn: sqlite3.Connection, budget: Budget) -> None:
    """Set the standing limit for a category. Replaces any existing one."""
    stamp = utc_now()
    with conn:
        changed = conn.execute(
            """UPDATE budget_plans SET amount_minor = ?, updated_at = ?
                WHERE kind = 'category' AND category = ? AND month IS NULL
                  AND is_active = 1""",
            (budget.monthly_cents, stamp, budget.category),
        ).rowcount

        if not changed:
            conn.execute(
                """INSERT INTO budget_plans
                       (kind, category, amount_minor, currency, period, month,
                        created_at, updated_at)
                   VALUES ('category', ?, ?, ?, 'monthly', NULL, ?, ?)""",
                (
                    budget.category,
                    budget.monthly_cents,
                    currencies.legacy_currency(),
                    stamp,
                    stamp,
                ),
            )


def list_budgets(conn: sqlite3.Connection) -> list[Budget]:
    """The standing category limits, as the CLI has always listed them."""
    rows = conn.execute(
        """SELECT category, amount_minor FROM budget_plans
            WHERE kind = 'category' AND month IS NULL AND is_active = 1
            ORDER BY category"""
    ).fetchall()
    return [
        Budget(category=r["category"], monthly_cents=r["amount_minor"]) for r in rows
    ]


def delete_budget(conn: sqlite3.Connection, category: str) -> bool:
    with conn:
        cur = conn.execute(
            """DELETE FROM budget_plans
                WHERE kind = 'category' AND category = ? AND month IS NULL""",
            (category,),
        )
    return cur.rowcount > 0


# --- budget plans (the app's richer view of the same table) ---------------


def _plan_from(row) -> plans.BudgetPlan:
    return plans.BudgetPlan(
        id=row["id"],
        kind=row["kind"],
        category=row["category"],
        amount=row["amount_minor"],
        currency=row["currency"],
        period=row["period"],
        month=row["month"],
        note=row["note"],
        is_active=bool(row["is_active"]),
        created_at=row["created_at"],
        updated_at=row["updated_at"],
    )


def list_budget_plans(
    conn: sqlite3.Connection,
    *,
    month: str | None = None,
    currency: str | None = None,
    kind: str | None = None,
    category: str | None = None,
    include_inactive: bool = False,
) -> list[plans.BudgetPlan]:
    """Stored plans, filtered.

    `month` narrows to the plans that *could* apply to that month — the
    ones written for it and the standing ones — rather than only those
    carrying it. Which of the two wins is a domain question, answered by
    `budgets.resolve`.
    """
    sql = ["SELECT * FROM budget_plans WHERE 1=1"]
    params: list[object] = []

    if not include_inactive:
        sql.append("AND is_active = 1")
    if month:
        sql.append("AND (month = ? OR month IS NULL)")
        params.append(month)
    if currency:
        sql.append("AND currency = ?")
        params.append(currency)
    if kind:
        sql.append("AND kind = ?")
        params.append(kind)
    if category:
        sql.append("AND category = ?")
        params.append(category)

    sql.append("ORDER BY kind, category, month")

    return [_plan_from(row) for row in conn.execute(" ".join(sql), params).fetchall()]


def get_budget_plan(conn: sqlite3.Connection, plan_id: int) -> plans.BudgetPlan | None:
    row = conn.execute("SELECT * FROM budget_plans WHERE id = ?", (plan_id,)).fetchone()
    return _plan_from(row) if row else None


def find_budget_plan(
    conn: sqlite3.Connection,
    *,
    kind: str,
    category: str | None,
    month: str | None,
    currency: str,
) -> plans.BudgetPlan | None:
    """The active plan occupying this slot, if there is one.

    What makes "you already have a food budget for November" a sentence
    the client can show, instead of a constraint violation.
    """
    row = conn.execute(
        """SELECT * FROM budget_plans
            WHERE kind = ? AND COALESCE(category, '') = COALESCE(?, '')
              AND COALESCE(month, '') = COALESCE(?, '') AND currency = ?
              AND is_active = 1""",
        (kind, category, month, currency),
    ).fetchone()
    return _plan_from(row) if row else None


def add_budget_plan(
    conn: sqlite3.Connection,
    *,
    kind: str,
    category: str | None,
    amount: int,
    currency: str,
    month: str | None,
    note: str = "",
    now: str | None = None,
) -> int:
    stamp = now or utc_now()
    with conn:
        cur = conn.execute(
            """INSERT INTO budget_plans
                   (kind, category, amount_minor, currency, period, month, note,
                    is_active, created_at, updated_at)
               VALUES (?, ?, ?, ?, 'monthly', ?, ?, 1, ?, ?)""",
            (kind, category, amount, currency, month, note, stamp, stamp),
        )
    return cur.lastrowid


def update_budget_plan(
    conn: sqlite3.Connection,
    plan_id: int,
    *,
    kind: str,
    category: str | None,
    amount: int,
    currency: str,
    month: str | None,
    note: str,
    now: str | None = None,
) -> bool:
    with conn:
        cur = conn.execute(
            """UPDATE budget_plans
                  SET kind = ?, category = ?, amount_minor = ?, currency = ?,
                      month = ?, note = ?, updated_at = ?
                WHERE id = ?""",
            (kind, category, amount, currency, month, note, now or utc_now(), plan_id),
        )
    return cur.rowcount > 0


def delete_budget_plan(conn: sqlite3.Connection, plan_id: int) -> bool:
    with conn:
        cur = conn.execute("DELETE FROM budget_plans WHERE id = ?", (plan_id,))
    return cur.rowcount > 0


def budget_months(conn: sqlite3.Connection) -> list[str]:
    """Months that have a budget written for them, newest first.

    Standing budgets are not in this list: they apply to every month, so
    naming them would mean naming all of them.
    """
    rows = conn.execute(
        """SELECT DISTINCT month FROM budget_plans
            WHERE month IS NOT NULL AND is_active = 1
            ORDER BY month DESC"""
    ).fetchall()
    return [row["month"] for row in rows]

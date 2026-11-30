"""SQLite storage layer."""

from __future__ import annotations

import os
import json
import sqlite3
from datetime import datetime, timezone
from collections.abc import Iterable, Iterator
from contextlib import contextmanager
from pathlib import Path

from . import budgets as plans
from . import currencies
from . import savings as goals
from .filters import TransactionQuery
from .models import Budget, Rule, Transaction

SCHEMA_VERSION = 8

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


def _to_v4(conn: sqlite3.Connection) -> None:
    """Give savings goals a home.

    Two tables rather than one, because a goal and its movements are
    different things with different lifetimes: the goal is edited, the
    movements are not. A balance column on the goal would be a second
    source of truth for a figure the movements already answer, wrong
    from the first contribution that failed halfway.

    `ON DELETE CASCADE` so that deleting a goal takes its history with
    it. The alternative — orphaned movements belonging to nothing — is
    not a state any screen could render, and the app asks before
    deleting.
    """
    conn.execute(
        """CREATE TABLE IF NOT EXISTS savings_goals (
               id           INTEGER PRIMARY KEY AUTOINCREMENT,
               name         TEXT    NOT NULL,
               target_minor INTEGER NOT NULL,
               currency     TEXT    NOT NULL,
               icon         TEXT    NOT NULL DEFAULT 'savings',
               description  TEXT    NOT NULL DEFAULT '',
               target_date  TEXT,
               created_at   TEXT    NOT NULL DEFAULT '',
               updated_at   TEXT    NOT NULL DEFAULT ''
           )"""
    )
    conn.execute(
        """CREATE TABLE IF NOT EXISTS goal_movements (
               id           INTEGER PRIMARY KEY AUTOINCREMENT,
               goal_id      INTEGER NOT NULL
                            REFERENCES savings_goals(id) ON DELETE CASCADE,
               kind         TEXT    NOT NULL,
               amount_minor INTEGER NOT NULL,
               currency     TEXT    NOT NULL,
               date         TEXT    NOT NULL,
               note         TEXT    NOT NULL DEFAULT '',
               created_at   TEXT    NOT NULL DEFAULT ''
           )"""
    )
    conn.execute(
        "CREATE INDEX IF NOT EXISTS idx_goal_movement_goal ON goal_movements(goal_id)"
    )
    conn.execute(
        "CREATE INDEX IF NOT EXISTS idx_goal_movement_date ON goal_movements(date)"
    )
    conn.execute(
        "CREATE INDEX IF NOT EXISTS idx_savings_goal_currency ON savings_goals(currency)"
    )


def _to_v5(conn: sqlite3.Connection) -> None:
    """Give the assistant somewhere to keep a conversation.

    Two tables: the thread, and its lines. `ON DELETE CASCADE` so that
    deleting a conversation takes its messages with it — a message
    belonging to nothing is not a state any screen could render, and the
    app asks before deleting.

    What is stored is deliberately thin: the words, the role, and which
    intent was read. No tool results, no insight cards, no provider
    payloads. A figure is a figure from a moment, and a conversation
    that redisplayed last week's totals as though they were current
    would be exactly the stale financial context this feature must not
    have.
    """
    conn.execute(
        """CREATE TABLE IF NOT EXISTS conversations (
               id         INTEGER PRIMARY KEY AUTOINCREMENT,
               title      TEXT    NOT NULL DEFAULT '',
               created_at TEXT    NOT NULL DEFAULT '',
               updated_at TEXT    NOT NULL DEFAULT ''
           )"""
    )
    conn.execute(
        """CREATE TABLE IF NOT EXISTS conversation_messages (
               id              INTEGER PRIMARY KEY AUTOINCREMENT,
               conversation_id INTEGER NOT NULL
                               REFERENCES conversations(id) ON DELETE CASCADE,
               role            TEXT    NOT NULL,
               content         TEXT    NOT NULL,
               intent          TEXT    NOT NULL DEFAULT '',
               created_at      TEXT    NOT NULL DEFAULT ''
           )"""
    )
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_message_conversation
               ON conversation_messages(conversation_id)"""
    )
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_message_created
               ON conversation_messages(created_at)"""
    )
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_conversation_updated
               ON conversations(updated_at)"""
    )


def _to_v6(conn: sqlite3.Connection) -> None:
    """Somewhere to keep what the app has already said, and what to say.

    The unique index on `key` is the whole duplicate-prevention design.
    A notice's key names the situation exactly —
    `budget:food:2026-11:approaching` — so the same read on the next
    sync produces the same key and `INSERT OR IGNORE` drops it. Crossing
    the next threshold produces a different key, which is a different
    thing worth saying.

    Preferences are one row because this is a single-user product. They
    live on the server so the choice follows the account to a second
    device; the scheduling of a device alarm stays on the device that
    fires it, because a phone cannot set an alarm on another phone.
    """
    conn.execute(
        """CREATE TABLE IF NOT EXISTS notifications (
               id          INTEGER PRIMARY KEY AUTOINCREMENT,
               key         TEXT    NOT NULL,
               kind        TEXT    NOT NULL,
               title       TEXT    NOT NULL,
               body        TEXT    NOT NULL DEFAULT '',
               quiet_title TEXT    NOT NULL DEFAULT '',
               quiet_body  TEXT    NOT NULL DEFAULT '',
               target      TEXT    NOT NULL DEFAULT '',
               target_id   TEXT    NOT NULL DEFAULT '',
               is_read     INTEGER NOT NULL DEFAULT 0,
               dismissed   INTEGER NOT NULL DEFAULT 0,
               created_at  TEXT    NOT NULL DEFAULT ''
           )"""
    )
    conn.execute(
        "CREATE UNIQUE INDEX IF NOT EXISTS idx_notification_key ON notifications(key)"
    )
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_notification_unread
               ON notifications(is_read, created_at)"""
    )

    conn.execute(
        """CREATE TABLE IF NOT EXISTS notification_prefs (
               id                    INTEGER PRIMARY KEY CHECK (id = 1),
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


#: version reached -> how to reach it
def _to_v7(conn: sqlite3.Connection) -> None:
    """What a notice is about, beside the sentence it was written as.

    A row written in English and read by someone who has since switched
    to Kiswahili would otherwise stay English forever. `template` names
    the shape of the sentence and `params` carries its parts — a
    category id, a percentage, a month — so the app writes the words in
    whichever language is in force when it is read.

    `title` and `body` stay, and stay English: the CLI and the web
    dashboard have no translation files, and a server with no app
    attached must still be able to say what happened.
    """
    conn.execute(
        "ALTER TABLE notifications ADD COLUMN template TEXT NOT NULL DEFAULT ''"
    )
    conn.execute(
        "ALTER TABLE notifications ADD COLUMN params TEXT NOT NULL DEFAULT '{}'"
    )


def _to_v8(conn: sqlite3.Connection) -> None:
    """Hiding figures on the lock screen becomes the default.

    It shipped the other way round, which read as a choice the user had
    made and was not: the switch defaulted to off, so nobody had opted
    into showing their balance to whoever picked up the phone.

    A stored 0 is therefore flipped rather than respected. That does
    override somebody who turned it off deliberately, and the trade is
    taken knowingly: this is the direction that can be undone in one tap
    from the notification settings screen, and the other direction
    cannot be undone at all.
    """
    conn.execute(
        "UPDATE notification_prefs SET quiet_content = 1 WHERE quiet_content = 0"
    )


MIGRATIONS = {
    2: _to_v2,
    3: _to_v3,
    4: _to_v4,
    5: _to_v5,
    6: _to_v6,
    7: _to_v7,
    8: _to_v8,
}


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


# --- savings goals --------------------------------------------------------


def _goal_from(row) -> goals.SavingsGoal:
    return goals.SavingsGoal(
        id=row["id"],
        name=row["name"],
        target=row["target_minor"],
        currency=row["currency"],
        icon=row["icon"],
        description=row["description"],
        target_date=row["target_date"],
        created_at=row["created_at"],
        updated_at=row["updated_at"],
    )


def _movement_from(row) -> goals.GoalMovement:
    return goals.GoalMovement(
        id=row["id"],
        goal_id=row["goal_id"],
        kind=row["kind"],
        amount=row["amount_minor"],
        currency=row["currency"],
        date=row["date"],
        note=row["note"],
        created_at=row["created_at"],
    )


def list_savings_goals(
    conn: sqlite3.Connection, *, currency: str | None = None
) -> list[goals.SavingsGoal]:
    """Every goal, oldest first. Their order on screen is settled later,
    by how far along each one is."""
    sql = "SELECT * FROM savings_goals"
    params: list[object] = []
    if currency:
        sql += " WHERE currency = ?"
        params.append(currency)
    sql += " ORDER BY id"

    return [_goal_from(row) for row in conn.execute(sql, params).fetchall()]


def get_savings_goal(conn: sqlite3.Connection, goal_id: int) -> goals.SavingsGoal | None:
    row = conn.execute("SELECT * FROM savings_goals WHERE id = ?", (goal_id,)).fetchone()
    return _goal_from(row) if row else None


def find_savings_goal_named(
    conn: sqlite3.Connection, name: str, *, excluding: int | None = None
) -> goals.SavingsGoal | None:
    """A goal already called this, if there is one.

    Compared case-insensitively: "School fees" and "school fees" are the
    same goal to the person who typed them, and two cards with the same
    name is a list nobody can read.
    """
    sql = "SELECT * FROM savings_goals WHERE LOWER(name) = LOWER(?)"
    params: list[object] = [name]
    if excluding is not None:
        sql += " AND id <> ?"
        params.append(excluding)

    row = conn.execute(sql, params).fetchone()
    return _goal_from(row) if row else None


def add_savings_goal(
    conn: sqlite3.Connection,
    *,
    name: str,
    target: int,
    currency: str,
    icon: str = goals.DEFAULT_ICON,
    description: str = "",
    target_date: str | None = None,
    now: str | None = None,
) -> int:
    stamp = now or utc_now()
    with conn:
        cur = conn.execute(
            """INSERT INTO savings_goals
                   (name, target_minor, currency, icon, description, target_date,
                    created_at, updated_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?)""",
            (name, target, currency, icon, description, target_date, stamp, stamp),
        )
    return cur.lastrowid


def update_savings_goal(
    conn: sqlite3.Connection,
    goal_id: int,
    *,
    name: str,
    target: int,
    currency: str,
    icon: str,
    description: str,
    target_date: str | None,
    now: str | None = None,
) -> bool:
    """Replace a goal's plan. The movements are deliberately untouched.

    Lowering a target can complete a goal, but it must never rewrite
    what was actually put in or taken out.
    """
    with conn:
        cur = conn.execute(
            """UPDATE savings_goals
                  SET name = ?, target_minor = ?, currency = ?, icon = ?,
                      description = ?, target_date = ?, updated_at = ?
                WHERE id = ?""",
            (
                name,
                target,
                currency,
                icon,
                description,
                target_date,
                now or utc_now(),
                goal_id,
            ),
        )
    return cur.rowcount > 0


def delete_savings_goal(conn: sqlite3.Connection, goal_id: int) -> bool:
    """Remove a goal and, by cascade, its movements."""
    with conn:
        cur = conn.execute("DELETE FROM savings_goals WHERE id = ?", (goal_id,))
    return cur.rowcount > 0


def list_goal_movements(
    conn: sqlite3.Connection,
    goal_id: int | None = None,
    *,
    kind: str | None = None,
    limit: int | None = None,
    offset: int = 0,
) -> list[goals.GoalMovement]:
    """Movements, newest first.

    Ties on the same day are broken by the order they were recorded in,
    newest on top, so a correction sits above what it corrects.
    """
    sql = ["SELECT * FROM goal_movements WHERE 1=1"]
    params: list[object] = []

    if goal_id is not None:
        sql.append("AND goal_id = ?")
        params.append(goal_id)
    if kind:
        sql.append("AND kind = ?")
        params.append(kind)

    sql.append("ORDER BY date DESC, created_at DESC, id DESC")

    if limit is not None:
        sql.append("LIMIT ? OFFSET ?")
        params.extend([limit, offset])

    return [_movement_from(row) for row in conn.execute(" ".join(sql), params).fetchall()]


def count_goal_movements(
    conn: sqlite3.Connection, goal_id: int, *, kind: str | None = None
) -> int:
    sql = "SELECT COUNT(*) FROM goal_movements WHERE goal_id = ?"
    params: list[object] = [goal_id]
    if kind:
        sql += " AND kind = ?"
        params.append(kind)
    return conn.execute(sql, params).fetchone()[0]


def goal_balance(conn: sqlite3.Connection, goal_id: int) -> int:
    """What the goal holds, floored at zero."""
    row = conn.execute(
        """SELECT COALESCE(SUM(CASE WHEN kind = ? THEN amount_minor
                                    ELSE -amount_minor END), 0)
             FROM goal_movements WHERE goal_id = ?""",
        (goals.CONTRIBUTION, goal_id),
    ).fetchone()
    return max(0, row[0])


def add_goal_movement(
    conn: sqlite3.Connection,
    *,
    goal_id: int,
    kind: str,
    amount: int,
    currency: str,
    date: str,
    note: str = "",
    now: str | None = None,
) -> int:
    """Record a contribution or a withdrawal.

    The balance check and the insert are one transaction, opened
    IMMEDIATE so the write lock is taken before the balance is read. Two
    withdrawals arriving at once therefore cannot both see the same
    balance and both pass: the second waits, reads again, and is refused
    if the first emptied the goal. In PostgreSQL the equivalent is
    `SELECT ... FOR UPDATE` on the goal row, and the shape of this
    function does not change.

    Raises `savings.InvalidGoal` for a withdrawal the goal cannot cover.
    That is the backstop for a rule the form already enforces: a client
    that forgot to check must not be able to produce a negative balance
    on this side of the line.
    """
    stamp = now or utc_now()

    # An implicit transaction left open by an earlier write would make
    # BEGIN IMMEDIATE a nested-transaction error rather than a lock.
    if conn.in_transaction:
        conn.commit()

    conn.execute("BEGIN IMMEDIATE")
    try:
        exists = conn.execute(
            "SELECT 1 FROM savings_goals WHERE id = ?", (goal_id,)
        ).fetchone()
        if exists is None:
            raise goals.InvalidGoal("goal", "goal.missing")

        if kind == goals.WITHDRAWAL:
            held = conn.execute(
                """SELECT COALESCE(SUM(CASE WHEN kind = ? THEN amount_minor
                                            ELSE -amount_minor END), 0)
                     FROM goal_movements WHERE goal_id = ?""",
                (goals.CONTRIBUTION, goal_id),
            ).fetchone()[0]
            held = max(0, held)

            if held <= 0:
                raise goals.InvalidGoal(
                    "amount_minor", "goal.movement.nothing_held"
                )
            if amount > held:
                raise goals.InvalidGoal("amount_minor", "goal.movement.over_held")

        cur = conn.execute(
            """INSERT INTO goal_movements
                   (goal_id, kind, amount_minor, currency, date, note, created_at)
               VALUES (?, ?, ?, ?, ?, ?, ?)""",
            (goal_id, kind, amount, currency, date, note, stamp),
        )
        conn.execute("COMMIT")
    except BaseException:
        conn.execute("ROLLBACK")
        raise

    return cur.lastrowid


# --- assistant conversations ---------------------------------------------


def _conversation_from(row) -> dict:
    return {
        "id": row["id"],
        "title": row["title"],
        "created_at": row["created_at"],
        "updated_at": row["updated_at"],
        "message_count": row["message_count"] if "message_count" in row.keys() else 0,
    }


def _message_from(row) -> dict:
    return {
        "id": row["id"],
        "conversation_id": row["conversation_id"],
        "role": row["role"],
        "content": row["content"],
        "intent": row["intent"],
        "created_at": row["created_at"],
    }


def list_conversations(
    conn: sqlite3.Connection, *, limit: int | None = None
) -> list[dict]:
    """Conversations, most recently used first.

    Empty ones are left out: a thread nobody asked anything in is not a
    conversation, and a history list full of them is a list of nothing.
    """
    sql = """SELECT c.*, COUNT(m.id) AS message_count
               FROM conversations c
               JOIN conversation_messages m ON m.conversation_id = c.id
              GROUP BY c.id
              ORDER BY c.updated_at DESC, c.id DESC"""
    params: list[object] = []
    if limit is not None:
        sql += " LIMIT ?"
        params.append(limit)

    return [_conversation_from(row) for row in conn.execute(sql, params).fetchall()]


def get_conversation(conn: sqlite3.Connection, conversation_id: int) -> dict | None:
    row = conn.execute(
        """SELECT c.*, (SELECT COUNT(*) FROM conversation_messages m
                         WHERE m.conversation_id = c.id) AS message_count
             FROM conversations c WHERE c.id = ?""",
        (conversation_id,),
    ).fetchone()
    return _conversation_from(row) if row else None


def add_conversation(
    conn: sqlite3.Connection, *, title: str, now: str | None = None
) -> int:
    stamp = now or utc_now()
    with conn:
        cur = conn.execute(
            "INSERT INTO conversations (title, created_at, updated_at) VALUES (?, ?, ?)",
            (title, stamp, stamp),
        )
    return cur.lastrowid


def touch_conversation(
    conn: sqlite3.Connection, conversation_id: int, *, now: str | None = None
) -> None:
    """Moves a conversation to the top of the history."""
    with conn:
        conn.execute(
            "UPDATE conversations SET updated_at = ? WHERE id = ?",
            (now or utc_now(), conversation_id),
        )


def delete_conversation(conn: sqlite3.Connection, conversation_id: int) -> bool:
    """Removes a conversation and, by cascade, its messages."""
    with conn:
        cur = conn.execute(
            "DELETE FROM conversations WHERE id = ?", (conversation_id,)
        )
    return cur.rowcount > 0


def list_messages(
    conn: sqlite3.Connection, conversation_id: int, *, limit: int | None = None
) -> list[dict]:
    """A conversation's messages, oldest first — reading order."""
    sql = """SELECT * FROM conversation_messages
              WHERE conversation_id = ?
              ORDER BY id"""
    params: list[object] = [conversation_id]
    if limit is not None:
        sql += " LIMIT ?"
        params.append(limit)

    return [_message_from(row) for row in conn.execute(sql, params).fetchall()]


def add_message(
    conn: sqlite3.Connection,
    *,
    conversation_id: int,
    role: str,
    content: str,
    intent: str = "",
    now: str | None = None,
) -> int:
    """Records one line of a conversation.

    The text and the intent, and nothing else. No tool results, no
    insight cards, no provider payloads: a stored figure is a figure
    from a moment, and showing it later as though it were current is the
    stale-context problem this feature must not have.
    """
    stamp = now or utc_now()
    with conn:
        cur = conn.execute(
            """INSERT INTO conversation_messages
                   (conversation_id, role, content, intent, created_at)
               VALUES (?, ?, ?, ?, ?)""",
            (conversation_id, role, content, intent, stamp),
        )
    return cur.lastrowid


def count_messages_since(
    conn: sqlite3.Connection, *, role: str, since: str
) -> int:
    """How many messages of [role] were recorded since [since].

    What the daily allowance is counted from. Counting stored questions
    rather than keeping a separate tally means the figure cannot drift
    from what actually happened.
    """
    row = conn.execute(
        """SELECT COUNT(*) FROM conversation_messages
            WHERE role = ? AND created_at >= ?""",
        (role, since),
    ).fetchone()
    return row[0]


# --- notifications --------------------------------------------------------


def _notice_from(row) -> dict:
    return {
        "id": row["id"],
        "key": row["key"],
        "kind": row["kind"],
        "title": row["title"],
        "body": row["body"],
        "quiet_title": row["quiet_title"],
        "quiet_body": row["quiet_body"],
        "target": row["target"],
        "target_id": row["target_id"],
        # What the sentence is about, so a reader can write it in their
        # own language rather than the one it happened to be written in.
        "template": row["template"],
        "params": _params_from(row["params"]),
        "is_read": bool(row["is_read"]),
        "created_at": row["created_at"],
    }


def _params_from(raw) -> dict:
    """The stored parts of a notice, or nothing if they will not read.

    A row written before v7, or one somebody edited by hand, falls back
    to an empty dict — and the app then shows the stored English
    sentence, which is the honest outcome rather than a blank card.
    """
    if not raw:
        return {}
    try:
        value = json.loads(raw)
    except (TypeError, ValueError):
        return {}
    return value if isinstance(value, dict) else {}


def list_notifications(
    conn: sqlite3.Connection,
    *,
    unread_only: bool = False,
    limit: int | None = None,
    offset: int = 0,
) -> list[dict]:
    """Notices, newest first."""
    sql = ["SELECT * FROM notifications WHERE dismissed = 0"]
    params: list[object] = []

    if unread_only:
        sql.append("AND is_read = 0")

    sql.append("ORDER BY created_at DESC, id DESC")

    if limit is not None:
        sql.append("LIMIT ? OFFSET ?")
        params.extend([limit, offset])

    return [_notice_from(row) for row in conn.execute(" ".join(sql), params).fetchall()]


def get_notification(conn: sqlite3.Connection, notice_id: int) -> dict | None:
    row = conn.execute(
        "SELECT * FROM notifications WHERE id = ? AND dismissed = 0", (notice_id,)
    ).fetchone()
    return _notice_from(row) if row else None


def count_notifications(conn: sqlite3.Connection, *, unread_only: bool = False) -> int:
    sql = "SELECT COUNT(*) FROM notifications WHERE dismissed = 0"
    if unread_only:
        sql += " AND is_read = 0"
    return conn.execute(sql).fetchone()[0]


def add_notification(
    conn: sqlite3.Connection,
    *,
    key: str,
    kind: str,
    title: str,
    body: str,
    quiet_title: str = "",
    quiet_body: str = "",
    target: str = "",
    target_id: str = "",
    template: str = "",
    params: dict | None = None,
    now: str | None = None,
) -> int | None:
    """Record a notice, unless its key is already here.

    Returns the new id, or None when the key was already present —
    which is the ordinary case, because the same read runs on every
    sync and most of what it finds has already been said.

    `INSERT OR IGNORE` against a unique index rather than a SELECT and
    then an INSERT: two syncs arriving together would both find nothing
    and both write, and the user would be told twice.
    """
    stamp = now or utc_now()
    with conn:
        cur = conn.execute(
            """INSERT OR IGNORE INTO notifications
                   (key, kind, title, body, quiet_title, quiet_body,
                    target, target_id, template, params, is_read, created_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)""",
            (
                key,
                kind,
                title,
                body,
                quiet_title,
                quiet_body,
                target,
                target_id,
                template,
                json.dumps(params or {}, separators=(",", ":")),
                stamp,
            ),
        )
    return cur.lastrowid if cur.rowcount else None


def mark_notification_read(
    conn: sqlite3.Connection, notice_id: int, *, is_read: bool = True
) -> bool:
    with conn:
        cur = conn.execute(
            "UPDATE notifications SET is_read = ? WHERE id = ? AND dismissed = 0",
            (1 if is_read else 0, notice_id),
        )
    return cur.rowcount > 0


def mark_all_notifications_read(conn: sqlite3.Connection) -> int:
    with conn:
        cur = conn.execute(
            "UPDATE notifications SET is_read = 1 WHERE is_read = 0 AND dismissed = 0"
        )
    return cur.rowcount


def delete_notification(conn: sqlite3.Connection, notice_id: int) -> bool:
    """Dismiss one notice.

    The row stays, carrying the key that stops the same notice being
    written again. Deleting it outright would hand the user back the
    very thing they dismissed on the next sync, which is the kind of
    notification spam this whole design exists to prevent.
    """
    with conn:
        cur = conn.execute(
            "UPDATE notifications SET dismissed = 1 WHERE id = ? AND dismissed = 0",
            (notice_id,),
        )
    return cur.rowcount > 0


def clear_notifications(conn: sqlite3.Connection) -> int:
    """Dismiss the whole inbox. Same reasoning as one."""
    with conn:
        cur = conn.execute(
            "UPDATE notifications SET dismissed = 1 WHERE dismissed = 0"
        )
    return cur.rowcount


# --- notification preferences --------------------------------------------
#
# One row, because this is a single-user product. Stored on the server so
# the choice follows the account to a second device; the scheduling of a
# device alarm stays on the device that fires it.


def read_preferences(conn: sqlite3.Connection) -> dict | None:
    row = conn.execute("SELECT * FROM notification_prefs WHERE id = 1").fetchone()
    if row is None:
        return None

    return {
        "channels": {
            name: bool(row[name])
            for name in (
                "budget_alerts",
                "savings_milestones",
                "savings_reminders",
                "transaction_reminders",
                "monthly_summary",
            )
        },
        "quiet_content": bool(row["quiet_content"]),
        "reminder_minute": row["reminder_minute"],
        "reminder_days": tuple(
            int(day) for day in row["reminder_days"].split(",") if day != ""
        ),
        "enabled": bool(row["enabled"]),
        "updated_at": row["updated_at"],
    }


def write_preferences(
    conn: sqlite3.Connection,
    *,
    channels: dict,
    quiet_content: bool,
    reminder_minute: int,
    reminder_days: tuple[int, ...],
    enabled: bool,
    now: str | None = None,
) -> None:
    stamp = now or utc_now()
    with conn:
        conn.execute(
            """INSERT INTO notification_prefs
                   (id, budget_alerts, savings_milestones, savings_reminders,
                    transaction_reminders, monthly_summary, quiet_content,
                    reminder_minute, reminder_days, enabled, updated_at)
               VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
               ON CONFLICT(id) DO UPDATE SET
                   budget_alerts = excluded.budget_alerts,
                   savings_milestones = excluded.savings_milestones,
                   savings_reminders = excluded.savings_reminders,
                   transaction_reminders = excluded.transaction_reminders,
                   monthly_summary = excluded.monthly_summary,
                   quiet_content = excluded.quiet_content,
                   reminder_minute = excluded.reminder_minute,
                   reminder_days = excluded.reminder_days,
                   enabled = excluded.enabled,
                   updated_at = excluded.updated_at""",
            (
                int(channels.get("budget_alerts", False)),
                int(channels.get("savings_milestones", False)),
                int(channels.get("savings_reminders", False)),
                int(channels.get("transaction_reminders", False)),
                int(channels.get("monthly_summary", False)),
                int(quiet_content),
                reminder_minute,
                ",".join(str(day) for day in reminder_days),
                int(enabled),
                stamp,
            ),
        )

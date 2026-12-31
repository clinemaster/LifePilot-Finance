"""Storage layer: the schema, the migrations, and every statement.

All the SQL the engine runs is here or in the reporting layer above it, and
it is written once. `dialect.py` is what lets that one copy run on SQLite
and on PostgreSQL; this module never asks which one it is talking to.
"""

from __future__ import annotations

import os
import json
from datetime import date as Date
from datetime import datetime, timezone
from collections.abc import Iterable, Iterator, Mapping
from contextlib import contextmanager
from pathlib import Path

from . import budgets as plans
from . import categories
from . import currencies
from . import dialect
from . import positions
from . import recurrence as repeats
from . import savings as goals
from .dialect import Connection
from .filters import TransactionQuery
from .models import Budget, Rule, Transaction

SCHEMA_VERSION = 20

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


#: The `user_id` of a row that has not been attributed to an account yet.
#:
#: Zero rather than NULL so the column can be NOT NULL with a default, which
#: is what makes v9 additive. No account ever has id 0, so an unassigned row
#: matches no owner — it can be invisible, never misattributed.
UNASSIGNED_OWNER = 0

#: Tables that carry their owner directly.
#:
#: `goal_movements` and `conversation_messages` are absent on purpose: they
#: reach their owner through their parent. `budgets` is absent because it is
#: a dead table kept only because Rule 4 forbids dropping it.
OWNED_TABLES = (
    "transactions",
    "rules",
    "categorization_rules",
    "budget_plans",
    "savings_goals",
    "conversations",
    "notifications",
    "notification_settings",
    "recurring_schedules",
    "custom_categories",
    # Release 2 Phase I. Four of the seven new tables carry their owner
    # directly; `journal_lines` and `asset_documents` reach one through
    # their parent, the way `goal_movements` does, and `ledger_accounts`
    # carries one because a chart of accounts is per person.
    "financial_accounts",
    "assets",
    "liabilities",
    "ledger_accounts",
    "journal_entries",
    # Release 2 Phase J. A rate somebody recorded is theirs: two people
    # converting on the same day may legitimately hold different rates,
    # because a rate is what *they* were given.
    "exchange_rates",
    # Release 2 Phase K. A statement somebody issued, with the figures it
    # said at the time.
    "saved_statements",
)

#: Every table whose rows point at a category, and what to do about it.
#:
#: Release 2 Phase E2. Deleting one of an account's own categories has to
#: know what would be orphaned, and the answer is **not** "transactions
#: and budgets": this was measured against a live schema rather than
#: recalled, and there are six columns. Two of them are dead tables that
#: Rule 4 forbids dropping, which is why they are classified here with a
#: reason instead of being left out and looking like an oversight.
#:
#: `tests/test_categories_custom.py` reads the schema and fails on a
#: seventh nobody has classified — the shape `uploads.TICKETED` uses, and
#: for the same reason: a table that starts holding a category would
#: otherwise inherit silence.
CATEGORY_HOLDERS = (
    # (table, column) — counted, and re-filed when the owner asks.
    ("transactions", "category"),
    ("budget_plans", "category"),
    # Phase C. A schedule pointing at a deleted category would generate
    # into something no picker offers, for as long as it stayed active.
    ("recurring_schedules", "category"),
    # A keyword rule is the account's own and editable, so it can point
    # at the account's own category too.
    ("categorization_rules", "category"),
)

#: The category-holding tables nothing reads, with why.
#:
#: `rules` is v10's seed source for `categorization_rules` — copied once,
#: never read again — and `budgets` is the dead table `budget_plans`
#: replaced. Neither can be attributed to an account (`budgets` has no
#: `user_id` at all), and counting them would refuse a deletion over rows
#: that no screen, report or import can reach.
CATEGORY_HOLDERS_DEAD = ("rules", "budgets")

#: Tables whose `category` column is a different vocabulary altogether.
#:
#: Release 2 Phase I. `assets.category` is one of
#: `positions.ASSET_CATEGORIES` -- land, vehicle, equipment -- and
#: `liabilities.category` one of `positions.LIABILITY_CATEGORIES`. Neither
#: has anything to do with `categories.py`'s spending taxonomy.
#:
#: ## The two sets are **not** disjoint, and it does not matter
#:
#: This note first claimed they were, and the test written beside it
#: disagreed in its first run: `other` is a spending category and also an
#: asset category and also a liability category, and `savings` is both a
#: spending category and an account type.
#:
#: What makes the overlap harmless is narrower and is the property worth
#: holding: **only an account's own categories can be deleted**, their ids
#: all begin `custom:` (`categories.CUSTOM_PREFIX`), and no asset or
#: liability category does. So `refile_category` can never match a row
#: here, whatever the system vocabularies happen to share.
#:
#: Classified rather than left out, because the gate that reads this
#: module's CREATE TABLE statements is right to insist. A table carrying a
#: column called `category` and appearing in none of the three lists is
#: indistinguishable from one somebody forgot.
CATEGORY_HOLDERS_UNRELATED = ("assets", "liabilities")

#: Tables whose rows reach their owner through a parent row.
#:
#: The two `OWNED_TABLES` deliberately leaves out. They need naming for the
#: same reason the owned ones do: `forget_owner` has to delete them, and a
#: child left behind by a purge is somebody's deleted record still readable
#: through its parent's id.
OWNED_THROUGH = {
    "goal_movements": ("goal_id", "savings_goals"),
    "conversation_messages": ("conversation_id", "conversations"),
    # Release 2 Phase I. A line reaches its owner through its entry and a
    # document link through its asset, which is §7.1's rule: child tables
    # reach their owner through their parent, so there is one place to get
    # it wrong instead of five.
    "journal_lines": ("entry_id", "journal_entries"),
    "asset_documents": ("asset_id", "assets"),
}

#: Tables that predate ownership and have no `user_id` at all.
#:
#: `budgets` is the dead table Rule 4 forbids dropping; `notification_prefs`
#: is the single-user settings row that `notification_settings` replaced in
#: v10. Nothing reads either for any account, and neither can be attributed
#: to one — so `forget_owner` clears them only when the owner it is
#: forgetting is the **last** one in the file, where there is nobody else
#: they could belong to.
BEFORE_OWNERSHIP = ("budgets", "notification_prefs")

#: Tables created after v9, so they have no rows predating ownership.
#:
#: `count_unassigned` and `assign_owner` still cover them — a row copied
#: from a table that was never backfilled carries that table's sentinel —
#: but the migration test knows not to expect unowned rows here on an
#: upgrade from v1.
OWNED_SINCE_V10 = (
    "categorization_rules",
    "notification_settings",
    "recurring_schedules",
    "custom_categories",
    "financial_accounts",
    "assets",
    "liabilities",
    "ledger_accounts",
    "journal_entries",
)

#: Tables whose primary key is a generated `id`.
#:
#: SQLite hands the new value back as `cursor.lastrowid`; PostgreSQL has no
#: such thing and needs `RETURNING id` appended to the INSERT, which the
#: dialect does for exactly these tables. The two tables left out are the
#: two that have no surrogate key: `budgets` is keyed by category, and
#: `notification_prefs` holds one row with a fixed id.
#:
#: `tests/test_dialect.py` reads the CREATE TABLE statements in this module
#: and fails if this set and the schema ever disagree — a table added with
#: an `id` and left out here would otherwise return None from its insert.
TABLES_WITH_ID = frozenset(
    {
        "transactions",
        "rules",
        "categorization_rules",
        "budget_plans",
        "savings_goals",
        "goal_movements",
        "conversations",
        "conversation_messages",
        "notifications",
        "custom_categories",
        "recurring_schedules",
        "financial_accounts",
        "assets",
        "liabilities",
        "ledger_accounts",
        "journal_entries",
        "journal_lines",
        "exchange_rates",
        "saved_statements",
    }
)


def resolve_db_path(explicit: str | os.PathLike[str] | None = None) -> Path | str:
    """Pick the database: CLI flag, then $LIFEPILOT_DB, then the default.

    Returns a `Path` to a SQLite file, or a `postgresql://` URL as a string
    when that is what was asked for. One setting carries either, so nothing
    downstream has to learn a second way to say where the data is.
    """
    if explicit:
        return str(explicit) if dialect.is_postgres_url(explicit) else Path(explicit)
    env = os.environ.get("LIFEPILOT_DB")
    if env:
        return env if dialect.is_postgres_url(env) else Path(env)
    return DEFAULT_DB_PATH


def describe_target(target: Path | str) -> str:
    """How to name [target] in output a person reads.

    A PostgreSQL URL can carry a password, and printing a credential to a
    terminal or a log is how it ends up in a scrollback buffer or a support
    ticket, so the userinfo is replaced rather than shown.
    """
    if not dialect.is_postgres_url(target):
        return str(target)
    url = str(target)
    scheme, _, rest = url.partition("://")
    if "@" not in rest:
        return url
    userinfo, _, host = rest.rpartition("@")
    user = userinfo.split(":", 1)[0]
    return f"{scheme}://{user}:***@{host}" if ":" in userinfo else f"{scheme}://{userinfo}@{host}"


def connect(path: str | os.PathLike[str] | None = None) -> Connection:
    """Open (creating if needed) the database and make sure the schema is current."""
    target = resolve_db_path(path)
    if not dialect.is_postgres_url(target) and str(target) != ":memory:":
        Path(target).parent.mkdir(parents=True, exist_ok=True)

    # Engine-specific connection settings — SQLite's PRAGMAs — live in the
    # dialect, so this function says where the data is and nothing about
    # which database is holding it.
    conn = dialect.open_connection(target, tables_with_id=TABLES_WITH_ID)
    init_db(conn)
    return conn


def init_db(conn: Connection) -> None:
    """Create the schema if it is absent, then migrate it to current.

    A brand-new database takes exactly the same path as an old one: SCHEMA
    builds the version 1 shape, and the migrations below carry it forward.
    One path means the upgrade is exercised every time a fresh database is
    created, which is a far better test of it than any test could be.
    """
    with conn:
        conn.executescript(SCHEMA)
    migrate(conn)


def migrate(conn: Connection) -> int:
    """Bring the schema up to [SCHEMA_VERSION]. Returns the version reached.

    Keyed on the version the database itself reports, so it says which
    migrations it has had rather than the application guessing. On SQLite
    that is `PRAGMA user_version`, stored in the file header; on PostgreSQL,
    which has no such header, it is a one-row `schema_version` table that
    the dialect creates and reads. Both answer the same question, which is
    why this loop does not know which one it is asking.

    A database at 0 — either brand new, or written before versioning
    existed — is treated as version 1, because the SCHEMA above has just
    guaranteed that shape.

    Every migration here is additive: new columns with defaults, new
    indexes, new tables. No DROP, no rename, no type change, no destructive
    backfill (architecture Rule 4). A migration that cannot be written that
    way needs a new table and a copy, not an exception to the rule.
    """
    version = conn.dialect.schema_version(conn) or 1

    while version < SCHEMA_VERSION:
        step = MIGRATIONS[version + 1]
        with conn:
            step(conn)
        version += 1
        # Stamped outside the transaction above, and only after the step has
        # committed, so an interrupted migration is retried rather than
        # skipped. On SQLite that is forced on us — PRAGMA user_version is
        # not transactional — and on PostgreSQL it is a deliberate choice to
        # keep the same recovery behaviour on both engines.
        conn.dialect.set_schema_version(conn, version)

    return version


def _to_v2(conn: Connection) -> None:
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


def _to_v3(conn: Connection) -> None:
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


def _to_v4(conn: Connection) -> None:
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


def _to_v5(conn: Connection) -> None:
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


def _to_v6(conn: Connection) -> None:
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
def _to_v7(conn: Connection) -> None:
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


def _to_v8(conn: Connection) -> None:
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


def _to_v9(conn: Connection) -> None:
    """Give every owned record an owner.

    Phase 1B step 4. Additive throughout: a new column with a default on each
    table that owns records directly, and new indexes. No table is rebuilt,
    nothing is renamed, no row's existing columns change.

    ## Why the default is 0 and not 1

    Nobody's account has id 0, so an un-backfilled row matches no owner. The
    tempting alternative — default 1, on the assumption that the owner is the
    first account — is wrong in a way that matters: if the owner's account id
    is anything else, every existing record would be attributed to whoever
    *does* hold id 1, and step 5's scoping would then show one person another
    person's ledger. A sentinel cannot leak. The worst it can do is make
    records invisible, which is loud, recoverable, and strictly better.

    The assignment itself is `manage.py backfill_ownership`, because the
    owner is identified by an email address in Django's settings and this
    module cannot read either (Rule 3). `assign_owner` below is the SQL it
    calls.

    ## Which tables, and which not

    Six tables own records directly. `goal_movements` and
    `conversation_messages` do not: they reach their owner through their
    parent, with `ON DELETE CASCADE` already keeping them attached. One join
    to get wrong instead of three.

    `budgets` — the original standing-limits table — gets nothing. Nothing
    reads or writes it any more; `budget_plans` superseded it in v3 and the
    only surviving reference is that migration's own copy-out. It stays
    because Rule 4 forbids dropping a table that holds someone's data, not
    because it is live.

    ## The two unique indexes become per-owner

    `idx_budget_plan_unique` and `idx_notification_key` are both unique on
    columns that say nothing about who owns the row, so under multi-user they
    would stop a second person from having a November food budget, or from
    ever receiving a notification someone else had already received. Both are
    *indexes*, created by earlier migrations — dropping and recreating one
    destroys no data and is reversible, which is not what Rule 4's "no DROP"
    is about. Today, with one account, the replacements behave identically.

    Three constraints that are *inline table constraints* cannot be fixed
    this way and are not fixed here —
    `transactions.fingerprint UNIQUE`, `rules UNIQUE(pattern, category)` and
    `notification_prefs`'s one-row CHECK. See
    `docs/RELEASE_1_PHASE_1B_STEP_4.md` §3: each needs a new table and a
    copy, which is Rule 4's own prescription and a change of a different
    size from this one.
    """
    # Spelled out rather than read from `OWNED_TABLES`, because a migration
    # has to mean the same thing forever. When v10 added two more owned
    # tables to that constant, a v9 written against it started trying to
    # ALTER tables that do not exist until the migration *after* it — on
    # every upgrade from v8. A migration is a historical record; it may not
    # depend on a value a later version can change.
    tables = (
        "transactions",
        "rules",
        "budget_plans",
        "savings_goals",
        "conversations",
        "notifications",
    )
    for table in tables:
        # Checked rather than assumed, because this step has to be safe to
        # run twice. The runner stamps a version only after the step has
        # committed — so that an interrupted migration is retried rather
        # than skipped — and a bare ADD COLUMN on the retry would fail with
        # "duplicate column" and leave the database stuck at version 8.
        if "user_id" in conn.dialect.table_columns(conn, table):
            continue
        conn.execute(
            f"ALTER TABLE {table} ADD COLUMN "
            f"user_id INTEGER NOT NULL DEFAULT {UNASSIGNED_OWNER}"
        )

    # Indexes leading with user_id, because every query step 5 writes will
    # filter on it first. An index on (date) alone would still be scanned in
    # full for one account's month.
    conn.execute(
        "CREATE INDEX IF NOT EXISTS idx_tx_owner_date ON transactions(user_id, date)"
    )
    # Rule precedence is (priority ASC, id ASC); the owner joins the front.
    conn.execute(
        "CREATE INDEX IF NOT EXISTS idx_rule_owner ON rules(user_id, priority, id)"
    )
    conn.execute(
        "CREATE INDEX IF NOT EXISTS idx_budget_plan_owner ON budget_plans(user_id, month)"
    )
    conn.execute(
        "CREATE INDEX IF NOT EXISTS idx_goal_owner ON savings_goals(user_id)"
    )
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_conversation_owner
               ON conversations(user_id, updated_at)"""
    )
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_notification_owner
               ON notifications(user_id, created_at)"""
    )

    conn.execute("DROP INDEX IF EXISTS idx_budget_plan_unique")
    conn.execute(
        """CREATE UNIQUE INDEX IF NOT EXISTS idx_budget_plan_unique_owner
               ON budget_plans (user_id, kind, COALESCE(category, ''),
                                COALESCE(month, ''), currency)
               WHERE is_active = 1"""
    )
    conn.execute("DROP INDEX IF EXISTS idx_notification_key")
    conn.execute(
        """CREATE UNIQUE INDEX IF NOT EXISTS idx_notification_key_owner
               ON notifications(user_id, key)"""
    )


def _to_v10(conn: Connection) -> None:
    """Make two single-user constraints per-account (decision D40).

    v9 gave every table an owner, which was enough for *reading*: scoped
    queries, and no account seeing another's records. It was not enough for
    *writing*, because two constraints declared inside `CREATE TABLE` still
    described a world with one user in it:

    - `rules UNIQUE(pattern, category)` — a second account could not have a
      categorization rule a first account already had. `INSERT OR IGNORE`
      made that silent;
    - `notification_prefs`'s `id INTEGER PRIMARY KEY CHECK (id = 1)` — one
      row of preferences for the whole installation.

    Neither can be altered additively: an inline constraint cannot be
    dropped on SQLite, and dropping one anywhere would breach Rule 4. Rule 4
    names the remedy itself — *"a migration that cannot be written that way
    needs a new table and a copy"* — which is what v3 did when
    `budget_plans` superseded `budgets`, and what this does twice.

    Both originals stay. Nothing reads them after this, and they are not
    dropped, because Rule 4 forbids dropping a table that holds someone's
    data even once something better holds it too.

    The third constraint in that family, `transactions.fingerprint UNIQUE`,
    is **not** addressed here. It needed no new table: the fingerprint now
    folds the owner in, so two accounts recording the same transaction no
    longer compute the same hash. See `models.Transaction.fingerprint` and
    `add_transaction`.
    """
    # --- rules -----------------------------------------------------------
    conn.execute(
        """CREATE TABLE IF NOT EXISTS categorization_rules (
               id         INTEGER PRIMARY KEY AUTOINCREMENT,
               user_id    INTEGER NOT NULL,
               pattern    TEXT    NOT NULL,
               category   TEXT    NOT NULL,
               priority   INTEGER NOT NULL DEFAULT 100,
               is_regex   INTEGER NOT NULL DEFAULT 0,
               created_at TEXT    NOT NULL DEFAULT '',
               UNIQUE(user_id, pattern, category)
           )"""
    )
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_rule_owner_order
               ON categorization_rules(user_id, priority, id)"""
    )
    # `OR IGNORE` because a migration step has to be safe to run twice: the
    # version is stamped only after the step commits, so an interrupted
    # upgrade retries it. A second copy would otherwise hit
    # `UNIQUE(user_id, pattern, category)` and leave the database stuck.
    #
    # Ordered by the old id so precedence survives: ties on priority are
    # broken by insertion order, and a reordered copy would quietly
    # recategorize somebody's ledger.
    conn.execute(
        """INSERT OR IGNORE INTO categorization_rules
               (user_id, pattern, category, priority, is_regex, created_at)
           SELECT user_id, pattern, category, priority, is_regex, ''
             FROM rules ORDER BY id"""
    )

    # --- notification preferences ---------------------------------------
    conn.execute(
        """CREATE TABLE IF NOT EXISTS notification_settings (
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
    # The one existing row is this installation's only user's, so it is
    # copied to whoever owns records here. More than one owner cannot
    # happen yet — the owner gate is still up — but if it ever did, every
    # one of them had been sharing that row, so every one of them keeps it.
    existing = conn.execute(
        "SELECT * FROM notification_prefs WHERE id = 1"
    ).fetchone()
    if existing is not None:
        # An installation can have preferences and no records at all —
        # somebody who set up notifications before writing anything down.
        # `owners_present` is empty there, and copying to nobody would throw
        # the settings away on upgrade, so the local default takes them, the
        # same id `local_owner` gives a ledger with nothing in it.
        #
        # On a server whose owner account is not id 1 this puts the
        # preferences on the wrong row and that account reads the defaults.
        # That is a preference, recoverable by opening the settings screen;
        # the alternative is losing it for certain.
        recipients = sorted(owners_present(conn)) or [LOCAL_OWNER]
        for owner in recipients:
            conn.execute(
                """INSERT INTO notification_settings
                       (user_id, budget_alerts, savings_milestones,
                        savings_reminders, transaction_reminders,
                        monthly_summary, quiet_content, reminder_minute,
                        reminder_days, enabled, updated_at)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                   ON CONFLICT(user_id) DO NOTHING""",
                (
                    owner,
                    existing["budget_alerts"],
                    existing["savings_milestones"],
                    existing["savings_reminders"],
                    existing["transaction_reminders"],
                    existing["monthly_summary"],
                    existing["quiet_content"],
                    existing["reminder_minute"],
                    existing["reminder_days"],
                    existing["enabled"],
                    existing["updated_at"],
                ),
            )


def _to_v11(conn: Connection) -> None:
    """Two more things an account can ask to hear about.

    Phase 2 Stage 8, decision **D68**: a document running out of time and a
    reminder somebody set on a note go *through the existing notification
    pipeline*, which means they need the one thing the pipeline keys every
    notice on — a preference channel. Two columns, additive, with
    defaults, which is Rule 4's whole shape.

    ## Why both default to on

    The two channels that were added off — a nudge to record a transaction,
    a nudge to put money aside — are the **app asking the user for
    something**. These two are the app answering: a licence that expires
    costs somebody a morning at a government office, and a note reminder
    was asked for explicitly. Defaulting that to off would be ignoring a
    request the user had already made.

    ## The one-row table is left alone

    `notification_prefs` is the pre-v10 single-row table that v10 copied
    out of and stopped reading. Adding columns to it would be adding
    columns nothing reads; it stays as it is, because Rule 4 says no
    `DROP` and nothing says to keep feeding it.
    """
    # Checked first, because the runner stamps a version only *after* the
    # step commits — so an interrupted upgrade retries this, and a bare
    # `ALTER TABLE ADD COLUMN` on the retry fails with "duplicate column"
    # and leaves the database stuck at v10 for good.
    # `tests/test_migrations.py` is that requirement, and it caught this
    # one before it shipped.
    held = conn.dialect.table_columns(conn, "notification_settings")

    if "document_expiry" not in held:
        conn.execute(
            "ALTER TABLE notification_settings "
            "ADD COLUMN document_expiry INTEGER NOT NULL DEFAULT 1"
        )
    if "note_reminders" not in held:
        conn.execute(
            "ALTER TABLE notification_settings "
            "ADD COLUMN note_reminders INTEGER NOT NULL DEFAULT 1"
        )


def _to_v12(conn: Connection) -> None:
    """Somewhere to keep a repeating income or expense.

    Release 2 Phase A. One table, additive, with every column defaulted
    (Rule 4). A recurring schedule is a financial record that produces
    transactions, so it belongs to this runner and not to Django's: there
    is no ORM model for it and there must not be one, for the same reason
    there is none for a transaction or a budget.

    ## What is not here

    Nothing on `transactions`. Whether a generated row counts towards a
    report is the owner's decision Q6 and arrives in v13, and until it does
    this table can be filled in and read without changing the meaning of a
    single existing figure. That split is the point of doing it in two
    steps rather than one.

    ## The cursor

    `last_generated_date` is how far the schedule has been carried, and it
    is nullable because "nothing yet" and "carried to the 31st" are
    different facts that a reader must not have to guess between. Null
    means the walk starts at the first occurrence; `recurrence.due` reads
    it that way.

    No backfill, because there are no rows to backfill — the table is new.

    ## No uniqueness

    Deliberate. Two rental properties paying the same amount on the same
    day of the month are two schedules, not a duplicate, and a constraint
    saying otherwise would refuse somebody's second flat. What must not
    happen twice is an **occurrence**, and that is guarded where it belongs:
    `recurrence.occurrence_key` through `transactions.fingerprint`.
    """
    conn.execute(
        """CREATE TABLE IF NOT EXISTS recurring_schedules (
               id                  INTEGER PRIMARY KEY AUTOINCREMENT,
               user_id             INTEGER NOT NULL DEFAULT 0,
               kind                TEXT    NOT NULL,
               name                TEXT    NOT NULL,
               category            TEXT    NOT NULL,
               amount_minor        INTEGER NOT NULL,
               currency            TEXT    NOT NULL,
               frequency           TEXT    NOT NULL,
               interval_days       INTEGER NOT NULL DEFAULT 0,
               day_of_month        INTEGER NOT NULL DEFAULT 0,
               day_of_week         INTEGER NOT NULL DEFAULT 0,
               month_of_year       INTEGER NOT NULL DEFAULT 0,
               start_date          TEXT    NOT NULL,
               end_date            TEXT,
               status              TEXT    NOT NULL DEFAULT 'active',
               autoconfirm         INTEGER NOT NULL DEFAULT 0,
               last_generated_date TEXT,
               note                TEXT    NOT NULL DEFAULT '',
               created_at          TEXT    NOT NULL DEFAULT '',
               updated_at          TEXT    NOT NULL DEFAULT ''
           )"""
    )

    # The generator's only query: the active schedules of one account. It
    # runs on every app open, so it is the one read worth an index here.
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_recurring_owner
               ON recurring_schedules (user_id, status)"""
    )


def _to_v13(conn: Connection) -> None:
    """Say whether a transaction is a record of money that moved.

    Release 2 Phase B, the owner's decision **Q6**. Two columns, additive,
    both defaulted (Rule 4) -- and the defaults are the load-bearing part.

    ## `status` defaults to `confirmed`

    Not to `scheduled`, and this is the difference between an additive
    migration and a destructive one. A migration can be additive in schema
    and still change what existing rows **mean**: defaulting to `scheduled`
    would retroactively turn a year of somebody's recorded spending into a
    forecast, and every figure in the product would move the moment this
    ran. Defaulting to `confirmed` means every row that exists today keeps
    exactly the meaning it has today, and only rows written from here on
    can say anything else.

    ## `schedule_id` defaults to zero

    `models.MANUAL`, the same sentinel shape as `UNASSIGNED_OWNER`: no
    schedule has id 0, so an existing row matches no schedule rather than
    matching the first one.

    ## No backfill, and nothing to backfill

    Both defaults are the right answer for every row already there, which
    is what makes this the rare migration with no follow-up command. v9
    needed `backfill_ownership` because `DEFAULT 0` was a sentinel nobody
    could resolve from inside the engine; here the default is the truth.

    ## Why the index

    "Which of my transactions are scheduled?" is a list the app draws, and
    "which rows did this schedule write?" is what a schedule's detail
    screen shows. Both are narrow reads over a wide table.
    """
    # Checked first: the runner stamps a version only after the step
    # commits, so an interrupted upgrade retries this, and a bare ALTER on
    # the retry fails with "duplicate column" and strands the database at
    # v12 for good. v11 learned this the hard way.
    held = conn.dialect.table_columns(conn, "transactions")

    if "status" not in held:
        conn.execute(
            "ALTER TABLE transactions "
            "ADD COLUMN status TEXT NOT NULL DEFAULT 'confirmed'"
        )
    if "schedule_id" not in held:
        conn.execute(
            "ALTER TABLE transactions "
            "ADD COLUMN schedule_id INTEGER NOT NULL DEFAULT 0"
        )

    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_tx_status
               ON transactions (user_id, status)"""
    )
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_tx_schedule
               ON transactions (schedule_id)"""
    )


def _to_v14(conn: Connection) -> None:
    """One more thing an account can ask to hear about.

    Release 2 Phase D2. A schedule recording a transaction is the first
    notice in this product about a row the **product** wrote rather than
    one the user made, and it goes through the existing pipeline — the same
    inbox, the same preferences, the same quiet wording, the same keys —
    which is decision D68 applied again.

    ## Why it defaults to on

    The two channels that were added **off** are the app asking the user
    for something: a nudge to record a transaction, a nudge to put money
    aside. The three that were added **on** are the app answering. This is
    the strongest case of answering there is: a transaction appeared in
    somebody's ledger that they did not type, and defaulting that to
    silence would mean the product changing their records without telling
    them.

    No backfill. An existing account gets the column's default, which is
    the answer it would have chosen.
    """
    # Checked first, because the runner stamps a version only *after* the
    # step commits -- so an interrupted upgrade retries this, and a bare
    # `ALTER TABLE ADD COLUMN` on the retry fails with "duplicate column"
    # and leaves the database stuck at v13 for good. v11 learned this.
    held = conn.dialect.table_columns(conn, "notification_settings")

    if "recurring_generated" not in held:
        conn.execute(
            "ALTER TABLE notification_settings "
            "ADD COLUMN recurring_generated INTEGER NOT NULL DEFAULT 1"
        )


def _to_v15(conn: Connection) -> None:
    """Somewhere to keep a category an account invented for itself.

    Release 2 Phase E2, and the half of §2 that a code-defined list cannot
    do: the directive asks for categories *"configurable without
    application code changes for every new category"*, and a compiled app
    cannot be handed a new icon or a new translation by a configuration
    file. So the extensible half is a table, and the fixed half stays in
    code where both sides agree about it.

    ## The slug is a column, not an expression index

    The proposal wrote `CREATE UNIQUE INDEX ... (user_id, kind,
    lower(label))`. An expression index works on both engines, but it puts
    the normalisation rule in the index definition — where nothing can read
    it, and where it has to be repeated by every query that wants to find a
    duplicate before inserting one. `slug` holds `categories.slug_for`'s
    answer, it **is** the back half of the category's id, and a plain
    unique index over it says the same thing in a way the code can also
    say.

    ## Uniqueness is on the slug, per owner, per side

    Three columns, and each one earns its place. Per **owner** because two
    accounts may each have a *Shule*. Per **side** because `other` already
    proves an id means different things on the two sides of the ledger.
    And on the **slug** rather than the label because the slug is what
    ends up in `transactions.category`: "Shule", "shule" and "  SHULE  "
    are one category, and if they were three the second one would collide
    on an id that was already taken.

    No backfill — the table is new, and no existing row can point into it
    because no existing id starts with `custom:`.
    """
    conn.execute(
        """CREATE TABLE IF NOT EXISTS custom_categories (
               id         INTEGER PRIMARY KEY AUTOINCREMENT,
               user_id    INTEGER NOT NULL DEFAULT 0,
               kind       TEXT    NOT NULL,
               slug       TEXT    NOT NULL,
               label      TEXT    NOT NULL,
               created_at TEXT    NOT NULL DEFAULT ''
           )"""
    )

    conn.execute(
        """CREATE UNIQUE INDEX IF NOT EXISTS idx_custom_category_unique
               ON custom_categories (user_id, kind, slug)"""
    )


def _to_v16(conn: Connection) -> None:
    """Who money went to, and how it got there.

    Release 2 Phase G. Two columns, additive, both defaulted to the empty
    string (Rule 4) -- and as in v13 the defaults are the load-bearing
    part, for the opposite reason. There the default had to be the
    *truth* about existing rows; here the truth about every existing row
    is that **nobody was asked**, and the empty string is the one value
    that says so. `payments.UNSTATED` is that string, named, so a reader
    does not have to guess whether a blank method means cash.

    ## Why not reuse `description` and `notes`

    The directive asks voice extraction to identify the merchant or
    recipient and the payment method. `description` is what a
    transaction *was* -- "Fuel", "Groceries" -- and overwriting it with
    "Puma" loses the half somebody filed the row under. `notes` is free
    text and would make the method unfilterable, which is the whole
    point of a closed vocabulary.

    More plainly: a review screen that shows a merchant and a payment
    method, and a save that throws both away, is the dishonest shape
    this project keeps refusing elsewhere -- a declared thing nothing
    reads. Either the fields are extracted and kept, or they are not
    extracted.

    ## The fingerprint is deliberately untouched

    `Transaction.fingerprint` hashes date, description, amount and
    account, and neither of these joins it. The docstring there says why
    in general -- a fingerprint that changed shape would make a re-import
    of an already-imported file insert every row a second time -- and
    there is a reason specific to these two: a CSV import knows neither,
    so folding them in would hash every imported row differently from
    the same row re-imported after somebody filled in the merchant by
    hand.

    ## No index

    Neither column is a predicate any screen reads by today. An index on
    a column nothing filters on is write cost for nothing, and adding one
    later is additive in its own right.
    """
    # Checked first, for v11's reason: the runner stamps a version only
    # after the step commits, so an interrupted upgrade retries this and
    # a bare ALTER would fail with "duplicate column" and strand the
    # database at v15 for good.
    held = conn.dialect.table_columns(conn, "transactions")

    if "merchant" not in held:
        conn.execute(
            "ALTER TABLE transactions "
            "ADD COLUMN merchant TEXT NOT NULL DEFAULT ''"
        )
    if "payment_method" not in held:
        conn.execute(
            "ALTER TABLE transactions "
            "ADD COLUMN payment_method TEXT NOT NULL DEFAULT ''"
        )


def _to_v17(conn: Connection) -> None:
    """Somewhere to keep what somebody owns, owes, and the books behind it.

    Release 2 Phase I. Seven tables, all new, every column defaulted where
    a default is meaningful (Rule 4). Nothing existing is touched: no
    column is added to `transactions`, no figure any report produces today
    moves by a shilling, and a database that has run this behaves exactly
    like one that has not until somebody records their first account.

    That is deliberate and is the same split v12 made: the tables arrive
    first and can be filled in and read; what they *do* to the rest of the
    product arrives in the phase that earns it.

    ## Why seven and not three

    The three a person sees -- `financial_accounts`, `assets`,
    `liabilities` -- are domain records: a name, a kind, a provider, the
    dates. **None of them holds a balance.** The three underneath --
    `ledger_accounts`, `journal_entries`, `journal_lines` -- are the
    double entry that does, and every figure in the product's position is
    summed from the last of them.

    Keeping them apart is what makes the equation provable. If an asset
    carried `current_value_minor`, nothing would stop that column and the
    entries behind it from disagreeing, and `assets = liabilities + net
    worth` would be an assertion about a cache. Summed from the lines it
    is an assertion about the books.

    The seventh, `asset_documents`, is the one cross-runner reference in
    this schema: an asset's supporting scan is bytes, bytes are the
    wallet's (D67), and the wallet is a Django app. It holds ids and no
    foreign key, for the reason `user_id` holds one and no foreign key --
    two runners over one database, and neither may constrain the other's
    tables. The edge checks the document belongs to the same owner.

    ## What has no index, and why the ones here do

    `idx_journal_lines_account` is the index the whole design rests on:
    every balance in the product is "sum the lines of one ledger account",
    and without it that is a table scan per account per screen.
    `idx_journal_owner_date` is the audit history read -- one owner's
    entries, newest first.

    Nothing else is indexed. The three domain tables are read a dozen rows
    at a time by one owner, which the owner index already covers, and an
    index on a column nothing filters by is write cost for nothing (v16's
    reasoning, unchanged).

    ## No uniqueness on a name

    Two savings accounts at the same bank are two accounts, and two plots
    of land in the same village are two plots. The thing that must not
    happen twice is an **opening balance for one record**, and that is
    guarded where it belongs -- `services.record_opening_balance` refuses
    a second one and offers an adjustment instead, so the correction is
    recorded rather than overwritten.
    """
    conn.execute(
        """CREATE TABLE IF NOT EXISTS ledger_accounts (
               id             INTEGER PRIMARY KEY AUTOINCREMENT,
               user_id        INTEGER NOT NULL DEFAULT 0,
               name           TEXT    NOT NULL,
               classification TEXT    NOT NULL,
               currency       TEXT    NOT NULL,
               system_key     TEXT    NOT NULL DEFAULT '',
               is_active      INTEGER NOT NULL DEFAULT 1,
               created_at     TEXT    NOT NULL DEFAULT ''
           )"""
    )
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_ledger_owner
               ON ledger_accounts (user_id, classification)"""
    )

    conn.execute(
        """CREATE TABLE IF NOT EXISTS journal_entries (
               id                INTEGER PRIMARY KEY AUTOINCREMENT,
               user_id           INTEGER NOT NULL DEFAULT 0,
               entry_date        TEXT    NOT NULL,
               currency          TEXT    NOT NULL,
               source            TEXT    NOT NULL,
               reference         TEXT    NOT NULL DEFAULT '',
               memo              TEXT    NOT NULL DEFAULT '',
               reverses_id       INTEGER NOT NULL DEFAULT 0,
               posted_at         TEXT    NOT NULL DEFAULT ''
           )"""
    )
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_journal_owner_date
               ON journal_entries (user_id, entry_date)"""
    )

    conn.execute(
        """CREATE TABLE IF NOT EXISTS journal_lines (
               id                 INTEGER PRIMARY KEY AUTOINCREMENT,
               entry_id           INTEGER NOT NULL
                                  REFERENCES journal_entries(id) ON DELETE CASCADE,
               ledger_account_id  INTEGER NOT NULL,
               debit_minor        INTEGER NOT NULL DEFAULT 0,
               credit_minor       INTEGER NOT NULL DEFAULT 0,
               memo               TEXT    NOT NULL DEFAULT ''
           )"""
    )
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_journal_lines_account
               ON journal_lines (ledger_account_id)"""
    )
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_journal_lines_entry
               ON journal_lines (entry_id)"""
    )

    conn.execute(
        """CREATE TABLE IF NOT EXISTS financial_accounts (
               id                INTEGER PRIMARY KEY AUTOINCREMENT,
               user_id           INTEGER NOT NULL DEFAULT 0,
               name              TEXT    NOT NULL,
               account_type      TEXT    NOT NULL DEFAULT 'other',
               institution       TEXT    NOT NULL DEFAULT '',
               currency          TEXT    NOT NULL,
               description       TEXT    NOT NULL DEFAULT '',
               opened_on         TEXT    NOT NULL,
               is_active         INTEGER NOT NULL DEFAULT 1,
               ledger_account_id INTEGER NOT NULL DEFAULT 0,
               created_at        TEXT    NOT NULL DEFAULT '',
               updated_at        TEXT    NOT NULL DEFAULT ''
           )"""
    )
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_financial_accounts_owner
               ON financial_accounts (user_id, is_active)"""
    )

    conn.execute(
        """CREATE TABLE IF NOT EXISTS assets (
               id                INTEGER PRIMARY KEY AUTOINCREMENT,
               user_id           INTEGER NOT NULL DEFAULT 0,
               name              TEXT    NOT NULL,
               category          TEXT    NOT NULL DEFAULT 'other',
               description       TEXT    NOT NULL DEFAULT '',
               currency          TEXT    NOT NULL,
               acquired_on       TEXT,
               valued_on         TEXT    NOT NULL,
               is_active         INTEGER NOT NULL DEFAULT 1,
               ledger_account_id INTEGER NOT NULL DEFAULT 0,
               created_at        TEXT    NOT NULL DEFAULT '',
               updated_at        TEXT    NOT NULL DEFAULT ''
           )"""
    )
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_assets_owner
               ON assets (user_id, is_active)"""
    )

    conn.execute(
        """CREATE TABLE IF NOT EXISTS liabilities (
               id                INTEGER PRIMARY KEY AUTOINCREMENT,
               user_id           INTEGER NOT NULL DEFAULT 0,
               name              TEXT    NOT NULL,
               category          TEXT    NOT NULL DEFAULT 'other',
               lender            TEXT    NOT NULL DEFAULT '',
               currency          TEXT    NOT NULL,
               original_minor    INTEGER NOT NULL DEFAULT 0,
               interest_rate_bp  INTEGER NOT NULL DEFAULT 0,
               repayment         TEXT    NOT NULL DEFAULT '',
               description       TEXT    NOT NULL DEFAULT '',
               opened_on         TEXT    NOT NULL,
               is_active         INTEGER NOT NULL DEFAULT 1,
               ledger_account_id INTEGER NOT NULL DEFAULT 0,
               created_at        TEXT    NOT NULL DEFAULT '',
               updated_at        TEXT    NOT NULL DEFAULT ''
           )"""
    )
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_liabilities_owner
               ON liabilities (user_id, is_active)"""
    )

    conn.execute(
        """CREATE TABLE IF NOT EXISTS asset_documents (
               asset_id    INTEGER NOT NULL
                           REFERENCES assets(id) ON DELETE CASCADE,
               document_id INTEGER NOT NULL,
               PRIMARY KEY (asset_id, document_id)
           )"""
    )


def _to_v18(conn: Connection) -> None:
    """Which account a transaction moved, and what a currency is worth.

    Release 2 Phase J. Four columns on `transactions` and one new table,
    all additive, every column defaulted (Rule 4).

    ## The four columns are the whole of §3

    Phase 1 built a ledger and Phase 2 is asked to post ordinary income
    and expenses into it. Nothing could: a transaction said *what* moved
    and never *where from*. `transactions.account` looks like the answer
    and is not -- it is a free-text statement label with a default of
    `'default'`, the field a CSV import puts the file's name in, and it
    has no relationship to `financial_accounts` at all.

    So:

    - **`financial_account_id`** is the account the money moved through.
      Zero means *not stated*, which is the truth about every row written
      before this migration and the reason the column can be additive at
      all. A row with zero is not posted to the ledger and says so -- see
      `services.posting_state`.
    - **`counterpart_kind`** and **`counterpart_id`** are what was on the
      other side, when it is a record somebody keeps rather than a
      category: another account (a transfer), a liability (a loan), an
      asset (a purchase or a sale). The empty string is ordinary income or
      an ordinary expense.
    - **`interest_minor`** is the part of a loan repayment that is
      interest. §3 asks for principal and interest to be separated, and
      the split has to be stored because it cannot be derived: only the
      person holding the statement knows it.

    ## The event is not a column, deliberately

    There is no `event` column. The sign of `amount_cents` says which way
    the money went and `counterpart_kind` says what was on the other side,
    and between them there is exactly one of §3's seven events --
    `positions.event_for` is that table. An `event` column could say *loan
    repayment* on a row whose counterpart is an asset and nothing would
    notice, which is the second-source-of-truth that `services.kind_of`'s
    docstring already refuses for the income/expense distinction.

    ## And the fingerprint is untouched, for v16's reason

    None of the four joins `Transaction.fingerprint`. A CSV import knows
    none of them, so folding them in would hash an imported row
    differently from the same row re-imported after somebody said which
    account it came from.

    ## `exchange_rates`

    §8 asks for documented rates with an effective date, and for the
    original amount and currency to be preserved. The table is therefore
    a *record of rates*, not a conversion log: a rate is `from_minor` of
    one currency being worth `to_minor` of another on a date, which is how
    a person writes a rate down and is exactly two integers. See
    `exchange.py` for why it is a pair rather than a decimal, and for the
    rule that keeps this out of the books: a rate converts a figure
    somebody reads and never reaches a journal line.
    """
    # Checked first, for v11's reason: the runner stamps a version only
    # after the step commits, so an interrupted upgrade retries this and a
    # bare ALTER would fail with "duplicate column" and strand the
    # database at v17 for good.
    held = conn.dialect.table_columns(conn, "transactions")

    if "financial_account_id" not in held:
        conn.execute(
            "ALTER TABLE transactions "
            "ADD COLUMN financial_account_id INTEGER NOT NULL DEFAULT 0"
        )
    if "counterpart_kind" not in held:
        conn.execute(
            "ALTER TABLE transactions "
            "ADD COLUMN counterpart_kind TEXT NOT NULL DEFAULT ''"
        )
    if "counterpart_id" not in held:
        conn.execute(
            "ALTER TABLE transactions "
            "ADD COLUMN counterpart_id INTEGER NOT NULL DEFAULT 0"
        )
    if "interest_minor" not in held:
        conn.execute(
            "ALTER TABLE transactions "
            "ADD COLUMN interest_minor INTEGER NOT NULL DEFAULT 0"
        )

    # The one predicate the posting path reads by: "what has this account
    # got against it", asked whenever an account is deleted or
    # reconciled. Partial would be better -- almost every row is zero
    # while this phase is young -- but a partial index is dialect-specific
    # and `dialect.py` exists to keep those out of here.
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_tx_financial_account
               ON transactions (user_id, financial_account_id)"""
    )

    conn.execute(
        """CREATE TABLE IF NOT EXISTS exchange_rates (
               id            INTEGER PRIMARY KEY AUTOINCREMENT,
               user_id       INTEGER NOT NULL DEFAULT 0,
               source        TEXT    NOT NULL,
               target        TEXT    NOT NULL,
               from_minor    INTEGER NOT NULL,
               to_minor      INTEGER NOT NULL,
               effective_on  TEXT    NOT NULL,
               note          TEXT    NOT NULL DEFAULT '',
               created_at    TEXT    NOT NULL DEFAULT ''
           )"""
    )
    # The read is "the newest rate for this pair on or before this date",
    # which is this index exactly.
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_rates_pair
               ON exchange_rates (user_id, source, target, effective_on)"""
    )


def _to_v20(conn: Connection) -> None:
    """Where a rate came from, and what an exchange linked.

    Release 2 Phase L. Two additive columns and one index, both defaulted
    to the truth about every row that already exists.

    ## `exchange_rates.rate_source` (§5)

    §5 asks for *exchange-rate source identification*, and the obvious
    column name was taken: `source` on this table is the **source
    currency** — the USD in USD→TZS — and has been since Phase J. So this
    is `rate_source`, which is unambiguous at every call site, and the
    cost of the clumsier name is a good deal less than the cost of two
    columns a reader has to tell apart by context.

    The default is the **empty string**, which means *somebody typed it*.
    Every rate in the product today was entered by hand, so an empty
    column is a true statement about all of them rather than a gap — the
    same reasoning `payments.UNSTATED` rests on, where the blank means
    nobody was asked rather than *cash*.

    ## `journal_entries.exchange_of` (§10)

    A currency exchange is **two** balanced entries, one in each currency,
    because Phase I's rule that one entry is single-currency is not up for
    negotiation — see `positions.exchange_lines`. This column is what makes
    them one financial event: both rows carry the same group id, so a
    reader can find the other half, and `reconcile` can tell a lone half
    from a pair.

    Zero means *not part of an exchange*, which is every entry written
    before this phase.
    """
    # Checked rather than assumed, because a step has to be safe to run
    # twice: the runner stamps a version only after the step has committed,
    # so an interrupted migration is retried rather than skipped, and a
    # bare ADD COLUMN on the retry fails with "duplicate column" and leaves
    # the database stuck at 19. The idiom `_to_v9` wrote down.
    if "rate_source" not in conn.dialect.table_columns(conn, "exchange_rates"):
        conn.execute(
            "ALTER TABLE exchange_rates ADD COLUMN rate_source TEXT NOT NULL DEFAULT ''"
        )
    if "exchange_of" not in conn.dialect.table_columns(conn, "journal_entries"):
        conn.execute(
            "ALTER TABLE journal_entries "
            "ADD COLUMN exchange_of INTEGER NOT NULL DEFAULT 0"
        )
    # Finding the other half of an exchange, which is the only read this
    # column has: both halves share the group and there are exactly two.
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_entries_exchange
               ON journal_entries (user_id, exchange_of)"""
    )


def _to_v19(conn: Connection) -> None:
    """A statement as it was issued, and the parameters that made it.

    Release 2 Phase K, §9. One table, new, every column defaulted where a
    default is meaningful (Rule 4). Nothing existing is touched.

    ## Why the figures are stored and not only the parameters

    §9 asks two things that pull against each other: *"preserve the
    ability to reproduce previously generated reports"* and *"do not allow
    later financial activity to silently change an already issued
    report"*.

    The first is free in this design — the ledger is append-only in
    effect, a correction is a reversal rather than an edit, and
    `position_statement(as_of=…)` for a past date is reproducible by
    construction. The second is **not**, and that is the part worth
    building for: a reversal is posted at the *original* entry date, so
    correcting a March mistake in July genuinely changes what a March
    statement says. That is correct bookkeeping and it is also exactly
    what §9 forbids doing silently.

    So a saved statement holds `figures` — the totals as they stood when
    somebody issued it. Re-running the same parameters gives today's
    answer; the two are compared, and a client can say *this differs from
    the copy you saved on the 3rd of July*. Nothing is hidden and nothing
    is frozen: both numbers are available and the difference is the
    finding.

    ## `figures` is JSON, which is a deliberate exception

    The audit trail has no free-text column on purpose — *"a `details`
    field is where somebody eventually puts an amount"* — and this is the
    opposite case rather than a weakening of it. The amounts **are** the
    record here: this table exists to hold what a statement said, and a
    column per figure would be a schema that changes every time a
    statement grows a line. It holds no data the ledger does not already
    hold, so it leaks nothing a purge would miss.
    """
    conn.execute(
        """CREATE TABLE IF NOT EXISTS saved_statements (
               id            INTEGER PRIMARY KEY AUTOINCREMENT,
               user_id       INTEGER NOT NULL DEFAULT 0,
               kind          TEXT    NOT NULL,
               title         TEXT    NOT NULL DEFAULT '',
               period_kind   TEXT    NOT NULL DEFAULT '',
               period_start  TEXT    NOT NULL DEFAULT '',
               period_end    TEXT    NOT NULL DEFAULT '',
               as_of         TEXT    NOT NULL DEFAULT '',
               currency      TEXT    NOT NULL DEFAULT '',
               figures       TEXT    NOT NULL DEFAULT '',
               generated_at  TEXT    NOT NULL DEFAULT '',
               created_at    TEXT    NOT NULL DEFAULT ''
           )"""
    )
    # The read is "this owner's statements, newest first", which is this
    # index exactly.
    conn.execute(
        """CREATE INDEX IF NOT EXISTS idx_saved_statements_owner
               ON saved_statements (user_id, generated_at)"""
    )


MIGRATIONS = {
    2: _to_v2,
    3: _to_v3,
    4: _to_v4,
    5: _to_v5,
    6: _to_v6,
    7: _to_v7,
    8: _to_v8,
    9: _to_v9,
    10: _to_v10,
    11: _to_v11,
    12: _to_v12,
    13: _to_v13,
    14: _to_v14,
    15: _to_v15,
    16: _to_v16,
    17: _to_v17,
    18: _to_v18,
    19: _to_v19,
    20: _to_v20,
}


# --- ownership ------------------------------------------------------------


def validated_owner(owner_id: int) -> int:
    """Validate an owner before it reaches a query.

    Rule 5 says ownership is a required argument. This is the other half of
    that: a required argument is only worth having if a meaningless value
    cannot be passed to it. Zero is `UNASSIGNED_OWNER` — the sentinel v9
    wrote into existing rows — and a query scoped to it would return
    precisely the records that belong to nobody, which is the one result
    that must never be mistaken for somebody's ledger.

    Raising rather than returning nothing, because a caller that reached
    here with no owner has a bug a few frames up, and an empty result would
    hide it.
    """
    value = int(owner_id)
    if value == UNASSIGNED_OWNER:
        raise ValueError(
            "owner_id 0 is the unassigned sentinel, not an account; "
            "a query cannot be scoped to it"
        )
    if value < 0:
        raise ValueError(f"owner_id must be a positive account id, got {value}")
    return value


#: Short alias for the call sites in this module. `validated_owner` is the
#: name other modules use.
_owner = validated_owner


def count_unassigned(conn: Connection) -> dict[str, int]:
    """How many rows in each owned table still have no owner.

    What `backfill_ownership --dry-run` reports, and what step 5 must see
    empty before scoping can be switched on: a row left at
    `UNASSIGNED_OWNER` matches no account, so once queries are scoped it
    stops being visible to anybody.
    """
    counts = {}
    for table in OWNED_TABLES:
        row = conn.execute(
            f"SELECT COUNT(*) FROM {table} WHERE user_id = ?", (UNASSIGNED_OWNER,)
        ).fetchone()
        counts[table] = int(row[0])
    return counts


def assign_owner(conn: Connection, owner_id: int) -> dict[str, int]:
    """Attribute every unowned row to [owner_id]. Returns rows changed.

    Idempotent: it only touches rows still at `UNASSIGNED_OWNER`, so running
    it twice changes nothing the second time, and it can never move a record
    that already belongs to somebody.
    """
    if int(owner_id) == UNASSIGNED_OWNER:
        raise ValueError("owner_id 0 means unassigned; it cannot own records")

    changed = {}
    with conn:
        for table in OWNED_TABLES:
            cursor = conn.execute(
                f"UPDATE {table} SET user_id = ? WHERE user_id = ?",
                (int(owner_id), UNASSIGNED_OWNER),
            )
            changed[table] = cursor.rowcount
    return changed


#: The owner a brand-new local ledger belongs to.
#:
#: Only ever used for a ledger with no records in it at all, where there is
#: nothing to misattribute — which is what makes assuming an id safe here
#: and not in v9's default (see `_to_v9`).
LOCAL_OWNER = 1


def owners_present(conn: Connection) -> set[int]:
    """Every account id that owns at least one record here."""
    found: set[int] = set()
    for table in OWNED_TABLES:
        for row in conn.execute(f"SELECT DISTINCT user_id FROM {table}").fetchall():
            found.add(int(row[0]))
    found.discard(UNASSIGNED_OWNER)
    return found


def forget_owner(conn: Connection, *, owner_id: int) -> dict[str, int]:
    """Delete every record in this file belonging to [owner_id].

    The engine half of account deletion. Strategy §7 promises deletion, and
    **Django's cascade cannot reach here**: the finance tables go through
    this module's own migration runner and have no foreign key to
    `accounts_user`, which is the price of two runners over one database
    (Rule 4). Deleting the account row would leave every transaction,
    budget and goal behind, owned by an id that no longer resolves to
    anybody — invisible, undeletable, and still on disk.

    Returns the rows removed per table, which is what the purge reports.

    ## What it covers

    Every table with a `user_id`, every table that reaches one through a
    parent, and — only when this was the file's last owner — the two tables
    that predate ownership. `tests/test_ownership.py` walks the schema and
    fails if a table carrying `user_id` is missing from the result, so a
    table added later cannot quietly survive a purge.

    ## Children first

    `goal_movements` before `savings_goals`, because the subquery that
    finds them reads the parent. The reverse order leaves the movements
    behind with nothing to join to.

    ## One transaction

    A purge that half-happened is the worst outcome available: the account
    is gone from one table and present in another, and nothing says which.
    """
    owner = validated_owner(owner_id)

    removed: dict[str, int] = {}
    with conn:
        for table, (column, parent) in OWNED_THROUGH.items():
            cursor = conn.execute(
                f"DELETE FROM {table} WHERE {column} IN "
                f"(SELECT id FROM {parent} WHERE user_id = ?)",
                (owner,),
            )
            removed[table] = cursor.rowcount

        for table in OWNED_TABLES:
            cursor = conn.execute(
                f"DELETE FROM {table} WHERE user_id = ?", (owner,)
            )
            removed[table] = cursor.rowcount

        # Read inside the transaction, after the deletes: if anybody else
        # owns anything, these tables are not this account's to clear.
        if not owners_present(conn):
            for table in BEFORE_OWNERSHIP:
                cursor = conn.execute(f"DELETE FROM {table}")
                removed[table] = cursor.rowcount

    return removed


def local_owner(conn: Connection) -> int:
    """Whose ledger this is, for the tools that have no sign-in.

    The CLI and the dashboard work on a file, not on a session. They still
    have to name an owner — Rule 5 has no exception for them — so they
    resolve one from the data:

    - **one owner in the file** is the ordinary case, and that is the answer;
    - **no owners at all** means an empty ledger, where the first records
      written cannot misattribute anything, so `LOCAL_OWNER` is used;
    - **more than one owner** has no safe answer. A local tool cannot know
      which person is sitting at the terminal, and picking one would show
      them somebody else's money, so it refuses and says so.

    Cached on the connection after the first call: it costs six queries and
    cannot change under a single command.
    """
    if conn.local_owner_id is not None:
        return conn.local_owner_id

    found = owners_present(conn)
    if len(found) > 1:
        raise MultipleOwners(sorted(found))
    conn.local_owner_id = found.pop() if found else LOCAL_OWNER
    return conn.local_owner_id


class MultipleOwners(Exception):
    """This ledger holds more than one account's records.

    Raised only by `local_owner`. The CLI and the dashboard turn it into a
    sentence; nothing else should ever see it, because every other caller
    knows who is asking.
    """

    def __init__(self, owners: list[int]) -> None:
        self.owners = owners
        super().__init__(
            "this database holds records for more than one account "
            f"({', '.join(str(o) for o in owners)}); "
            "the CLI and the dashboard cannot tell which one is yours"
        )


@contextmanager
def session(path: str | os.PathLike[str] | None = None) -> Iterator[Connection]:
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
    conn: Connection,
    tx: Transaction,
    *,
    owner_id: int,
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

    ## Two fingerprints, for one upgrade

    The content hash folds the owner in since decision D40 (see
    `Transaction.fingerprint`), which is what stops two accounts recording
    the same transaction from colliding on `fingerprint UNIQUE`.

    Rows stored before that keep the hash they were given, so the duplicate
    check looks for **both shapes** — the owner-scoped one and the older
    owner-less one, scoped to this account. Without that, re-importing a
    file imported before the upgrade would insert every row a second time,
    which is the exact failure the currency clause in `fingerprint` was
    written to avoid.

    The extra lookup is an indexed hit on a unique column, and it is skipped
    entirely when the caller supplied its own key.
    """
    stamp = now or utc_now()
    owner = _owner(owner_id)

    if fingerprint is None:
        fingerprint = tx.fingerprint(owner_id=owner)
        before_ownership = tx.fingerprint()
        if get_by_fingerprint(conn, before_ownership, owner_id=owner) is not None:
            return None

    with conn:
        cur = conn.execute(
            """INSERT OR IGNORE INTO transactions
                   (user_id, date, description, amount_cents, account, category,
                    notes, fingerprint, currency, created_at, updated_at,
                    status, schedule_id, merchant, payment_method,
                    financial_account_id, counterpart_kind, counterpart_id,
                    interest_minor)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            (
                owner,
                tx.date.isoformat(),
                tx.description,
                tx.amount_cents,
                tx.account,
                tx.category,
                tx.notes,
                fingerprint,
                tx.currency or currencies.legacy_currency(),
                tx.created_at or stamp,
                tx.updated_at or stamp,
                # Taken from the record rather than defaulted here, because
                # `Transaction` already defaults them to "money that moved,
                # scheduled by nobody" -- so an importer, the CLI and every
                # caller written before Phase B keep writing exactly what
                # they wrote before.
                tx.status,
                tx.schedule_id,
                # Phase G's two. Defaulted to "" by `Transaction`, which is
                # what every caller written before this phase keeps writing --
                # and `payments.UNSTATED` is the name for the value they write.
                tx.merchant,
                tx.payment_method,
                # Phase J's four. `UNPOSTED` and the empty string are what
                # `Transaction` defaults them to, so a CSV import and every
                # caller written before this phase keep writing a row that
                # says plainly: nobody named the account this moved
                # through, so it is not in the books.
                tx.financial_account_id,
                tx.counterpart_kind,
                tx.counterpart_id,
                tx.interest_minor,
            ),
        )
    return cur.lastrowid if cur.rowcount else None


def set_transaction_status(
    conn: Connection,
    tx_id: int,
    status: str,
    *,
    owner_id: int,
    now: str | None = None,
) -> bool:
    """Say whether one transaction is a record of money that moved.

    Release 2 Phase B. Its own statement rather than a field on
    `update_transaction`, for the reason that function gives about the
    fingerprint: an edit is somebody correcting what a record *says*, and
    confirming is somebody asserting that it *happened*. Two different
    acts, two different audit events, and only one of them is allowed to
    reach this column.

    The fingerprint is untouched here too, which is what lets a confirmed
    occurrence still be recognised as already generated.
    """
    stamp = now or utc_now()
    with conn:
        cur = conn.execute(
            """UPDATE transactions SET status = ?, updated_at = ?
                WHERE id = ? AND user_id = ?""",
            (status, stamp, tx_id, _owner(owner_id)),
        )
    return cur.rowcount > 0


def list_schedule_transactions(
    conn: Connection, schedule_id: int, *, owner_id: int
) -> list[Transaction]:
    """What one schedule has written, newest first.

    What a schedule's detail screen shows, and what makes the directive's
    *"identify recurring transactions separately from manually entered
    transactions"* an indexed read rather than a scan.
    """
    rows = conn.execute(
        """SELECT * FROM transactions
            WHERE schedule_id = ? AND user_id = ?
            ORDER BY date DESC, id DESC""",
        (schedule_id, _owner(owner_id)),
    )
    return [Transaction.from_row(row) for row in rows]


def add_transactions(
    conn: Connection, txs: Iterable[Transaction], *, owner_id: int
) -> tuple[int, int]:
    """Bulk insert. Returns (inserted, skipped_as_duplicate)."""
    inserted = skipped = 0
    for tx in txs:
        if add_transaction(conn, tx, owner_id=owner_id) is None:
            skipped += 1
        else:
            inserted += 1
    return inserted, skipped


def list_transactions(
    conn: Connection,
    *,
    owner_id: int,
    start: str | None = None,
    end: str | None = None,
    category: str | None = None,
    account: str | None = None,
    search: str | None = None,
    limit: int | None = None,
) -> list[Transaction]:
    sql = ["SELECT * FROM transactions WHERE user_id = ?"]
    params: list[object] = [_owner(owner_id)]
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


def set_category(conn: Connection, tx_id: int, category: str, *, owner_id: int) -> bool:
    with conn:
        cur = conn.execute(
            "UPDATE transactions SET category = ? WHERE id = ? AND user_id = ?",
            (category, tx_id, _owner(owner_id)),
        )
    return cur.rowcount > 0


def delete_transaction(conn: Connection, tx_id: int, *, owner_id: int) -> bool:
    with conn:
        cur = conn.execute(
            "DELETE FROM transactions WHERE id = ? AND user_id = ?",
            (tx_id, _owner(owner_id)),
        )
    return cur.rowcount > 0


def list_transaction_months(conn: Connection, *, owner_id: int) -> list[str]:
    """Months that have at least one transaction, newest first.

    Lives here rather than in the dashboard that asks for it: an interface
    holding SQL is a second place for a query to drift from the schema, and
    the layering says every statement belongs to this module or to the
    reporting layer above it.
    """
    rows = conn.execute(
        """SELECT DISTINCT substr(date, 1, 7) AS month FROM transactions
            WHERE user_id = ? ORDER BY month DESC""",
        (_owner(owner_id),),
    ).fetchall()
    return [row["month"] for row in rows]


def list_transaction_categories(conn: Connection, *, owner_id: int) -> list[str]:
    """Every category a stored transaction actually uses, alphabetically.

    The categories *in the ledger*, which is not the same list as the
    categories the app offers — a renamed category leaves rows behind, and a
    filter built from this list can still reach them.
    """
    rows = conn.execute(
        """SELECT DISTINCT category FROM transactions
            WHERE user_id = ? ORDER BY category""",
        (_owner(owner_id),),
    ).fetchall()
    return [row["category"] for row in rows]


def get_transaction(conn: Connection, tx_id: int, *, owner_id: int) -> Transaction | None:
    row = conn.execute(
        "SELECT * FROM transactions WHERE id = ? AND user_id = ?",
        (tx_id, _owner(owner_id)),
    ).fetchone()
    return Transaction.from_row(row) if row else None


def get_by_fingerprint(
    conn: Connection, fingerprint: str, *, owner_id: int
) -> Transaction | None:
    """The row with this fingerprint, if any.

    What makes a retried write idempotent rather than a duplicate: the
    insert is ignored, and the caller returns the row that was already
    there instead of reporting a failure the client cannot act on.
    """
    row = conn.execute(
        "SELECT * FROM transactions WHERE fingerprint = ? AND user_id = ?",
        (fingerprint, _owner(owner_id)),
    ).fetchone()
    return Transaction.from_row(row) if row else None


def update_transaction(
    conn: Connection,
    tx_id: int,
    tx: Transaction,
    *,
    owner_id: int,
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
                      category = ?, notes = ?, currency = ?, updated_at = ?,
                      merchant = ?, payment_method = ?,
                      financial_account_id = ?, counterpart_kind = ?,
                      counterpart_id = ?, interest_minor = ?
                WHERE id = ? AND user_id = ?""",
            (
                tx.date.isoformat(),
                tx.description,
                tx.amount_cents,
                tx.account,
                tx.category,
                tx.notes,
                tx.currency or currencies.legacy_currency(),
                now or utc_now(),
                tx.merchant,
                tx.payment_method,
                # Phase J's four, written here for v16's reason: a record
                # built without them would take the account off any row
                # somebody corrected a typo on, and the entries behind it
                # would then belong to a transaction that no longer claims
                # them. Silent, and held by a test.
                tx.financial_account_id,
                tx.counterpart_kind,
                tx.counterpart_id,
                tx.interest_minor,
                tx_id,
                _owner(owner_id),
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
    conn: Connection,
    query: TransactionQuery,
    *,
    owner_id: int,
    limit: int | None = None,
    offset: int = 0,
    order: str = DEFAULT_ORDERING,
) -> list[Transaction]:
    # The owner is added here rather than inside `TransactionQuery`, which
    # stays a description of what the *user* asked for. A filter with an
    # optional owner field would be exactly the defaultable scope Rule 5
    # exists to forbid.
    clause, params = query.where()
    params = [_owner(owner_id), *params]
    order_by = ORDERINGS.get(order, ORDERINGS[DEFAULT_ORDERING])
    sql = f"SELECT * FROM transactions WHERE user_id = ?{clause} ORDER BY {order_by}"

    if limit is not None:
        sql += " LIMIT ? OFFSET ?"
        params = [*params, limit, offset]
    elif offset:
        # SQLite will not take OFFSET without LIMIT; -1 means "no limit".
        sql += " LIMIT -1 OFFSET ?"
        params = [*params, offset]

    return [Transaction.from_row(r) for r in conn.execute(sql, params).fetchall()]


def count_transactions(
    conn: Connection, query: TransactionQuery | None = None, *, owner_id: int
) -> int:
    clause, params = (query or TransactionQuery()).where()
    row = conn.execute(
        f"SELECT COUNT(*) AS n FROM transactions WHERE user_id = ?{clause}",
        [_owner(owner_id), *params],
    ).fetchone()
    return row["n"]


# --- rules ----------------------------------------------------------------


def add_rule(conn: Connection, rule: Rule, *, owner_id: int) -> int | None:
    """Add one rule, unless this account already has it.

    `categorization_rules` since v10, whose uniqueness is
    `(user_id, pattern, category)`. The original `rules` table was unique on
    `(pattern, category)` alone, so a second account adding a rule a first
    account already had was silently ignored — `INSERT OR IGNORE` against a
    constraint that did not know who was asking (decision D40).
    """
    with conn:
        cur = conn.execute(
            """INSERT OR IGNORE INTO categorization_rules
                   (user_id, pattern, category, priority, is_regex, created_at)
               VALUES (?, ?, ?, ?, ?, ?)""",
            (
                _owner(owner_id),
                rule.pattern,
                rule.category,
                rule.priority,
                int(rule.is_regex),
                utc_now(),
            ),
        )
    return cur.lastrowid if cur.rowcount else None


def list_rules(conn: Connection, *, owner_id: int) -> list[Rule]:
    rows = conn.execute(
        """SELECT * FROM categorization_rules WHERE user_id = ?
            ORDER BY priority ASC, id ASC""",
        (_owner(owner_id),),
    ).fetchall()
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


def delete_rule(conn: Connection, rule_id: int, *, owner_id: int) -> bool:
    with conn:
        cur = conn.execute(
            "DELETE FROM categorization_rules WHERE id = ? AND user_id = ?",
            (rule_id, _owner(owner_id)),
        )
    return cur.rowcount > 0


# --- budgets --------------------------------------------------------------
#
# The CLI's three functions keep their signatures and their behaviour: a
# standing limit per category, set, listed and deleted by category name.
# What changed underneath is where they live — `budget_plans`, alongside
# the month-specific and overall budgets the app sets — so that both
# interfaces read and write one set of budgets rather than two.


def set_budget(conn: Connection, budget: Budget, *, owner_id: int) -> None:
    """Set the standing limit for a category. Replaces any existing one."""
    stamp = utc_now()
    owner = _owner(owner_id)
    with conn:
        changed = conn.execute(
            """UPDATE budget_plans SET amount_minor = ?, updated_at = ?
                WHERE user_id = ? AND kind = 'category' AND category = ?
                  AND month IS NULL AND is_active = 1""",
            (budget.monthly_cents, stamp, owner, budget.category),
        ).rowcount

        if not changed:
            conn.execute(
                """INSERT INTO budget_plans
                       (user_id, kind, category, amount_minor, currency, period,
                        month, created_at, updated_at)
                   VALUES (?, 'category', ?, ?, ?, 'monthly', NULL, ?, ?)""",
                (
                    owner,
                    budget.category,
                    budget.monthly_cents,
                    currencies.legacy_currency(),
                    stamp,
                    stamp,
                ),
            )


def list_budgets(conn: Connection, *, owner_id: int) -> list[Budget]:
    """The standing category limits, as the CLI has always listed them."""
    rows = conn.execute(
        """SELECT category, amount_minor FROM budget_plans
            WHERE user_id = ? AND kind = 'category' AND month IS NULL
              AND is_active = 1
            ORDER BY category""",
        (_owner(owner_id),),
    ).fetchall()
    return [
        Budget(category=r["category"], monthly_cents=r["amount_minor"]) for r in rows
    ]


def delete_budget(conn: Connection, category: str, *, owner_id: int) -> bool:
    with conn:
        cur = conn.execute(
            """DELETE FROM budget_plans
                WHERE user_id = ? AND kind = 'category' AND category = ?
                  AND month IS NULL""",
            (_owner(owner_id), category),
        )
    return cur.rowcount > 0


def count_budgets_for_month(
    conn: Connection, *, year: int, month: int, owner_id: int
) -> int:
    """How many budgets apply to one month, without measuring any of them.

    The Finance hub shows *"6 budgets this month"* and nothing else about
    them. It used to get that by reading `budgets/summary/`, which builds
    the whole board — every budget measured against the month's spending,
    sorted by how much attention it needs — to render one integer. The
    board is the right answer to a different question.

    This counts rows: the month's own plans plus the standing ones, which
    is what "applies to this month" means (a standing budget has
    `month IS NULL` and applies to every month). No transaction is read,
    so the cost does not grow with the size of the ledger.
    """
    stamp = f"{int(year):04d}-{int(month):02d}"
    row = conn.execute(
        """SELECT COUNT(*) AS n FROM budget_plans
            WHERE user_id = ? AND is_active = 1
              AND (month = ? OR month IS NULL)""",
        (_owner(owner_id), stamp),
    ).fetchone()
    return int(row["n"])


def count_active_goals(conn: Connection, *, owner_id: int) -> int:
    """How many goals are still being saved toward.

    *Active* is derived rather than stored — a goal is finished when what
    it holds reaches its target, and what it holds is contributions less
    withdrawals (`savings.py`). So this cannot be a `COUNT(*)` over one
    table, but it is still one grouped pass rather than the full board,
    which measures every goal, sorts them and formats their progress.

    A goal with no movements contributes nothing and is active, which is
    why the join is a LEFT one and the sum is coalesced.
    """
    row = conn.execute(
        """SELECT COUNT(*) AS n FROM (
                SELECT g.id
                  FROM savings_goals g
                  LEFT JOIN goal_movements m ON m.goal_id = g.id
                 WHERE g.user_id = ?
                 GROUP BY g.id, g.target_minor
                HAVING COALESCE(SUM(
                           CASE WHEN m.kind = 'withdrawal'
                                THEN -m.amount_minor ELSE m.amount_minor END
                       ), 0) < g.target_minor
           )""",
        (_owner(owner_id),),
    ).fetchone()
    return int(row["n"])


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
    conn: Connection,
    *,
    owner_id: int,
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
    sql = ["SELECT * FROM budget_plans WHERE user_id = ?"]
    params: list[object] = [_owner(owner_id)]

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


def get_budget_plan(
    conn: Connection, plan_id: int, *, owner_id: int
) -> plans.BudgetPlan | None:
    row = conn.execute(
        "SELECT * FROM budget_plans WHERE id = ? AND user_id = ?",
        (plan_id, _owner(owner_id)),
    ).fetchone()
    return _plan_from(row) if row else None


def find_budget_plan(
    conn: Connection,
    *,
    owner_id: int,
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
            WHERE user_id = ? AND kind = ?
              AND COALESCE(category, '') = COALESCE(?, '')
              AND COALESCE(month, '') = COALESCE(?, '') AND currency = ?
              AND is_active = 1""",
        (_owner(owner_id), kind, category, month, currency),
    ).fetchone()
    return _plan_from(row) if row else None


def add_budget_plan(
    conn: Connection,
    *,
    owner_id: int,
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
                   (user_id, kind, category, amount_minor, currency, period,
                    month, note, is_active, created_at, updated_at)
               VALUES (?, ?, ?, ?, ?, 'monthly', ?, ?, 1, ?, ?)""",
            (
                _owner(owner_id),
                kind,
                category,
                amount,
                currency,
                month,
                note,
                stamp,
                stamp,
            ),
        )
    return cur.lastrowid


def update_budget_plan(
    conn: Connection,
    plan_id: int,
    *,
    owner_id: int,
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
                WHERE id = ? AND user_id = ?""",
            (
                kind,
                category,
                amount,
                currency,
                month,
                note,
                now or utc_now(),
                plan_id,
                _owner(owner_id),
            ),
        )
    return cur.rowcount > 0


def delete_budget_plan(conn: Connection, plan_id: int, *, owner_id: int) -> bool:
    with conn:
        cur = conn.execute(
            "DELETE FROM budget_plans WHERE id = ? AND user_id = ?",
            (plan_id, _owner(owner_id)),
        )
    return cur.rowcount > 0


def budget_months(conn: Connection, *, owner_id: int) -> list[str]:
    """Months that have a budget written for them, newest first.

    Standing budgets are not in this list: they apply to every month, so
    naming them would mean naming all of them.
    """
    rows = conn.execute(
        """SELECT DISTINCT month FROM budget_plans
            WHERE user_id = ? AND month IS NOT NULL AND is_active = 1
            ORDER BY month DESC""",
        (_owner(owner_id),),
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
    conn: Connection, *, owner_id: int, currency: str | None = None
) -> list[goals.SavingsGoal]:
    """Every goal, oldest first. Their order on screen is settled later,
    by how far along each one is."""
    sql = "SELECT * FROM savings_goals WHERE user_id = ?"
    params: list[object] = [_owner(owner_id)]
    if currency:
        sql += " AND currency = ?"
        params.append(currency)
    sql += " ORDER BY id"

    return [_goal_from(row) for row in conn.execute(sql, params).fetchall()]


def get_savings_goal(
    conn: Connection, goal_id: int, *, owner_id: int
) -> goals.SavingsGoal | None:
    row = conn.execute(
        "SELECT * FROM savings_goals WHERE id = ? AND user_id = ?",
        (goal_id, _owner(owner_id)),
    ).fetchone()
    return _goal_from(row) if row else None


def find_savings_goal_named(
    conn: Connection, name: str, *, owner_id: int, excluding: int | None = None
) -> goals.SavingsGoal | None:
    """A goal already called this, if there is one.

    Compared case-insensitively: "School fees" and "school fees" are the
    same goal to the person who typed them, and two cards with the same
    name is a list nobody can read.
    """
    sql = """SELECT * FROM savings_goals
               WHERE user_id = ? AND LOWER(name) = LOWER(?)"""
    params: list[object] = [_owner(owner_id), name]
    if excluding is not None:
        sql += " AND id <> ?"
        params.append(excluding)

    row = conn.execute(sql, params).fetchone()
    return _goal_from(row) if row else None


def add_savings_goal(
    conn: Connection,
    *,
    owner_id: int,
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
                   (user_id, name, target_minor, currency, icon, description,
                    target_date, created_at, updated_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            (
                _owner(owner_id),
                name,
                target,
                currency,
                icon,
                description,
                target_date,
                stamp,
                stamp,
            ),
        )
    return cur.lastrowid


def update_savings_goal(
    conn: Connection,
    goal_id: int,
    *,
    owner_id: int,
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
                WHERE id = ? AND user_id = ?""",
            (
                name,
                target,
                currency,
                icon,
                description,
                target_date,
                now or utc_now(),
                goal_id,
                _owner(owner_id),
            ),
        )
    return cur.rowcount > 0


def delete_savings_goal(conn: Connection, goal_id: int, *, owner_id: int) -> bool:
    """Remove a goal and, by cascade, its movements."""
    with conn:
        cur = conn.execute(
            "DELETE FROM savings_goals WHERE id = ? AND user_id = ?",
            (goal_id, _owner(owner_id)),
        )
    return cur.rowcount > 0


def list_goal_movements(
    conn: Connection,
    goal_id: int | None = None,
    *,
    owner_id: int,
    kind: str | None = None,
    limit: int | None = None,
    offset: int = 0,
) -> list[goals.GoalMovement]:
    """Movements, newest first.

    Ties on the same day are broken by the order they were recorded in,
    newest on top, so a correction sits above what it corrects.

    A movement carries no owner of its own: it is reached through the goal
    it belongs to, which is where the join comes from. One place to get
    ownership wrong instead of two.
    """
    sql = [
        """SELECT m.* FROM goal_movements m
             JOIN savings_goals g ON g.id = m.goal_id
            WHERE g.user_id = ?"""
    ]
    params: list[object] = [_owner(owner_id)]

    if goal_id is not None:
        sql.append("AND m.goal_id = ?")
        params.append(goal_id)
    if kind:
        sql.append("AND m.kind = ?")
        params.append(kind)

    sql.append("ORDER BY m.date DESC, m.created_at DESC, m.id DESC")

    if limit is not None:
        sql.append("LIMIT ? OFFSET ?")
        params.extend([limit, offset])

    return [_movement_from(row) for row in conn.execute(" ".join(sql), params).fetchall()]


def count_goal_movements(
    conn: Connection, goal_id: int, *, owner_id: int, kind: str | None = None
) -> int:
    sql = """SELECT COUNT(*) FROM goal_movements m
               JOIN savings_goals g ON g.id = m.goal_id
              WHERE g.user_id = ? AND m.goal_id = ?"""
    params: list[object] = [_owner(owner_id), goal_id]
    if kind:
        sql += " AND m.kind = ?"
        params.append(kind)
    return conn.execute(sql, params).fetchone()[0]


def goal_balance(conn: Connection, goal_id: int, *, owner_id: int) -> int:
    """What the goal holds, floored at zero."""
    row = conn.execute(
        """SELECT COALESCE(SUM(CASE WHEN m.kind = ? THEN m.amount_minor
                                    ELSE -m.amount_minor END), 0)
             FROM goal_movements m
             JOIN savings_goals g ON g.id = m.goal_id
            WHERE g.user_id = ? AND m.goal_id = ?""",
        (goals.CONTRIBUTION, _owner(owner_id), goal_id),
    ).fetchone()
    return max(0, row[0])


def add_goal_movement(
    conn: Connection,
    *,
    owner_id: int,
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

    conn.begin_immediate()
    try:
        # `FOR UPDATE` on PostgreSQL, nothing on SQLite — the two ways of
        # saying "no other writer reads this goal's balance until I am
        # finished". Without it the check below and the insert after it are
        # a race on PostgreSQL: two withdrawals could both read the same
        # balance and both pass.
        # Scoped to the owner, which is what makes this the ownership
        # check for the whole write: a goal belonging to somebody else is
        # indistinguishable from one that does not exist, so the refusal
        # the caller sees is "no such goal" and never "not yours".
        exists = conn.execute(
            "SELECT 1 FROM savings_goals WHERE id = ? AND user_id = ?"
            + conn.dialect.for_update(),
            (goal_id, _owner(owner_id)),
        ).fetchone()
        if exists is None:
            raise goals.InvalidGoal("goal", "goal.missing")

        if kind == goals.WITHDRAWAL:
            # No join needed: the goal above is already known to be this
            # owner's, so its movements are too.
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
        conn.commit()
    except BaseException:
        conn.rollback()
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
    conn: Connection, *, owner_id: int, limit: int | None = None
) -> list[dict]:
    """Conversations, most recently used first.

    Empty ones are left out: a thread nobody asked anything in is not a
    conversation, and a history list full of them is a list of nothing.
    """
    sql = """SELECT c.*, COUNT(m.id) AS message_count
               FROM conversations c
               JOIN conversation_messages m ON m.conversation_id = c.id
              WHERE c.user_id = ?
              GROUP BY c.id
              ORDER BY c.updated_at DESC, c.id DESC"""
    params: list[object] = [_owner(owner_id)]
    if limit is not None:
        sql += " LIMIT ?"
        params.append(limit)

    return [_conversation_from(row) for row in conn.execute(sql, params).fetchall()]


def get_conversation(
    conn: Connection, conversation_id: int, *, owner_id: int
) -> dict | None:
    row = conn.execute(
        """SELECT c.*, (SELECT COUNT(*) FROM conversation_messages m
                         WHERE m.conversation_id = c.id) AS message_count
             FROM conversations c WHERE c.id = ? AND c.user_id = ?""",
        (conversation_id, _owner(owner_id)),
    ).fetchone()
    return _conversation_from(row) if row else None


def add_conversation(
    conn: Connection, *, owner_id: int, title: str, now: str | None = None
) -> int:
    stamp = now or utc_now()
    with conn:
        cur = conn.execute(
            """INSERT INTO conversations (user_id, title, created_at, updated_at)
               VALUES (?, ?, ?, ?)""",
            (_owner(owner_id), title, stamp, stamp),
        )
    return cur.lastrowid


def touch_conversation(
    conn: Connection, conversation_id: int, *, owner_id: int, now: str | None = None
) -> None:
    """Moves a conversation to the top of the history."""
    with conn:
        conn.execute(
            "UPDATE conversations SET updated_at = ? WHERE id = ? AND user_id = ?",
            (now or utc_now(), conversation_id, _owner(owner_id)),
        )


def delete_conversation(
    conn: Connection, conversation_id: int, *, owner_id: int
) -> bool:
    """Removes a conversation and, by cascade, its messages."""
    with conn:
        cur = conn.execute(
            "DELETE FROM conversations WHERE id = ? AND user_id = ?",
            (conversation_id, _owner(owner_id)),
        )
    return cur.rowcount > 0


def list_messages(
    conn: Connection, conversation_id: int, *, owner_id: int, limit: int | None = None
) -> list[dict]:
    """A conversation's messages, oldest first — reading order.

    A message carries no owner: it is reached through its conversation,
    which is what the join is for.
    """
    sql = """SELECT m.* FROM conversation_messages m
               JOIN conversations c ON c.id = m.conversation_id
              WHERE c.user_id = ? AND m.conversation_id = ?
              ORDER BY m.id"""
    params: list[object] = [_owner(owner_id), conversation_id]
    if limit is not None:
        sql += " LIMIT ?"
        params.append(limit)

    return [_message_from(row) for row in conn.execute(sql, params).fetchall()]


def add_message(
    conn: Connection,
    *,
    owner_id: int,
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
    # The conversation is checked before anything is written to it: a
    # message appended to somebody else's thread would be both a leak and
    # a corruption, and it is cheaper to refuse than to detect.
    if get_conversation(conn, conversation_id, owner_id=owner_id) is None:
        raise ValueError(f"no conversation {conversation_id} for this account")
    with conn:
        cur = conn.execute(
            """INSERT INTO conversation_messages
                   (conversation_id, role, content, intent, created_at)
               VALUES (?, ?, ?, ?, ?)""",
            (conversation_id, role, content, intent, stamp),
        )
    return cur.lastrowid


def count_messages_since(
    conn: Connection, *, owner_id: int, role: str, since: str
) -> int:
    """How many messages of [role] were recorded since [since].

    What the daily allowance is counted from. Counting stored questions
    rather than keeping a separate tally means the figure cannot drift
    from what actually happened.
    """
    row = conn.execute(
        """SELECT COUNT(*) FROM conversation_messages m
             JOIN conversations c ON c.id = m.conversation_id
            WHERE c.user_id = ? AND m.role = ? AND m.created_at >= ?""",
        (_owner(owner_id), role, since),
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
    conn: Connection,
    *,
    owner_id: int,
    unread_only: bool = False,
    limit: int | None = None,
    offset: int = 0,
) -> list[dict]:
    """Notices, newest first."""
    sql = ["SELECT * FROM notifications WHERE user_id = ? AND dismissed = 0"]
    params: list[object] = [_owner(owner_id)]

    if unread_only:
        sql.append("AND is_read = 0")

    sql.append("ORDER BY created_at DESC, id DESC")

    if limit is not None:
        sql.append("LIMIT ? OFFSET ?")
        params.extend([limit, offset])

    return [_notice_from(row) for row in conn.execute(" ".join(sql), params).fetchall()]


def get_notification(
    conn: Connection, notice_id: int, *, owner_id: int
) -> dict | None:
    row = conn.execute(
        """SELECT * FROM notifications
            WHERE id = ? AND user_id = ? AND dismissed = 0""",
        (notice_id, _owner(owner_id)),
    ).fetchone()
    return _notice_from(row) if row else None


def count_notifications(
    conn: Connection, *, owner_id: int, unread_only: bool = False
) -> int:
    sql = "SELECT COUNT(*) FROM notifications WHERE user_id = ? AND dismissed = 0"
    if unread_only:
        sql += " AND is_read = 0"
    return conn.execute(sql, (_owner(owner_id),)).fetchone()[0]


def add_notification(
    conn: Connection,
    *,
    owner_id: int,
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
                   (user_id, key, kind, title, body, quiet_title, quiet_body,
                    target, target_id, template, params, is_read, created_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)""",
            (
                _owner(owner_id),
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
    conn: Connection, notice_id: int, *, owner_id: int, is_read: bool = True
) -> bool:
    with conn:
        cur = conn.execute(
            """UPDATE notifications SET is_read = ?
                WHERE id = ? AND user_id = ? AND dismissed = 0""",
            (1 if is_read else 0, notice_id, _owner(owner_id)),
        )
    return cur.rowcount > 0


def mark_all_notifications_read(conn: Connection, *, owner_id: int) -> int:
    with conn:
        cur = conn.execute(
            """UPDATE notifications SET is_read = 1
                WHERE user_id = ? AND is_read = 0 AND dismissed = 0""",
            (_owner(owner_id),),
        )
    return cur.rowcount


def delete_notification(conn: Connection, notice_id: int, *, owner_id: int) -> bool:
    """Dismiss one notice.

    The row stays, carrying the key that stops the same notice being
    written again. Deleting it outright would hand the user back the
    very thing they dismissed on the next sync, which is the kind of
    notification spam this whole design exists to prevent.
    """
    with conn:
        cur = conn.execute(
            """UPDATE notifications SET dismissed = 1
                WHERE id = ? AND user_id = ? AND dismissed = 0""",
            (notice_id, _owner(owner_id)),
        )
    return cur.rowcount > 0


def clear_notifications(conn: Connection, *, owner_id: int) -> int:
    """Dismiss the whole inbox. Same reasoning as one."""
    with conn:
        cur = conn.execute(
            """UPDATE notifications SET dismissed = 1
                WHERE user_id = ? AND dismissed = 0""",
            (_owner(owner_id),),
        )
    return cur.rowcount


# --- notification preferences --------------------------------------------
#
# One row, because this is a single-user product. Stored on the server so
# the choice follows the account to a second device; the scheduling of a
# device alarm stays on the device that fires it.


def read_preferences(conn: Connection, *, owner_id: int) -> dict | None:
    """One account's notification preferences, or None if never set.

    `notification_settings` since v10, keyed by account. The original
    `notification_prefs` held exactly one row — its primary key was
    `CHECK (id = 1)` — so every account read and wrote the same settings,
    and the first person to turn something off turned it off for everybody
    (decision D40).
    """
    row = conn.execute(
        "SELECT * FROM notification_settings WHERE user_id = ?",
        (_owner(owner_id),),
    ).fetchone()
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
                # v11.
                "document_expiry",
                "note_reminders",
                # v14.
                "recurring_generated",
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
    conn: Connection,
    *,
    owner_id: int,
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
            """INSERT INTO notification_settings
                   (user_id, budget_alerts, savings_milestones,
                    savings_reminders, transaction_reminders, monthly_summary,
                    document_expiry, note_reminders, recurring_generated,
                    quiet_content, reminder_minute, reminder_days, enabled,
                    updated_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
               ON CONFLICT(user_id) DO UPDATE SET
                   budget_alerts = excluded.budget_alerts,
                   savings_milestones = excluded.savings_milestones,
                   savings_reminders = excluded.savings_reminders,
                   transaction_reminders = excluded.transaction_reminders,
                   monthly_summary = excluded.monthly_summary,
                   document_expiry = excluded.document_expiry,
                   note_reminders = excluded.note_reminders,
                   recurring_generated = excluded.recurring_generated,
                   quiet_content = excluded.quiet_content,
                   reminder_minute = excluded.reminder_minute,
                   reminder_days = excluded.reminder_days,
                   enabled = excluded.enabled,
                   updated_at = excluded.updated_at""",
            (
                _owner(owner_id),
                int(channels.get("budget_alerts", False)),
                int(channels.get("savings_milestones", False)),
                int(channels.get("savings_reminders", False)),
                int(channels.get("transaction_reminders", False)),
                int(channels.get("monthly_summary", False)),
                # v11. Defaulted to **True** where the five above default
                # to False: a caller that does not mention these two is
                # not asking for them to be switched off, and the schema's
                # own default says on.
                int(channels.get("document_expiry", True)),
                int(channels.get("note_reminders", True)),
                # v14, defaulted True for the same reason: a caller that
                # does not mention it is not asking for silence about
                # transactions the product wrote into their ledger.
                int(channels.get("recurring_generated", True)),
                int(quiet_content),
                reminder_minute,
                ",".join(str(day) for day in reminder_days),
                int(enabled),
                stamp,
            ),
        )


# --- recurring schedules --------------------------------------------------
#
# Release 2 Phase A. The rules are in `recurrence.py`, which imports no
# database and no framework; this is the part that reads and writes rows.
# A date is stored as ISO text and handed back as a `date`, the way
# `models.Transaction` does it -- `recurrence` is date arithmetic from end
# to end, and a module that parsed a string on every step would be paying
# for the storage layer's convenience.


def _schedule_from(row) -> repeats.Schedule:
    return repeats.Schedule(
        id=row["id"],
        kind=row["kind"],
        name=row["name"],
        category=row["category"],
        amount_minor=row["amount_minor"],
        currency=row["currency"],
        frequency=row["frequency"],
        interval_days=row["interval_days"],
        day_of_month=row["day_of_month"],
        day_of_week=row["day_of_week"],
        month_of_year=row["month_of_year"],
        start_date=_as_date(row["start_date"]),
        end_date=_as_optional_date(row["end_date"]),
        status=row["status"],
        autoconfirm=bool(row["autoconfirm"]),
        last_generated_date=_as_optional_date(row["last_generated_date"]),
        note=row["note"],
        created_at=row["created_at"],
        updated_at=row["updated_at"],
    )


def _as_date(value) -> Date:
    return value if isinstance(value, Date) else Date.fromisoformat(str(value))


def _as_optional_date(value) -> Date | None:
    """A stored date, or None.

    Both engines are handled: SQLite returns the TEXT it was given and
    psycopg returns a `date` for a DATE column, so a reader that assumed
    either one would work on one engine and raise on the other. The empty
    string is treated as absent because that is what an older writer could
    have left in a nullable TEXT column.
    """
    if value is None or value == "":
        return None
    return _as_date(value)


def add_recurring_schedule(
    conn: Connection,
    schedule: repeats.Schedule,
    *,
    owner_id: int,
    now: str | None = None,
) -> int:
    stamp = now or utc_now()
    with conn:
        cur = conn.execute(
            """INSERT INTO recurring_schedules
                   (user_id, kind, name, category, amount_minor, currency,
                    frequency, interval_days, day_of_month, day_of_week,
                    month_of_year, start_date, end_date, status, autoconfirm,
                    last_generated_date, note, created_at, updated_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            (
                _owner(owner_id),
                schedule.kind,
                schedule.name,
                schedule.category,
                schedule.amount_minor,
                schedule.currency,
                schedule.frequency,
                schedule.interval_days,
                schedule.day_of_month,
                schedule.day_of_week,
                schedule.month_of_year,
                schedule.start_date.isoformat(),
                schedule.end_date.isoformat() if schedule.end_date else None,
                schedule.status,
                int(schedule.autoconfirm),
                schedule.last_generated_date.isoformat()
                if schedule.last_generated_date
                else None,
                schedule.note,
                stamp,
                stamp,
            ),
        )
    return cur.lastrowid


def get_recurring_schedule(
    conn: Connection, schedule_id: int, *, owner_id: int
) -> repeats.Schedule | None:
    row = conn.execute(
        "SELECT * FROM recurring_schedules WHERE id = ? AND user_id = ?",
        (schedule_id, _owner(owner_id)),
    ).fetchone()
    return _schedule_from(row) if row else None


def list_recurring_schedules(
    conn: Connection, *, owner_id: int, status: str | None = None
) -> list[repeats.Schedule]:
    """Every schedule this account has, newest name order.

    Ordered by name rather than by next occurrence, because the next
    occurrence is computed and not stored (`recurrence.next_after`) and a
    column that held it would be stale the moment the clock moved. The
    screen's ordering is `services`' business -- Rule 1 -- and this is the
    stable order underneath it.
    """
    sql = "SELECT * FROM recurring_schedules WHERE user_id = ?"
    args: list[object] = [_owner(owner_id)]
    if status is not None:
        sql += " AND status = ?"
        args.append(status)
    sql += " ORDER BY name, id"

    return [_schedule_from(row) for row in conn.execute(sql, tuple(args))]


def update_recurring_schedule(
    conn: Connection,
    schedule_id: int,
    schedule: repeats.Schedule,
    *,
    owner_id: int,
    now: str | None = None,
) -> bool:
    """Replace the mutable fields of one schedule. False if it is gone.

    `created_at` and the cursor are not touched: a cursor moves only
    through `carry_recurring_schedule`, which is monotonic, and letting an
    edit set it would make "I corrected the amount" able to re-generate
    three months of transactions.
    """
    stamp = now or utc_now()
    with conn:
        cur = conn.execute(
            """UPDATE recurring_schedules
                  SET kind = ?, name = ?, category = ?, amount_minor = ?,
                      currency = ?, frequency = ?, interval_days = ?,
                      day_of_month = ?, day_of_week = ?, month_of_year = ?,
                      start_date = ?, end_date = ?, status = ?,
                      autoconfirm = ?, note = ?, updated_at = ?
                WHERE id = ? AND user_id = ?""",
            (
                schedule.kind,
                schedule.name,
                schedule.category,
                schedule.amount_minor,
                schedule.currency,
                schedule.frequency,
                schedule.interval_days,
                schedule.day_of_month,
                schedule.day_of_week,
                schedule.month_of_year,
                schedule.start_date.isoformat(),
                schedule.end_date.isoformat() if schedule.end_date else None,
                schedule.status,
                int(schedule.autoconfirm),
                schedule.note,
                stamp,
                schedule_id,
                _owner(owner_id),
            ),
        )
    return cur.rowcount > 0


def carry_recurring_schedule(
    conn: Connection,
    schedule_id: int,
    *,
    carried: Date,
    owner_id: int,
    now: str | None = None,
) -> bool:
    """Move one schedule's cursor forward. False if it did not move.

    **Conditional on the new value being later**, which is the same shape
    as `jobs.queue.claim` and `touch`: the condition is in the `WHERE`
    clause rather than in a read followed by a write, so two generators
    running at once cannot leave the cursor behind where one of them found
    it. A cursor that went backwards would re-offer occurrences that have
    already been carried, and the only thing standing between that and a
    duplicate transaction is the occurrence key -- which is a guard, not a
    plan.

    Returning False is therefore ordinary rather than an error: it means
    somebody else already carried this schedule at least that far.
    """
    stamp = now or utc_now()
    with conn:
        cur = conn.execute(
            """UPDATE recurring_schedules
                  SET last_generated_date = ?, updated_at = ?
                WHERE id = ? AND user_id = ?
                  AND (last_generated_date IS NULL OR last_generated_date < ?)""",
            (
                carried.isoformat(),
                stamp,
                schedule_id,
                _owner(owner_id),
                carried.isoformat(),
            ),
        )
    return cur.rowcount > 0


# --- an account's own categories -----------------------------------------
#
# Release 2 Phase E2. The reads are ordinary; the one with a decision in it
# is `category_holders`, which answers "what would deleting this orphan?"
# by walking `CATEGORY_HOLDERS` rather than by naming tables at the call
# site. A table added to that registry is counted the day it is added.


def _custom_from(row: Mapping[str, object]) -> categories.Category:
    """One row as the rest of the engine sees a category.

    The id is **derived** from the slug rather than stored a second time.
    Two columns that must agree are two columns that can disagree, and the
    one that can be recomputed is the one not to keep.
    """
    return categories.Category(
        id=f"{categories.CUSTOM_PREFIX}{row['slug']}",
        label=str(row["label"]),
        kind=str(row["kind"]),
        group=categories.CUSTOM_GROUP,
    )


def add_custom_category(
    conn: Connection,
    *,
    owner_id: int,
    kind: str,
    slug: str,
    label: str,
    now: str | None = None,
) -> int:
    with conn:
        cur = conn.execute(
            """INSERT INTO custom_categories
                   (user_id, kind, slug, label, created_at)
               VALUES (?, ?, ?, ?, ?)""",
            (_owner(owner_id), kind, slug, label, now or utc_now()),
        )
    return cur.lastrowid


def list_custom_categories(
    conn: Connection, *, owner_id: int, kind: str | None = None
) -> list[categories.Category]:
    """This account's own categories, in the order they were made.

    Creation order, not alphabetical: the first one somebody makes is the
    one they make because they needed it, and a list that reshuffles when
    a new one is added is a list people stop recognising.
    """
    sql = "SELECT * FROM custom_categories WHERE user_id = ?"
    args: list[object] = [_owner(owner_id)]
    if kind is not None:
        sql += " AND kind = ?"
        args.append(kind)
    sql += " ORDER BY id"

    return [_custom_from(row) for row in conn.execute(sql, tuple(args))]


def list_custom_category_rows(
    conn: Connection, *, owner_id: int
) -> list[tuple[int, categories.Category]]:
    """Every one of this account's own, with its row id.

    The pair exists for exactly one caller: the endpoint that offers a
    delete, which has to address a row. Everything else in the product
    takes the `Category` alone and deliberately cannot tell a stored one
    from a shipped one — which is what makes a custom category work
    everywhere a system one does.
    """
    return [
        (int(row["id"]), _custom_from(row))
        for row in conn.execute(
            "SELECT * FROM custom_categories WHERE user_id = ? ORDER BY id",
            (_owner(owner_id),),
        )
    ]


def get_custom_category(
    conn: Connection, category_pk: int, *, owner_id: int
) -> categories.Category | None:
    row = conn.execute(
        "SELECT * FROM custom_categories WHERE id = ? AND user_id = ?",
        (category_pk, _owner(owner_id)),
    ).fetchone()
    return _custom_from(row) if row else None


def find_custom_category(
    conn: Connection, *, owner_id: int, kind: str, slug: str
) -> int | None:
    """The row id of this account's category with that slug, if it has one."""
    row = conn.execute(
        """SELECT id FROM custom_categories
               WHERE user_id = ? AND kind = ? AND slug = ?""",
        (_owner(owner_id), kind, slug),
    ).fetchone()
    return int(row["id"]) if row else None


def delete_custom_category(
    conn: Connection, category_pk: int, *, owner_id: int
) -> bool:
    with conn:
        cur = conn.execute(
            "DELETE FROM custom_categories WHERE id = ? AND user_id = ?",
            (category_pk, _owner(owner_id)),
        )
    return cur.rowcount > 0


def category_holders(
    conn: Connection, category_id: str, *, owner_id: int
) -> dict[str, int]:
    """How many of this account's rows point at [category_id], per table.

    Only tables that are non-zero, so an empty answer means *nothing holds
    it* and the caller can delete without asking anybody anything.

    Walks `CATEGORY_HOLDERS`, which is what makes this correct rather than
    merely currently-correct: the registry is held to the schema by a
    test, so a table that starts carrying a category is counted here
    without anybody remembering to come back.
    """
    held: dict[str, int] = {}
    for table, column in CATEGORY_HOLDERS:
        row = conn.execute(
            f"SELECT COUNT(*) AS n FROM {table} "  # noqa: S608 — registry, not input
            f"WHERE user_id = ? AND {column} = ?",
            (_owner(owner_id), category_id),
        ).fetchone()
        count = int(row["n"]) if row else 0
        if count:
            held[table] = count
    return held


def refile_category(
    conn: Connection, *, owner_id: int, was: str, now_is: str
) -> dict[str, int]:
    """Move every row pointing at [was] to [now_is]. Returns what moved.

    One transaction over every table in the registry, because a re-file
    that half happened is worse than one that did not: the user asked for
    a category to stop existing, and a partial answer leaves rows pointing
    at something that is about to be deleted.

    It deliberately does **not** delete the category afterwards. The
    caller does that, in the same request, after this returns — keeping
    the two separable is what lets a re-file be offered on its own, and
    keeps this function honest about what it is for.
    """
    moved: dict[str, int] = {}
    with conn:
        for table, column in CATEGORY_HOLDERS:
            cur = conn.execute(
                f"UPDATE {table} SET {column} = ? "  # noqa: S608 — registry
                f"WHERE user_id = ? AND {column} = ?",
                (now_is, _owner(owner_id), was),
            )
            if cur.rowcount:
                moved[table] = cur.rowcount
    return moved


# --- a financial position: the ledger underneath --------------------------
#
# Release 2 Phase I. Every balance in this product's position is a sum of
# `journal_lines`, and these are the only statements that read or write
# them. Nothing above this module adds a debit to a credit.


def _ledger_from(row: Mapping[str, object]) -> dict:
    return {
        "id": int(row["id"]),
        "name": str(row["name"]),
        "classification": str(row["classification"]),
        "currency": str(row["currency"]),
        "system_key": str(row["system_key"]),
        "is_active": bool(row["is_active"]),
    }


def add_ledger_account(
    conn: Connection,
    *,
    name: str,
    classification: str,
    currency: str,
    system_key: str = "",
    owner_id: int,
    now: str | None = None,
) -> int:
    """One account in the chart. Returns its id."""
    with conn:
        cur = conn.execute(
            """INSERT INTO ledger_accounts
                   (user_id, name, classification, currency, system_key,
                    is_active, created_at)
               VALUES (?, ?, ?, ?, ?, 1, ?)""",
            (
                _owner(owner_id),
                name,
                classification,
                currency,
                system_key,
                now or utc_now(),
            ),
        )
    return cur.lastrowid


def get_ledger_account(
    conn: Connection, ledger_account_id: int, *, owner_id: int
) -> dict | None:
    row = conn.execute(
        "SELECT * FROM ledger_accounts WHERE id = ? AND user_id = ?",
        (int(ledger_account_id), _owner(owner_id)),
    ).fetchone()
    return _ledger_from(row) if row else None


def list_ledger_accounts(
    conn: Connection, *, owner_id: int, classification: str | None = None
) -> list[dict]:
    sql = "SELECT * FROM ledger_accounts WHERE user_id = ?"
    args: list[object] = [_owner(owner_id)]
    if classification is not None:
        sql += " AND classification = ?"
        args.append(classification)
    sql += " ORDER BY classification, name, id"

    return [_ledger_from(row) for row in conn.execute(sql, tuple(args))]


def find_system_account(
    conn: Connection, *, system_key: str, currency: str, owner_id: int
) -> dict | None:
    """The equity account an owner keeps for [system_key] in [currency].

    One per currency, because an entry is single-currency: a shilling
    opening balance and a dollar one post to two different equity accounts
    and must never meet.
    """
    row = conn.execute(
        """SELECT * FROM ledger_accounts
               WHERE user_id = ? AND system_key = ? AND currency = ?""",
        (_owner(owner_id), system_key, currency),
    ).fetchone()
    return _ledger_from(row) if row else None


def add_journal_entry(
    conn: Connection,
    *,
    entry_date: Date | str,
    currency: str,
    source: str,
    lines: Iterable[tuple[int, int, int, str]],
    reference: str = "",
    memo: str = "",
    reverses_id: int = 0,
    exchange_of: int = 0,
    owner_id: int,
    now: str | None = None,
) -> int:
    """Post one balanced entry and its lines. Returns the entry's id.

    `lines` is `(ledger_account_id, debit_minor, credit_minor, memo)`, and
    this function does **not** check that they balance — `positions.balanced`
    does, and `services` is what calls it. Keeping the check out of the
    storage layer is the same split every other rule in this project has:
    the engine decides, this module writes.

    ## One transaction

    The entry and its lines go in together or not at all. A half-posted
    entry is an unbalanced ledger, which is the one state this design
    cannot recover from by reading.
    """
    owner = _owner(owner_id)
    when = entry_date.isoformat() if hasattr(entry_date, "isoformat") else str(entry_date)
    stamp = now or utc_now()

    with conn:
        cur = conn.execute(
            """INSERT INTO journal_entries
                   (user_id, entry_date, currency, source, reference, memo,
                    reverses_id, posted_at, exchange_of)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            (
                owner,
                when,
                currency,
                source,
                reference,
                memo,
                int(reverses_id),
                stamp,
                int(exchange_of),
            ),
        )
        entry_id = cur.lastrowid

        for ledger_account_id, debit_minor, credit_minor, line_memo in lines:
            conn.execute(
                """INSERT INTO journal_lines
                       (entry_id, ledger_account_id, debit_minor, credit_minor, memo)
                   VALUES (?, ?, ?, ?, ?)""",
                (
                    entry_id,
                    int(ledger_account_id),
                    int(debit_minor),
                    int(credit_minor),
                    line_memo,
                ),
            )

    return entry_id


def get_journal_entry(
    conn: Connection, entry_id: int, *, owner_id: int
) -> dict | None:
    row = conn.execute(
        "SELECT * FROM journal_entries WHERE id = ? AND user_id = ?",
        (int(entry_id), _owner(owner_id)),
    ).fetchone()
    return _entry_from(row) if row else None


def link_exchange(
    conn: Connection, entry_id: int, *, group: int, owner_id: int
) -> None:
    """Stamp an entry with the exchange group it belongs to.

    Release 2 Phase L, §10. The **only** update this module makes to a
    journal entry, and it is narrow on purpose: one column, on a row
    written moments earlier inside the same transaction, naming the group
    the caller has just created.

    It exists because the group id *is* the first entry's id — which is
    self-describing and needs no sequence table, and which cannot be known
    until that row has been written. The alternative was a group id
    allocated from somewhere else, which is a second thing to keep unique.

    Nothing else here rewrites an entry, and nothing may: a correction is
    a reversal, which is a new entry. This does not change a figure, a
    date, an account or a line — only which event the entry is part of.
    """
    with conn:
        conn.execute(
            """UPDATE journal_entries
                   SET exchange_of = ?
                 WHERE id = ? AND user_id = ?""",
            (int(group), int(entry_id), _owner(owner_id)),
        )


def entries_in_exchange(
    conn: Connection, group: int, *, owner_id: int
) -> list[dict]:
    """Every entry in one exchange, oldest first.

    Two of them, or three where a fee was charged. The index added in v20
    is this read.
    """
    rows = conn.execute(
        """SELECT * FROM journal_entries
               WHERE user_id = ? AND exchange_of = ?
               ORDER BY id ASC""",
        (_owner(owner_id), int(group)),
    )
    return [_entry_from(row) for row in rows]


def _entry_from(row: Mapping[str, object]) -> dict:
    return {
        "id": int(row["id"]),
        "entry_date": str(row["entry_date"]),
        "currency": str(row["currency"]),
        "source": str(row["source"]),
        "reference": str(row["reference"]),
        "memo": str(row["memo"]),
        "reverses_id": int(row["reverses_id"]),
        "posted_at": str(row["posted_at"]),
        # Release 2 Phase L, §10. The group a currency exchange's two
        # halves share; zero means this entry is not part of one, which is
        # every entry written before v20.
        "exchange_of": int(row["exchange_of"]),
    }


def list_journal_entries(
    conn: Connection,
    *,
    owner_id: int,
    limit: int = 100,
    offset: int = 0,
) -> list[dict]:
    """The audit history: this owner's entries, newest effective date first.

    Ordered by `entry_date` and then by `id`, so two entries dated the same
    day come back in the order they were posted — which is the order they
    happened, and the only tiebreak that does not make a history look
    shuffled.
    """
    rows = conn.execute(
        """SELECT * FROM journal_entries
               WHERE user_id = ?
               ORDER BY entry_date DESC, id DESC
               LIMIT ? OFFSET ?""",
        (_owner(owner_id), int(limit), int(offset)),
    )
    return [_entry_from(row) for row in rows]


def count_journal_entries(conn: Connection, *, owner_id: int) -> int:
    row = conn.execute(
        "SELECT COUNT(*) FROM journal_entries WHERE user_id = ?",
        (_owner(owner_id),),
    ).fetchone()
    return int(row[0])


# --- exchange rates -------------------------------------------------------


def _rate_from(row) -> dict:
    return {
        "id": int(row["id"]),
        "source": str(row["source"]),
        "target": str(row["target"]),
        "from_minor": int(row["from_minor"]),
        "to_minor": int(row["to_minor"]),
        "effective_on": str(row["effective_on"]),
        "note": str(row["note"]),
        "created_at": str(row["created_at"]),
        # Release 2 Phase L, §5's *exchange-rate source identification*.
        # Empty means somebody typed it, which is true of every rate
        # written before v20 and of every rate written by hand since.
        "rate_source": str(row["rate_source"]),
    }


def add_exchange_rate(
    conn: Connection,
    *,
    source: str,
    target: str,
    from_minor: int,
    to_minor: int,
    effective_on: Date | str,
    note: str = "",
    rate_source: str = "",
    owner_id: int,
    now: str | None = None,
) -> int:
    """Record what one currency was worth in another, on a day.

    Appended, never updated. A rate is a **fact about a date** — the
    bureau's board on the morning somebody changed money — so correcting
    one means recording the right one for that date, and both stay. That
    is the same decision an asset's valuation history rests on, and §8's
    *"record the exchange rate and effective date"* asks for it directly.

    Two rates for one pair on one day is therefore allowed, and the newer
    row wins: `rate_on` breaks the tie on `id`, which is the order they
    were recorded in.
    """
    when = effective_on.isoformat() if isinstance(effective_on, Date) else effective_on

    with conn:
        cur = conn.execute(
            """INSERT INTO exchange_rates
                   (user_id, source, target, from_minor, to_minor,
                    effective_on, note, created_at, rate_source)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            (
                _owner(owner_id),
                str(source),
                str(target),
                int(from_minor),
                int(to_minor),
                when,
                str(note),
                now or utc_now(),
                str(rate_source),
            ),
        )
    return int(cur.lastrowid)


def rate_on(
    conn: Connection,
    *,
    source: str,
    target: str,
    on: Date | str,
    owner_id: int,
) -> dict | None:
    """The rate in force for that pair on that date, or None.

    **The newest rate effective on or before the date**, which is what "in
    force" means for something recorded by hand: somebody who entered a
    rate in January and another in June has, in March, the January one.
    Reading the nearest rate in either direction would let a figure
    recorded in June change what a March report says, which is the thing
    §5 exists to prevent.

    Looks for the pair as asked and then for its **inverse**, so a table
    holding USD→TZS answers a TZS→USD question without anybody storing the
    reciprocal — a second figure to keep in step, and one that cannot be
    exactly the reciprocal of the first in integers. The inverse is
    returned with its sides swapped so a caller never has to know which way
    it was found.
    """
    when = on.isoformat() if isinstance(on, Date) else on
    owner = _owner(owner_id)

    row = conn.execute(
        """SELECT * FROM exchange_rates
               WHERE user_id = ? AND source = ? AND target = ?
                 AND effective_on <= ?
               ORDER BY effective_on DESC, id DESC
               LIMIT 1""",
        (owner, str(source), str(target), when),
    ).fetchone()
    if row is not None:
        return _rate_from(row)

    flipped = conn.execute(
        """SELECT * FROM exchange_rates
               WHERE user_id = ? AND source = ? AND target = ?
                 AND effective_on <= ?
               ORDER BY effective_on DESC, id DESC
               LIMIT 1""",
        (owner, str(target), str(source), when),
    ).fetchone()
    if flipped is None:
        return None

    found = _rate_from(flipped)
    return {
        **found,
        "source": found["target"],
        "target": found["source"],
        "from_minor": found["to_minor"],
        "to_minor": found["from_minor"],
    }


def list_exchange_rates(
    conn: Connection, *, owner_id: int, limit: int = 100, offset: int = 0
) -> list[dict]:
    """Every rate this owner has recorded, newest effective date first."""
    rows = conn.execute(
        """SELECT * FROM exchange_rates
               WHERE user_id = ?
               ORDER BY effective_on DESC, id DESC
               LIMIT ? OFFSET ?""",
        (_owner(owner_id), int(limit), int(offset)),
    )
    return [_rate_from(row) for row in rows]


def delete_exchange_rate(conn: Connection, rate_id: int, *, owner_id: int) -> bool:
    """Remove one recorded rate.

    Allowed, unlike a journal entry, because a rate is not a posting: it
    records nothing that happened to anybody's money, and a rate typed
    wrongly is a typo rather than a transaction. What it *was* used for is
    already recorded beside each converted figure, so removing it cannot
    make a report that has already been read unexplainable.
    """
    with conn:
        cur = conn.execute(
            "DELETE FROM exchange_rates WHERE id = ? AND user_id = ?",
            (int(rate_id), _owner(owner_id)),
        )
    return cur.rowcount > 0


def currencies_in_use(conn: Connection, *, owner_id: int) -> list[str]:
    """Every currency this owner's chart of accounts holds, sorted.

    What a reporting-currency picker offers and what reconciliation walks.
    Read from `ledger_accounts` rather than from `transactions`, because
    the chart is where a currency becomes a thing with a balance — an
    account in dollars with no transactions is still a currency this
    position is in.
    """
    rows = conn.execute(
        """SELECT DISTINCT currency FROM ledger_accounts
               WHERE user_id = ?
               ORDER BY currency""",
        (_owner(owner_id),),
    )
    return [str(row["currency"]) for row in rows]


# --- saved statements -----------------------------------------------------


def _saved_from(row) -> dict:
    return {
        "id": int(row["id"]),
        "kind": str(row["kind"]),
        "title": str(row["title"]),
        "period_kind": str(row["period_kind"]),
        "period_start": str(row["period_start"]),
        "period_end": str(row["period_end"]),
        "as_of": str(row["as_of"]),
        "currency": str(row["currency"]),
        "figures": str(row["figures"]),
        "generated_at": str(row["generated_at"]),
        "created_at": str(row["created_at"]),
    }


def add_saved_statement(
    conn: Connection,
    *,
    kind: str,
    title: str = "",
    period_kind: str = "",
    period_start: str = "",
    period_end: str = "",
    as_of: str = "",
    currency: str = "",
    figures: str = "",
    owner_id: int,
    now: str | None = None,
) -> int:
    """Keep a statement as it was issued. Returns its id.

    Appended, never updated — there is no `update_saved_statement` and
    there must not be. §9 exists to stop an issued report changing, and a
    function that edited one would be the hole in it.
    """
    stamp = now or utc_now()

    with conn:
        cur = conn.execute(
            """INSERT INTO saved_statements
                   (user_id, kind, title, period_kind, period_start,
                    period_end, as_of, currency, figures, generated_at,
                    created_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            (
                _owner(owner_id),
                str(kind),
                str(title),
                str(period_kind),
                str(period_start),
                str(period_end),
                str(as_of),
                str(currency),
                str(figures),
                stamp,
                stamp,
            ),
        )
    return int(cur.lastrowid)


def list_saved_statements(
    conn: Connection, *, owner_id: int, limit: int = 50, offset: int = 0
) -> list[dict]:
    """This owner's statements, newest issued first."""
    rows = conn.execute(
        """SELECT * FROM saved_statements
               WHERE user_id = ?
               ORDER BY generated_at DESC, id DESC
               LIMIT ? OFFSET ?""",
        (_owner(owner_id), int(limit), int(offset)),
    )
    return [_saved_from(row) for row in rows]


def get_saved_statement(
    conn: Connection, statement_id: int, *, owner_id: int
) -> dict | None:
    row = conn.execute(
        "SELECT * FROM saved_statements WHERE id = ? AND user_id = ?",
        (int(statement_id), _owner(owner_id)),
    ).fetchone()
    return _saved_from(row) if row else None


def delete_saved_statement(
    conn: Connection, statement_id: int, *, owner_id: int
) -> bool:
    """Throw away a statement somebody saved.

    Allowed, unlike editing one: discarding a copy you no longer want is
    not the same act as changing what it said, and §9 is about the
    second. A statement that could be neither edited nor deleted would be
    a filing cabinet nobody can clear.
    """
    with conn:
        cur = conn.execute(
            "DELETE FROM saved_statements WHERE id = ? AND user_id = ?",
            (int(statement_id), _owner(owner_id)),
        )
    return cur.rowcount > 0


def line_counts(
    conn: Connection,
    *,
    owner_id: int,
    since: Date | str | None = None,
    as_of: Date | str | None = None,
) -> dict[int, int]:
    """How many postings each ledger account has in a window.

    One query for the whole chart, beside `ledger_balances` and with the
    same two edges — because a statement line wants both figures and
    asking per account would be one round trip per category.

    It is what lets a line say *made of forty postings* rather than only
    *420,000*, and what tells a client whether expanding it is worth a
    tap. It also distinguishes **nothing happened** from **it netted to
    zero**: a category with four postings summing to nil is a line worth
    printing, and one with none is not.
    """
    opened = since.isoformat() if isinstance(since, Date) else since
    cutoff = as_of.isoformat() if isinstance(as_of, Date) else as_of

    where = ""
    params: list[object] = [_owner(owner_id)]
    if opened:
        where += " AND e.entry_date >= ?"
        params.append(opened)
    if cutoff:
        where += " AND e.entry_date <= ?"
        params.append(cutoff)

    rows = conn.execute(
        f"""SELECT l.ledger_account_id AS id, COUNT(*) AS n
                FROM journal_lines l
                JOIN journal_entries e ON e.id = l.entry_id
                WHERE e.user_id = ?{where}
                GROUP BY l.ledger_account_id""",
        tuple(params),
    )
    return {int(row["id"]): int(row["n"]) for row in rows}


def lines_in_account(
    conn: Connection,
    ledger_account_id: int,
    *,
    owner_id: int,
    since: Date | str | None = None,
    as_of: Date | str | None = None,
    limit: int = 200,
) -> list[dict]:
    """Every posting to one ledger account in a window, newest first.

    What §3's *"expand categories and inspect the underlying
    transactions"* reads. It returns the **lines**, each with its entry's
    date, source and reference — and the reference is what a client turns
    back into a transaction, because `transaction:42` is the string
    `services._reference_for` wrote.

    Scoped through the entry's owner, as `journal_lines_of` is and for the
    same reason: the lines table carries no `user_id`, so a query by
    account id alone would hand out another account's postings to anybody
    who guessed one.
    """
    opened = since.isoformat() if isinstance(since, Date) else since
    cutoff = as_of.isoformat() if isinstance(as_of, Date) else as_of

    where = ""
    params: list[object] = [int(ledger_account_id), _owner(owner_id)]
    if opened:
        where += " AND e.entry_date >= ?"
        params.append(opened)
    if cutoff:
        where += " AND e.entry_date <= ?"
        params.append(cutoff)
    params.append(int(limit))

    rows = conn.execute(
        f"""SELECT l.id, l.debit_minor, l.credit_minor, l.memo,
                   e.id AS entry_id, e.entry_date, e.source, e.reference,
                   e.memo AS entry_memo, e.currency, e.reverses_id
                FROM journal_lines l
                JOIN journal_entries e ON e.id = l.entry_id
                WHERE l.ledger_account_id = ? AND e.user_id = ?{where}
                ORDER BY e.entry_date DESC, e.id DESC
                LIMIT ?""",
        tuple(params),
    )

    return [
        {
            "id": int(row["id"]),
            "entry_id": int(row["entry_id"]),
            "entry_date": str(row["entry_date"]),
            "source": str(row["source"]),
            "reference": str(row["reference"]),
            "memo": str(row["memo"]) or str(row["entry_memo"]),
            "currency": str(row["currency"]),
            "debit_minor": int(row["debit_minor"]),
            "credit_minor": int(row["credit_minor"]),
            "reverses_id": int(row["reverses_id"]),
        }
        for row in rows
    ]


def entries_referencing(
    conn: Connection, reference: str, *, owner_id: int
) -> list[dict]:
    """Every entry posted on account of one thing, oldest first.

    `reference` is `transaction:42`, `asset:3`, `account:1` — the string
    `_post` already writes, and the one Phase 1 used to tie an opening
    balance to the record it opened.

    Phase 2 is what makes this a *read* rather than a convention. Posting
    a transaction has to be idempotent, and the question "has this
    transaction already been posted" is answered here rather than by a
    column on `transactions` saying so: a flag could say *posted* over a
    ledger holding nothing, and the entries are the authority on whether
    they exist.

    Ordered oldest first, which matters for the caller: a correction's
    reversal and its replacement are both here, and the sequence is the
    audit trail.
    """
    rows = conn.execute(
        """SELECT * FROM journal_entries
               WHERE user_id = ? AND reference = ?
               ORDER BY id""",
        (_owner(owner_id), str(reference)),
    )
    return [_entry_from(row) for row in rows]


def journal_lines_of(
    conn: Connection, entry_id: int, *, owner_id: int
) -> list[dict]:
    """The lines of one entry, scoped through the entry's owner.

    The join is what makes this safe: `journal_lines` carries no `user_id`,
    so a query by `entry_id` alone would return another account's lines for
    anybody who guessed an id.
    """
    rows = conn.execute(
        """SELECT l.* FROM journal_lines l
               JOIN journal_entries e ON e.id = l.entry_id
               WHERE l.entry_id = ? AND e.user_id = ?
               ORDER BY l.id""",
        (int(entry_id), _owner(owner_id)),
    )
    return [
        {
            "id": int(row["id"]),
            "ledger_account_id": int(row["ledger_account_id"]),
            "debit_minor": int(row["debit_minor"]),
            "credit_minor": int(row["credit_minor"]),
            "memo": str(row["memo"]),
        }
        for row in rows
    ]


def ledger_balances(
    conn: Connection,
    *,
    owner_id: int,
    as_of: Date | str | None = None,
    since: Date | str | None = None,
) -> dict[int, int]:
    """Every ledger account's balance, keyed by id.

    One query for the whole chart rather than one per account: a position
    screen reads every balance at once, and `idx_journal_lines_account` is
    what makes the group-by cheap.

    The figure is **signed by classification** — an asset's debits minus
    its credits, a liability's and equity's the other way round — so a
    caller never has to know which way round an account goes.
    `positions.signed` is the one place that decision lives, and this is
    SQL written to agree with it; `tests/test_positions.py` holds the two
    equal.

    ## `as_of` is the whole of Phase 2 §5

    With a date, this counts only entries whose **effective date** is on
    or before it — so a position read for the 31st of March is the
    position as it was on the 31st of March, whatever has been recorded
    since. A transaction entered in June for a May date moves the May
    figure and not the April one, which is what an effective date is for.

    Three things make that cheap rather than a second implementation:

    - the join was already there, because a line reaches its owner through
      its entry;
    - `idx_journal_owner_date` is `(user_id, entry_date)`, which is this
      predicate exactly;
    - and **no balance is stored**, so there is no snapshot to invalidate
      and no second code path that could disagree with this one. Phase 1's
      "a balance is a history, added up" is what makes a historical read
      the same query with one more clause.

    `posted_at` is deliberately **not** what this filters on. When an
    entry was typed is an audit fact; when it took effect is the financial
    one, and a reader asking for March wants the money that moved in
    March.

    ## `since` makes it a window, and that is Phase 3 §3

    With both edges this counts only what moved **between** them, which is
    what an income statement is: *what did you earn and spend in the first
    half of 2026*. Without `since` it is cumulative, which is what a
    statement of financial position is: *what did you hold on the 30th of
    June*.

    One function and two windows rather than two functions, because the
    difference between a result account and a position account is **which
    window you ask for**, not how the sum is done. §14 of that phase asks
    for no competing balance engine, and two functions would have been
    one — the second would have had its own idea of how a reversal counts,
    sooner or later.

    `since` on a position account is meaningless rather than wrong — it
    answers *how much did this account move in the period*, which is a
    real question nothing currently asks — so it is allowed and the caller
    decides which window each classification wants.
    """
    cutoff = as_of.isoformat() if isinstance(as_of, Date) else as_of
    opened = since.isoformat() if isinstance(since, Date) else since

    where = ""
    params: list[object] = [_owner(owner_id)]
    if opened:
        where += " AND e.entry_date >= ?"
        params.append(opened)
    if cutoff:
        where += " AND e.entry_date <= ?"
        params.append(cutoff)

    rows = conn.execute(
        f"""SELECT a.id, a.classification,
                  COALESCE(SUM(l.debit_minor), 0)  AS debits,
                  COALESCE(SUM(l.credit_minor), 0) AS credits
               FROM ledger_accounts a
               LEFT JOIN journal_lines l ON l.ledger_account_id = a.id
               LEFT JOIN journal_entries e ON e.id = l.entry_id
               WHERE a.user_id = ?
                 {f"AND (e.entry_date IS NULL OR (1=1{where}))" if where else ""}
               GROUP BY a.id, a.classification""",
        tuple(params),
    )

    balances: dict[int, int] = {}
    for row in rows:
        debits = int(row["debits"])
        credits = int(row["credits"])
        balances[int(row["id"])] = (
            debits - credits
            if str(row["classification"]) in positions.INCREASES_ON_DEBIT
            else credits - debits
        )
    return balances


# --- financial accounts ---------------------------------------------------


def _financial_account_from(row: Mapping[str, object]) -> dict:
    return {
        "id": int(row["id"]),
        "name": str(row["name"]),
        "account_type": str(row["account_type"]),
        "institution": str(row["institution"]),
        "currency": str(row["currency"]),
        "description": str(row["description"]),
        "opened_on": str(row["opened_on"]),
        "is_active": bool(row["is_active"]),
        "ledger_account_id": int(row["ledger_account_id"]),
        "created_at": str(row["created_at"]),
        "updated_at": str(row["updated_at"]),
    }


def add_financial_account(
    conn: Connection,
    *,
    name: str,
    account_type: str,
    institution: str,
    currency: str,
    description: str,
    opened_on: Date | str,
    ledger_account_id: int,
    owner_id: int,
    now: str | None = None,
) -> int:
    stamp = now or utc_now()
    when = opened_on.isoformat() if hasattr(opened_on, "isoformat") else str(opened_on)
    with conn:
        cur = conn.execute(
            """INSERT INTO financial_accounts
                   (user_id, name, account_type, institution, currency,
                    description, opened_on, is_active, ledger_account_id,
                    created_at, updated_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?)""",
            (
                _owner(owner_id),
                name,
                account_type,
                institution,
                currency,
                description,
                when,
                int(ledger_account_id),
                stamp,
                stamp,
            ),
        )
    return cur.lastrowid


def get_financial_account(
    conn: Connection, account_id: int, *, owner_id: int
) -> dict | None:
    row = conn.execute(
        "SELECT * FROM financial_accounts WHERE id = ? AND user_id = ?",
        (int(account_id), _owner(owner_id)),
    ).fetchone()
    return _financial_account_from(row) if row else None


def list_financial_accounts(
    conn: Connection, *, owner_id: int, include_inactive: bool = False
) -> list[dict]:
    sql = "SELECT * FROM financial_accounts WHERE user_id = ?"
    args: list[object] = [_owner(owner_id)]
    if not include_inactive:
        sql += " AND is_active = 1"
    sql += " ORDER BY account_type, name, id"

    return [_financial_account_from(row) for row in conn.execute(sql, tuple(args))]


def update_financial_account(
    conn: Connection,
    account_id: int,
    *,
    name: str,
    account_type: str,
    institution: str,
    currency: str,
    description: str,
    opened_on: Date | str,
    is_active: bool,
    owner_id: int,
    now: str | None = None,
) -> bool:
    when = opened_on.isoformat() if hasattr(opened_on, "isoformat") else str(opened_on)
    with conn:
        cur = conn.execute(
            """UPDATE financial_accounts
                   SET name = ?, account_type = ?, institution = ?,
                       currency = ?, description = ?, opened_on = ?,
                       is_active = ?, updated_at = ?
                   WHERE id = ? AND user_id = ?""",
            (
                name,
                account_type,
                institution,
                currency,
                description,
                when,
                int(bool(is_active)),
                now or utc_now(),
                int(account_id),
                _owner(owner_id),
            ),
        )
    return cur.rowcount > 0


# --- assets ---------------------------------------------------------------


def _asset_from(row: Mapping[str, object]) -> dict:
    return {
        "id": int(row["id"]),
        "name": str(row["name"]),
        "category": str(row["category"]),
        "description": str(row["description"]),
        "currency": str(row["currency"]),
        "acquired_on": str(row["acquired_on"]) if row["acquired_on"] else None,
        "valued_on": str(row["valued_on"]),
        "is_active": bool(row["is_active"]),
        "ledger_account_id": int(row["ledger_account_id"]),
        "created_at": str(row["created_at"]),
        "updated_at": str(row["updated_at"]),
    }


def add_asset(
    conn: Connection,
    *,
    name: str,
    category: str,
    description: str,
    currency: str,
    acquired_on: Date | str | None,
    valued_on: Date | str,
    ledger_account_id: int,
    owner_id: int,
    now: str | None = None,
) -> int:
    stamp = now or utc_now()
    with conn:
        cur = conn.execute(
            """INSERT INTO assets
                   (user_id, name, category, description, currency,
                    acquired_on, valued_on, is_active, ledger_account_id,
                    created_at, updated_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?)""",
            (
                _owner(owner_id),
                name,
                category,
                description,
                currency,
                _iso_or_none(acquired_on),
                _iso(valued_on),
                int(ledger_account_id),
                stamp,
                stamp,
            ),
        )
    return cur.lastrowid


def get_asset(conn: Connection, asset_id: int, *, owner_id: int) -> dict | None:
    row = conn.execute(
        "SELECT * FROM assets WHERE id = ? AND user_id = ?",
        (int(asset_id), _owner(owner_id)),
    ).fetchone()
    return _asset_from(row) if row else None


def list_assets(
    conn: Connection, *, owner_id: int, include_inactive: bool = False
) -> list[dict]:
    sql = "SELECT * FROM assets WHERE user_id = ?"
    args: list[object] = [_owner(owner_id)]
    if not include_inactive:
        sql += " AND is_active = 1"
    sql += " ORDER BY category, name, id"

    return [_asset_from(row) for row in conn.execute(sql, tuple(args))]


def update_asset(
    conn: Connection,
    asset_id: int,
    *,
    name: str,
    category: str,
    description: str,
    currency: str,
    acquired_on: Date | str | None,
    valued_on: Date | str,
    is_active: bool,
    owner_id: int,
    now: str | None = None,
) -> bool:
    with conn:
        cur = conn.execute(
            """UPDATE assets
                   SET name = ?, category = ?, description = ?, currency = ?,
                       acquired_on = ?, valued_on = ?, is_active = ?,
                       updated_at = ?
                   WHERE id = ? AND user_id = ?""",
            (
                name,
                category,
                description,
                currency,
                _iso_or_none(acquired_on),
                _iso(valued_on),
                int(bool(is_active)),
                now or utc_now(),
                int(asset_id),
                _owner(owner_id),
            ),
        )
    return cur.rowcount > 0


def link_asset_document(
    conn: Connection, asset_id: int, document_id: int, *, owner_id: int
) -> bool:
    """Point an asset at one of the owner's wallet documents.

    **No foreign key to the document**, and there cannot be one: the
    wallet's tables go through Django's migration runner and this one's go
    through `db.py`'s, and neither may constrain the other's (Rule 4, two
    runners over one database). Whether that document belongs to this
    owner is checked at the edge, where something can see both.

    Scoped through the asset, so a document cannot be attached to somebody
    else's asset by guessing an id.
    """
    if get_asset(conn, asset_id, owner_id=owner_id) is None:
        return False
    with conn:
        conn.execute(
            """INSERT INTO asset_documents (asset_id, document_id)
               VALUES (?, ?)
               ON CONFLICT (asset_id, document_id) DO NOTHING""",
            (int(asset_id), int(document_id)),
        )
    return True


def unlink_asset_document(
    conn: Connection, asset_id: int, document_id: int, *, owner_id: int
) -> bool:
    if get_asset(conn, asset_id, owner_id=owner_id) is None:
        return False
    with conn:
        cur = conn.execute(
            "DELETE FROM asset_documents WHERE asset_id = ? AND document_id = ?",
            (int(asset_id), int(document_id)),
        )
    return cur.rowcount > 0


def asset_documents(conn: Connection, asset_id: int, *, owner_id: int) -> list[int]:
    rows = conn.execute(
        """SELECT d.document_id FROM asset_documents d
               JOIN assets a ON a.id = d.asset_id
               WHERE d.asset_id = ? AND a.user_id = ?
               ORDER BY d.document_id""",
        (int(asset_id), _owner(owner_id)),
    )
    return [int(row[0]) for row in rows]


# --- liabilities ----------------------------------------------------------


def _liability_from(row: Mapping[str, object]) -> dict:
    return {
        "id": int(row["id"]),
        "name": str(row["name"]),
        "category": str(row["category"]),
        "lender": str(row["lender"]),
        "currency": str(row["currency"]),
        "original_minor": int(row["original_minor"]),
        "interest_rate_bp": int(row["interest_rate_bp"]),
        "repayment": str(row["repayment"]),
        "description": str(row["description"]),
        "opened_on": str(row["opened_on"]),
        "is_active": bool(row["is_active"]),
        "ledger_account_id": int(row["ledger_account_id"]),
        "created_at": str(row["created_at"]),
        "updated_at": str(row["updated_at"]),
    }


def add_liability(
    conn: Connection,
    *,
    name: str,
    category: str,
    lender: str,
    currency: str,
    original_minor: int,
    interest_rate_bp: int,
    repayment: str,
    description: str,
    opened_on: Date | str,
    ledger_account_id: int,
    owner_id: int,
    now: str | None = None,
) -> int:
    stamp = now or utc_now()
    with conn:
        cur = conn.execute(
            """INSERT INTO liabilities
                   (user_id, name, category, lender, currency, original_minor,
                    interest_rate_bp, repayment, description, opened_on,
                    is_active, ledger_account_id, created_at, updated_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?)""",
            (
                _owner(owner_id),
                name,
                category,
                lender,
                currency,
                int(original_minor),
                int(interest_rate_bp),
                repayment,
                description,
                _iso(opened_on),
                int(ledger_account_id),
                stamp,
                stamp,
            ),
        )
    return cur.lastrowid


def get_liability(
    conn: Connection, liability_id: int, *, owner_id: int
) -> dict | None:
    row = conn.execute(
        "SELECT * FROM liabilities WHERE id = ? AND user_id = ?",
        (int(liability_id), _owner(owner_id)),
    ).fetchone()
    return _liability_from(row) if row else None


def list_liabilities(
    conn: Connection, *, owner_id: int, include_inactive: bool = False
) -> list[dict]:
    sql = "SELECT * FROM liabilities WHERE user_id = ?"
    args: list[object] = [_owner(owner_id)]
    if not include_inactive:
        sql += " AND is_active = 1"
    sql += " ORDER BY category, name, id"

    return [_liability_from(row) for row in conn.execute(sql, tuple(args))]


def update_liability(
    conn: Connection,
    liability_id: int,
    *,
    name: str,
    category: str,
    lender: str,
    currency: str,
    original_minor: int,
    interest_rate_bp: int,
    repayment: str,
    description: str,
    opened_on: Date | str,
    is_active: bool,
    owner_id: int,
    now: str | None = None,
) -> bool:
    with conn:
        cur = conn.execute(
            """UPDATE liabilities
                   SET name = ?, category = ?, lender = ?, currency = ?,
                       original_minor = ?, interest_rate_bp = ?,
                       repayment = ?, description = ?, opened_on = ?,
                       is_active = ?, updated_at = ?
                   WHERE id = ? AND user_id = ?""",
            (
                name,
                category,
                lender,
                currency,
                int(original_minor),
                int(interest_rate_bp),
                repayment,
                description,
                _iso(opened_on),
                int(bool(is_active)),
                now or utc_now(),
                int(liability_id),
                _owner(owner_id),
            ),
        )
    return cur.rowcount > 0


def _iso(value: Date | str) -> str:
    return value.isoformat() if hasattr(value, "isoformat") else str(value)


def _iso_or_none(value: Date | str | None) -> str | None:
    return None if value is None else _iso(value)

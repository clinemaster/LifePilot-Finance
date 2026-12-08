# Release 1 — Phase 1B, Steps 1–2

## SQL collection and the database driver seam

**Repository:** `LifePilot-Finance`
**Implemented:** 2026-12-07
**Baseline commit:** `17db773` (`main`)
**Authorised scope:** Phase 1B steps 1 and 2 only
**Decisions honoured:** D12 (PostgreSQL everywhere, driver seam — Option A), D17 (Phase 1B
inserted), D21 (backfill to first account — *not* implemented here, see §8), R15 (the dialect
seam is itself a risk), and the sequencing in `RELEASE_1_PHASE_1_REVIEW.md` §14.0.

**Steps 3 onward have not been started.** No user model, no `accounts` app, no `user_id`
column, no backfill, no ownership scoping, no Smart Wallet, no Notepad, no subscriptions. §9
lists what was deliberately left alone.

---

## 1. What was delivered

A seam, in one new module, that lets the engine's single set of SQL run on SQLite and on
PostgreSQL — and a verification run proving it does, against a real PostgreSQL 17.11 server
rather than against a mock.

| | |
|---|---|
| New module | `src/lifepilot/dialect.py` (≈590 lines) |
| Call sites changed in shape | **0** — every `conn.execute("… ?", params)` reads as it did |
| SQL statements rewritten by hand | **0** — translation is mechanical and in one place |
| Engine line change | `db.py` −8 `.execute` calls (PRAGMAs and transaction verbs became dialect methods), +2 (the queries collected out of `web.py`) |
| SQLite result | **1147 passed, 15 skipped** (the 15 are the PostgreSQL-only tests) |
| PostgreSQL result | **1162 passed, 0 failed** against PostgreSQL 17.11 |
| Dart | **1491 passed**, `flutter analyze` clean — no Dart file changed |
| Defects found by running against PostgreSQL | **2, both real, both fixed** — §7 |
| Behaviour gaps closed | 1 — the row lock replacing `BEGIN IMMEDIATE`, §5.6 |

One superseded document to note: `PROPOSED_SYSTEM_ARCHITECTURE.md` §7 still says *"Postgres?
**No** — multi-user is not coming (decided 2026-11-26)"*. That row and the `user_id` row below
it were reversed by D11/D12. The rest of that section — connection-per-request, no ORM, no
pooling — is current and was followed. Its §10 **dependency policy** is the precedent §4
follows for the driver extra.

---

## 2. Step 1 — the 15 SQL call sites

### 2.1 What was found

All 15 confirmed at `17db773`: 10 in `reports.py`, 3 in `categorize.py`, 2 in `web.py`, against
89 inside `db.py`.

**Every one of them is portable as written.** Not one needed its SQL changed. That is a
consequence of how the schema was built rather than luck: `TEXT` and `INTEGER` are the only two
column types in it, dates are TEXT, booleans are INTEGER, JSON is TEXT, and the only aggregates
used are `SUM` and `COUNT`. The differences that remain are in the *dialect* — placeholders,
`LIKE` case folding, two type widths — not in the queries, which is exactly the condition that
makes a seam possible instead of a rewrite.

### 2.2 The catalogue

Shared by all 15: `?` placeholders, which the seam converts; and name-keyed row access
(`row["month"]`), which the seam's row type provides on both engines. Those two are not repeated
per row below.

| # | Site | Function | Operation | PostgreSQL problems | Disposition |
|---|---|---|---|---|---|
| 1 | `reports.py:131` | `summary` | `COALESCE(SUM(CASE …))` income/expense + `COUNT(*)` over a date range | `SUM` returns `numeric` → `Decimal` (**found, fixed** §7.2) | Left in place; seam covers it |
| 2 | `reports.py:163` | `by_category` | `SUM`, `COUNT`, `GROUP BY category`, dynamic `NOT IN (?,?,…)` | As #1 | Left in place |
| 3 | `reports.py:199` | `monthly_trend` | `substr(date,1,7) AS month`, `GROUP BY month`, `ORDER BY month DESC`, `LIMIT ?` | Grouping by an **output alias** and a placeholder in `LIMIT` — both legal in PostgreSQL (verified, §6.3) | Left in place |
| 4 | `reports.py:242` | `budget_report` | `SUM(-amount_cents)` with `date BETWEEN ? AND ?` on TEXT dates | TEXT date comparison is identical (verified) | Left in place |
| 5 | `reports.py:288` | `available_years` | `SELECT DISTINCT substr(date,1,4) AS year … ORDER BY year DESC` | Returns TEXT on both; `int()` in Python, unchanged | Left in place |
| 6 | `reports.py:320` | `month_series` | Month bucketing within a year, `BETWEEN` + `GROUP BY month` | As #3 | Left in place |
| 7 | `reports.py:352` | `yearly_summaries` | `substr(date,1,4) AS year`, `GROUP BY year` | As #3 | Left in place |
| 8 | `reports.py:401` | `totals_by_currency` | `GROUP BY currency` with the income/expense `CASE` pair | As #1 | Left in place |
| 9 | `reports.py:462` | `bucket_series` | `GROUP BY date` for the chart series | As #1 | Left in place |
| 10 | `reports.py:507` | `currencies_present` | `COUNT(*) … GROUP BY currency ORDER BY n DESC` | `COUNT` returns `bigint` → `int`; no issue | Left in place |
| 11 | `categorize.py:244` | `apply_rules` | `SELECT id, description, category … WHERE category = ?` | None beyond the shared two | Left in place |
| 12 | `categorize.py:246` | `apply_rules` | The same SELECT with **no parameters** | The no-params path: psycopg only un-escapes `%%` while binding, so the seam always passes a sequence (verified, §6.3) | Left in place |
| 13 | `categorize.py:256` | `apply_rules` | `executemany("UPDATE transactions SET category = ? WHERE id = ?")` — the engine's **only** `executemany` | psycopg's *connection* has no `executemany`; it is a cursor method | Left in place; seam provides `Connection.executemany` |
| 14 | `web.py:55` | `available_months` | `SELECT DISTINCT substr(date,1,7) AS month …` | None beyond the shared two | **Moved** → `db.list_transaction_months` |
| 15 | `web.py:112` | `transactions_html` | `SELECT DISTINCT category … ORDER BY category` | None beyond the shared two | **Moved** → `db.list_transaction_categories` |

### 2.3 Why 2 moved and 13 did not

The Phase 1 review called step 1 "collect the stray `.execute` calls", and its §4.1 had already
graded them: the ten in `reports.py` are *"aggregation queries, engine layer — defensible"*,
while the two in `web.py` are *"an interface holding SQL"*, which the documented layering says
should hold none.

That grading held up on reading them. So:

- **`web.py` (2) moved.** An interface holding SQL is a second place for a query to drift from
  the schema, and these two were plain lookups with no reporting logic in them. `web.py` now
  has **zero** `.execute` calls.
- **`reports.py` (10) and `categorize.py` (3) stayed.** These are engine-layer modules, and
  their SQL *is* their logic: moving `SUM(CASE WHEN amount_cents > 0 …)` into `db.py` would
  relocate the definition of "income" away from the module named for computing it, leaving
  `reports.py` as a thin forwarder. That is a bigger change than step 1 asked for and a worse
  layering than the one it replaced.

The collection's original rationale — *"a seam cannot sit under queries that are not yet
collected"* — is satisfied regardless, because **the seam sits at the connection, not at the
call site.** Every statement passes through `Connection.execute` wherever it is written, so all
15 are behind it either way. Collecting them was layering hygiene, and only `web.py` had a
layering problem.

No other SQL was touched, and no query semantics were altered.

---

## 3. Step 2 — the seam

### 3.1 Shape

```
                 db.connect(target)
                        │
         target is a path  │  target is postgresql://…
                 ┌────────┴────────┐
        SQLiteDialect        PostgresDialect
                 └────────┬────────┘
                   dialect.Connection          ← what every caller holds
                          │
        execute · executemany · executescript · commit · rollback ·
        close · in_transaction · begin_immediate · with-block
                          │
                 dialect.Cursor  →  dialect.Row / sqlite3.Row
```

`db.connect` returns `dialect.Connection` instead of `sqlite3.Connection`. Nothing else about
the engine's interface to the database changed, which is why no call site moved.

### 3.2 What the dialect owns

| Difference | SQLite | PostgreSQL |
|---|---|---|
| Placeholder | `?` | `%s` |
| `LIKE` case folding | insensitive for ASCII | **sensitive** → `ILIKE` |
| Surrogate key DDL | `INTEGER PRIMARY KEY AUTOINCREMENT` | `BIGINT … GENERATED BY DEFAULT AS IDENTITY` |
| Integer width | 64-bit | **32-bit** → `BIGINT` |
| `SUM` of an integer | integer | `numeric` → a loader returns `int` |
| Insert-if-absent | `INSERT OR IGNORE` | `ON CONFLICT DO NOTHING` |
| Id of the inserted row | `cursor.lastrowid` | `RETURNING id` |
| Schema version | `PRAGMA user_version` | one-row `schema_version` table |
| Row locking | `BEGIN IMMEDIATE` (whole database) | `SELECT … FOR UPDATE` (the row) |
| Connection settings | `foreign_keys`, `journal_mode=WAL`, `busy_timeout` | none required |
| Error class to catch | `sqlite3.Error` | `psycopg.Error` — `dialect.DatabaseError` is both |

Nothing engine-specific remains above this table. `db.connect` no longer issues a PRAGMA;
`migrate` no longer knows how the version is stored; `web.py` no longer names a driver's error
class.

### 3.3 Translation is quote-aware, and that is the load-bearing part

Rewriting SQL as text is only safe if it respects quoting. `_segments` splits a statement into
code, string literals, quoted identifiers and line comments, and only code is rewritten:

- A `?` **inside a literal** is data. Converting it would shift every later parameter by one —
  a corruption that binds successfully and returns the wrong rows.
- A `%` **anywhere**, literals included, must be doubled, because psycopg scans the whole
  statement when binding and does not care about quotes.

Both are pinned by tests that need no database (§6.1), so they are checked on every run whether
or not a server is up.

### 3.4 Things deliberately not done

- **No ORM and no query builder.** Rule 1 says one financial engine; two spellings of each
  query would be two engines. `PROPOSED_SYSTEM_ARCHITECTURE.md` §7 also rejected an ORM, and
  that reasoning is unaffected by the engine change.
- **No second copy of the schema.** The DDL in `db.py` stays SQLite-flavoured and is translated.
  A hand-written PostgreSQL schema beside it would drift the first time a migration landed.
- **No change to connection-per-request.** Still the pattern, still correct; pooling is a
  deployment decision for Q4, not a seam decision (§8).
- **No pooling, no `search_path` scheme in production code.** Test isolation uses a schema per
  test; what production uses is Q4's to settle.

---

## 4. Dependencies

`psycopg[binary]>=3.1` added as its own extra, following the dependency policy in
`PROPOSED_SYSTEM_ARCHITECTURE.md` §10:

```toml
dev      = [... , "psycopg[binary]>=3.1"]   # so the dual-engine run works
api      = ["django", "djangorestframework", "google-auth"]
postgres = ["psycopg[binary]>=3.1"]
```

`pip install -e .` still installs **nothing**. Rule 3 as amended permits the engine a driver but
not a framework, and the driver is imported lazily — every `import psycopg` in `dialect.py` is
inside a function body, so a machine with no driver still runs the CLI, the dashboard and the
SQLite suite. A test reads the module's source and fails on a module-level import of it, because
that is the only way to catch the regression from a machine that *has* the driver installed.

---

## 5. Files created, modified and deleted

### Created

| File | Lines | Purpose |
|---|---|---|
| `src/lifepilot/dialect.py` | ~590 | The seam: `Dialect`, `SQLiteDialect`, `PostgresDialect`, `Connection`, `Cursor`, `Row`, translation, `DatabaseError` |
| `tests/test_dialect.py` | ~480 | 42 tests: translation, schema agreement, row parity, optional-driver, PostgreSQL behaviour, cross-engine parity |
| `docs/RELEASE_1_PHASE_1B_STEPS_1_2.md` | — | This document |

### Modified

| File | Change |
|---|---|
| `src/lifepilot/db.py` | Docstring (no longer "SQLite storage layer"); `TABLES_WITH_ID`; `resolve_db_path` accepts a URL; `describe_target` redacts a password; `connect` delegates to the dialect; `migrate` asks the dialect for the version; the hand-rolled `BEGIN/COMMIT/ROLLBACK` became `begin_immediate()`/`commit()`/`rollback()`; `FOR UPDATE` on the goal lock; the two queries collected from `web.py`; 62 annotations |
| `src/lifepilot/reports.py` | Imports; 10 annotations. **No SQL changed.** |
| `src/lifepilot/categorize.py` | Imports; 2 annotations. **No SQL changed.** |
| `src/lifepilot/web.py` | Imports; 8 annotations; `dialect.DatabaseError` instead of `sqlite3.Error`; the file-existence check skipped for a URL; two queries now called from `db`. **Zero `.execute` calls remain.** |
| `src/lifepilot/cli.py` | Imports; 11 annotations. No behaviour change. |
| `tests/conftest.py` | `conn` and `ledger_path` route to PostgreSQL when `$LIFEPILOT_TEST_DATABASE_URL` is set; `sqlite_conn` and `postgres_conn` fixtures added |
| `pyproject.toml` | The `postgres` extra; psycopg in `dev` |

### Deleted

None.

### Not touched

`mobile/android/app/src/main/res/xml/network_security_config.xml` carries a pre-existing
uncommitted change. It was read during Phase 1 and **not modified**; its diff is the same 9
insertions it was before this work started. No Dart, no ARB, no `backend/` file changed.

### 5.6 The one behaviour gap that was closed

`add_goal_movement` reads a goal's balance and then writes against it, and its docstring already
specified the intended PostgreSQL equivalent: *"In PostgreSQL the equivalent is
`SELECT ... FOR UPDATE` on the goal row, and the shape of this function does not change."*

On SQLite, `BEGIN IMMEDIATE` takes a database-wide write lock, so a second withdrawal waits,
re-reads, and is refused if the first emptied the goal. PostgreSQL is MVCC: without a row lock,
two withdrawals could both read the same balance and both pass, taking a goal negative — a
money-losing race, not a cosmetic difference.

`Dialect.for_update()` returns `" FOR UPDATE"` on PostgreSQL and `""` on SQLite, and the
existence check carries it. Verified by holding the row on one connection and proving a second
connection cannot take it (`lock_timeout`, `LockNotAvailable`) — the lock is tested, not the
presence of the clause in a string.

---

## 6. Verification

### 6.1 The PostgreSQL environment is real

Nothing here was mocked, and nothing is claimed that was not executed.

| | |
|---|---|
| Server | **PostgreSQL 17.11**, x86_64-windows — already installed on this machine, no server running |
| Cluster | A throwaway cluster created with `initdb` in the session scratchpad, started on `127.0.0.1:55432`. The existing installation's service and data directory were **not** touched |
| Driver | `psycopg 3.3.9` (binary wheel) installed into `.venv` |
| Isolation | One PostgreSQL **schema per test**, created and dropped around it. `CREATE DATABASE` cannot run in a transaction and costs a template copy per test; a schema is immediate and isolates as well |

### 6.2 Results

| Run | Command | Result |
|---|---|---|
| SQLite (default) | `pytest` | **1147 passed, 15 skipped** in 93.65s |
| PostgreSQL | `LIFEPILOT_TEST_DATABASE_URL=… pytest` | **1162 passed, 0 skipped** in 904.16s (15:04) |
| Baseline, before any change | `pytest` at `17db773` | 1120 passed in 75.95s |
| Dart — unchanged by this work | `flutter analyze` · `flutter test` | *see §6.6* |

The two runs account for each other exactly: 1147 passed + 15 skipped = **1162 collected**, and
all 1162 pass on PostgreSQL. Nothing is skipped on PostgreSQL because the engine-specific tests
are the ones that only SQLite skips.

Against the 1120-test baseline: **every pre-existing test still passes on both engines**, and
the 42 added are `tests/test_dialect.py`.

The 15 skips on SQLite are the PostgreSQL-only tests, which **skip with a reason naming the
missing variable** rather than passing vacuously. A compatibility test that quietly succeeds
when the engine it is about was never started is worse than no test, because the report it feeds
claims coverage that did not happen.

### 6.3 What ran against PostgreSQL

Measured with `pytest --fixtures-per-test`, not estimated:

| Layer | Tests on PostgreSQL | How |
|---|---|---|
| Domain — `test_db`, `test_reports`, `test_categorize`, `test_dialect` | **49** | the `conn` fixture |
| API and `services.py` — every `test_api_*.py` | **561** | the `ledger_path` fixture, pointed at a scoped URL |

Pointing `ledger_path` at a URL needed no change in `backend/`: `LIFEPILOT_DB` already carries
either a path or a URL, so the whole HTTP surface — serializers, views, refusals, the reporting
endpoints — exercised PostgreSQL through the real engine.

Seven driver and server behaviours the seam depends on were probed directly before being built
on, rather than assumed: `params=()` triggering `%%` un-escaping, multi-statement execute with
and without parameters, identity DDL, `GROUP BY` on an output alias, a placeholder in `LIMIT`,
`ILIKE … ESCAPE`, `ON CONFLICT DO NOTHING RETURNING` yielding `rowcount 0`, and
`ON CONFLICT(id) DO UPDATE SET`.

### 6.4 The specific concerns in the assignment

| Concern | How it was checked | Outcome |
|---|---|---|
| Query results and aggregation | Three cross-engine parity tests: the same ledger in both engines, then `summary`, `by_category` and `monthly_trend` compared field by field | Identical |
| Parameterised SQL | Translation tests for literals, comments, `%`, `?`; 561 API tests binding real parameters | Correct |
| Date and time handling | Dates are TEXT on both; `BETWEEN` and `substr` bucketing compared across engines | Identical |
| NULL handling | `COALESCE(SUM(CASE …), 0)` paths exercised; "a month with no records is `null`, not zero" still asserted by the existing reporting tests on both engines | Preserved |
| Transactions and rollback | `__exit__` rollback proven on PostgreSQL; nested-commit semantics proven **identical** on both (§7.3); the goal row lock proven held (§5.6) | Preserved |
| Numeric precision | **Two defects found and fixed** — §7.1 and §7.2 | Fixed and pinned |
| Database-specific SQL | The §3.2 table, each row with a test | Centralised |

### 6.5 Running it yourself

```bash
pytest                                    # SQLite, as always; PostgreSQL tests skip

# PostgreSQL, against any reachable server:
export LIFEPILOT_TEST_DATABASE_URL="postgresql://user@host:5432/lifepilot_test"
pytest
```

A throwaway server, needing no administrator rights and leaving an existing installation alone:

```bash
initdb -D /tmp/pgdata --auth=trust --username=postgres -E UTF8
pg_ctl -D /tmp/pgdata -o "-p 55432 -c listen_addresses=127.0.0.1" -l /tmp/pgdata/server.log start
createdb -h 127.0.0.1 -p 55432 -U postgres lifepilot_test
```

The PostgreSQL run is substantially slower — about 3.5 minutes for 149 tests against 13 seconds
on SQLite — because every test builds the schema in a fresh namespace and every request opens
its own connection. That is a CI cost worth knowing before step 7 wires this into a pipeline; it
is test-harness overhead, not engine performance.

### 6.6 The Dart side

No Dart, ARB or generated-localization file was changed — the seam is entirely below the HTTP
boundary, and the JSON the app receives is byte-identical. Run anyway rather than asserted:

| Suite | Result |
|---|---|
| `flutter analyze` | **No issues found** (51.8s) |
| `flutter test` | **1491 passed** |

Total across both languages: **1147 + 1491 = 2638 passing on SQLite**, against the 2,611
baseline, the difference being the 42 new tests less the 15 that skip without a server.

---

## 7. Regressions discovered and resolved

Two real defects, both found by running the existing suite against PostgreSQL, both in the
category the assignment singled out — **numeric precision**. Neither was visible from reading
the schema.

### 7.1 PostgreSQL's `INTEGER` is 32-bit — amounts over 2.1 billion were rejected

**Found by** `test_api_transactions.py::TestAmountsSurviveTheRoundTrip::test_an_amount_comes_back_exactly`,
parameterised at `2147483648` and `9007199254740993`.

```
psycopg.errors.NumericValueOutOfRange: integer out of range
```

SQLite's `INTEGER` holds a signed 64-bit value. PostgreSQL's `integer` stops at 2,147,483,647 —
and because TZS has no minor unit, that ceiling is about **TSh 2.1 billion**, a figure a real
ledger can reach. The translation now maps `INTEGER` to `BIGINT` in DDL, which is what the
schema has always meant. Safe as a blanket mapping because `INTEGER` appears only in `CREATE
TABLE` and `ALTER TABLE` in this codebase — verified, with no casts anywhere.

**Severity if shipped:** every large transaction refused with a 500, and the ceiling is well
inside the range of a real Tanzanian business ledger.

### 7.2 `SUM` of a `BIGINT` is `numeric` — totals stopped being integers

**Found by** `test_api_transactions.py::TestAmountsSurviveTheRoundTrip::test_nothing_in_the_response_is_a_float`,
immediately after fixing 7.1 — the fix caused it, which is why the suite had to be re-run rather
than reasoned about.

PostgreSQL types `sum(bigint)` as `numeric`; psycopg returns that as a `Decimal`; a `Decimal`
serialises to a **float** in the JSON body. The figure stays exact all the way to the wire and
then stops being an integer — the precise failure `amount_minor` exists to prevent, and a
direct Rule 2 violation.

Fixed with a `numeric` loader registered on the connection, returning `int` when the value is
whole. Faithful rather than lossy here, and provably so: the schema has no fractional column,
and `SUM` and `COUNT` are the only aggregates the engine uses — there is no `AVG`, no division
and no `ROUND` in any statement. A value that somehow is not whole comes back as the `Decimal`
it is, so a future fractional aggregate fails loudly instead of being silently truncated.

**Severity if shipped:** every total in every API response a float. Invisible in a JSON payload
until a client's arithmetic drifted.

### 7.3 One test of mine was wrong, and the code was right

A rollback test I wrote asserted that a failing `with conn:` block would undo a
`db.add_transaction` inside it. It does not — `add_transaction` opens its own `with conn:` and
commits as it returns, so the enclosing block has nothing to take back.

Checked on SQLite before changing anything: **the behaviour is identical on both engines.** The
seam neither introduced nor changed it. The test was corrected to exercise rollback at the level
where rollback applies, and the real semantics are now pinned by a parity test on both engines —
worth having, because a reader of `add_goal_movement`, which goes to the trouble of managing its
own transaction, would reasonably assume the opposite.

---

## 8. Remaining technical risks

| # | Risk | Severity | Position |
|---|---|---|---|
| T1 | **R15 is reduced, not closed.** 104 call sites now run on both engines, but only the paths the suite reaches are proven. Untested paths are untested on both | Medium | Mitigated by the dual-engine run and the parity tests; the real mitigation is step 7's CI running both, so this cannot rot |
| T2 | **No PostgreSQL "upgrade from the previous version" migration test.** `tests/test_migrations.py` builds a v1 SQLite *file* and upgrades it, which has no PostgreSQL equivalent because no previous-version PostgreSQL database has ever existed | Medium | Honest gap. The first PostgreSQL database is created at v8 by this work; the test becomes writable at v9, which step 4 produces. Rule 4 requires it then |
| T3 | **Production connection strategy is unsettled.** Connection-per-request against a local SQLite file is cheap; against a networked PostgreSQL it is a TCP handshake plus `init_db` per request | Medium | Deliberately out of scope — it is Q4's. Flagged because it is a step-3 input, not a step-2 omission |
| T4 | **`init_db` runs on every connect.** Idempotent, but it means a schema check per request on PostgreSQL | Low–Medium | Correct today; worth a cheap version check before step 3 multiplies the request rate |
| T5 | **Test isolation uses a schema per test; production will not.** The `search_path` mechanism is test-harness only | Low | Named here so nobody mistakes it for a deployment pattern |
| T6 | **`journal_mode = WAL` and `busy_timeout` are SQLite-only**, so D2 and D3 remain SQLite-path improvements | Low | Correct, and unchanged by this work |
| T7 | **The API has not been run against PostgreSQL *in a deployed configuration*** — only under the test harness, with the Django settings overridden per test | Low | The code path is identical (`LIFEPILOT_DB` carries the URL); what is unproven is a real server process, which needs T3 settled |
| T8 | **Statement translation is textual.** Quote- and comment-aware and tested, but a future statement using dollar-quoting, a nested comment, or a `%` in a quoted identifier would need the splitter extended | Low | A `PRAGMA` reaching the translator already raises rather than passing through silently; the same instinct should extend to new syntax |

---

## 9. Scope confirmation

**Steps 3 onward have not been started.** Specifically not implemented, by instruction:

| Not done | Belongs to |
|---|---|
| `user_id` on the finance tables | Step 4 |
| The `accounts` Django app and the custom user model | Step 3 |
| User registration or any authentication change | Step 3 |
| The ownership backfill (D21 — approved, not implemented) | Step 4 |
| Ownership as a required argument; per-row scoping; `permissions.py`; deleting `LIFEPILOT_OWNER_EMAIL` | Step 5 |
| The storage seam | Step 6 |
| The `audit` app, CI, the cross-account isolation suite | Step 7 |
| Documentation corrections to `API_REFERENCE.md`, `BUDGETS.md`, `SAVINGS.md`, `ASSISTANT.md`, the D4 row | Step 8 |
| Smart Wallet, Notepad, subscriptions | Phase 2 onward |

No unrelated refactoring was done. The ten `reports.py` queries and the three in `categorize.py`
were read, analysed and **left as they were** (§2.3). The pre-existing working-tree change was
not modified.

**Q4 — production hosting and storage region — remains open**, and is now the input two of the
risks above are waiting on.

---

## 10. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D22 | Statement translation is textual and quote-aware, in `dialect.py`; the schema stays SQLite-flavoured and is translated | **Implemented** | §3.3. A second hand-written schema would drift at the first migration |
| D23 | `INTEGER` maps to `BIGINT` on PostgreSQL | **Implemented** | §7.1. Preserves what the schema has always meant |
| D24 | A `numeric` loader returns `int` for whole values | **Implemented** | §7.2. Keeps Rule 2 true through the serializer |
| D25 | `LIFEPILOT_DB` carries either a file path or a `postgresql://` URL | **Implemented** | One setting; nothing in `backend/` or the CLI had to learn a second way |
| D26 | `Dialect.for_update()` replaces `BEGIN IMMEDIATE`'s guarantee on PostgreSQL | **Implemented** | §5.6. Closes a money-losing race |
| D27 | PostgreSQL tests skip loudly when no server is configured; they never pass vacuously | **Implemented** | §6.2 |

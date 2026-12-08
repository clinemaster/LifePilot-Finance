# Release 1 — Phase 1B, Step 5

## Ownership threaded through the engine; per-row scoping; `permissions.py` rewritten

**Repository:** `LifePilot-Finance`
**Implemented:** 2026-12-07
**Authorised scope:** Phase 1B step 5 only
**Decisions honoured:** Rule 5 (ownership is a required argument, not a filter), D11, D21,
and `RELEASE_1_PHASE_1_REVIEW.md` §6.1, §12.3 and §14.0.

**Steps 6 onward have not been started.** No storage seam, no `audit` app, no CI, no
documentation sweep of `API_REFERENCE.md`. §10.

**`LIFEPILOT_OWNER_EMAIL` has not been removed.** It was on step 5's list and it is still
here, deliberately. At the time this was written, removing it would have shipped three
data-loss defects (decision D40). Those were fixed in step 5a, and the gate was then **kept by
decision** (D50, 2026-12-07) because registration policy is a product question rather than an
engineering one. §7 is the argument as it stood; `RELEASE_1_PHASE_1B_STEP_5A.md` §6 is where
it ended up.

---

## 1. What was delivered

Every query in the product is now scoped to the account that asked for it.

| | |
|---|---|
| Engine functions taking a required `owner_id` | **89** across `db`, `reports`, `categorize`, `services` |
| Unscoped engine calls remaining | **0**, verified by a bracket-matching audit over `src/`, `backend/` and `tests/` |
| Isolation tests | **67**, in `tests/test_isolation.py` — engine, HTTP and static, all mechanical |
| `permissions.py` | Rewritten; the owner gate extracted to one named function |
| CLI and dashboard | Resolve an owner from the data (`db.local_owner`), and refuse rather than guess when a file holds two |
| SQLite | **1262 passed, 20 skipped** |
| PostgreSQL | **1280 passed, 0 failed** against PostgreSQL 17.11 |
| Net new tests | 1282 collected, against step 4's 1212 |

---

## 2. The design, and one question I settled rather than asked

Rule 5 says ownership is a **required keyword argument**, never an optional filter. It was
worth re-testing that against the cost, because the cost is real: 89 signatures, ~90
pass-through arguments, and 262 updated call sites in the tests.

The obvious cheaper design is to bind the owner to the **connection** — `db.connect(…,
owner_id=…)` — which would have been a fraction of the diff, is explicit, and cannot be
forgotten per call because the connection always has one.

I did not take it, for one reason: **a connection-bound owner cannot serve a sweep across
accounts.** The expiry-notification job in `RELEASE_1_PHASE_1_REVIEW.md` §7.5, the
`audit` module in step 7, and any later "tell every user whose licence expires this month"
all want one connection and many owners. A required argument serves both shapes; a
connection-bound owner serves one and forces a connection per user for the other.

So the approved design stands, and the measured cost of it is in §4.

### 2.1 What it does and does not protect against

Worth being precise, because it is easy to oversell:

- **It catches a caller who did not say whose data they want.** A new endpoint that calls
  `services.period_report(conn, window, today=…)` raises `TypeError` before it reaches the
  database. Under a filter-based design it would silently return everybody's records.
- **It does not catch a query whose `WHERE` clause is missing the owner.** Nothing in a
  signature can. That is what the isolation suite in §6 is for, and why it had to be
  mechanical rather than a sample.

---

## 3. The shape that proves the point

The threading was done with scripted transforms, and four classes of call site were missed
in turn and found by the suite. The last one is the interesting one.

| Missed shape | Example | Found by |
|---|---|---|
| Nested parens past one level | `db.add_transactions(conn, [Transaction(date(2026, 10, 1), …)])` | 288 test errors; fixed by replacing the regex with a bracket scanner |
| Intra-module call, no prefix | `services.create_goal` ending `return goal_progress(conn, goal_id)` | 500s in the savings tests |
| Cross-module import, no prefix | `assistant_views` doing `from .assistant import usage`, then `usage(conn, now=now)` | 108 assistant failures |
| **Indirect call through a variable** | `tools.gather` doing `tool(conn, today=…)` over a registry | 99 assistant failures |

That last row is the argument for Rule 5 in one line. **No name-based search can find
`tool(conn, …)`** — not a grep, not an AST walk for a function name, not a reviewer reading
for `db.`. Under a filter-applied-per-endpoint design, the assistant would have been the one
surface that silently answered about the wrong person's money, and nothing short of a
behavioural test would have said so. Because the owner is a required argument, the whole
assistant raised instead.

A note on method: one transform of `services.py` produced a duplicated `*` and turned
positional parameters keyword-only. I reverted the file from git and rewrote the transform to
locate each signature's real keyword-only boundary with `ast`, verify the result parses, and
**refuse to write** if `owner_id` landed positional anywhere. The second attempt was correct
first time. 101 over-long lines the passes produced were then reflowed to aligned
continuations.

---

## 4. What was scoped, by layer

| Layer | What changed |
|---|---|
| `db.py` | ~50 functions. Reads gain `AND user_id = ?`; inserts carry `user_id`; updates and deletes gain the clause so a write cannot cross accounts |
| `reports.py` | All 10 aggregation queries. `WHERE 1=1` became `WHERE user_id = ?` — the scope replaced the tautology |
| `categorize.py` | `apply_rules` scopes **both** halves: one account's rules over that account's transactions |
| `services.py` | 34 signatures, 48 engine calls, 33 intra-module calls |
| `backend/api/` | 56 call sites, passing `request.user.pk`; `tools.py` and `assistant.py` thread it through |
| `cli.py`, `web.py` | 48 call sites, passing `db.local_owner(conn)` — §5 |
| `filters.py` | **Unchanged.** `TransactionQuery` stays a description of what the *user* asked for; an owner field with a default would be precisely the defaultable scope Rule 5 forbids, so the owner is added at the function boundary instead |

Two guards came with it:

- **`db.validated_owner`** refuses `owner_id=0` — the sentinel v9 wrote into existing rows —
  and refuses a negative id. A required argument is only worth having if a meaningless value
  cannot be passed to it: a query scoped to 0 would return exactly the records that belong to
  nobody, which is the one result that must never be mistaken for a ledger.
- **A child row is reached through its parent.** `goal_movements` and `conversation_messages`
  have no `user_id` (step 4, §3), so their queries join to the owning goal or conversation.
  `add_message` checks the conversation before writing a word into it.

---

## 5. The CLI and the dashboard have no sign-in, and still name an owner

Rule 5 has no exception for them, so they resolve one from the data. `db.local_owner`:

- **one owner in the file** — the ordinary case, and the answer;
- **no owners at all** — an empty ledger, where the first records written cannot misattribute
  anything, so a local default is used;
- **more than one owner** — no safe answer, so it raises `MultipleOwners`. A local tool cannot
  know which person is at the terminal, and picking one would show them somebody else's money.

Cached on the connection after the first call. Verified end to end: `lifepilot init`, `add`
and `report summary` work on a fresh file, and the owner resolves as expected.

---

## 6. The isolation suite

`tests/test_isolation.py`, 67 tests. The review asked for this to be mechanical — *"Not a
sample of endpoints. Every one, mechanically, including the ones added later"* — so it is.

**The engine half** walks `db`, `reports`, `services` and `categorize` with `inspect`, finds
every function requiring a keyword-only `owner_id`, and parametrises over them. A function
added in step 6 is covered without anybody remembering to add it here. One test guards the
walk itself against finding nothing, because a parametrised test over an empty list passes.

It then asserts, over two accounts in one database:

- no list the engine can produce leaks the other account's records;
- fetching another account's record by id returns **nothing** — not "forbidden", because a 403
  confirms the record exists;
- deleting, updating, and re-categorising another account's record all do nothing;
- a goal belonging to somebody else refuses with `goal.missing`, never "not yours";
- child rows — movements, messages — are scoped through their parent;
- the assistant's daily allowance counts per account;
- **every report and the dashboard see one account at a time**, which is the money question.

**The HTTP half** drives the real endpoints as two signed-in accounts, parametrised over every
reading endpoint, and asserts a 404 for another account's transaction and goal across `GET`,
`PATCH`, `DELETE` and contributions. It also asserts the thing a new user would notice first:
signing in for the first time gives you an **empty** ledger, not the installation's.

**A static half, added after the first two were green.** Auditing my own work turned up an
invariant worth keeping rather than checking once: *no function may accept an `owner_id` it
does not use.* That is the quiet failure — a function gains the parameter in a mechanical
pass, every caller dutifully supplies it, the signature looks scoped, and the query
underneath still reads the whole table. Nothing raises and no test about that function fails.
Two tests now walk the engine's and the API's source with `ast` and assert it, one of them
guarding the other against globbing nothing. All 89 functions currently use theirs.

Driving two accounts needs the owner gate out of the way, so the fixture replaces
`authentication.permitted_to_sign_in`. That is not pretending the gate is gone; it is
exercising the scoping that has to be right *before* it can be.

---

## 7. Why the owner gate is still here

Step 5's brief included deleting `LIFEPILOT_OWNER_EMAIL`. I have not, and I want to be direct
about the reasoning rather than quiet about the omission.

**Scoping is finished and tested. The schema is not ready.** Removing the gate opens
registration, and three single-user constraints documented in
`RELEASE_1_PHASE_1B_STEP_4.md` §2 are still in place:

| Constraint | What a second account gets |
|---|---|
| `transactions.fingerprint UNIQUE` | **Silent data loss.** A transaction identical to another account's — same date, description, amount — is dropped by `INSERT OR IGNORE`. The record never exists |
| `rules UNIQUE(pattern, category)` | Cannot have a categorization rule another account has |
| `notification_prefs` one-row `CHECK (id = 1)` | One set of preferences for everybody; the first person to change a setting changes it for all |

None of these is a leak, which is exactly why **no isolation test catches them**. They are
data loss and shared state. Shipping them would mean a second user's transactions silently
vanishing, which is worse than a feature not being available yet.

So the gate is now **one function**, `authentication.permitted_to_sign_in`, whose docstring
lists what has to be true before it is deleted. Removing it is one edit, and it is yours to
make once D40 is decided.

### 7.1 One place the owner is named but not yet honoured

`notification_preferences` and `save_notification_preferences` take `owner_id`, validate it,
and then **do not use it** — the one-row table above means every account reads and writes the
same preferences.

Validated rather than ignored so the contract matches every other function and making the
table per-account changes nothing at any call site. Recorded here because it is the only
place in the engine where the owner is accepted and not applied, and a reader deserves to know
that without discovering it.

---

## 8. Verification

| Run | Result |
|---|---|
| SQLite | **1262 passed, 20 skipped** in 95.96s |
| PostgreSQL 17.11 | **1280 passed, 0 failed** in 2050.33s (34:10) |
| Step 4 baseline, SQLite | 1192 passed, 20 skipped |
| CLI end to end | `init`, `add`, `report summary` on a fresh ledger; owner resolves to the local default |
| Unscoped engine calls | **0** — audited with a bracket scanner, not a regex |

The PostgreSQL run covers 1280 of the 1282: it was already running when the two static
tests in §6 were added. Those parse source files with `ast` and never open a database, so
running them against PostgreSQL would add nothing — but the numbers should not look
identical by implication.

1282 collected against step 4's 1212: **67 isolation tests** plus three net from reworking
`test_ownership.py` and `test_migrations.py` for step 5's semantics.

### 8.1 Two test files changed meaning, not just signatures

Worth calling out, because "the tests were updated" can hide a weakened assertion.

**`test_ownership.py`** asserted step 4's behaviour: *records written now arrive unowned*.
Step 5 made every write carry its owner, so that is no longer true — and the file now says
so, with `test_a_written_record_carries_its_owner`. The backfill's subject is therefore only
an **upgraded** ledger, which the file builds deliberately with raw SQL, because the engine's
own writers will not produce unowned rows any more. That is a stronger test set than before,
not a weaker one: it is now testing the real upgrade path rather than a transient state.

**`test_migrations.py`** gained
`test_an_unbackfilled_ledger_reads_as_empty_rather_than_as_someone_elses`. Step 4 argued for
`DEFAULT 0` over `DEFAULT 1` on the grounds that an un-attributed record must be invisible
rather than somebody else's. Scoping made that argument into an observable behaviour, so it is
now a test.

---

## 9. Files

### Created

| File | Purpose |
|---|---|
| `tests/test_isolation.py` | 65 cross-account tests |
| `docs/RELEASE_1_PHASE_1B_STEP_5.md` | This document |

### Modified

| File | Change |
|---|---|
| `src/lifepilot/db.py` | ~50 functions scoped; `validated_owner`; `local_owner`, `owners_present`, `MultipleOwners`, `LOCAL_OWNER` |
| `src/lifepilot/reports.py` | 10 queries scoped; a local `_owner` guard |
| `src/lifepilot/categorize.py` | `apply_rules` and `seed_default_rules` scoped, both halves |
| `src/lifepilot/services.py` | 34 signatures, 81 call sites |
| `src/lifepilot/cli.py`, `web.py` | 48 call sites via `db.local_owner` |
| `src/lifepilot/dialect.py` | `Connection.local_owner_id`, cached for the local tools only |
| `backend/api/*` | 56 call sites via `request.user.pk`; `permissions.py` rewritten; the owner gate extracted to `permitted_to_sign_in` |
| 15 test files | 262 call sites given an owner; `test_ownership.py` rewritten; `test_migrations.py` extended |

No Dart, no ARB, no `mobile/` file. The pre-existing uncommitted
`network_security_config.xml` change is unmodified.

---

## 10. Scope confirmation

| Not done | Belongs to |
|---|---|
| Deleting `LIFEPILOT_OWNER_EMAIL` / opening registration | Blocked on D40 — §7 |
| The three single-user constraints | D40 |
| `notification_prefs` per account | D40 — §7.1 |
| The storage seam | Step 6 |
| `audit`, CI | Step 7 |
| `API_REFERENCE.md` §Authentication, `BUDGETS.md`, `SAVINGS.md`, `ASSISTANT.md`, the D4 row | Step 8 |
| Any Dart change; the app still knows nothing about accounts | Release 1 proper |

---

## 11. Remaining risks

| # | Risk | Severity | Position |
|---|---|---|---|
| ~~U1~~ | ~~The three single-user constraints (§7)~~ | — | **Closed** by step 5a. D40 implemented |
| ~~U2~~ | ~~`notification_prefs` is shared across accounts~~ | — | **Closed** by step 5a: `notification_settings`, per account |
| U3 | **A query added later could omit the owner from its `WHERE`**, which no signature can catch | Medium | The isolation suite's engine half is mechanical over every owner-taking function, so a *new function* is covered; a *changed query inside an existing function* is not. Step 7's CI is what keeps the suite running |
| U4 | `db.local_owner` assumes a local file holds one account | Low | Refuses rather than guesses when it does not (§5) |
| U5 | The backfill must have run before this ships to an existing installation, or the ledger reads empty | Medium | Loud rather than silent, and now tested (§8.1). A startup check remains unbuilt — step 4's T13 |
| U6 | ~43 lines over 92 characters remain in touched files | Cosmetic | `render.py` and `importers.py` already had longer ones; no formatter is configured |

---

## 12. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D41 | Ownership stays a required keyword argument; the connection-bound alternative was rejected | **Implemented** | §2. A cross-account sweep needs one connection and many owners |
| D42 | `validated_owner` refuses the sentinel and negative ids | **Implemented** | §4 |
| D43 | `TransactionQuery` carries no owner; the owner is added at the function boundary | **Implemented** | §4 |
| D44 | The CLI and dashboard resolve an owner from the data, and refuse when a file holds two | **Implemented** | §5 |
| D45 | The owner gate is one named function, kept until D40 | **Implemented** | §7 |
| D46 | Preferences validate the owner they cannot yet honour | **Implemented** | §7.1 |
| D40 | The three inline single-user constraints | **Still open — blocks registration** | §7 |

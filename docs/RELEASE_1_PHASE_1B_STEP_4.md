# Release 1 — Phase 1B, Step 4

## `user_id` on the finance tables, additively, backfilled

**Repository:** `LifePilot-Finance`
**Implemented:** 2026-12-07
**Authorised scope:** Phase 1B step 4 only
**Decisions honoured:** D21 (backfill to the account matching `LIFEPILOT_OWNER_EMAIL`),
Rule 4 (additive and versioned), and the sequencing in `RELEASE_1_PHASE_1_REVIEW.md` §14.0 —
step 4 after step 3, before step 5.

**Step 5 onward has not been started.** No ownership threaded through `services.py`, no per-row
scoping in the views, no `permissions.py` rewrite, `LIFEPILOT_OWNER_EMAIL` not removed. §9.

---

## 1. What was delivered

Migration **v9**: every table that owns records gained `user_id`, and the command that
attributes an existing ledger to the account that owns it.

| | |
|---|---|
| Schema version | 8 → **9** |
| Tables given `user_id` | 6 — `transactions`, `rules`, `budget_plans`, `savings_goals`, `conversations`, `notifications` |
| Backfill | `python manage.py backfill_ownership` (`--dry-run`, `--email`) |
| Rule 4 | Held: six `ADD COLUMN`s with defaults, six new indexes, two index replacements. No table rebuilt, nothing renamed, no row's existing columns changed |
| Risk **T2 closed** | There is now a PostgreSQL "upgrade from an earlier version" migration test — §7.2 |
| Defect found by the suite | 1, in my own migration — §6 |
| New tests | 29 added, 1 removed (net +28) |
| SQLite | **1192 passed, 20 skipped** |
| PostgreSQL | **1212 passed, 0 failed** against PostgreSQL 17.11 |

---

## 2. The most important thing in this step is a finding, not a column

Adding the column was straightforward. Reading the schema closely enough to add it turned up
something that matters more: **six uniqueness constraints in the engine schema say nothing
about who owns the row.** Three of them cannot be fixed additively, and all three will cause
real defects the moment a second account is admitted.

| Constraint | Table | What happens with two accounts | Fixed here? |
|---|---|---|---|
| `fingerprint TEXT NOT NULL UNIQUE` | `transactions` | **Data loss.** Imports de-duplicate on this. User B records a transaction identical to one of user A's — same date, description, amount, account, currency — and `INSERT OR IGNORE` silently drops it. B's record simply never exists | **No** |
| `UNIQUE(pattern, category)` | `rules` | User B cannot have a categorization rule user A already has. Silently ignored, same mechanism | **No** |
| `id INTEGER PRIMARY KEY CHECK (id = 1)` | `notification_prefs` | One preferences row for the whole installation. The first person to change a setting changes it for everybody | **No** |
| `idx_budget_plan_unique` on (kind, category, month, currency) | `budget_plans` | Two people could not both have a November food budget | **Yes** — §4 |
| `idx_notification_key` on (key) | `notifications` | Two people could not both receive the same notification | **Yes** — §4 |
| `category TEXT PRIMARY KEY` | `budgets` | Nothing — the table is dead (§3) | n/a |

The two that were fixed are *indexes*, created by earlier migrations. The three that were not
are **inline table constraints**, declared in `CREATE TABLE`. Neither SQLite nor a Rule
4-compliant migration can remove one: Rule 4's own text prescribes the remedy —
*"A migration that cannot be written that way needs a new table and a copy, not an exception
to the rule."* That is what v3 did when `budget_plans` superseded `budgets`.

**This is blocking work for step 5, and it is not step 4's scope.** Three options, for a
decision rather than a recommendation I make alone:

1. **New tables and copies**, per Rule 4 — `transactions_v2`, `rules_v2`,
   `notification_prefs_by_user`. Correct, and the largest of the three: `transactions` is the
   core table and every query in `reports.py` names it.
2. **Change what the fingerprint is computed from** rather than the constraint. `fingerprint()`
   already folds the currency in *only when there is one*, precisely so that fingerprints
   written before currencies existed still match. The same trick works for the owner — and the
   same caveat applies: a row whose stored fingerprint predates the change will not match a
   recomputed one, so a re-import of an already-imported file would insert everything twice.
   This handles `transactions` only; `rules` and `notification_prefs` still need option 1.
3. **Defer, and keep the owner gate.** Entirely safe, and it means registration cannot open.

My recommendation is **1 for `rules` and `notification_prefs`** (both small, both low-traffic)
and **a decision on 2 vs 1 for `transactions`** taken with eyes open, because the de-duplication
semantics are the part users would feel. None of it belongs in step 4.

---

## 3. Which tables, and which not

**Six carry an owner directly.** `transactions`, `rules`, `budget_plans`, `savings_goals`,
`conversations`, `notifications`.

**Two do not, deliberately.** `goal_movements` and `conversation_messages` reach their owner
through their parent, which already has `ON DELETE CASCADE` keeping them attached.
`RELEASE_1_PHASE_1_REVIEW.md` §7.1 called this: one join to get wrong instead of three.

**One gets nothing because it is dead.** `budgets` — the original standing-limits table — is
read by nothing. `set_budget` and `list_budgets` both work on `budget_plans`, which superseded
it in v3; the only surviving reference to `budgets` anywhere is that migration's own copy-out.
It stays in the schema because Rule 4 forbids dropping a table that holds someone's data, not
because anything uses it. Giving a dead table an owner column would be noise, and a test now
asserts it has none and still has its row.

**`notification_prefs` gets nothing because it cannot** — §2.

---

## 4. The sentinel: why the default is 0 and not 1

`user_id INTEGER NOT NULL DEFAULT 0`, where 0 means "not attributed to anybody yet".

The tempting alternative is `DEFAULT 1`, on the reasoning that the owner is the first account
and the first account is id 1 — which is true in a fresh deployment and is the kind of
assumption that holds right up until it doesn't. If the owner's account id is anything else,
every existing record is attributed to whoever *does* hold id 1, and step 5's scoping then
shows one person another person's ledger.

**A sentinel cannot leak.** No account has id 0, so the worst an un-backfilled row can do is
be invisible — which is loud, obvious and recoverable. Misattribution is silent and is a
privacy breach. The asymmetry decides it.

Nothing is invisible *today*, because nothing is scoped yet: the engine still reads every row
regardless of `user_id`. The sentinel only bites at step 5, which is why the backfill having
run is a documented precondition for it.

`assign_owner` refuses an `owner_id` of 0 outright, so the sentinel can never become an owner
by accident.

### 4.1 The two unique indexes

`idx_budget_plan_unique` and `idx_notification_key` were replaced by `…_owner` versions leading
with `user_id`.

Dropping and recreating an **index** destroys no data and is reversible, which is not what Rule
4's "no DROP" is about — that clause is about tables and columns, the things that hold
somebody's records. Today, with one account, the replacements behave identically to the
originals; without them, step 5 would guarantee collisions between accounts.

---

## 5. The backfill

```bash
python manage.py backfill_ownership --dry-run   # report, change nothing
python manage.py backfill_ownership             # assign
python manage.py backfill_ownership --email …   # a different owner
```

**Why a command and not part of the migration.** The owner is identified by an email address in
Django's settings, and the engine's migration runner can read neither Django's settings nor
Django's tables: `src/lifepilot/` is framework-free (Rule 3), and the CLI and the dashboard run
on installations where Django is not present at all. A migration reaching for `accounts_user`
would fail on exactly the installation that has no accounts app — and would still have to guess
which account was the owner.

So the migration states the question (`user_id = 0`) and the command answers it, in the one
place that can see both halves. **This is a refinement of D21's wording** — "backfilled at
migration time" is not available to a framework-free engine — not of its intent.

The SQL itself stays in the engine (`db.count_unassigned`, `db.assign_owner`), so the command
is orchestration only and the layering is unchanged.

Three properties, each tested:

- **Idempotent.** Only rows at the sentinel are touched, so a second run reports nothing to do.
- **It can never transfer.** An owned record is never moved, whichever owner is passed. A
  backfill that could move an owned record is not a backfill.
- **It creates the owner account if there is none.** A server migration cannot be made to wait
  for someone to sign in on a phone first, and this is the same account the static-token path
  would create on first use.

### 5.1 One operational consequence worth stating plainly

**Between step 4 and step 5, every new record is written unowned.** `add_transaction` does not
set `user_id` yet — that is step 5's job. So the backfill is not a one-time migration task: it
has to run again immediately before scoping is switched on, or the records written in between
belong to nobody and vanish. There is a test asserting this is the current behaviour rather
than leaving it as a surprise.

---

## 6. A defect the existing suite found in my migration

`tests/test_api_notifications.py::test_an_upgraded_database_is_made_private` failed with:

```
sqlite3.OperationalError: duplicate column name: user_id
```

That test rewinds the version stamp and reconnects, to check that v8's privacy default is
applied on upgrade. Rewinding makes v9 run a second time — and my `ALTER TABLE ADD COLUMN` was
not safe to run twice.

**This is not a test artefact. It is the runner's documented contract.** `db.migrate` stamps a
version only *after* its step has committed, specifically so that an interrupted migration is
retried rather than skipped. A process dying between the `ALTER` committing and the stamp being
written would therefore retry v9, hit "duplicate column", and leave the database **stuck at
version 8 permanently** — every subsequent connection failing the same way.

Fixed by checking first, which needed a new dialect method: SQLite answers "what columns does
this table have" with `PRAGMA table_info` and PostgreSQL with `information_schema`, so
`Dialect.table_columns` holds the difference. v9 now skips a table that already has the column.

A test simulates the interruption the way it would actually present — column added, stamp not
written — and asserts both that the retry succeeds and that ownership already assigned survives
it.

Worth noting that this hazard is not unique to v9: `_to_v2` adds columns the same way and would
fail the same retry. I have not changed it — it is outside this step and has been in place for
seven versions — but it is the same latent bug, recorded in §8 as T9.

---

## 7. Verification

| Run | Result |
|---|---|
| SQLite | **1192 passed, 20 skipped** in 136.49s |
| PostgreSQL 17.11 | **1212 passed, 0 failed** in 2781.84s (46:21) |
| Step 3 baseline, SQLite | 1169 passed, 15 skipped |
| Backfill, end to end on a real ledger | dry-run → assign → idempotent second run, all as documented |

The two runs account for each other exactly: 1192 passed + 20 skipped = **1212 collected**, and all 1212 pass on PostgreSQL.

The PostgreSQL run took **46 minutes**, against 15 at step 2. That is risk S4 arriving: step 3's per-test `migrate` costs about two seconds on every one of the 582 tests that touch Django's tables. It is test-harness overhead, not engine performance, and the remedy is named in §8.

1212 tests collected, against step 3's 1184: **29 added, 1 removed.** The removal was a test of
mine from step 3 that claimed to cover the backfill command's password redaction but only
re-tested a helper already covered in `test_dialect.py` — a test that looks like coverage it
does not provide is worse than none.

### 7.1 What the 29 cover

- **v9 on SQLite** (9): every owned table gains the column; existing records arrive unowned
  rather than misattributed; the records themselves are byte-identical; the dead `budgets` table
  gains nothing and keeps its row; child tables get no column; the unique indexes became
  per-owner; a second upgrade is a no-op; **the step survives being retried** (§6).
- **v9 on PostgreSQL** (4): §7.2.
- **The backfill** (14): the engine half (counts, assignment, idempotence, never transfers, the
  sentinel cannot own, every owned table covered) and the command (reports, dry-run writes
  nothing, creates the owner, reuses an existing owner, refuses with no owner configured,
  `--email` override).
- **`table_columns`** (2): both dialects agree, and a missing table is empty rather than an
  error.

### 7.2 Risk T2 is closed

`RELEASE_1_PHASE_1B_STEPS_1_2.md` §8 recorded T2: no PostgreSQL "upgrade from the previous
version" migration test existed, because no PostgreSQL database built by an earlier version
ever had. It said the test becomes writable at v9.

It is written. `TestTheUpgradeOnPostgres` builds a **version 1** PostgreSQL database by hand —
the v1 DDL put through the dialect's translator, stamped at version 1 in the `schema_version`
table, with the same three transactions the SQLite test uses — and then upgrades it. That
exercises all eight migration steps on the engine the API is served from, and asserts:

- the upgrade reaches the current version with the records intact;
- **v2's legacy-currency rule still holds on PostgreSQL** — rows holding cents are stamped with
  the legacy currency, not the current default, because defaulting them would multiply every
  historical amount by a hundred;
- ownership arrives unassigned;
- the upgrade is idempotent.

Rule 4 now has the test it requires on both runners.

---

## 8. Files, and remaining risks

### Created

| File | Purpose |
|---|---|
| `backend/accounts/management/commands/backfill_ownership.py` | The backfill |
| `tests/test_ownership.py` | 14 tests |
| `docs/RELEASE_1_PHASE_1B_STEP_4.md` | This document |

### Modified

| File | Change |
|---|---|
| `src/lifepilot/db.py` | `SCHEMA_VERSION = 9`; `UNASSIGNED_OWNER`; `OWNED_TABLES`; `_to_v9`; `count_unassigned`; `assign_owner` |
| `src/lifepilot/dialect.py` | `Dialect.table_columns` on both dialects (§6) |
| `tests/test_migrations.py` | The v9 class, the retry test, and `TestTheUpgradeOnPostgres` |
| `tests/test_dialect.py` | `table_columns` parity; removed one weak test |
| `tests/test_api_notifications.py` | One assertion hardcoded `user_version == 8`; now reads `db.SCHEMA_VERSION`, so it asserts the rewind was undone rather than the version it was written at |

No Dart, no ARB, no `mobile/` file. The pre-existing uncommitted
`network_security_config.xml` change is unmodified.

### Risks

| # | Risk | Severity | Position |
|---|---|---|---|
| **T10** | **Three single-user constraints** — `transactions.fingerprint`, `rules`, `notification_prefs` | **High** | §2. Blocking for registration; needs a decision before step 5 finishes |
| T11 | **Records written between step 4 and step 5 are unowned**, so the backfill must run again right before scoping is enabled | Medium | §5.1. Tested, documented; step 5 should run it as part of its own change |
| T9 | `_to_v2` has the same retry hazard v9 had — a bare `ADD COLUMN` that would fail if retried | Low | §6. Pre-existing for seven versions, outside this step. One-line fix using the same `table_columns` |
| T12 | `user_id` is a plain integer, not a foreign key to `accounts_user` | Low | Deliberate: the engine is framework-free and the table is Django's, and a CLI-only install has no `accounts_user` at all. Integrity is the service layer's job from step 5 |
| T13 | The backfill is not re-run automatically, so an operator who forgets it and then deploys step 5 sees an empty ledger | Medium | Loud rather than silent (§4), but step 5 should fail to start, or warn, when `count_unassigned` is non-zero |

---

## 9. Scope confirmation

| Not done | Belongs to |
|---|---|
| Ownership as a required argument through `services.py`; per-row scoping in the views; `permissions.py`; deleting `LIFEPILOT_OWNER_EMAIL` | Step 5 |
| The three single-user constraints (§2) | A decision, then step 5 |
| The storage seam | Step 6 |
| `audit`, CI, the cross-account isolation suite | Step 7 |
| Documentation corrections to `API_REFERENCE.md`, `BUDGETS.md`, `SAVINGS.md`, `ASSISTANT.md`, the D4 row | Step 8 |

No query was scoped, no service signature changed, and `add_transaction` still writes without
an owner. The owner gate in `api/authentication.py` still refuses every account but the
owner's, which is what keeps the ledger private while `user_id` means nothing yet.

---

## 10. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D35 | `user_id INTEGER NOT NULL DEFAULT 0`, where 0 is a sentinel no account can match | **Implemented** | §4. Invisible beats misattributed |
| D36 | Six tables own directly; children reach their owner through a parent; `budgets` is dead and gets nothing | **Implemented** | §3 |
| D37 | The two single-user *unique indexes* are replaced with per-owner ones; dropping an index is not what Rule 4 forbids | **Implemented** | §4.1 |
| D38 | The backfill is a management command, not part of the migration | **Implemented, refines D21's wording** | §5 |
| D39 | A migration step must be safe to run twice; `Dialect.table_columns` exists for that | **Implemented** | §6 |
| D40 | The three inline single-user constraints need new tables and copies | **Open — decision requested** | §2 |

# Release 1 — Phase 1B, Step 5a

## D40: the three constraints that were still single-user

**Repository:** `LifePilot-Finance`
**Implemented:** 2026-12-07
**Decision implemented:** **D40**, as decided — option 1 (new table and a copy) for `rules`
and `notification_prefs`, option 2 (fold the owner into the fingerprint) for `transactions`.

**Steps 6 onward have not been started.** No storage seam, no `audit` app, no CI, no
documentation sweep.

**The owner gate stays, by decision.** D40 was the technical blocker and it is gone;
registration policy was the question left, and it was answered on 2026-12-07: **keep the
gate** (D50). LifePilot remains single-user in practice while being multi-user underneath. §6.

---

## 1. What was delivered

The three constraints that would have caused real defects for a second account. None of them
was a leak, which is why the isolation suite never caught them — they are **data loss and
shared state**.

| Constraint | Approach | Result |
|---|---|---|
| `transactions.fingerprint UNIQUE` | **Option 2** — the owner joins the hash | Two accounts can record the same transaction; neither is dropped |
| `rules UNIQUE(pattern, category)` | **Option 1** — `categorization_rules`, unique on `(user_id, pattern, category)` | Two accounts can hold the same rule |
| `notification_prefs` `CHECK (id = 1)` | **Option 1** — `notification_settings`, keyed by account | Preferences are per account |

| | |
|---|---|
| Migration | **v10**, additive: two new tables, two copies, no table rebuilt or dropped |
| New tests | **17** — 11 proving the three fixes, 6 proving the migration |
| SQLite | **1278 passed, 20 skipped** |
| PostgreSQL | **1298 passed, 0 failed** against PostgreSQL 17.11 |
| Defects found in my own work | **3** — §4 |

---

## 2. Option 2, and why it could not be a migration

The obvious way to fix `transactions.fingerprint` is to recompute every stored fingerprint
with the owner folded in. **That would have destroyed client idempotency keys**, and the
codebase says so itself. From `services._fingerprint_for`:

> *"Hashed rather than stored raw so the column keeps one shape whatever the client sends, and
> truncated to the same width the import fingerprints use so the two can never be told apart
> by length."*

A content hash and a client's retry key are deliberately indistinguishable in that column. A
migration cannot tell which rows it may recompute, so it may recompute none.

So the change is in the code, not the data:

- `Transaction.fingerprint(owner_id=None)` folds the owner in **only when one is given** —
  exactly the clause that already exists for currency, and for the same stated reason: a
  fingerprint that changes shape makes a re-import insert everything twice.
- Rows stored before the change keep the hash they have.
- `add_transaction` therefore looks for **both shapes** before inserting: the owner-scoped
  one, and the older owner-less one scoped to this account. A file imported before the upgrade
  is still recognised on re-import.

The cost is one indexed lookup on a unique column per insert, skipped entirely when the caller
supplied its own key. That is the price of not touching a column that holds two kinds of value.

**Four tests hold this**: two accounts can record the same transaction; one account still
cannot import the same row twice; a row written with a pre-upgrade fingerprint is still a
duplicate on re-import; and a client key still makes a retry a no-op while leaving a genuine
repeat alone.

---

## 3. Option 1, twice

`categorization_rules` and `notification_settings`, created and copied into by v10. Rule 4
forbids dropping an inline constraint, and names the remedy itself — *"a migration that cannot
be written that way needs a new table and a copy"* — which is what v3 did when `budget_plans`
superseded `budgets`.

Both originals stay, with their rows. Nothing reads them after v10.

Two details worth knowing:

- **The rules copy is ordered by the old id.** `categorize` documents precedence as
  `(priority ASC, id ASC)`, so insertion order breaks ties. A copy that reordered two
  equal-priority rules would quietly change which category a description gets — the kind of
  regression nobody notices until a month of spending is filed wrongly. There is a test with
  three same-priority rules asserting the order survives.
- **Preferences go to whoever owns records, or to the local default if nobody does.** An
  installation can have preferences and no records at all — somebody who set up notifications
  before writing anything down. Copying to nobody would throw the settings away on upgrade.
  On a server whose owner account is not id 1 this puts them on the wrong row and that account
  reads the defaults: a preference, recoverable from the settings screen, against losing it for
  certain.

`services.notification_preferences` now **honours** the owner it previously accepted and
ignored, which closes §7.1 of the step 5 report and risk U2.

---

## 4. Three defects in my own work, and what each one teaches

All three were caught by the suite rather than by reading.

### 4.1 A migration read a constant a later version changed

I added the two new tables to `db.OWNED_TABLES`, which `_to_v9` iterates to add `user_id`.
Every upgrade from v8 then tried to `ALTER TABLE categorization_rules` — a table that does not
exist until the migration *after* v9. Every such upgrade would have failed.

**A migration is a historical record and may not depend on a value a later version can
change.** `_to_v9` now spells out its own list, with that reasoning in a comment, and the same
applies to every future step.

This is the most interesting of the three, because the constant and the migration were both
correct in isolation; only their combination across versions was wrong, and only for databases
upgrading from a specific version.

### 4.2 A copy that could not be retried

v10's rules copy was a plain `INSERT … SELECT`. The runner stamps a version only after the
step commits, specifically so an interrupted upgrade retries — and a second copy would hit
`UNIQUE(user_id, pattern, category)` and leave the database stuck at v9 permanently.

Same shape as the defect v9 had in step 4, found the same way. **A copy is the easiest
migration to make non-idempotent**, and there is now a test that rewinds the stamp and asserts
the retry neither fails nor duplicates.

### 4.3 Preferences lost on an empty ledger

v10 copied the preferences row to "every owner present", which is nobody when the ledger has
no records. A user who had set notification preferences and recorded nothing would have lost
them. Fixed as described in §3, and the test that caught it now asserts the whole chain: v8
flips the privacy default in the old table, v10 moves it to the new one two versions later, and
the account still reads it.

---

## 5. Verification

| Run | Result |
|---|---|
| SQLite | **1278 passed, 20 skipped** in 78.78s |
| PostgreSQL 17.11 | **1298 passed, 0 failed** in 2172.55s (36:12) |
| Step 5 baseline, SQLite | 1262 passed, 20 skipped |

The two runs account for each other exactly: 1278 passed + 20 skipped = **1298 collected**, and all 1298 pass on PostgreSQL.

1298 collected against step 5's 1282: **17 added** — 11 in `test_isolation.py` proving the
three fixes, 6 in `test_migrations.py` proving the copy, the precedence, the retry and the
upgrade chain.

### 5.1 What the 11 prove

Not that the tables exist — that a fresh database would show. That the **defects are gone**,
each stated as the user-visible failure it was:

- Juma's transaction identical to Amina's **is recorded**, where it used to vanish;
- one account still cannot import the same row twice, so de-duplication still works where it
  is wanted;
- a row carrying a pre-upgrade fingerprint is still a duplicate on re-import;
- a client idempotency key still collapses a retry and still allows a genuine repeat;
- two accounts can hold the same rule; one account still cannot hold it twice; deleting a rule
  does not reach another account's copy;
- two accounts have independent preferences, down to the reminder minute;
- an account that has set nothing reads `None`, so the layer above applies defaults rather
  than inheriting a stranger's;
- the service layer honours the owner it used to ignore.

---

## 6. Registration policy: the gate stays (D50)

**Nothing technical was left.** The scoping landed in step 5 and is held per endpoint by 67
isolation tests; the three write-side defects are fixed and held by 11 more. Removing
`authentication.permitted_to_sign_in` would have worked.

Decided on 2026-12-07: **keep the gate.** The three options were open registration, an
invite or allow-list, or the status quo; the status quo was chosen, so one configured address
is still the only account that may sign in.

What that means in practice, stated plainly so nobody later mistakes it for an oversight:

- **LifePilot is single-user in practice and multi-user underneath.** Every query is scoped,
  every write carries its owner, and the schema has no single-user constraint left. None of
  that is exercised by a second account, because there is not one.
- **The work is not dormant in the sense of being untested.** The isolation suite drives two
  accounts by replacing the gate, so the scoping is held correct whether or not anybody is
  admitted to use it. That is what makes this a reversible decision rather than a fork.
- **Opening registration later is one edit**, plus whatever policy is wanted. An allow-list of
  several addresses goes in that same function.
- **`permitted_to_sign_in`'s docstring now says this**, rather than listing D40 as a blocker it
  no longer is.

Two smaller things that still stand, neither blocking:

- **A deployment check**: `count_unassigned` non-zero means the backfill has not run, and an
  existing installation would read as empty. Flagged as T13 in step 4 and still unbuilt.
- **`API_REFERENCE.md`** still describes single-user authentication, and `BUDGETS.md`,
  `SAVINGS.md` and `ASSISTANT.md` still say "there is no `user` column". That is step 8.

---

## 7. Files

### Created

| File | Purpose |
|---|---|
| `docs/RELEASE_1_PHASE_1B_STEP_5A.md` | This document |

### Modified

| File | Change |
|---|---|
| `src/lifepilot/db.py` | `SCHEMA_VERSION = 10`; `_to_v10`; `_to_v9`'s table list frozen (§4.1); rules and preferences moved to the new tables; `add_transaction`'s dual-fingerprint check; `OWNED_TABLES` and `TABLES_WITH_ID` extended |
| `src/lifepilot/models.py` | `Transaction.fingerprint(owner_id=None)` |
| `src/lifepilot/services.py` | Preferences honour the owner; `write_preferences` call site |
| `tests/test_isolation.py` | 11 tests |
| `tests/test_migrations.py` | 6 tests |
| `tests/test_api_notifications.py` | The v8 upgrade test now exercises the whole v8 → v10 chain (§4.3) |

No Dart, no ARB, no `mobile/` file. The pre-existing uncommitted
`network_security_config.xml` change is unmodified.

---

## 8. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D40 | The three single-user constraints | **Implemented as decided** | Option 1 for `rules` and `notification_prefs`; option 2 for `transactions` |
| D47 | The owner joins the fingerprint only when given; both shapes are checked on insert | **Implemented** | §2. A migration could not be used without destroying client idempotency keys |
| D48 | `categorization_rules` and `notification_settings` supersede their originals; both originals stay | **Implemented** | §3 |
| D49 | A migration may not read a module constant a later version can change | **Implemented** | §4.1. `_to_v9` now carries its own list |
| D50 | Registration policy: **keep the owner gate** | **Decided 2026-12-07** | §6. Not blocked by anything technical; reversible in one edit |

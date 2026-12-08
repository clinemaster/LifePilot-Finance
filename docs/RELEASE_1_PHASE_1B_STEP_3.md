# Release 1 — Phase 1B, Step 3

## Identity: the `accounts` app, the user model, and sign-in creating accounts

**Repository:** `LifePilot-Finance`
**Implemented:** 2026-12-07
**Authorised scope:** Phase 1B step 3 only
**Decisions honoured:** D11 (multi-user), D13 (custom Django user model, email identifier),
D25 (`LIFEPILOT_DB` carries a path or a URL), and the sequencing in
`RELEASE_1_PHASE_1_REVIEW.md` §14.0 — step 3 after step 2, before steps 4 and 5.

**Steps 4 onward have not been started.** No `user_id` column, no backfill, no ownership
scoping, no `permissions.py` rewrite, no storage seam, no Smart Wallet, no Notepad. §8 lists it.

---

## 1. What was delivered

The table D4 said would never be needed. Before this step the service could not ask *which*
user was calling — only whether one string equalled another. Now a verified Google token
resolves to a row with a primary key, which is what step 4's `user_id` column will point at.

| | |
|---|---|
| New Django app | `backend/accounts/` — `User`, `UserManager`, one migration |
| `DATABASES` | No longer empty. Derived from `LIFEPILOT_DB`, so accounts land in the **same database as the ledger** |
| ORM models for money | **Still zero.** Every figure still comes from `lifepilot.services` over `lifepilot.db` |
| Authentication | Resolves a verified token to an account, creating it on first sign-in |
| The owner gate | **Kept** — and that is a safety property, not a formality (§4) |
| New tests | 22, in `tests/test_accounts.py` |
| SQLite result | **1169 passed, 15 skipped** |
| PostgreSQL result | Superseded by step 4's run — see `RELEASE_1_PHASE_1B_STEP_4.md` §7 |

---

## 2. The user model

`backend/accounts/models.py`. Fields are those in `RELEASE_1_PHASE_1_REVIEW.md` §7.2: email,
`google_sub`, display name, phone, country, preferred currency, preferred language,
`is_active`, `created_at`, `last_seen_at`, `deleted_at`.

Four decisions in it are worth reading before step 4 builds on them.

### 2.1 The whole email address is folded, not just the domain

Django's `BaseUserManager.normalize_email` lower-cases the domain and leaves the local part
alone. That is correct in general — under the standard, `A@x.com` and `a@x.com` may be
different mailboxes — and wrong here: Google treats the address case-insensitively, Google is
the only issuer of credentials, and `email` is unique.

Left unfolded, the same person signing in from a client that capitalises differently gets a
**second account**, and a second account presents as an empty ledger rather than as an error.
Overridden, and pinned by a test.

### 2.2 `google_sub` is the join key, not the email

A Google account's subject id is stable for its lifetime; its email address is not. A user can
change the address on the same account, and an address can be reassigned to a different person.

So `for_google_claims` matches on the subject first and falls back to the email only for an
account that predates having a subject — which is the account the static-token path can create
before any sign-in has happened. Matching on the address alone would hand one person's ledger
to whoever inherited their address, and strand the real owner with a new empty one.

The fallback also means the subject is *bound* on first sight rather than requiring the row to
have been created by a sign-in. Both directions are tested.

### 2.3 No usable password — and a deviation from D13 to record

D13 said "no password field". **What shipped is no *usable* password, not no column.**

`AbstractBaseUser` carries `password` and `last_login`, inherited and not removable without
abandoning the base class. Every account is created through `create_user`, which calls
`set_unusable_password()` — storing a value no hash can match, so nothing can ever authenticate
against it. A test asserts `has_usable_password() is False` and that `check_password` refuses
both the empty string and a real one.

Why keep the base class rather than write a plain model with no such column:

- `AUTH_USER_MODEL` and `get_user_model()` work the conventional way, which is what step 5's
  per-row scoping and every later module will reach for.
- A plain `models.Model` cannot be `AUTH_USER_MODEL` while `django.contrib.auth` is installed —
  Django's own system checks require `USERNAME_FIELD` and the rest of the interface.
- If email sign-in is ever added, it needs no migration adding a credential column to a table
  full of live accounts.

**The cost, stated plainly:** installing `django.contrib.auth` creates four tables this project
never reads — `auth_permission`, `auth_group`, `auth_group_permissions` and
`django_content_type`. They are inert. If you would rather not carry them, the alternative is a
hand-rolled user table with no `contrib.auth` at all, which also removes the inherited password
column; that is a different decision from D13 and I have not made it unilaterally. Say so and
it is a contained change at this point — it will not be contained once step 5 has threaded
ownership through the engine.

### 2.4 One address cannot be taken over by a second identity

Found while reviewing my own resolution logic rather than by a test, and
closed here rather than noted.

The first draft bound whatever subject arrived to whatever row the address
matched. That is right for a row with no subject — the static-token path can
create one before any sign-in — but wrong for a row that already answers to a
*different* subject: rebinding would hand the account, and its ledger, to a
second Google identity presenting the same verified address.

`for_google_claims` now binds a subject only to a row that has none, and
raises `AccountConflict` otherwise. `api.authentication` turns that into the
same 401 any other unauthorised token gets, so the caller learns nothing
about who holds the address.

Only reachable in theory while the owner gate stands, because the address has
to match the configured owner's. It stops being theoretical the moment step 5
opens registration, which is why it is closed now — the alternative was a
silent account takeover in a step whose whole subject is identity.

---

## 3. One database, two migration runners

`backend/lifepilot_api/database.py` turns `LIFEPILOT_DB` into Django's `DATABASES` entry — a
SQLite path or a parsed `postgresql://` URL, including query parameters, which is how the test
harness gives each test its own schema.

**The accounts tables land in the same database as the ledger**, deliberately:

- Step 4 adds `user_id` to the finance tables. Rows pointing at accounts in a different
  database could never be joined or checked.
- One database is one backup. Two would let a restore bring back a ledger whose owners had
  gone, or owners whose ledger had.
- `RELEASE_1_PHASE_1_REVIEW.md` §7.6 settled it: one database, two migration systems over
  disjoint table sets.

Verified in one file, both runners having run:

```
17 tables                     user_version = 8      django_migrations = 15 rows
accounts_user                 ← Django's runner
transactions, rules, budgets, budget_plans, savings_goals,
goal_movements, conversations, conversation_messages,
notifications, notification_prefs
                              ← the engine's runner
auth_group, auth_permission, auth_group_permissions,
django_content_type           ← inert, see §2.3
```

Setting up now needs both `lifepilot init` (or any command that opens a connection) and
`manage.py migrate`. Both are idempotent and the order does not matter.
`docs/BACKEND_SETUP.md` was corrected: it previously said `manage.py migrate` "has nothing to
do".

---

## 4. Authentication, and why the owner gate stays

The Google path is unchanged where it matters: signature, expiry, issuer and **audience** are
verified exactly as before, and the claims only reach the database after they have passed.
What changed is the end — `User.objects.for_google_claims(claims)` instead of constructing a
throwaway dataclass.

`AccountOwner` is gone. It stood in for a user without a database behind it; there is a
database now, and leaving a parallel identity type beside the real one is how two definitions
of "the current user" start. `request.user` is an `accounts.User`. Three docstrings that
explained the throttles were keyed by email "because `AccountOwner` has no primary key" were
corrected — the throttles themselves are unchanged, and keying on email is still right.

**`LIFEPILOT_OWNER_EMAIL` still refuses every other account, and must.** This is not roadmap
bookkeeping. Step 5 is what scopes a query to the account that asked; until it lands, every
finance query still reads the whole ledger. Admitting a second account now would show that
account the owner's money. The gate is removed in step 5, in the same change that makes it safe
to remove.

A stranger is refused *before* the claims reach the database, so a rejected sign-in cannot even
leave a row behind — tested.

Two additions:

- **`auth.account.inactive`**, a new refusal code in both languages, for an account that exists
  but may not be used: deactivated, or deletion requested with the purge not yet run. Distinct
  from `auth.not_authorised` because the credential was right and there is something to
  restore. Tested through the API in Kiswahili.
- **`last_seen_at`**, written at most once an hour rather than once per request. It is the only
  activity signal the service keeps and it answers "is this account still in use" before a
  purge; it is not worth an UPDATE on every read.

---

## 5. A trap worth recording: Django will not re-point `DATABASES`

The symptom was 16 of the 21 new tests failing with
`MultipleObjectsReturned: get() returned more than one User -- it returned 4!` — accounts from
earlier tests turning up in later ones.

The cause is that Django lists `DATABASES` in `COMPLEX_OVERRIDE_SETTINGS` and **ships no
receiver for it**. `override_settings(DATABASES=…)` changes the setting and nothing else:
`connections.settings` is a `cached_property` and the connection objects live in a `Local`, both
populated when the process started. Every test was writing to whichever database was configured
first. `django/test/signals.py` has exactly the receiver needed — for `CACHES`, not for
`DATABASES`.

The fix is that receiver, applied to `DATABASES`: close what is open, recompute the settings,
and drop the cached connection objects. Registered once in `conftest.py`, so it covers both
entering and leaving an override.

Worth recording because it is silent. Nothing errors; the tests simply share a database, and a
suite that shares a database between tests passes until the day one test's leftovers change
another's answer.

### 5.1 The API tests now have a database dependency

Predicted in `RELEASE_1_PHASE_1_REVIEW.md` §12.4, and here it is. Two different answers, for
the same reason — cost:

- **SQLite:** one template file per session, with both schemas in it, copied per test. A file
  copy, so isolation is unchanged and the cost is negligible.
- **PostgreSQL:** a schema cannot be cloned the way a file can, so each test's schema is
  migrated. This is most of why the PostgreSQL run is slower (§6).

Still no `pytest-django`.

---

## 6. Verification

| Run | Result |
|---|---|
| SQLite | **1169 passed, 15 skipped** in 133.91s |
| PostgreSQL 17.11 | **Not run against step 3's code in isolation.** Two attempts were stopped because step 3's code changed underneath them (the §2.4 takeover guard), and step 4 then superseded it. The PostgreSQL verification covering all of step 3 is in `RELEASE_1_PHASE_1B_STEP_4.md` §7, whose code includes this step's in full |
| Step 2 baseline, SQLite | 1147 passed, 15 skipped |
| `manage.py migrate` on a fresh database | 15 migrations applied, 6 tables |
| Both runners in one file | 17 tables, `user_version = 8`, 15 Django records |

1169 − 1147 = **22**, which is exactly `tests/test_accounts.py`. Nothing that passed before
this step fails after it.

### What the 21 tests cover

The model (defaults, unusable password, email folding, uniqueness, the two unusable states),
`for_google_claims` (first sign-in creates; signing in again reuses; the subject beats a changed
address; a different subject is a different person; a subject binds to an account that predates
it; a name already set is not overwritten), and the door (signing in through the API creates the
account; a stranger is refused and leaves no row; a deactivated owner is refused in Kiswahili;
the refusal exists in both languages; `last_seen_at` is not rewritten per request; the static
token resolves to the owner's account), and the takeover guard in §2.4.

---

## 7. Files created and modified

### Created

| File | Purpose |
|---|---|
| `backend/accounts/__init__.py`, `apps.py` | The app |
| `backend/accounts/models.py` | `User`, `UserManager` |
| `backend/accounts/migrations/0001_initial.py` | Generated by `makemigrations` |
| `backend/lifepilot_api/database.py` | `LIFEPILOT_DB` → `DATABASES` |
| `tests/test_accounts.py` | 21 tests |
| `docs/RELEASE_1_PHASE_1B_STEP_3.md` | This document |

### Modified

| File | Change |
|---|---|
| `backend/lifepilot_api/settings.py` | `DATABASES` derived from `LIFEPILOT_DB`; `contenttypes`, `auth`, `accounts` installed; `AUTH_USER_MODEL`; module docstring rewritten — it described a service with no ORM |
| `backend/api/authentication.py` | `AccountOwner` removed; token resolves to an account; `touch`; `_usable_or_refused`; owner gate kept and its reason documented |
| `backend/api/voice.py`, `backend/api/assistant_views.py` | Throttle docstrings that cited `AccountOwner`. **No behaviour change** |
| `src/lifepilot/refusals.py` | `auth.account.inactive`, both languages |
| `tests/conftest.py` | The `DATABASES` receiver (§5); session SQLite template; `migrate` per PostgreSQL schema |
| `tests/test_api_voice.py` | One stale docstring |
| `pyproject.toml` | Filter for Django's `DATABASES` override warning |
| `docs/BACKEND_SETUP.md` | "no ORM, no migrations, no user table" and "`manage.py migrate` has nothing to do" were false; install now lists both schema steps; `LIFEPILOT_DB` row mentions the URL form |
| `CLAUDE.md` | "Django here is not a Django app" → "One ORM table, and only one"; Rule 3 and Rule 4 updated; the layering block's "all SQL" claim corrected |

### Not touched

No Dart, no ARB, no `mobile/` file. The pre-existing uncommitted
`network_security_config.xml` change is unmodified.

---

## 8. Scope confirmation

| Not done | Belongs to |
|---|---|
| `user_id` on the finance tables; the backfill (D21) | Step 4 |
| Ownership as a required argument; per-row scoping; `permissions.py`; deleting `LIFEPILOT_OWNER_EMAIL` | Step 5 |
| The storage seam | Step 6 |
| `audit`, CI, the cross-account isolation suite | Step 7 |
| `API_REFERENCE.md` §Authentication; `BUDGETS.md`, `SAVINGS.md`, `ASSISTANT.md`; the D4 row | Step 8 |
| Profile read/write endpoints, account deletion, export | Not in Phase 1B at all — §8.3 of the review puts them in the API surface for Release 1 proper |

The app still has no idea accounts exist: no Dart changed, and `API_REFERENCE.md` does not yet
describe them. That is correct for step 3 — there is nothing for a client to do with an account
until ownership means something.

---

## 9. Remaining risks

| # | Risk | Severity | Position |
|---|---|---|---|
| S1 | **The owner gate is the only thing preventing a data leak** until step 5. Remove it early — or add a registration path — and every new account sees the owner's ledger | **High** | Documented at the top of `authentication.py` and here. Step 5 removes it in the same change that makes removal safe |
| S2 | **A changed email can still collide.** If a Google account's new address already belongs to a *different* row, the `UPDATE` raises `IntegrityError` rather than refusing cleanly. Distinct from §2.4, which covers the same address arriving with a different subject | Low now, Medium later | Unreachable while the owner gate stands. Needs its own refusal before registration opens — step 5 |
| S3 | **Four inert `contrib.auth` tables** (§2.3) | Low | The price of D13. Reversible now, awkward after step 5 |
| S4 | **The PostgreSQL test run is slower** — a `migrate` per test | Medium (CI) | §5.1. The remedy named here — `CREATE DATABASE … TEMPLATE` for a database-per-test — was **measured in step 7 and is slower**: ~5.1 s per test against ~2.0 s for migrating a schema, because creating and dropping a database is itself expensive. The recommendation was wrong; step 7 splits the CI job instead |
| S5 | **No account deletion or export path exists**, though `deleted_at` is modelled | Low | Strategy §7 requires both; the column is there so the API can be added without a migration |
| S6 | **`last_seen_at` is written outside any transaction** the view later opens | Low | Deliberate: it must never fail a request. Worst case is a missed hourly stamp |

---

## 10. Decision log additions

| # | Decision | Status | Note |
|---|---|---|---|
| D28 | Accounts live in the same database as the ledger; two migration runners, disjoint tables | **Implemented** | §3. Step 4 needs it |
| D29 | `AbstractBaseUser` with an unusable password, not a password-free hand-rolled model | **Implemented, deviates from D13's wording** | §2.3. No *usable* password; the column is inherited. Reversible now |
| D30 | `google_sub` is the join key; email is a fallback for accounts that predate it | **Implemented** | §2.2 |
| D31 | The whole email address is folded to lower case | **Implemented** | §2.1 |
| D32 | The owner gate stays through step 4 and is removed in step 5 | **Implemented** | §4. A safety property, not sequencing |
| D33 | `AccountOwner` deleted rather than kept as a shim | **Implemented** | §4. The review expected it to survive Phase 1B; with `request.user` a real model it had no callers, and a parallel identity type is how two definitions of "current user" begin |
| D34 | A subject binds only to an account that has none; a conflicting subject is refused | **Implemented** | §2.4. Prevents an account takeover that step 5 would have made reachable |

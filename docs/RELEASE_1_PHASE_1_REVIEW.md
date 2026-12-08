# Release 1 — Phase 1: Architecture Review and Technical Foundation

**Repository:** `LifePilot-Finance`
**Reviewed:** 2026-12-07
**Commit reviewed:** `17db773` (`main`), 2026-12-02
**Reviewed against:** the LifePilot Product Strategy, Architecture Blueprint & Implementation
Roadmap, and `docs/PROPOSED_SYSTEM_ARCHITECTURE.md` §3
**Scope:** review and documentation only.

**Nothing was implemented.** No application code, database schema, migration, test or data
file was modified. The one pre-existing uncommitted change in the working tree
(`mobile/android/app/src/main/res/xml/network_security_config.xml`) was read, not touched —
see §11.1. This document is the whole of the phase's output; §16 lists the files it changed.

---

## Contents

1. [Executive summary](#1-executive-summary)
2. [Method](#2-method)
3. [Verified starting point](#3-verified-starting-point)
4. [Findings](#4-findings)
5. [The reversal of D4: LifePilot is multi-user](#5-the-reversal-of-d4-lifepilot-is-multi-user)
6. [The five foundation decisions](#6-the-five-foundation-decisions)
7. [Database design](#7-database-design)
8. [API design](#8-api-design)
9. [Mobile architecture impact](#9-mobile-architecture-impact)
10. [Localization requirements](#10-localization-requirements)
11. [Security assessment](#11-security-assessment)
12. [Testing: results and strategy](#12-testing-results-and-strategy)
13. [Risk register](#13-risk-register)
14. [Proposed roadmap amendment](#14-proposed-roadmap-amendment)
15. [Decision log](#15-decision-log)
16. [Approvals requested and files changed](#16-approvals-requested-and-files-changed)

---

## 1. Executive summary

LifePilot-Finance is a **well-built single-pillar product being asked to become a six-pillar
platform**. The engineering is in good order: 12,290 lines of dependency-free Python behind
four interfaces, 2,611 passing tests, two complete languages enforced by tests, and an
architecture whose four rules have visibly been obeyed rather than merely written down. The
quality of what exists is why this review recommends building on it rather than restarting.

The gap is not a feature gap. It is that **three of the four architectural rules were written
for a single-user finance tracker**, and Release 1 breaks the assumptions underneath them:

- Strategy §5's freemium model requires accounts. The codebase has **no user table**, and says
  so in six places as a deliberate decision (D4, closed 2026-11-26).
- Strategy §3 requires PostgreSQL. The codebase is SQLite with `DATABASES = {}` — no ORM, no
  Django migrations, by design.
- Strategy §2.2–2.5 require custody of files and audio. The engine is **standard library only**
  and cannot do OCR, object storage or transcription.
- Strategy §3 requires asynchronous processing. **None exists.**

None of these can be deferred into a feature phase, because the first table Smart Wallet
creates must already know who owns it, which database it lives in, and where its bytes go.
Discovering otherwise later is not a refactor; it is a migration of documents people depend on.

**Verdict: proceed, with one phase inserted before Phase 2.** The roadmap as written has Smart
Wallet's backend arriving before the identity model it needs. §14 proposes *Phase 1b — Identity,
Database and Storage Foundation*, seven steps, none user-visible. Skipping it means writing
Smart Wallet twice.

**Decided by the product owner, 2026-12-07** — all four decisions taken on the day of review:

| | Decision | Effect |
|---|---|---|
| — | **LifePilot is multi-user from Release 1** | Reverses D4; the largest single change described here (§5) |
| **Q1** | **Database: Option A** — PostgreSQL everywhere, the engine gains a driver seam | §6.2. Rule 3 is amended (§14.1); Option B's two-database outcome is off the table |
| **Q2** | **Phase 1b is approved and inserted** before Smart Wallet's backend | §14 |
| **Q3** | **The existing ledger backfills to the first account** | §7.6 |

**Still open: Q4 — production hosting and storage region.** It does not block Phase 1b, which
introduces no hosting and uploads nothing. It blocks Phase 4 (§16.1).

**The highest risk in Release 1 is not a feature; it is the conversion itself.** Every finance
query today trusts that whatever is in the database belongs to the caller. After multi-user,
a query missing its owner scope is a cross-account data leak. §6.1, §12.3 and risk R1 address
this specifically, and the mitigation is the same in all three: make ownership a *required
argument*, and write an isolation test per endpoint.

| | |
|---|---|
| **Findings** | 18 (4 high, 9 medium, 5 low) — §4 |
| **Foundation decisions** | 5, one approved, four recommended — §6 |
| **Baseline test results** | `pytest` 1120 passed · `flutter analyze` clean · `flutter test` 1491 passed — §12.1 |
| **Risks** | 14 logged, 3 requiring a decision before Phase 4 — §13 |
| **Approvals** | Q1–Q3 **approved 2026-12-07**; Q4 outstanding, blocks Phase 4 only — §16 |

---

## 2. Method

What was done, so the conclusions can be checked:

- Read `src/lifepilot/` (20 modules), `backend/` (DRF project and the `api` app), and
  `mobile/lib/` structure, routing, API client and credential handling.
- Read all 16 documents in `docs/`, distinguishing design records from the pre-implementation
  proposals `CLAUDE.md` warns are not all current.
- Measured rather than assumed: module line counts, SQL call-site counts and locations,
  placeholder counts, schema version, throttle configuration, parser configuration.
- Ran the full verification suite at `17db773` to establish a baseline (§12.1).
- Compared all six strategy pillars against what exists, and the strategy's §3 technology
  requirements against the four architectural rules.

Not done, and deliberately out of scope for this phase: penetration testing, dependency
vulnerability scanning, load testing, legal review of Tanzanian data-protection obligations,
and pricing validation. Each is named in §13 where it bears on risk.

---

## 3. Verified starting point

### 3.1 Pillar coverage

| Strategy pillar | State | Where |
|---|---|---|
| 2.1 Personal Finance | **Built**, except debt management, subscription tracking, net worth | `src/lifepilot/`, `backend/api/`, `mobile/lib/features/` |
| 2.2 Smart Wallet | Nothing exists | — |
| 2.3 Personal Knowledge Hub | Nothing exists | — |
| 2.4 Life Productivity | Nothing exists | — |
| 2.5 Smart Meeting Recorder | Nothing exists | — |
| 2.6 LifePilot AI | An assistant exists, ledger-scoped, behind a provider seam | `src/lifepilot/assistant.py`, `backend/api/assistant.py` |

Pillar 2.1 is roughly 85% of its own scope and roughly one sixth of the platform's. That ratio
is the schedule risk in R4, not a criticism of what is there.

### 3.2 What exists, measured

| Layer | Size | Notes |
|---|---|---|
| Engine, `src/lifepilot/` | 12,290 lines, 20 modules | **Zero runtime dependencies.** `db.py` 1,551 · `services.py` 1,529 · `render.py` 1,241 |
| API, `backend/` | DRF, 1 app, 38 routes | `DATABASES = {}`. No ORM, no Django migrations, no admin, no sessions, no user table |
| App, `mobile/` | 11 features | Riverpod, go_router, hand-written repositories over `http` |
| Tests | 24 Python files, 20 Dart directories | 2,611 tests total |
| Docs | 16 documents | Mixed design records and superseded proposals |

The four interfaces over one engine are real, not aspirational: the CLI, the read-only
dashboard, the REST API and the Flutter app all reach the same `services.py`. That single
orchestration layer is the most valuable asset in the repository for what Release 1 has to do,
because it is the one place ownership can be enforced for every interface at once (§6.1).

### 3.3 Architectural rule compliance, as found

| Rule | Status | Evidence |
|---|---|---|
| 1. One financial engine in Python | **Held** | No arithmetic over minor units found in Dart outside chart layout |
| 2. Integer minor units cross every boundary | **Held** | `amount_minor` / `*_cents` throughout; `totals` is a per-currency list; `Money` has no `+` |
| 3. Domain layer framework-free | **Held** | No Django, DRF or third-party import in `src/lifepilot/` |
| 4. Additive, versioned schema changes | **Held** | `SCHEMA_VERSION = 8`; runner keyed on `PRAGMA user_version`; `tests/test_migrations.py` upgrades a database built by the previous version |

All four hold today. Rules 1 and 3 need **generalising** rather than relaxing to survive
Release 1 (§6.3, §10 of the amended rules in this document). That distinction matters: the
rules are not being weakened to make room for new modules, they are being restated so they
still mean something once a module is not about money.

---

## 4. Findings

Severity is about consequence for Release 1, not code quality.

| # | Finding | Severity | Where |
|---|---|---|---|
| **A1** | Single-user is asserted in code and prose in six places; reversing it is not a configuration change | **High** | §5 |
| **A2** | No user table, no per-row ownership, no `DATABASES` — identity must be built before Smart Wallet's first table | **High** | §6.1, §7 |
| **A3** | `LIFEPILOT_OWNER_EMAIL` stops being obsolete and becomes an authorization hazard | **High** | §11.2 |
| **A4** | No asynchronous processing of any kind; Release 1 Phase 4 cannot work without it | **High** | §6.4 |
| **A5** | No object storage, and no seam for it | **Medium** | §6.5 |
| **A6** | 15 `.execute` calls live outside `db.py`, contradicting the documented layering — blocks a clean dialect seam | **Medium** | §4.1 |
| **A7** | SQLite permits one writer; multi-user finance on one file is the contention case the existing database assessment said to revisit | **Medium** | §6.2, R3 |
| **A8** | Throttling is configured for `voice` and `assistant` only; no `DEFAULT_THROTTLE_CLASSES`, so most endpoints are unthrottled | **Medium** | §11.8 |
| **A9** | `DEFAULT_PARSER_CLASSES` is `JSONParser` only — no multipart parser, so no endpoint can currently accept a file | **Medium** | §8.6 |
| **A10** | No audit logging, though strategy §3 lists `audit` as a backend module and §7 requires it | **Medium** | §11.7 |
| **A11** | The web dashboard has no authentication and is loopback-only by design; with multiple users it becomes a window onto every ledger | **Medium** | §11.3 |
| **A12** | `network_security_config.xml` carries two hardcoded DHCP addresses, one uncommitted; cleartext exceptions outlive their purpose under multi-user | **Medium** | §11.1 |
| **A13** | Google ID tokens are reissued, never refreshed (by design); a long upload can 401 mid-flight | **Medium** | §11.2, R8 |
| **A14** | No CI and no linter — `pytest` is the gate but nothing enforces it on push | **Medium** | §12.5, R12 |
| **A15** | Navigation's five tabs are all finance; the strategy's five are platform-wide, so four collapse into one | **Low** | §9.2 |
| **A16** | Finance pillar gaps: debt management, subscription tracking, net worth | **Low** | §3.1 |
| **A17** | Package is named `lifepilot-finance` and described as a finance tracker; the product is not | **Low** | — |
| **A18** | `docs/` mixes design records with superseded proposals; `CLAUDE.md` mitigates but does not resolve this | **Low** | R11 |

### 4.1 A6 in detail — SQL outside `db.py`

`CLAUDE.md` and the layering diagram both state that `db.py` holds all SQL. It does not:

| File | `.execute` calls | Note |
|---|---|---|
| `db.py` | 89 | Correct home |
| `reports.py` | 10 | Aggregation queries, engine layer — defensible |
| `categorize.py` | 3 | Rule matching and a bulk `UPDATE` |
| `web.py` | 2 | **An interface holding SQL** — the layering says it should hold none |

This is layering drift, not a defect, and it is cheap to live with while there is one database
and one dialect. It stops being cheap the moment a second dialect exists (§6.2), because a
dialect seam must sit beneath *every* query. Collecting these 15 call sites is therefore a
precondition of the database work rather than an optional tidy-up, and it is step 1 of the
phase proposed in §14.

---

## 5. The reversal of D4: LifePilot is multi-user

Decision **D4** — *"No `user_id` on any table"* — was closed on 2026-11-26 with the note that
its absence "is now correct by design, not a gap". That is no longer true. Strategy §5's
freemium subscription model, §3's backend-enforced ownership and §2.2's document sharing all
require real identity.

The single-user assumption is not a setting. It is asserted in six places, each of which must
change:

| Where | What it asserts | What Release 1 makes it |
|---|---|---|
| `backend/api/authentication.py:5` | "a users table would hold exactly one row whose only job is to be joined against every query" | A users table with real rows; `AccountOwner` becomes a shim over a model |
| `backend/api/authentication.py` | The verified Google email must equal `LIFEPILOT_OWNER_EMAIL` | The verified email is **looked up**, and creates an account on first sign-in |
| `backend/api/permissions.py` | "Single-user product, so there is one rule: the caller is the account owner" | Authentication and authorization separate again; per-row ownership returns |
| `docs/BUDGETS.md:46`, `docs/SAVINGS.md:91`, `docs/ASSISTANT.md:172` | "There is no `user` column. LifePilot is single-user" | Corrected in the same phase that adds the column |
| `docs/EXISTING_DATABASE_ASSESSMENT.md:330` | D4 closed, no identity migration needed | Reopened, superseded by D11 (§15) |
| `docs/API_REFERENCE.md` §Authentication | "There is no `owner` column and no per-row scoping, because there is nobody else to scope against" | Rewritten; the contract changes shape (§8.1) |

### 5.1 Why this is the review's primary risk

`permissions.py` predicted its own reversal: *"If that decision is ever reversed, this is the
file that stops being trivial, and the queryset scoping goes in `views.py` beside it."*

The danger is not in that file. It is that **every read and every write in the finance engine
currently trusts that whatever is in the database belongs to the caller** — correctly, today,
because it does. After the conversion that trust is unfounded, and the absence of a scope on a
query changes from a no-op into a cross-account data leak. There are 104 SQL call sites and
roughly 60 service functions through which that mistake could be made once.

Two mitigations, both cheap, both in §6.1 and §12.3:

1. **Ownership is a required argument, not an optional filter.** An omitted required argument
   is a `TypeError` across 1120 tests. An omitted optional filter is silence in production.
2. **One isolation test per endpoint**: a second account exists, owns nothing, and must receive
   404 or an empty page for every record belonging to the first. This test category does not
   exist today because it could not; it becomes the most important one in the suite.

---

## 6. The five foundation decisions

### 6.1 F1 — Identity and ownership

**Current.** `AccountOwner` is a frozen dataclass standing in for a user, holding an email and
how the caller got in. It has no persistence. Authorization is a string comparison against one
environment variable. DRF is satisfied because it asks only two things of `request.user`:
whether it is authenticated and how to print it.

**Recommended (D13).** A custom Django user model in a new `accounts` app, email as the
identifier, and **no password field**. Google Sign-In is the only credential at launch, so a
password column nobody sets is an attack surface protecting nothing; it is addable additively
later if email sign-in is ever wanted.

Use `django.contrib.auth` with a custom model rather than a hand-rolled users table. The
hand-rolled version looks smaller for about a week, and then wants sessions, permission checks,
password reset and an admin, all of which already exist and are better tested than anything
written here would be. Adopting it brings `django.contrib.auth` and
`django.contrib.contenttypes` into `INSTALLED_APPS` and makes Django migrations real — which is
only possible once a database is configured. **F1 and F2 are therefore one decision taken
twice**, and must land in the same phase.

`AccountOwner` survives Phase 1b as a shim so the finance views keep working unchanged while
identity lands beneath them, and is deleted when the last view takes a real user.

**How ownership is enforced.** Every function in `services.py` that touches stored records takes
ownership as a required keyword argument:

```python
def list_page(conn, *, owner_id: int, ...) -> TransactionPage:
```

Not a default. Not an optional filter. Not a thread-local, and not middleware a view can forget
to use. `services.py` is the single orchestration layer every interface goes through, so one
required argument there scopes all four interfaces at once, and a missed call site fails
immediately and loudly in the existing suites.

The CLI and the local dashboard pass the local account's id. They remain single-user tools
against a local file; they simply name the user they act as.

### 6.2 F2 — Database — *decided 2026-12-07: Option A*

**Current.** SQLite, one file, `SCHEMA_VERSION = 8`, and a hand-written additive migration
runner in `db.py` keyed on `PRAGMA user_version`. The runner is genuinely good: it writes the
version only *after* a step commits, so an interrupted migration is retried rather than
skipped, and `tests/test_migrations.py` upgrades a database built by the previous version
rather than a fresh one. Strategy §3 specifies PostgreSQL.

Three paths exist; two are honest.

**Option A — PostgreSQL everywhere; the engine gains a driver seam.** `db.py` keeps every
query. The connection and the dialect move behind a seam, so the engine runs on SQLite for the
CLI, the dashboard and the test suite, and on PostgreSQL when served.

*Cost, measured:* 104 `.execute` call sites (89 in `db.py`, 15 elsewhere — §4.1); 162 `?`
placeholders to convert to the driver's paramstyle; `AUTOINCREMENT` to identity columns; and a
`schema_version` table to replace `PRAGMA user_version`, which PostgreSQL has no analogue for.
The month-bucketing `substr(date, 1, 7)` in `reports.py` is portable as written, which removes
the worst of what this could have been. *Requires amending Rule 3.*

**Option B — PostgreSQL for the new modules only; finance stays on SQLite.** Cheapest this
quarter. It leaves two databases, two migration systems, two backup stories, no cross-module
joins, and multi-user finance writes serialised through one SQLite file. The last is the real
objection: SQLite permits one writer, and `EXISTING_DATABASE_ASSESSMENT.md` already recommends
revisiting the engine *"if genuine multi-user concurrency is introduced"* — §5 introduces it.
It also undercuts strategy §10 directly: the pillars cannot be connected if finance lives
somewhere the other modules cannot query.

**Option C — the API re-implements financial SQL against PostgreSQL.** Rejected. That is a
second copy of the financial engine, which Rule 1 exists to prevent.

**Decision (2026-12-07): Option A, staged so the seam lands *before* Smart Wallet's schema.**
Options B and C are rejected; the analysis above is retained so the reasoning survives the
decision. The staging is the point. First means `wallet` and `notes` are written once, against
the database they will live in, with ownership already real. After means writing them twice.

Two consequences that now follow rather than being hypothetical:

- **Rule 3 is amended** (§14.1): the engine may import a database driver as an optional extra.
  `pip install -e .` must still work with no driver and no network, and that is a test, not an
  aspiration.
- **The API tests acquire a database dependency** they do not have today (§12.4). The engine's
  own tests stay on SQLite and stay fast; the new apps' tests do not.

Fold in the two recommendations multi-user makes due: `journal_mode = WAL` (D2) and a
`busy_timeout` (D3), for the SQLite path that remains.

### 6.3 F3 — Where new business logic lives

**Current.** Rule 3 keeps `src/lifepilot/` free of Django, DRF and everything outside the
standard library. The rule has earned its keep: it is why a REST API could be wrapped around
this engine without rewriting a single financial rule.

It does not survive contact with Smart Wallet unamended. A standard-library-only module cannot
do OCR, object storage or audio transcription, and should not try.

**Recommended division (D14), stated so Phase 2 does not have to guess:**

- **Arithmetic over records** belongs in the engine, framework-free. Finance is this. So is a
  storage quota, a document-expiry window, a transcription allowance.
- **Custody of bytes** — documents, scans, audio — belongs in a Django app under `backend/`,
  using the ORM. Smart Wallet, Notepad attachments and the Meeting Recorder are this.

The test for which side something falls on: *would it still make sense with no files involved?*
"How many days until this licence expires" would. "Generate a PDF from these three scans" would
not.

**Rule 1 generalises rather than narrows.** Its wording is about money; its content is *derived
values are computed server-side*. A Dart file that counts documents near expiry, sums
attachment sizes against a quota, or decides whether an allowance is exhausted is the same
defect as one adding two `*Cents` values.

### 6.4 F4 — Asynchronous processing

**Current.** Nothing. No queue, no worker, no broker. Every request is synchronous in the WSGI
process.

Release 1 Phase 4 (scanning, PDF generation, upload) is the first thing that cannot work this
way; Release 2's transcription is what would fall over hardest.

**Recommended (D15).** Celery with Redis as the broker. Standard, well documented, and the
operational cost is one process and one service. RQ and Django-Q are lighter but weaker on
retries, scheduling and visibility — and scheduling is wanted anyway for Release 3's reminders
and for the expiry sweep in §7.5.

**Decide now, install at Phase 4.** The reason to settle it in Phase 1 is that every job must be
**idempotent and owner-scoped from the first one written**. A job that re-runs after a worker
restart and produces a second OCR record, or that accepts a document id without checking who
owns it, is cheap to prevent now and expensive to find later.

### 6.5 F5 — Private object storage

**Current.** Nothing. The repository has never stored a file on a user's behalf.

**Recommended (D16).** A storage seam shaped exactly like the two provider seams already
working here — `LIFEPILOT_EXTRACTION_PROVIDER` and `LIFEPILOT_ASSISTANT_PROVIDER` — as
`LIFEPILOT_STORAGE_PROVIDER`, with a local-filesystem provider for development and an
S3-compatible provider for production. Following that precedent deliberately is what lets the
test suite and a developer's machine run the whole flow with no credential and no network.

Three rules, each easier to establish now than to retrofit:

1. **Bytes never go in the database.** The row holds metadata and a storage key. A 4 MB scan in
   a column makes every backup, query plan and migration worse.
2. **Downloads are signed, expiring URLs.** Never stream a document through the WSGI process in
   production — it occupies a worker for the length of a mobile transfer on a slow connection.
3. **Bytes are encrypted at rest; the bucket is private.** No public-read, ever, on a bucket
   holding somebody's NIDA card.

---

## 7. Database design

### 7.1 Principles

- **Ownership on every top-level table.** Child tables reach their owner through their parent,
  so there is one place to get it wrong instead of five.
- **Rule 4 holds for both engines.** Additive only: no `DROP`, no rename, no type change. New
  columns arrive with a `DEFAULT`.
- **Soft deletes** (`deleted_at`) wherever a user can delete something they may want back.
  Strategy §7 promises export and recovery, and someone who deletes their passport scan by
  mistake has a worse day than someone who cannot find it.
- **Integers in named units** (`byte_size`, `duration_ms`), following Rule 2's discipline beyond
  money.

### 7.2 `accounts`

```
user
  id                    pk
  email                 unique, not null
  google_sub            unique, null          -- Google's stable subject id
  display_name          text
  phone                 text, null
  country               text                  -- ISO 3166-1 alpha-2, default 'TZ'
  preferred_currency    text                  -- default 'TZS'
  preferred_language    text                  -- 'en' | 'sw'
  is_active             bool, default true
  created_at            timestamptz
  last_seen_at          timestamptz, null
  deleted_at            timestamptz, null     -- deletion requested; purge is a job
```

No password column — see §6.1. `google_sub` rather than email alone is the join key for an
existing account, because an email address can be reassigned and a subject id cannot.

### 7.3 `wallet`

```
document
  id                    pk
  owner_id              fk -> user, not null, indexed
  kind                  text, not null        -- closed enum, see below
  title                 text, not null
  document_number       text, null            -- ENCRYPTED AT REST (§11.4)
  issuing_authority     text, null
  issued_on             date, null
  expires_on            date, null, indexed   -- drives §7.5
  notes                 text
  created_at            timestamptz
  updated_at            timestamptz
  deleted_at            timestamptz, null
  index (owner_id, kind)
  index (owner_id, expires_on) where deleted_at is null

document_file
  id                    pk
  document_id           fk -> document, not null, indexed
  storage_key           text, not null, unique
  content_type          text, not null
  byte_size             bigint, not null
  page_count            int, null
  checksum_sha256       text, not null        -- dedupe and integrity
  upload_state          text                  -- 'ticketed' | 'stored' | 'orphaned'
  ocr_state             text                  -- 'none' | 'queued' | 'done' | 'failed'
  created_at            timestamptz

ocr_result
  id                    pk
  document_file_id      fk -> document_file, not null, indexed
  text                  text
  language              text                  -- detected: 'en' | 'sw' | other
  confidence            numeric, null
  provider              text                  -- which extractor produced it
  created_at            timestamptz

document_share
  id                    pk
  document_id           fk -> document, not null, indexed
  token_hash            text, not null, unique  -- the token itself is never stored
  expires_at            timestamptz, not null
  max_views             int, null
  view_count            int, default 0
  revoked_at            timestamptz, null
  created_at            timestamptz
```

`kind` — NIDA, NSSF, passport, driving licence, employment ID, education certificate,
professional credential, other — is **an enumeration in code, not a lookup table**. It is a
closed set that ships with the app, and it must be localizable, which a database string is not.
Served to clients by `GET /api/v1/document-kinds/`, following the existing `/categories/`
pattern.

`upload_state` exists because the two-step upload in §8.6 can leave an object with no bytes if
a client abandons it. A scheduled sweep marks and removes orphans.

### 7.4 `notes`

```
folder
  id          pk
  owner_id    fk -> user, not null, indexed
  parent_id   fk -> folder, null              -- cycles rejected in the service layer
  name        text, not null
  created_at / updated_at / deleted_at
  unique (owner_id, parent_id, name) where deleted_at is null

note
  id          pk
  owner_id    fk -> user, not null, indexed
  folder_id   fk -> folder, null
  title       text, not null
  body        text                            -- markdown
  is_pinned   bool, default false
  search_vec  tsvector                        -- generated; GIN indexed
  created_at / updated_at / deleted_at
  index (owner_id, is_pinned, updated_at desc)

tag
  id          pk
  owner_id    fk -> user, not null
  name        text, not null
  colour_token text                           -- a design-system token name, not a hex value
  unique (owner_id, name)

note_tag
  note_id     fk -> note
  tag_id      fk -> tag
  primary key (note_id, tag_id)

attachment
  id          pk
  note_id     fk -> note, not null, indexed
  storage_key text, not null, unique
  content_type text, not null
  byte_size   bigint, not null
  upload_state text
  created_at  timestamptz
```

`colour_token` holds a design-system token name rather than a hex value, because the design
system is the single source of colour (`core/design_system/design_system.dart`) and a stored
hex would be a literal colour that survives a theme change it should not survive.

`search_vec` with a GIN index is also the foundation Release 4's unified search builds on.

### 7.5 Cross-module connection — recommended for Release 1

`document.expires_on` and the notifications module that already exists are one short step from
*"your driving licence expires in 30 days"*. A scheduled job sweeps the indexed
`(owner_id, expires_on)` and writes a notification using the stored-shape pattern
`docs/NOTIFICATIONS.md` §5 already defines — the server stores the shape, the app writes the
words, so a user who switches language afterwards still reads it in the right one.

This is a few days of work and it is the cheapest available proof of **strategy §10**. Waiting
until Release 4 to connect any two pillars means shipping two releases that look exactly like
the thing §10 warns against. Recommended as a Release 1 phase, after Notepad integration.

### 7.6 Migration strategy

| Concern | Approach |
|---|---|
| Existing finance tables | `user_id INTEGER NOT NULL DEFAULT 1` added in migrations v9+, additive, backfilled to the single account that exists today — **approved 2026-12-07 (Q3)**. The account is the one matching the current `LIFEPILOT_OWNER_EMAIL` at migration time, created first so the backfill has a real id to point at |
| New modules | Django migrations in `accounts`, `wallet`, `notes` — a second runner, which is acceptable because they are disjoint table sets |
| Version stamp | PostgreSQL has no `PRAGMA user_version`; a `schema_version` table replaces it for the engine's own runner |
| The migration test | `tests/test_migrations.py` upgrades a database built by the *previous* version. **Both** runners need that test — a fresh database only proves the schema parses |
| Rollback | Forward-only, consistent with Rule 4. A bad migration is corrected by another migration, not by a down-step that drops a column holding data |

---

## 8. API design

### 8.1 Contract changes to what exists

The existing contract (`docs/API_REFERENCE.md`) encodes three rules, all of which survive
unchanged: integer minor units, the server computes and the client formats, and currencies are
never added together. Two things change:

1. **The Authentication section is rewritten.** "There is no `owner` column and no per-row
   scoping, because there is nobody else to scope against" becomes false. Authentication
   establishes *which* user; authorization scopes every query to them.
2. **401 semantics narrow.** Today a correctly signed token for the wrong Google account is a
   401 deliberately indistinguishable from a bad token. Under multi-user, a valid token is a
   valid session — the wrong-account case disappears, and what replaces it is a **404 for
   somebody else's record**, never a 403. A 403 would confirm the record exists.

Everything else is additive. Existing endpoints keep their paths, their shapes and their
status codes; they gain an owner scope the client cannot see.

### 8.2 Conventions the new endpoints follow

Taken from the existing contract rather than invented:

- Base path `/api/v1/`, JSON in and JSON out, written-out `urlpatterns` rather than a router.
- List envelope: `count`, `total_count`, `limit` (default 50, cap 200), `offset`, `next_offset`.
  `count` is the filtered total, `total_count` the unfiltered one — together they let a client
  tell "you have nothing yet" from "nothing matches", which need different words.
- Unrecognised query values are **400, not silence**.
- `idempotency_key` on creates: a retry with the same key returns the first attempt's record
  with **200** rather than 201.
- 400 bodies are keyed by the field the client sent. 401 is `{"detail": ...}`. 404 is
  `{"detail": "Not found."}`.
- Derived values come down the wire computed (Rule 1 generalised): `days_until_expiry`,
  `expiry_state`, `storage_used_bytes`, `quota_bytes`.
- Every refusal is a code in `refusals.py` with a sentence in both languages; no interface
  words a rule itself.

### 8.3 `accounts`

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/api/v1/account/` | The signed-in user's profile, entitlements and storage usage |
| `PATCH` | `/api/v1/account/` | `display_name`, `phone`, `country`, `preferred_currency`, `preferred_language` |
| `POST` | `/api/v1/account/export/` | Request a full data export — **202** with a job reference |
| `DELETE` | `/api/v1/account/` | Request deletion; sets `deleted_at`, schedules a purge, **202** |

```json
{
  "email": "user@example.com",
  "display_name": "A. Mwinamira",
  "country": "TZ",
  "preferred_currency": "TZS",
  "preferred_language": "sw",
  "plan": "free",
  "storage": { "used_bytes": 18446744, "quota_bytes": 104857600, "document_count": 7 },
  "entitlements": { "ocr": false, "transcription_minutes": 0, "advanced_reports": false }
}
```

`storage` and `entitlements` are computed server-side and **authoritative** (strategy §5). A
client that decides locally whether a feature is paid for is a client that can be edited.

### 8.4 `wallet` — documents

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/api/v1/documents/` | List. Filters: `kind`, `search`, `expiring_within_days`, `include_deleted`, plus the standard page/order parameters |
| `POST` | `/api/v1/documents/` | Create metadata. `idempotency_key` accepted |
| `GET` `PATCH` `DELETE` | `/api/v1/documents/{id}/` | 404 for another user's record. `DELETE` is soft; **204** |
| `GET` | `/api/v1/document-kinds/` | The closed, localized set |
| `POST` | `/api/v1/documents/{id}/files/` | Begin an upload — returns a ticket (§8.6) |
| `POST` | `/api/v1/documents/{id}/files/{file_id}/confirm/` | Finish it; queues OCR |
| `GET` | `/api/v1/documents/{id}/files/` | The files on a document |
| `GET` | `/api/v1/documents/{id}/files/{file_id}/download/` | **200** with a signed, expiring URL |
| `DELETE` | `/api/v1/documents/{id}/files/{file_id}/` | **204** |
| `GET` | `/api/v1/documents/{id}/files/{file_id}/ocr/` | Extracted text, or **409** while `ocr_state` is `queued` |

The document object:

```json
{
  "id": 12,
  "kind": "driving_licence",
  "kind_label": "Driving licence",
  "title": "Driving licence",
  "document_number": "••••••7781",
  "issuing_authority": "TRA",
  "issued_on": "2022-04-11",
  "expires_on": "2027-04-10",
  "days_until_expiry": 489,
  "expiry_state": "valid",
  "file_count": 2,
  "byte_size": 2184310,
  "ocr_state": "done",
  "created_at": "2026-12-01T09:14:00Z",
  "updated_at": "2026-12-01T09:14:00Z"
}
```

- `kind_label` is localized by the server; `kind` is the stable machine value. Both travel,
  because a client needs one to switch on and the other to display.
- `document_number` is **masked by default**. The full value requires
  `?reveal=true`, is logged as an access event (§11.7), and is never included in a list
  response. A number that appears in every list payload is a number in every client cache.
- `days_until_expiry` and `expiry_state` (`valid` / `expiring_soon` / `expired`) are computed
  server-side — Rule 1 generalised. The app must not subtract dates to decide a badge colour.

### 8.5 `wallet` — sharing

| Method | Path | Auth | Purpose |
|---|---|---|---|
| `POST` | `/api/v1/documents/{id}/shares/` | Owner | Create a share. Body: `expires_in_hours` (required, capped), `max_views` (optional) |
| `GET` | `/api/v1/documents/{id}/shares/` | Owner | Active shares, with `view_count` |
| `DELETE` | `/api/v1/documents/{id}/shares/{share_id}/` | Owner | Revoke; **204** |
| `GET` | `/api/v1/shares/{token}/` | **None** | Resolve a share — the QR target |

```json
{
  "id": 3,
  "share_url": "https://app.lifepilot.co.tz/s/9f2c…",
  "qr_payload": "https://app.lifepilot.co.tz/s/9f2c…",
  "expires_at": "2026-12-08T09:00:00Z",
  "max_views": 3,
  "view_count": 0
}
```

Design constraints, all security-bearing:

- The token is returned **once, at creation**, and only its hash is stored. A listing shows
  metadata, never the token.
- `expires_at` is **mandatory** and server-capped. There is no permanent share.
- Expired, revoked, view-exhausted and never-existed all return the **same 404**. Different
  responses let someone enumerate which tokens were once real.
- `GET /shares/{token}/` is unauthenticated and therefore the most exposed endpoint in the
  product. It needs its own aggressive throttle (§11.8), must return metadata plus a
  short-lived file URL rather than the bytes, and must never include `document_number`.

### 8.6 Uploads — the two-step ticket

**A9 is a blocker here:** `DEFAULT_PARSER_CLASSES` is `JSONParser` only, so no endpoint can
accept a file today. `MultiPartParser` should be added **on the upload view**, not globally —
a service that accepts multipart everywhere accepts it on endpoints that have no reason to.

The flow, chosen so one client code path serves both providers:

```
1. POST /documents/{id}/files/
   { "content_type": "image/jpeg", "byte_size": 1844310, "checksum_sha256": "…" }
   -> 201 { "file_id": 88, "upload_url": "…", "method": "PUT", "expires_at": "…" }

2. PUT <upload_url>  (bytes; straight to object storage in production)

3. POST /documents/{id}/files/88/confirm/
   -> 200 { file object, "ocr_state": "queued" }
```

Why not a plain multipart POST to the API: streaming a 10 MB scan through a WSGI worker on a
Tanzanian mobile connection occupies that worker for the length of the transfer. The ticket
sends bytes to the object store directly and leaves the API handling two small JSON requests.
The local development provider issues an `upload_url` pointing at its own loopback endpoint, so
the client flow is identical in development and production — which is what keeps the mock
repository honest.

The cost is orphan objects when a client abandons between steps 2 and 3. That is what
`upload_state` and a scheduled sweep in §7.3 are for.

Server-side limits, enforced at step 1 so a client learns before uploading:

| Limit | Value | Refusal |
|---|---|---|
| Per-file size | 10 MB images, 25 MB PDFs | `wallet.file.too_large` |
| Content type | `image/jpeg`, `image/png`, `image/heic`, `application/pdf` | `wallet.file.type.unsupported` |
| Per-document files | 10 | `wallet.document.files.too_many` |
| Account quota | plan-dependent | `wallet.quota.exceeded` |

Declared type is checked against **sniffed content** at confirm time, not trusted from the
header — see §11.6.

### 8.7 `notes`

| Method | Path | Purpose |
|---|---|---|
| `GET` `POST` | `/api/v1/notes/` | Filters: `search` (full-text), `folder`, `tag`, `is_pinned` |
| `GET` `PATCH` `DELETE` | `/api/v1/notes/{id}/` | Soft delete; **204** |
| `GET` `POST` | `/api/v1/folders/` | |
| `GET` `PATCH` `DELETE` | `/api/v1/folders/{id}/` | A `parent_id` that would create a cycle is **400** `notes.folder.cycle` |
| `GET` `POST` | `/api/v1/tags/` | |
| `DELETE` | `/api/v1/tags/{id}/` | Detaches from notes; does not delete them |
| `POST` `GET` | `/api/v1/notes/{id}/attachments/` | Same ticket flow as §8.6 |
| `DELETE` | `/api/v1/notes/{id}/attachments/{attachment_id}/` | |

`search` uses the `tsvector` column. Following the existing transactions convention, **every
word must match** — a second word narrows, which is what someone typing one expects.

### 8.8 Refusal codes to add

Following the established `<domain>.<thing>.<problem>` convention (107 codes exist today).
Each needs an entry in `refusals.py` and a sentence in **both** languages; `tests/test_api_refusals.py`
fails on a code with one language, a blank string, or Kiswahili that copies the English.

**wallet** — `wallet.document.unknown` · `wallet.document.kind.unknown` ·
`wallet.document.title.required` · `wallet.document.files.too_many` ·
`wallet.document.expiry.before_issue` · `wallet.file.too_large` ·
`wallet.file.type.unsupported` · `wallet.file.checksum.mismatch` · `wallet.file.not_stored` ·
`wallet.quota.exceeded` · `wallet.share.expired` · `wallet.share.revoked` ·
`wallet.share.views_exhausted` · `wallet.share.duration.too_long` · `wallet.ocr.pending` ·
`wallet.ocr.unavailable` · `wallet.ocr.unreadable`

**notes** — `notes.note.unknown` · `notes.note.title.required` · `notes.note.title.too_long` ·
`notes.folder.unknown` · `notes.folder.cycle` · `notes.folder.name.taken` ·
`notes.folder.depth.exceeded` · `notes.tag.unknown` · `notes.tag.name.taken` ·
`notes.attachment.too_large` · `notes.attachment.type.unsupported`

**account** — `account.not_found` · `account.deleted` · `account.export.pending` ·
`account.language.unsupported` · `account.currency.unsupported`

### 8.9 Status codes for the new surface

| Status | When |
|---|---|
| 200 | Read; an idempotent retry that created nothing |
| 201 | Created |
| 202 | Accepted for asynchronous work — export, deletion purge |
| 204 | Deleted |
| 400 | Validation, keyed by field |
| 401 | Missing, invalid or expired credential |
| 404 | No such record **or not yours**, and for every dead share token |
| 409 | A state conflict — `ocr_state` still `queued`, confirming a file with no bytes |
| 413 | A body over the configured cap, where the platform rejects before the view |
| 429 | Over a throttle, with the wait in seconds |
| 500 | A bug; detail to the log, not the client |

---

## 9. Mobile architecture impact

### 9.1 Features

Two new features under `mobile/lib/features/`, `wallet/` and `notes/`, each following the
existing shape: `domain/` pure Dart, `data/` with **both** an `api_*_repository.dart` and a
`mock_*_repository.dart`, `presentation/{providers,screens,widgets}`.

The mock plays the server including its refusals, which is what keeps the app reviewable with
no backend provisioned. With uploads, quotas and OCR involved that property becomes more
valuable, not less: the mock must simulate a queued OCR that completes, a quota refusal, an
upload that fails mid-flight, and an expired share. Those states are otherwise reachable only
by breaking a real server on purpose, and the existing Review controls pattern (Profile &
settings → Review controls, plus the long-press on the welcome screen's brand mark) is where
they belong.

Other constraints carried over unchanged: no literal colours, text styles, radii or paddings in
a screen — a screen needing something the system lacks adds it to the system. Credentials go to
`CredentialStore`; everything else to `KeyValueStore`.

**New for Release 1:** a document is a file on disk before it is an upload. Camera, gallery and
file-picker permissions, a scan review step, and an upload queue that survives the app being
backgrounded are all new ground for this codebase. None of it is hard; all of it is more than
the existing features needed, and it should be scoped as such.

### 9.2 Navigation (A15)

The app has five tabs and all five are finance: `/home`, `/transactions`, `/budgets`, `/goals`,
`/assistant`. The strategy's five are platform-wide, so four collapse into one.

| Strategy §4 | Route | Holds |
|---|---|---|
| Home — LifePilot Today | `/home` | Cross-module day view; the finance dashboard becomes a card in it |
| Finance | `/finance` | Transactions, budgets, goals, reports — today's four tabs |
| Organize | `/organize` | Smart Wallet, Knowledge Hub, Recorder |
| My Day | `/my-day` | Tasks, calendar, reminders (Release 3) |
| AI | `/assistant` | Unchanged |

Two things make this cheaper than it looks; one makes it costlier.

*Cheaper:* `mobile/lib/core/router/routes.dart` holds every path as a named constant, so
existing paths stay valid beneath the Finance branch and no deep link or test breaks. And the
reports screens already sit outside the tab bar, which is the pattern the collapse generalises.

*Costlier:* the tabs are branches of a stateful shell, each preserving its own position. Folding
four branches into one means transactions, budgets and goals share a navigation stack where
they had three, and "go to budgets, then back" stops meaning what it meant. That deserves a
deliberate decision in the phase that does it rather than a surprise in review.

Recommended for the phase that introduces Organize, not before. An empty tab is worse than a
tab that is not there yet.

---

## 10. Localization requirements

English and Kiswahili are both complete everywhere and that is enforced by tests. Release 1
inherits the obligation in full; no new module gets an exemption, and none should want one.

| Surface | Where the words go |
|---|---|
| App | `mobile/lib/l10n/app_en.arb` **and** `app_sw.arb`, then `flutter gen-l10n` |
| Server refusals | `src/lifepilot/refusals.py` — a code and its parts |
| CLI / dashboard | `phrases.CATALOGUE`, both languages, code spelled literally at the call site |

Three Release 1 specifics worth deciding before they are discovered:

1. **Document kinds are localized by the server** (`kind_label`, §8.4) and must not be a
   database string. A closed enum in code is the only shape that can carry two languages.
2. **OCR has a language, and it is not the interface language.** A Kiswahili-speaking user may
   photograph an English certificate. `ocr_result.language` is detected and stored per result,
   and the UI must not assume the two agree.
3. **Expiry notifications store a shape, not a sentence** (`docs/NOTIFICATIONS.md` §5). The
   server records the document and the window; the app writes the words at read time, so
   switching language does not leave old notices in the old one.

`test/l10n/translations_test.dart`, `tests/test_api_refusals.py` and `tests/test_phrases.py` all
fail on a key in one language and not the other, a differing placeholder, anything blank,
Kiswahili that copies the English, and **a key nothing reads**. A dead key is worse than a
missing one: it looks translated, so the next person who wants that word writes a second copy.

---

## 11. Security assessment

Not a security audit — that is Release 6, Phase 27, and it should still happen. This is what a
read of the code surfaced, ordered by what Release 1 changes.

### 11.1 Transport (A12)

`network_security_config.xml` is carefully written: `cleartextTrafficPermitted="false"` on the
base config, exceptions by exact host only, and `ApiConfig` independently refuses an `http://`
base URL outside private ranges — so the app will not ask and the platform will not allow.

Two problems. It carries **two hardcoded DHCP addresses** (`192.168.110.145`, and
`192.168.1.197` added in the uncommitted change), with the file's own comment explaining why
that churns. And more importantly, **the exception exists for a home-server deployment that
multi-user replaces.** A product serving many users over the internet is TLS-only.

**Recommendation:** remove the cleartext exceptions entirely in Phase 1b, keeping at most
`10.0.2.2` and loopback behind a debug-only build flavour. Extending the list is the wrong
direction.

### 11.2 Authentication and session (A3, A13)

What is right, and worth keeping: Google ID tokens are verified on every request against
Google's keys — signature, expiry, issuer, **and audience**, the last being the one that is easy
to omit and fatal to omit. The static token path is off unless configured and uses a
constant-time comparison. Tokens are never logged.

Three changes:

1. **`LIFEPILOT_OWNER_EMAIL` must be deleted, not deprecated (A3).** Today an unset value
   refuses every request, which is the right failure. After §6.1, any code path still consulting
   it authorises by the wrong question — it would answer "is this the owner?" when the question
   has become "which user is this?". A stale comparison left in place is a path that admits
   exactly one user and silently denies everyone else, or worse, treats one user's records as
   everyone's. It goes in the same change that adds the user model.
2. **First sign-in creates an account**, which is a new trust boundary: anyone with a Google
   account can now obtain one. Registration policy (open, invite, or allow-list) is a product
   decision that should be made before launch, not discovered at it.
3. **Token lifetime (A13).** `credential_vault.dart` is explicit that there is no refresh
   token — *"it is reissued by asking Google again rather than by being refreshed here"* — and
   the client refreshes in the background at launch. Google ID tokens last about an hour. For
   today's request pattern (short, idempotent reads) a 401 mapped to "your sign-in has expired"
   is acceptable. For a 10 MB upload over a weak connection it is not: the user loses the
   transfer, not just the request. **Recommendation:** on 401, attempt a silent reissue and
   retry once, before Phase 4 ships uploads.

### 11.3 Tenancy isolation — the primary risk (A1, A11)

Covered in §5.1 and §12.3; restated here because it is the security finding that matters most.
After multi-user, a query without an owner scope is a cross-account leak. Mitigations: ownership
as a required argument (§6.1), an isolation test per endpoint (§12.3), 404 rather than 403 for
another user's record (§8.1), and child tables reaching ownership through their parent so there
is one join to get wrong (§7.1).

**The web dashboard (A11)** is a related exposure. It has no authentication, runs on
`http.server`, and is loopback-only by design — correct for one user on their own machine, and
a read-only window onto *every* ledger once the database holds many. It must not grow
authentication (it is not that kind of program) and must not be exposed. **Recommendation:**
keep it, loopback-only, operating on an explicitly named local account.

### 11.4 Data at rest

| Item | Requirement |
|---|---|
| `document_number` | Encrypted at rest, masked in every response by default, full value only on explicit `?reveal=true`, never in a list payload (§8.4) |
| Document and audio bytes | Private bucket, server-side encryption, **never public-read** |
| Encryption keys | Not in the repository, not in environment variables committed anywhere; rotation path documented before launch |
| Database backups | Encrypted, and treated as ledgers — `.gitignore` is already deliberately broad about `data/*.db.*` and `data/*backup*`; **do not narrow those patterns** |
| Soft-deleted rows | Purged on a schedule, not retained indefinitely, or the deletion promise in strategy §7 is not kept |

### 11.5 Document sharing

The design in §8.5 is the security-bearing part of Smart Wallet, because it is the one feature
that deliberately gives a third party access. Its constraints, restated as requirements: tokens
stored hashed and shown once; mandatory, server-capped expiry; identical 404 for expired,
revoked, exhausted and non-existent; metadata plus a short-lived file URL rather than bytes;
never `document_number`; its own aggressive throttle; and every resolution recorded as an audit
event so an owner can see who opened what.

### 11.6 Upload handling

| Threat | Mitigation |
|---|---|
| Oversized upload | Size declared at ticket time and enforced at the edge; platform-level body cap |
| Type spoofing | **Sniff the content at confirm time**; never trust the declared `content_type` or the extension |
| Decompression and render bombs | Cap PDF page count and image pixel dimensions before any OCR or thumbnail work |
| Resource exhaustion in OCR | Per-job timeout, per-account concurrency cap, worker memory limit |
| Stored XSS via filename or OCR text | Escape on output; the existing dashboard discipline (descriptions escaped, tooltips via `textContent`) is the right precedent |
| SSRF via a fetched URL | Do not accept a URL to import from in Release 1 |
| Malware passed between a user's devices | Out of scope for Release 1; state that explicitly rather than implying scanning happens |

### 11.7 Logging and audit (A10)

Strategy §3 lists `audit` as a backend module and §7 requires audit logging and "no sensitive
information in application logs". **Neither exists** — a grep for `audit` across `src/` and
`backend/` returns nothing, and logging is a single console handler with `api.authentication`
raised to INFO.

The existing discipline is good as far as it goes (tokens never logged, rejected credentials
logged without the credential, provider detail kept server-side). What Release 1 adds is a
category of event that genuinely needs a durable record:

- a document created, read with `?reveal=true`, or deleted
- a share created, resolved, or revoked — with the resolution's source address
- an export requested, an account deletion requested
- a sign-in from a new device

**Recommendation:** a minimal `audit` app in Phase 1b — append-only table, owner-scoped, no
document contents and no numbers in the rows, readable by the owner. Building it now is far
cheaper than reconstructing who saw what later, and "who opened my shared passport" is a
question users will actually ask.

### 11.8 Rate limiting and quotas (A8)

`DEFAULT_THROTTLE_RATES` defines `voice` and `assistant`; there is **no
`DEFAULT_THROTTLE_CLASSES`**, so throttling applies only where a view opts in. Most endpoints
are unthrottled. That was tolerable for one authenticated user on a home server. It is not for
a public product with an unauthenticated share endpoint and an upload path.

**Recommendation:** a default authenticated throttle, a stricter one on uploads and OCR, and the
strictest on `GET /shares/{token}/` — keyed by address, since that caller has no account.

### 11.9 Compliance

Strategy §7 asks that Tanzanian personal data protection requirements be assessed. Tanzania has
personal data protection legislation and a supervisory authority, and obligations plausibly
relevant here include controller registration, lawful basis, data subject rights, breach
notification, and conditions on cross-border transfer — the last of which bears directly on
Q4's storage region.

**This review is not legal advice and did not verify the current statutory detail.** The
recommendation is to obtain a written assessment from someone qualified before launch, and to
treat the storage-region decision in Q4 as having a compliance input and not only a latency
one. Two further items belong in the same assessment: **meeting-recording consent** (Release 2
records people who are not the user, and consent requirements vary by jurisdiction), and AI
processing consent where content leaves the system to a provider.

---

## 12. Testing: results and strategy

### 12.1 Baseline, run at `17db773`

| Suite | Command | Result |
|---|---|---|
| Python | `pytest` | **1120 passed** in 75.95s |
| Dart static analysis | `flutter analyze` | **No issues found** (59.9s) |
| Dart | `flutter test` | **1491 passed** |

**2,611 tests, all green.** This is the real baseline, run for this review, not a figure carried
over from a document. Nothing in this phase changed any of it.

### 12.2 What the existing suite is good at

Worth stating, because Release 1 should extend this rather than invent a parallel style:

- **Migrations are tested properly.** `tests/test_migrations.py` upgrades a database built by
  the *previous* version. A fresh database only proves the schema parses.
- **Localization is enforced, including dead keys.** A key nothing reads fails the suite.
- **Language is pinned per test** (`LIFEPILOT_LANGUAGE=en`), so English assertions do not depend
  on the machine's locale, and the whole suite can be re-run under `LIFEPILOT_LANGUAGE=sw`.
- **The API tests need no `pytest-django` and no migration step**, because the API has no ORM.
  That changes with F2 — see 12.4.
- **Golden screenshots** exist for review of states that are hard to reach.

### 12.3 The test category that does not exist and must

**Cross-account isolation.** It does not exist today because it could not: there has only ever
been one account. It becomes the most important category in the suite.

The shape: a fixture creating two accounts, the second owning nothing, and then — **for every
endpoint** — asserting that the second receives 404 or an empty page for the first's records.
Not a sample of endpoints. Every one, mechanically, including the ones added later; a
parametrised test over the URL table is the only version of this that stays complete.

Three more isolation tests that are not per-endpoint:

- Every function in `services.py` that reads or writes rejects a call with no `owner_id`
  (Rule 5 is only real if a test proves it).
- A share token resolves only to its own document, and a revoked one resolves to nothing.
- A storage key from one account is not readable through another account's download endpoint.

### 12.4 What Release 1 must add

| Area | Tests |
|---|---|
| Identity | Account creation on first sign-in; a second account is a separate world; `LIFEPILOT_OWNER_EMAIL` no longer consulted |
| Migrations | `user_id` added additively and backfilled; both runners tested against a database built by the previous version |
| Database seam | The same engine assertions pass on SQLite and PostgreSQL; the `schema_version` table behaves like `PRAGMA user_version`, including an interrupted migration being retried |
| Storage seam | The local provider round-trips; the ticket flow; an abandoned upload becomes an orphan and is swept |
| Uploads | Size, type and quota refusals; sniffed type beating a spoofed header; checksum mismatch |
| OCR jobs | Idempotent on re-run; owner-scoped; a failure sets `ocr_state` rather than losing the file |
| Sharing | Expiry, revocation, view cap; identical 404 for all four dead cases; no `document_number` in the payload |
| Notes | Folder cycle rejected; full-text search narrows on a second word; soft delete hides without destroying |
| Localization | Every new refusal code in both languages; every new ARB key in both; no dead keys |
| Mobile | Mock repositories reproducing every server refusal; golden screenshots for the new screens and for queued/failed OCR, quota reached, and expired share |
| Regression | The 2,611 existing tests stay green; ownership threaded through the engine either keeps them green or says so immediately |

Note the consequence of F2 for 12.2's last point: once the API talks to PostgreSQL through the
ORM for new modules, the API tests acquire a database dependency they do not have today. That
is a real cost of Option A and should be budgeted — likely `pytest-django` for the new apps,
while the engine's own tests stay on SQLite and stay fast.

### 12.5 Process gap (A14)

There is no CI and no linter; `pytest` is the gate but nothing enforces it on push. That was a
reasonable trade for one developer on one pillar. With three more backend apps, a worker, two
databases and a cross-account isolation suite whose whole value is that it always runs, it
stops being reasonable. **Recommendation:** add CI running `pytest`, `flutter analyze` and
`flutter test` on push during Phase 1b. It is an afternoon, and it is the thing that keeps the
isolation tests meaningful.

---

## 13. Risk register

Likelihood and impact are for Release 1 unless stated.

| # | Risk | L | I | Mitigation |
|---|---|---|---|---|
| **R1** | **Tenancy leak during the single→multi-user conversion.** 104 SQL sites, ~60 service functions, one missed scope | Med | **High** | Ownership as a required argument (§6.1); per-endpoint isolation suite (§12.3); 404 not 403; review gate on every query touched |
| **R2** | Database path decided late, so Smart Wallet is written against the wrong engine and rewritten | — | — | **Closed 2026-12-07.** Option A approved before Phase 1b; the seam lands before any new schema |
| **R3** | SQLite single-writer contention under real multi-user load | — | — | **Closed 2026-12-07** by choosing Option A. WAL and `busy_timeout` still apply to the local SQLite path |
| **R15** | **The dialect seam itself.** A query behaves differently on the two dialects — passing on SQLite in CI, wrong on PostgreSQL in production, across 104 call sites | Med | **High** | Run the engine suite against **both** dialects in CI, not just SQLite (§12.4); convert placeholders mechanically rather than by hand; treat any hand-written dialect branch as a finding |
| **R4** | **Scope.** Six pillars, 30 phases, 5 releases against one pillar delivered so far | **High** | High | Governance §8 one-phase-at-a-time already mitigates; keep Release 1 to Wallet + Notepad and resist pulling Release 2 forward |
| **R5** | **Unit economics unvalidated.** Premium at TZS 5,000–10,000/month must cover OCR, transcription, AI and storage per user | **High** | **High** | Model per-user cost at assumed usage *before* Release 2 commits to transcription; Release 5's cost controls may need to move earlier |
| **R6** | Google-only sign-in excludes users without a Google account and couples the product to one provider | Med | Med | Accepted for launch; the user model has no password field but can gain one additively (§6.1) |
| **R7** | Offline expectation. The app is online-only for API data; documents and notes raise the expectation that they are there without signal | High | Med | Release 6 addresses offline; decide in Release 1 whether a cached document list is in scope and say so |
| **R8** | ID token expiry mid-upload loses a large transfer on a weak connection | Med | Med | Silent reissue and one retry on 401 before Phase 4 (§11.2) |
| **R9** | Storage abuse or runaway cost from uploads and OCR | Med | Med | Per-file caps, per-account quota, throttles, orphan sweep (§8.6, §11.8) |
| **R10** | Data-protection non-compliance, including cross-border transfer of identity documents | Med | **High** | Written legal assessment before launch; Q4 treats storage region as a compliance decision (§11.9) |
| **R11** | Superseded proposals in `docs/` mislead implementation | Med | Low | `CLAUDE.md` already flags them; this document is explicit about what it supersedes (§16) |
| **R12** | No CI, so a regression in a module nobody is touching ships quietly | Med | Med | CI in Phase 1b (§12.5) |
| **R13** | Meeting-recording consent exposes users legally (Release 2) | Med | **High** | In the §11.9 legal assessment; in-app consent UX designed before Release 2 builds recording |
| **R14** | Play Billing plus backend entitlement verification is more work than "subscription screen" implies (Release 5) | Med | Med | Entitlements are already modelled server-authoritative from Release 1 (§8.3), which is the hard half done early |

R2 and R3 closed on 2026-12-07. Two risks still need a decision **before Phase 4**: R5 (the
pricing and unit-cost model) and R10 (Q4, hosting and storage region). R15 is new, created by
the Option A decision, and is the risk Phase 1b itself carries.

---

## 14. Roadmap amendment — approved 2026-12-07

The roadmap has Phase 2 as *"Smart Wallet Backend and Database"*. That phase cannot be built
first: its first table needs an owner, and the owner does not exist.

**Approved: one phase inserted between 1 and 2 — "Phase 1b: Identity, Database and Storage
Foundation":**

1. Collect the 15 stray `.execute` calls into `db.py` (§4.1).
2. The driver seam, PostgreSQL configured, and the `schema_version` table that replaces
   `PRAGMA user_version` (§6.2).
3. The `accounts` app, the custom user model, and Google sign-in creating accounts (§6.1).
4. `user_id` on the existing finance tables — additive, backfilled (§7.6).
5. Ownership as a required argument through `services.py`; per-row scoping in the views;
   `permissions.py` rewritten; `LIFEPILOT_OWNER_EMAIL` deleted (§6.1, §11.2).
6. The storage seam with its local provider — no uploads yet, just the seam (§6.5).
7. A minimal `audit` app (§11.7), CI (§12.5), and the cross-account isolation suite (§12.3).
8. Documentation corrected: `API_REFERENCE.md` §Authentication, `BUDGETS.md`, `SAVINGS.md`,
   `ASSISTANT.md`, and the D4 row (§5).

Nothing in that list is user-visible, which is exactly why it is tempting to skip and why
skipping it is expensive. It is also the phase where the 2,611 existing tests earn their cost:
ownership threaded through the engine either keeps them green or tells you immediately that it
did not.

Everything downstream keeps its number and its scope.

### 14.0 Sequencing within Phase 1b

The eight steps are not independent, and doing them out of order means redoing them:

```
1 collect SQL        ──→ 2 driver seam + PostgreSQL ──→ 4 user_id on finance tables
                                    │                            │
                     3 accounts app ─┴──→ 5 ownership threaded ───┘
                                              │
                          7 isolation suite ──┘   (must follow 5, and gates the phase)

6 storage seam    independent — may run in parallel with 1–5
7 audit app, CI   CI first, so steps 1–5 are checked by it as they land
8 documentation   last, once the code has settled
```

Step 1 before step 2 because a seam cannot sit under queries that are not yet collected.
Step 3 before step 4 because the backfill needs a real account id to point at (Q3). Step 5
before step 7 because the isolation suite tests what step 5 enforces — and step 7 is the gate
on the whole phase, not a formality at the end of it.

**Phase 1b is approved but not yet assigned.** Per governance §8, implementation waits for an
explicit instruction to begin.

### 14.1 The architectural rules, amended for the platform

Rules 1 and 3 need wording that covers modules that are not about money. Rules 2 and 4 are
unchanged and now matter more.

**Rule 1 — One engine; derived values are computed server-side.** *(generalised)* If a number,
count, percentage or status appears on a Flutter screen, an HTML page or in an API response,
server code produced it. The money heuristic stands and extends: Dart summing attachment sizes
against a quota, counting documents near expiry, or deciding whether an allowance is exhausted
is the same defect as Dart adding two `*Cents` values.

**Rule 2 — Integer minor units cross every boundary.** *(unchanged)* Never float, never
`Decimal`, never a formatted string as the only representation. `currency_digits` travels with
the amount; currencies are never summed. Byte sizes and durations follow the same discipline for
the same reason: integers, smallest unit, unit named in the field name.

**Rule 3 — The domain layer takes no web framework.** *(amended)* `src/lifepilot/` imports no
Django, no DRF, no HTTP. It **may** import a database driver, declared as an optional extra, so
the engine runs on PostgreSQL when served and SQLite when run locally; `pip install -e .` still
works with no driver and no network. HTTP still stops at `backend/`. Byte custody — storage, OCR,
transcription — lives in `backend/` and never in the engine.

**Rule 4 — Database changes are additive and versioned.** *(unchanged, and now harder)* No
`DROP`, no type change, no rename. New columns arrive with a `DEFAULT`, `user_id` included.
Migrations go through a runner, and the migration test upgrades a database built by the previous
version. With two runners, both need that test.

**Rule 5 — Ownership is a required argument, not a filter.** *(new)* Any function reading or
writing stored records takes its owner explicitly. Never implicit in middleware, a thread-local
or a default parameter. An omitted required argument fails loudly in the test suite; an omitted
optional filter leaks one user's records to another, quietly, in production.

---

## 15. Decision log

Continuing the series in `docs/EXISTING_DATABASE_ASSESSMENT.md` §7.

| # | Decision | Status | Note |
|---|---|---|---|
| D4 | No `user_id` on any table | **Reopened 2026-12-07; superseded by D11** | Closed as "correct by design" on 2026-11-26; the platform strategy reverses it |
| D11 | LifePilot is multi-user from Release 1 | **Approved 2026-12-07** | Product owner decision. Drives D12–D19 |
| D12 | PostgreSQL everywhere; the engine gains a driver seam | **Approved 2026-12-07 (Q1)** | §6.2 Option A. Options B and C rejected. Amends Rule 3; creates R15 |
| D13 | Custom Django user model, email identifier, no password field | **Recommended** | Google Sign-In only at launch; a password column is addable additively |
| D14 | Byte custody lives in `backend/` apps, not the engine | **Recommended** | §6.3. Rule 3 amended to permit a driver, not a framework |
| D15 | Celery + Redis; decided now, installed at Phase 4 | **Recommended** | Jobs idempotent and owner-scoped from the first one |
| D16 | Storage behind `LIFEPILOT_STORAGE_PROVIDER`; signed expiring URLs; bytes never in the database | **Recommended** | Follows the existing extraction/assistant seam pattern |
| D17 | Insert Phase 1b before Smart Wallet's backend | **Approved 2026-12-07 (Q2)** | §14. Approved, not yet assigned |
| D18 | Two-step upload ticket rather than multipart through the API | **Recommended** | §8.6. One client flow for both providers |
| D19 | A minimal `audit` app lands in Phase 1b, not Release 6 | **Recommended** | §11.7. Strategy §3 and §7 both require it |
| D20 | Remove cleartext HTTP exceptions rather than extending them | **Recommended** | §11.1 |
| D21 | The existing ledger backfills to the first account | **Approved 2026-12-07 (Q3)** | §7.6. The account matching `LIFEPILOT_OWNER_EMAIL` is created before the backfill runs |

---

## 16. Approvals requested and files changed

### 16.1 The four questions, and where they stand

| | Question | Status |
|---|---|---|
| **Q1** | Database: Option A or Option B? (§6.2) | **Option A approved** 2026-12-07 — PostgreSQL everywhere, driver seam, staged before Smart Wallet |
| **Q2** | Approve the Phase 1b insertion? (§14) | **Approved** 2026-12-07 |
| **Q3** | Does the existing ledger belong to the first account? (§7.6) | **Approved** 2026-12-07 — backfill to the account matching `LIFEPILOT_OWNER_EMAIL` |
| **Q4** | Production hosting and storage region (§11.9, R10) | **Open.** Blocks Phase 4, not Phase 1b |

**Q4 in full.** Multi-user means PostgreSQL, Redis, a worker and an object store somewhere other
than a home server. The region is a latency question for a Tanzanian user base *and* a
cross-border-transfer question for identity documents. It is needed before Phase 4 uploads
anything, and it carries cost implications worth knowing early. Phase 1b can proceed without it:
that phase introduces no hosting and moves no bytes — its storage work is the seam and a
local-filesystem provider (§6.5, step 6).

**Two further decisions, not blocking but worth making consciously rather than discovering:**
registration policy — open, invite, or allow-list, now that first sign-in creates an account
(§11.2) — and whether offline access to documents is in Release 1 scope (R7).

**One business decision outside this phase's scope** that bears on Release 2 and should not wait
for it: the unit-cost model behind the TZS 5,000–10,000 price point (R5).

### 16.2 Files changed by this phase

| File | Change |
|---|---|
| `docs/RELEASE_1_PHASE_1_REVIEW.md` | **New** — this document; the complete Phase 1 review. Revised 2026-12-07 to record the Q1–Q3 decisions |
| `docs/PLATFORM_FOUNDATION.md` | Removed — an earlier, shorter draft of this same review, wholly contained in it |

**No source, schema, migration, test or data file was modified.** The verification baseline in
§12.1 was run against the unmodified tree and is unaffected: `pytest` 1120 passed,
`flutter analyze` clean, `flutter test` 1491 passed.

### 16.3 Governance

Per strategy §8: the repository was inspected, previously approved work was reviewed, only this
phase was carried out, existing functionality was preserved, no unrelated refactoring was done,
actual verification results are reported in §12.1, and no UI changed so no screenshots apply.

**Phase 1 is complete. Phase 1b is approved but not assigned, and no implementation has begun.**
Per governance §8 — *never automatically proceed to another phase* — work on Phase 1b starts
only on an explicit instruction to begin it.

# Release 1 — Phase 2: Repository Inspection for Wallet, Notepad and Meeting Recorder

**Repository:** `LifePilot-Finance`
**Inspected:** 2026-12-08
**Commit inspected:** `1820b41` (`release-1/phase-1b`), working tree clean at start
**Inspected against:** the Product Implementation Directive of 2026-12-08 (Modules A, B, C),
`docs/RELEASE_1_PHASE_1_REVIEW.md`, `docs/RELEASE_1_PHASE_1B_STEP_*.md`, `CLAUDE.md` §five rules
**Scope:** inspection and planning only.

**Nothing was implemented.** No source file, schema, migration, test, configuration or data file
was modified. The three verification suites were run read-only to establish a baseline (§1.1).
This document is the whole of the phase's output.

---

## Contents

1. [Current architecture assessment](#1-current-architecture-assessment)
2. [Existing functionality inventory](#2-existing-functionality-inventory)
3. [Existing implementation gaps](#3-existing-implementation-gaps)
4. [Proposed database entities](#4-proposed-database-entities)
5. [Proposed API endpoints](#5-proposed-api-endpoints)
6. [Flutter navigation and screen structure](#6-flutter-navigation-and-screen-structure)
7. [Background processing architecture](#7-background-processing-architecture)
8. [Security and privacy considerations](#8-security-and-privacy-considerations)
9. [Phased implementation roadmap](#9-phased-implementation-roadmap)
10. [Dependencies, risks and recommended technical decisions](#10-dependencies-risks-and-recommended-technical-decisions)
11. [Decisions requiring your approval](#11-decisions-requiring-your-approval)

---

## 1. Current architecture assessment

### 1.1 Verified baseline, run for this inspection

| Suite | Command | Result |
|---|---|---|
| Python | `pytest -q` | **1375 passed, 22 skipped** in 104.96s |
| Dart static analysis | `flutter analyze` | **No issues found** (64.7s) |
| Dart | `flutter test` | **1497 passed** |

**2872 tests, all green.** Measured at `1820b41`, not carried over from a document —
`RELEASE_1_PHASE_1B_STEP_8.md` reported 1358/20 at step 8, and the two commits since then
(`3160a55`, `1820b41`) added the CLI and dashboard PostgreSQL fixtures.

### 1.2 What is actually here, measured

| Layer | Size | Notes |
|---|---|---|
| Engine, `src/lifepilot/` | **13,807 lines, 24 modules** | Zero runtime dependencies. `db.py` 2,254 · `services.py` 1,536 · `render.py` 1,241 |
| Backend, `backend/` | **7,375 lines**, 3 Django apps (`api`, `accounts`, `audit`), **31 routes** | Two ORM models only. `DATABASES` derived from `LIFEPILOT_DB` |
| App, `mobile/` | **88,508 lines**, 11 features, **30 screens** | Riverpod, go_router, hand-written repositories over `http` |
| Tests | 30 Python files (14,266 lines), 281 Dart files | 2,872 tests |
| Docs | 26 documents (10,235 lines) | Design records plus four banner-marked superseded proposals |
| Localization | **125 refusal codes × 2 languages**, **922 ARB keys × 2** | Enforced by tests, dead keys included |

### 1.3 The directive's stated architecture, against what is in the tree

| Directive §1 | Actual state | Assessment |
|---|---|---|
| Mobile: Flutter | Flutter 3.14 SDK constraint, `material_ui`, 11 features | **Matches** |
| State: Riverpod | `flutter_riverpod ^3.5.0`, provider-per-feature | **Matches** |
| Backend: Django REST Framework | DRF, no router, written-out `urlpatterns` | **Matches** |
| Database: PostgreSQL | The engine runs on **both** behind `dialect.py`; `LIFEPILOT_DB` defaults to a **SQLite file**, and the only deployment so far is a home server on SQLite | **Partly.** PostgreSQL is *supported and CI-tested*, not yet *deployed*. Hosting is open question Q4 |
| API: REST | `/api/v1/`, JSON in and out, documented contract | **Matches** |
| Storage: private object storage | Seam complete (`backend/lifepilot_api/storage.py`, 509 lines); **only the `local` filesystem provider exists**; `s3` deliberately absent from `PROVIDERS` | **Partly.** The contract is built; no bucket, and **nothing is routed to it** |
| Background jobs for OCR / transcription / AI | **Does not exist.** No broker, no worker, no job table, no scheduler. `grep` for celery/redis/rq finds only the review's own recommendation | **Absent.** The largest single gap against the directive |

Two of the directive's seven stated technologies are therefore aspirational rather than present,
and both sit on Module A's critical path.

### 1.4 The five rules, as found

| Rule | Status | Evidence |
|---|---|---|
| 1 — one engine; derived values server-side | **Holds** | Every figure routes `backend/api/ → services → db`; no minor-unit arithmetic in Dart outside chart layout |
| 2 — integer minor units across every boundary | **Holds** | `amount_minor` / `*_cents`; `totals` is a per-currency list; `Money` has no `+` |
| 3 — domain layer takes no web framework | **Holds** | `src/lifepilot/` imports stdlib, itself, and psycopg lazily. A CI job proves `pip install -e .` installs nothing |
| 4 — additive, versioned schema changes | **Holds** | `SCHEMA_VERSION = 10`, ten additive steps, `test_migrations.py` upgrades a database built by the previous version |
| 5 — ownership is a required argument | **Holds** | `owner_id` is a required keyword argument through `db.py`, `reports.py` and `services.py`; `test_isolation.py` walks the engine with `inspect` so functions added later are covered |

All five hold, and Rules 1 and 3 are already in their generalised form
(`RELEASE_1_PHASE_1_REVIEW.md` §14.1), so no further amendment is needed for these modules.
**Rule 5 is the one at risk**, for a reason worth stating plainly in §8.1: it is enforced by the
Python interpreter in the engine, and the Django ORM has no equivalent — `Model.objects.filter()`
with the owner forgotten is a silent cross-account read.

### 1.5 What Phase 1B left ready for these three modules

This is the useful half of the assessment. The foundation phase built, and never routed, almost
exactly what Modules A–C need:

- **The storage seam** — upload ticket, byte sniffing against the declared type, per-type size
  ceilings, server-generated `{owner}/{random}` keys, owner-directory containment (including the
  `4/../9/secret` case), signed expiring links, `0600`/`0700` modes, and
  `forget_everything_for(owner)`. It already issues URLs pointing at
  `/api/v1/files/upload/{token}/` and `/api/v1/files/{token}/` — **two endpoints that do not
  exist yet.**
- **The audit trail** — append-only, owner-scoped, closed event list, no free-text column. Its
  `Event` enum **already names** `DOCUMENT_CREATED`, `DOCUMENT_REVEALED`, `DOCUMENT_DELETED`,
  `SHARE_CREATED`, `SHARE_RESOLVED`, `SHARE_REVOKED`, `EXPORT_REQUESTED` and
  `DELETION_REQUESTED`, marked *(not yet raised)*.
- **Three provider seams of identical shape** — Protocol, named classes, `PROVIDERS` map,
  `provider()` factory that fails loudly. OCR, transcription and minutes generation are the
  fourth, fifth and sixth of these, and should be written to the same template.
- **The two-language mechanism** — `wording.py` + `refusals.py` + `phrases.py`, with tests that
  fail on a key in one language, a differing placeholder, Kiswahili copied from the English, or a
  key nothing reads.
- **The notification pipeline** — stored shape (`template` + `params`) rather than a frozen
  sentence, per-account preference channels, an inbox, and a device notifier on the phone.
  Document expiry and note reminders are new *templates*, not a new pipeline (§4.6).
- **The dual-repository pattern** — every mobile feature has `api_*_repository.dart` and
  `mock_*_repository.dart`, so the app stays reviewable with no backend provisioned.
- **The test harness** — per-test SQLite template copy, per-test PostgreSQL schema with a stale
  sweep, no `pytest-django`, and an isolation suite that discovers new engine functions by
  reflection.

### 1.6 Two stale statements found inside code

Not behavioural defects, but both will mislead the next reader:

- `backend/api/views.py` module docstring: *"Nothing filters by user, because there is one
  user."* Untrue since step 5 — the same file passes `owner_id=request.user.pk` in five places.
- `backend/lifepilot_api/settings.py`, the `LIFEPILOT_OWNER_EMAIL` comment: *"LifePilot is a
  single-user product (decision D4)"*. D4 was reversed by D11; the gate is now D50.

Recommended for Stage 0 — two comment edits.

---

## 2. Existing functionality inventory

### 2.1 Engine (`src/lifepilot/`) — 24 modules, standard library only

| Module | Lines | Owns |
|---|---|---|
| `db.py` | 2,254 | Schema, 9 migrations, nearly all SQL, ownership helpers (`validated_owner`, `count_unassigned`, `assign_owner`, `owners_present`, `local_owner`) |
| `services.py` | 1,536 | Orchestration for all four interfaces — 56 public functions, every stored-record one taking `owner_id` |
| `render.py` / `web.py` | 1,241 / 545 | Read-only server-rendered dashboard, SVG charts, `default-src 'none'` |
| `voice.py` | 983 | Rule-based extraction of a spoken transaction, English and Kiswahili number systems |
| `cli.py` | 869 | 12 commands over 4 groups (`rules`, `budget`, `report`, plus init/add/import/serve) |
| `phrases.py` / `refusals.py` / `wording.py` | 837 / 741 / 238 | Two-language catalogues and the one render mechanism |
| `assistant.py` | 722 | Intent reading, answer shapes, follow-ups |
| `dialect.py` | 675 | The only place SQLite and PostgreSQL differ — paramstyle, `RETURNING id`, `BIGINT`, `schema_version` |
| `notifications.py` | 548 | Notice keys, thresholds, quiet wording |
| `reports.py` | 539 | Every aggregation and derived figure |
| `savings.py` / `budgets.py` / `categorize.py` / `periods.py` | 445 / 334 / 278 / 253 | Goals, plans, rule precedence, date windows |
| `models.py` · `money.py` · `currencies.py` · `categories.py` · `filters.py` · `importers.py` | 148 · 144 · 111 · 105 · 118 · 137 | Value types, integer minor units, currency digits, the closed category enum, query objects, CSV |

### 2.2 Backend — 31 routes, 3 apps

| Group | Routes |
|---|---|
| Meta | `health/`, `categories/`, `currencies/` |
| Transactions | list/create, detail (GET/PATCH/DELETE) |
| Reports | `dashboard/summary/`, `reports/{summary,annual,comparison,categories,years}/` |
| Budgets | list, `summary/`, `months/`, detail |
| Savings | list, `summary/`, detail, `contributions/`, `withdrawals/`, `movements/` |
| Voice | `voice/transactions/extract/` — text in, a *suggestion* out; creates nothing |
| Assistant | `chat/`, `usage/`, `conversations/`, conversation detail |
| Notifications | list, `sync/`, `read-all/`, `preferences/`, detail |

Apps: `api` (HTTP only), `accounts` (one ORM model), `audit` (one ORM model). No admin, no
sessions, no permission framework; `IsAccountOwner` is the only permission class.

### 2.3 Mobile — 11 features, 30 screens

`assistant`, `budgets`, `dashboard`, `notifications`, `onboarding`, `reports`, `savings`,
`settings`, `shell`, `transactions`, `voice`. Five tabs, all finance. The design system is one
barrel import with ~45 components including `AppLineChart`, `AppBarChart`, `AppDonutChart`,
`AppProgressRing`, `EmptyState`, `ErrorState`, `SkeletonList`, `AppBadge` and `StatusIndicator`.

### 2.4 Reusable assets for Modules A, B and C — and what each saves

| Asset | Where | What it gives the new work |
|---|---|---|
| Storage seam | `backend/lifepilot_api/storage.py` | Upload tickets, sniffing, ceilings, signed URLs, key containment, account purge. **Needs audio types added** |
| Audit trail | `backend/audit/` | Document and share events already named; `record()` never fails its caller |
| Provider-seam template | `api/extraction.py`, `api/assistant.py`, `lifepilot_api/storage.py` | The exact shape OCR, transcription and minutes providers should take |
| Refusal catalogue | `src/lifepilot/refusals.py` | 125 codes; new codes drop in beside them and are test-enforced in both languages |
| Notification pipeline | `services.sync_notifications`, `db.add_notification`, `notifications.py`, `local_device_notifier.dart` | Expiry and note reminders as new templates — inbox, preferences and alarms already work |
| Answer-verification discipline | `api/assistant.py` `verify()` / `unverified_figures()` | The precedent for AI-generated minutes: prose may rearrange, it may not introduce a fact |
| Dual repositories + review controls | every `mobile/lib/features/*/data/` | Queued OCR, quota refusal, failed upload, expired share reachable with no server |
| Isolation suite | `tests/test_isolation.py` | New **engine** functions covered automatically; new **ORM** code is not (§8.1) |
| Migration runner + test | `db.py`, `tests/test_migrations.py` | Additive-only discipline and an upgrade-from-previous-version test |
| Closed-enum pattern | `src/lifepilot/categories.py` | The shape document kinds must take: enum in code, localized by the server, never a database string |
| Device speech | `mobile/.../device_speech_service.dart`, `RECORD_AUDIO` in the manifest | Microphone permission flow and a language-availability check already solved — but see G7 |

### 2.5 Database and API dependencies the new modules inherit

- `LIFEPILOT_DB` is **one setting for two runners.** The engine's runner owns the finance tables
  keyed on the version the database reports; Django's owns `accounts_*` and `audit_*`. New ORM
  tables join Django's side. The two never touch each other's tables and must continue not to.
- Every owned engine table carries `user_id`; `goal_movements` and `conversation_messages` reach
  their owner through their parent. `UNASSIGNED_OWNER = 0` is the pre-attribution sentinel.
- `TABLES_WITH_ID` in `db.py` is read by `tests/test_dialect.py` against the `CREATE TABLE`
  statements — any new engine table with an `id` must be added there or its insert returns `None`.
- The app's `ApiClient` speaks JSON only: `get`, `post`, `patch`, `delete`. No binary body, no
  progress, no multipart.

---

## 3. Existing implementation gaps

Severity is consequence for this programme, not code quality. "Open from" cites where the gap was
already recorded, so nothing here is presented as a discovery when it was not.

| # | Gap | Severity | Open from |
|---|---|---|---|
| **G1** | **No asynchronous processing of any kind.** No broker, worker, job table, scheduler or status surface. OCR, transcription and AI minutes all need one, and so do the orphan-upload, expiry and purge sweeps | **Blocker** | A4 / D15 |
| **G2** | **No object storage implementation.** Only `local`; `s3` absent by design pending Q4 (hosting and region, a data-protection question as well as a latency one) | **Blocker for production** | A5 / Q4 / V1 |
| **G3** | `DEFAULT_PARSER_CLASSES` is `JSONParser` only — **no endpoint can receive bytes today** | High | A9 |
| **G4** | No `DEFAULT_THROTTLE_CLASSES`; only `voice` and `assistant` views opt in. Most endpoints are unthrottled, and the share-resolve endpoint will be unauthenticated | High | A8 |
| **G5** | **No account endpoints.** Nothing reads a profile, storage usage, entitlements, the audit trail, an export or a deletion request | High | review §8.3 |
| **G6** | `ApiClient` cannot upload bytes, report progress, or survive a 401 mid-transfer (no silent reissue and retry) | High | R8 |
| **G7** | **The app cannot record an audio file.** `speech_to_text` streams recognition; it does not capture to disk. No recorder dependency, no duration or waveform UI, no pause/resume, no background-safe capture | **High (Module C)** | New |
| **G8** | No transcription provider, no diarization, and no verified Kiswahili long-form ASR option. Device recognition is short-form and language-pack dependent | **High (Module C)** | R5 / new |
| **G9** | No field-level encryption and no key management, while `document_number` is required to be encrypted at rest | High | review §11.4 |
| **G10** | Note full-text search has no dialect-safe design. `tsvector`/GIN is PostgreSQL-only; the CLI, dashboard and whole test suite run on SQLite | Medium | New |
| **G11** | Navigation has five tabs and all five are finance. There is nowhere to put Wallet, Notepad or the Recorder | Medium | A15 |
| **G12** | No camera, gallery or file-picker capability, and no `CAMERA` permission in the manifest | Medium | review §9.1 |
| **G13** | No recording-consent UX, no written data-protection assessment, no retention policy | **Medium, legally material** | R10 / R13 / W2 |
| **G14** | No image or PDF processing: no page count, no pixel-dimension cap, no thumbnails. Render and decompression bombs are a named threat with no mitigation in code | Medium | review §11.6 |
| **G15** | CI has never run on a push (W1); no deployment check that `count_unassigned` is zero (T13) | Medium | W1 / T13 |
| **G16** | No offline cache for documents or notes, which is exactly where users expect one | Medium | R7 |
| **G17** | Two in-code docstrings still assert single-user (§1.6) | Low | New |
| **G18** | The package is still named `lifepilot-finance` and described as a finance tracker | Low | A17 |

Nothing in the tree **conflicts** with the three modules — there is no half-built wallet, notes or
recorder code to reconcile. A search for `document`, `note`, `recording`, `transcript` and
`minutes` across `src/` and `backend/` finds only the audit `Event` names and prose.

---

## 4. Proposed database entities

### 4.1 The decision that shapes everything else

**Where do these tables live, and which runner owns them?** (Decision **D67**, §11.)

The test `CLAUDE.md` sets for a third ORM model is *custody rather than arithmetic*. Documents,
notes, attachments, recordings and transcripts are **byte custody** — they hold or point at
bytes, they need OCR, storage and transcription, and the engine is framework-free by Rule 3 and
cannot touch any of it. Decision D14 and review §6.3 put them on the Django side.

**Recommended: three new Django apps — `wallet`, `notes`, `meetings` — plus a shared `jobs`
app**, with their derived-value rules in **plain-Python modules inside each app** that import no
Django (for example `backend/wallet/expiry.py`), so Rule 1's generalised form is honoured and the
rules stay unit-testable without a database.

The alternative — engine tables in `db.py` — was considered and is not recommended: it would put
file metadata in a layer that cannot fetch a file, and make the CLI and the read-only dashboard
responsible for documents they have no way to display. The engine keeps money.

Conventions carried over without exception: ownership on every top-level table, children reaching
their owner through their parent, soft deletes (`deleted_at`) wherever a user can lose something
they may want back, additive-only changes, and integers in named units (`byte_size`,
`duration_ms`).

### 4.2 `wallet`

Following review §7.3, with four changes marked **[new]**.

```
document
  id, owner_id (fk user, indexed, NOT NULL)
  kind                   text      -- closed enum in code, NOT a lookup table
  title                  text
  document_number_cipher bytea     -- [new] encrypted; see §8.4
  document_number_last4  text      -- [new] so a list shows ••••7781 without decrypting
  document_number_key_id text      -- [new] which key encrypted it, for rotation
  issuing_authority      text null
  issued_on              date null
  expires_on             date null, indexed
  remind_days_before     int  default 30   -- [new] per-document reminder window
  notes                  text
  created_at / updated_at / deleted_at
  index (owner_id, kind)
  index (owner_id, expires_on) where deleted_at is null

document_file
  id, document_id (fk, indexed)
  storage_key text unique, content_type text, byte_size bigint
  page_count int null, pixel_width int null, pixel_height int null   -- [new] bomb caps
  checksum_sha256 text
  upload_state  text  -- ticketed | stored | orphaned
  ocr_state     text  -- none | queued | running | done | failed | unsupported
  created_at

ocr_result
  id, document_file_id (fk, indexed)
  text, language, confidence numeric null, provider text, created_at

document_share
  id, document_id (fk, indexed)
  token_hash text unique        -- the token itself is never stored
  expires_at timestamptz NOT NULL
  max_views int null, view_count int default 0
  revoked_at timestamptz null, created_at
```

`kind` is an enumeration in code — NIDA, NSSF, driving licence, staff ID, academic certificate,
professional certificate, insurance, passport, other — served by `GET /document-kinds/` and
localized by the server, exactly as `categories.py` does. A database string cannot carry two
languages.

**Document activity history reuses `audit.AuditEntry`**, filtered to `target_kind='document'`. It
needs a read endpoint, not a table. That is the whole reason the audit app was built two phases
early.

### 4.3 `notes`

Following review §7.4, with two changes marked **[new]** and one simplification.

```
folder
  id, owner_id (fk, indexed), parent_id (fk folder, null)
  name, created_at / updated_at / deleted_at
  unique (owner_id, parent_id, name) where deleted_at is null
  -- cycles and a maximum depth rejected in the service layer

note
  id, owner_id (fk, indexed), folder_id (fk, null)
  title, body text                 -- markdown
  draft_body text, draft_saved_at  -- [new] autosave and recovery (D74)
  is_pinned bool default false
  source text default 'manual'     -- [new] manual | meeting
  source_minutes_id (fk minutes, null)   -- [new] the approved minutes this came from
  search_doc text                  -- see below
  created_at / updated_at / deleted_at
  index (owner_id, is_pinned, updated_at desc)

tag       id, owner_id, name, colour_token   unique (owner_id, name)
note_tag  (note_id, tag_id) pk

note_document            -- [simplification] attachments ARE wallet documents
  (note_id, document_id) pk, created_at

note_reminder
  id, note_id (fk, indexed), remind_at timestamptz, timezone text
  delivered_at null, cancelled_at null, created_at
```

Three points worth deciding rather than discovering:

- **`colour_token` holds a design-system token name, not a hex value.** A stored hex is a literal
  colour that survives a theme change it should not survive.
- **"Attach relevant documents" is read literally**: a note links to a wallet document rather than
  carrying its own upload. One upload path, one OCR path, one quota, and a document attached to
  three notes is stored once. A second `note_attachment` table with its own ticket flow is the
  thing to avoid. (Decision **D73**.)
- **Search must be dialect-safe (G10).** `tsvector` + GIN is PostgreSQL-only and the whole test
  suite runs on SQLite. Recommended: a normalised `search_doc` column maintained on write, queried
  with the existing transactions convention — *every word must match; a second word narrows* —
  using a per-term match on both engines, with a PostgreSQL-only index added later behind
  `dialect.py` if measurement calls for it. Correct on both engines first, fast second.

### 4.4 `meetings`

New. Nothing in the existing design records covers Module C, which the strategy placed in
Release 2.

```
recording
  id, owner_id (fk, indexed)
  title text
  source text                  -- device | upload
  started_at timestamptz, duration_ms bigint
  storage_key text unique null, content_type text, byte_size bigint
  checksum_sha256 text, upload_state text
  language_hint text null      -- en | sw | mixed | unknown
  consent_acknowledged_at timestamptz NOT NULL   -- no row without it (§8.6)
  transcription_state text     -- none | queued | running | done | failed | unsupported
  created_at / updated_at / deleted_at
  index (owner_id, started_at desc)

recording_part               -- only if pause/resume cannot produce one file (D71)
  id, recording_id (fk, indexed), index int, storage_key text unique
  byte_size bigint, duration_ms bigint

transcript
  id, recording_id (fk, unique), language text, provider text
  state text, has_speaker_labels bool, created_at, edited_at null

transcript_segment
  id, transcript_id (fk, indexed), index int
  start_ms int, end_ms int
  speaker_label text           -- 'S1', or blank where unsupported
  text text, is_edited bool default false
  unique (transcript_id, index)

minutes
  id, recording_id (fk, indexed), owner_id (fk, indexed)
  state text                   -- draft | approved
  body text                    -- markdown, editable
  provider text, model text, generated_at, approved_at null
  note_id (fk note, null)      -- set when saved into Notepad
  created_at / updated_at / deleted_at

minutes_item
  id, minutes_id (fk, indexed), kind text   -- decision | action | risk
  text text, responsible_name text          -- as spoken; a name, not an account
  due_on date null, state text              -- open | done | dropped
  source_segment_id (fk transcript_segment, null)   -- every item cites its evidence
  index int
```

`source_segment_id` is not decoration. It is what makes an AI-generated action item
**checkable**: the reviewer taps it and hears the sentence it came from. The assistant's existing
rule — a provider may word figures it was given and may not introduce one — becomes, here, *a
provider may summarise segments it was given, and every extracted item points at one*.

### 4.5 `jobs` — shared by all three modules

```
processing_job
  id, owner_id (fk, indexed)
  kind text                 -- ocr | transcription | minutes | export | sweep
  target_kind text, target_id bigint
  state text                -- queued | running | succeeded | failed | cancelled
  idempotency_key text unique
  attempts int default 0, max_attempts int default 3
  requested_at, started_at null, finished_at null
  failure_code text         -- a refusal code, so the client words it in both languages
  provider text, cost_units int default 0
  index (owner_id, state, requested_at)
  index (state, requested_at)   -- the worker's claim query
```

One table for every long-running operation, which is what makes *"provide processing status and
failure recovery"* one implementation rather than three. `cost_units` is what makes *"expensive AI
operations explicit and controllable"* measurable — and counting rows per period is the allowance
ledger, so **no separate entitlement table is proposed**, following the precedent of the
assistant's daily limit.

### 4.6 Changes to existing tables

Two, both additive, both through the **engine's** runner:

- **Schema v11 — two new notification preference channels** on `notification_settings`:
  `document_expiry INTEGER NOT NULL DEFAULT 1` and `note_reminders INTEGER NOT NULL DEFAULT 1`.
- **No change to any finance table.**

**Decision D68:** document-expiry and note reminders are written **into the existing notification
table through `db.add_notification`**, as new `template` values with their `params`. The sweep that
finds them lives in the backend app (it can read both sides); the engine owns the notice row and
the write. This reuses the inbox, the per-account preferences, the quiet-content wording, the
de-duplicating key and the phone's alarm scheduler — none of which would otherwise be built twice.
New templates: `document_expiring` (`kind`, `days`), `document_expired` (`kind`), `note_reminder`
(`title`, carried as written, because it is the user's own words).

---

## 5. Proposed API endpoints

All following the existing contract's conventions, taken rather than invented: base `/api/v1/`,
written-out `urlpatterns`, the `count` / `total_count` / `limit` / `offset` / `next_offset`
envelope, unrecognised query values are **400 not silence**, `idempotency_key` on creates returning
**200** on a replay, 400 bodies keyed by the field the client sent, **404 for another account's
record and never 403**, and every refusal a code worded in both languages at the edge.

### 5.1 The two endpoints the storage seam already points at

| Method | Path | Notes |
|---|---|---|
| `PUT` | `/api/v1/files/upload/{token}/` | Receives bytes for a ticketed key. **The only endpoint with a raw-body/multipart parser, added per-view, never globally** (G3) |
| `GET` | `/api/v1/files/{token}/` | Serves a signed, expiring link's bytes. Expiry and tampering distinguished |

### 5.2 `account`

| Method | Path | Purpose |
|---|---|---|
| `GET` `PATCH` | `/account/` | Profile, plan, storage usage, entitlements — computed server-side and authoritative |
| `GET` | `/account/activity/` | The caller's own audit trail, newest first |
| `POST` | `/account/export/` | **202** with a job reference |
| `DELETE` | `/account/` | Sets `deleted_at`, schedules the purge, **202** |

### 5.3 `wallet`

| Method | Path | Purpose |
|---|---|---|
| `GET` `POST` | `/documents/` | Filters: `kind`, `search`, `expiring_within_days`, `include_deleted` |
| `GET` `PATCH` `DELETE` | `/documents/{id}/` | Soft delete, **204**. `?reveal=true` on GET returns the full number and writes an audit event |
| `GET` | `/document-kinds/` | The closed, localized set |
| `POST` `GET` | `/documents/{id}/files/` | Begin an upload (ticket) / list files |
| `POST` | `/documents/{id}/files/{file_id}/confirm/` | Finish. **Queues OCR only if the user asked for it** |
| `GET` | `/documents/{id}/files/{file_id}/download/` | **200** with a signed expiring URL |
| `DELETE` | `/documents/{id}/files/{file_id}/` | **204** |
| `POST` `GET` | `/documents/{id}/files/{file_id}/ocr/` | Request extraction (**202**, job) / read it (**409** while queued) |
| `GET` | `/documents/{id}/activity/` | This document's audit entries |
| `POST` `GET` | `/documents/{id}/shares/` | Create (token returned **once**) / list metadata |
| `DELETE` | `/documents/{id}/shares/{share_id}/` | Revoke, **204** |
| `GET` | `/shares/{token}/` | **Unauthenticated.** The most exposed endpoint in the product — its own aggressive throttle, metadata plus a short-lived file URL, never `document_number`, and expired / revoked / exhausted / never-existed all return the **same 404** |

Derived values come down the wire computed: `days_until_expiry`, `expiry_state`
(`valid` / `expiring_soon` / `expired`), `file_count`, `byte_size`, `storage_used_bytes`. The app
must not subtract dates to colour a badge.

### 5.4 `notes`

| Method | Path | Purpose |
|---|---|---|
| `GET` `POST` | `/notes/` | Filters: `search`, `folder`, `tag`, `is_pinned` |
| `GET` `PATCH` `DELETE` | `/notes/{id}/` | Soft delete, **204** |
| `PUT` | `/notes/{id}/draft/` | Autosave. Deliberately cheap: body only, no response payload |
| `GET` `POST` | `/folders/` · `/tags/` | A cycle-creating `parent_id` is **400** `notes.folder.cycle` |
| `GET` `PATCH` `DELETE` | `/folders/{id}/` · `DELETE /tags/{id}/` | Deleting a tag detaches it; it does not delete notes |
| `POST` `GET` `DELETE` | `/notes/{id}/documents/` , `/notes/{id}/documents/{document_id}/` | Link and unlink a wallet document |
| `POST` `GET` `DELETE` | `/notes/{id}/reminders/` , `/notes/{id}/reminders/{reminder_id}/` | |

### 5.5 `meetings`

| Method | Path | Purpose |
|---|---|---|
| `GET` `POST` | `/recordings/` | Create requires `consent_acknowledged` — **400** `meetings.consent.required` without it |
| `GET` `PATCH` `DELETE` | `/recordings/{id}/` | Soft delete, **204** |
| `POST` | `/recordings/{id}/audio/` · `/recordings/{id}/audio/confirm/` | The same two-step ticket as everything else |
| `GET` | `/recordings/{id}/audio/download/` | Signed expiring URL |
| `POST` | `/recordings/{id}/transcribe/` | **202** with a job reference. Explicit, never automatic |
| `GET` | `/recordings/{id}/transcript/` | Segments with `start_ms`, `end_ms`, `speaker_label`. **409** while running |
| `PATCH` | `/transcripts/{id}/segments/{index}/` | Edit one segment; marks `is_edited` |
| `POST` | `/recordings/{id}/minutes/` | Generate. **202** with a job reference. Explicit and costed |
| `GET` `PATCH` | `/minutes/{id}/` | Review and edit the draft, including items |
| `POST` | `/minutes/{id}/approve/` | Approve → creates a `note` and returns its id. **409** if already approved |
| `GET` | `/recordings/{id}/export/?format=md\|txt\|pdf` | The record, as a file |

### 5.6 `jobs`

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/jobs/{id}/` | `state`, `attempts`, `failure_code` worded in the reader's language, `Retry-After` while queued |
| `GET` | `/jobs/?target_kind=&target_id=&state=` | What is pending for this account |
| `POST` | `/jobs/{id}/retry/` | Re-queue a failed job. Idempotent |

### 5.7 Refusal codes to add

Following `<domain>.<thing>.<problem>`. Each needs a `refusals.py` entry **and a sentence in both
languages**, or `tests/test_api_refusals.py` fails — which is the point.

**wallet** — `wallet.document.unknown` · `wallet.document.kind.unknown` ·
`wallet.document.title.required` · `wallet.document.files.too_many` ·
`wallet.document.expiry.before_issue` · `wallet.file.checksum.mismatch` · `wallet.file.not_stored`
· `wallet.file.pages.too_many` · `wallet.file.dimensions.too_large` · `wallet.quota.exceeded` ·
`wallet.share.expired` · `wallet.share.revoked` · `wallet.share.views_exhausted` ·
`wallet.share.duration.too_long` · `wallet.ocr.pending` · `wallet.ocr.unavailable` ·
`wallet.ocr.unreadable` · `wallet.reveal.unavailable`

**notes** — `notes.note.unknown` · `notes.note.title.required` · `notes.note.title.too_long` ·
`notes.folder.unknown` · `notes.folder.cycle` · `notes.folder.name.taken` ·
`notes.folder.depth.exceeded` · `notes.tag.unknown` · `notes.tag.name.taken` ·
`notes.document.unknown` · `notes.reminder.past` · `notes.reminder.too_many`

**meetings** — `meetings.recording.unknown` · `meetings.consent.required` ·
`meetings.audio.too_long` · `meetings.audio.type.unsupported` · `meetings.audio.not_stored` ·
`meetings.transcription.pending` · `meetings.transcription.unavailable` ·
`meetings.transcription.language.unsupported` · `meetings.transcript.unknown` ·
`meetings.transcript.segment.unknown` · `meetings.minutes.unknown` · `meetings.minutes.pending` ·
`meetings.minutes.unavailable` · `meetings.minutes.already_approved` ·
`meetings.export.format.unsupported`

**jobs / account** — `jobs.job.unknown` · `jobs.job.not_retryable` · `jobs.allowance.exhausted` ·
`account.export.pending` · `account.deleted` · `account.language.unsupported` ·
`account.currency.unsupported`

Plus one storage addition for audio: `storage.file.duration.too_long`.

---

## 6. Flutter navigation and screen structure

### 6.1 Navigation (G11, A15) — Decision **D69**

Five tabs, all finance, and no room. The review's §9.2 proposed five platform-wide tabs including a
**My Day** that belongs to Release 3 — and *an empty tab is worse than a tab that is not there
yet*.

**Recommended: four tabs now.**

| Tab | Route | Holds |
|---|---|---|
| Home | `/home` | Today across modules. The finance dashboard becomes the first card |
| Finance | `/finance` | Today's four finance tabs, as a sectioned hub |
| Organize | `/organize` | Wallet · Notepad · Recorder |
| Assistant | `/assistant` | Unchanged |

Settings stays off the bar, reached from the Home header as now. `My Day` is added in Release 3,
when it has something in it.

**The cost, named rather than discovered:** the tabs are branches of a `StatefulNavigationShell`,
each preserving its own position. Folding four finance branches into one means transactions,
budgets and goals **share a navigation stack where they had three**, and "go to budgets, then back"
stops meaning what it meant. Every existing path stays valid because `core/router/routes.dart`
holds them all as constants, so no deep link and no test breaks — but the back-stack change is real
and is a deliberate choice, not a side effect.

### 6.2 Screens

```
features/wallet/
  domain/      document.dart · document_kind.dart · expiry_state.dart
               document_file.dart · document_share.dart · ocr_result.dart
               wallet_repository.dart · document_validator.dart
  data/        api_wallet_repository.dart · mock_wallet_repository.dart
               upload_queue.dart · capture_source.dart
  presentation/
    screens/   documents_screen.dart         list, filter chips by kind, search
               document_detail_screen.dart   files, expiry, number reveal, activity
               document_form_screen.dart     create / edit metadata
               capture_screen.dart           camera, with a review step
               document_preview_screen.dart  image and PDF, download
               share_screen.dart             create, list, revoke; QR
    widgets/   document_card · expiry_badge · kind_picker · ocr_panel
               upload_progress · quota_meter

features/notes/
  domain/      note.dart · folder.dart · tag.dart · note_reminder.dart
               notes_repository.dart · folder_tree.dart · note_validator.dart
  data/        api_notes_repository.dart · mock_notes_repository.dart
               draft_store.dart              local autosave, survives a kill
  presentation/
    screens/   notes_screen.dart             list, pinned first, search
               note_editor_screen.dart       autosave, tags, attached documents, reminder
               folders_screen.dart           tree, move, rename
               tags_screen.dart
    widgets/   note_card · folder_picker · tag_chips · attached_documents
               draft_recovered_banner

features/meetings/
  domain/      recording.dart · transcript.dart · transcript_segment.dart
               minutes.dart · minutes_item.dart · recorder_state.dart
               meetings_repository.dart · audio_recorder.dart (interface)
  data/        api_meetings_repository.dart · mock_meetings_repository.dart
               device_audio_recorder.dart · fake_audio_recorder.dart
  presentation/
    screens/   recordings_screen.dart        list with duration and state
               recorder_screen.dart          consent notice, record, pause/resume, timer
               recording_detail_screen.dart  audio, transcript, minutes, export
               transcript_editor_screen.dart segments with timestamps, speaker labels
               minutes_review_screen.dart    decisions, actions, approve → Notepad
    widgets/   recording_indicator · consent_sheet · duration_meter
               segment_row · speaker_chip · minutes_item_row · job_status_banner
```

`device_audio_recorder.dart` / `fake_audio_recorder.dart` deliberately mirrors
`device_speech_service.dart` / `fake_speech_service.dart`: a widget test has no microphone, and the
existing pattern already solves that.

### 6.3 Constraints carried over without exception

- **No financial or derived arithmetic in Dart.** Rule 1 generalised: a Dart file summing
  `byte_size` against a quota, counting documents near expiry, or computing `days_until_expiry` is
  the same defect as one adding two `*Cents` values. All of them come down the wire.
- **No literal colours, text styles, radii or paddings.** A screen needing something the system
  lacks adds it to the system.
- **Both repositories move together**, and the mock plays the server *including its refusals* —
  queued OCR that completes, a quota refusal, an upload that fails mid-flight, an expired share, a
  transcription that fails, minutes that cannot be generated. Those states are otherwise reachable
  only by breaking a real server on purpose, and they belong behind the existing **Review
  controls** (Profile & settings → Review controls, and the welcome screen's long-press).
- **Every string in both ARB files**, `flutter gen-l10n`, `context.strings.key` inside `build`.
- **Credentials to `CredentialStore`, everything else to `KeyValueStore`.**
- **Accessibility and responsiveness**: the existing `accessibility_test.dart` and the large-text
  golden extend to the new screens. The recorder and the transcript editor are the two that will
  fight large text, because both are dense.
- **New ground, scoped as such**: camera and file-picker permissions, a scan review step, an upload
  queue that survives backgrounding, audio capture with pause/resume, and a long-lived foreground
  recording. None of it is hard; all of it is more than any existing feature needed.

---

## 7. Background processing architecture

### 7.1 The recommendation — Decision **D70**

D15 recommended Celery with Redis, *decided now, installed at Phase 4*. Phase 4 is here, and the
hosting question it assumed (Q4) is still open — today's only deployment is a home server, and
there is no Redis anywhere.

**Recommended: define the job contract first and put the executor behind a seam, exactly like
storage, extraction and the assistant.**

```
LIFEPILOT_JOB_RUNNER = inline | thread | celery
```

| Runner | What it is | For |
|---|---|---|
| `inline` | Runs the job synchronously inside the request that created it | **Tests.** Deterministic, no worker to start, no sleep-and-poll |
| `thread` | A background thread plus `manage.py run_jobs` claiming from the table | **Development and the home server.** No broker, no new service, works on SQLite and PostgreSQL |
| `celery` | Celery over Redis | **Production, once Q4 is answered.** Added as an optional extra |

Why this rather than Celery immediately: the thing that must be right from the first job is the
**contract** — idempotent, owner-scoped, retried with a bounded count, failing into a code the
client can word in two languages. The executor is replaceable; a job that is not idempotent is not.
And `pip install -e .` must still install nothing, which a hard Celery dependency in the default
path would break.

### 7.2 Properties every job has, from the first one written

- **Idempotent.** A job re-run after a worker restart must not produce a second OCR result or a
  second set of minutes. Enforced by `idempotency_key UNIQUE` plus a state check inside the job.
- **Owner-scoped.** A job carries `owner_id` and every query it makes is scoped to it. A job that
  accepts a `document_id` without checking who owns it is the cross-account leak with a longer
  fuse.
- **User-initiated for anything expensive.** OCR, transcription and minutes are **never** queued
  automatically. `confirm/` does not start OCR; `POST .../ocr/` does. This is the directive's *make
  expensive AI operations explicit and controllable by the user*, implemented as the absence of an
  automatic trigger rather than as a setting.
- **Bounded.** Per-job timeout, `max_attempts` with backoff, a per-account concurrency cap, and a
  worker memory limit. An OCR job on a hostile PDF must die, not take the worker with it.
- **Quiet.** Job logs carry ids, kinds, durations and provider names. Never OCR text, never a
  transcript, never a title, never a filename, never a document number.
- **Visible.** Every state transition is readable through `GET /jobs/{id}/`, and a failure carries a
  refusal code, so the phone says *"we could not read that scan"* in the reader's language rather
  than showing a spinner forever.

### 7.3 Scheduled work

| Sweep | Cadence | Why |
|---|---|---|
| Orphan uploads | hourly | A client that abandons between PUT and confirm leaves bytes with no row (`upload_state`) |
| Document expiry → notification | daily | Walks the `(owner_id, expires_on)` index and writes notices through `db.add_notification` (§4.6) |
| Note reminders | every 15 min | `note_reminder.remind_at` due, respecting the account's quiet preferences |
| Soft-delete purge | daily | Strategy §7 promises deletion; a retained row is a deletion that did not happen |
| Share expiry | daily | Tidies rows whose `expires_at` has passed; resolution already refuses them |
| Audit retention | daily | **W2 — "forever" is a choice, not a default**, for data that includes addresses |
| Account purge | daily | After the deletion window: rows, bytes (`forget_everything_for`), audit entries |

Scheduling follows the runner: a management command under cron or a systemd timer for `thread`,
Celery beat for `celery`. The existing pull-based precedent is worth keeping in mind —
`sync_notifications` runs when the app opens, and for an expiry 30 days out that is genuinely soon
enough. The scheduled sweep matters most for the purges, where nobody is watching.

### 7.4 The provider seams the jobs call

Three more, all shaped like the three that exist:

| Setting | Default | Note |
|---|---|---|
| `LIFEPILOT_OCR_PROVIDER` | `local` (Tesseract) | See D75: whether there is a credential-free default at all |
| `LIFEPILOT_TRANSCRIPTION_PROVIDER` | **none** | There is no credible credential-free long-form Kiswahili ASR. The seam must **fail loudly** and the feature must present itself as unavailable, not broken |
| `LIFEPILOT_MINUTES_PROVIDER` | `rules` | A deterministic extractive summariser as the floor, so the feature is reviewable with no credential — the same reason `rules` is the assistant's default |

---

## 8. Security and privacy considerations

The directive's §3 requirements, mapped to mechanism, marked **[exists]** or **[new]**.

### 8.1 Ownership and authorization — the one that needs real care

**[exists]** In the engine, ownership is a required keyword argument, and a forgotten scope is a
`TypeError` across 1375 tests. `tests/test_isolation.py` walks the engine with `inspect`, so a
function added later is covered without anybody remembering.

**[new]** **The ORM has no equivalent, and this is the single most important design point in the
report.** `Document.objects.filter(id=pk)` with the owner forgotten compiles, runs, and returns
somebody else's identity document. Rule 5 was written for a layer where the interpreter enforces
it; Django does not.

Recommended mitigations, all three:

1. **A manager with no unscoped accessor.** Each new model gets `objects = OwnedManager()` whose
   `get_queryset()` raises, and a single entry point `Document.objects.owned_by(user)`. Reaching
   rows without naming an owner then fails the same way a missing argument does in the engine.
2. **Extend `tests/test_isolation.py` the way it already works** — by reflection over the URL table
   and over the new models' managers, so an endpoint or model added later is covered without being
   remembered. A hand-written list of endpoints is the version of this test that rots.
3. **404, never 403**, for another account's record — already the contract's stated behaviour.

**[exists]** Authentication is a verified Google ID token — signature, expiry, issuer **and
audience** — resolving to an `accounts.User` row. `permitted_to_sign_in` still admits one address
(D50); that is configuration, and nothing in these three modules depends on changing it.

### 8.2 Private storage, never a public URL

**[exists]** Keys are `{owner}/{random}`, generated server-side and never supplied by a caller, so
no client string reaches the filesystem. Fetching is a signed `TimestampSigner` URL with a checked
5-minute expiry, constant-time comparison, and a salt that stops a token signed elsewhere being
replayed. Containment is checked against the **owner's own directory**, not merely the root — the
`4/../9/secret` case. Files are `0600` in `0700` directories. `data/files/` is git-ignored as a
whole directory, deliberately.

**[new]** Two endpoints to route it to (§5.1), and `s3` for production (G2, Q4).

### 8.3 File validation by content, and ceilings

**[exists]** The declared type is allow-listed, size is checked at ticket time *and* counted as
bytes land, and the **first bytes are sniffed** against the declared type — a client that says
`image/jpeg` and sends a zip is refused. Uploads land on a `.part` name and move into place only
once whole, so a failed transfer leaves nothing.

**[new]**, and all of it is a change to the storage seam rather than a new module:

- **Audio types and their signatures**: `audio/mp4`/m4a (ISO-BMFF `ftyp` with an audio brand),
  `audio/mpeg`, `audio/wav` (RIFF/WAVE), `audio/ogg` (OggS/Opus). Each format admitted is a parser
  somebody has to trust, so the list stays short — recommended: **m4a/AAC and WAV only**, with m4a
  the recorder's output (Decision **D72**).
- **A duration ceiling as well as a size ceiling.** A three-hour meeting is a legitimate recording
  and an illegitimate upload; 90 minutes and 150 MB is the recommended pair, declared at ticket
  time and checked on confirm.
- **Render and decompression bomb caps** (G14): a maximum PDF page count and maximum image pixel
  dimensions, checked **before** any OCR or thumbnail work, not during it.

### 8.4 Encryption

**[exists]** Transport: TLS at the proxy, `cleartextTrafficPermitted="false"` as the base, and
`ApiConfig` independently refusing an `http://` base outside private ranges.

**[new]**

- **Remove the cleartext exceptions** (D20, G13). The file carries two hardcoded DHCP addresses for
  a home-server deployment that multi-user replaces. Keep at most `10.0.2.2` and loopback, behind a
  debug-only flavour. Extending that list is the wrong direction.
- **`document_number` encrypted at rest** (D76): envelope encryption with a key from
  `LIFEPILOT_FIELD_KEY`, a `key_id` column so rotation is possible without rewriting history, the
  last four digits stored separately so a list renders `••••7781` **without decrypting anything**,
  the full value only on `?reveal=true`, never in a list payload, and every reveal written to the
  audit trail. A number that appears in every list response is a number in every client cache.
- **At rest for bytes** stays a property of the store: the filesystem for `local`, bucket-level
  server-side encryption for `s3`. Named as a launch requirement, not solved in code.

### 8.5 Audit records for sensitive operations

**[exists]** Append-only, owner-scoped, closed event list, **no free-text column** — so an audit
trail cannot accumulate the data it is auditing. `record()` never fails the request it audits.

**[new]** Events to add to the closed list: `DOCUMENT_DOWNLOADED`, `DOCUMENT_UPDATED`,
`RECORDING_CREATED`, `RECORDING_DELETED`, `RECORDING_DOWNLOADED`, `TRANSCRIPT_EXPORTED`,
`MINUTES_APPROVED`, `NOTE_DELETED`, `JOB_FAILED`. Six of the Wallet events are already named and
unraised. **No new column**, and in particular no `details` field — the discipline holds.

Plus `GET /account/activity/` and `GET /documents/{id}/activity/`, because an audit trail nobody can
read answers nobody's question.

### 8.6 Recording consent — Module C's distinguishing requirement

The directive is explicit: transparent, user-initiated, clear indicators, participant consent
notices, **no covert recording**. Implemented as four things, not a checkbox:

1. **`consent_acknowledged_at` is `NOT NULL` on `recording`.** The API cannot create a recording
   without it. A schema constraint outlives a UI intention.
2. **A persistent recording indicator** while capture is live, plus the platform's own
   notification — a recording the user cannot see is the thing being prohibited.
3. **A consent notice before the first recording**, in both languages, saying what is captured,
   where it goes, who can hear it, and how to delete it.
4. **No background start, no scheduled start, and no API that begins a recording.** Capture starts
   from a tap and from nowhere else.

**R13 remains open and is now on the critical path**: consent requirements for recording people who
are not the user vary by jurisdiction, and Module C records them. This needs the written assessment
(R10) before Module C ships, not before it is designed.

### 8.7 Protecting sensitive information in logs

**[exists]** Tokens never logged; rejected credentials logged without the credential; voice logs
carry length and provider, never the sentence; the assistant logs intent and duration, never the
question or the answer.

**[new]** The same discipline, stated for the new content: never log OCR text, a transcript, a
segment, generated minutes, a note body, a document title, a filename or a document number. Job logs
carry ids and states. This is a review rule, and the honest way to hold it is the one the audit
table already uses — **no column exists to put it in.**

### 8.8 Throttling (G4)

**[new]** A default authenticated throttle (there is none today), a stricter one on upload, OCR,
transcription and minutes, and the **strictest on `GET /shares/{token}/`** — keyed by address,
because that caller has no account. That endpoint is unauthenticated by design and is therefore the
most exposed surface in the product.

### 8.9 Data protection

R10 (a written Tanzanian assessment including cross-border transfer), Q4 (hosting and storage
region, which has a compliance half and not only a latency one), R13 (recording consent) and W2
(audit retention) are all open and all bear on these three modules. **This report is not legal
advice.** Q4 and R10 should be answered before Stage 2 writes a schema that identity documents land
in.

---

## 9. Phased implementation roadmap

Twelve stages. Each has a scope, the tables and files it touches, and an acceptance gate; per the
directive, **no stage starts until the previous one has passed its gate**. Stages 0–1 are not
user-visible, which is exactly why they are tempting to skip and expensive to skip.

| Stage | Scope | Touches | Acceptance gate |
|---|---|---|---|
| **0** | **Clearing the cheap blockers.** A body parser on the upload view only; a default authenticated throttle; the two stale docstrings (§1.6); silent token reissue and one retry on 401 in the app; first CI run (W1); a deployment check for `count_unassigned` (T13) | `settings.py`, `views.py`, `api_client.dart`, `credential_vault.dart`, `.github/workflows/ci.yml` | Suites green; CI green on a real push; a 401 mid-request no longer loses the request |
| **1** | **Foundations.** `jobs` app + the runner seam + `inline`/`thread` runners; `files/upload` and `files/{token}` routed to the storage seam; audio types, duration ceiling and bomb caps added to the seam; `account` endpoints; `OwnedManager`; the isolation harness extended by reflection to ORM models and the URL table | new `backend/jobs/`, `lifepilot_api/storage.py`, `api/urls.py`, new `api/files.py`, `api/account.py`, `tests/test_isolation.py`, `tests/test_jobs.py` | A file round-trips through a routed endpoint; a job runs, retries and fails into a worded code; the isolation suite fails if a model is added without a scoped manager |
| **2** | **Module A backend — documents.** `wallet` app, migrations, CRUD, kinds, files, expiry derived values, quota, audit events, refusal codes in both languages | new `backend/wallet/`, `refusals.py`, `api/urls.py` | Every endpoint 404s for a second account; `days_until_expiry` and `expiry_state` come from the server; both languages complete |
| **3** | **Module A — OCR.** `LIFEPILOT_OCR_PROVIDER` seam, the OCR job, `ocr_state` transitions, retry, explicit user trigger | `backend/wallet/ocr.py`, `backend/jobs/` | Re-running a job produces one result, not two; a failure sets state and keeps the file; a hostile PDF is refused before OCR |
| **4** | **Module A — sharing.** Tokens hashed and shown once, mandatory capped expiry, view cap, revoke, the unauthenticated resolve endpoint and its throttle, document activity | `backend/wallet/shares.py`, `audit` | Expired, revoked, exhausted and never-existed are the **same 404**; no `document_number` in any share payload; every resolution audited with its address |
| **5** | **Module A — mobile.** Capture, an upload queue surviving backgrounding, list/filter/search, preview and download, expiry UI, share UI, both repositories, review controls, goldens | new `mobile/lib/features/wallet/`, ARBs, `AndroidManifest.xml` | `flutter analyze` clean; goldens for queued OCR, failed upload, quota reached, expired share; no derived arithmetic in Dart |
| **6** | **Module B backend — notes.** Folders, notes, tags, document links, reminders, dialect-safe search, drafts | new `backend/notes/` | Folder cycle refused; a second search word narrows on **both** engines; soft delete hides without destroying |
| **7** | **Module B — mobile.** Editor with autosave and recovery, folder tree, tags, attached documents, reminders | new `mobile/lib/features/notes/` | A draft survives a process kill; a reminder fires; both languages complete |
| **8** | **Cross-module reminders.** Schema v11 (two preference channels), the expiry and reminder sweeps, three new notification templates, the app's words for them | `src/lifepilot/db.py`, `notifications.py`, `backend/jobs/`, ARBs, `docs/NOTIFICATIONS.md` | A migration test upgrades a **v10** database; a notice appears once and not twice; switching language re-words old notices |
| **9** | **Module C backend — recordings.** `meetings` app, consent-constrained creation, audio upload, the transcription seam and its job | new `backend/meetings/` | No recording row exists without consent; a 90-minute file is refused at ticket time; transcription state is visible and recoverable |
| **10** | **Module C — transcript and minutes.** Segment editing, the minutes seam, extraction of decisions, actions and responsible persons with segment citations, approval creating a note, export | `backend/meetings/minutes.py`, `backend/notes/` | Every generated item cites a segment; approval is idempotent; an approved minute appears in Notepad |
| **11** | **Module C — mobile.** Recorder with consent, indicator, pause/resume and duration; transcript editor; minutes review and approval; export | new `mobile/lib/features/meetings/` | A recording is visibly in progress at all times; a transcript edit persists; large text does not break the editor |
| **12** | **Navigation and hardening.** The Organize tab and the finance collapse (D69); throttle review; retention policy (W2); a performance pass; `API_REFERENCE.md`, `STORAGE.md`, `CLAUDE.md` and new per-module design records | `mobile/lib/core/router/`, `main_shell.dart`, docs | Every existing deep link and test still works; the contract describes what the server serves and nothing it does not |

**Dependencies between stages.** 1 before 2–11 (everything stores bytes and queues jobs through
it). 2 before 3, 4 and 5. 6 before 7, and before 10 because approval writes a note. 8 after 2 and 6.
9–11 additionally depend on **Q4, R5, R10 and R13** being answered — they are the stages that move
somebody's voice off their phone.

**Roadmap amendment required.** The strategy places the Smart Meeting Recorder in **Release 2**.
Stages 9–11 pull it into this programme. That is a deliberate scope increase against risk R4 and
needs your approval (Decision **D77**), not an assumption.

---

## 10. Dependencies, risks and recommended technical decisions

### 10.1 New Python dependencies, by stage

The extras policy is load-bearing: **`pip install -e .` must continue to install nothing**, and a CI
job proves it. Everything below is an extra.

| Stage | Dependency | For | Note |
|---|---|---|---|
| 1 | — | the `thread` runner | Standard library only. This is why it is the default |
| 2 | `cryptography` | `document_number` envelope encryption | Widely used and maintained; the alternative is hand-rolled crypto, which is not an alternative |
| 3 | `Pillow`, `pypdf` | pixel dimensions, page counts, bomb caps | Needed **before** OCR, not by it |
| 3 | an OCR engine | extraction | `pytesseract` + Tesseract (local, credential-free, Swahili traineddata exists) or a cloud API — see D75 |
| 9 | a transcription client | ASR | Provider-dependent; no credential-free option of acceptable quality (D75) |
| 10 | — | minutes | The `rules` floor needs nothing; a model provider reuses `LIFEPILOT_AI_API_KEY` |
| 10 | `reportlab` *or* `weasyprint` | PDF export | Only if PDF export is in scope (D78). Markdown and plain text need nothing |
| later | `celery`, `redis` | the `celery` runner | Added when Q4 is answered, as a `[celery]` extra |
| later | `boto3` | the `s3` provider | Same gate |

### 10.2 New Flutter dependencies

| Dependency | For | Cost |
|---|---|---|
| `image_picker` or `camera` | document capture | `camera` gives a review step and edge guidance; `image_picker` is far smaller. Recommended: `image_picker` first, `camera` only if capture quality demands it |
| `file_picker` | PDF and image upload | Adds platform channels |
| `record` | audio capture with pause/resume | **The gap in G7.** `speech_to_text` cannot do this |
| `path_provider` | staging files before upload | Small |
| `share_plus` | exporting a meeting record | Optional; the download URL covers much of it |
| a PDF viewer | document preview | Heavy. Recommended: preview images in-app and hand PDFs to the platform viewer |

Each one adds APK size and at least one permission. The app's current property — **no API key inside
the APK** — must survive all of them.

### 10.3 Risks

Carried forward from the Phase 1 register where applicable; **new** ones are marked.

| # | Risk | L | I | Mitigation |
|---|---|---|---|---|
| **R16** | **Kiswahili long-form transcription quality and cost is unvalidated.** *(new)* Device recognition is short-form and language-pack dependent; cloud ASR for Kiswahili is uneven. The feature's value rests entirely on this | **High** | **High** | Validate with real meeting audio in both languages **before Stage 9 commits**. Ties directly to R5 |
| **R17** | **Speaker identification degrades invisibly.** *(new)* "Where technically supported" becomes, in practice, segments labelled wrongly and trusted | Med | Med | `has_speaker_labels` on the transcript; the UI says *speakers not identified* rather than showing one label; labels are editable |
| **R18** | **Audio volume breaks the upload assumptions.** *(new)* An hour of audio dwarfs the 25 MB PDF ceiling, on a connection that drops | **High** | Med | Duration and size ceilings at ticket time; resumable or chunked upload; a queue that survives backgrounding; a warning before a large upload on mobile data |
| **R19** | **AI minutes invent a decision.** *(new)* Worse than a wrong figure, because an invented action item has somebody's name on it | Med | **High** | Every extracted item cites a transcript segment; nothing is approved without human review; the assistant's existing verify discipline reused; approval is the only thing that reaches Notepad |
| **R20** | **The ORM reintroduces the silent-scope failure Rule 5 removed.** *(new)* | Med | **High** | `OwnedManager` with no unscoped accessor; reflection-driven isolation tests; 404 not 403 (§8.1) |
| **R21** | **Note search diverges between engines.** *(new)* `tsvector` on PostgreSQL, something else on SQLite, and the tests only exercise one | Med | Med | One dialect-safe implementation, tested on both, as R15's mitigation already requires |
| **R22** | **Scope.** Three modules at once, against one pillar delivered so far. Module C alone is Release 2 work | **High** | **High** | Stage gates; Modules A and B deliverable without C; C's stages explicitly behind Q4/R5/R10/R13 |
| **R5** | Unit economics unvalidated — OCR, transcription, AI and storage per user against TZS 5,000–10,000/month | **High** | **High** | **Still open.** Now blocking: Stage 9 commits real per-minute cost |
| **R10** | Data-protection non-compliance, including cross-border transfer of identity documents | Med | **High** | **Still open.** Written assessment before Stage 2 ships |
| **R13** | Meeting-recording consent | Med | **High** | **Still open.** In the same assessment; the in-app UX is designed in Stage 11 and the schema constraint lands in Stage 9 |
| **R7** | Offline expectation. Documents and notes raise it far more than a transaction list does | **High** | Med | Decide explicitly in Stage 5 whether a cached document list is in scope, and say so in the UI either way |
| **R9** | Storage abuse and runaway cost | Med | Med | Per-file caps, per-account quota, throttles, orphan sweep, user-initiated AI only |

### 10.4 Recommended technical decisions

Collected in §11 for approval. In summary, and in the order they bite: the three modules live in
Django apps with framework-free rule modules (D67); reminders go through the existing notification
pipeline (D68); four tabs with Organize (D69); the job executor sits behind a seam with Celery
deferred until Q4 (D70); pause/resume produces one file if the platform allows (D71); audio is m4a
and WAV only (D72); note attachments are wallet documents (D73); note drafts autosave locally **and**
to a cheap server endpoint (D74); OCR gets a credential-free default and transcription does not
(D75); `document_number` uses envelope encryption with a key id (D76); Module C in this programme is
a roadmap amendment (D77); export is Markdown and plain text first, PDF only if asked for (D78).

---

## 11. Decisions requiring your approval

Nothing in §9 begins until these are answered. The recommendation is stated for each; a one-word
"approved" is enough where you agree.

| # | Decision | Recommendation |
|---|---|---|
| **D67** | Where the three modules' tables live | **Django apps `wallet`, `notes`, `meetings` + a shared `jobs`**, with framework-free rule modules inside each. Byte custody is the Django side (D14); the engine keeps money |
| **D68** | Document-expiry and note reminders | **Through the existing notification pipeline** as new templates, plus schema v11 for two preference channels. Reuses inbox, preferences, quiet wording and the phone's alarms |
| **D69** | Navigation | **Four tabs: Home, Finance, Organize, Assistant.** My Day waits for Release 3. The finance back-stack collapse is accepted deliberately |
| **D70** | Job executor | **A seam — `inline` / `thread` / `celery`.** Ship `thread`; add `celery` when Q4 is answered. The job *contract* is what must be right now |
| **D71** | Pause and resume | **One file where the platform allows it**; `recording_part` only as a documented fallback |
| **D72** | Audio formats and ceilings | **m4a/AAC and WAV only**; 90 minutes and 150 MB, declared at ticket time, sniffed on arrival |
| **D73** | Note attachments | **Wallet documents only.** One upload path, one OCR path, one quota. No second attachment table |
| **D74** | Note autosave | **A local draft plus a cheap `PUT /notes/{id}/draft/`.** Local alone loses a draft on a new device; server alone costs a request per keystroke batch |
| **D75** | OCR and transcription defaults | **OCR: a credential-free local default** (Tesseract), so the flow is reviewable with no account. **Transcription: no default** — the seam fails loudly and the feature presents itself as unavailable rather than broken |
| **D76** | `document_number` at rest | **Envelope encryption**, `LIFEPILOT_FIELD_KEY`, a `key_id` column for rotation, last four stored separately, full value only on `?reveal=true`, every reveal audited |
| **D77** | **Module C in this programme** | **A roadmap amendment, and your call.** The strategy places the Recorder in Release 2. Modules A and B are deliverable without it, and R16/R5 are unvalidated |
| **D78** | Export formats | **Markdown and plain text first.** PDF adds a rendering dependency and is worth it only if you want it |

### Still open from Phase 1, and now blocking

| | Question | Blocks |
|---|---|---|
| **Q4** | Production hosting and storage region — a data-protection question as much as a latency one | **Stage 2** (a schema identity documents land in) and **Stage 9** (audio leaving the phone). No `s3` provider without it |
| **R5** | The unit-cost model behind TZS 5,000–10,000/month, against OCR, transcription, AI and storage per user | **Stage 9** |
| **R10** | A written Tanzanian data-protection assessment, including cross-border transfer | Before Stage 2 ships |
| **R13** | Meeting-recording consent | Before Stage 9 |
| **R7** | Whether offline access to documents and notes is in scope | Stage 5 |

---

## 12. Files changed by this phase

| File | Change |
|---|---|
| `docs/RELEASE_1_PHASE_2_INSPECTION.md` | **New** — this document |

**No source file, schema, migration, test, configuration or data file was modified.** The baseline in
§1.1 was measured against the unmodified tree.

### Governance

Per strategy §8 and the directive's §5: the repository was inspected in full, the roadmap and all 26
documents were read, completed phases and outstanding work were reviewed, the Flutter and Django
implementations were read rather than assumed, reusable components and database and API dependencies
were identified, no unfinished or conflicting implementation of the three modules was found, and an
implementation plan is proposed. Actual verification results are reported in §1.1. No UI changed, so
no screenshots apply.

**Implementation has not begun and will not begin until the decisions in §11 are approved.**

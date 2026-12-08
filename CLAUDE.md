# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A single-user personal finance tracker with **one financial engine (Python) and four
interfaces over one SQLite file**: a CLI, a server-rendered web dashboard, a Django REST
API, and a Flutter Android app. `README.md` is the user-facing tour; `docs/` holds the
design records.

```
src/lifepilot/        the engine — standard library only
backend/              Django REST Framework over the engine (optional extra)
mobile/               Flutter app — presentation only
tests/                pytest: domain, CLI, web, and the API
docs/                 architecture, API contract, per-feature design records
```

## Commands

### Python (repo root)

```bash
python -m venv .venv && .venv/Scripts/activate   # Windows; source .venv/bin/activate elsewhere
pip install -e ".[dev]"        # pytest + Django + DRF + google-auth
pip install -e ".[api]"        # the API's deps without pytest
pip install -e .               # CLI + dashboard only — stays dependency-free, deliberately

pytest                                  # whole suite
pytest tests/test_reports.py            # one file
pytest tests/test_reports.py::test_name # one test
pytest -k "budget and not api"          # by expression
LIFEPILOT_LANGUAGE=sw pytest            # same suite with the CLI's default language flipped

lifepilot init                          # create data/finance.db + seed rules
lifepilot serve --open                  # read-only dashboard on 127.0.0.1:8765
lifepilot -L sw report summary          # any command, in Kiswahili
python -m lifepilot --help              # without installing
```

There is no linter or formatter configured, and no CI. `pytest` is the gate.

### Backend

```bash
cd backend && python manage.py runserver 127.0.0.1:8000
curl http://127.0.0.1:8000/api/v1/health/
```

`LIFEPILOT_SECRET_KEY` and `LIFEPILOT_OWNER_EMAIL` have no safe defaults — without them
the server refuses to start or refuses every request. `docs/BACKEND_SETUP.md` has the full
environment table. `manage.py migrate` creates `accounts_user` (and four inert
`django.contrib.auth` tables); the finance tables are the engine's own runner's job and
arrive when a connection is opened. Setting up needs both — see *One ORM table, and only
one*.

### Mobile

`flutter` only works from `mobile/`.

```bash
cd mobile
flutter pub get
flutter analyze                               # expected: 0 issues
flutter test                                  # whole suite
flutter test test/reports/annual_test.dart    # one file
flutter test --name "donut"                   # by test name
flutter test --update-goldens test/golden     # regenerate review screenshots
flutter gen-l10n                              # after editing an .arb (output is committed)

flutter run                                                        # mock data, stand-in sign-in
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000        # against a local backend
flutter run --dart-define=GOOGLE_SERVER_CLIENT_ID=<web client id>  # real Google Sign-In
```

To actually launch it on an emulator here, use the `run-mobile-app` skill — the emulator
and `adb` on this machine need non-obvious handling and will otherwise waste ~10 minutes.

## The four architectural rules

From `docs/PROPOSED_SYSTEM_ARCHITECTURE.md` §3. These are the load-bearing constraints;
breaking one is a defect, not a style disagreement.

1. **One financial engine, in Python.** All aggregation, categorization and budget
   evaluation lives in `reports.py`, `categorize.py`, `budgets.py`, `savings.py`. If a
   number appears on a Flutter screen or an HTML page, an API response or a report
   function produced that number. Review heuristic: a Dart file applying `+`, `-` or `/`
   to a `*Cents`/minor-unit value, or folding over amounts, is a bug unless it is laying
   out a chart bar. `Money` has no `+` operator on purpose.
2. **Integer minor units cross every boundary** — storage, domain, JSON, Dart. Never
   float, never `Decimal`, never a formatted string as the only representation. JSON
   fields are `amount_minor` / `*_cents`. The unit is the *currency's* minor unit, so
   `currency_digits` travels with the amount (TZS has none: `12500` is TSh 12,500).
   Currencies are never summed — `totals` is a list, one entry per currency.
3. **The domain layer takes no web framework.** Nothing in `src/lifepilot/` imports Django,
   DRF or HTTP. It *may* import a database driver, declared as an optional extra
   (`pip install -e ".[postgres]"`), which is what lets the engine run on PostgreSQL when
   served and SQLite when run locally — `dialect.py` imports psycopg lazily, so
   `pip install -e .` still installs nothing. HTTP stops at `backend/api/`, and custody of
   bytes (storage, OCR, transcription) belongs in `backend/`, never in the engine.
4. **Database changes are additive and versioned.** No `DROP`, no type change, no rename.
   New columns arrive with a `DEFAULT`. Finance tables go through the migration runner in
   `db.py` (`SCHEMA_VERSION`, `MIGRATIONS`, keyed on the version the database reports:
   `PRAGMA user_version` on SQLite, a `schema_version` row on PostgreSQL), and
   `tests/test_migrations.py` upgrades a database *built by the previous version* — a
   fresh database only proves the schema parses. `accounts_user` goes through Django's
   runner instead; the two never touch each other's tables.

## Layering

```
db.py                 the schema, the migrations, and most of the SQL
dialect.py            the one place SQLite and PostgreSQL differ
money/models/periods  value types, parsing, date windows
reports, categorize, budgets, savings, notifications, voice, assistant
                      every financial rule and derived figure
services.py           orchestration shared by interfaces — no SQL, no new rules
cli.py / web.py+render.py / backend/api/    interfaces: words, HTML, HTTP
```

A new rule belongs in the engine layer, not in an interface. `services.py` exists so the
API and the CLI do not each re-derive "which month did they mean, and what goes on the
dashboard".

`db.py` holds 83 of the engine's statements; `reports.py` (10) and `categorize.py` (3) hold
the rest, because there their SQL *is* the aggregation logic. An **interface** holding SQL is
a defect, and none do. Every statement runs through `dialect.Connection`, so it works on
both engines wherever it is written.

### One ORM table, and only one

Every figure goes `backend/api/ → lifepilot.services → lifepilot.db → the database`. **There
is no ORM model for a transaction, a budget or a goal, and there must never be one** — the
schema, the migration runner and the engine already exist and Rule 1 says there is one of
each.

The single exception, since Phase 1B step 3, is `accounts.User`. Identity is custody of a
person's record rather than arithmetic over their money, and the engine could not hold it
anyway because Rule 3 keeps `src/lifepilot/` framework-free. So `DATABASES` is configured
(derived from `LIFEPILOT_DB` by `backend/lifepilot_api/database.py`, which is why a
PostgreSQL URL and a SQLite path both work), `django.contrib.auth` is installed for
`AUTH_USER_MODEL`, and there are **two migration runners over one database** across disjoint
tables. Still absent: no admin, no sessions, no permission framework; `IsAccountOwner` is
still the only permission class.

API tests therefore now need Django's tables. They still need no `pytest-django`:
`tests/conftest.py` builds one SQLite template per session and copies it per test, and on
PostgreSQL migrates a throwaway schema per test.

Auth: a Google ID token is verified as before (signature, expiry, issuer, audience) and
resolves to an `accounts.User` row, created on first sign-in. `LIFEPILOT_OWNER_EMAIL` still
refuses every other account — see *Single-user by configuration* below.
`docs/API_REFERENCE.md` is the contract and does not yet describe accounts (step 8).

### Single-user by configuration, multi-user underneath

This distinction is load-bearing and easy to get wrong when adding a feature.

**Underneath, the product is multi-user and finished.** Ownership is a **required keyword
argument** on every engine function that touches a stored record (Rule 5), every query filters
on `user_id`, and the schema has no single-user constraint left — step 5a replaced the two
tables whose uniqueness ignored the owner (`categorization_rules`, `notification_settings`)
and folded the owner into the transaction fingerprint. `tests/test_isolation.py` holds all of
it, driving two accounts and walking the engine with `inspect` so a function added later is
covered without anybody remembering to add it.

**In practice there is one account**, because `api.authentication.permitted_to_sign_in`
admits only the configured owner. That is decision D50, taken deliberately on 2026-12-07 after
the technical blockers were cleared: registration policy is a product question. Removing that
one function opens registration; an allow-list of several addresses goes in the same place.

What this means for new work:

- **Never add a query without an owner.** It will not compile — the argument is required — and
  the isolation suite will fail if the `WHERE` clause omits it.
- **Do not "simplify" by assuming one user.** A single-account installation is a configuration,
  not an invariant, and the tests exercise two.
- The CLI and the dashboard have no sign-in; they resolve an owner from the data with
  `db.local_owner`, and refuse rather than guess when a file holds more than one.

### Mobile

Feature-first with `domain/` (pure Dart), `data/`, `presentation/{providers,screens,widgets}`
under each of `mobile/lib/features/*`. Riverpod + go_router + hand-written repositories over
`core/api/api_client.dart`.

Every feature has **two repositories** — `api_*_repository.dart` and `mock_*_repository.dart`
— selected by whether `API_BASE_URL` was compiled in. The mock plays the server (including
its refusals) so the app stays reviewable without provisioning a backend; the API repository
does translation only. When adding a feature, both sides move together.

The design system is one barrel import
(`package:lifepilot_finance/core/design_system/design_system.dart`). No literal colours,
text styles, radii or paddings in a screen — a screen that needs something the system lacks
adds it to the system. Secrets go to `CredentialStore` (keystore); everything else to
`KeyValueStore` (`shared_preferences`), which has no "secure" flag so nothing in the app can
write a credential to the wrong place by mistake.

## Two languages, four interfaces

English and Kiswahili are both complete everywhere, and that is enforced by tests.
`docs/LOCALIZATION.md` is the full account.

| Interface | Words | Language chosen by |
|---|---|---|
| App | `mobile/lib/l10n/app_{en,sw}.arb` | profile, then device locale |
| Server refusals | `src/lifepilot/refusals.py` | `Accept-Language` |
| CLI | `src/lifepilot/phrases.py` | `--language`, `$LIFEPILOT_LANGUAGE`, shell locale |
| Dashboard | `src/lifepilot/phrases.py` | `?lang=`, then `Accept-Language` |

The Python side shares one mechanism, `wording.py`: a code, its parts, two strings,
`str.format`. No gettext, no `.po`, no build step — which is what lets one module serve a
DRF view, a `print()` and an HTML template.

**A rule is enforced once and worded twice.** The engine raises a *code* with its parts
(`refusals.py`); the edge turns it into a sentence in the reader's language
(`backend/api/errors.py` for HTTP, `phrases.py` for CLI/web). Do not let an interface word a
rule itself — that is a second copy of the rule. The one deliberate exception is a
notification, written once and read later, possibly after the user switched language: the
server stores the shape and the app writes the words (`docs/NOTIFICATIONS.md` §5).

Adding a string:

- **App** — add the key to *both* ARB files, `flutter gen-l10n`, then `context.strings.key`
  in a widget (a provider read inside `build` would not rebuild the widget on a locale
  change) or `ref.watch(appStringsProvider).key` outside the tree. A domain object that
  produces a sentence takes `AppStrings` as a parameter rather than holding English.
- **CLI/dashboard** — add the code to `phrases.CATALOGUE` in both languages and call
  `_("your.code", language)`. Spell the code out literally at the call site: `render`
  returns an unknown code verbatim rather than raising, so the only guarantee it exists is
  a test that reads the source, and a code assembled at runtime is invisible to that test.

`test/l10n/translations_test.dart`, `tests/test_api_refusals.py` and `tests/test_phrases.py`
all fail on: a key in one language and not the other, a placeholder that differs, anything
blank, Kiswahili that is a straight copy of the English, a code no catalogue has, **and a
key nothing reads**. A dead key is worse than a missing one — it looks translated, so the
next person who wants that word writes a second copy.

## Reporting conventions that are easy to break

These are engine behaviours clients depend on; several are invisible from a JSON payload.

- **Transfers are excluded** from summaries, breakdowns and trends. Seeded rules route
  anything matching `transfer` to the `transfers` category.
- **Expenses are positive magnitudes** in reports, while `net` keeps its sign.
- **Budgets cover expenses only**, per calendar month.
- **A month with no records is `null`, not zero** — including future months. Zero-filling
  drags a chart line to the axis for every month still to come.
- **Savings rate is `0.0` when income ≤ 0.**
- **Rule precedence is `(priority ASC, id ASC)`** — insertion order breaks ties.
- `recategorize` only touches uncategorized rows unless `--all`, so manual
  `set-category` corrections survive.
- Setting money aside is not spending it: a savings contribution never becomes a
  transaction and cannot move a report or a budget bar.

## Docs: proposals vs. what shipped

`docs/` mixes design records with pre-implementation proposals, and the proposals were not
all followed. Read the code before trusting them:

- `FLUTTER_ARCHITECTURE.md` is headed "no Flutter project has been created" and proposes
  dio, freezed, drift and an OpenAPI-generated client. The app actually uses `http`,
  hand-written models and repositories, and `shared_preferences`. Its §1 governing
  constraint (no financial engine in Dart) *is* current and binding.
- `PROPOSED_SYSTEM_ARCHITECTURE.md` §10 proposes FastAPI under `src/lifepilot/api/`. What
  shipped is Django REST Framework in `backend/`. Its §3 rules are current and binding.
- `API_REFERENCE.md`, `BACKEND_SETUP.md`, `LOCALIZATION.md`, `REPORTING.md`, `BUDGETS.md`,
  `SAVINGS.md`, `VOICE.md`, `ASSISTANT.md`, `NOTIFICATIONS.md` describe what exists.

## Other things worth knowing

- **The web dashboard is read-only, loopback-by-default, and has no authentication.** It
  runs on `http.server` with `default-src 'none'`, server-rendered SVG charts, and no
  network access. Keep it that way: no JavaScript dependency (every chart has a "Table"
  toggle holding the same values as text), no outbound requests, descriptions HTML-escaped
  and tooltips built with `textContent`.
- **Voice extraction and the assistant sit behind provider seams**
  (`backend/api/extraction.py`; `LIFEPILOT_EXTRACTION_PROVIDER`, `LIFEPILOT_ASSISTANT_PROVIDER`).
  The default `rules` provider runs in-process and needs no credential. Whatever words an
  answer, the *figures* are always calculated from the ledger.
- **`.gitignore` is deliberately broad about ledgers and secrets** — `data/*.db.*` and
  `data/*backup*` exist because a pre-migration backup of a ledger is still a ledger.
  Don't narrow those patterns.
- Tests pin `LIFEPILOT_LANGUAGE=en` per test so English assertions don't depend on the
  machine's locale; `tests/test_phrases.py` asks for Kiswahili explicitly.
- `mobile/lib/l10n/generated/` is committed but excluded from `flutter analyze` — review
  the ARBs, not the generator's output.
- Review affordances for states that are hard to reach (sign-in cancelled/failed, the empty
  dashboard, the assistant failing, the voice states) live under Profile & settings → Review
  controls, and behind a long-press on the welcome screen's brand mark. They disappear with
  the mock data.

# Running the backend

The REST API the Android app talks to. Django REST Framework, serving the
same `data/finance.db` the CLI and the web dashboard use.

`API_REFERENCE.md` is the contract. This is how to get it running.

---

## What it is, in one paragraph

Django here is a web framework plus seven tables. Every figure still comes from
`lifepilot.services` → `lifepilot.db` → the database, because LifePilot
already has a schema, a migration runner and a financial engine, and
architecture Rule 1 says there is exactly one of each. There is no ORM model
for a transaction, a budget or a goal, and there must never be one.

The exceptions hold identity, custody and operational state, never a
financial record: `accounts.User` since Phase 1B step 3, `audit.AuditEntry`
since step 7, `jobs.ProcessingJob` since Phase 2 Stage 1, and
`wallet.Document`, `wallet.DocumentFile`, `wallet.OcrResult` and
`wallet.DocumentShare` since Stages 2 to 4 — a document *is* a file, which is
byte custody by decision D67's test. None of them
could live in the engine anyway — Rule 3 keeps `src/lifepilot/` free of
frameworks. So `DATABASES` is configured and `django.contrib.auth` is
installed for `AUTH_USER_MODEL`.

That means **two migration systems over one database**, across disjoint
tables: `db.migrate` owns the finance tables and `manage.py migrate` owns
`accounts_*`, `audit_*`, `jobs_*` and `wallet_*`. Setting up needs both — see *Install*
below. Still absent: no admin, no sessions, no permission framework.

Every one of those ORM tables that holds somebody's records uses
`lifepilot_api.ownership.OwnedManager`, which has no unscoped accessor:
reads are `objects.owned_by(user)` and writes are `objects.create_for(user,
…)`. That is Rule 5 carried into the ORM, where the interpreter cannot
enforce it on its own.

---

## Install

```bash
python -m venv .venv
.venv\Scripts\activate          # Windows; source .venv/bin/activate elsewhere
pip install -e ".[api]"         # adds Django, DRF and google-auth
pip install -e ".[postgres]"    # only if LIFEPILOT_DB is a postgresql:// URL
```

`pip install -e .` on its own still gives you the CLI and the web dashboard
with no dependencies at all. That property is deliberate, and the database
driver is a separate extra for the same reason: the engine imports it lazily,
so a machine with no driver still runs everything that does not need one.

Then create both halves of the schema:

```bash
lifepilot init                              # the finance tables
cd backend && python manage.py migrate      # accounts_user
```

Order does not matter and both are idempotent. `lifepilot init` can be any
command that opens a connection — the engine builds and migrates its own
tables on connect — but running it explicitly makes the step visible.

## Configure

Everything comes from the environment. Two settings have no safe default and
the server refuses to start or refuses every request without them.

| Variable | Required | What it is |
|---|---|---|
| `LIFEPILOT_SECRET_KEY` | **yes** (unless `LIFEPILOT_DEBUG`) | Django's signing key. `python -c "import secrets; print(secrets.token_urlsafe(50))"` |
| `LIFEPILOT_OWNER_EMAIL` | **yes** under the default policy | The one Google account allowed in. Without it every request is refused — a server that has not been told whose it is must not decide that the first caller owns it. Still used under `open` registration, because the static token resolves to it. |
| `LIFEPILOT_REGISTRATION` | no | `owner` (default) or `open`. `owner` admits only `LIFEPILOT_OWNER_EMAIL`; `open` admits any Google account with a verified address, each getting its own isolated account on first sign-in. An unrecognised value refuses every sign-in rather than quietly meaning `owner`. **Leave `LIFEPILOT_API_TOKEN` unset under `open`** — it is one shared secret resolving to the owner's account. |
| `GOOGLE_SERVER_CLIENT_ID` | for Google sign-in | The **web** OAuth client id, the same one the app is built with. It is the audience an ID token is checked against; without it the Google path refuses everything. See `GOOGLE_SIGN_IN_SETUP.md`. |
| `LIFEPILOT_DB` | no | Where the data is: a path to a SQLite file, **or** a `postgresql://…` URL. Defaults to `data/finance.db` beside the repository. One setting for both the ledger and Django's connection, so the two cannot point at different databases. |
| `LIFEPILOT_ALLOWED_HOSTS` | no | Comma-separated. Defaults to `127.0.0.1,localhost`. Add the home server's address. |
| `LIFEPILOT_API_TOKEN` | no | A static bearer token for scripts. **Off unless set.** |
| `LIFEPILOT_DISPLAY_DIGITS` | no | How many decimal places the **CLI and the dashboard** render, 0 to 4. Defaults to 2. Nothing in the API reads it: an amount crosses the wire as integer minor units with its `currency_digits` beside it (Rule 2), and this is the stopgap for the two retained interfaces that still assume two places — see `money.display_digits`. Set it to `0` for a ledger kept in shillings. |
| `LIFEPILOT_LANGUAGE` | no | The **CLI's** default language, `en` or `sw`, overridden by `-L`. Nothing in the API reads it either: a request says what it wants in `Accept-Language`. |
| `LIFEPILOT_DEBUG` | no | Development only. Never on a server that answers from outside the machine. |
| `LIFEPILOT_DEFAULT_RATE` | no | Requests per account per minute, for every endpoint that does not set a stricter ceiling of its own. Defaults to `180/min` — far above what a person produces, far below what a loop or a stolen credential does. See `backend/api/throttling.py`. |
| `LIFEPILOT_JOB_RUNNER` | no | Where background work runs: `inline` (the default — in the request that asked for it, which is what the tests use), or `thread` (a daemon thread plus `manage.py run_jobs`). `celery` is deliberately absent until Q4 answers where this deploys. `backend/jobs/runner.py`. |
| `LIFEPILOT_FILES_RATE` | no | **Download** requests per caller per minute. Defaults to `60/min`. Stricter than the floor: moving bytes is the most expensive thing per request. |
| `LIFEPILOT_UPLOAD_RATE` | no | **Upload** requests per caller per minute. Defaults to `20/min`, and separate from the line above since Stage 12's throttle review. One rate covered both directions while the largest upload was a 10 MB scan; Stage 9 raised the ceiling to 150 MB of audio, so the same number quietly went from permitting 600 MB a minute to 9 GB. What should bound the total is the storage quota, and audio does not count against it yet (R51). |
| `LIFEPILOT_DRAFT_RATE` | no | Note autosaves per caller per minute. Defaults to `120/min`. Its own scope because a per-view ceiling **replaces** the floor rather than stacking with it — without it, ten minutes of typing would spend a third of the account's whole allowance on drafts. |
| `LIFEPILOT_FIELD_KEYS` | for document numbers, OCR text **and transcripts** | The keys a document number is encrypted with, newest first: `k2:<key>,k1:<key>`. The first encrypts; the rest only decrypt, which is what makes rotation a configuration change — finished with `python manage.py rotate_field_keys`, and checked with `--check` before the old key is dropped (Stage 35 for every encrypted column; Stage 38 for the sealed account export, which the first version walked past — risk R82). Generate one with `python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"`. **Unset means a document number cannot be stored, a document cannot be read, and — since Stage 15 — a recording cannot be transcribed**: each says so rather than keeping plaintext. See `docs/WALLET.md`. |
| `LIFEPILOT_STORAGE_QUOTA_BYTES` | no | What one account may store. Defaults to 100 MB. A cost ceiling, not a product tier. |
| `LIFEPILOT_S3_BUCKET` | **for `s3`** | The bucket objects go in. No default: a guessed bucket name is a server storing somebody's documents somewhere nobody chose. |
| `LIFEPILOT_S3_REGION` | for `s3` | Where that bucket lives. Part of Q4, and a data-protection question as much as a latency one. |
| `LIFEPILOT_S3_ENDPOINT` | no | For an S3-compatible store that is not AWS. Empty means AWS. |
| `LIFEPILOT_CELERY_BROKER` | **for `celery`** | A Redis or AMQP URL. No default, deliberately: a guessed `localhost` makes a misconfigured server look healthy while every job waits in a queue nobody drains. |
| `LIFEPILOT_CELERY_QUEUE` | no | Queue name, default `lifepilot`, so two deployments against one broker do not drink each other's work. |
| `LIFEPILOT_RETAIN_ORPHAN_HOURS` | no | How long an abandoned upload is kept, found by its row. Default 24. |
| `LIFEPILOT_RETAIN_ORPHAN_OBJECT_HOURS` | no | How long a stored object **no row names** is kept — a crash between `put` and the row that would have named it. Default 24. Zero keeps them for ever, like every window here. |
| `LIFEPILOT_RETAIN_DELETED_DAYS` | no | How long a soft-deleted document, note, folder, recording or set of minutes is kept. Default 30. |
| `LIFEPILOT_RETAIN_SHARE_DAYS` | no | How long an expired or revoked share link's row is kept. Default 7. |
| `LIFEPILOT_RETAIN_JOB_DAYS` | no | How long a finished job row is kept. Default 30. |
| `LIFEPILOT_RETAIN_EXPORT_HOURS` | no | How long an exported copy of an account is kept. Default 24 — the shortest window in the policy, because the file holds document numbers and whole transcripts in plain text. |
| `LIFEPILOT_RETAIN_DELETION_DAYS` | no | How long somebody has to change their mind after asking to be deleted. Default 14. The account keeps working throughout; this is the grace period, not how long the data survives. |
| `LIFEPILOT_RETAIN_AUDIT_DAYS` | no | How long an audit entry is kept. Default 400 — thirteen months, which is a year of *who opened my passport* plus a month to notice. This is the one warning W2 was about, because this table holds addresses. |
| `LIFEPILOT_OCR_PROVIDER` | no | Which engine reads a document. `local` by default: `pypdf` lifts a PDF's text layer in-process, and Tesseract reads a photograph — which needs a **system package** (`apt install tesseract-ocr`) plus the `[ocr]` extra, and says `wallet.ocr.unavailable` without it. `docs/WALLET.md`. |
| `LIFEPILOT_OCR_DAILY_LIMIT` | no | How many documents one account may have read in a day. Default 50. A cost ceiling counted from the job table, not a product tier. |
| `LIFEPILOT_TRANSCRIPTION_PROVIDER` | no | Which engine transcribes a meeting. `local` (the default) is `meetings.transcribe`: a `whisper`-compatible CLI, in-process, and the audio never leaves this server. Needs a **system package** — there is no zero-dependency path for speech the way a PDF's text layer is one for OCR — and says `meetings.transcription.unavailable` rather than pretending when it is missing. `soniox` is the second, added in Release 2 Phase M, and the **first provider in any seam here that sends a file offsite**; it needs `LIFEPILOT_SONIOX_API_KEY` below. The default stays `local` because turning that on is a decision about where a room full of people's voices may go. `docs/MEETINGS.md`. |
| `LIFEPILOT_SONIOX_API_KEY` | only for `soniox` | The provider's secret. **No default and never a guessed one**, for the reason `LIFEPILOT_SECRET_KEY` has none: a placeholder makes a misconfigured server look healthy right up until somebody's first meeting. Without it, both the upload path and `POST /recordings/{id}/live/` refuse with `meetings.transcription.unavailable` / `meetings.live.unavailable` rather than failing open. **This value never leaves the server** — the app is given a temporary, single-use, session-capped key minted per session, which is what the provider's own documentation tells integrators to do. |
| `LIFEPILOT_SONIOX_BASE_URL` | no | Where the service is. Default `https://api.soniox.com`. Settable because their projects are region-scoped, and because every test in this suite points it at a fake — **no automated test makes a paid request**. |
| `LIFEPILOT_SONIOX_REALTIME_URL` | no | The socket the **client** connects to. Default `wss://stt-rt.soniox.com/transcribe-websocket`. This server never opens it. |
| `LIFEPILOT_SONIOX_ASYNC_MODEL` | no | Default `stt-async-v6`. Settable because the v5 pair retires on **2027-02-01** and a deployment should be able to move without waiting for a release. |
| `LIFEPILOT_SONIOX_REALTIME_MODEL` | no | Default `stt-rt-v6`. Same reason. |
| `LIFEPILOT_LIVE_RATE` | no | Burst ceiling on minting a live key. Default `6/min`. Separate from the daily allowance because *how fast may this account ask* and *how much may it spend today* are two questions, and a client in a retry loop is the first without being the second. |
| `LIFEPILOT_SPEECH_PROVIDER` | no | Which engine answers a **speech session** — the shared capability behind global voice input, Phase 1. `soniox` is the default and the only one implemented: this seam arranges real-time recognition rather than performing it, so there is no in-process option the way `LIFEPILOT_TRANSCRIPTION_PROVIDER` has one. A server with nothing configured answers `speech.unavailable` — *you can still type what you wanted to say*. `docs/SPEECH_ENGINE.md`. |
| `LIFEPILOT_VOICE_SESSION_DAILY_LIMIT` | no | How many **voice-input** sessions one account may start in a day. Default 50, where a live meeting's allowance is 10, because the two are not mixed and are not alike: a dictation is bounded at two minutes and a meeting runs to ninety. Fifty is somebody recording every transaction they make for a day. |
| `LIFEPILOT_SPEECH_RATE` | no | The burst ceiling on asking for a speech credential, as its own throttle scope. Default `20/min` — higher than the live meeting's six, because several dictations in a row is ordinary where six meetings in a minute is not. |
| `LIFEPILOT_RETAIN_SPEECH_DAYS` | no | How long a **finished** speech session and its events are kept. Default 7, the second-shortest window in the retention policy: the rows hold what somebody said, the caller was handed that text when the session ended, and a second copy afterwards serves nobody. A session still open is never swept at any age. |
| `LIFEPILOT_LIVE_DAILY_LIMIT` | no | How many live sessions one account may start in a day. Default 10, counted separately from `LIFEPILOT_TRANSCRIPTION_DAILY_LIMIT` — a transcription is billed for a file whose length this server measured, a live session for however long a socket stays open — so somebody who transcribes their uploads does not find they can no longer record. A **failed** mint counts, because the request reached the provider. |
| `LIFEPILOT_RATE_PROVIDER` | no | Where an exchange rate comes from (Release 2 Phase L, §5). `manual` is the default and **fetches nothing**: it refuses with `rate.fetch.unavailable`, which says *record one yourself and it will be used*. **No live provider is implemented**, and that absence is the directive's own instruction — §14 says do not introduce mock exchange rates into production, and a guessed rate converts somebody's net worth into a number nobody can check. A fetched rate is recorded like any other, carrying the date it applies to and the name of whatever said so. `backend/lifepilot_api/rates.py`. |
| `LIFEPILOT_TRANSCRIPTION_DAILY_LIMIT` | no | How many recordings one account may have transcribed in a day. Default 10, where OCR's is 50, because a transcription is minutes of billing where a reading is seconds of CPU. |
| `LIFEPILOT_MINUTES_PROVIDER` | no | Which engine drafts a meeting's minutes. `local` is `meetings.draft`: **extractive**, in-process, no credential, and the transcript never leaves this server — it picks the sentences that announce themselves as decisions, actions or concerns (`meetings/cues.py`, in both languages) and cites the segment each one is. **No language model is implemented**, deliberately: a drafting provider is handed the whole transcript of a meeting, which is the most sensitive text this product holds. R5, R13, R49. `docs/MEETINGS.md`. |
| `LIFEPILOT_MINUTES_DAILY_LIMIT` | no | How many recordings one account may have minutes drafted for in a day. Default 10. |
| `LIFEPILOT_OCR_DAILY_LIMIT` | no | Files one account may ask to have read per day. Defaults to 50. A cost ceiling, not a product tier. |
| `LIFEPILOT_SHARE_RATE` | no | How often one caller may open a share link. Defaults to `20/min` and is the strictest ceiling in the service — the endpoint takes no credential, so it counts per address. |
| `LIFEPILOT_STORAGE_PROVIDER` | no | Where files go. `local` by default — a directory on this machine, no credentials. An unknown name is refused rather than defaulted. `docs/STORAGE.md`. |
| `LIFEPILOT_STORAGE_ROOT` | no | Where `local` keeps them. `data/files/` by default, and git-ignored. |
| `LIFEPILOT_LEGACY_CURRENCY` | no | Read once, by the schema v2 migration. See *Currencies* below. |
| `LIFEPILOT_TIMEZONE` | no | Only used to decide what "today" is when a client does not say. Defaults to `Africa/Dar_es_Salaam`. See `REPORTING.md`. |
| `LIFEPILOT_EXTRACTION_PROVIDER` | no | Which engine reads a spoken sentence. Defaults to `rules`, which runs in-process and needs no credential. See `VOICE.md`. |
| `LIFEPILOT_VOICE_RATE` | no | Voice extraction requests per account. Defaults to `30/min`. |
| `LIFEPILOT_ASSISTANT_PROVIDER` | no | Which engine words an assistant answer. Defaults to `rules`, in-process, no credential. The figures are always calculated from the ledger whatever answers. See `ASSISTANT.md`. |
| `LIFEPILOT_ASSISTANT_RATE` | no | Assistant requests per account. Defaults to `20/min`. |
| `LIFEPILOT_ASSISTANT_DAILY_LIMIT` | no | Questions per day. Defaults to `50`. A cost ceiling, not a product tier — nothing here bills. |
| `LIFEPILOT_AI_API_KEY` | no | A model provider's credential, when one is configured. Read by the server and never sent to any client. **Never commit it.** |
| `LIFEPILOT_AI_MODEL` | no | Which model, when one is configured. |
| `LIFEPILOT_AI_TIMEOUT` | no | Seconds to wait on a model provider. Defaults to `20`. |

## Run

```bash
cd backend
python manage.py runserver 127.0.0.1:8000
```

Check it:

```bash
curl http://127.0.0.1:8000/api/v1/health/
```

For anything beyond the local machine, run it behind a reverse proxy that
terminates TLS and keep the application bound to loopback. A bearer token on
an unencrypted connection is a token anyone on the path can read and replay.

### Three timers — two optional, one a promise

```cron
*/5 * * * *  cd /srv/lifepilot/backend && python manage.py run_jobs
0   7 * * *  cd /srv/lifepilot/backend && python manage.py sweep_reminders
30  3 * * *  cd /srv/lifepilot/backend && python manage.py sweep_retention
```

One more command is **not** a timer: `manage.py encrypt_meeting_text`, which
encrypts transcripts and minutes written before Phase 2 Stage 15. It is run
once per database, and `--check` belongs beside the other deployment checks
— an unmigrated database serves plaintext rows indistinguishably from
encrypted ones, so nothing else will tell you.

The first is the worker: it returns jobs a restart stranded and drains
whatever is queued. Worth having even with `LIFEPILOT_JOB_RUNNER=thread`,
which is fast and cannot survive the process.

The second looks for documents running out of time and note reminders that
have come due, and queues a sweep per account that has one. The app's own
`POST /notifications/sync/` does the same work every time it opens, so this
is for the person who has *not* opened it — whose licence is quietly
expiring. Run it twice and it costs nothing: every layer is idempotent, by
design rather than by luck (`docs/NOTIFICATIONS.md` §11).

The third is the one that is **not** merely optional, and it is new in
Phase 2 Stage 12. It removes what the retention policy no longer keeps:
abandoned uploads, rows somebody deleted a month ago, dead share links,
finished jobs, and audit entries older than thirteen months. Strategy §7
promises deletion, and *a retained row is a deletion that did not happen*
— so an installation without this line keeps everything forever and
nothing in the product notices (risk **R59**).

`python manage.py sweep_retention --check` is the deployment gate for it,
the same shape as `backfill_ownership --check`: it exits non-zero when rows
the policy no longer keeps are still here, which is what an installation
with no timer looks like (R59). Add it beside the other checks.

Run `python manage.py sweep_retention --dry-run` first. The first real run
on a database that has never been swept is the one that removes a year of
accumulated rows, and there is no undo. `docs/RETENTION.md` is the policy,
the windows and the reasoning; `--policy` prints what is in force.

A command that exits is deliberate for all three: a timer that fires while
the previous run is still going overlaps harmlessly, because the queue's
`claim` makes a second worker a no-op on the same row, and the retention
sweep removes whatever it touches.

---

## Pointing the app at it

```bash
cd mobile
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

`10.0.2.2` is the development machine as seen from the Android emulator;
`localhost` there means the emulator itself. On a real phone it is the home
server's address, and then it must be `https://`.

Without `API_BASE_URL` the app uses the in-memory mock it was built against
and says so on the transactions screen. The app refuses a plain-`http` base
URL that is not a private address, so a release cannot be shipped pointing at
`http://` on the open internet.

### Before Google sign-in is set up

The app's credential is a Google ID token in the keystore, which a build
running the mock sign-in does not have. To exercise the backend before
provisioning OAuth clients — which is the normal order of doing it — give
both sides the same static token:

```bash
# server
LIFEPILOT_API_TOKEN=some-long-random-string python manage.py runserver

# app
flutter run \
  --dart-define=API_BASE_URL=http://10.0.2.2:8000 \
  --dart-define=API_TOKEN=some-long-random-string
```

**Development only.** A shared secret compiled into an APK cannot be revoked
for one device and does not expire. It is used only when the keystore is
empty, so a signed-in user always sends their own credential, and both halves
are off unless explicitly set.

---

## The database

One file, shared by the API, the CLI and the web dashboard. That is the whole
point: a figure cannot differ between the phone and the browser if there is
one place it comes from.

### Migrations

There are two runners, and they do not overlap.

**The engine's**, for the finance tables: `db.migrate` runs when a connection
is opened, keyed on the version the database reports — `PRAGMA user_version`
on SQLite, a one-row `schema_version` table on PostgreSQL. Every step is
additive — new columns with defaults, new indexes — and the upgrade is tested
against a database built by the previous version
(`tests/test_migrations.py`).

**Django's**, for `accounts_user` only: ordinary `manage.py migrate`, run by
hand when deploying. It also creates four tables nothing in this project
reads (`auth_permission`, `auth_group`, `auth_group_permissions`,
`django_content_type`) — they come with `django.contrib.auth`, which is
installed for `AUTH_USER_MODEL`. That is the price of a conventional user
model rather than a hand-rolled one (decision D13).

| Version | Adds |
|---|---|
| 1 | transactions, rules, budgets |
| 2 | `currency`, `created_at`, `updated_at` on transactions, and an index on currency |
| 3 | `budget_plans`, holding overall and month-specific budgets as well as the standing ones the CLI sets. The old `budgets` table is copied from and then left alone |
| 4 | `savings_goals` and `goal_movements`. A goal stores no balance: it is the sum of its movements, measured on read |
| 5 | `conversations` and `conversation_messages`, for the assistant. The words only — no figures, so a reopened thread cannot show stale totals |

A fresh database takes the same path as an old one: the v1 schema is created
and then migrated, so the upgrade is exercised every time anyone sets up.

### Currencies, and one thing to decide before upgrading

`amount_cents` holds the amount in **its currency's minor units**. For the
two-decimal currencies the column was built for, that is cents and nothing
has changed. For TZS a minor unit is one shilling: `12500` is TSh 12,500, not
TSh 125.00.

Rows written before the currency column existed are in cents, so the
migration stamps them with a **two-decimal** currency (`USD` by default)
rather than the TZS default — stamping them TZS would silently multiply every
historical amount by a hundred.

If your existing database's history is in some other two-decimal currency,
set `LIFEPILOT_LEGACY_CURRENCY` **before the first connection after
upgrading**. It is read once, by the migration.

### Backups

The data is not in git and never will be (`data/` is ignored). A home server
is one disk in one building.

```bash
sqlite3 data/finance.db "VACUUM INTO '/backups/finance-$(date +%F).db'"
```

A snapshot rather than a file copy — copying while a write is in flight can
capture a torn database — on a schedule, off the machine, and restored
occasionally to prove it works. An unverified backup is a belief.

---

## Tests

```bash
pytest                      # 781: 172 domain, 602 API, budgets, savings, voice, assistant
```

The API tests need neither `pytest-django` nor a test database, because the
service has no Django database. Each one gets a temporary SQLite file and
drives the real DRF stack over it. The Google verifier is replaced in the
fixture — what is being tested is what the API does with an identity, not
whether Google's library can check a signature — but the audience check, the
verified-email check and the owner comparison all still run.

Two of them read the Flutter source: the category and currency catalogues are
written out in both languages, and the tests fail if the two lists drift.

---

## Troubleshooting

| Symptom | Cause |
|---|---|
| `LIFEPILOT_SECRET_KEY must be set` | Exactly what it says. Set it, or set `LIFEPILOT_DEBUG=1` for a throwaway key. |
| Every request 401s, including with a valid Google account | Under the default `owner` policy, `LIFEPILOT_OWNER_EMAIL` is unset or is a different address from the one signing in. Check `LIFEPILOT_REGISTRATION` too: a misspelt value refuses everyone on purpose, and the log says so. |
| A second person 401s while the owner gets in | `LIFEPILOT_REGISTRATION` is still `owner`. Set it to `open`. |
| Google tokens 401 but the static token works | `GOOGLE_SERVER_CLIENT_ID` is unset or is not the **web** client id. |
| `Invalid HTTP_HOST header` | Add the address to `LIFEPILOT_ALLOWED_HOSTS`. |
| The app shows "Could not reach LifePilot" on the emulator | The base URL is `localhost` rather than `10.0.2.2`, or the server is bound to `127.0.0.1` rather than `0.0.0.0`. |
| Amounts a hundred times too large after upgrading an old database | The legacy rows were stamped with the wrong currency. See *Currencies* above. |

---

## Running with `s3` and `celery`

Both arrived in the Phase 2 close-out and both are **extras**, because the
core install stays dependency-free:

```bash
pip install -e ".[api,s3,celery]"       # or just the ones you need
```

Credentials are not read by this project. `boto3` resolves them itself
from the environment, an instance role or a profile — one fewer place a
key can be printed.

```bash
export LIFEPILOT_STORAGE_PROVIDER=s3
export LIFEPILOT_S3_BUCKET=lifepilot-documents
export LIFEPILOT_S3_REGION=af-south-1

export LIFEPILOT_JOB_RUNNER=celery
export LIFEPILOT_CELERY_BROKER=redis://127.0.0.1:6379/0

celery -A lifepilot_api.celery_app worker --loglevel=info
```

**Keep `run_jobs --reclaim-only` on a timer anyway.** A broker redelivers
a message its worker never acknowledged; it cannot know about a job whose
worker was killed between claiming the row and finishing it, which is
exactly the row `reclaim_stale` finds — and it is the same command that
stops a job whose handler is alive and getting nowhere.

**The bucket must be private.** Nothing in this project makes an object
public, and `url()` hands out a presigned link with a five-minute life; a
bucket with public read would make every one of those links redundant and
every key guessable-forever. Block public access at the bucket level.

Two things worth setting on the bucket that this code deliberately does
not do for you, because they are deployment policy and not application
behaviour: **server-side encryption** (the artefacts are already sealed by
`fieldcrypt`, and a scan is not), and a **lifecycle rule to abort
incomplete multipart uploads** after a day — the object-store equivalent
of the `.part` wreckage the local provider cleans up itself.

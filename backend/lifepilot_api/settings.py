"""Django settings for the LifePilot API.

## No ORM over the ledger — an ORM for exactly one thing

LifePilot already has a database, a schema, a migration runner and a
financial engine, in `src/lifepilot/`. The CLI and the web dashboard read and
write through them, and architecture Rule 1 says there is exactly one engine.
Giving Django its own ORM models over the same data would create a second
one — two definitions of a transaction, two sets of migrations, two places a
total could be computed differently — which is the failure this project has
been avoiding since Phase 1.

**That still holds, and nothing in this file changes it.** Every figure the
API returns comes from `lifepilot.services` over `lifepilot.db`, which owns
the SQL. There is no ORM model for a transaction, a budget or a goal, and
there must never be one.

What changed in Phase 1B step 3 is that the service acquired **one** thing
the engine cannot own: accounts. `DATABASES` is therefore no longer empty and
`django.contrib.auth` is installed, for `AUTH_USER_MODEL` and nothing more.
A user table is custody of identity rather than arithmetic over records,
which `RELEASE_1_PHASE_1_REVIEW.md` §6.3 puts on the Django side of the line;
and the engine could not hold it anyway, because Rule 3 keeps
`src/lifepilot/` free of frameworks while identity needs one.

So there are now two migration systems over one database, across disjoint
table sets: `db.migrate` owns the finance tables, keyed on the version the
database reports, and Django's owns `accounts_*`. Neither touches the
other's — see `lifepilot_api/database.py`.

Still absent, and still deliberately: no admin, no sessions, no message
framework, no permission framework. `IsAccountOwner` remains the only
permission class, and authentication is a DRF class over a Google ID token
that now resolves to an account rather than comparing one string to another.

## Configuration

Everything environment-specific comes from the environment, nothing from
this file. `docs/BACKEND_SETUP.md` lists the variables; the ones without a
safe default refuse to start rather than fall back to something insecure.
"""

from __future__ import annotations

import os
import secrets
from pathlib import Path

from . import database

BASE_DIR = Path(__file__).resolve().parent.parent

# --- core -----------------------------------------------------------------

DEBUG = os.environ.get("LIFEPILOT_DEBUG", "").lower() in ("1", "true", "yes")

# A missing key is fatal in production and ephemeral in development: a
# generated key logs everyone out on restart, which is a nuisance while
# developing and a disaster in production, so production has to supply one.
SECRET_KEY = os.environ.get("LIFEPILOT_SECRET_KEY") or (
    secrets.token_urlsafe(50) if DEBUG else ""
)
if not SECRET_KEY:
    raise RuntimeError(
        "LIFEPILOT_SECRET_KEY must be set. Generate one with:\n"
        "  python -c \"import secrets; print(secrets.token_urlsafe(50))\""
    )

ALLOWED_HOSTS = [
    host.strip()
    for host in os.environ.get("LIFEPILOT_ALLOWED_HOSTS", "127.0.0.1,localhost").split(",")
    if host.strip()
]

ROOT_URLCONF = "lifepilot_api.urls"
WSGI_APPLICATION = "lifepilot_api.wsgi.application"

INSTALLED_APPS = [
    # Phase 1B step 3: identity. `contenttypes` is `auth`'s own dependency,
    # not something this service uses — there is still no admin, no sessions
    # and no permission framework in play, and `IsAccountOwner` remains the
    # only permission class. What `auth` is here for is `AUTH_USER_MODEL`,
    # `get_user_model()` and a user model that behaves like every other
    # Django user model (decision D13).
    "django.contrib.contenttypes",
    "django.contrib.auth",
    "rest_framework",
    "accounts",
    # Phase 1B step 7. Strategy §3 lists it; §7 requires it. One table of
    # events a *user* has a right to see about their own account, with no
    # free-text column — see `audit/models.py` for why that absence is the
    # design rather than an omission.
    "audit",
    # Phase 2 Stage 1. One table for every slow thing — OCR, transcription,
    # AI minutes, exports, scheduled sweeps — so that "is it done yet?" has
    # one answer and one endpoint. No handler is registered yet; the first
    # is OCR in Stage 3. See `jobs/models.py` for why the contract was built
    # before its first customer.
    "jobs",
    # Phase 2 Stage 2. The first feature tables that are not about money:
    # a document somebody keeps, and the scans that are it. Byte custody
    # lives in a Django app rather than in the engine (decision D67),
    # because a document *is* a file and `src/lifepilot/` is framework-free.
    "wallet",
    # Phase 2 Stage 6. Module B: folders, notes, tags, and the links to
    # wallet documents that decision D73 says are the only attachments
    # there will ever be. The rules about a folder tree, a tag, a search and
    # a reminder are framework-free modules inside it, for the same reason
    # the wallet's are.
    "notes",
    # Phase 2 Stage 9. Module C: a meeting somebody recorded and what was
    # said in it. Byte custody again (decision D67) — a recording *is* an
    # audio file — and the one table in this project with a `NOT NULL`
    # column that exists to make a prohibition structural: no recording row
    # can be written without an acknowledged consent notice (§8.6).
    "meetings",
    # Shared speech engine, Phase 1. The capability two features need —
    # global voice input and the meeting recorder — in its own app rather
    # than inside either of them, which is `lifepilot_api/quota.py`'s rule
    # (a read two features need moves to where both can see it) applied
    # before the second feature exists rather than after it has been wrong
    # for twelve stages. See `docs/SPEECH_PHASE_1_ASSESSMENT.md` §4.
    "speech",
    "api",
]

#: Identity lives in `accounts`, not in `django.contrib.auth.models.User`:
#: the identifier is an email, there is no username, and there is no usable
#: password because Google Sign-In is the only credential. See
#: `accounts/models.py`.
AUTH_USER_MODEL = "accounts.User"

# No session, auth or message middleware: there are no sessions, no Django
# users and no server-rendered pages to flash messages into.
MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    "django.middleware.common.CommonMiddleware",
]

# Until step 3 this was empty, and that was the whole shape of the service:
# no ORM, nothing for Django to connect to. Identity changes it. The entry is
# derived from `LIFEPILOT_DB` below, so the accounts tables land in the same
# database as the ledger — see `lifepilot_api/database.py` for why that
# matters to step 4, and `RELEASE_1_PHASE_1_REVIEW.md` §7.6 for the decision.
#
# The financial engine still does not use the ORM. Every figure still comes
# from `lifepilot.services` over `lifepilot.db`; Django's connection exists
# to hold accounts and nothing else.
DATABASES: dict[str, dict[str, object]] = {}

USE_TZ = True
TIME_ZONE = os.environ.get("LIFEPILOT_TIMEZONE", "Africa/Dar_es_Salaam")
DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

# --- the ledger -----------------------------------------------------------

#: Which SQLite file the API serves. The same file the CLI and the web
#: dashboard use; one database is the whole point.
LIFEPILOT_DB = os.environ.get("LIFEPILOT_DB", str(BASE_DIR.parent / "data" / "finance.db"))

# Assigned here rather than beside the empty dict above, because it is
# derived from the line immediately before it.
DATABASES["default"] = database.django_database(LIFEPILOT_DB)

# --- authentication -------------------------------------------------------

#: The web OAuth client id the Android app signs in against. An ID token is
#: only trustworthy if its audience is checked, so without this the Google
#: path refuses every request rather than accepting unverified tokens.
GOOGLE_SERVER_CLIENT_ID = os.environ.get("GOOGLE_SERVER_CLIENT_ID", "")

#: The one account admitted, by configuration rather than by schema.
#:
#: Decision D4 — "no users table, because LifePilot is single-user" — was
#: reversed by D11, and Phase 1B made the product multi-user underneath: every
#: owned table carries `user_id` and every query is scoped to the calling
#: account. What is left is a *registration policy*, which is a product
#: question (D50): this address is the only one `permitted_to_sign_in` lets
#: through, and an allow-list of several goes in the same function.
#:
#: Unset still refuses every request, which is the right failure — a server
#: that has not been told whose it is must not decide that the first caller
#: owns it.
LIFEPILOT_OWNER_EMAIL = os.environ.get("LIFEPILOT_OWNER_EMAIL", "").strip().lower()

#: Who may have an account here — the registration policy D50 left open.
#:
#: ``owner`` (the default) is the behaviour described above: one address,
#: refused for everyone else. ``open`` admits **any** Google account whose
#: address Google says is verified, each getting its own account on first
#: sign-in.
#:
#: The default stays ``owner`` deliberately. Opening registration is a
#: decision about a particular deployment — who can reach the server, and
#: whether its operator intends to hold other people's financial records —
#: and a default that made it for every deployment would be the thing D50
#: declined to do. `api.authentication.permitted_to_sign_in` is the one
#: place this is read.
#:
#: ``owner`` still needs `LIFEPILOT_OWNER_EMAIL`; so does ``open``, because
#: the static token resolves to it (see `LIFEPILOT_API_TOKEN`).
LIFEPILOT_REGISTRATION = (
    os.environ.get("LIFEPILOT_REGISTRATION", "owner").strip().lower()
)

#: Spelled out so a typo is a refusal rather than a silently closed door.
#: A misspelt ``opne`` must not read as "not open" and quietly keep every
#: new person out while the operator believes registration is on.
REGISTRATION_POLICIES = ("owner", "open")

#: An optional static bearer token, for scripts and `curl` on the home
#: server. Unset means the static path is off entirely — which is the right
#: default, because a long-lived shared secret is strictly weaker than a
#: short-lived verified token.
LIFEPILOT_API_TOKEN = os.environ.get("LIFEPILOT_API_TOKEN", "")

# --- file storage ---------------------------------------------------------
#
# Where a document, a scan or an audio file goes. "local" is a directory on
# this machine: no credentials, no account, nothing to provision, which is
# what lets the whole upload flow be built and reviewed before anybody buys
# a bucket. See `lifepilot_api/storage.py` and docs/STORAGE.md.
#
# There is deliberately no "s3" yet. A name this server accepted and then
# failed on would break somebody's upload; an unknown name fails at the
# first call instead.
#: The bucket `s3` writes to. No default: a guessed bucket name is a
#: server storing somebody's documents somewhere nobody chose.
LIFEPILOT_S3_BUCKET = os.environ.get("LIFEPILOT_S3_BUCKET", "").strip()

#: The region it lives in. Part of Q4, and a data-protection question as
#: much as a latency one.
LIFEPILOT_S3_REGION = os.environ.get("LIFEPILOT_S3_REGION", "").strip()

#: For an S3-compatible store that is not AWS. Empty means AWS.
LIFEPILOT_S3_ENDPOINT = os.environ.get("LIFEPILOT_S3_ENDPOINT", "").strip()

#: Where the `celery` runner sends work. No default, deliberately: a
#: guessed `localhost` broker makes a misconfigured server look healthy
#: while every job waits in a queue nobody drains.
LIFEPILOT_CELERY_BROKER = os.environ.get("LIFEPILOT_CELERY_BROKER", "").strip()

#: So two deployments against one broker do not drink each other's work.
LIFEPILOT_CELERY_QUEUE = os.environ.get(
    "LIFEPILOT_CELERY_QUEUE", "lifepilot"
).strip()

LIFEPILOT_STORAGE_PROVIDER = os.environ.get(
    "LIFEPILOT_STORAGE_PROVIDER", "local"
).strip().lower()

#: Where the local provider keeps files. Beside the ledger by default, and
#: git-ignored for the same reason the ledger is: a scan of somebody's NIDA
#: card is no more committable than their transactions.
LIFEPILOT_STORAGE_ROOT = os.environ.get(
    "LIFEPILOT_STORAGE_ROOT", str(BASE_DIR.parent / "data" / "files")
)

# --- background work ------------------------------------------------------
#
# Where a long job runs. `inline` does it inside the request that asked,
# which is what the tests use and what makes them deterministic; `thread`
# hands it to a daemon thread and is the development and home-server
# answer, with `manage.py run_jobs` picking up whatever a restart dropped.
#
# There is deliberately no `celery` yet, for the reason there is no `s3`:
# decision D70 keeps the *contract* — idempotent, owner-scoped, bounded
# attempts, failing into a code the client can read — and leaves the
# executor replaceable until Q4 says where this runs. A name this server
# accepted and then could not honour would lose somebody's work.
LIFEPILOT_JOB_RUNNER = os.environ.get("LIFEPILOT_JOB_RUNNER", "inline").strip().lower()

# --- the wallet -----------------------------------------------------------

#: What one account may store, in bytes.
#:
#: A cost ceiling rather than a product tier: nothing here bills, and the
#: subscription phase decides what this becomes. 100 MB is roughly forty
#: phone photographs or a dozen scanned PDFs — or, since Stage 14 made
#: recordings count against it, about five ninety-minute meetings. See
#: `lifepilot_api/quota.py`.
LIFEPILOT_STORAGE_QUOTA_BYTES = int(
    os.environ.get("LIFEPILOT_STORAGE_QUOTA_BYTES", str(100 * 1024 * 1024))
)

#: The keys a document number is encrypted with, newest first (decision
#: D76). `id:key` pairs, comma-separated:
#:
#:     LIFEPILOT_FIELD_KEYS="k2:<urlsafe-base64>,k1:<urlsafe-base64>"
#:
#: The first key encrypts; the rest only decrypt, which is what makes
#: rotation a configuration change rather than a flag day. Generate one with
#:
#:     python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"
#:
#: **Unset means a document number cannot be stored**, and the endpoint says
#: so. The alternatives were storing it in plain text — the thing encryption
#: is for — or deriving a key from `SECRET_KEY`, which would make rotating
#: `SECRET_KEY` silently destroy every stored number. Refusing is the only
#: option that does not lose something quietly. A document with no number is
#: an ordinary document, so the wallet works without this.
LIFEPILOT_FIELD_KEYS = os.environ.get("LIFEPILOT_FIELD_KEYS", "")

#: Which engine reads the text of a document. `local` is `wallet.ocr`:
#: in-process, no credential, and the file never leaves this server.
#:
#: It lifts an embedded text layer out of a PDF with `pypdf`, which needs
#: nothing beyond `[api]`, and reads a photograph with Tesseract, which
#: needs a **system package** — `apt install tesseract-ocr` — plus the
#: `[ocr]` extra. A server without it says `wallet.ocr.unavailable` rather
#: than pretending, because a pip extra cannot install a binary. See
#: `docs/WALLET.md`.
LIFEPILOT_OCR_PROVIDER = os.environ.get(
    "LIFEPILOT_OCR_PROVIDER", "local"
).strip().lower()

#: How many documents one account may have read in a day.
#:
#: A cost ceiling and not a product tier, counted from the job table. Here
#: rather than only as a `getattr` default so that `BACKEND_SETUP.md`'s
#: environment table has something to point at.
LIFEPILOT_OCR_DAILY_LIMIT = int(
    os.environ.get("LIFEPILOT_OCR_DAILY_LIMIT", "50")
)

#: Which engine transcribes a meeting. `local` is `meetings.transcribe`:
#: in-process, no credential, and the audio never leaves this server.
#:
#: It shells out to a `whisper`-compatible CLI, which is a **system
#: package** like Tesseract — there is no zero-dependency path for speech
#: the way a PDF's text layer is one for OCR. A server without it says
#: `meetings.transcription.unavailable` rather than pretending.
#:
#: `soniox` is the second, added in Release 2 Phase M, and it is the
#: **first provider in any seam in this project that sends a file
#: offsite**. It needs `LIFEPILOT_SONIOX_API_KEY` below and answers
#: `meetings.transcription.unavailable` without one, which is the same
#: answer `local` gives with no binary — a provider that cannot work says
#: so rather than pretending.
#:
#: The default stays `local`. Turning this on is a decision about where a
#: room full of people's voices may go, and a default that sent them
#: somewhere would make that decision for every deployment that never read
#: this file. R5 and R13 are narrowed and not closed: what a vendor's
#: terms allow is a question about a contract, and no setting can answer
#: it. See `docs/MEETINGS.md`.
LIFEPILOT_TRANSCRIPTION_PROVIDER = os.environ.get(
    "LIFEPILOT_TRANSCRIPTION_PROVIDER", "local"
).strip().lower()

# --- Soniox (Release 2 Phase M) -------------------------------------------
#
# Every one of these is read through `meetings/soniox.py`'s accessors
# rather than imported, so a test can override one and a deployment that
# changes one needs no code change.

#: The secret. **No default, and never a guessed one** — the reason
#: `LIFEPILOT_SECRET_KEY` has none and `LIFEPILOT_CELERY_BROKER` has none:
#: a placeholder makes a misconfigured server look healthy right up until
#: somebody's first meeting.
#:
#: This value never leaves the server. The app is given a **temporary**
#: key minted per session (`meetings/live.py`), which is §5's *never
#: expose secret API credentials in Flutter* and is what Soniox's own
#: documentation tells integrators to do.
LIFEPILOT_SONIOX_API_KEY = os.environ.get("LIFEPILOT_SONIOX_API_KEY", "")

#: Where the service is. Overridable because their projects are
#: region-scoped, and because every test in this suite points it at a fake
#: — no automated test may make a paid request (§9).
LIFEPILOT_SONIOX_BASE_URL = os.environ.get("LIFEPILOT_SONIOX_BASE_URL", "")

#: The real-time socket the **client** connects to. This server never
#: opens it; it is handed to the app with a temporary key.
LIFEPILOT_SONIOX_REALTIME_URL = os.environ.get("LIFEPILOT_SONIOX_REALTIME_URL", "")

#: The two models, settable because their v5 pair retires on 2027-02-01
#: and a deployment should be able to move without waiting for a release.
#: Blank means the current default in `meetings/soniox.py`.
LIFEPILOT_SONIOX_ASYNC_MODEL = os.environ.get("LIFEPILOT_SONIOX_ASYNC_MODEL", "")
LIFEPILOT_SONIOX_REALTIME_MODEL = os.environ.get("LIFEPILOT_SONIOX_REALTIME_MODEL", "")

#: How fast an account may ask for a live key, as a burst ceiling
#: separate from the daily allowance below. Six a minute is more than any
#: person starting meetings needs and far less than a client in a retry
#: loop would manage.
LIFEPILOT_LIVE_RATE = os.environ.get("LIFEPILOT_LIVE_RATE", "6/min")

#: How many live sessions one account may start in a day.
#:
#: Counted separately from `LIFEPILOT_TRANSCRIPTION_DAILY_LIMIT` because
#: the two are different costs with different shapes: a transcription is
#: billed for a file whose length this server measured, and a live session
#: is billed for however long somebody leaves a socket open. Ten of each
#: rather than ten between them, because a person who transcribes their
#: uploads should not find they can no longer record.
LIFEPILOT_LIVE_DAILY_LIMIT = int(os.environ.get("LIFEPILOT_LIVE_DAILY_LIMIT", "10"))

# --- the shared speech engine (Phase 1) -----------------------------------
#
# The eighth provider seam. It arranges recognition rather than performing
# it, so the only engine that can be named here is one that can be streamed
# to — there is no in-process option, which is the honest difference from
# `LIFEPILOT_TRANSCRIPTION_PROVIDER` above. A server with nothing configured
# answers `speech.unavailable` rather than pretending.

#: Which engine answers a speech session. `soniox` is the one implemented,
#: and it needs `LIFEPILOT_SONIOX_API_KEY` above like the recorder does.
LIFEPILOT_SPEECH_PROVIDER = (
    os.environ.get("LIFEPILOT_SPEECH_PROVIDER", "soniox").strip().lower()
)

#: How many **voice-input** sessions one account may start in a day.
#:
#: Fifty, where a live meeting's allowance is ten, because §6 says not to
#: mix the two and the costs are not alike: a dictation is bounded at two
#: minutes by `sessions.VOICE_INPUT_CEILING_SECONDS` and a meeting runs to
#: ninety. Fifty dictations is somebody recording every transaction they
#: make for a day; ten would be somebody giving up by lunchtime.
LIFEPILOT_VOICE_SESSION_DAILY_LIMIT = int(
    os.environ.get("LIFEPILOT_VOICE_SESSION_DAILY_LIMIT", "50")
)

#: How fast an account may ask for a speech credential, as a burst ceiling
#: separate from the daily allowance. Higher than the live meeting's six a
#: minute because a person dictating several transactions in a row is
#: ordinary, where starting six meetings in a minute is not.
LIFEPILOT_SPEECH_RATE = os.environ.get("LIFEPILOT_SPEECH_RATE", "20/min")

#: How many recordings one account may have transcribed in a day.
#:
#: Ten, where OCR's is fifty, because a transcription is minutes of
#: billing where a reading is seconds of CPU. Ten ninety-minute meetings
#: is fifteen hours of audio in a day, which is not a person using the
#: feature.
LIFEPILOT_TRANSCRIPTION_DAILY_LIMIT = int(
    os.environ.get("LIFEPILOT_TRANSCRIPTION_DAILY_LIMIT", "10")
)

#: Which engine drafts a meeting's minutes. `local` is `meetings.draft`:
#: extractive, in-process, no credential, and the transcript never leaves
#: this server. It picks the sentences that announce themselves as
#: decisions, actions or concerns (`meetings/cues.py`, in both languages)
#: and cites the segment each one is.
#:
#: **No language model is implemented**, deliberately: a drafting provider
#: is handed the whole transcript of a meeting, which is the most
#: sensitive text this product holds and contains other people's words.
#: Which model may read it is R5, R13 and R49. See `docs/MEETINGS.md`.
LIFEPILOT_MINUTES_PROVIDER = os.environ.get(
    "LIFEPILOT_MINUTES_PROVIDER", "local"
).strip().lower()

#: How many recordings one account may have minutes drafted for in a day.
#:
#: The same ten as transcription, and for the same reason: with a language
#: model configured this is a per-meeting cost, and a meeting that is
#: worth summarising twenty times in one day is not a meeting.
LIFEPILOT_MINUTES_DAILY_LIMIT = int(
    os.environ.get("LIFEPILOT_MINUTES_DAILY_LIMIT", "10")
)

#: How often one caller may open a share link.
#:
#: The strictest ceiling in the service, and keyed by address because the
#: caller has no account — a landlord or a clerk rather than a LifePilot
#: user. A 256-bit token means guessing is not a strategy, so this is not
#: about enumeration: it is about one address pulling an unbounded number of
#: signed file URLs out of a link it holds, and the bandwidth that costs.
LIFEPILOT_SHARE_RATE = os.environ.get("LIFEPILOT_SHARE_RATE", "20/min")

#: How many files one account may ask to have read per day.
#:
#: A cost ceiling, not a product tier — the same shape as the assistant's
#: daily limit, and counted from `jobs_processingjob` rather than a column
#: somebody has to keep. Nothing is spent without a tap, so this bounds a
#: loop in a client rather than a person.
LIFEPILOT_OCR_DAILY_LIMIT = int(os.environ.get("LIFEPILOT_OCR_DAILY_LIMIT", "50"))

# --- voice extraction -----------------------------------------------------
#
# Which engine reads a spoken sentence. "rules" is `lifepilot.voice`:
# in-process, no credentials, no per-request cost, and the user's text
# never leaves this server. See docs/VOICE.md for adding another.
LIFEPILOT_EXTRACTION_PROVIDER = os.environ.get(
    "LIFEPILOT_EXTRACTION_PROVIDER", "rules"
).strip().lower()

#: How often one account may ask for a sentence to be read. Nobody speaks
#: thirty transactions a minute, so this is generous for a person and a
#: ceiling on what a loop in a client — or a stolen token — could spend
#: against a provider that charges per request.
LIFEPILOT_VOICE_RATE = os.environ.get("LIFEPILOT_VOICE_RATE", "30/min")

# --- the assistant --------------------------------------------------------
#
# Which engine words an answer. "rules" is `api.replies`: in-process, no
# credential, no per-request cost, and the question never leaves this
# server. A model provider is added in `api/assistant.py`; see
# docs/ASSISTANT.md. Whatever answers, the figures are always calculated
# by `api/tools.py` from the ledger — a provider words them and is
# checked afterwards, and is never asked to compute.
LIFEPILOT_ASSISTANT_PROVIDER = os.environ.get(
    "LIFEPILOT_ASSISTANT_PROVIDER", "rules"
).strip().lower()

#: How often one account may ask. A ceiling on what a loop in a client —
#: or a stolen token — could spend against a provider that charges per
#: request.
LIFEPILOT_ASSISTANT_RATE = os.environ.get("LIFEPILOT_ASSISTANT_RATE", "20/min")

#: Questions per day. A cost ceiling, not a product tier: nothing here
#: bills, and the subscription phase decides what this becomes.
LIFEPILOT_ASSISTANT_DAILY_LIMIT = int(
    os.environ.get("LIFEPILOT_ASSISTANT_DAILY_LIMIT", "50")
)

# --- the floor under every endpoint ---------------------------------------
#
# Requests per account per minute, for every view that does not set a
# stricter one of its own. Until Stage 0 there was no default throttle at
# all, so only `voice` and `assistant` were limited and everything else was
# open (finding A8). See `api/throttling.py` for what the number is for —
# in short, it is far above what a person produces and far below what a
# loop or a stolen credential does.
LIFEPILOT_DEFAULT_RATE = os.environ.get("LIFEPILOT_DEFAULT_RATE", "180/min")

#: Reading bytes back, per caller per minute.
#:
#: Stricter than the floor, because moving bytes is the most expensive
#: thing this service does per request and the only one whose cost is
#: partly paid in somebody else's bandwidth. Both file endpoints take no
#: credential — the signed token is the capability — so for most callers
#: this counts per address.
LIFEPILOT_FILES_RATE = os.environ.get("LIFEPILOT_FILES_RATE", "60/min")

#: **Writing** bytes, per caller per minute. Stricter again, and separate
#: since Stage 12's throttle review found why.
#:
#: One rate used to cover both directions, chosen in Stage 1 when the
#: largest thing anybody could upload was a 10 MB scan. Stage 9 raised the
#: per-request ceiling to 150 MB for ninety minutes of audio — so the
#: same 60/min quietly went from permitting 600 MB a minute to permitting
#: 9 GB, which is not a decision anybody took.
#:
#: 20/min is still far more than a person produces: a document is a
#: handful of scans and a meeting is one file. What bounds the *total*
#: should be the storage quota rather than a request rate, and audio does
#: not count against it yet (risk R51) — until it does, this rate is
#: doing work it should not have to.
LIFEPILOT_UPLOAD_RATE = os.environ.get("LIFEPILOT_UPLOAD_RATE", "20/min")

#: Autosaving a note's draft, per caller per minute.
#:
#: Its own scope rather than the default floor, because decision D79 says a
#: per-view ceiling **replaces** the floor instead of stacking with it.
#: Without this, somebody typing for ten minutes would spend a third of
#: their whole request allowance on drafts and find the rest of the app
#: refusing them. 120/min is far more than a client sending one every few
#: seconds needs, and far less than a loop.
LIFEPILOT_DRAFT_RATE = os.environ.get("LIFEPILOT_DRAFT_RATE", "120/min")

#: Credentials for a model provider, when one is configured. Read here
#: and never sent to any client.
LIFEPILOT_AI_API_KEY = os.environ.get("LIFEPILOT_AI_API_KEY", "")
LIFEPILOT_AI_MODEL = os.environ.get("LIFEPILOT_AI_MODEL", "")
LIFEPILOT_AI_TIMEOUT = float(os.environ.get("LIFEPILOT_AI_TIMEOUT", "20"))

REST_FRAMEWORK = {
    # Order matters. The static authenticator declines quietly when the
    # token is not its own, so trying it first lets a script's token
    # through; the Google one raises on a token it cannot verify, which
    # would otherwise end the request before the static path was reached.
    "DEFAULT_AUTHENTICATION_CLASSES": [
        "api.authentication.StaticTokenAuthentication",
        "api.authentication.GoogleIDTokenAuthentication",
    ],
    "DEFAULT_PERMISSION_CLASSES": ["api.permissions.IsAccountOwner"],
    # JSON in, JSON out. The browsable API renders HTML forms and wants
    # template and auth machinery this service does not install.
    "DEFAULT_RENDERER_CLASSES": ["rest_framework.renderers.JSONRenderer"],
    "DEFAULT_PARSER_CLASSES": ["rest_framework.parsers.JSONParser"],
    "UNAUTHENTICATED_USER": None,
    "EXCEPTION_HANDLER": "api.errors.exception_handler",
    # A floor under every endpoint. A view wanting a stricter ceiling sets
    # `throttle_classes` of its own, which replaces this rather than adding
    # to it — `voice` and `assistant` both do.
    "DEFAULT_THROTTLE_CLASSES": ["api.throttling.AccountRateThrottle"],
    "DEFAULT_THROTTLE_RATES": {
        "account": LIFEPILOT_DEFAULT_RATE,
        "files": LIFEPILOT_FILES_RATE,
        "uploads": LIFEPILOT_UPLOAD_RATE,
        "drafts": LIFEPILOT_DRAFT_RATE,
        "shares": LIFEPILOT_SHARE_RATE,
        "voice": LIFEPILOT_VOICE_RATE,
        "assistant": LIFEPILOT_ASSISTANT_RATE,
        "live": LIFEPILOT_LIVE_RATE,
        # The shared speech engine's own scope, separate from "live"
        # because §6 says a dictation and a meeting are not the same
        # request and a shared bucket would let one starve the other.
        "speech": LIFEPILOT_SPEECH_RATE,
    },
}

# --- logging --------------------------------------------------------------

LOGGING = {
    "version": 1,
    "disable_existing_loggers": False,
    "handlers": {"console": {"class": "logging.StreamHandler"}},
    "root": {"handlers": ["console"], "level": "INFO"},
    "loggers": {
        # Rejected credentials are worth seeing on a server exposed to a
        # network, and are logged without the token itself.
        "api.authentication": {"level": "INFO"},
    },
}

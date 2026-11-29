"""Django settings for the LifePilot API.

## Django without the ORM

`INSTALLED_APPS` has no `django.contrib.*` in it and `DATABASES` is empty.
That is deliberate, and it is the whole shape of this service.

LifePilot already has a database, a schema, a migration runner and a
financial engine, in `src/lifepilot/`. The CLI and the web dashboard read and
write through them, and architecture Rule 1 says there is exactly one engine.
Giving Django its own ORM models over the same data would create a second
one — two definitions of a transaction, two sets of migrations, two places a
total could be computed differently — which is the failure this project has
been avoiding since Phase 1.

So Django is used for what it is good at here and nothing else: routing,
request parsing, authentication, serialization and status codes. Every read
and write goes through `lifepilot.services`, which goes through
`lifepilot.db`, which owns the SQL. No Django migration exists because Django
owns no tables. The migrations that matter are in `db.migrate`, keyed on
SQLite's `user_version`.

The practical effects: no admin, no sessions, no `django.contrib.auth` user
model, and `manage.py migrate` has nothing to do. Authentication is a DRF
authentication class over a Google ID token, not a database lookup.

## Configuration

Everything environment-specific comes from the environment, nothing from
this file. `docs/BACKEND_SETUP.md` lists the variables; the ones without a
safe default refuse to start rather than fall back to something insecure.
"""

from __future__ import annotations

import os
import secrets
from pathlib import Path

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
    "rest_framework",
    "api",
]

# No session, auth or message middleware: there are no sessions, no Django
# users and no server-rendered pages to flash messages into.
MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    "django.middleware.common.CommonMiddleware",
]

# Django requires the setting to exist. Empty means "no ORM", which is the
# point — see the module docstring.
DATABASES: dict[str, dict[str, object]] = {}

USE_TZ = True
TIME_ZONE = os.environ.get("LIFEPILOT_TIMEZONE", "Africa/Dar_es_Salaam")
DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

# --- the ledger -----------------------------------------------------------

#: Which SQLite file the API serves. The same file the CLI and the web
#: dashboard use; one database is the whole point.
LIFEPILOT_DB = os.environ.get("LIFEPILOT_DB", str(BASE_DIR.parent / "data" / "finance.db"))

# --- authentication -------------------------------------------------------

#: The web OAuth client id the Android app signs in against. An ID token is
#: only trustworthy if its audience is checked, so without this the Google
#: path refuses every request rather than accepting unverified tokens.
GOOGLE_SERVER_CLIENT_ID = os.environ.get("GOOGLE_SERVER_CLIENT_ID", "")

#: The one account allowed in. LifePilot is a single-user product (decision
#: D4), so authorisation is this line: a verified token for any other Google
#: account is a valid token for the wrong person.
LIFEPILOT_OWNER_EMAIL = os.environ.get("LIFEPILOT_OWNER_EMAIL", "").strip().lower()

#: An optional static bearer token, for scripts and `curl` on the home
#: server. Unset means the static path is off entirely — which is the right
#: default, because a long-lived shared secret is strictly weaker than a
#: short-lived verified token.
LIFEPILOT_API_TOKEN = os.environ.get("LIFEPILOT_API_TOKEN", "")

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
    "DEFAULT_THROTTLE_RATES": {
        "voice": LIFEPILOT_VOICE_RATE,
        "assistant": LIFEPILOT_ASSISTANT_RATE,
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

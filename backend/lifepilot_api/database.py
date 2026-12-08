"""Turning `$LIFEPILOT_DB` into a Django `DATABASES` entry.

Phase 1B step 3 is the first time this service has an ORM at all. Until now
`DATABASES` was empty on purpose: every read and write went through
`lifepilot.db`, and there was nothing for Django to connect to.

Identity changes that. A user table is Django's — it is custody of accounts,
not arithmetic over records (`RELEASE_1_PHASE_1_REVIEW.md` §6.3), so it is an
ORM model with Django migrations behind it.

## One setting, one database

`$LIFEPILOT_DB` already carries either a SQLite path or a `postgresql://`
URL (decision D25), and it keeps doing so. This module translates whichever
it is into the dict Django wants, so **the accounts tables land in the same
database as the ledger**. That is deliberate:

- Step 4 adds `user_id` to the finance tables. Rows that point at accounts
  living in a different database could never be joined or checked.
- One database is one backup. Two would mean a restore could bring back a
  ledger whose owners had gone, or owners whose ledger had.
- `RELEASE_1_PHASE_1_REVIEW.md` §7.6 settled it: one database, two migration
  systems over disjoint table sets. The engine's runner owns the finance
  tables; Django's owns `accounts_*`. Neither touches the other's.

## What this is not

It is not a general database-URL parser, and it should not grow into one.
It handles the two shapes `$LIFEPILOT_DB` is documented to take.
"""

from __future__ import annotations

from pathlib import Path
from urllib.parse import parse_qsl, unquote, urlsplit

POSTGRES_SCHEMES = ("postgresql", "postgres")

#: Matches the engine's own `PRAGMA busy_timeout = 5000`. Two writers now
#: share one SQLite file — the engine's connection and Django's — so brief
#: contention should wait rather than raise.
SQLITE_TIMEOUT_SECONDS = 5


def is_url(target: str) -> bool:
    return str(target).startswith(tuple(f"{s}://" for s in POSTGRES_SCHEMES))


def django_database(target: str | Path) -> dict[str, object]:
    """The `DATABASES["default"]` entry for [target]."""
    if not is_url(str(target)):
        return {
            "ENGINE": "django.db.backends.sqlite3",
            "NAME": str(target),
            "OPTIONS": {"timeout": SQLITE_TIMEOUT_SECONDS},
            # Django wraps each test in a transaction by default; this
            # project's tests do not use Django's test case machinery, so
            # the setting is irrelevant either way and left at its default.
            "ATOMIC_REQUESTS": False,
        }

    parts = urlsplit(str(target))

    # Query parameters carry through to libpq — `options=-csearch_path%3D…`
    # is how the test harness gives each test its own schema, and Django
    # passes OPTIONS straight to the driver.
    options = {key: unquote(value) for key, value in parse_qsl(parts.query)}

    return {
        "ENGINE": "django.db.backends.postgresql",
        "NAME": parts.path.lstrip("/"),
        "USER": unquote(parts.username or ""),
        "PASSWORD": unquote(parts.password or ""),
        "HOST": parts.hostname or "",
        "PORT": str(parts.port or ""),
        "OPTIONS": options,
        "ATOMIC_REQUESTS": False,
        "CONN_MAX_AGE": 0,
    }

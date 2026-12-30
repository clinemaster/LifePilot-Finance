import importlib
import os
import sys
from contextlib import contextmanager
from datetime import date as Date
from pathlib import Path

import pytest

from tests.speech_provider import speech_engine  # noqa: F401

from lifepilot import db

BACKEND = Path(__file__).resolve().parent.parent / "backend"


# --- the engine's database -------------------------------------------------
#
# Every domain test asks for `conn`, so pointing that one fixture at a
# second engine is what makes the suite run twice over the same assertions.
# Without `$LIFEPILOT_TEST_DATABASE_URL` nothing changes: an in-memory
# SQLite database, as before.

#: Set to a `postgresql://…` URL to run the engine tests against PostgreSQL.
#: `docs/RELEASE_1_PHASE_1B_STEPS_1_2.md` §6 has the command.
POSTGRES_URL_VAR = "LIFEPILOT_TEST_DATABASE_URL"


def postgres_test_url() -> str | None:
    return os.environ.get(POSTGRES_URL_VAR) or None


@pytest.fixture
def conn():
    """A database with the schema applied, on whichever engine is configured.

    On PostgreSQL each test gets its own schema rather than its own
    database: `CREATE DATABASE` cannot run inside a transaction and costs a
    template copy per test, while a schema is immediate and gives the same
    isolation. `search_path` is set on the connection itself, so `db.connect`
    builds the schema inside it without knowing it is there.
    """
    url = postgres_test_url()
    if url is None:
        connection = db.connect(":memory:")
        yield connection
        connection.close()
        return

    yield from _postgres_connection(url)


#: Prefix every per-test schema shares, so the sweep below can find them.
SCHEMA_PREFIX = "t_"

#: How old an abandoned schema must be before the sweep removes it.
#:
#: The guard that makes sweeping safe at all. A test schema belonging to a
#: **currently running** session is minutes old at most, so anything older
#: than this was left by a session that is no longer running — and dropping
#: a live session's schema would be far worse than leaving a dead one.
#:
#: Two hours rather than two minutes because the full PostgreSQL suite takes
#: over half an hour, and a schema created in its first minute is still live
#: in its last.
STALE_AFTER_SECONDS = 2 * 60 * 60


def schema_name(now: float | None = None) -> str:
    """A unique schema name carrying the time it was made.

    The timestamp is what lets the sweep tell an abandoned schema from a
    live one. Postgres records no creation time for a schema, so it has to
    be in the name.
    """
    import time
    import uuid

    stamp = int(time.time() if now is None else now)
    return f"{SCHEMA_PREFIX}{stamp}_{uuid.uuid4().hex[:12]}"


def is_stale(name: str, *, now: float, after: int = STALE_AFTER_SECONDS) -> bool:
    """Whether [name] is an abandoned test schema old enough to remove.

    **A name without a readable timestamp is never stale.** Those come from
    a version of this harness that did not stamp them, and the sweep cannot
    tell one left behind last week from one a session is using right now.
    Leaving a dead schema costs a little disk; dropping a live one loses
    somebody's test run, so the uncertain case is left alone.
    """
    if not name.startswith(SCHEMA_PREFIX):
        return False
    parts = name[len(SCHEMA_PREFIX) :].split("_", 1)
    if len(parts) != 2 or not parts[0].isdigit():
        return False
    return (now - int(parts[0])) > after


def sweep_stale_schemas(url: str) -> list[str]:
    """Remove test schemas a killed session left behind. Returns their names.

    `_postgres_schema` drops its schema in a `finally`, so an orderly
    failure cleans up after itself. A **killed** process never runs that —
    `Ctrl-C` on a 36-minute run, or a cancelled CI job — and the schemas
    stay. Harmless on a throwaway server; on a database shared between CI
    jobs they accumulate indefinitely.

    Swept at the start of a session rather than the end, because the end is
    exactly what does not happen when a process is killed.

    Never fatal: a developer without rights to drop a schema, or a server
    that has gone away, gets a session that runs anyway. Cleaning up is not
    what anybody ran the tests for.
    """
    import time

    import psycopg

    now = time.time()
    dropped: list[str] = []
    try:
        # A short timeout, because this runs before the first test and must
        # not be able to delay a session. Without one, an unreachable
        # server costs over two minutes of retries here — measured, when
        # the test for "the server is not there" became the slowest test in
        # the suite by a factor of two thousand.
        admin = psycopg.connect(url, autocommit=True, connect_timeout=3)
    except Exception:
        return dropped

    try:
        rows = admin.execute(
            """SELECT schema_name FROM information_schema.schemata
                WHERE schema_name LIKE %s""",
            (f"{SCHEMA_PREFIX}%",),
        ).fetchall()
        for (name,) in rows:
            if not is_stale(name, now=now):
                continue
            try:
                admin.execute(f'DROP SCHEMA "{name}" CASCADE')
                dropped.append(name)
            except Exception:
                # Somebody else's, or in use. Leave it.
                continue
    except Exception:
        return dropped
    finally:
        admin.close()
    return dropped


@contextmanager
def _postgres_schema(url: str):
    """A private schema for one test, and the URL that lands in it.

    `CREATE DATABASE` cannot run inside a transaction and costs a template
    copy per test; a schema is immediate and isolates just as well. Setting
    `search_path` on the connection means `db.connect` builds the tables
    inside it without being told it is there.
    """
    import psycopg

    schema = schema_name()
    admin = psycopg.connect(url, autocommit=True)
    try:
        admin.execute(f'CREATE SCHEMA "{schema}"')
        separator = "&" if "?" in url else "?"
        try:
            yield f"{url}{separator}options=-csearch_path%3D{schema}"
        finally:
            admin.execute(f'DROP SCHEMA "{schema}" CASCADE')
    finally:
        admin.close()


def _postgres_connection(url: str):
    with _postgres_schema(url) as scoped:
        connection = db.connect(scoped)
        try:
            yield connection
        finally:
            connection.close()


@pytest.fixture
def sqlite_conn():
    """Always SQLite, whatever the suite is otherwise running against.

    So a test can hold both engines at once and compare them.
    """
    connection = db.connect(":memory:")
    yield connection
    connection.close()


@pytest.fixture
def postgres_conn():
    """Always PostgreSQL, or skip the test saying why.

    Skipping rather than passing is deliberate: a compatibility test that
    quietly succeeds when the engine it is about was never started is worse
    than no test, because the report it feeds would claim coverage that did
    not happen.
    """
    url = postgres_test_url()
    if url is None:
        pytest.skip(f"PostgreSQL not configured: set ${POSTGRES_URL_VAR}")
    yield from _postgres_connection(url)


# --- the API ---------------------------------------------------------------
#
# Django is configured once per test session and never touches a Django
# database, because the service has none: `settings.DATABASES` is empty and
# every read and write goes through `lifepilot.db` to one SQLite file. That
# is why these tests need neither pytest-django nor a migration step — the
# ledger each test gets is a fresh temporary file, pointed at by a setting.


def _configure_django() -> None:
    if str(BACKEND) not in sys.path:
        sys.path.insert(0, str(BACKEND))

    os.environ.setdefault("DJANGO_SETTINGS_MODULE", "lifepilot_api.settings")
    os.environ.setdefault("LIFEPILOT_SECRET_KEY", "test-only-key")
    # Django's test client calls itself "testserver". Allowed here and
    # nowhere else: the production list comes from the environment.
    os.environ.setdefault("LIFEPILOT_ALLOWED_HOSTS", "testserver,127.0.0.1,localhost")
    os.environ.setdefault("LIFEPILOT_OWNER_EMAIL", "amina.hassan@gmail.com")
    os.environ.setdefault("GOOGLE_SERVER_CLIENT_ID", "test-web-client.apps.googleusercontent.com")

    import django

    django.setup()
    _reset_connections_when_databases_change()


def _reset_connections_when_databases_change() -> None:
    """Make `override_settings(DATABASES=…)` actually re-point the ORM.

    Django lists `DATABASES` in `COMPLEX_OVERRIDE_SETTINGS` and ships **no**
    receiver for it, so overriding it changes the setting and nothing else:
    `connections.settings` is a cached property and the connection objects
    themselves live in a `Local`, both populated when the process started.
    The visible symptom is accounts from one test turning up in the next,
    because every test is writing to whichever database was configured
    first.

    This is the receiver Django does ship for `CACHES`
    (`django/test/signals.py`), applied to `DATABASES`: close what is open,
    recompute the settings, and drop the cached connection objects so the
    next access builds one against the new target. Registered once, so it
    covers both entering and leaving an override.
    """
    from asgiref.local import Local
    from django.core.signals import setting_changed
    from django.db import connections
    from django.dispatch import receiver

    @receiver(setting_changed, weak=False)
    def _reset(*, setting, **kwargs):
        if setting != "DATABASES":
            return
        connections.close_all()
        connections._settings = connections.settings = connections.configure_settings(
            None
        )
        connections._connections = Local(connections.thread_critical)


def pytest_configure(config):
    """Configure Django before collection, not before the first test.

    A test module that imports `rest_framework.test` at the top — which is
    the natural place to import it — reads DRF's settings while the module
    is being imported, and that happens during collection. A session
    fixture would be too late.
    """
    _configure_django()

    url = postgres_test_url()
    if url is None:
        return

    # Clear up after any session that was killed before it could. Reported
    # rather than done quietly: a sweep that drops thirty schemas is saying
    # something about how often runs are being interrupted, and a cleanup
    # nobody sees is a cleanup nobody can question.
    dropped = sweep_stale_schemas(url)
    if dropped:
        print(
            f"\nSwept {len(dropped)} abandoned test schema(s) older than "
            f"{STALE_AFTER_SECONDS // 3600}h: {', '.join(sorted(dropped)[:5])}"
            + (" …" if len(dropped) > 5 else "")
        )


def _django_settings_for(target: str) -> dict:
    """`LIFEPILOT_DB` and the `DATABASES` entry derived from it.

    Both have to be overridden together. `DATABASES` is computed from
    `LIFEPILOT_DB` when settings are first read, so overriding only the
    latter would leave Django connected to wherever the process started —
    which, in a test run, is the developer's real ledger.
    """
    from lifepilot_api import database

    return {
        "LIFEPILOT_DB": target,
        "DATABASES": {"default": database.django_database(target)},
    }


def _migrate() -> None:
    from django.core.management import call_command

    call_command("migrate", verbosity=0, interactive=False)


@pytest.fixture(scope="session")
def _ledger_template(tmp_path_factory):
    """One SQLite file with both schemas in it, built once per session.

    Step 3 gave the service an ORM, so an API test now needs Django's
    tables as well as the engine's. Running `migrate` per test would add
    a few hundred milliseconds to each of 561 tests; building the file once
    and copying it is a file copy. The copy is what gives each test its own
    database, so isolation is unchanged.
    """
    from django.test import override_settings

    path = tmp_path_factory.mktemp("ledger-template") / "finance.db"

    # The engine's own schema and migration runner first...
    connection = db.connect(str(path))
    connection.close()

    # ...then Django's, into the same file. Two migration systems, one
    # database, disjoint tables — see `lifepilot_api/database.py`.
    with override_settings(**_django_settings_for(str(path))):
        _migrate()
    return path


@pytest.fixture
def ledger_path(tmp_path, request):
    """A private database for one test, wired into the settings.

    A file by default. With `$LIFEPILOT_TEST_DATABASE_URL` set it is a
    PostgreSQL URL scoped to a throwaway schema instead, which is what puts
    the API and `services.py` — 561 tests — on the second engine rather than
    only the domain layer. `LIFEPILOT_DB` carries either, so nothing in
    `backend/` changes to make this work.

    No test treats the value as a filesystem path; the ones that take this
    fixture do so to activate the override, not to read the file.
    """
    import shutil

    from django.test import override_settings

    url = postgres_test_url()
    if url is None:
        template = request.getfixturevalue("_ledger_template")
        path = tmp_path / "finance.db"
        shutil.copyfile(template, path)
        with override_settings(**_django_settings_for(str(path))):
            yield path
        return

    # No template shortcut on PostgreSQL: a schema cannot be cloned the way
    # a file can, so each test's schema is migrated. That is the bulk of
    # what makes the PostgreSQL run slower than the SQLite one.
    with _postgres_schema(url) as scoped:
        with override_settings(**_django_settings_for(scoped)):
            _migrate()
            yield scoped


@pytest.fixture
def ledger(ledger_path):
    """A connection to the same file the API under test is serving."""
    connection = db.connect(str(ledger_path))
    yield connection
    connection.close()


@pytest.fixture
def owner_email():
    return "amina.hassan@gmail.com"


@pytest.fixture
def api(ledger_path, owner_email, monkeypatch):
    """An authenticated client.

    The Google verifier is replaced rather than called: a real one needs a
    live account, Google's keys and a network, and what these tests are
    checking is what the API does with the identity, not whether Google's
    library can check a signature. The replacement is exercised through the
    real authentication class, so the audience check, the verified-email
    check and the owner comparison all still run.
    """
    from rest_framework.test import APIClient

    import api.authentication as auth

    def fake_verify(token: str, audience: str) -> dict:
        if token == "owner-token":
            return {"email": owner_email, "email_verified": True, "sub": "uid-1", "name": "Amina"}
        if token == "stranger-token":
            return {
                "email": "someone.else@gmail.com",
                "email_verified": True,
                "sub": "uid-2",
            }
        if token == "unverified-token":
            return {"email": owner_email, "email_verified": False, "sub": "uid-3"}
        raise ValueError("token is not valid")

    monkeypatch.setattr(auth, "verify_google_id_token", fake_verify)

    client = APIClient()
    client.credentials(HTTP_AUTHORIZATION="Bearer owner-token")
    return client


@pytest.fixture
def anon(ledger_path, monkeypatch):
    """A client with no credentials at all."""
    from rest_framework.test import APIClient

    import api.authentication as auth

    def fake_verify(token: str, audience: str) -> dict:
        raise ValueError("token is not valid")

    monkeypatch.setattr(auth, "verify_google_id_token", fake_verify)
    return APIClient()


def downloaded(response) -> bytes:
    """The body of [response], whether or not it streams.

    Phase 2 Stage 49. `GET /account/export/{token}/` became a
    `StreamingHttpResponse` when the artefact became framed — the
    document is opened a frame at a time, so the view never holds it —
    and Django's streaming response has no `content` attribute at all:
    reading it raises `AttributeError`, which is the right design and a
    trap for a test that was written against the other kind.

    So tests ask for the bytes a client receives, and stop caring which
    class carried them.
    """
    if hasattr(response, "streaming_content"):
        return b"".join(response.streaming_content)
    return response.content


@pytest.fixture
def settings_override():
    """`override_settings`, as a fixture.

    So a test can change one setting for the length of a `with` block
    without importing Django at module scope, which would run before
    `pytest_configure` has set it up.
    """
    from django.test import override_settings

    return override_settings


@pytest.fixture(autouse=True)
def _english_by_default(monkeypatch):
    """Every test starts in English unless it asks for otherwise.

    The CLI reads `$LIFEPILOT_LANGUAGE` and then the machine's own
    locale, which means a suite full of English assertions would fail on
    a Tanzanian laptop and pass here — the worst kind of test. Pinning
    it makes the default explicit and leaves the Kiswahili tests to say
    `-L sw` for themselves.
    """
    monkeypatch.setenv("LIFEPILOT_LANGUAGE", "en")


@pytest.fixture(autouse=True)
def _fresh_throttles():
    """Each test starts with the rate limiter's memory empty.

    DRF keeps throttle history in Django's cache, which lives for the
    whole process. Without this, the fortieth request of a session is
    refused no matter which test made it, and the suite fails by
    position rather than by behaviour. The limit itself stays real —
    `test_api_voice.py` spends it deliberately in one test.
    """
    from django.core.cache import cache

    cache.clear()
    yield
    cache.clear()


# --- the clock -------------------------------------------------------------


#: The day every test runs on, unless it says otherwise.
#:
#: Chosen to sit inside the month the fixtures use (November 2026) and
#: late enough in it that "so far this month" has something in it.
REFERENCE_TODAY = Date(2026, 11, 29)


class _Frozen(Date):
    """A date whose `today()` does not move."""

    @classmethod
    def today(cls) -> Date:
        return REFERENCE_TODAY


@pytest.fixture(autouse=True)
def _a_fixed_today(monkeypatch):
    """Pin `Date.today()` everywhere, for every test.

    Nine places fall back to the real clock when no date is passed —
    `periods.window`, the reports defaults, `render`, three in
    `services`, the CLI. Any test that does not pass a date inherits
    whatever day the suite happens to run on, and the failure that
    produces is the nastiest kind there is: green yesterday, red today,
    with no change to the code.

    That is not hypothetical. Two tests went red on 2026-12-02 having
    passed the day before, because an unanchored request for "this
    month" stopped landing in the month the fixtures fill. The fix
    there was to anchor those requests, which is right but only covers
    the tests somebody remembered. This covers the rest, including
    every test not yet written.

    A test that wants a different day still passes one — this only
    decides what "no date given" means, and makes that answer the same
    on every machine on every day.
    """
    for module in (
        "lifepilot.periods",
        "lifepilot.reports",
        "lifepilot.render",
        "lifepilot.services",
        "lifepilot.cli",
    ):
        monkeypatch.setattr(
            importlib.import_module(module), "Date", _Frozen, raising=True
        )


#: Third-party and framework apps, which our own gates must skip.
#:
#: The inverse of a hard-coded list of our own, and that inversion is the
#: point — see `our_apps` below.
NOT_OURS = frozenset({"contenttypes", "auth", "rest_framework"})


def our_apps() -> tuple[str, ...]:
    """Every app in this project that could hold a table of somebody's data.

    Derived from Django's registry rather than written down, because five
    gates in four files need this list and **every one of them had its own
    copy**. Each copy read `("accounts", "audit", "jobs", "wallet", "notes",
    "meetings")`, which was right the day it was written and silently
    excluded the next app from the gate's coverage: a model in a new app
    would be unmanaged, unpurged, unrotated and unticketed with four green
    tests over it.

    Phase 1 of the shared speech engine is where that cost something. Adding
    `speech` meant adding it in five places, and a reader of any one of them
    had no way to know the other four existed.

    So the question is inverted. Anything Django or a third party installed
    is skipped by name, and **everything else is ours** — which means the
    gate covers an app the day somebody adds it rather than the day somebody
    remembers to add it here. `api` is in the answer and holds no models,
    which costs nothing: a walk over its tables finds none.
    """
    from django.apps import apps

    return tuple(
        config.label
        for config in apps.get_app_configs()
        if config.label not in NOT_OURS and not config.name.startswith("django.")
    )

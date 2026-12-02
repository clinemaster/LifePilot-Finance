import importlib
import os
import sys
from datetime import date as Date
from pathlib import Path

import pytest

from lifepilot import db

BACKEND = Path(__file__).resolve().parent.parent / "backend"


@pytest.fixture
def conn():
    """An in-memory database with the schema applied."""
    connection = db.connect(":memory:")
    yield connection
    connection.close()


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


def pytest_configure(config):
    """Configure Django before collection, not before the first test.

    A test module that imports `rest_framework.test` at the top — which is
    the natural place to import it — reads DRF's settings while the module
    is being imported, and that happens during collection. A session
    fixture would be too late.
    """
    _configure_django()


@pytest.fixture
def ledger_path(tmp_path):
    """A private database file for one test, wired into the settings."""
    from django.test import override_settings

    path = tmp_path / "finance.db"
    with override_settings(LIFEPILOT_DB=str(path)):
        yield path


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

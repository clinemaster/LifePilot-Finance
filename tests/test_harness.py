"""The test harness's own moving part: sweeping abandoned schemas.

Each PostgreSQL test gets a throwaway schema, dropped in a `finally`. A
**killed** process never runs that — `Ctrl-C` on a 36-minute run, a cancelled
CI job — so the schemas stay. Harmless on a throwaway server; on a database
shared between CI jobs they accumulate indefinitely.

The sweep is the fix, and it is the kind of fix that can do more damage than
the problem: a sweep that drops a schema belonging to a session that is still
running loses somebody's test run. So the decision of *what is stale* is a
pure function, and most of what follows is about the cases where it must say
no.
"""

from __future__ import annotations

import time

import pytest

import conftest


# --- naming ---------------------------------------------------------------


def test_a_schema_name_carries_the_time_it_was_made():
    """Postgres records no creation time for a schema, so it goes in the name."""
    made_at = 1_765_000_000
    name = conftest.schema_name(now=made_at)

    assert name.startswith(f"{conftest.SCHEMA_PREFIX}{made_at}_")
    # Still short enough for Postgres's 63-character identifier limit.
    assert len(name) < 63


def test_two_names_made_in_the_same_second_differ():
    at = 1_765_000_000
    names = {conftest.schema_name(now=at) for _ in range(200)}

    assert len(names) == 200


# --- what counts as stale -------------------------------------------------


def test_an_old_schema_is_stale():
    now = 1_765_000_000
    old = conftest.schema_name(now=now - conftest.STALE_AFTER_SECONDS - 1)

    assert conftest.is_stale(old, now=now) is True


def test_a_schema_from_a_running_session_is_not_stale():
    """The property that makes sweeping safe at all.

    A live session's schemas are minutes old. Dropping one loses a test run
    that was in progress, which is worse than leaving a dead schema behind.
    """
    now = 1_765_000_000
    for age in (0, 1, 60, 600, conftest.STALE_AFTER_SECONDS - 1):
        fresh = conftest.schema_name(now=now - age)
        assert conftest.is_stale(fresh, now=now) is False, age


def test_the_window_is_longer_than_the_longest_run():
    """A schema made in the first minute of the full suite is live in its last.

    The full PostgreSQL suite takes over half an hour, so a few minutes
    would sweep schemas out from under a running session.
    """
    assert conftest.STALE_AFTER_SECONDS >= 2 * 60 * 60


@pytest.mark.parametrize(
    "name",
    [
        # Left by a version of this harness that did not stamp names.
        "t_f81517e4604e47a1",
        "t_",
        "t_notanumber_abc",
        "t__abc",
    ],
)
def test_a_name_without_a_readable_timestamp_is_never_stale(name):
    """The uncertain case is left alone, deliberately.

    The sweep cannot tell an unstamped schema left behind last week from one
    a session is using right now. Leaving a dead schema costs a little disk;
    dropping a live one loses a test run.
    """
    assert conftest.is_stale(name, now=time.time()) is False


@pytest.mark.parametrize(
    "name",
    ["public", "information_schema", "pg_catalog", "accounts", "audit", "temp_1765000000_abc"],
)
def test_nothing_outside_the_prefix_is_ever_touched(name):
    assert conftest.is_stale(name, now=time.time()) is False


def test_the_prefix_is_what_the_schemas_actually_use():
    """Guards the two above against a prefix that has drifted."""
    assert conftest.schema_name().startswith(conftest.SCHEMA_PREFIX)


# --- the sweep itself -----------------------------------------------------


def test_the_sweep_removes_an_abandoned_schema_and_leaves_a_live_one(postgres_conn):
    """Against a real server, because the SQL is the part worth proving."""
    import psycopg

    url = conftest.postgres_test_url()
    now = time.time()
    abandoned = conftest.schema_name(now=now - conftest.STALE_AFTER_SECONDS - 60)
    live = conftest.schema_name(now=now)
    unstamped = "t_f81517e4604e47a1"

    admin = psycopg.connect(url, autocommit=True)
    try:
        for name in (abandoned, live, unstamped):
            admin.execute(f'CREATE SCHEMA "{name}"')
        # Something in it, so the CASCADE is exercised rather than assumed.
        admin.execute(f'CREATE TABLE "{abandoned}".leftover (id int)')

        dropped = conftest.sweep_stale_schemas(url)

        assert abandoned in dropped
        assert live not in dropped
        assert unstamped not in dropped

        remaining = {
            row[0]
            for row in admin.execute(
                """SELECT schema_name FROM information_schema.schemata
                    WHERE schema_name LIKE %s""",
                (f"{conftest.SCHEMA_PREFIX}%",),
            ).fetchall()
        }
        assert abandoned not in remaining
        assert live in remaining
        assert unstamped in remaining
    finally:
        for name in (live, unstamped):
            admin.execute(f'DROP SCHEMA IF EXISTS "{name}" CASCADE')
        admin.close()


def test_the_sweep_survives_a_server_that_is_not_there():
    """Cleaning up is not what anybody ran the tests for.

    A developer without rights to drop a schema, or a server that has gone
    away, gets a session that runs anyway.
    """
    assert conftest.sweep_stale_schemas(
        "postgresql://nobody@127.0.0.1:1/nothing"
    ) == []


def test_sweeping_a_clean_server_finds_nothing(postgres_conn):
    url = conftest.postgres_test_url()

    # The only schemas present belong to this running session, so they are
    # all live by definition.
    assert conftest.sweep_stale_schemas(url) == []


def test_one_test_module_can_import_another():
    """The property `pythonpath` gained a third entry for.

    `tests/test_meetings.py` delegates to `tests/test_minutes.py` so that
    the rule *no rule module imports Django* is asserted in one place
    rather than two. That import needs the repository root on
    `sys.path` — which `python -m pytest` supplies as the working
    directory and the `pytest` console script does not.

    So for sixteen stages the suite passed one way and failed the other,
    and the way it failed is the way CI runs it. This is the assertion
    that fails in **both** invocations if the configuration regresses,
    rather than only on a runner nobody was watching.
    """
    import importlib

    assert importlib.import_module("tests.test_minutes") is not None


def test_the_root_is_on_the_path_by_configuration_not_by_invocation():
    """The cause, where the test above holds only the effect.

    Removing `.` from `pythonpath` fails the test above under the
    `pytest` console script and **passes** under `python -m pytest`,
    because the module form puts the working directory on `sys.path`
    anyway. That asymmetry is the whole defect: it is why sixteen stages
    went by with a suite that was green one way and red the other.

    So this one reads the configuration rather than the effect, and fails
    in either invocation. Measured, by breaking it both ways.
    """
    import tomllib
    import pathlib

    root = pathlib.Path(__file__).resolve().parent.parent
    config = tomllib.loads(
        (root / "pyproject.toml").read_text(encoding="utf-8")
    )
    paths = config["tool"]["pytest"]["ini_options"]["pythonpath"]

    assert "." in paths, (
        "`pythonpath` must name the repository root, so that `tests` is a "
        "package however pytest was invoked — `pytest` and "
        f"`python -m pytest` do not agree otherwise. Found: {paths}"
    )

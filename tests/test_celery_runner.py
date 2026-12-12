"""The `celery` job runner, against a fake broker.

Added in the Phase 2 close-out. Decision D15 chose Celery with Redis
*decided now, installed at Phase 4*; D70 made the executor a seam so that
Phase 4 could arrive without it. This is the member that was absent for
fifty-three stages.

## What a fake proves, and what it cannot

No broker is running in this suite. What is held here is the **runner's**
behaviour: that it refuses loudly rather than silently when the broker is
unset or the dependency is missing, that a job is not lost when it does,
that the id reaches the task, and that `queue.execute` is all the task
does.

What it cannot hold is that a real worker, against a real Redis, picks
the message up. That needs one deployment and is on the unverified list
in `docs/RELEASE_1_PHASE_2_CLOSE_OUT.md`.
"""

from __future__ import annotations

from datetime import timedelta

import pytest


@pytest.fixture
def owner(ledger_path):
    from django.contrib.auth import get_user_model

    return get_user_model().objects.create_user(email="amina.hassan@gmail.com")


class FakeTask:
    """Celery's `Task`, as far as this runner uses one."""

    def __init__(self) -> None:
        self.sent: list[int] = []

    def delay(self, job_id):
        self.sent.append(job_id)
        return object()


class FakeCelery:
    def __init__(self) -> None:
        self.task = FakeTask()
        self.tasks = {"lifepilot.run_job": self.task}


@pytest.fixture
def broker(monkeypatch, settings_override):
    """A configured `celery` runner over a fake app. Returns the fake."""
    from lifepilot_api import celery_app

    fake = FakeCelery()
    monkeypatch.setattr(celery_app, "app", fake, raising=False)

    with settings_override(
        LIFEPILOT_JOB_RUNNER="celery",
        LIFEPILOT_CELERY_BROKER="redis://localhost:6379/0",
    ):
        yield fake


# --- the seam ------------------------------------------------------------


def test_the_factory_builds_it_when_configured(broker):
    from jobs import runner

    assert isinstance(runner.runner(), runner.CeleryRunner)


def test_an_unconfigured_broker_refuses_rather_than_guessing_localhost(
    settings_override, monkeypatch
):
    """A guessed broker makes a misconfigured server look healthy while
    every job waits in a queue nobody drains."""
    from jobs import runner
    from lifepilot_api import celery_app

    monkeypatch.setattr(celery_app, "app", None, raising=False)

    with settings_override(
        LIFEPILOT_JOB_RUNNER="celery", LIFEPILOT_CELERY_BROKER=""
    ):
        with pytest.raises(runner.RunnerUnavailable):
            runner.CeleryRunner().submit(1)


def test_there_is_no_app_without_a_broker(settings_override):
    from lifepilot_api import celery_app

    with settings_override(LIFEPILOT_CELERY_BROKER=""):
        assert celery_app.build() is None


def test_a_refusal_does_not_lose_the_job(owner, settings_override, monkeypatch):
    """`queue.submit` swallows a runner failure on purpose.

    The row is already stored and `queued`, so a worker started later
    finds it — and a caller that has been told the work was accepted is
    not then handed a configuration error.
    """
    from jobs import queue
    from lifepilot_api import celery_app
    from jobs.models import Kind, State

    monkeypatch.setattr(celery_app, "app", None, raising=False)

    with settings_override(
        LIFEPILOT_JOB_RUNNER="celery", LIFEPILOT_CELERY_BROKER=""
    ):
        job = queue.enqueue(owner=owner, kind=Kind.OCR, target_id=1)

    job.refresh_from_db()
    assert job.state == State.QUEUED
    assert job.failure_code == ""


# --- what reaches the broker --------------------------------------------


def test_the_id_reaches_the_task_and_nothing_else_does(broker, owner):
    """One integer. Everything else about a job is `queue.py`'s.

    A task that carried the kind, the owner or the target would be a
    second copy of the contract, and a second place to get it wrong.
    """
    from jobs import queue
    from jobs.models import Kind

    with pytest.MonkeyPatch.context() as patched:
        patched.setattr(
            "django.db.transaction.on_commit", lambda callback: callback()
        )
        job = queue.enqueue(owner=owner, kind=Kind.OCR, target_id=4)

    assert broker.task.sent == [job.pk]


def test_nothing_is_sent_until_the_transaction_commits(broker, owner):
    """`on_commit`, not a bare `delay`.

    A worker that takes the message before the row is visible finds
    nothing and does nothing, and the job then waits for a timer.
    `ATOMIC_REQUESTS` is off, so this is a no-op today and correct the day
    somebody wraps a view in `atomic` — which is the point of writing it
    now rather than after the incident.
    """
    from django.db import transaction

    from jobs import runner

    held = []
    with pytest.MonkeyPatch.context() as patched:
        patched.setattr(
            "django.db.transaction.on_commit", lambda callback: held.append(callback)
        )
        runner.CeleryRunner().submit(77)

    assert broker.task.sent == [], "the message went before the commit"
    assert len(held) == 1

    held[0]()
    assert broker.task.sent == [77]


def test_the_task_is_one_line_and_that_line_is_queue_execute():
    """Which is why none of the queue's properties had to change.

    `claim` is a conditional UPDATE, so a redelivered message is a no-op
    on the second worker. `beating` keeps a long transcription from being
    reclaimed. `end_unending` stops one that is alive and getting
    nowhere. None of that is Celery's business.
    """
    from jobs import queue
    from lifepilot_api import celery_app

    seen = []
    with pytest.MonkeyPatch.context() as patched:
        patched.setattr(queue, "execute", seen.append)
        celery_app.run_job("12")

    assert seen == [12], "the task did something other than run the job"


def test_the_queue_is_named_so_two_deployments_do_not_share_work(
    settings_override,
):
    from lifepilot_api import celery_app

    with settings_override(LIFEPILOT_CELERY_QUEUE="lifepilot-staging"):
        assert celery_app.queue_name() == "lifepilot-staging"

    with settings_override(LIFEPILOT_CELERY_QUEUE=""):
        assert celery_app.queue_name() == "lifepilot"


def test_every_runner_implements_the_whole_protocol():
    """A gate, the same one the storage providers have.

    `Protocol` is not enforced at runtime for a class that does not
    inherit it, and none of these do.
    """
    from jobs import runner

    expected = {
        name for name in vars(runner.JobRunner) if not name.startswith("_")
    }
    assert expected, "the Protocol has no methods, which cannot be right"

    for built in runner.PROVIDERS.values():
        missing = sorted(
            name
            for name in expected
            if not callable(getattr(built, name, None))
        )
        assert missing == [], f"{built.__name__} is missing {missing}"

"""Where a job actually runs.

## Why this is a seam and not Celery

Decision D15 chose Celery with Redis, *decided now, installed at Phase 4*.
Phase 4 arrived and the hosting question it assumed — Q4 — is still open:
there is no Redis anywhere, and the only deployment so far is a home server.

Decision D70 settles it the way this project settles everything replaceable:
a Protocol, named classes, a `PROVIDERS` map, and a `runner()` factory that
fails loudly on a name it does not know — the same shape as
`api.extraction`, `api.assistant` and `lifepilot_api.storage`. Which runner is
in use is `LIFEPILOT_JOB_RUNNER`, and nothing above this module knows.

| Runner | What it is | For |
|---|---|---|
| `inline` | Runs the job inside the request that asked for it | **Tests.** Deterministic, nothing to start, no sleep-and-poll |
| `thread` | A background thread, plus `manage.py run_jobs` | **Development and the home server.** No broker, no new service, works on SQLite and PostgreSQL |
| `celery` | Celery over Redis or AMQP | **Production.** Added in the Phase 2 close-out |

`celery` was **absent rather than stubbed** for fifty-three stages, for the
reason `s3` was absent from the storage map: a name this server accepted and
then failed on would break somebody's work, while an unknown name fails at
the first call instead. It is present now because it works — and it still
refuses, loudly and with a code, when the dependency is not installed or
`LIFEPILOT_CELERY_BROKER` is not set. A guessed `localhost` broker would make
a misconfigured production server look like it was working while every job
sat in a queue nobody drains.

Q4 decides which broker you point it at. It does not decide how this works,
which is why the code could be written before the answer.

## What the seam is worth

The thing that must be right from the first job is the *contract* in
`queue.py` — idempotent, owner-scoped, bounded attempts, failing into a code
the client can read in its own language. The executor is a detail that can be
swapped in an afternoon. A job that is not idempotent cannot be.

And `pip install -e .` must still install nothing, which a hard Celery
dependency in the default path would break.

## The honest limits of `thread`

A thread dies with its process, so a job in flight when the server restarts
is left in `running` with nothing running it. That is what
`queue.reclaim_stale` is for, and why `run_jobs` is worth running even when
the `thread` runner is handling submissions: the thread is the fast path, and
the command is the one that notices what the fast path dropped.
"""

from __future__ import annotations

import logging
import threading
from typing import Protocol

from django.conf import settings

log = logging.getLogger(__name__)


class RunnerUnavailable(Exception):
    """The configured runner is not one this server has."""

    def __init__(self, code: str = "jobs.runner.unconfigured", /, **params: object) -> None:
        from lifepilot import refusals

        self.code = code
        self.params = params
        self.message = refusals.written(code, refusals.ENGLISH, **params)
        super().__init__(self.message)


def _execute(job_id: int):
    """`queue.execute`, imported late.

    `queue` imports this module to ask which runner to submit to, so a
    module-level import here would be circular. The indirection is one
    function call and it keeps the two halves — *what the contract is* and
    *where it runs* — separable, which is the point of the seam.
    """
    from . import queue

    return queue.execute(job_id)


class JobRunner(Protocol):
    """Anything that can arrange for a job to be run."""

    name: str

    def submit(self, job_id: int) -> object | None:
        """Arrange for [job_id] to run.

        Returns something to wait on where the runner has one — a thread, a
        future — and None where the work is already finished by the time it
        returns. A caller normally ignores it; a test uses it to wait
        without sleeping, which is the difference between a suite that is
        deterministic and one that is usually fine.
        """


class InlineRunner:
    """Runs the job before `submit` returns.

    The test runner, and the reason the suite has no sleeps in it. Also the
    honest choice for a management command that wants the work done before
    it prints its result.
    """

    name = "inline"

    def submit(self, job_id: int) -> None:
        _execute(job_id)
        return None


class ThreadRunner:
    """Runs the job on a daemon thread.

    No broker, no second service, and it works on both database engines.
    What it cannot do is survive the process, which `queue.reclaim_stale`
    and `manage.py run_jobs` exist to cover.
    """

    name = "thread"

    def submit(self, job_id: int) -> threading.Thread:
        thread = threading.Thread(
            target=self._run,
            args=(job_id,),
            name=f"lifepilot-job-{job_id}",
            daemon=True,
        )
        thread.start()
        return thread

    @staticmethod
    def _run(job_id: int) -> None:
        from django.db import connections

        try:
            _execute(job_id)
        except Exception:
            # `queue.execute` records a failure on the job itself, so
            # reaching here means something went wrong around it rather
            # than inside it. Logged and swallowed: a thread that raises
            # takes nothing useful with it.
            log.exception("A job thread failed outside the job")
        finally:
            # A thread that opened a connection has to close it. Django
            # keeps one per thread, and a daemon thread that exits holding
            # one leaks it for the life of the process.
            connections.close_all()


class CeleryRunner:
    """Hands the job id to a broker, for a worker somewhere else to take.

    Added in the Phase 2 close-out. The only runner that survives the
    process, which is the whole reason it exists: `thread` is the fast
    path and dies with the server, and `manage.py run_jobs` is what
    notices afterwards.

    ## It submits after the transaction commits

    `transaction.on_commit` rather than a bare `delay`, and the reason is
    a race the other two runners mostly get away with: a worker that picks
    the message up before the row is visible finds nothing and does
    nothing, and the job then sits at `queued` until a timer notices.
    `ATOMIC_REQUESTS` is off today, so every write is already committed
    when this is called and the callback runs immediately — which makes
    this a no-op now and correct the day somebody wraps a view in
    `atomic`.

    ## What it does not do

    It holds no retry policy, no result backend and no idea what a job
    *is*. `queue.py` owns all of that, and `celery_app.run_job` is one
    line for the same reason.
    """

    name = "celery"

    def submit(self, job_id: int) -> object:
        from django.db import transaction

        from lifepilot_api import celery_app

        if celery_app.app is None:
            # Either the dependency is missing or the broker is not
            # configured, and the difference does not change what the
            # caller can do. `queue.submit` logs this and leaves the row
            # at `queued`, so the work is not lost — a worker started
            # later finds it.
            raise RunnerUnavailable()

        task = celery_app.app.tasks["lifepilot.run_job"]
        transaction.on_commit(lambda: task.delay(int(job_id)))
        return task


#: Every runner this server knows how to use.
PROVIDERS: dict[str, type] = {
    InlineRunner.name: InlineRunner,
    ThreadRunner.name: ThreadRunner,
    CeleryRunner.name: CeleryRunner,
}


def runner() -> JobRunner:
    """The configured runner.

    An unknown name is a configuration mistake and fails here rather than
    falling back: a server quietly running somebody's work somewhere other
    than where it was told to is worse than one that says it cannot.
    """
    configured = getattr(settings, "LIFEPILOT_JOB_RUNNER", InlineRunner.name)
    built = PROVIDERS.get(configured)
    if built is None:
        raise RunnerUnavailable()
    return built()

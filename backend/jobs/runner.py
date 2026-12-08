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
| `celery` | Celery over Redis | **Production, once Q4 is answered.** Absent from the map until then |

`celery` is **absent rather than stubbed**, for the reason `s3` is absent from
the storage map: a name this server accepted and then failed on would break
somebody's upload, while an unknown name fails at the first call instead.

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


#: Every runner this server knows how to use.
PROVIDERS: dict[str, type] = {
    InlineRunner.name: InlineRunner,
    ThreadRunner.name: ThreadRunner,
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

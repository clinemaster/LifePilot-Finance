"""The Celery application, and the one task there is.

Added in the Phase 2 close-out. Decision D15 chose Celery with Redis
*decided now, installed at Phase 4*; D70 made the executor a seam so that
Phase 4 could arrive without it. This is the member that was absent.

## Why there is exactly one task

Because `jobs/queue.py` already decides everything that matters — which
job is next, whether it may run, how many attempts it has had, what its
failure means in the reader's language — and a second place that knew any
of that would be a second copy of the contract. So the task is a line:
take an id, call `queue.execute`.

Every property the queue holds therefore holds here unchanged. `claim` is
a conditional UPDATE, so two workers given the same id is a no-op on the
second. `beating` reports that the handler is alive, so a long
transcription is not reclaimed. `end_unending` stops one that is alive and
getting nowhere. None of that is Celery's business and none of it had to
change.

## Configuration

`LIFEPILOT_CELERY_BROKER` — a Redis or AMQP URL. There is **no default**,
for the reason `LIFEPILOT_SECRET_KEY` has none: a broker URL guessed as
`localhost` would make a misconfigured production server look like it was
working while every job sat in a queue nobody drains.

`LIFEPILOT_CELERY_QUEUE` names the queue, so two deployments against one
broker do not drink each other's work.

Run a worker with:

    celery -A lifepilot_api.celery_app worker --loglevel=info

and keep `manage.py run_jobs --reclaim-only` on a timer anyway. A broker
redelivers a message its worker never acknowledged; it cannot know about a
job whose worker was killed between claiming and finishing, which is the
row `reclaim_stale` finds.
"""

from __future__ import annotations

import logging

from django.conf import settings

log = logging.getLogger(__name__)


def broker() -> str:
    """The configured broker URL, or empty."""
    return (getattr(settings, "LIFEPILOT_CELERY_BROKER", "") or "").strip()


def queue_name() -> str:
    return (
        getattr(settings, "LIFEPILOT_CELERY_QUEUE", "") or "lifepilot"
    ).strip()


def build():
    """The Celery app, or None if this server cannot have one.

    Returns None rather than raising, because the only caller is the
    runner — which has a refusal of its own to raise, worded for the
    client — and because `celery -A` importing this module must not
    explode on a machine where the broker is simply not set yet.
    """
    if not broker():
        return None

    try:
        from celery import Celery
    except ModuleNotFoundError:
        return None

    built = Celery("lifepilot", broker=broker())
    built.conf.update(
        task_default_queue=queue_name(),
        # Acknowledge **after** the task returns, so a worker killed
        # mid-job leaves the message to be redelivered rather than
        # swallowing it. The job row is the real record either way, and
        # `claim` makes a redelivery safe.
        task_acks_late=True,
        # A job id is an integer and a result nobody reads is a second
        # store to operate. `GET /jobs/{id}/` is the status endpoint.
        task_ignore_result=True,
        worker_hijack_root_logger=False,
    )

    built.task(name="lifepilot.run_job", bind=False)(run_job)
    return built


def run_job(job_id: int) -> None:
    """Run one job. The whole task.

    Nothing is caught here: `queue.execute` records a handler's failure on
    the job itself, so an exception reaching this point is something that
    went wrong *around* the job, and a worker that logs and loses it is
    better than one that acknowledges a message for work it did not do.
    """
    from jobs import queue

    queue.execute(int(job_id))


#: Built at import, so `celery -A lifepilot_api.celery_app` finds it.
app = build()

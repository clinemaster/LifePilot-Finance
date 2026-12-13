"""Generation, as something the queue can run.

Release 2 Phase C. `services.generate_due` is the work; this is the half
that lets a **server** do it rather than only an app asking for it.

## Why both ways exist, and why that is the whole scheduling design

There is no scheduler in this project — no beat, no crontab, no timer,
and `LIFEPILOT_JOB_RUNNER=celery` still waits on Q4. So "reliable
background scheduling, including recovery after application downtime"
cannot be delivered by scheduling, and a design that assumed a scheduler
would ship broken.

It is delivered by **idempotent catch-up from a cursor** instead, with
four ways in and no scheduler needed for correctness:

- `POST /recurring/generate/` as the app opens — the real one;
- `manage.py generate_recurring` on a timer, if one is ever provisioned;
- this handler, so a long catch-up runs in the worker rather than inside
  somebody's request;
- and deliberately **not** on the read of a report, because a GET that
  writes is a trap.

This is the `/notifications/sync/` precedent exactly: the sync does the
work every time the app opens, which is enough for somebody who opens it,
and the command is for the person who has not.

Downtime recovery needs no new machinery. The cursor is in the database,
the walk is from the cursor to today, and every write is idempotent on
`recurrence.occurrence_key`. A process killed mid-walk re-walks the
unfinished part on the next trigger, and re-creating an occurrence it
already created is a no-op. There is nothing to reclaim.

The honest limit, stated rather than discovered later: **without a timer,
a user who does not open the app for two months has no generated
transactions for those two months**, and sees them appear when they do.
That is risk R97, and it is the consequence of Q4 being open.
"""

from __future__ import annotations

import logging

from django.utils import timezone

from jobs.models import Kind
from jobs.registry import JobFailed, register
from lifepilot import refusals

log = logging.getLogger(__name__)


@register(Kind.RECURRENCE)
def generate_for_an_account(job) -> None:
    """Write what one account's schedules owe, and say how much.

    The four obligations from `jobs/registry.py`:

    **Idempotent.** Every occurrence is written under
    `recurrence.occurrence_key`, which `create_transaction` stores in the
    fingerprint column, so a second run writes nothing. This is the one
    handler in the product whose idempotency is not a guard placed before
    the work — it is a property of the write itself, which is why running
    it twice is free rather than merely safe.

    **Owner-scoped.** `job.owner_id` is the account and
    `services.generate_due` takes the owner as a required argument
    (Rule 5), so every row it reads and writes is that account's. This
    handler does not read `target_id` at all: the work is "look at this
    account", not "look at this row".

    **Loud about failure, in a code.** A refusal from the engine means a
    stored schedule cannot produce a transaction, which is a statement
    about the data rather than a transient fault — so it becomes
    `JobFailed` and the job ends with its attempts unspent (Stage 18's
    rule). Running the same handler a minute later would change none of
    it, and a human retry after fixing the schedule is still allowed.

    **Quiet about content.** The log line counts rows and names the
    account. It does not name a schedule, a category or an amount.
    """
    from django.contrib.auth import get_user_model

    from api.ledger import ledger

    from lifepilot import services

    owner = get_user_model().objects.filter(pk=job.owner_id).first()
    if owner is None:
        # The account was deleted between queueing and running. Not a
        # failure: the work is moot and nothing is wrong.
        return

    # The server's own day, because a handler has no request to take an
    # anchor date from. `periods.py` states the rule: the caller decides
    # what "today" is, the app sends the day it is showing, and only a
    # server-triggered run falls back to the deployment's timezone --
    # `LIFEPILOT_TIMEZONE`, documented in BACKEND_SETUP.md.
    today = timezone.localdate()

    try:
        with ledger() as conn:
            produced = services.generate_due(conn, today=today, owner_id=owner.pk)
    except refusals.Refused as refused:
        raise JobFailed(refused.code, **refused.params) from refused

    log.info(
        "recurrence wrote %d transaction(s) across %d schedule(s) for "
        "account %s%s",
        produced.count,
        len(produced.results),
        job.owner_id,
        ", more owed" if produced.more else "",
    )

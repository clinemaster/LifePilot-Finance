"""The sweep, as something the queue can run.

Phase 2 Stage 8. `sweeps.run` is the work; this is the half that lets a
*server* do it rather than only an app asking for it.

## Why both ways exist

`POST /notifications/sync/` already sweeps: the app opens, asks, and gets
back whatever has newly become true. For a home server with one account
that is enough, and it is why the pipeline was built pull-only —
*"a cron job that fires at 3am to tell someone about their shopping is
worse than one that does not"*.

A document expiring is the first notice in this product that is **not**
about something the user just did. Somebody who does not open the app for
three weeks is exactly the person whose licence quietly expires, so the
server needs to be able to notice without being asked. That is this file,
and it changes nothing for anybody who does not run it: the notice keys
mean a sweep that has already happened costs nothing to repeat.

## It registers against `Kind.SWEEP`

Which already existed, named in Stage 1 as *"scheduled housekeeping:
orphaned uploads, expiries, purges"*. Adding a `Kind` would have needed a
Django migration to widen the choices, and the kind that was named for
this is the kind to use.

The handler is registered by `JobsConfig.ready`, which is not where the
OCR handler is registered — that one is `wallet.apps`, because OCR is the
wallet's work. A sweep is nobody's feature: it is the housekeeping the
queue was given a `Kind` for, and `jobs/apps.py` said from the start that
a handler would be *"imported here so that a worker process has the
registry populated without having to know which features exist"*.

Which this module makes true by importing no feature at module scope.
`sweeps` and the user model are imported inside the function, so loading
this costs `jobs.models` and nothing else, and an app registry that is
still filling itself out cannot be caught half-built.
"""

from __future__ import annotations

import logging

from jobs.models import Kind
from jobs.registry import register

log = logging.getLogger(__name__)


@register(Kind.SWEEP)
def sweep_an_account(job) -> None:
    """Look for what has become true for one account, and say it once.

    The four obligations from `jobs/registry.py`:

    **Idempotent.** Every notice carries a key naming the situation, and
    the unique index on it drops the second write. A note's reminder is
    additionally marked `reminded_at` by a conditional `UPDATE`, so two
    sweeps at once produce one notice between them. Running this twice is
    free, which is what lets a nightly job and an app's sync both do it.

    **Owner-scoped.** `job.owner_id` is the account and `sweeps.run` takes
    the owner, so every row it reads is reached through `owned_by`. A job
    carrying somebody else's `target_id` would find nothing — and this
    handler does not read `target_id` at all, because the work is "look at
    this account", not "look at this row".

    **Loud about failure, in a code.** Nothing here can fail in a way
    worth wording: a sweep that finds nothing is the ordinary case. A
    database error propagates, the queue marks the job failed with its
    attempts, and `reclaim_stale` brings it back.

    **Quiet about content.** The log line counts notices. It does not name
    a document, a note or a title.
    """
    from django.contrib.auth import get_user_model

    from api.ledger import ledger

    from . import sweeps

    owner = get_user_model().objects.filter(pk=job.owner_id).first()
    if owner is None:
        # The account was deleted between queueing and running. Not a
        # failure: the work is moot and nothing is wrong.
        return

    with ledger() as conn:
        written = sweeps.run(conn, owner)

    log.info(
        "sweep wrote %d notice(s) for account %s", len(written), job.owner_id
    )

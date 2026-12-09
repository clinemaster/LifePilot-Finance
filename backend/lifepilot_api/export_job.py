"""The export, as something the queue can run.

Phase 2 Stage 13. `export.build` is the work; this is the half that makes
it a job rather than a request that holds a connection open while it reads
somebody's whole account.

## Why it has to be a job

The directive: *design background processing so long-running OCR,
transcription and AI tasks do not block API requests*, and *provide
processing status and failure recovery*. An export reads every table the
account owns. For a few hundred rows that is fast and for ten thousand
transactions it is not, and the difference is invisible from the endpoint
that starts it.

So `POST /account/export/` queues and answers immediately, the client
watches `GET /jobs/{id}/` like it does for OCR and transcription, and
`GET /account/export/` hands back the signed link when there is one.

## `Kind.EXPORT` was named in Stage 1 and had no handler until now

It was the kind `tests/test_jobs.py` used as its example of *a kind with
no handler is refused* — the test whose subject moved from OCR to
TRANSCRIPTION to MINUTES to EXPORT as each stage built one. There is no
kind left to name, so that test now registers a throwaway kind of its own,
which was the change its own docstring asked for.

## Registered by `jobs.apps`, not by `accounts.apps`

Which looks like the wrong choice for a minute: an export is surely the
account's work. But *which* `AppConfig` registers a handler says whose
work it is in the sense of *which feature owns the code*, and this code
owns no feature — it reads the ledger, the wallet, the notepad, the
recorder, the job table and the audit trail. That is the same shape as
`Kind.SWEEP`, and it is registered the same way, by the app that holds the
work belonging to nobody.

Like `sweep_job`, this imports no feature at module scope.
"""

from __future__ import annotations

import io
import logging

from jobs.models import Kind
from jobs.registry import register

log = logging.getLogger(__name__)


@register(Kind.EXPORT)
def export_an_account(job) -> None:
    """Write everything one account holds to the store, once.

    The four obligations from `jobs/registry.py`:

    **Idempotent.** The job's key is `export:<date>`, so a day's export is
    one job however many times it is asked for, and this handler replaces
    the day's artefact rather than adding to it: a second run of the same
    job — a worker restart, a retry — leaves one row and one object, not
    two. The bytes of the old one go first.

    **Owner-scoped.** Every read is through `objects.owned_by(owner)` or an
    engine function with `owner_id=`, and the key is generated from the
    owner's id by `storage.new_key`. `target_id` is not read: the work is
    *this account*, not a row in it.

    **Loud about failure, in a code.** A store that refuses raises
    `StorageRefused`, whose code the queue records in `failure_code` and
    the edge words in the reader's language. Anything else propagates and
    the job is retried.

    **Quiet about content.** The log line counts bytes. It does not name
    the account's email, the storage key, or anything inside the document
    — which here is close to everything the account has.
    """
    from django.contrib.auth import get_user_model
    from django.utils import timezone

    from accounts.models import AccountExport
    from api.ledger import ledger

    from . import export, storage

    owner = get_user_model().objects.filter(pk=job.owner_id).first()
    if owner is None:
        # Deleted between queueing and running. The work is moot, and an
        # export of an account that no longer exists is the one thing this
        # must not produce.
        return

    with ledger() as conn:
        document = export.build(
            owner,
            conn=conn,
            now=timezone.now(),
            language=owner.preferred_language or "en",
        )

    body = export.rendered(document)

    # The previous artefact for this account goes before the new one
    # arrives: two copies of everything somebody owns is one more than the
    # point of a short retention window allows.
    store = storage.provider()
    for stale in AccountExport.objects.owned_by(owner):
        try:
            store.delete(stale.storage_key, owner_id=owner.pk)
        except Exception:
            log.exception("A previous export could not be removed")
        stale.delete()

    key = storage.new_key(owner.pk)
    stored = store.put(
        key,
        io.BytesIO(body),
        owner_id=owner.pk,
        content_type="application/json",
    )

    AccountExport.objects.create_for(
        owner,
        storage_key=stored.key,
        byte_size=stored.byte_size,
        checksum_sha256=stored.checksum_sha256,
    )

    job.cost_units = len(body)
    job.save(update_fields=["cost_units"])

    log.info("export wrote %d byte(s) for account %s", len(body), job.owner_id)

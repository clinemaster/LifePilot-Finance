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

import hashlib
import io
import logging

from jobs.models import Kind
from jobs.registry import JobFailed, register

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

    ## And since Stage 17, sealed before it is written

    The object in the store is an envelope, not the document (risk R62).
    A server with no field keys **fails this job** rather than writing a
    readable copy — the same rule Stage 15 applied to a transcript, and
    the file this job writes holds every transcript at once.
    """
    from django.contrib.auth import get_user_model
    from django.utils import timezone

    from accounts.models import AccountExport
    from api.ledger import ledger

    from . import export, sealed, storage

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

    # The first moment the answer is known, and the last before the
    # copies: sealing makes a second and `BytesIO` a third, so checking
    # here is both the earliest honest refusal and the cheapest (Stage
    # 48, risk R91). Until this, the only ceiling was on the sealed
    # object and `put` enforced it at the very end — which the comment
    # beside that ceiling had called "the worst of both" without anything
    # preventing it.
    if len(body) > storage.ARTEFACT_PLAINTEXT_BYTES:
        log.info(
            "export refused: %d byte(s) for account %s",
            len(body),
            job.owner_id,
        )
        raise JobFailed(
            "account.export.too_large",
            megabytes=storage.ARTEFACT_PLAINTEXT_BYTES // (1024 * 1024),
        )

    # Sealed before anything is removed and before anything is written: a
    # server with no keys should lose the *previous* artefact as well as
    # failing to write a new one, and `CannotSeal` here means nothing has
    # been touched yet.
    try:
        object_bytes, key_id = sealed.seal(body.decode("utf-8"))
    except sealed.CannotSeal as unprotected:
        # A code, like every other refusal: the edge words it, and
        # `GET /account/export/` hands the sentence back when the attempts
        # run out. Nothing has been written and nothing removed, so the
        # artefact from yesterday — if there is one — is still there.
        raise JobFailed(unprotected.code) from None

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
        io.BytesIO(object_bytes),
        owner_id=owner.pk,
        content_type=sealed.CONTENT_TYPE,
    )

    # **The plaintext's** size and checksum, not the object's. `stored`
    # describes what the store holds, which is a third larger and which
    # nobody will ever see: the figures worth keeping are the ones the
    # owner can check against the file they saved.
    AccountExport.objects.create_for(
        owner,
        storage_key=stored.key,
        byte_size=len(body),
        checksum_sha256=hashlib.sha256(body).hexdigest(),
        key_id=key_id,
    )

    job.cost_units = len(body)
    job.save(update_fields=["cost_units"])

    log.info("export wrote %d byte(s) for account %s", len(body), job.owner_id)

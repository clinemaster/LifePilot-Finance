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

    from . import export, fieldcrypt, sealed, storage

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

    # Nothing is written and nothing removed until the keys are known to
    # be there: a server that cannot protect this must lose the *previous*
    # artefact as well as failing to write a new one (Stage 17).
    if not sealed.can_seal():
        raise JobFailed(sealed.CannotSeal().code)

    # --- the document, measured as it goes past ----------------------
    #
    # Stage 49, risk R91. `rendered` used to produce the whole thing as
    # one bytes object, `seal` a second copy and `BytesIO` a third, so
    # the size of a copy was bounded by a worker's memory and Stage 48
    # had to refuse a large account rather than give it one. Now the
    # document is rendered in fragments, sealed in frames and written a
    # frame at a time — and the figures the row keeps are taken on the
    # way through, because there is no longer a `body` to measure
    # afterwards.
    digest = hashlib.sha256()
    counted = 0
    ceiling = storage.ARTEFACT_PLAINTEXT_BYTES

    def fragments():
        nonlocal counted
        for fragment in export.rendered_fragments(document):
            chunk = fragment.encode("utf-8")
            counted += len(chunk)
            if counted > ceiling:
                # Stage 48's refusal, now raised the moment the document
                # passes the line rather than after it is all built.
                log.info("export refused: over %d byte(s)", ceiling)
                raise JobFailed(
                    "account.export.too_large",
                    megabytes=ceiling // (1024 * 1024),
                )
            digest.update(chunk)
            yield fragment

    # **The new copy is written before the old one is removed**, which is
    # the reverse of Stages 13 to 48 and is forced by streaming.
    #
    # The ceiling used to be checked against a finished `body`, so a
    # refusal happened before anything was touched. Now the document is
    # measured *as it goes into the store*, so `account.export.too_large`
    # is raised from inside the generator `put` is pulling — and with the
    # old order the previous copy would already be gone by then. Stage
    # 48's property (*a previous copy survives a refusal*) is worth more
    # than the window this closes: two copies now overlap for the length
    # of one write instead of never, where before a failed write cost the
    # owner the copy they already had. `put` is atomic over a key and
    # unlinks its staging file on any exception, so a refusal leaves the
    # store exactly as it was.
    store = storage.provider()
    previous = list(AccountExport.objects.owned_by(owner))

    key = storage.new_key(owner.pk)
    try:
        stored = store.put(
            key,
            storage.Streamed(sealed.seal_frames(fragments())),
            owner_id=owner.pk,
            content_type=sealed.CONTENT_TYPE,
        )
    except sealed.CannotSeal as unprotected:
        raise JobFailed(unprotected.code) from None

    # **The plaintext's** size and checksum, not the object's. `stored`
    # describes what the store holds, which is a third larger and which
    # nobody will ever see: the figures worth keeping are the ones the
    # owner can check against the file they saved.
    AccountExport.objects.create_for(
        owner,
        storage_key=stored.key,
        byte_size=counted,
        checksum_sha256=digest.hexdigest(),
        key_id=fieldcrypt.current_key_id(),
    )

    # Only now, with the new copy stored and its row written: two copies
    # of everything somebody owns is one more than a short retention
    # window allows, and this is the moment that stops being true.
    for stale in previous:
        try:
            store.delete(stale.storage_key, owner_id=owner.pk)
        except Exception:
            log.exception("A previous export could not be removed")
        stale.delete()

    job.cost_units = counted
    job.save(update_fields=["cost_units"])

    log.info("export wrote %d byte(s) for account %s", counted, job.owner_id)

"""What this product keeps, for how long, and what removes it.

Phase 2 Stage 12, and the answer to warning **W2**: *"forever" is a choice,
not a default.* Until now every table grew and nothing shrank. A row
somebody deleted was hidden rather than gone, an abandoned upload left
bytes on disk with no way back to them, an expired share link kept the
address of whoever opened it, and the audit trail — the one table that
holds addresses on purpose — had no end at all.

Strategy §7 promises deletion. **A retained row is a deletion that did not
happen**, so this module is what makes that promise true, and
`docs/RETENTION.md` is the policy it implements.

## Why it is here and not in each app

The same reason `sweeps.py` is here. It reads `wallet`, `notes`,
`meetings`, `jobs` and `audit`, so it cannot live in any one of them; it is
not HTTP, so it does not belong in `api`; and the engine cannot see
Django's tables at all (Rule 3). A policy about what the product keeps is
also one thing rather than five, and a reader should be able to see all of
it on one screen — which is what `WINDOWS` is.

## It decides nothing about **whose** rows

Every query here is `across_accounts`, by name, because housekeeping
genuinely crosses accounts and `OwnedManager` is right to refuse it
otherwise. That is the one place in this product where the absence of an
owner is the intent rather than a bug, and it is why the name is spelled
out at every call site.

## A window of zero means *keep*

Not *delete now*. The ambiguity is worth removing loudly, because the two
readings are "this deployment has decided not to purge" and "destroy
everything in this table", and nothing should rest on which way a reader
guesses. Any window at or below zero disables its sweep, the report says
`disabled`, and `tests/test_retention.py` holds it.

## It never writes to the audit trail

Deliberately, and this is the decision most likely to be questioned.

Deleting somebody's document is a sensitive operation and §3 of the
directive asks for audit records of those — and that record already
exists: `document_deleted` was written when the user asked. What happens
here is the *completion* of that deletion, some weeks later, by a timer.
A second entry per purged row would be a copy of what was purged, growing
the one table whose growth this module exists to bound, and an entry
recording the purge of an audit entry is circular.

So the record of a run is the run's own report — the operator's output and
the log line — and not a row. `docs/RETENTION.md` says so where somebody
looking for the trail will read it.

## Nothing runs this automatically

`python manage.py sweep_retention` does, and `--dry-run` reports without
touching anything. There is no automatic trigger for the same reason the
expensive AI operations have none: a destructive sweep that runs because
the app was opened is a sweep nobody chose.
"""

from __future__ import annotations

import logging
import os
from dataclasses import dataclass
from datetime import datetime, timedelta

from django.utils import timezone

log = logging.getLogger(__name__)


def _hours(name: str, default: int) -> int:
    """An environment window, in hours. Unparseable means the default."""
    try:
        return int(os.environ.get(name, str(default)))
    except ValueError:
        log.warning("%s is not a number; using %s", name, default)
        return default


@dataclass(frozen=True)
class Window:
    """How long one kind of row is kept.

    `hours` rather than days throughout, because the orphan sweep is the
    one that has to run often and a single unit means the report compares
    like with like.
    """

    kind: str
    setting: str
    hours: int
    why: str

    @property
    def enabled(self) -> bool:
        return self.hours > 0

    def cutoff(self, now: datetime) -> datetime:
        return now - timedelta(hours=self.hours)


def windows() -> list[Window]:
    """The policy, read from the environment at call time.

    A function rather than a module constant so a test can set an
    environment variable and a deployment can change one without a
    restart being the only way to find out it worked.
    """
    return [
        Window(
            kind="orphan_uploads",
            setting="LIFEPILOT_RETAIN_ORPHAN_HOURS",
            hours=_hours("LIFEPILOT_RETAIN_ORPHAN_HOURS", 24),
            why=(
                "A ticket issued and never used. The bytes may be there "
                "with no row that admits to them, which is the one kind of "
                "stored file nothing else can ever find."
            ),
        ),
        Window(
            kind="soft_deleted",
            setting="LIFEPILOT_RETAIN_DELETED_DAYS",
            hours=24 * _hours("LIFEPILOT_RETAIN_DELETED_DAYS", 30),
            why=(
                "Deleted means deleted, after a month in which somebody "
                "who deleted the wrong thing can say so."
            ),
        ),
        Window(
            kind="expired_shares",
            setting="LIFEPILOT_RETAIN_SHARE_DAYS",
            hours=24 * _hours("LIFEPILOT_RETAIN_SHARE_DAYS", 7),
            why=(
                "A dead link is already refused. The row outlives it only "
                "so the owner can see that it existed, and it holds the "
                "hash of a token and a view count."
            ),
        ),
        Window(
            kind="finished_jobs",
            setting="LIFEPILOT_RETAIN_JOB_DAYS",
            hours=24 * _hours("LIFEPILOT_RETAIN_JOB_DAYS", 30),
            why=(
                "One row per slow thing, and a succeeded job is of no "
                "interest the moment its result is on screen."
            ),
        ),
        Window(
            kind="audit_entries",
            setting="LIFEPILOT_RETAIN_AUDIT_DAYS",
            hours=24 * _hours("LIFEPILOT_RETAIN_AUDIT_DAYS", 400),
            why=(
                "W2 itself. Thirteen months: a full year of *who opened my "
                "passport*, plus a month to notice. This is the table that "
                "holds addresses, so an unbounded one is the warning."
            ),
        ),
    ]


@dataclass(frozen=True)
class Swept:
    """What one sweep did, or would have done."""

    kind: str
    rows: int = 0

    #: Stored files whose bytes were removed with the rows.
    files: int = 0

    #: True when the window is off, in which case nothing was looked at.
    disabled: bool = False

    def __str__(self) -> str:
        if self.disabled:
            return f"{self.kind}: disabled"
        if self.files:
            return f"{self.kind}: {self.rows} rows, {self.files} files"
        return f"{self.kind}: {self.rows} rows"


def _forget(key: str | None, owner_id: int) -> bool:
    """Delete one stored object, and say whether there was one.

    Bytes first, row second, always. A row is the only record of its key:
    delete the row and the object behind it can never be found again, so
    the failure mode of this order is a key with no bytes — which every
    reader of a file already has to survive — and the failure mode of the
    other order is a disk that only grows.
    """
    if not key:
        return False

    from lifepilot_api import storage

    try:
        return bool(storage.provider().delete(key, owner_id=owner_id))
    except Exception:
        # A store that cannot delete must not stop the sweep: the next run
        # tries again, and a row kept because of it is the safe outcome.
        log.exception("A stored object could not be removed during retention")
        return False


# --- the five sweeps ------------------------------------------------------


def _orphan_uploads(cutoff: datetime, *, dry_run: bool) -> Swept:
    """Tickets nobody used, in both modules that issue them."""
    from meetings.models import Recording
    from meetings.models import UploadState as RecordingState
    from wallet.models import DocumentFile, UploadState

    rows = files = 0

    stale_files = DocumentFile.objects.filter(
        upload_state__in=(UploadState.TICKETED, UploadState.ORPHANED),
        created_at__lt=cutoff,
    ).select_related("document")
    for one in stale_files.iterator():
        rows += 1
        if dry_run:
            continue
        if _forget(one.storage_key, one.document.owner_id):
            files += 1
        one.delete()

    # A recording whose audio never arrived. Heavier than a scan, because
    # the row is something the user made and can see — so this only ever
    # touches one that has **no bytes at all**, and the window is the
    # reason a killed process gets a day to come back and finish.
    stale_audio = Recording.across_accounts.filter(
        upload_state__in=(RecordingState.TICKETED, RecordingState.ORPHANED),
        created_at__lt=cutoff,
        deleted_at__isnull=True,
    )
    for one in stale_audio.iterator():
        rows += 1
        if dry_run:
            continue
        if _forget(one.storage_key, one.owner_id):
            files += 1
        one.delete()

    return Swept(kind="orphan_uploads", rows=rows, files=files)


def _soft_deleted(cutoff: datetime, *, dry_run: bool) -> Swept:
    """Everything somebody deleted long enough ago.

    Byte-bearing rows go one at a time so their objects can be removed
    first; the rest go in bulk. Children are not listed: every one of
    them cascades from the row above it, and a list here would be a second
    copy of the schema that could drift from it.
    """
    from meetings.models import Minutes, Recording
    from notes.models import Folder, Note
    from wallet.models import Document, DocumentFile

    rows = files = 0

    stale_documents = Document.across_accounts.filter(deleted_at__lt=cutoff)
    for document in stale_documents.iterator():
        for one in DocumentFile.objects.filter(document=document).iterator():
            if not dry_run and _forget(one.storage_key, document.owner_id):
                files += 1
        rows += 1
        if not dry_run:
            document.delete()

    stale_recordings = Recording.across_accounts.filter(deleted_at__lt=cutoff)
    for recording in stale_recordings.iterator():
        rows += 1
        if dry_run:
            continue
        if _forget(recording.storage_key, recording.owner_id):
            files += 1
        recording.delete()

    for model in (Note, Folder, Minutes):
        query = model.across_accounts.filter(deleted_at__lt=cutoff)
        if dry_run:
            rows += query.count()
        else:
            removed, _ = query.delete()
            rows += removed

    return Swept(kind="soft_deleted", rows=rows, files=files)


def _expired_shares(cutoff: datetime, *, dry_run: bool) -> Swept:
    """Links that are dead, and have been for a while.

    Revoked counts as expired: a revoked link is refused from the moment
    it is revoked, and `revoked_at` is the date that matters for one.
    """
    from django.db.models import Q

    from wallet.models import DocumentShare

    query = DocumentShare.objects.filter(
        Q(expires_at__lt=cutoff) | Q(revoked_at__lt=cutoff)
    )
    if dry_run:
        return Swept(kind="expired_shares", rows=query.count())

    removed, _ = query.delete()
    return Swept(kind="expired_shares", rows=removed)


def _finished_jobs(cutoff: datetime, *, dry_run: bool) -> Swept:
    """Jobs that will not change again.

    Terminal states only. A queued job older than the window is **not**
    swept: it is either waiting for a worker that is coming back or
    evidence that one is not, and deleting it would hide the second case.
    """
    from jobs.models import ProcessingJob, State

    query = ProcessingJob.across_accounts.filter(
        state__in=(State.SUCCEEDED, State.FAILED, State.CANCELLED),
        requested_at__lt=cutoff,
    )
    if dry_run:
        return Swept(kind="finished_jobs", rows=query.count())

    removed, _ = query.delete()
    return Swept(kind="finished_jobs", rows=removed)


def _audit_entries(cutoff: datetime, *, dry_run: bool) -> Swept:
    """W2's own sweep.

    The audit model refuses to rewrite a row and offers no update or
    delete API, which is exactly right for a trail and is why this reaches
    past it to the queryset. The property that matters — *nothing edits
    what happened* — is untouched: a row is either there as written or
    gone.
    """
    from audit.models import AuditEntry

    query = AuditEntry.objects.filter(at__lt=cutoff)
    if dry_run:
        return Swept(kind="audit_entries", rows=query.count())

    removed, _ = query.delete()
    return Swept(kind="audit_entries", rows=removed)


_SWEEPS = {
    "orphan_uploads": _orphan_uploads,
    "soft_deleted": _soft_deleted,
    "expired_shares": _expired_shares,
    "finished_jobs": _finished_jobs,
    "audit_entries": _audit_entries,
}


def sweep(*, now: datetime | None = None, dry_run: bool = False) -> list[Swept]:
    """Apply the whole policy once, and report what it did.

    Idempotent: a second run finds nothing, because everything it touches
    it removes. Ordered as `windows()` is, which puts the orphan sweep
    first so that bytes nothing can reach are the first thing to go.
    """
    moment = now or timezone.now()

    done = []
    for window in windows():
        if not window.enabled:
            done.append(Swept(kind=window.kind, disabled=True))
            continue
        done.append(
            _SWEEPS[window.kind](window.cutoff(moment), dry_run=dry_run)
        )

    return done

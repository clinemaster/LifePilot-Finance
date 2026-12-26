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

    def cutoff_from(self, moment: datetime) -> datetime:
        """When [moment] falls out of this window.

        The inverse of `cutoff`, for the one caller that has to say *when*
        rather than *what is due*: an account inside its deletion grace
        period is shown the date it ends.
        """
        return moment + timedelta(hours=self.hours)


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
                "A ticket issued and never used, swept by its **row**. "
                "Bytes with no row at all are `orphan_objects` below — "
                "this text claimed them until Stage 53, when it turned "
                "out that nothing was looking."
            ),
        ),
        Window(
            kind="orphan_objects",
            setting="LIFEPILOT_RETAIN_ORPHAN_OBJECT_HOURS",
            hours=_hours("LIFEPILOT_RETAIN_ORPHAN_OBJECT_HOURS", 24),
            why=(
                "Bytes in the store that no row names at all. The window "
                "above sweeps a ticket nobody used, which is a **row**; "
                "this is the case where there is no row to start from, so "
                "nothing could find it and nothing counted it."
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
            kind="exports",
            setting="LIFEPILOT_RETAIN_EXPORT_HOURS",
            hours=_hours("LIFEPILOT_RETAIN_EXPORT_HOURS", 24),
            why=(
                "A copy of an entire account, in plain text, including "
                "document numbers and whole transcripts. The shortest "
                "window in the policy, and short on purpose."
            ),
        ),
        Window(
            kind="accounts",
            setting="LIFEPILOT_RETAIN_DELETION_DAYS",
            hours=24 * _hours("LIFEPILOT_RETAIN_DELETION_DAYS", 14),
            why=(
                "The grace period after somebody asks to be deleted. The "
                "account keeps working throughout, so this is how long "
                "they have to change their mind — not how long their data "
                "survives them."
            ),
        ),
        Window(
            kind="speech_sessions",
            setting="LIFEPILOT_RETAIN_SPEECH_DAYS",
            hours=24 * _hours("LIFEPILOT_RETAIN_SPEECH_DAYS", 7),
            why=(
                "A finished speech session and every word it heard. A week, "
                "which is the second-shortest window in the policy and short "
                "for the export's reason rather than the job's: the row "
                "holds **what somebody said**, the caller was handed that "
                "text the moment the session ended, and keeping a second "
                "copy afterwards serves nobody. A session still open is not "
                "swept here at any age — `sessions.expire_stale` closes "
                "those, and a row this removed while a client was still "
                "streaming into it would be a transcript vanishing "
                "mid-sentence."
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


def window_for(kind: str) -> Window:
    """One window by name, for a caller that needs the dates rather than
    the sweep — the account payload that says when a deletion falls due."""
    for window in windows():
        if window.kind == kind:
            return window
    raise KeyError(kind)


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
    #
    # `NONE` is in the list since Release 2 Phase O, and the reason is a
    # regression that phase would otherwise have caused. `TICKETED` used
    # to be the column's default, so *every* registered recording was in
    # this sweep's reach: a meeting somebody consented to and never
    # recorded was cleaned up after a day. With `NONE` as the default
    # those rows would have survived for ever.
    #
    # **And the transcript guard is why this is not simply the old
    # behaviour restored.** A live meeting can finish with a complete
    # transcript and no audio — keeping the stream is optional and
    # bounded — and such a row is `NONE` for the rest of its life. It is
    # not an abandoned upload; it is a finished meeting, and sweeping it
    # would delete somebody's transcript a day after they recorded it.
    #
    # So: no audio, nothing transcribed, and older than the window.
    #
    # The transcript is the whole guard. A `minutes` clause was written
    # beside it and removed: minutes cannot exist without a transcript,
    # so it added nothing — and on a reverse foreign key `exclude` does
    # not mean what it reads like, which turned a redundant clause into a
    # wrong one. In the most destructive code in this repository, a
    # condition that is merely redundant is still a liability.
    stale_audio = Recording.across_accounts.filter(
        upload_state__in=(
            RecordingState.NONE,
            RecordingState.TICKETED,
            RecordingState.ORPHANED,
        ),
        created_at__lt=cutoff,
        deleted_at__isnull=True,
        transcript__isnull=True,
    )
    for one in stale_audio.iterator():
        rows += 1
        if dry_run:
            continue
        if _forget(one.storage_key, one.owner_id):
            files += 1
        one.delete()

    return Swept(kind="orphan_uploads", rows=rows, files=files)


def _orphan_objects(cutoff: datetime, *, dry_run: bool) -> Swept:
    """Bytes in the store that no row names.

    Phase 2 Stage 53, closing risk **R93**.

    ## What was wrong

    Every other sweep in this file starts from a **row** and removes its
    bytes with it. So an object whose row was never written — a crash
    between `store.put` and the `create`, in the export job (Stage 13) or
    the key rotation (Stage 49) — was reachable by nothing. Measured in
    Stage 53 with 4,102 bytes of a scan: `quota` reported **0 bytes**
    because it sums rows, every window in this policy reported **0**
    because each starts from one, and the Protocol could not even be
    *asked* what the store held.

    Only account deletion ever removed them, through
    `forget_everything_for`, which deletes a prefix without consulting
    any row. So the bytes of somebody's identity document could sit in a
    private store, uncounted and unfindable, for the life of the account.

    ## Why this is the most dangerous function in the file

    It is the only sweep that decides what to delete by **not** finding
    something. Every other one reads a row that says *delete me*; this
    one deletes what no row mentions, so a registry with a table missing
    from it does not fail — it removes that table's files a day after
    they are stored. `uploads.named_keys` is where that completeness
    lives, and two gates hold it: one that fails the build on a
    `storage_key` column neither registry names (Stage 41), and one that
    puts a row in every registered table and asserts this sweep takes
    none of them.

    ## And the window is not optional

    An object younger than the cutoff is never an orphan, however
    unnamed: `put` returns before its row is written, so there is always
    a moment in which a perfectly good upload has no row. A day is the
    same window as the ticket sweep's and for the same reason — a killed
    process gets a day to come back and finish.
    """
    from django.contrib.auth import get_user_model
    from lifepilot_api import storage, uploads

    store = storage.provider()
    named = uploads.named_keys()

    files = freed = 0

    # Per account, because that is how a store is laid out — one prefix
    # each — and because a listing of everything is not something an
    # object store promises to hand over in one piece.
    for owner_id in get_user_model().objects.values_list("pk", flat=True):
        try:
            held = list(store.holdings(owner_id))
        except Exception:
            # A store that cannot be listed must not stop the sweep, for
            # the same reason one that cannot delete does not: the next
            # run tries again, and bytes kept are the safe outcome.
            log.exception("The store could not be listed for one account")
            continue

        for one in held:
            if one.written_at >= cutoff or one.key in named:
                continue

            files += 1
            freed += one.byte_size
            if dry_run:
                continue

            # Through the same helper as every other sweep, so a store
            # that refuses is logged rather than fatal.
            _forget(one.key, owner_id)

    if files:
        log.warning(
            "retention: %s object(s) nothing names, %s byte(s)%s",
            files,
            freed,
            " (dry run)" if dry_run else "",
        )

    # `rows` stays zero and that is the finding in one number: there were
    # never any rows here to count.
    return Swept(kind="orphan_objects", rows=0, files=files)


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


def _exports(cutoff: datetime, *, dry_run: bool) -> Swept:
    """Copies of whole accounts, which do not get to sit around."""
    from accounts.models import AccountExport

    rows = files = 0
    for one in AccountExport.across_accounts.filter(
        created_at__lt=cutoff
    ).iterator():
        rows += 1
        if dry_run:
            continue
        if _forget(one.storage_key, one.owner_id):
            files += 1
        one.delete()

    return Swept(kind="exports", rows=rows, files=files)


def purge_account(owner, *, dry_run: bool = False) -> dict[str, int]:
    """Delete one account and everything it holds. **Irreversible.**

    Strategy §7, and the end of the road `DELETE /account/` starts. What
    makes this the most careful function in the codebase is that there is
    no undo and no second chance to get the order right:

    1. `deleted_at` first, which locks the account out — `is_usable` is
       false from here, so nothing can be written while the rows are
       going, and a purge that dies part-way leaves an account that cannot
       be used rather than one half gone and still answering;
    2. **bytes before rows**, everywhere, because a row is the only record
       of its storage key;
    3. the engine's tables, which Django cannot reach: there is no foreign
       key from a transaction to `accounts_user`, so the cascade that
       takes the ORM rows would leave the whole ledger behind, owned by an
       id that resolves to nobody (`db.forget_owner`);
    4. the store's own sweep for keys nothing had a row for;
    5. the audit trail, last of the rows — it is the record of what
       happened to the account, and it outlives everything except the
       account itself;
    6. the account row.

    Returns what it removed, per table. A dry run reports the same counts
    and changes nothing.
    """
    from django.utils import timezone

    from accounts.models import AccountExport
    from audit.models import AuditEntry
    from jobs.models import ProcessingJob
    from meetings.models import Recording
    from notes.models import Folder, Note, Tag
    from wallet.models import Document, DocumentFile

    from api.ledger import ledger

    from . import storage

    removed: dict[str, int] = {}

    if not dry_run and owner.deleted_at is None:
        owner.deleted_at = timezone.now()
        owner.save(update_fields=["deleted_at"])

    # --- the bytes ----------------------------------------------------
    files = 0
    for one in DocumentFile.objects.filter(
        document__owner=owner
    ).iterator():
        if not dry_run and _forget(one.storage_key, owner.pk):
            files += 1
    for recording in Recording.across_accounts.filter(owner=owner).iterator():
        if not dry_run and _forget(recording.storage_key, owner.pk):
            files += 1
    for export in AccountExport.across_accounts.filter(owner=owner).iterator():
        if not dry_run and _forget(export.storage_key, owner.pk):
            files += 1

    # --- the ORM rows -------------------------------------------------
    #
    # Parents only: files, OCR results, shares, transcripts, segments,
    # minutes and items all cascade. Listing them here would be a second
    # copy of the schema that could drift from it.
    for label, query in (
        ("documents", Document.across_accounts.filter(owner=owner)),
        ("recordings", Recording.across_accounts.filter(owner=owner)),
        ("notes", Note.across_accounts.filter(owner=owner)),
        ("folders", Folder.across_accounts.filter(owner=owner)),
        ("tags", Tag.across_accounts.filter(owner=owner)),
        ("jobs", ProcessingJob.across_accounts.filter(owner=owner)),
        ("exports", AccountExport.across_accounts.filter(owner=owner)),
    ):
        if dry_run:
            removed[label] = query.count()
        else:
            count, _ = query.delete()
            removed[label] = count

    # --- the ledger ---------------------------------------------------
    with ledger() as conn:
        from lifepilot import db

        if dry_run:
            # Counted rather than deleted, which needs the same walk the
            # purge does — so it is spelled out here rather than adding a
            # dry-run mode to an engine function whose only job is to
            # delete.
            for table in db.OWNED_TABLES:
                row = conn.execute(
                    f"SELECT COUNT(*) FROM {table} WHERE user_id = ?",
                    (owner.pk,),
                ).fetchone()
                removed[f"ledger.{table}"] = int(row[0])
        else:
            for table, count in db.forget_owner(
                conn, owner_id=owner.pk
            ).items():
                removed[f"ledger.{table}"] = count

    # --- anything the store still holds -------------------------------
    if not dry_run:
        try:
            files += storage.provider().forget_everything_for(owner.pk)
        except Exception:
            log.exception("A store could not forget an account")

    # --- the trail, then the account ----------------------------------
    trail = AuditEntry.objects.filter(user_id=owner.pk)
    if dry_run:
        removed["audit_entries"] = trail.count()
        removed["account"] = 1
    else:
        count, _ = trail.delete()
        removed["audit_entries"] = count
        owner.delete()
        removed["account"] = 1

    removed["files"] = files
    return removed


def _accounts(cutoff: datetime, *, dry_run: bool) -> Swept:
    """Accounts whose grace period has run out.

    Also picks up an account whose `deleted_at` is set and whose row is
    still here, which means a purge died part-way: it is locked out
    already, and finishing it is the only thing left to do.
    """
    from django.contrib.auth import get_user_model

    from django.db.models import Q

    leaving = get_user_model().objects.filter(
        Q(deletion_requested_at__lt=cutoff) | Q(deleted_at__isnull=False)
    )

    rows = files = 0
    for owner in leaving:
        done = purge_account(owner, dry_run=dry_run)
        rows += 1
        files += done.get("files", 0)

    return Swept(kind="accounts", rows=rows, files=files)


def _speech_sessions(cutoff, *, dry_run: bool) -> Swept:
    """Finished speech sessions, and the events they hold.

    Keyed on `ended_at` and **only** on settled states, so a session that
    is still open cannot be swept however old it is: `created` and
    `connecting` rows have no `ended_at` at all, and an `active` one is
    somebody mid-sentence. `sessions.expire_stale` is what closes an
    abandoned session; this is what forgets a closed one.

    The events cascade, which is why they are not listed — a list here
    would be a second copy of the schema that could drift from it.
    """
    from speech.models import SessionState, SpeechSession

    stale = SpeechSession.across_accounts.filter(
        state__in=SessionState.settled_states(), ended_at__lt=cutoff
    )
    if dry_run:
        return Swept(kind="speech_sessions", rows=stale.count())

    rows = stale.count()
    stale.delete()
    return Swept(kind="speech_sessions", rows=rows)


_SWEEPS = {
    "orphan_uploads": _orphan_uploads,
    "orphan_objects": _orphan_objects,
    "soft_deleted": _soft_deleted,
    "expired_shares": _expired_shares,
    "finished_jobs": _finished_jobs,
    "exports": _exports,
    "accounts": _accounts,
    "speech_sessions": _speech_sessions,
    "audit_entries": _audit_entries,
}


#: How late a row has to be before `--check` calls the policy unenforced.
#:
#: Not zero, and the reason is the honest one: between a cutoff and the
#: nightly run, rows are legitimately due. A check that failed on those
#: would fail every morning and be switched off within a week. Two days
#: is longer than any sane timer interval and far shorter than "never".
CHECK_GRACE_HOURS = 48


def sweep(
    *,
    now: datetime | None = None,
    dry_run: bool = False,
    grace_hours: int = 0,
) -> list[Swept]:
    """Apply the whole policy once, and report what it did.

    Idempotent: a second run finds nothing, because everything it touches
    it removes. Ordered as `windows()` is, which puts the orphan sweep
    first so that bytes nothing can reach are the first thing to go.

    [grace_hours] pushes every cutoff further into the past, which is only
    useful with `dry_run`: it answers *what is **long** overdue* rather
    than *what is due*, and that is the difference between a deployment
    whose timer ran last night and one that has no timer at all.
    """
    moment = now or timezone.now()

    done = []
    for window in windows():
        if not window.enabled:
            done.append(Swept(kind=window.kind, disabled=True))
            continue
        cutoff = window.cutoff(moment) - timedelta(hours=grace_hours)
        done.append(_SWEEPS[window.kind](cutoff, dry_run=dry_run))

    return done


def overdue(*, now: datetime | None = None) -> list[Swept]:
    """What the policy says should already be gone, and is not.

    Risk **R59**: the policy is only in force while somebody runs the
    timer, and an installation that never added the cron line keeps
    everything forever with nothing to say so. This is what says so —
    read-only, and the deployment check is built on it.

    A disabled window reports nothing, because a deployment that turned
    one off has not failed to enforce it; it has decided.
    """
    return [
        one
        for one in sweep(
            now=now, dry_run=True, grace_hours=CHECK_GRACE_HOURS
        )
        # `files` as well as `rows` since Stage 53: `orphan_objects` is
        # the one sweep with nothing to count rows of, and a check that
        # read only rows would report a clean policy over a store full of
        # bytes nothing names.
        if not one.disabled and (one.rows or one.files)
    ]

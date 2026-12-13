"""One long-running piece of work, and what became of it.

Phase 2 Stage 1. **There is no handler registered yet** — the first is OCR in
Stage 3 — so nothing in the product enqueues a job today. What exists here is
the contract every later feature's slow work goes through, built first on
purpose: `RELEASE_1_PHASE_2_INSPECTION.md` §7.1 argues that the executor is
replaceable and a job that is not idempotent is not, so the contract is the
part that has to be right before anything is built on it.

## One table for every slow thing

OCR, transcription, AI minutes, exports and scheduled sweeps are the same
shape: the user asks, the request returns immediately, something happens
elsewhere, and the client needs to know whether it worked. Giving each its own
status column on its own table would be three answers to *"is it done yet?"*
and three ways to fail to answer it.

So the directive's *"provide processing status and failure recovery"* is one
implementation, readable through one endpoint, and `GET /jobs/{id}/` means the
same thing whatever is running.

## What a row may contain

Ids, states, counts and times. **No content** — not the OCR text, not a
transcript, not a document title, not a filename. The same discipline as
`audit.AuditEntry`, for the same reason: a row that accumulates the data it
describes is a second copy of the thing that needed protecting, and the
honest way to keep that rule is to have nowhere to put it.

`failure_code` is a refusal code, not a message. The engine states the shape
and the edge writes the sentence, so a failure reaches the phone in the
reader's language like every other refusal in this product.

## Owner-scoped from the first job written

`objects` is an `OwnedManager` with no unscoped accessor, so a query that
forgets whose jobs it wants raises instead of returning everybody's. The
worker is the one caller that legitimately crosses accounts — claiming the
oldest queued job belonging to anybody is its entire function — and it says
so by name, through `across_accounts`.
"""

from __future__ import annotations

from django.conf import settings
from django.db import models
from django.utils import timezone

from lifepilot_api.ownership import OwnedManager


class Kind(models.TextChoices):
    """Every kind of work that may be queued. A closed list, like `audit.Event`.

    A free string would drift into a second vocabulary — `"ocr"` and
    `"OCR"` and `"ocr_document"` — and a report built on it would quietly
    miss whichever spelling was newest.

    None of these has a handler yet. They are named now because naming them
    is the cheap part and because a reviewer should be able to see the
    intended shape of the queue rather than infer it from one entry. A kind
    with no handler cannot be enqueued: `queue.enqueue` refuses it rather
    than storing work nothing can do.
    """

    #: Reading a scanned document (Stage 3).
    OCR = "ocr", "Extract text from a document"

    #: Turning meeting audio into a transcript (Stage 9).
    TRANSCRIPTION = "transcription", "Transcribe a recording"

    #: Drafting minutes from a transcript (Stage 10).
    MINUTES = "minutes", "Draft minutes from a transcript"

    #: Everything an account holds, as a file (strategy §7).
    EXPORT = "export", "Export an account's data"

    #: Scheduled housekeeping: orphaned uploads, expiries, purges.
    SWEEP = "sweep", "Scheduled housekeeping"

    #: Writing the transactions a repeating schedule owes (Release 2
    #: Phase C).
    #:
    #: Its own kind rather than more work inside `SWEEP`, which
    #: `sweep_job.py` argues against on the grounds that adding a kind
    #: costs a migration. It is worth the migration here because the two
    #: are not the same risk: a sweep writes **notices** and this writes
    #: **money rows**. Separating them means a failure to generate does
    #: not also stop somebody being told their licence is expiring, the
    #: owner can retry one without the other, and the job list says which
    #: of the two went wrong.
    RECURRENCE = "recurrence", "Record scheduled income and expenses"


class State(models.TextChoices):
    """Where a job is.

    `QUEUED` is also where a job that failed and has attempts left goes
    back to, so there is no separate "retrying" state. A client asking
    *"is it done yet?"* does not need to know which attempt it is on, and
    `attempts` says so for anybody who does.
    """

    QUEUED = "queued", "Waiting"
    RUNNING = "running", "Running"
    SUCCEEDED = "succeeded", "Done"
    FAILED = "failed", "Failed"
    CANCELLED = "cancelled", "Cancelled"

    @classmethod
    def settled(cls) -> tuple[str, ...]:
        """The states nothing further happens from on its own."""
        return (cls.SUCCEEDED, cls.FAILED, cls.CANCELLED)


class ProcessingJob(models.Model):
    """One piece of work, asked for once."""

    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="jobs",
        db_index=True,
    )

    kind = models.CharField(max_length=32, choices=Kind.choices)

    #: What the work is about — `"document_file"`, `"recording"` — and which
    #: one. An id, never a name: a title is content (see the module
    #: docstring), and the row it points at is already owner-scoped.
    #:
    #: Both optional, because a sweep is about nothing in particular.
    target_kind = models.CharField(max_length=32, blank=True)
    target_id = models.BigIntegerField(null=True, blank=True)

    state = models.CharField(
        max_length=16, choices=State.choices, default=State.QUEUED, db_index=True
    )

    #: What makes asking twice safe.
    #:
    #: Derived from the work rather than from the request, so "read this
    #: scan" asked twice is one job and not two OCR bills. A client may
    #: supply its own, following the `idempotency_key` convention the
    #: transactions endpoint already uses.
    #:
    #: **Unique per account, not per table.** The difference is not a
    #: refinement; `unique=True` on this column is a single-user
    #: constraint, and it was written that way first. Two accounts each
    #: asking about their own document 7 both derive `ocr:document_file:7`,
    #: so the second one's insert violated the constraint and became a 500
    #: — for the account that had done nothing.
    #:
    #: This is the third time this exact mistake has been made in this
    #: project: `rules UNIQUE(pattern, category)` and
    #: `notification_prefs CHECK (id = 1)` are the other two, both fixed by
    #: schema v10 (decision D40), and the transaction fingerprint had to
    #: fold the owner in for the same reason. A uniqueness rule written
    #: without the owner describes a world with one user in it.
    idempotency_key = models.CharField(max_length=200)

    attempts = models.PositiveSmallIntegerField(default=0)
    max_attempts = models.PositiveSmallIntegerField(default=3)

    requested_at = models.DateTimeField(default=timezone.now, db_index=True)
    started_at = models.DateTimeField(null=True, blank=True)
    finished_at = models.DateTimeField(null=True, blank=True)

    #: When the process running this job last said it was still there.
    #:
    #: Phase 2 Stage 44, closing risk **R86**. Without it, a worker
    #: deciding whether to reclaim a `running` job could only look at
    #: `started_at` and **guess** — and Stage 43 measured what a wrong
    #: guess costs: a second, concurrent run, a transcription provider
    #: billed twice, and a failure recorded for work that succeeded.
    #:
    #: Null for three honest reasons, and a reader has to tell them
    #: apart: the job is not running, or it was claimed by a worker from
    #: before this column existed, or its runner cannot beat. In all
    #: three `reclaim_stale` falls back to `started_at` and the per-kind
    #: window, which is Stage 43's behaviour kept as the floor rather
    #: than replaced.
    heartbeat_at = models.DateTimeField(null=True, blank=True)

    #: A refusal code — `wallet.ocr.unreadable` — worded at the edge in the
    #: reader's language. Never a message, and never a stack trace.
    failure_code = models.CharField(max_length=80, blank=True)

    #: Which provider ran it, for a reviewer deciding whether a failure is
    #: the file's fault or the service's. A name, never a credential.
    provider = models.CharField(max_length=40, blank=True)

    #: What it cost, in whatever unit the kind counts — OCR pages,
    #: transcription seconds. An integer in a named unit, following Rule 2
    #: beyond money. Counting these per period is the allowance ledger,
    #: which is why there is no separate entitlement table.
    cost_units = models.IntegerField(default=0)

    objects = OwnedManager()

    #: The deliberate, visible way to cross accounts. The worker needs it
    #: (it claims anybody's next job) and so do Django's own internals.
    across_accounts = models.Manager()

    class Meta:
        # Both of these name the unscoped manager, and both are required
        # rather than belt-and-braces.
        #
        # `base_manager_name` is what `refresh_from_db` and the deletion
        # collector use. `default_manager_name` is what a *related*
        # accessor is built from — without it, `user.jobs.all()` inherits
        # `OwnedManager.get_queryset` and raises, which is absurd for an
        # accessor that is scoped to one user by construction.
        #
        # Django's internals reaching rows is not the leak this guards
        # against; application code doing it by accident is, and
        # `ProcessingJob.objects` still refuses that.
        base_manager_name = "across_accounts"
        default_manager_name = "across_accounts"
        constraints = [
            # Per account. See `idempotency_key` for why this is not
            # `unique=True` on the column, and what happened when it was.
            models.UniqueConstraint(
                fields=["owner", "idempotency_key"],
                name="one_job_per_key_per_account",
            )
        ]
        indexes = [
            # "What is pending for this account?"
            models.Index(fields=["owner", "state", "requested_at"]),
            # The worker's claim query, which is not scoped to an account.
            models.Index(fields=["state", "requested_at"]),
        ]

    def __str__(self) -> str:
        return f"{self.kind} #{self.pk} ({self.state})"

    @property
    def is_settled(self) -> bool:
        return self.state in State.settled()

    @property
    def may_be_retried(self) -> bool:
        """Whether asking again would do anything.

        A failed job can be retried. A succeeded one has nothing to do, and
        a running one is already doing it — in both cases asking again is a
        refusal rather than a no-op, because a client that cannot tell
        "already done" from "started again" will show the wrong thing.
        """
        return self.state == State.FAILED

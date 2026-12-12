"""Asking for work, doing it, and recovering when it goes wrong.

The verbs. A feature imports these and never touches `ProcessingJob`
directly, for the same reason `audit.trail` exists beside `audit.models`: the
rules about *how* a job is asked for belong in one place rather than at every
call site.

## The five properties every job has, enforced here

**Idempotent.** `enqueue` is keyed, so asking twice returns the first job
rather than making a second. `claim` moves `queued → running` with a
conditional UPDATE, so two workers racing for the same row produce one winner
and one no-op — on both database engines, without a lock.

**Owner-scoped.** A job carries its owner and every read of it goes through
`objects.owned_by(...)`. The two functions that deliberately do not — `claim`
and `reclaim_stale` — are the worker's, and say so.

**User-initiated for anything expensive.** Not enforceable here, and worth
stating where somebody will read it: nothing in this module queues work on
its own. `confirm` on an upload does not start OCR; a `POST .../ocr/` does.
The directive's *"make expensive AI operations explicit and controllable by
the user"* is implemented as the **absence of an automatic trigger**, which
is a thing to keep absent rather than a feature to add.

**Bounded.** `max_attempts`, and a failure that has attempts left goes back to
`queued` rather than looping in place. There is no exponential backoff yet
because there is no handler yet to need one; `reclaim_stale`'s timeout is the
only clock in here.

**Quiet.** Nothing in this module logs a target's content, and there is
nowhere in the row to put it.
"""

from __future__ import annotations

import logging
import threading
from contextlib import contextmanager

from datetime import timedelta

from django.db import connection
from django.db.models import F, Q
from django.utils import timezone

from lifepilot import refusals

from .models import Kind, ProcessingJob, State
from .registry import (
    JobFailed,
    # Imported for the reader rather than for this module: callers reach
    # `queue.JobFailed`, so the other half of the pair has to be findable
    # in the same place. `registry` is where both are defined.
    JobInterrupted,  # noqa: F401
    UnknownKind,
    handler_for,
    is_handled,
)

log = logging.getLogger(__name__)

#: How long a job may sit in `running` before a worker assumes nothing is
#: running it.
#:
#: The case this exists for is a process that died mid-job: the row says
#: `running` and the thread that owned it is gone, so without this the work
#: is never finished and never retried.
#:
#: **This is a guess, and the comment here used to get it wrong.** It said
#: *"twenty minutes is longer than any handler should take"* — and D72
#: permits a **ninety-minute** recording, which a transcription provider is
#: allowed to be slower than realtime about. So for the longest input this
#: product accepts, the assumption was false, and a reclaim did not recover
#: a dead worker: it started a **second, concurrent** run beside a live one.
#:
#: Phase 2 Stage 43 measured what that cost. The provider was called twice
#: — the bill the transcription handler's own docstring calls the thing that
#: matters most — the second run wrote the transcript, the first then hit
#: `Transcript.recording`'s uniqueness constraint, and the job settled as
#: `jobs.job.failed` and re-queued **while a perfectly good transcript
#: existed**. The handlers' idempotency guards do not help: they check for
#: the output before doing the work, which protects a *sequential* re-run
#: after a restart and nothing about two workers at once.
#:
#: This is the default, for work whose length this server controls: OCR of
#: one scan, a sweep, an export.
STALE_AFTER_SECONDS = 20 * 60

#: Per kind, where the length of the work is bounded by something a **user**
#: chose rather than by anything here.
#:
#: Transcription is handed up to ninety minutes of audio (`storage.
#: MAX_DURATION_MS`, decision D72) and a provider may be several times
#: slower than realtime; drafting minutes reads the whole transcript. Both
#: windows are deliberately generous, because the two ways of being wrong
#: are not equally bad: too long and a genuinely dead job looks alive for
#: hours, which a person can wait out or a retry fixes; too short and the
#: product pays twice for the same minutes of audio and then reports a
#: failure for work that succeeded.
#:
#: `tests/test_jobs.py` ties these to `MAX_DURATION_MS` so the two numbers
#: cannot drift apart again in silence, which is how the twenty-minute
#: assumption survived as long as it did.
STALE_AFTER: dict[str, int] = {
    Kind.TRANSCRIPTION: 6 * 60 * 60,
    Kind.MINUTES: 2 * 60 * 60,
}


def stale_after(kind: str) -> int:
    """How long [kind] may run before a worker gives up on it."""
    return STALE_AFTER.get(kind, STALE_AFTER_SECONDS)


#: How often a running handler says it is still there, in seconds.
#:
#: Phase 2 Stage 44, closing risk **R86**. The windows above are an
#: inference from elapsed time; this is a fact reported by the process
#: doing the work, and it makes both halves of Stage 43's trade better at
#: once: a job that is beating is not reclaimed while it is **inside its
#: kind's window**, and one that has gone quiet is reclaimed in a couple
#: of minutes instead of six hours.
#:
#: That first clause said *"never reclaimed however long it runs"* until
#: Stage 52, and it was both the intent and risk **R87**: a beat says the
#: process is alive, not that the work is moving, so a handler blocked for
#: ever beat for ever and the job stayed `running` with `may_be_retried`
#: false — which a client reads as *still working on it*, permanently. The
#: window is a ceiling again; what the beat buys is **earlier** reclaim of
#: a dead worker, not unlimited life for a live one. See `end_unending`.
#:
#: Zero turns the watchdog off, which is what a runner with no spare
#: thread would do. The fallback is then the per-kind window, so turning
#: it off is a return to Stage 43 rather than to the defect.
HEARTBEAT_SECONDS = 30

#: How much silence means the process is gone.
#:
#: Four missed beats rather than one: a loaded server, a slow write and a
#: clock that is not quite monotonic are all ordinary, and the cost of
#: being hasty here is the whole of Stage 43.
SILENT_AFTER_SECONDS = 4 * HEARTBEAT_SECONDS


def touch(job_id: int) -> bool:
    """Say that [job_id] is still being worked on. False if nobody cares.

    Conditional on the row still being `running`, so a beat arriving
    after the job settled cannot resurrect it — the same shape as
    `claim`, and for the same reason.
    """
    return bool(
        ProcessingJob.across_accounts.filter(
            pk=job_id, state=State.RUNNING
        ).update(heartbeat_at=timezone.now())
    )


@contextmanager
def beating(job_id: int, *, every: int | None = None):
    """Beat for [job_id] until the block ends.

    ## Why a thread

    A handler is one long synchronous call — a `whisper` subprocess, an
    HTTP request to a drafting provider — and it has no natural place to
    report progress from. That is the whole difficulty: the work that
    most needs to say *"still here"* is the work least able to. So
    something else has to say it, and the only something else available
    inside one process is a thread.

    ## What it is careful about

    **The first beat is one interval in**, so a job that finishes in
    milliseconds — which is every job in the test suite — writes nothing
    at all. The watchdog costs a thread start and stop and no database
    traffic.

    **The thread closes its own connection.** Django connections are
    per-thread; one left open would leak a connection per job, and on
    SQLite would hold the file.

    **A failed beat is logged and does not stop the job.** The handler is
    doing the useful work; a watchdog that killed it over a transient
    write error would be worse than no watchdog.
    """
    interval = HEARTBEAT_SECONDS if every is None else every
    if interval <= 0:
        yield
        return

    stop = threading.Event()

    def pulse() -> None:
        try:
            while not stop.wait(interval):
                try:
                    if not touch(job_id):
                        # Settled, cancelled or gone. Nothing to say.
                        return
                except Exception:
                    log.exception("Job %s: a heartbeat could not be written", job_id)
        finally:
            connection.close()

    watchdog = threading.Thread(
        target=pulse, name=f"job-{job_id}-heartbeat", daemon=True
    )
    watchdog.start()
    try:
        yield
    finally:
        stop.set()
        # Bounded, because a watchdog that would not stop must not be
        # the reason a finished job is never recorded.
        watchdog.join(timeout=max(interval, 1) * 2)

#: The generic failure, for a handler that raised something that was not a
#: `JobFailed`. A bug rather than a refusal, worded as the one thing that is
#: honestly true: it did not work and trying again may.
UNEXPLAINED = "jobs.job.failed"

#: A job that was alive and had stopped getting anywhere.
#:
#: Phase 2 Stage 52, closing risk **R87**. See `end_unending`.
STALLED = "jobs.job.stalled"

#: Every failure code the **queue** stores on its own account.
#:
#: Two, and they are the two things that can be known from out here: a
#: handler raised something nobody classified, and a handler is alive but
#: past the longest its kind may run. Everything else in `failure_code`
#: was written by a handler and classified at the raise.
#:
#: A registry rather than a pair of constants because
#: `tests/test_jobs.py` reads it: a code the queue can store has to be
#: classified as retryable or final and worded in both languages, and
#: the next one added here is held to that the day it is written. The
#: same shape as `uploads.TICKETED` and `rotation.ARTEFACTS`.
OWN_FAILURES: tuple[str, ...] = (UNEXPLAINED, STALLED)


class JobRefused(refusals.Refused):
    """A job that will not be created or retried.

    A `Refused`, like every validation failure in the engine, so the edge
    words it in the reader's language without this module knowing who is
    reading.
    """


def key_for(kind: str, target_kind: str = "", target_id: object = None) -> str:
    """The default idempotency key: what the work is, not who asked.

    Derived from the work so that two requests to read the same scan are one
    job and not two OCR bills. A client may supply its own instead,
    following the `idempotency_key` convention the transactions endpoint
    already uses — but the default has to be the safe one, because a client
    that sends nothing is the common case.
    """
    return ":".join(str(part) for part in (kind, target_kind, target_id or ""))


def enqueue(
    *,
    owner,
    kind: str,
    target_kind: str = "",
    target_id: int | None = None,
    idempotency_key: str | None = None,
    max_attempts: int = 3,
    start: bool = True,
) -> ProcessingJob:
    """Ask for [kind] to be done, once. Returns the job, new or existing.

    Refuses a kind with no handler rather than storing work nothing can do —
    `Kind` names the five the roadmap expects and only some of them are
    built, so a job for an unbuilt one would sit in `queued` forever looking
    like a slow server.

    `start=False` stores the job without asking a runner to start it, for a
    caller that wants to enqueue several and let the worker find them.
    """
    if str(kind) not in Kind.values:
        raise JobRefused("kind", "jobs.kind.unknown", kind=str(kind))
    if not is_handled(kind):
        raise JobRefused("kind", "jobs.kind.unhandled", kind=str(kind))

    key = idempotency_key or key_for(kind, target_kind, target_id)

    existing = ProcessingJob.objects.owned_by(owner).filter(
        idempotency_key=key
    ).first()
    if existing is not None:
        # The whole point of a key. A retry of the request is not a retry of
        # the work: the caller gets the job it already has, and the client
        # convention is a 200 rather than a 201.
        return existing

    job = ProcessingJob.objects.create_for(
        owner,
        kind=str(kind),
        target_kind=target_kind,
        target_id=target_id,
        idempotency_key=key,
        max_attempts=max_attempts,
    )

    if start:
        submit(job)
    return job


def submit(job: ProcessingJob) -> object | None:
    """Hand the job to the configured runner.

    Public since Phase 2 Stage 3, which is when the first caller appeared
    that needs an **existing** job run again. A job with attempts left sits
    at `queued`, which is correct and useless on a deployment whose runner
    has no worker standing by: nothing picks it up on its own. A user
    tapping "try again" means *submit it*, and this is that verb.

    A runner that cannot be built is not allowed to lose the job: the row is
    already stored and `queued`, so a worker started later finds it. That is
    why this swallows the configuration error after logging it, rather than
    letting it reach a caller who has already been told the work was
    accepted.
    """
    from .runner import RunnerUnavailable, runner

    try:
        return runner().submit(job.pk)
    except RunnerUnavailable:
        log.exception("No job runner is configured; job %s stays queued", job.pk)
        return None


# --- doing it -------------------------------------------------------------


def claim(job_id: int) -> ProcessingJob | None:
    """Take [job_id] from `queued` to `running`, or return None.

    Not owner-scoped, deliberately: a worker claims whoever's job is next,
    which is the one thing in this module that crosses accounts, and it says
    so by using `across_accounts`.

    `attempts` is incremented by the database rather than read and written
    back, because a read-then-write loses a count when two workers race —
    which is exactly the situation the column exists to describe.

    The conditional UPDATE is what makes two workers safe without a lock. If
    the row is no longer `queued` — somebody else claimed it, or it was
    cancelled — the update matches nothing, this returns None, and the
    caller does nothing. Nothing is retried on the strength of having been
    seen.
    """
    now = timezone.now()
    taken = ProcessingJob.across_accounts.filter(
        pk=job_id, state=State.QUEUED
    ).update(
        state=State.RUNNING,
        started_at=now,
        # The claim is the first beat: a worker that dies before its
        # watchdog has beaten once is still recognisably silent, rather
        # than falling back to the long per-kind window.
        heartbeat_at=now,
        attempts=F("attempts") + 1,
    )

    if not taken:
        return None
    return ProcessingJob.across_accounts.filter(pk=job_id).first()


def execute(job_id: int) -> ProcessingJob | None:
    """Claim and run [job_id]. Returns the job as it ended, or None.

    None means there was nothing to do — already running, already settled,
    or gone. Not an error: a worker and a submitted thread can both reach
    the same job, and exactly one of them should run it.
    """
    job = claim(job_id)
    if job is None:
        return None

    try:
        handler = handler_for(job.kind)
    except UnknownKind:
        # A kind that lost its handler between being enqueued and being
        # run — a feature removed, or a worker on an older deployment.
        # Failed rather than left running, so somebody can see it.
        return _failed(job, "jobs.kind.unhandled")

    try:
        # The watchdog says "still here" while the handler works, so a
        # reclaim can act on silence instead of on elapsed time (Stage
        # 44). It writes nothing for a job that finishes quickly.
        with beating(job.pk):
            handler(job)
    except JobFailed as failure:
        # `retry` is the class, not a judgement made here: `JobFailed` is
        # final and `JobInterrupted` is not. The queue does not know what
        # a missing Tesseract means and should not be guessing.
        log.info(
            "Job %s (%s) refused: %s (retry=%s)",
            job.pk,
            job.kind,
            failure.code,
            failure.retry,
        )
        return _failed(job, failure.code, retry=failure.retry)
    except Exception:
        # The handler's own bug. Logged with a traceback, which is useful
        # and stays on the server; the client gets a code.
        #
        # Retried, by the same rule the handlers follow: nobody here knows
        # what went wrong, and an unknown cause is the one worth another
        # attempt.
        log.exception("Job %s (%s) raised", job.pk, job.kind)
        return _failed(job, UNEXPLAINED, retry=True)

    return _succeeded(job)


def _succeeded(job: ProcessingJob) -> ProcessingJob:
    job.state = State.SUCCEEDED
    job.finished_at = timezone.now()
    job.heartbeat_at = None
    job.failure_code = ""
    job.save(
        update_fields=["state", "finished_at", "failure_code", "heartbeat_at"]
    )
    return job


def _failed(
    job: ProcessingJob, code: str, *, retry: bool = True
) -> ProcessingJob:
    """Record a failure, and decide whether anything will try again.

    Two questions, and until Stage 18 only one of them was asked. *Are
    there attempts left* decides whether a retryable failure waits at
    `queued` for a worker. **Is another attempt worth making** comes
    first, and it is the handler that knows: a coded refusal is final
    (`JobFailed`), an unexplained one is not (`JobInterrupted`).

    A final failure is `failed` with attempts to spare, which is not a
    contradiction — `attempts` says how many times it ran and
    `max_attempts` how many times it *may*, and a job that has learnt it
    cannot succeed does not need to spend the rest. `may_be_retried` is
    still true, so somebody who fixes the server can ask again.
    """
    job.refresh_from_db(fields=["attempts"])
    # The name changed with the meaning: this was *exhausted* when running
    # out of attempts was the only way to stop. The question now is
    # whether anything else will happen, and a final refusal answers it
    # without spending an attempt.
    finished = not retry or job.attempts >= job.max_attempts

    job.state = State.FAILED if finished else State.QUEUED
    job.failure_code = code
    job.finished_at = timezone.now() if finished else None
    job.started_at = job.started_at if finished else None
    # Nothing is working on it now, whether it waits at `queued` or
    # stops at `failed`.
    job.heartbeat_at = None
    job.save(
        update_fields=[
            "state",
            "failure_code",
            "finished_at",
            "started_at",
            "heartbeat_at",
        ]
    )
    return job


# --- recovering -----------------------------------------------------------


def retry(job: ProcessingJob, *, start: bool = True) -> ProcessingJob:
    """Put a failed job back in the queue.

    Only a failed one. A succeeded job has nothing to do and a running job
    is already doing it, and in both cases a refusal is better than a no-op
    that the client cannot tell apart from having started something.

    The attempt count is **not** reset: a job that has failed three times
    and been retried by hand has failed three times, and a client reading
    `attempts` deserves the truth. `max_attempts` is raised by one instead,
    so the retry has somewhere to go.
    """
    if not job.may_be_retried:
        raise JobRefused("state", "jobs.job.not_retryable", state=job.state)

    job.state = State.QUEUED
    job.max_attempts = job.max_attempts + 1
    job.started_at = None
    job.finished_at = None
    job.heartbeat_at = None
    job.save(
        update_fields=[
            "state",
            "max_attempts",
            "started_at",
            "finished_at",
            "heartbeat_at",
        ]
    )

    if start:
        submit(job)
    return job


def end_unending() -> int:
    """Fail jobs that are alive and past the longest their kind may run.

    Phase 2 Stage 52, closing risk **R87** — which Stage 44 raised against
    itself: *"a heartbeat proves the process is alive, not that the handler
    is progressing."*

    ## What it is for

    A watchdog thread beats on a timer and knows nothing about the work.
    So a handler blocked for ever — a database lock on PostgreSQL, a
    provider call with no timeout, a loop — kept its job `running` with a
    fresh beat, and `reclaim_stale` matched no clause for it at any age.
    Measured in Stage 52: a job beating for **seven days** was not
    reclaimed, and `may_be_retried` is false while a job is running, so
    the owner was told *still working on it* permanently and could not
    even ask again. That is Stage 18's defect arriving through a different
    door.

    ## Why it fails the job instead of re-queueing it

    `reclaim_stale`'s assumption is *the process is gone*, which is what
    makes running the work again safe. Here the process is demonstrably
    **not** gone — it is beating — so re-queueing would put a second run
    beside a live one, which is Stage 43's defect: the provider billed
    twice, the second run writing the transcript, the first failing on a
    uniqueness constraint, and a failure reported for work that succeeded.

    So the job stops at `failed` with `STALLED`. `may_be_retried` is then
    true, which hands the decision to the person: asking again is a new
    run, started deliberately, after whatever was wedged has been dealt
    with.

    **And a late result still wins.** If the wedged handler eventually
    finishes, `_succeeded` writes its row unconditionally, so the work is
    recorded as having succeeded rather than being thrown away. That is
    deliberate and `tests/test_jobs.py` holds it: the alternative is
    somebody's transcript existing while the job that made it says it
    failed.

    ## The ceiling is the window, and that is the point

    `stale_after(kind)` already means *the longest this kind may
    legitimately run* — six hours for transcription against a 4.5-hour
    worst case, twenty minutes for everything else. Stage 44 turned it
    into a fallback for rows with no beat; this makes it a ceiling again
    for every row. Measured in Stage 52, the slowest of the rest is an
    export at **0.28 s/MB**, so a 256 MB copy — the whole
    `ARTEFACT_PLAINTEXT_BYTES` ceiling — is about 1.2 minutes of work
    inside a twenty-minute window.

    Returns how many were stopped.
    """
    now = timezone.now()

    # Disjoint from `reclaim_stale`'s conditions on purpose — beating
    # **and** overdue, where that one takes silent-and-overdue — so the
    # two can run in either order and no row is ever both.
    stalled = Q()
    for kind in Kind.values:
        stalled |= Q(
            kind=kind,
            heartbeat_at__isnull=False,
            heartbeat_at__gte=now - timedelta(seconds=SILENT_AFTER_SECONDS),
            started_at__lt=now - timedelta(seconds=stale_after(kind)),
        )

    found = ProcessingJob.across_accounts.filter(state=State.RUNNING).filter(
        stalled
    )

    # Named one at a time before the update, because an operator reading
    # *"1 job stopped"* cannot act on it and this is the one failure in
    # the product that says something about a **worker** rather than about
    # somebody's data. Ids and times only: the row holds no content, for
    # the reason the audit trail holds none.
    for job in found:
        log.warning(
            "Job %s (%s) stopped: running since %s, still beating at %s, "
            "which is past the %ss this kind may take",
            job.pk,
            job.kind,
            job.started_at,
            job.heartbeat_at,
            stale_after(job.kind),
        )

    return found.update(
        state=State.FAILED,
        failure_code=STALLED,
        finished_at=now,
        heartbeat_at=None,
    )


def reclaim_stale(*, older_than: int | None = None) -> int:
    """Return long-`running` jobs to the queue. Returns how many.

    The assumption is that the process running them is gone — it died, or
    it was restarted — and nothing else will ever finish them. Across
    accounts, because the worker is not acting for anybody in particular.

    **Each kind gets its own window** (Stage 43), because the assumption
    is only as good as the window: a kind handed ninety minutes of
    somebody's audio cannot be judged by a clock set for OCR of one page.
    See `STALE_AFTER`.

    [older_than] overrides every window with one number, for an operator
    who knows their workers are gone and for the tests that drive this.

    The attempt it was on is already counted, so a job reclaimed often
    enough runs out of attempts and settles as `failed` rather than
    cycling forever.
    """
    now = timezone.now()

    if older_than is not None:
        return ProcessingJob.across_accounts.filter(
            state=State.RUNNING,
            started_at__lt=now - timedelta(seconds=older_than),
        ).update(state=State.QUEUED, started_at=None, heartbeat_at=None)

    # One UPDATE over a per-kind condition, so two workers reclaiming at
    # once is the same race the conditional update in `claim` already
    # settles rather than a new one.
    #
    # **Silence first, elapsed time second** (Stage 44). A job whose
    # process is still reporting is not stale *while it is inside its
    # kind's window*, which is the half Stage 43 could only approximate;
    # a job that has gone quiet is stale in a couple of minutes, which is
    # the half Stage 43 had to give up to be safe. The per-kind window is
    # the fallback for a row with no beat at all — claimed by an older
    # worker, or by a runner that cannot beat.
    #
    # A job that is **beating and past its window** belongs to neither
    # clause here and is `end_unending`'s, because the two situations want
    # opposite things: a silent worker is presumed gone and its job is
    # safe to run again, and a live one must not be run a second time
    # beside itself — which is Stage 43's defect exactly.
    silent = Q(
        heartbeat_at__isnull=False,
        heartbeat_at__lt=now - timedelta(seconds=SILENT_AFTER_SECONDS),
    )

    overdue = Q()
    for kind in Kind.values:
        overdue |= Q(
            kind=kind,
            heartbeat_at__isnull=True,
            started_at__lt=now - timedelta(seconds=stale_after(kind)),
        )
    overdue |= silent

    return (
        ProcessingJob.across_accounts.filter(state=State.RUNNING)
        .filter(overdue)
        .update(state=State.QUEUED, started_at=None, heartbeat_at=None)
    )


def next_queued() -> ProcessingJob | None:
    """The oldest queued job, for a worker. Across accounts.

    Oldest first, so a burst from one account cannot starve another's
    single request indefinitely. Fair queueing per account is a better
    answer and is not needed while there is one account.
    """
    return (
        ProcessingJob.across_accounts.filter(state=State.QUEUED)
        .order_by("requested_at", "pk")
        .first()
    )


def run_next() -> ProcessingJob | None:
    """Claim and run one queued job. Returns it, or None if there were none."""
    candidate = next_queued()
    if candidate is None:
        return None
    # No lock around the pair: `execute` claims with a conditional UPDATE,
    # so a second worker that picked the same row gets None and does
    # nothing. Holding a transaction open across a handler would be worse
    # — an OCR job would keep a write lock for the length of the OCR.
    return execute(candidate.pk)


# --- reading ---------------------------------------------------------------


def worded_failure(job: ProcessingJob, language: str | None) -> str:
    """A job's failure as a sentence, in [language].

    The one place a `failure_code` becomes words. Empty for a job that has
    not failed, rather than a cheerful sentence: a client switching on
    presence is clearer than one switching on wording.
    """
    if not job.failure_code:
        return ""
    return refusals.written(job.failure_code, language)

"""The job contract, which is the part that has to be right before anything uses it.

`RELEASE_1_PHASE_2_INSPECTION.md` §7.1 argues that the executor is replaceable
and a job that is not idempotent is not, so these tests are about the contract
rather than about any particular work: nothing in the product enqueues a job
yet, and the first handler is OCR in Stage 3.

The handlers here are installed by the tests, through the registry's own map.
That is not a workaround — a feature registers a handler exactly this way —
and it means these tests describe the machinery without waiting for a customer.
"""

from __future__ import annotations

from datetime import timedelta

import pytest


def stranded(job, *, ago):
    """Make [job] look like one whose worker died [ago].

    Both `started_at` and `heartbeat_at`, because since Phase 2 Stage 44
    those answer different questions: when the work began, and when the
    process last said it was still doing it. A row with a fresh beat is
    a job in progress however old its start, which is the whole point of
    the column — so a test that backdated only the start would be
    describing a *slow* job and asserting that it gets taken away.
    """
    from jobs.models import ProcessingJob

    from django.utils import timezone

    when = timezone.now() - ago
    ProcessingJob.across_accounts.filter(pk=job.pk).update(
        started_at=when, heartbeat_at=when
    )

def wedged(job, *, running_for):
    """Make [job] look like one whose handler is alive and stuck.

    The opposite of `stranded`: the start is backdated and the beat is
    **now**, which is a process that is still reporting and has been at it
    for [running_for]. Stage 44 made that immortal; Stage 52 gave it a
    ceiling.
    """
    from jobs.models import ProcessingJob

    from django.utils import timezone

    ProcessingJob.across_accounts.filter(pk=job.pk).update(
        started_at=timezone.now() - running_for, heartbeat_at=timezone.now()
    )


from django.utils import timezone


@pytest.fixture
def owner(ledger_path):
    from django.contrib.auth import get_user_model

    return get_user_model().objects.create_user(email="amina.hassan@gmail.com")


@pytest.fixture
def stranger(ledger_path):
    from django.contrib.auth import get_user_model

    return get_user_model().objects.create_user(email="juma.said@gmail.com")


@pytest.fixture
def handles(monkeypatch):
    """Install a handler for one kind, for the length of one test."""
    from jobs import registry

    def install(kind, function):
        monkeypatch.setitem(registry.HANDLERS, str(kind), function)
        return function

    return install


@pytest.fixture
def ran(handles):
    """A handler that records the jobs it was given and succeeds."""
    from jobs.models import Kind

    seen = []
    handles(Kind.OCR, seen.append)
    return seen


# --- asking for work ------------------------------------------------------


def test_a_job_runs_and_settles(owner, ran):
    from jobs import queue
    from jobs.models import Kind, State

    job = queue.enqueue(owner=owner, kind=Kind.OCR, target_kind="document_file", target_id=7)

    assert [seen.pk for seen in ran] == [job.pk]
    job.refresh_from_db()
    assert job.state == State.SUCCEEDED
    assert job.attempts == 1
    assert job.finished_at is not None
    assert job.failure_code == ""


def test_a_handler_is_given_the_owner_and_the_target(owner, handles):
    """Everything a handler needs to scope its own queries."""
    from jobs import queue
    from jobs.models import Kind

    seen = {}

    def handler(job):
        seen["owner_id"] = job.owner_id
        seen["target_kind"] = job.target_kind
        seen["target_id"] = job.target_id

    handles(Kind.OCR, handler)
    queue.enqueue(owner=owner, kind=Kind.OCR, target_kind="document_file", target_id=12)

    assert seen == {"owner_id": owner.pk, "target_kind": "document_file", "target_id": 12}


def test_asking_twice_is_one_job(owner, ran):
    """The whole point of the key: two requests to read one scan are not
    two OCR bills."""
    from jobs import queue
    from jobs.models import Kind, ProcessingJob

    first = queue.enqueue(owner=owner, kind=Kind.OCR, target_kind="f", target_id=1)
    second = queue.enqueue(owner=owner, kind=Kind.OCR, target_kind="f", target_id=1)

    assert first.pk == second.pk
    assert ProcessingJob.objects.owned_by(owner).count() == 1
    # And the work did not happen twice either.
    assert len(ran) == 1


def test_two_accounts_asking_for_the_same_target_get_their_own_jobs(
    owner, stranger, ran
):
    """A key is per account. Two people's documents can share an id, and
    one account's request must not be answered with the other's job."""
    from jobs import queue
    from jobs.models import Kind

    mine = queue.enqueue(owner=owner, kind=Kind.OCR, target_kind="f", target_id=1)
    theirs = queue.enqueue(owner=stranger, kind=Kind.OCR, target_kind="f", target_id=1)

    assert mine.pk != theirs.pk


def test_a_client_may_bring_its_own_key(owner, ran):
    from jobs import queue
    from jobs.models import Kind

    first = queue.enqueue(owner=owner, kind=Kind.OCR, idempotency_key="theirs-1")
    second = queue.enqueue(owner=owner, kind=Kind.OCR, idempotency_key="theirs-1")

    assert first.pk == second.pk


def test_an_unknown_kind_is_refused(owner):
    from jobs import queue

    with pytest.raises(queue.JobRefused) as refused:
        queue.enqueue(owner=owner, kind="telepathy")

    assert refused.value.code == "jobs.kind.unknown"


def test_a_kind_with_no_handler_is_refused(owner, monkeypatch):
    """Rather than stored. A job nothing can run would sit in `queued`
    forever looking like a slow server.

    **Every kind has a handler now.** This test named whichever one did
    not: `OCR` until Stage 3, `TRANSCRIPTION` until Stage 9, `MINUTES`
    until Stage 10, `EXPORT` until Stage 13 — and moving it along was how
    each of those stages proved it had built something.

    With nothing left to name, the honest change is the one this test's
    own docstring asked for: unregister a handler for the length of the
    test rather than delete the property. A real kind with its handler
    taken away is exactly the state a half-deployed worker is in, which
    makes this closer to the failure it protects against than naming an
    unbuilt feature ever was.
    """
    from jobs import queue, registry
    from jobs.models import Kind, ProcessingJob

    monkeypatch.delitem(registry.HANDLERS, Kind.OCR)

    with pytest.raises(queue.JobRefused) as refused:
        queue.enqueue(owner=owner, kind=Kind.OCR)

    assert refused.value.code == "jobs.kind.unhandled"
    assert ProcessingJob.across_accounts.count() == 0


def test_a_job_can_be_stored_without_being_started(owner, ran):
    """`start=False`, for a caller that enqueues several and lets the worker
    find them."""
    from jobs import queue
    from jobs.models import Kind, State

    job = queue.enqueue(owner=owner, kind=Kind.OCR, start=False)

    assert job.state == State.QUEUED
    assert ran == []


# --- failing --------------------------------------------------------------


def test_an_interrupted_job_records_its_code_and_waits_to_be_tried_again(
    owner, handles
):
    """The retryable half of the pair (Stage 18).

    `JobInterrupted` means *something went wrong that the handler cannot
    explain*, and an unknown cause is the one worth another attempt.
    """
    from jobs import queue
    from jobs.models import Kind, State
    from jobs.registry import JobInterrupted

    def handler(job):
        raise JobInterrupted("wallet.ocr.unreadable")

    handles(Kind.OCR, handler)
    job = queue.enqueue(owner=owner, kind=Kind.OCR)

    job.refresh_from_db()
    assert job.failure_code == "wallet.ocr.unreadable"
    # Attempts remain, so it is queued rather than failed: a worker will
    # try again, and the client is not told it is over.
    assert job.state == State.QUEUED
    assert job.attempts == 1


def test_a_coded_refusal_is_final_with_attempts_to_spare(owner, handles):
    """Risk **R69**, as the one assertion that says it.

    A `JobFailed` is a statement about the *work*: no key configured, a
    recording past the ceiling, a transcript that is not there. Running
    the same handler again a minute later changes none of them, and until
    Stage 18 the job went back to `queued` anyway — which every client
    reads as *still working on it*.

    `attempts` to spare and `failed` anyway is not a contradiction:
    `attempts` says how many times it ran, and a job that has learnt it
    cannot succeed does not need to spend the rest.
    """
    from jobs import queue
    from jobs.models import Kind, State

    def handler(job):
        raise queue.JobFailed("wallet.ocr.unstorable")

    handles(Kind.OCR, handler)
    job = queue.enqueue(owner=owner, kind=Kind.OCR)

    job.refresh_from_db()
    assert job.state == State.FAILED
    assert job.failure_code == "wallet.ocr.unstorable"
    assert job.attempts == 1 < job.max_attempts
    assert job.finished_at is not None
    # And the half that keeps the fixable failures fixable: somebody
    # configures the key and asks again.
    assert job.may_be_retried


def test_a_job_that_runs_out_of_attempts_is_failed(owner, handles):
    from jobs import queue
    from jobs.models import Kind, State
    from jobs.registry import JobInterrupted

    def handler(job):
        raise JobInterrupted("wallet.ocr.unreadable")

    handles(Kind.OCR, handler)
    job = queue.enqueue(owner=owner, kind=Kind.OCR, max_attempts=2)

    queue.execute(job.pk)  # the second attempt

    job.refresh_from_db()
    assert job.state == State.FAILED
    assert job.attempts == 2
    assert job.finished_at is not None


def test_a_handlers_own_bug_is_a_failure_and_not_a_crash(owner, handles):
    """A handler that raises something unplanned must not take the worker
    with it, and must not leave the job `running` forever."""
    from jobs import queue
    from jobs.models import Kind

    def handler(job):
        raise ZeroDivisionError("oh")

    handles(Kind.OCR, handler)
    job = queue.enqueue(owner=owner, kind=Kind.OCR, max_attempts=1)

    job.refresh_from_db()
    assert job.failure_code == "jobs.job.failed"


def test_a_failure_is_worded_in_the_readers_language(owner, handles):
    from jobs import queue
    from jobs.models import Kind

    def handler(job):
        raise queue.JobFailed("storage.file.missing")

    handles(Kind.OCR, handler)
    job = queue.enqueue(owner=owner, kind=Kind.OCR)
    job.refresh_from_db()

    assert "halijakamilika" in queue.worded_failure(job, "sw")
    assert "has not finished" in queue.worded_failure(job, "en")


def test_a_job_that_has_not_failed_has_no_failure_sentence(owner, ran):
    from jobs import queue
    from jobs.models import Kind

    job = queue.enqueue(owner=owner, kind=Kind.OCR)
    job.refresh_from_db()

    assert queue.worded_failure(job, "en") == ""


# --- claiming, and the races it has to survive ----------------------------


def test_a_job_can_only_be_claimed_once(owner, ran):
    """What makes two workers safe without a lock."""
    from jobs import queue
    from jobs.models import Kind

    job = queue.enqueue(owner=owner, kind=Kind.OCR, start=False)

    assert queue.claim(job.pk) is not None
    assert queue.claim(job.pk) is None


def test_running_an_already_settled_job_does_nothing(owner, ran):
    from jobs import queue
    from jobs.models import Kind

    job = queue.enqueue(owner=owner, kind=Kind.OCR)
    assert len(ran) == 1

    assert queue.execute(job.pk) is None
    assert len(ran) == 1


def test_claiming_counts_the_attempt_in_the_database(owner, ran):
    """`F("attempts") + 1`, so two workers racing cannot lose a count."""
    from jobs import queue
    from jobs.models import Kind

    job = queue.enqueue(owner=owner, kind=Kind.OCR, start=False)
    queue.claim(job.pk)
    job.refresh_from_db()

    assert job.attempts == 1


def test_a_job_nobody_queued_cannot_be_run(owner):
    from jobs import queue

    assert queue.execute(9999) is None


# --- recovering -----------------------------------------------------------


def test_a_stranded_job_is_returned_to_the_queue(owner, ran):
    """The case the thread runner cannot handle: the process died."""
    from jobs import queue
    from jobs.models import Kind, ProcessingJob, State

    job = queue.enqueue(owner=owner, kind=Kind.OCR, start=False)
    queue.claim(job.pk)
    # Both columns, because since Stage 44 a stranded job is one
    # whose **beat** stopped: `claim` records a first beat, so a row
    # that merely started a while ago is a job still being worked on.
    stranded(job, ago=timedelta(hours=2))

    assert queue.reclaim_stale() == 1

    job.refresh_from_db()
    assert job.state == State.QUEUED
    assert job.started_at is None
    # The attempt it was on is still counted, so a job stranded over and
    # over runs out of attempts rather than cycling forever.
    assert job.attempts == 1


def test_a_window_is_longer_than_the_longest_thing_that_kind_is_handed(owner):
    """The gate (Phase 2 Stage 43, risk **R86**).

    `STALE_AFTER_SECONDS` was twenty minutes, and the comment above it
    said *"longer than any handler should take"*. D72 permits a
    **ninety-minute** recording and a transcription provider may be
    several times slower than realtime, so for the longest input this
    product accepts the assumption was false — and a reclaim then did
    not recover a dead worker, it started a second run beside a live
    one.

    The two numbers lived in different modules and nothing related them,
    which is how twenty minutes survived D72 by twenty-seven stages.
    This is that relation, so they cannot drift apart in silence again.
    """
    from jobs import queue
    from jobs.models import Kind
    from lifepilot_api import storage

    ceiling = storage.MAX_DURATION_MS / 1000

    # Slower than realtime is the ordinary case for a CPU transcription,
    # so the window has to be a multiple of the audio rather than merely
    # longer than it.
    assert queue.stale_after(Kind.TRANSCRIPTION) >= 3 * ceiling, (
        "a transcription may be handed "
        f"{ceiling / 60:.0f} minutes of audio and is given only "
        f"{queue.stale_after(Kind.TRANSCRIPTION) / 60:.0f} minutes to do it"
    )

    # Drafting reads the whole transcript, so it is bounded by the same
    # ceiling even though it calls a different kind of provider.
    assert queue.stale_after(Kind.MINUTES) >= ceiling

    # And the kinds whose length this server controls keep the default,
    # which is the point of there being a default.
    for kind in (Kind.OCR, Kind.SWEEP, Kind.EXPORT):
        assert queue.stale_after(kind) == queue.STALE_AFTER_SECONDS


def test_every_classified_window_names_a_kind_that_exists():
    """The half that rots: an entry for a kind that has been renamed."""
    from jobs import queue
    from jobs.models import Kind

    for kind in queue.STALE_AFTER:
        assert kind in Kind.values, kind


def test_a_reclaim_does_not_start_a_second_run_beside_a_live_one(
    owner, ran, monkeypatch
):
    """What the twenty-minute window actually cost, as the sequence.

    Measured before the fix, with the worker still inside the provider
    call when the clock passed the window: the provider was called
    **twice**, the second run wrote the transcript, the first then hit
    `Transcript.recording`'s uniqueness constraint, and the job settled
    `jobs.job.failed` and re-queued **while a good transcript existed**.

    The handlers' idempotency guards cannot help with this. They look
    for the output before doing the work, which protects a *sequential*
    re-run after a restart — what their docstrings claim — and says
    nothing about two workers at once.
    """
    from datetime import timedelta

    from django.utils import timezone

    from jobs import queue
    from jobs.models import Kind, ProcessingJob, State

    job = queue.enqueue(owner=owner, kind=Kind.TRANSCRIPTION, start=False)
    queue.claim(job.pk)

    # Twenty-one minutes in: past the old window, and nowhere near a
    # ninety-minute meeting's worth of work.
    ProcessingJob.across_accounts.filter(pk=job.pk).update(
        started_at=timezone.now() - timedelta(seconds=21 * 60)
    )

    assert queue.reclaim_stale() == 0, "a transcription is not stale at 21 minutes"

    job.refresh_from_db()
    assert job.state == State.RUNNING
    assert job.attempts == 1, "and nothing spent a second attempt on it"


def test_but_a_transcription_that_really_is_gone_is_reclaimed(owner, ran):
    """The window is generous, not absent.

    Six hours is the cost of not having a heartbeat: a dead
    transcription looks alive until then. That is the trade this stage
    chose deliberately, because a person can wait out a job that is
    merely late and cannot un-pay a provider.
    """
    from datetime import timedelta

    from django.utils import timezone

    from jobs import queue
    from jobs.models import Kind, ProcessingJob, State

    job = queue.enqueue(owner=owner, kind=Kind.TRANSCRIPTION, start=False)
    queue.claim(job.pk)
    stranded(job, ago=timedelta(hours=7))

    assert queue.reclaim_stale() == 1

    job.refresh_from_db()
    assert job.state == State.QUEUED


def test_an_operator_can_override_every_window_with_one_number(owner, ran):
    """`--reclaim-only` after a restart, when the operator knows.

    The windows are a guess about whether anything is running. Somebody
    who has just restarted the workers knows the answer, and this is how
    they say so.
    """
    from datetime import timedelta

    from django.utils import timezone

    from jobs import queue
    from jobs.models import Kind, ProcessingJob, State

    job = queue.enqueue(owner=owner, kind=Kind.TRANSCRIPTION, start=False)
    queue.claim(job.pk)
    # Still beating, so not stale by either rule — and the operator
    # overrides both, because they know the workers are gone.
    ProcessingJob.across_accounts.filter(pk=job.pk).update(
        started_at=timezone.now() - timedelta(minutes=30)
    )

    assert queue.reclaim_stale() == 0
    assert queue.reclaim_stale(older_than=60) == 1

    job.refresh_from_db()
    assert job.state == State.QUEUED


# --- the heartbeat (Stage 44, R86) ---------------------------------------


def test_a_job_that_is_still_beating_is_never_stale(owner, ran):
    """The half Stage 43 could only approximate.

    A transcription may legitimately run for hours, and the only honest
    way to know whether anything is still running it is to be told. A
    row that is reporting is not stale however old its `started_at` —
    which is why the window above can now be generous without that
    generosity being the only protection.
    """
    from datetime import timedelta

    from django.utils import timezone

    from jobs import queue
    from jobs.models import Kind, ProcessingJob, State

    job = queue.enqueue(owner=owner, kind=Kind.TRANSCRIPTION, start=False)
    queue.claim(job.pk)

    # A full day in, and beating a second ago.
    ProcessingJob.across_accounts.filter(pk=job.pk).update(
        started_at=timezone.now() - timedelta(days=1),
        heartbeat_at=timezone.now() - timedelta(seconds=1),
    )

    assert queue.reclaim_stale() == 0

    job.refresh_from_db()
    assert job.state == State.RUNNING


def test_and_one_that_has_gone_quiet_is_stale_in_minutes(owner, ran):
    """The half Stage 43 had to give up to be safe.

    Six hours was the price of not knowing. Knowing costs two minutes of
    silence, so a transcription whose worker died is retried the same
    afternoon instead of the next.
    """
    from datetime import timedelta

    from django.utils import timezone

    from jobs import queue
    from jobs.models import Kind, ProcessingJob, State

    job = queue.enqueue(owner=owner, kind=Kind.TRANSCRIPTION, start=False)
    queue.claim(job.pk)

    # Started five minutes ago — nowhere near the six-hour window — and
    # silent for three.
    ProcessingJob.across_accounts.filter(pk=job.pk).update(
        started_at=timezone.now() - timedelta(minutes=5),
        heartbeat_at=timezone.now()
        - timedelta(seconds=queue.SILENT_AFTER_SECONDS + 60),
    )

    assert queue.reclaim_stale() == 1

    job.refresh_from_db()
    assert job.state == State.QUEUED
    assert job.heartbeat_at is None, "and it stops claiming to be alive"


def test_a_row_with_no_beat_at_all_falls_back_to_the_window(owner, ran):
    """Stage 43's rule, kept as the floor.

    Null means one of three things and a reader must not guess between
    them: not running, claimed by a worker from before the column
    existed, or a runner with no spare thread. In all three the per-kind
    window is the only evidence there is.
    """
    from datetime import timedelta

    from django.utils import timezone

    from jobs import queue
    from jobs.models import Kind, ProcessingJob, State

    job = queue.enqueue(owner=owner, kind=Kind.OCR, start=False)
    queue.claim(job.pk)
    ProcessingJob.across_accounts.filter(pk=job.pk).update(
        started_at=timezone.now() - timedelta(hours=2), heartbeat_at=None
    )

    assert queue.reclaim_stale() == 1

    job.refresh_from_db()
    assert job.state == State.QUEUED


def test_the_watchdog_actually_beats(owner, ran):
    """The mechanism, not the arithmetic.

    Everything above drives `heartbeat_at` by hand, which proves what
    `reclaim_stale` does with the column and nothing about whether
    anybody writes it. This runs the real watchdog, with an interval
    short enough to fire during a handler that sleeps.
    """
    import time
    from datetime import timedelta

    from django.utils import timezone

    from jobs import queue
    from jobs.models import Kind, ProcessingJob

    job = queue.enqueue(owner=owner, kind=Kind.OCR, start=False)
    queue.claim(job.pk)

    # Backdated, so any beat at all is visibly newer.
    before = timezone.now() - timedelta(hours=1)
    ProcessingJob.across_accounts.filter(pk=job.pk).update(heartbeat_at=before)

    with queue.beating(job.pk, every=0.02):
        time.sleep(0.3)

    job.refresh_from_db()
    assert job.heartbeat_at > before, "nothing beat"


def test_a_handler_that_finishes_quickly_beats_not_at_all(owner, ran):
    """Which is every job in this suite, and the reason it costs nothing.

    The first beat is one interval in. A watchdog that wrote on entry
    would put a row update in front of all 2,669 tests for no benefit —
    a job that finishes in milliseconds was never going to be mistaken
    for a dead one.
    """
    from datetime import timedelta

    from django.utils import timezone

    from jobs import queue
    from jobs.models import Kind, ProcessingJob

    job = queue.enqueue(owner=owner, kind=Kind.OCR, start=False)
    queue.claim(job.pk)

    before = timezone.now() - timedelta(hours=1)
    ProcessingJob.across_accounts.filter(pk=job.pk).update(heartbeat_at=before)

    with queue.beating(job.pk, every=30):
        pass

    job.refresh_from_db()
    assert job.heartbeat_at == before, "a quick job wrote nothing"


def test_execute_is_the_one_that_beats(owner, handles, monkeypatch):
    """The wiring, which every test above would pass without.

    `beating` can be correct and called by nobody. This drives a real
    `execute` with a handler that takes long enough for one beat, which
    is the only test here that would notice the watchdog being
    unplugged from the one place it belongs.
    """
    import time
    from datetime import timedelta

    from django.utils import timezone

    from jobs import queue
    from jobs.models import Kind, ProcessingJob

    monkeypatch.setattr(queue, "HEARTBEAT_SECONDS", 0.02)

    before = timezone.now() - timedelta(hours=1)
    seen: list = []

    def slow(job):
        # Backdate from inside the handler, so the claim's own beat
        # cannot be mistaken for the watchdog's.
        ProcessingJob.across_accounts.filter(pk=job.pk).update(
            heartbeat_at=before
        )
        time.sleep(0.3)
        seen.append(
            ProcessingJob.across_accounts.values_list(
                "heartbeat_at", flat=True
            ).get(pk=job.pk)
        )

    handles(Kind.OCR, slow)
    job = queue.enqueue(owner=owner, kind=Kind.OCR, start=False)

    queue.execute(job.pk)

    assert seen, "the handler did not run"
    assert seen[0] > before, "execute did not beat while the handler worked"


def test_a_beat_cannot_resurrect_a_settled_job(owner, ran):
    """The same shape as `claim`, and for the same reason.

    A watchdog's last beat can land after the handler returned and the
    row settled. Conditional on `running`, so it writes nothing instead
    of leaving a `succeeded` job looking like one in progress.
    """
    from jobs import queue
    from jobs.models import Kind, ProcessingJob, State

    job = queue.enqueue(owner=owner, kind=Kind.OCR, start=False)
    queue.claim(job.pk)
    ProcessingJob.across_accounts.filter(pk=job.pk).update(
        state=State.SUCCEEDED, heartbeat_at=None
    )

    assert queue.touch(job.pk) is False

    job.refresh_from_db()
    assert job.heartbeat_at is None
    assert job.state == State.SUCCEEDED


def test_settling_stops_the_claim_to_be_alive(owner, ran):
    """A `queued` row with a heartbeat would be reclaimed for ever."""
    from jobs import queue
    from jobs.models import Kind, State

    job = queue.enqueue(owner=owner, kind=Kind.OCR, start=False)
    done = queue.execute(job.pk)

    assert done.state == State.SUCCEEDED
    assert done.heartbeat_at is None

    job.refresh_from_db()
    assert job.heartbeat_at is None


def test_silence_is_several_missed_beats_and_not_one(owner):
    """A loaded server misses a beat. That is not a dead worker.

    The number is a judgement rather than a measurement, so what is held
    here is the relation: silence has to be worth more than one missed
    beat, or an ordinary hiccup becomes a second concurrent run — which
    is the whole of Stage 43.
    """
    from jobs import queue

    assert queue.SILENT_AFTER_SECONDS >= 3 * queue.HEARTBEAT_SECONDS
    # And shorter than the shortest per-kind window, or the fallback
    # would always win and the column would be decoration.
    assert queue.SILENT_AFTER_SECONDS < queue.STALE_AFTER_SECONDS


def test_a_job_that_is_merely_slow_is_left_alone(owner, ran):
    from jobs import queue
    from jobs.models import Kind, State

    job = queue.enqueue(owner=owner, kind=Kind.OCR, start=False)
    queue.claim(job.pk)

    assert queue.reclaim_stale() == 0

    job.refresh_from_db()
    assert job.state == State.RUNNING


def test_retrying_a_failed_job_runs_it_again(owner, handles):
    from jobs import queue
    from jobs.models import Kind, State

    attempts = []

    def handler(job):
        attempts.append(job.pk)
        if len(attempts) == 1:
            raise queue.JobFailed("wallet.ocr.unreadable")

    handles(Kind.OCR, handler)
    job = queue.enqueue(owner=owner, kind=Kind.OCR, max_attempts=1)
    job.refresh_from_db()
    assert job.state == State.FAILED

    queue.retry(job)

    job.refresh_from_db()
    assert job.state == State.SUCCEEDED
    assert len(attempts) == 2


def test_a_retry_keeps_the_history_and_raises_the_ceiling(owner, handles):
    """A job that failed three times has failed three times, and a client
    reading `attempts` deserves the truth."""
    from jobs import queue
    from jobs.models import Kind

    def handler(job):
        raise queue.JobFailed("wallet.ocr.unreadable")

    handles(Kind.OCR, handler)
    job = queue.enqueue(owner=owner, kind=Kind.OCR, max_attempts=1)
    job.refresh_from_db()

    queue.retry(job)
    job.refresh_from_db()

    assert job.attempts == 2
    assert job.max_attempts == 2


@pytest.mark.parametrize("settled", ["succeeded", "running", "queued", "cancelled"])
def test_only_a_failed_job_can_be_retried(owner, ran, settled):
    from jobs import queue
    from jobs.models import Kind, ProcessingJob

    job = queue.enqueue(owner=owner, kind=Kind.OCR, start=False)
    ProcessingJob.across_accounts.filter(pk=job.pk).update(state=settled)
    job.refresh_from_db()

    with pytest.raises(queue.JobRefused) as refused:
        queue.retry(job)

    assert refused.value.code == "jobs.job.not_retryable"


def test_the_worker_takes_the_oldest_first(owner, ran):
    """So a burst from one account cannot starve another's one request."""
    from jobs import queue
    from jobs.models import Kind, ProcessingJob

    first = queue.enqueue(owner=owner, kind=Kind.OCR, idempotency_key="a", start=False)
    second = queue.enqueue(owner=owner, kind=Kind.OCR, idempotency_key="b", start=False)
    ProcessingJob.across_accounts.filter(pk=first.pk).update(
        requested_at=timezone.now() - timedelta(minutes=5)
    )

    queue.run_next()

    assert [job.pk for job in ran] == [first.pk]


def test_the_worker_says_when_there_is_nothing_to_do(owner):
    from jobs import queue

    assert queue.run_next() is None


# --- the runner seam ------------------------------------------------------


def test_the_default_runner_is_inline(ledger_path):
    from jobs.runner import InlineRunner, runner

    assert isinstance(runner(), InlineRunner)


def test_an_unknown_runner_fails_loudly(ledger_path, settings_override):
    """Rather than falling back. A server running somebody's work somewhere
    other than where it was told to is worse than one that says it cannot.

    The example was `celery` until the Phase 2 close-out wrote it. A name
    nobody will ever implement is the better example anyway: this test is
    about the **unknown** case, and using a name that was merely unbuilt
    meant it stopped testing that the day it was built.
    """
    from jobs.runner import RunnerUnavailable, runner

    with settings_override(LIFEPILOT_JOB_RUNNER="telepathy"):
        with pytest.raises(RunnerUnavailable) as refused:
            runner()

    assert refused.value.code == "jobs.runner.unconfigured"


def test_every_runner_in_the_map_works_or_refuses_with_a_code(ledger_path):
    """What `celery` being absent used to stand for.

    This asserted `"celery" not in PROVIDERS`, because *a name this server
    accepted and then could not honour would lose somebody's work*. It is
    written now, so the principle moves: a configured runner either runs
    the work or raises `RunnerUnavailable` — which `queue.submit` catches,
    leaving the row at `queued` for a worker started later.

    `celery` with no broker is the case that proves it, and it is the
    state a half-configured deployment is in.
    """
    from jobs.runner import PROVIDERS, RunnerUnavailable

    assert sorted(PROVIDERS) == ["celery", "inline", "thread"]

    with pytest.raises(RunnerUnavailable) as refused:
        PROVIDERS["celery"]().submit(1)

    assert refused.value.code == "jobs.runner.unconfigured"


def test_a_runner_that_cannot_be_built_does_not_lose_the_job(
    owner, ran, settings_override
):
    """The row is already stored and queued, so a worker started later
    finds it. A caller who has been told the work was accepted must not
    then see a configuration error."""
    from jobs import queue
    from jobs.models import Kind, State

    with settings_override(LIFEPILOT_JOB_RUNNER="celery"):
        job = queue.enqueue(owner=owner, kind=Kind.OCR)

    job.refresh_from_db()
    assert job.state == State.QUEUED
    assert ran == []


def test_the_thread_runner_really_runs_it(owner, ran, settings_override):
    """Joined rather than slept on: `submit` hands back the thread for
    exactly this reason."""
    from jobs import queue
    from jobs.models import Kind, State
    from jobs.runner import ThreadRunner

    job = queue.enqueue(owner=owner, kind=Kind.OCR, start=False)

    thread = ThreadRunner().submit(job.pk)
    thread.join(timeout=10)

    assert not thread.is_alive()
    job.refresh_from_db()
    assert job.state == State.SUCCEEDED
    assert [seen.pk for seen in ran] == [job.pk]


# --- the registry ---------------------------------------------------------


def test_two_handlers_for_one_kind_is_refused(handles):
    """Whichever won would depend on import order, which is the kind of
    bug that behaves differently under a test runner than under a server."""
    from jobs import registry
    from jobs.models import Kind

    handles(Kind.OCR, lambda job: None)

    with pytest.raises(registry.UnknownKind):
        registry.register(Kind.OCR)(lambda job: None)


def test_registering_the_same_function_twice_is_fine(handles):
    """An idempotent import is not a conflict."""
    from jobs import registry
    from jobs.models import Kind

    def handler(job):
        return None

    handles(Kind.OCR, handler)
    registry.register(Kind.OCR)(handler)


def test_the_handlers_are_registered_by_their_app_and_not_by_a_view():
    """Stage 1 asserted this map was **empty** and said the test was
    expected to be changed by Stage 3. This is that change.

    What it holds now is the property that mattered all along: a handler is
    registered by an `AppConfig.ready()`, not by the HTTP module that
    queues the job — because the **worker** is the process that has to be
    able to run it, and a worker never imports a view.

    *Which* app's `ready()` depends on whose work it is. OCR is the
    wallet's; transcription and minutes are the recorder's, so
    `wallet.apps` and `meetings.apps` register those. Stage 8's sweep
    belongs to no feature — it reads a wallet and a notepad in one pass —
    so `jobs.apps` registers it, which is what that method's docstring
    anticipated from the start.
    """
    from jobs.models import Kind
    from jobs.registry import HANDLERS

    assert Kind.OCR in HANDLERS
    assert HANDLERS[Kind.OCR].__module__ == "wallet.ocr"

    assert Kind.SWEEP in HANDLERS
    assert HANDLERS[Kind.SWEEP].__module__ == "lifepilot_api.sweep_job"

    assert Kind.TRANSCRIPTION in HANDLERS
    assert HANDLERS[Kind.TRANSCRIPTION].__module__ == "meetings.transcribe"

    assert Kind.MINUTES in HANDLERS
    assert HANDLERS[Kind.MINUTES].__module__ == "meetings.draft"

    # Stage 13. An export reads the ledger, the wallet, the notepad, the
    # recorder, the job table and the audit trail, so it owns no feature
    # either — registered by `jobs.apps` beside the sweep, for the reason
    # the sweep is.
    assert Kind.EXPORT in HANDLERS
    assert HANDLERS[Kind.EXPORT].__module__ == "lifepilot_api.export_job"

    # Every kind now has one, which is the first time that has been true.
    # The assertion stays: it is what makes a new `Kind` with no handler
    # fail here rather than in a worker.
    assert set(HANDLERS) == set(Kind.values)


# --- the worker command ---------------------------------------------------


def run_jobs(*args) -> str:
    from io import StringIO

    from django.core.management import call_command

    out = StringIO()
    call_command("run_jobs", *args, stdout=out)
    return out.getvalue()


def test_the_command_drains_the_queue(owner, ran):
    from jobs import queue
    from jobs.models import Kind

    queue.enqueue(owner=owner, kind=Kind.OCR, idempotency_key="a", start=False)
    queue.enqueue(owner=owner, kind=Kind.OCR, idempotency_key="b", start=False)

    output = run_jobs()

    assert "Ran 2 job(s)" in output
    assert len(ran) == 2


def test_the_command_says_when_there_is_nothing_to_do(owner):
    assert "Nothing to do" in run_jobs()


def test_the_command_stops_at_a_limit(owner, ran):
    from jobs import queue
    from jobs.models import Kind

    for key in "abc":
        queue.enqueue(owner=owner, kind=Kind.OCR, idempotency_key=key, start=False)

    run_jobs("--limit", "2")

    assert len(ran) == 2


def test_the_command_reclaims_before_it_runs(owner, ran):
    from jobs import queue
    from jobs.models import Kind, ProcessingJob, State

    job = queue.enqueue(owner=owner, kind=Kind.OCR, start=False)
    queue.claim(job.pk)
    stranded(job, ago=timedelta(hours=2))

    output = run_jobs()

    assert "Returned 1 stranded job(s)" in output
    job.refresh_from_db()
    assert job.state == State.SUCCEEDED


def test_reclaim_only_changes_nothing_else(owner, ran):
    from jobs import queue
    from jobs.models import Kind, State

    queue.enqueue(owner=owner, kind=Kind.OCR, start=False)

    run_jobs("--reclaim-only")

    assert ran == []


def test_the_command_reports_a_failure_without_its_subject(owner, handles):
    """Ids and states. A job's subject is somebody's document, and a
    worker's console is no more a place for that than a log file is."""
    from jobs import queue
    from jobs.models import Kind

    def handler(job):
        raise queue.JobFailed("wallet.ocr.unreadable")

    handles(Kind.OCR, handler)
    queue.enqueue(owner=owner, kind=Kind.OCR, max_attempts=1, start=False)

    output = run_jobs()

    assert "wallet.ocr.unreadable" in output
    assert "failed" in output


# --- every failure is classified ------------------------------------------


#: Every `raise` of a job failure in the product, and which half it is in.
#:
#: Phase 2 Stage 18. The reason this is a table rather than a count is
#: that the *question* is what matters: **would running this handler again
#: change the answer?** A new raise site has to answer it, and a reviewer
#: adding one reads eleven worked examples first.
#:
#: `final` is the default and the large half, which is the right way round
#: — a coded refusal is a statement about the work. The three retryable
#: ones are all the same shape: the `except Exception` around a provider
#: call, where nothing knows what went wrong.
CLASSIFIED = {
    # --- the account is larger than one copy can hold -------------------
    ("backend/lifepilot_api/export_job.py", '"account.export.too_large"'): (
        "final",
        "asking again cannot make the account smaller, so another "
        "attempt is a second read of every row for the same answer. A "
        "human retry stays allowed, which is what somebody would do once "
        "the ceiling is raised (Stage 48). Since Stage 49 it is raised "
        "mid-stream, as the document goes into the store, and the "
        "ceiling it passes is about what `export.build` can assemble "
        "rather than about one envelope",
    ),
    # --- the server cannot do this at all, until somebody configures it --
    ("backend/wallet/ocr.py", "unavailable.code"): (
        "final",
        "no Tesseract: installing it and retrying by hand will work, and "
        "retrying automatically in a minute will not",
    ),
    ("backend/meetings/transcribe.py", "unavailable.code"): (
        "final",
        "no whisper binary — the same shape as OCR's",
    ),
    ("backend/meetings/draft.py", "unavailable.code"): (
        "final",
        "no minutes provider configured",
    ),
    ("backend/wallet/ocr.py", '"wallet.ocr.unstorable"'): (
        "final",
        "no field key, so a reading cannot be kept; a plaintext fallback "
        "is the one thing D112 forbids",
    ),
    ("backend/meetings/transcribe.py", '"meetings.transcript.unstorable"'): (
        "final",
        "no field key, for a transcript (Stage 15)",
    ),
    ("backend/lifepilot_api/export_job.py", "unprotected.code"): (
        "final",
        "no field key, for the copy of everything (Stage 17) — raised "
        "from inside the framed writer, which is the keys being removed "
        "between the check below and the last frame",
    ),
    ("backend/lifepilot_api/export_job.py", "sealed.CannotSeal("): (
        "final",
        "the same refusal asked **before** anything is written or "
        "removed (Stage 49): the framed writer raises from inside a "
        "generator the store is pulling, and Stage 17's rule is that a "
        "server which cannot protect this keeps the copy it had",
    ),
    # --- a statement about this file or this row -------------------------
    ("backend/wallet/ocr.py", "refused.code"): (
        "final",
        "a storage cap, measured now that something opened the file: the "
        "scan will be the same size next time",
    ),
    ("backend/meetings/transcribe.py", "refused.code"): (
        "final",
        "a storage cap, for audio — since Stage 16 that includes the "
        "ninety-minute ceiling measured from the container",
    ),
    ("backend/meetings/transcribe.py", '"meetings.audio.not_stored"'): (
        "final",
        "the bytes never arrived or were swept; the endpoint refuses to "
        "queue this unless they were there, so they are gone",
    ),
    ("backend/meetings/draft.py", '"meetings.minutes.no_transcript"'): (
        "final",
        "no transcript, or no segments in it. Two raise sites, same "
        "sentence and same reason",
    ),
    # --- nobody knows what went wrong -----------------------------------
    ("backend/wallet/ocr.py", '"wallet.ocr.unreadable"'): (
        "retry",
        "the `except Exception` around the reader. The code says a verdict "
        "on the file and the cause is unknown — R70",
    ),
    ("backend/meetings/transcribe.py", '"meetings.transcription.failed"'): (
        "retry",
        "the `except Exception` around the provider",
    ),
    ("backend/meetings/draft.py", '"meetings.minutes.failed"'): (
        "retry",
        "the `except Exception` around the drafter",
    ),
}


# --- a beat says the process is alive, not that the work is moving -------


def test_a_job_that_beats_for_ever_used_to_run_for_ever(owner):
    """The defect, as the measurement that found it.

    Seven days of beating, inside a kind whose window is six hours. Before
    Stage 52 `reclaim_stale` matched no clause for this row at any age,
    and `may_be_retried` is false while a job is running — so the owner
    was told *still working on it*, permanently, with no way to ask again.
    """
    from jobs import queue
    from jobs.models import Kind, State

    job = queue.enqueue(
        owner=owner, kind=Kind.TRANSCRIPTION, target_id=1, start=False
    )
    queue.claim(job.pk)
    wedged(job, running_for=timedelta(days=7))

    # Still true, and still right: its worker is not gone.
    assert queue.reclaim_stale() == 0

    assert queue.end_unending() == 1
    job.refresh_from_db()
    assert job.state == State.FAILED
    assert job.failure_code == queue.STALLED
    assert job.may_be_retried, "the owner cannot ask again"


def test_a_stalled_job_is_not_queued_again(owner, handles):
    """The property that decides the design, and Stage 43's lesson.

    Re-queueing would put a second run beside a handler that is **still
    there** — the provider billed twice, and a failure reported for work
    that succeeded. So it stops at `failed`, and starting again is a
    person's decision.
    """
    from jobs import queue
    from jobs.models import Kind, State

    runs = []
    handles(Kind.OCR, runs.append)

    job = queue.enqueue(owner=owner, kind=Kind.OCR, target_id=2, start=False)
    queue.claim(job.pk)
    wedged(job, running_for=timedelta(hours=3))

    queue.end_unending()
    queue.run_next()

    job.refresh_from_db()
    assert job.state == State.FAILED
    assert runs == [], "the work was started a second time"


def test_a_job_inside_its_window_is_left_alone(owner):
    """So this does not undo Stage 44.

    Five hours of transcription is a long meeting and a slow machine, not
    a wedged worker, and a beating job inside its kind's window is exactly
    what the heartbeat column exists to protect.
    """
    from jobs import queue
    from jobs.models import Kind, State

    job = queue.enqueue(
        owner=owner, kind=Kind.TRANSCRIPTION, target_id=3, start=False
    )
    queue.claim(job.pk)
    wedged(job, running_for=timedelta(hours=5))

    assert queue.end_unending() == 0
    assert queue.reclaim_stale() == 0
    job.refresh_from_db()
    assert job.state == State.RUNNING


def test_each_kind_is_judged_by_its_own_window(owner):
    """OCR of one page and ninety minutes of audio are not the same wait.

    Stage 43's rule, now applied to a beating job as well: three hours is
    past every window except transcription's.
    """
    from jobs import queue
    from jobs.models import Kind, State

    ocr = queue.enqueue(owner=owner, kind=Kind.OCR, target_id=4, start=False)
    audio = queue.enqueue(
        owner=owner, kind=Kind.TRANSCRIPTION, target_id=5, start=False
    )
    for job in (ocr, audio):
        queue.claim(job.pk)
        wedged(job, running_for=timedelta(hours=3))

    assert queue.end_unending() == 1

    ocr.refresh_from_db()
    audio.refresh_from_db()
    assert ocr.state == State.FAILED
    assert audio.state == State.RUNNING


def test_a_silent_overdue_job_is_still_reclaimed_rather_than_stopped(owner):
    """The two sweeps are disjoint, so neither can take the other's row.

    A worker that is gone leaves work nothing will finish, and that is
    safe to run again — which is why it goes back to the queue instead of
    being failed.
    """
    from jobs import queue
    from jobs.models import Kind, State

    job = queue.enqueue(owner=owner, kind=Kind.OCR, target_id=6, start=False)
    queue.claim(job.pk)
    stranded(job, ago=timedelta(hours=3))

    assert queue.end_unending() == 0
    assert queue.reclaim_stale() == 1
    job.refresh_from_db()
    assert job.state == State.QUEUED


def test_a_late_success_still_wins(owner):
    """Because somebody's transcript exists either way.

    The wedged handler may finish eventually. `_succeeded` writes its row
    unconditionally, so the work is recorded rather than thrown away —
    which is deliberate, and the opposite of `touch`, where a late beat
    must not resurrect a settled job.
    """
    from jobs import queue
    from jobs.models import Kind, ProcessingJob, State

    job = queue.enqueue(owner=owner, kind=Kind.OCR, target_id=7, start=False)
    queue.claim(job.pk)
    wedged(job, running_for=timedelta(hours=3))
    queue.end_unending()

    # The handler, finally returning.
    queue._succeeded(ProcessingJob.across_accounts.get(pk=job.pk))

    job.refresh_from_db()
    assert job.state == State.SUCCEEDED
    assert job.failure_code == ""


def test_a_beat_that_arrives_after_the_job_was_stopped_changes_nothing(owner):
    """And the other direction, which `touch` already held.

    The watchdog thread does not know the row was failed, and the next
    beat must not put it back to looking like work in progress.
    """
    from jobs import queue
    from jobs.models import Kind, State

    job = queue.enqueue(owner=owner, kind=Kind.OCR, target_id=8, start=False)
    queue.claim(job.pk)
    wedged(job, running_for=timedelta(hours=3))
    queue.end_unending()

    assert queue.touch(job.pk) is False
    job.refresh_from_db()
    assert job.state == State.FAILED
    assert job.heartbeat_at is None


def test_the_owner_is_told_what_happened_and_may_ask_again(api, owner_email):
    """The end of it, from where the person is standing.

    The whole defect was what a client reads: `running` with
    `may_be_retried` false is *still working on it, and you cannot ask
    again*, and that was permanent. This is the payload for the same job
    after Stage 52.
    """
    from django.contrib.auth import get_user_model
    from jobs import queue
    from jobs.models import Kind

    # The row arrives on first sign-in, so there has to be a request
    # before there is an account to own anything.
    assert api.get("/api/v1/account/").status_code == 200
    owner = get_user_model().objects.get(email=owner_email)

    job = queue.enqueue(
        owner=owner, kind=Kind.TRANSCRIPTION, target_id=9, start=False
    )
    queue.claim(job.pk)
    wedged(job, running_for=timedelta(days=7))
    queue.end_unending()

    seen = api.get(f"/api/v1/jobs/{job.pk}/").json()
    assert seen["state"] == "failed"
    assert seen["may_be_retried"] is True

    # A sentence, never a code (Stage 1's rule), in the language asked
    # for — which matters here because a job is read long after it ran.
    assert "too long" in seen["failure"]
    swahili = api.get(
        f"/api/v1/jobs/{job.pk}/", HTTP_ACCEPT_LANGUAGE="sw"
    ).json()
    assert swahili["failure"] and swahili["failure"] != seen["failure"]

    # And asking again is a real answer rather than a refusal.
    again = api.post(f"/api/v1/jobs/{job.pk}/retry/")
    assert again.status_code in (200, 202), again.json()


#: The same two questions, for the codes **no handler raises**.
#:
#: Phase 2 Stage 52. `CLASSIFIED` is about raise sites: it is keyed on the
#: argument as written, its reverse check fails on a raise that has been
#: deleted, and `test_the_retryable_half_is_the_small_one` holds every
#: retryable entry to naming the `except Exception` it came from. All three
#: of those are true of a handler and none of them is true of
#: `jobs.job.stalled`, which is written by a bulk `UPDATE` in the queue and
#: raised nowhere.
#:
#: Putting them in the same table broke two of those gates, which were
#: right to object — so the queue's codes get their own, two inches away,
#: and `queue.OWN_FAILURES` is what says the table is complete.
OWN_CODES = {
    "jobs.job.failed": (
        "retry",
        "a handler raised something that was not a `JobFailed`, so nobody "
        "knows what went wrong — the one case worth another attempt "
        "(Stage 18)",
    ),
    "jobs.job.stalled": (
        "final",
        "the handler is alive and past the longest its kind may run, so "
        "the queue stops the job rather than running a second copy beside "
        "a live one, which is Stage 43's defect. Final by construction — "
        "`end_unending` does not re-queue — and a human retry is the point "
        "(Stage 52)",
    ),
}


def test_every_code_the_queue_stores_is_classified_and_worded():
    """A gate, for the codes no handler raises.

    `test_every_job_failure_is_classified` reads the **handlers**, so a
    code the queue writes on its own account is invisible to it —
    `jobs.job.stalled` is written by a bulk `UPDATE` and never raised
    anywhere. `queue.OWN_FAILURES` is the registry and `OWN_CODES` the
    table, and this holds every entry to the same two questions as a
    handler's: is another attempt worth making, and can the owner read the
    answer in their own language.

    It also fails on a **stale** table entry, which is the half the
    handlers' gate taught: a code that stopped being written is one
    somebody has to delete rather than leave reading as covered.
    """
    from jobs import queue
    from lifepilot import refusals

    for code in queue.OWN_FAILURES:
        assert code in OWN_CODES, (
            f"the queue can store {code} and nobody has said whether "
            "another attempt would change anything"
        )

        for tongue in ("en", "sw"):
            said = refusals.written(code, tongue)
            assert said, f"{code} has no sentence in {tongue}"

    stale = sorted(set(OWN_CODES) - set(queue.OWN_FAILURES))
    assert stale == [], f"the queue no longer stores these: {stale}"


def test_every_job_failure_is_classified():
    """A gate, in the shape this project uses for a class of mistake.

    Reads the handlers and fails if a `raise JobFailed(...)` or
    `raise JobInterrupted(...)` appears that `CLASSIFIED` does not name.
    So the question *would another attempt change this?* is answered when
    the raise is written, by the person who knows — rather than inherited
    from whichever exception they happened to import.

    Matched on `(file, the argument as written)`, because that is what a
    reader can find again: a line number would be stale within a stage.
    """
    import pathlib
    import re

    root = pathlib.Path(__file__).resolve().parent.parent
    handlers = [
        "backend/wallet/ocr.py",
        "backend/meetings/transcribe.py",
        "backend/meetings/draft.py",
        "backend/lifepilot_api/export_job.py",
        "backend/jobs/sweep_job.py",
    ]

    pattern = re.compile(r"raise (JobFailed|JobInterrupted)\(([^,)]+)")
    found = {}

    for name in handlers:
        path = root / name
        if not path.is_file():
            continue
        for raised, argument in pattern.findall(path.read_text(encoding="utf-8")):
            found[(name, argument.strip())] = (
                "retry" if raised == "JobInterrupted" else "final"
            )

    unclassified = sorted(key for key in found if key not in CLASSIFIED)
    assert unclassified == [], (
        "a job failure nobody has said is worth retrying or not: add it to "
        f"CLASSIFIED with the reason — {unclassified}"
    )

    # And the table has to agree with the code, in both directions: a site
    # whose class changed without its reason being revisited is the other
    # half of the same mistake.
    disagree = {
        key: (found[key], CLASSIFIED[key][0])
        for key in found
        if found[key] != CLASSIFIED[key][0]
    }
    assert disagree == {}, f"the table and the code disagree: {disagree}"

    gone = sorted(key for key in CLASSIFIED if key not in found)
    assert gone == [], f"CLASSIFIED names a raise that is no longer there: {gone}"

    # Every reason is a sentence somebody wrote, not a placeholder.
    for key, (_, why) in CLASSIFIED.items():
        assert len(why) > 20, key


def test_the_retryable_half_is_the_small_one():
    """The rule, as an assertion rather than a paragraph.

    *A failure is retried only when its cause is unknown.* If this ever
    inverts — most failures retryable again — then the default has drifted
    back to hoping, and the export's permanent spinner comes back with it.
    """
    retryable = [key for key, (half, _) in CLASSIFIED.items() if half == "retry"]

    assert len(retryable) < len(CLASSIFIED) / 2
    # All three are the same shape, and that is the point: nothing else in
    # the product fails for a reason it cannot name.
    assert all("except Exception" in why for _, why in (CLASSIFIED[key] for key in retryable))

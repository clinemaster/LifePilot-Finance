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


def test_a_refused_job_records_its_code_and_waits_to_be_tried_again(owner, handles):
    from jobs import queue
    from jobs.models import Kind, State

    def handler(job):
        raise queue.JobFailed("wallet.ocr.unreadable")

    handles(Kind.OCR, handler)
    job = queue.enqueue(owner=owner, kind=Kind.OCR)

    job.refresh_from_db()
    assert job.failure_code == "wallet.ocr.unreadable"
    # Attempts remain, so it is queued rather than failed: a worker will
    # try again, and the client is not told it is over.
    assert job.state == State.QUEUED
    assert job.attempts == 1


def test_a_job_that_runs_out_of_attempts_is_failed(owner, handles):
    from jobs import queue
    from jobs.models import Kind, State

    def handler(job):
        raise queue.JobFailed("wallet.ocr.unreadable")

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
    ProcessingJob.across_accounts.filter(pk=job.pk).update(
        started_at=timezone.now() - timedelta(hours=2)
    )

    assert queue.reclaim_stale() == 1

    job.refresh_from_db()
    assert job.state == State.QUEUED
    assert job.started_at is None
    # The attempt it was on is still counted, so a job stranded over and
    # over runs out of attempts rather than cycling forever.
    assert job.attempts == 1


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
    other than where it was told to is worse than one that says it cannot."""
    from jobs.runner import RunnerUnavailable, runner

    with settings_override(LIFEPILOT_JOB_RUNNER="celery"):
        with pytest.raises(RunnerUnavailable) as refused:
            runner()

    assert refused.value.code == "jobs.runner.unconfigured"


def test_celery_is_absent_rather_than_stubbed(ledger_path):
    """The same decision as `s3` in the storage seam: a name this server
    accepted and then could not honour would lose somebody's work."""
    from jobs.runner import PROVIDERS

    assert "celery" not in PROVIDERS
    assert sorted(PROVIDERS) == ["inline", "thread"]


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
    ProcessingJob.across_accounts.filter(pk=job.pk).update(
        started_at=timezone.now() - timedelta(hours=2)
    )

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

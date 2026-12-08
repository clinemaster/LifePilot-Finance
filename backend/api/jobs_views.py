"""Is it done yet, and what happened if not.

Three endpoints over `jobs.ProcessingJob`, and the reason they exist before
any job does: the directive asks for *"processing status and failure
recovery"*, and the honest way to provide that is one surface that means the
same thing for OCR, transcription, minutes and exports rather than four
status fields on four tables.

## A job is read by its owner and nobody else

`ProcessingJob.objects` has no unscoped accessor, so a view here cannot
accidentally answer about somebody else's work — the query names the owner or
it raises. A job belonging to another account is a **404, never a 403**,
which is the contract's rule everywhere else and the same reasoning: a 403
confirms the row exists.

## Why the failure comes down as a sentence

`failure_code` is a refusal code, so a transcription that failed last night
is read this morning in whatever language the reader has since chosen. The
code itself is not sent, for the reason `API_REFERENCE.md` already gives
about every other refusal: an app that worded these for itself would need to
know every rule the server enforces.

`Retry-After` is set while a job is queued or running, because a client
polling without one picks an interval by guessing.
"""

from __future__ import annotations

from rest_framework import status as http
from rest_framework.response import Response
from rest_framework.views import APIView

from jobs import queue
from jobs.models import Kind, ProcessingJob, State
from lifepilot_api.ownership import UnscopedQuery

from . import language
from .errors import detail, refused
from .views import BadRequest, _int_param

#: What to tell a polling client to wait, in seconds.
#:
#: Long enough not to be a loop, short enough that a scan finishing feels
#: immediate. The app shows a spinner either way; this decides how often it
#: costs a request.
POLL_SECONDS = 3


def payload(job: ProcessingJob, *, tongue: str) -> dict:
    """One job, as a client reads it.

    Ids, states, counts and times — and no subject. What the work is *about*
    is a document or a recording the client already asked for; repeating its
    title here would put content in a payload that exists to carry status.
    """
    return {
        "id": job.pk,
        "kind": job.kind,
        "state": job.state,
        "target_kind": job.target_kind,
        "target_id": job.target_id,
        "attempts": job.attempts,
        "max_attempts": job.max_attempts,
        "is_settled": job.is_settled,
        "may_be_retried": job.may_be_retried,
        # A sentence, in the reader's language, or empty. Never a code.
        "failure": queue.worded_failure(job, tongue),
        "provider": job.provider,
        "cost_units": job.cost_units,
        "requested_at": job.requested_at.isoformat(timespec="seconds"),
        "started_at": (
            job.started_at.isoformat(timespec="seconds") if job.started_at else None
        ),
        "finished_at": (
            job.finished_at.isoformat(timespec="seconds") if job.finished_at else None
        ),
    }


def _with_retry_after(response, job: ProcessingJob):
    """Tell a polling client when to ask again, if asking again is useful."""
    if not job.is_settled:
        response["Retry-After"] = str(POLL_SECONDS)
    return response


def _mine_or_none(request, pk: int) -> ProcessingJob | None:
    return ProcessingJob.objects.owned_by(request.user).filter(pk=pk).first()


class JobList(APIView):
    """`GET /api/v1/jobs/` — what is pending for this account."""

    def get(self, request):
        rows = ProcessingJob.objects.owned_by(request.user)

        state = request.query_params.get("state")
        if state:
            if state not in State.values:
                return refused(
                    request,
                    BadRequest("state", "jobs.state.unknown", state=state),
                )
            rows = rows.filter(state=state)

        kind = request.query_params.get("kind")
        if kind:
            if kind not in Kind.values:
                return refused(
                    request, BadRequest("kind", "jobs.kind.unknown", kind=kind)
                )
            rows = rows.filter(kind=kind)

        target_kind = request.query_params.get("target_kind")
        if target_kind:
            rows = rows.filter(target_kind=target_kind)

        target_id = request.query_params.get("target_id")
        if target_id:
            try:
                rows = rows.filter(target_id=int(target_id))
            except (TypeError, ValueError):
                return refused(
                    request,
                    BadRequest("target_id", "field.invalid"),
                )

        try:
            limit = _int_param(
                request.query_params, "limit", 50, minimum=1, maximum=200
            )
            offset = _int_param(
                request.query_params, "offset", 0, minimum=0, maximum=1_000_000
            )
        except BadRequest as error:
            return refused(request, error)

        total = rows.count()
        page = list(rows.order_by("-requested_at", "-pk")[offset : offset + limit])
        tongue = language.requested(request)

        return Response(
            {
                "count": total,
                "limit": limit,
                "offset": offset,
                "next_offset": (offset + limit) if offset + limit < total else None,
                "results": [payload(job, tongue=tongue) for job in page],
            }
        )


class JobDetail(APIView):
    """`GET /api/v1/jobs/{id}/` — one job."""

    def get(self, request, pk: int):
        job = _mine_or_none(request, pk)
        if job is None:
            return detail(request, "jobs.job.unknown", http.HTTP_404_NOT_FOUND)

        tongue = language.requested(request)
        return _with_retry_after(Response(payload(job, tongue=tongue)), job)


class JobRetry(APIView):
    """`POST /api/v1/jobs/{id}/retry/` — ask for a failed job again."""

    def post(self, request, pk: int):
        job = _mine_or_none(request, pk)
        if job is None:
            return detail(request, "jobs.job.unknown", http.HTTP_404_NOT_FOUND)

        try:
            job = queue.retry(job)
        except queue.JobRefused as error:
            # 409 rather than 400: nothing about the request is malformed,
            # the job is simply not in a state where asking again means
            # anything. The client's remedy is to read the state it has.
            return refused(request, error, status_code=http.HTTP_409_CONFLICT)
        except UnscopedQuery:  # pragma: no cover - defence in depth
            return detail(request, "jobs.job.unknown", http.HTTP_404_NOT_FOUND)

        job.refresh_from_db()
        tongue = language.requested(request)
        return _with_retry_after(Response(payload(job, tongue=tongue)), job)

"""Repeating income and expenses.

Release 2 Phase C. Thin, like the rest: read the body through
`serializers.validated`, call `lifepilot.services`, shape the answer. Every
figure — the next occurrence, how many transactions a schedule has written
— is produced in Python by the engine the reports use (Rule 1), so a
schedule card and a report of the same month cannot disagree.

## Why there is no `next_occurrence` column

The same reason a budget has no `spent` column. A stored next date is
wrong the moment the clock passes it, and a stale financial date is worse
than none. `recurrence.next_after` computes it on every read, which costs
a few date operations and cannot go out of step with the schedule it
describes.

## Generating is a POST, and never a side effect of a GET

`POST /recurring/generate/` is how the app asks for the catch-up when it
opens. It is idempotent — every occurrence carries
`recurrence.occurrence_key` — so a client that retries it writes nothing
twice, and a client that calls it on every launch is doing the right
thing.

It is deliberately **not** attached to the read of a report, however
convenient that would be. A GET that writes is a trap: it makes a refresh
a mutation, it makes a prefetch a mutation, and the first person to
discover it is somebody looking at a figure that changed because they
looked at it.
"""

from __future__ import annotations

from datetime import date as Date

from rest_framework import status as http
from rest_framework.response import Response
from rest_framework.views import APIView

from audit import trail
from audit.models import Event
from lifepilot import categories as catalogue
from lifepilot import currencies, db, models, recurrence, services

from .errors import refusal, refused
from .ledger import ledger
from .serializers import (
    RecurringPatchSerializer,
    RecurringWriteSerializer,
    TransactionSerializer,
    validated,
)
from .views import BadRequest, _date_param

#: What the audit trail calls a schedule.
TARGET = "recurring_schedule"


def _today(params) -> Date:
    """The day the client says it is in, or the server's own.

    `periods.py` states the rule this follows: the app sends the anchor
    date it is showing, because it worked that out on the device where the
    user actually is. Only a caller with nothing to offer falls back to
    the deployment's timezone.

    It matters more here than in a report. A report drawn against the
    wrong day is a figure somebody can re-read tomorrow; a **generation**
    run against the wrong day writes a transaction into the wrong month,
    and a month is the unit every budget in this product is keyed by.
    """
    sent = _date_param(params, "today")
    if sent:
        return Date.fromisoformat(sent)

    from django.utils import timezone

    return timezone.localdate()


def _today_of(request) -> Date:
    """The day this request is about, from wherever the client put it.

    The body first, then the query string. Both, because these are POSTs
    and a POST's anchor date belongs in its body — and because getting
    this wrong is silent: `resume` with the day in the body and a reader
    that only looks at the query string moves the cursor to the
    *server's* today, which skips every occurrence between the resume and
    now. That is what happened before this helper existed, and nothing
    about it looked wrong: a 200, a schedule marked active, and three
    months that would never arrive.
    """
    body = request.data if isinstance(request.data, dict) else {}
    return _today(body if body.get("today") else request.query_params)


def _schedule_payload(view: services.ScheduleView, *, counted: int | None = None) -> dict:
    schedule = view.schedule
    currency = currencies.get(schedule.currency)

    return {
        "id": schedule.id,
        "type": schedule.kind,
        "name": schedule.name,
        "category": schedule.category,
        "category_label": catalogue.label_for(schedule.category, schedule.kind),
        "amount_minor": schedule.amount_minor,
        "currency": currency.code,
        "currency_digits": currency.decimal_digits,
        "frequency": schedule.frequency,
        "interval_days": schedule.interval_days,
        "day_of_month": schedule.day_of_month,
        "day_of_week": schedule.day_of_week,
        "month_of_year": schedule.month_of_year,
        "start_date": schedule.start_date.isoformat(),
        "end_date": schedule.end_date.isoformat() if schedule.end_date else None,
        "status": schedule.status,
        # Whether a generated entry is already a record of money that
        # moved, which is the owner's decision Q6 arriving on the wire.
        "autoconfirm": schedule.autoconfirm,
        # Null when there is none — cancelled, or past the end date — and
        # a date even while paused, because *paused, would next be the
        # 25th* is what somebody needs in order to decide whether to
        # resume it.
        "next_occurrence": (
            view.next_occurrence.isoformat() if view.next_occurrence else None
        ),
        "last_generated_date": (
            schedule.last_generated_date.isoformat()
            if schedule.last_generated_date
            else None
        ),
        "transaction_count": counted,
        "note": schedule.note,
        "created_at": schedule.created_at,
        "updated_at": schedule.updated_at,
    }


def _one(conn, schedule_id: int, *, today: Date, owner_id: int) -> dict | None:
    stored = db.get_recurring_schedule(conn, schedule_id, owner_id=owner_id)
    if stored is None:
        return None
    view = services.ScheduleView(
        schedule=stored,
        next_occurrence=recurrence.next_after(stored, today=today),
    )
    written = db.list_schedule_transactions(
        conn, schedule_id, owner_id=owner_id
    )
    return _schedule_payload(view, counted=len(written))


class RecurringList(APIView):
    """`GET /api/v1/recurring/` and `POST /api/v1/recurring/`."""

    def get(self, request):
        params = request.query_params

        try:
            today = _today(params)
        except (BadRequest, ValueError) as error:
            if isinstance(error, BadRequest):
                return refused(request, error)
            return refusal(request, "today", "date.invalid", value="today")

        wanted = (params.get("status") or "").strip().lower() or None
        if wanted is not None and wanted not in recurrence.STATUSES:
            return refusal(request, "status", "recurring.status.unknown")

        with ledger() as conn:
            views = services.list_schedules(
                conn, today=today, owner_id=request.user.pk, status=wanted
            )
            results = [
                _schedule_payload(
                    view,
                    counted=len(
                        db.list_schedule_transactions(
                            conn, view.schedule.id, owner_id=request.user.pk
                        )
                    ),
                )
                for view in views
            ]

        return Response({"results": results, "schedule_count": len(results)})

    def post(self, request):
        fields = validated(RecurringWriteSerializer, request)

        try:
            today = _today_of(request)
        except (BadRequest, ValueError):
            today = None

        with ledger() as conn:
            # `services` raises `InvalidSchedule` for anything it refuses
            # and the project exception handler turns that into the same
            # field-keyed 400 a serializer would produce, in the language
            # the request asked for.
            schedule = services.create_schedule(
                conn,
                kind=fields["type"],
                name=fields["name"],
                category=fields["category"],
                amount_minor=fields["amount_minor"],
                currency=fields.get("currency") or None,
                frequency=fields["frequency"],
                start_date=fields["start_date"],
                interval_days=fields.get("interval_days"),
                day_of_month=fields.get("day_of_month"),
                day_of_week=fields.get("day_of_week"),
                month_of_year=fields.get("month_of_year"),
                end_date=fields.get("end_date"),
                autoconfirm=fields.get("autoconfirm", False),
                note=fields.get("note") or "",
                today=today,
                owner_id=request.user.pk,
            )
            body = _one(
                conn, schedule.id, today=today or schedule.start_date,
                owner_id=request.user.pk,
            )

        trail.record(
            Event.RECURRING_CREATED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=schedule.id,
        )
        return Response(body, status=http.HTTP_201_CREATED)


class RecurringDetail(APIView):
    """`GET`, `PATCH` and `DELETE /api/v1/recurring/{id}/`."""

    def get(self, request, pk: int):
        try:
            today = _today(request.query_params)
        except (BadRequest, ValueError):
            today = None

        with ledger() as conn:
            body = _one(
                conn, pk, today=today or Date.today(), owner_id=request.user.pk
            )

        if body is None:
            return Response(status=http.HTTP_404_NOT_FOUND)
        return Response(body)

    def patch(self, request, pk: int):
        fields = dict(validated(RecurringPatchSerializer, request, partial=True))

        try:
            today = _today_of(request)
        except (BadRequest, ValueError):
            today = None

        changes = {
            "kind": fields.get("type"),
            "name": fields.get("name"),
            "category": fields.get("category"),
            "amount_minor": fields.get("amount_minor"),
            "currency": fields.get("currency") or None,
            "frequency": fields.get("frequency"),
            "interval_days": fields.get("interval_days"),
            "day_of_month": fields.get("day_of_month"),
            "day_of_week": fields.get("day_of_week"),
            "month_of_year": fields.get("month_of_year"),
            "start_date": fields.get("start_date"),
            "autoconfirm": fields.get("autoconfirm"),
            "note": fields.get("note"),
        }
        # Sent explicitly as null, which is how an open-ended schedule is
        # restored. Absent means "leave it", and the two cannot be told
        # apart from `validated_data` alone.
        if "end_date" in request.data:
            changes["end_date"] = fields.get("end_date")

        with ledger() as conn:
            edited = services.replace_schedule(
                conn, pk, owner_id=request.user.pk, today=today, **changes
            )
            if edited is None:
                return Response(status=http.HTTP_404_NOT_FOUND)
            body = _one(
                conn, pk, today=today or edited.start_date, owner_id=request.user.pk
            )

        trail.record(
            Event.RECURRING_UPDATED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=pk,
        )
        return Response(body)

    def delete(self, request, pk: int):
        """Cancel it. **Nothing is deleted.**

        The directive requires that transactions already generated survive
        a schedule being cancelled, and a row that is gone cannot explain
        where its transactions came from — so `DELETE` means *stop*, the
        row stays, and the response is the cancelled schedule rather than
        a 204. A client that wanted the row gone would be asking for a
        ledger full of entries nothing accounts for.
        """
        try:
            today = _today_of(request)
        except (BadRequest, ValueError):
            today = Date.today()

        with ledger() as conn:
            stopped = services.set_schedule_status(
                conn,
                pk,
                status=recurrence.CANCELLED,
                today=today,
                owner_id=request.user.pk,
            )
            if stopped is None:
                return Response(status=http.HTTP_404_NOT_FOUND)
            body = _one(conn, pk, today=today, owner_id=request.user.pk)

        trail.record(
            Event.RECURRING_CANCELLED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=pk,
        )
        return Response(body)


class RecurringPause(APIView):
    """`POST /api/v1/recurring/{id}/pause/`."""

    status_wanted = recurrence.PAUSED

    def post(self, request, pk: int):
        try:
            today = _today_of(request)
        except (BadRequest, ValueError):
            today = Date.today()

        with ledger() as conn:
            changed = services.set_schedule_status(
                conn,
                pk,
                status=self.status_wanted,
                today=today,
                owner_id=request.user.pk,
            )
            if changed is None:
                return Response(status=http.HTTP_404_NOT_FOUND)
            body = _one(conn, pk, today=today, owner_id=request.user.pk)

        trail.record(
            Event.RECURRING_UPDATED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=pk,
        )
        return Response(body)


class RecurringResume(RecurringPause):
    """`POST /api/v1/recurring/{id}/resume/`.

    The same shape as pausing and emphatically not the same work:
    `services.set_schedule_status` moves the cursor to the day before
    today, so the occurrences that fell due while it was paused produce
    nothing. Resuming a **cancelled** schedule is refused by name — it is
    over, and starting again is a new schedule with a start date somebody
    chose on purpose.
    """

    status_wanted = recurrence.ACTIVE


class RecurringGenerate(APIView):
    """`POST /api/v1/recurring/generate/` — the catch-up.

    What the app calls as it opens. Idempotent, bounded, and the only
    thing in this product that writes a transaction nobody typed.

    The response says what was written **per schedule**, because that is
    what a client needs in order to say *three entries for House rent were
    recorded, confirm them* — and `more` says a remainder is owed, which a
    caller that swallows is the risk R100 names.
    """

    def post(self, request):
        try:
            today = _today_of(request)
        except (BadRequest, ValueError):
            return refusal(request, "today", "date.invalid", value="today")

        with ledger() as conn:
            produced = services.generate_due(
                conn, today=today, owner_id=request.user.pk
            )
            results = [
                {
                    "schedule_id": one.schedule_id,
                    "name": one.name,
                    "type": one.kind,
                    "created_count": len(one),
                    "transaction_ids": [tx.id for tx in one.transactions],
                    "carried_to": (
                        one.carried_to.isoformat() if one.carried_to else None
                    ),
                    "more": one.more,
                }
                for one in produced.results
            ]

        if produced.count:
            trail.record(
                Event.RECURRING_GENERATED,
                user_id=request.user.pk,
                target_kind=TARGET,
            )

        return Response(
            {
                "results": results,
                "created_count": produced.count,
                "more": produced.more,
                "today": today.isoformat(),
            }
        )


class TransactionConfirm(APIView):
    """`POST /api/v1/transactions/{id}/confirm/`.

    Says that money actually moved. The body may carry
    `confirmed: false` to put a transaction back, because the directive
    asks that users be able to *"update their status accordingly"* — which
    is two directions rather than one, and a confirmation somebody made by
    mistake has to be undoable.
    """

    def post(self, request, pk: int):
        data = request.data if isinstance(request.data, dict) else {}
        confirmed = data.get("confirmed", True)
        if not isinstance(confirmed, bool):
            return refusal(request, "confirmed", "transaction.status.invalid")

        wanted = models.CONFIRMED if confirmed else models.SCHEDULED

        with ledger() as conn:
            changed = services.set_transaction_status(
                conn, pk, status=wanted, owner_id=request.user.pk
            )
            if changed is None:
                return Response(status=http.HTTP_404_NOT_FOUND)
            body = TransactionSerializer.represent(changed)

        # Two calls rather than one with a conditional expression, which
        # is not a style preference: `tests/test_audit.py` reads the
        # source for the event each site records, and an `ast.IfExp` in
        # the first argument is invisible to it -- so one of these two
        # events would have read as declared-but-never-written. The same
        # rule `phrases.py` already states about codes: *spell it out
        # literally at the call site, because a value assembled at
        # runtime is invisible to the test that reads the source.*
        if confirmed:
            trail.record(
                Event.TRANSACTION_CONFIRMED,
                user_id=request.user.pk,
                target_kind="transaction",
                target_id=pk,
            )
        else:
            trail.record(
                Event.TRANSACTION_UNCONFIRMED,
                user_id=request.user.pk,
                target_kind="transaction",
                target_id=pk,
            )
        return Response(body)


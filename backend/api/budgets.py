"""Budgets.

Thin, like the rest: parse, call `lifepilot.services`, shape the answer.
Every figure — spent, remaining, the share of the limit used, the status —
is measured in Python from the same engine the reports use, so a budget
card and a report of the same month cannot disagree.

## Why there is no `spent` column anywhere

A budget is a plan. What was spent against it is a property of the
transactions, and a stored total would be wrong the moment one was
recorded, edited, recategorised or deleted. Measuring on read means a
transaction change needs no budget bookkeeping at all — the next read
simply tells the truth.
"""

from __future__ import annotations

from datetime import date as Date

from rest_framework import status as http
from rest_framework.response import Response
from rest_framework.views import APIView

from lifepilot import budgets as plans
from lifepilot import categories as catalogue
from lifepilot import currencies, periods, services
from lifepilot.money import percent

from .errors import detail, refusal, refused
from .ledger import ledger
from .views import BadRequest, _date_param

#: Statuses a client may filter by.
STATUSES = (plans.ON_TRACK, plans.APPROACHING, plans.NEAR_LIMIT, plans.OVER)


def _month_param(params, *, today: Date) -> tuple[int, int]:
    """The month a request is about, as (year, month).

    Accepts `month=2026-11`, or `year=` and `month=` separately, or
    neither — in which case it is the month the client says it is in.
    """
    raw = (params.get("month") or "").strip()
    year_raw = (params.get("year") or "").strip()

    if raw and "-" in raw:
        try:
            year_text, month_text = raw.split("-")
            return int(year_text), _valid_month_number(int(month_text))
        except (ValueError, TypeError):
            raise BadRequest("month", "month.format") from None

    if raw or year_raw:
        try:
            year = int(year_raw) if year_raw else today.year
            number = _valid_month_number(int(raw)) if raw else today.month
        except (ValueError, TypeError):
            raise BadRequest("month", "month.format") from None
        return year, number

    return today.year, today.month


def _valid_month_number(number: int) -> int:
    if not 1 <= number <= 12:
        raise BadRequest("month", "budget.month.unknown", number=number)
    return number


def _today(params) -> Date:
    sent = _date_param(params, "today")
    if sent:
        return Date.fromisoformat(sent)

    from django.utils import timezone

    return timezone.localdate()


def _currency_param(params) -> str | None:
    code = (params.get("currency") or "").strip().upper() or None
    if code is not None and not currencies.is_supported(code):
        raise BadRequest("currency", "currency.unsupported", code=code)
    return code


def _progress(progress, *, year: int, month: int) -> dict:
    """One budget, with how it is going.

    Amounts are integer minor units, as everywhere else in this API —
    not decimal strings. The reasoning is in `API_REFERENCE.md`: a JSON
    number is a double in most parsers, and a decimal string makes every
    client parse money by hand.

    `utilization` is the share of the limit used, 0..1, uncapped: a
    budget of 100,000 with 150,000 against it reports 1.5, because
    rounding that to 1.0 would hide the overspend this feature exists to
    surface. `utilization_percent` is the same figure rounded, for
    clients that want it ready to print.
    """
    plan = progress.plan
    currency = currencies.get(plan.currency)
    window = periods.resolve(periods.MONTH, anchor=Date(year, month, 1))

    return {
        "id": plan.id,
        "budget_type": plan.kind,
        "category": plan.category,
        "category_label": (
            catalogue.label_for(plan.category, catalogue.EXPENSE)
            if plan.category
            else None
        ),
        "name": (
            "Overall budget"
            if plan.is_overall
            else catalogue.label_for(plan.category, catalogue.EXPENSE)
        ),
        "amount_minor": plan.amount,
        "spent_minor": progress.spent,
        # Negative once the limit is passed. The sign is the point.
        "remaining_minor": progress.remaining,
        "overspend_minor": progress.overspend,
        "utilization": progress.ratio,
        "utilization_percent": percent(progress.ratio),
        "status": progress.status,
        "currency": currency.code,
        "currency_digits": currency.decimal_digits,
        "period_type": plan.period,
        "month": plan.month or f"{year:04d}-{month:02d}",
        "period_start": window.start.isoformat(),
        "period_end": window.end.isoformat(),
        # True for a standing budget — one written without a month, which
        # applies to every month until it is changed. The CLI sets these.
        "is_recurring": plan.is_recurring,
        "transaction_count": progress.transaction_count,
        "note": plan.note,
        "created_at": plan.created_at,
        "updated_at": plan.updated_at,
    }


def _board_payload(board, *, counts: dict | None = None) -> dict:
    currency = currencies.get(board.currency)
    window = periods.resolve(periods.MONTH, anchor=Date(board.year, board.month, 1))

    everything = ([board.overall] if board.overall else []) + board.categories

    payload = {
        "period": {
            "month": plans.month_key(board.year, board.month),
            "from": window.start.isoformat(),
            "to": window.end.isoformat(),
        },
        "currency": currency.code,
        "currency_digits": currency.decimal_digits,
        "overall": _progress(board.overall, year=board.year, month=board.month)
        if board.overall
        else None,
        "results": [
            _progress(progress, year=board.year, month=board.month)
            for progress in board.categories
        ],
        "total_budgeted_minor": board.total_budgeted,
        "total_spent_minor": board.total_spent,
        # Against the overall limit where there is one, and against the
        # category budgets otherwise: those are the two things "how much
        # of my budget is left" can mean, and which one applies is
        # decided here rather than by each client.
        "total_remaining_minor": board.total_remaining,
        "utilization": board.ratio,
        "utilization_percent": percent(board.ratio),
        # Spending in categories with no budget. Without it a list of
        # category budgets that adds up to less than the month's spending
        # looks broken, and unbudgeted spending is the thing people most
        # often did not realise was happening.
        "unbudgeted_spending_minor": board.unbudgeted_spending,
        "budget_count": len(everything),
    }

    if counts is not None:
        payload["counts"] = counts

    return payload


def _write_fields(request) -> dict:
    """What a client may send. Nothing is coerced silently."""
    data = request.data if isinstance(request.data, dict) else {}

    amount = data.get("amount_minor")
    if isinstance(amount, bool) or isinstance(amount, float):
        raise BadRequest("amount_minor", "amount.not_whole")
    if isinstance(amount, str):
        try:
            amount = int(amount)
        except ValueError:
            raise BadRequest("amount_minor", "amount.not_number") from None

    return {
        "kind": (data.get("budget_type") or "").strip().lower() or None,
        "amount_minor": amount,
        "currency": data.get("currency"),
        "category": data.get("category"),
        "month": data.get("month"),
        "note": data.get("note"),
    }


class BudgetList(APIView):
    """`GET /api/v1/budgets/` and `POST /api/v1/budgets/`."""

    def get(self, request):
        params = request.query_params

        try:
            today = _today(params)
            year, month = _month_param(params, today=today)
            currency = _currency_param(params)
        except BadRequest as error:
            return refused(request, error)

        wanted_status = (params.get("status") or "").strip().lower() or None
        if wanted_status is not None and wanted_status not in STATUSES:
            return refusal(request, "status", "status.unknown", status=wanted_status)

        kind = (params.get("budget_type") or "").strip().lower() or None
        if kind is not None and kind not in plans.KINDS:
            return refusal(request, "budget_type", "budget.type.unknown", kind=kind)

        category = (params.get("category") or "").strip().lower() or None

        with ledger() as conn:
            board = services.budget_board(conn, year=year, month=month, currency=currency,
                                          owner_id=request.user.pk)
            payload = _board_payload(board)

        results = payload["results"]
        if payload["overall"] is not None:
            # The overall budget is in the list as well as called out on
            # its own: a client filtering by status wants every budget
            # that matches, and one of them may be the overall one.
            results = [payload["overall"], *results]

        if kind is not None:
            results = [row for row in results if row["budget_type"] == kind]
        if category is not None:
            results = [row for row in results if row["category"] == category]
        if wanted_status is not None:
            results = [row for row in results if row["status"] == wanted_status]

        payload["results"] = results
        payload["budget_count"] = len(results)
        return Response(payload)

    def post(self, request):
        try:
            fields = _write_fields(request)
        except BadRequest as error:
            return refused(request, error)

        with ledger() as conn:
            # services raises InvalidBudget for anything it refuses; the
            # project exception handler turns that into the same
            # field-keyed 400 a serializer would produce.
            plan = services.create_budget(conn,
                kind=fields["kind"] or "",
                amount_minor=fields["amount_minor"],
                currency=fields["currency"],
                category=fields["category"],
                month=fields["month"],
                note=fields["note"] or "", owner_id=request.user.pk)

            year, month = _plan_month(plan, request)
            board = services.budget_board(conn, year=year, month=month, currency=plan.currency,
                                          owner_id=request.user.pk)
            body = _one_of(board, plan.id, year=year, month=month)

        return Response(body, status=http.HTTP_201_CREATED)


def _plan_month(plan, request) -> tuple[int, int]:
    """Which month to measure a stored plan against.

    Its own month, when it has one. A standing budget has none, so it is
    measured against the month the client is looking at.
    """
    if plan.month:
        year_text, month_text = plan.month.split("-")
        return int(year_text), int(month_text)

    today = _today(request.query_params)
    return today.year, today.month


def _one_of(board, plan_id: int, *, year: int, month: int) -> dict:
    """One budget's payload, measured on the board it belongs to."""
    everything = ([board.overall] if board.overall else []) + board.categories

    for progress in everything:
        if progress.plan.id == plan_id:
            return _progress(progress, year=year, month=month)

    # Reachable when a plan exists but is not in force for this month —
    # a budget written for December, read in November. It still has an
    # amount and a period; it simply has nothing spent against it yet.
    return {}


class BudgetDetail(APIView):
    """`GET`, `PATCH` and `DELETE` on `/api/v1/budgets/{id}/`."""

    def get(self, request, pk: int):
        with ledger() as conn:
            from lifepilot import db

            plan = db.get_budget_plan(conn, pk, owner_id=request.user.pk)
            if plan is None:
                return detail(request, "not_found", http.HTTP_404_NOT_FOUND)

            year, month = _plan_month(plan, request)
            board = services.budget_board(conn, year=year, month=month, currency=plan.currency,
                                          owner_id=request.user.pk)
            body = _one_of(board, pk, year=year, month=month)

        if not body:
            # In force for a month other than the one being measured.
            # Reported as the plan it is, with nothing spent.
            body = _progress(
                plans.BudgetProgress(plan=plan, spent=0, transaction_count=0),
                year=year,
                month=month,
            )

        return Response(body)

    def patch(self, request, pk: int):
        try:
            fields = _write_fields(request)
        except BadRequest as error:
            return refused(request, error)

        sent = request.data if isinstance(request.data, dict) else {}
        if not sent:
            return refusal(request, "non_field_errors", "nothing_to_change")

        with ledger() as conn:
            updated = services.replace_budget(conn,
                pk,
                kind=fields["kind"] if "budget_type" in sent else None,
                amount_minor=fields["amount_minor"] if "amount_minor" in sent else None,
                currency=fields["currency"] if "currency" in sent else None,
                category=fields["category"] if "category" in sent else None,
                month=fields["month"] if "month" in sent else None,
                note=fields["note"] if "note" in sent else None, owner_id=request.user.pk)
            if updated is None:
                return detail(request, "not_found", http.HTTP_404_NOT_FOUND)

            year, month = _plan_month(updated, request)
            board = services.budget_board(conn, year=year, month=month, currency=updated.currency,
                                          owner_id=request.user.pk)
            body = _one_of(board, pk, year=year, month=month)

        return Response(body)

    def delete(self, request, pk: int):
        with ledger() as conn:
            if not services.remove_budget(conn, pk, owner_id=request.user.pk):
                return detail(request, "not_found", http.HTTP_404_NOT_FOUND)
        return Response(status=http.HTTP_204_NO_CONTENT)


class BudgetSummary(APIView):
    """`GET /api/v1/budgets/summary/` — the month's board, counted.

    What the Budgets screen and the dashboard card both read: the overall
    budget, the category budgets in the order they need attention, the
    totals, and how many budgets are in each state.
    """

    def get(self, request):
        params = request.query_params

        try:
            today = _today(params)
            year, month = _month_param(params, today=today)
            currency = _currency_param(params)
        except BadRequest as error:
            return refused(request, error)

        with ledger() as conn:
            summary = services.budget_summary(conn, year=year, month=month, currency=currency,
                                              owner_id=request.user.pk)
            return Response(
                _board_payload(summary["board"], counts=summary["counts"])
            )


class FinanceCounts(APIView):
    """`GET /api/v1/finance/counts/` — two integers, and nothing else.

    The Finance hub puts *"6 budgets this month"* under one row and
    *"3 goals"* under another. It had no way to ask for that, so it read
    `budgets/summary/` and `savings-goals/summary/` and counted what came
    back — two boards built and measured, 1.2 KB across the wire, for two
    numbers.

    Measured on 2026-12-29: both were fetched twice on a cold start, once
    by the dashboard composing its preview cards and again by the hub
    seconds later. In-flight sharing cannot collapse those — they are
    sequential, by two screens that want different things from the same
    URL — so the fix is to stop asking the expensive question.

    Takes the same `month=` and `today=` as `budgets/summary/`, because it
    answers about the same month and a client that can build one URL can
    build this one.
    """

    def get(self, request):
        params = request.query_params

        try:
            today = _today(params)
            year, month = _month_param(params, today=today)
        except BadRequest as error:
            return refused(request, error)

        with ledger() as conn:
            return Response(
                services.finance_counts(
                    conn, year=year, month=month, owner_id=request.user.pk
                )
            )


class BudgetMonths(APIView):
    """`GET /api/v1/budgets/months/` — months that have budgets written.

    For a history view: which months there is something to look back at.
    Standing budgets are not listed, because they apply to every month
    and naming them would mean naming all of them.
    """

    def get(self, request):
        from lifepilot import db

        with ledger() as conn:
            return Response({"results": db.budget_months(conn, owner_id=request.user.pk)})

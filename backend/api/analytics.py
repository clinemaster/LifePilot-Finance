"""The dashboard and the reports.

Thin, like `views.py`: parse the window, call `lifepilot.services`, shape
the answer. Every figure below was computed in Python by the one financial
engine — nothing here adds, divides or ranks anything.

## Why there are five endpoints and not nine

The brief suggests a path per period: daily, weekly, monthly, annual,
custom. Four of those differ only in where the window's edges fall, which
is a parameter, not an endpoint — and five paths returning the same shape
is five places to change when the shape changes. So `/reports/summary/`
takes `period=day|week|month|year|custom` and answers all of them.

The ones that do have their own path return genuinely different shapes:
`/reports/annual/` carries twelve months and the year's superlatives,
`/reports/comparison/` carries two windows and the movement between them,
`/reports/categories/` is the drill-down on its own, and `/reports/years/`
answers "which years have anything in them" for a year picker.
"""

from __future__ import annotations

from datetime import date as Date

from rest_framework import status
from rest_framework.response import Response
from rest_framework.views import APIView

from lifepilot import categories as category_catalogue
from lifepilot import currencies, periods, reports, services

from .ledger import ledger
from .serializers import TransactionSerializer
from .views import BadRequest, _date_param

#: How many recent transactions the dashboard shows. Matches the card.
RECENT_COUNT = 5


def _today(params) -> Date:
    """What "now" is, for deciding what has already happened.

    The client sends the date it is showing, because it is the one on the
    device where the user actually is: a phone in Dar es Salaam at 01:00
    on the 1st is in a different month from a server in UTC, and the
    server has no way to know which. Absent that, the server's configured
    timezone decides — a deployment setting, documented, rather than a
    guess.
    """
    sent = _date_param(params, "today")
    if sent:
        return Date.fromisoformat(sent)

    from django.utils import timezone

    return timezone.localdate()


def _window(params, *, default_kind: str = periods.MONTH):
    """The window a request is asking about."""
    kind = (params.get("period") or default_kind).strip().lower()
    if kind not in periods.KINDS:
        raise BadRequest(
            "period", f"Unknown period: {kind}. Try one of: {', '.join(periods.KINDS)}."
        )

    anchor_raw = _date_param(params, "anchor") or _date_param(params, "date")
    start_raw = _date_param(params, "from")
    end_raw = _date_param(params, "to")

    try:
        return periods.resolve(
            kind,
            anchor=Date.fromisoformat(anchor_raw) if anchor_raw else None,
            start=Date.fromisoformat(start_raw) if start_raw else None,
            end=Date.fromisoformat(end_raw) if end_raw else None,
            today=_today(params),
        )
    except periods.InvalidPeriod as error:
        raise BadRequest(error.field, error.message) from None


def _currency_param(params) -> str | None:
    code = (params.get("currency") or "").strip().upper() or None
    if code is not None and not currencies.is_supported(code):
        raise BadRequest("currency", f"Unsupported currency: {code}.")
    return code


def _year_param(params, name: str) -> int:
    raw = (params.get(name) or "").strip()
    if not raw:
        raise BadRequest(name, f"{name} is required.")
    try:
        year = int(raw[:4])
    except ValueError:
        raise BadRequest(name, f"{name} must be a year, e.g. 2026.") from None
    if not 1900 <= year <= 2200:
        raise BadRequest(name, f"{year} is not a year this holds records for.")
    return year


# --- shaping --------------------------------------------------------------


def _totals(totals) -> dict:
    return {
        "currency": totals.currency,
        "income_minor": totals.income,
        "expense_minor": totals.expense,
        # Income minus expenses, computed on the server. A movement, not a
        # balance: LifePilot records what the user tells it and is not
        # connected to any account, so it cannot know what anyone holds.
        "net_minor": totals.net,
        "count": totals.count,
    }


def _point(point) -> dict:
    """One trend column.

    Nulls rather than zeros for a bucket with nothing in it. A Thursday
    that has not arrived is not a day on which nothing was spent, and a
    chart that draws it as zero states something untrue; the app renders
    null as a break in the line.
    """
    return {
        "from": point.start.isoformat(),
        "to": point.end.isoformat(),
        "month": point.month_of_year,
        "income_minor": point.totals.income if point.totals else None,
        "expense_minor": point.totals.expense if point.totals else None,
        "count": point.totals.count if point.totals else None,
    }


def _category(share, *, kind: str = category_catalogue.EXPENSE) -> dict:
    return {
        "category": share.category,
        "label": category_catalogue.label_for(share.category, kind),
        "amount_minor": share.amount,
        # 0..1. Already divided by the period's total, here, where a zero
        # total means an empty list rather than a division by zero.
        "share": share.share,
        "count": share.count,
        "rank": share.rank,
    }


def _change(change) -> dict:
    return {
        "key": change.key,
        "earlier_minor": change.earlier,
        "later_minor": change.later,
        "delta_minor": change.delta,
        # Null where a percentage would mislead: a zero baseline has no
        # "up 100%", and a negative one has no meaningful ratio.
        "percent_change": change.percent,
    }


def _report(report) -> dict:
    currency = currencies.get(report.currency)

    return {
        "period": report.period.as_dict(),
        "currency": currency.code,
        "currency_digits": currency.decimal_digits,
        "other_currencies": report.currencies,
        "is_in_progress": report.is_in_progress,
        "totals": _totals(report.totals),
        "previous": _totals(report.previous) if report.previous else None,
        "categories": [_category(c) for c in report.categories],
        "points": [_point(p) for p in report.points],
        "metrics": report.metrics,
    }


# --- endpoints ------------------------------------------------------------


class DashboardSummary(APIView):
    """`GET /api/v1/dashboard/summary/`.

    One request for the whole screen. The figures are for the selected
    period; the recent list deliberately is not — "recent activity" means
    recent, and someone switching to the year view is not asking to see
    January again.
    """

    def get(self, request):
        try:
            window = _window(request.query_params)
            currency = _currency_param(request.query_params)
            today = _today(request.query_params)
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=status.HTTP_400_BAD_REQUEST
            )

        with ledger() as conn:
            answer = services.dashboard_summary(
                conn, window, currency=currency, today=today, recent=RECENT_COUNT
            )

            return Response(
                {
                    **_report(answer["report"]),
                    "recent": [
                        TransactionSerializer.represent(tx) for tx in answer["recent"]
                    ],
                }
            )


class ReportSummary(APIView):
    """`GET /api/v1/reports/summary/` — any period, one shape."""

    def get(self, request):
        try:
            window = _window(request.query_params)
            currency = _currency_param(request.query_params)
            today = _today(request.query_params)
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=status.HTTP_400_BAD_REQUEST
            )

        with ledger() as conn:
            report = services.period_report(
                conn, window, currency=currency, today=today
            )
            return Response({
                **_report(report),
                "previous_period": periods.previous(window).as_dict(),
            })


class AnnualReport(APIView):
    """`GET /api/v1/reports/annual/?year=2026`."""

    def get(self, request):
        try:
            year = _year_param(request.query_params, "year")
            currency = _currency_param(request.query_params)
            today = _today(request.query_params)
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=status.HTTP_400_BAD_REQUEST
            )

        with ledger() as conn:
            report = services.annual_report(
                conn, year, currency=currency, today=today
            )
            currency_info = currencies.get(report.currency)

            return Response(
                {
                    "year": report.year,
                    "currency": currency_info.code,
                    "currency_digits": currency_info.decimal_digits,
                    "other_currencies": report.currencies,
                    "is_in_progress": report.is_in_progress,
                    "totals": _totals(report.totals),
                    "previous": _totals(report.previous) if report.previous else None,
                    # Twelve entries, January to December, always. A month
                    # with no records is null — not absent — so a chart
                    # always has twelve slots and they line up with their
                    # names.
                    "months": [
                        _totals(month) if month is not None else None
                        for month in report.months
                    ],
                    "categories": [_category(c) for c in report.categories],
                    "metrics": report.metrics,
                }
            )


class ReportComparison(APIView):
    """`GET /api/v1/reports/comparison/?earlier=2025&later=2026`.

    Years by default, because that is what the comparison screen offers.
    `period=month` with `earlier=2026-10&later=2026-11` compares months
    instead; the arithmetic is the same and so is the shape.
    """

    def get(self, request):
        params = request.query_params
        kind = (params.get("period") or periods.YEAR).strip().lower()

        try:
            currency = _currency_param(params)
            today = _today(params)

            if kind == periods.YEAR:
                earlier = periods.resolve(
                    periods.YEAR, anchor=Date(_year_param(params, "earlier"), 1, 1)
                )
                later = periods.resolve(
                    periods.YEAR, anchor=Date(_year_param(params, "later"), 1, 1)
                )
            elif kind in (periods.MONTH, periods.WEEK, periods.DAY):
                earlier_on = _date_param(params, "earlier")
                later_on = _date_param(params, "later")
                if not earlier_on or not later_on:
                    raise BadRequest(
                        "earlier", "Comparing needs two dates, one in each window."
                    )
                earlier = periods.resolve(
                    kind, anchor=Date.fromisoformat(earlier_on), today=today
                )
                later = periods.resolve(
                    kind, anchor=Date.fromisoformat(later_on), today=today
                )
            else:
                raise BadRequest("period", f"Cannot compare by {kind}.")
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=status.HTTP_400_BAD_REQUEST
            )
        except periods.InvalidPeriod as error:
            return Response(
                {error.field: [error.message]}, status=status.HTTP_400_BAD_REQUEST
            )

        with ledger() as conn:
            comparison = services.compare(
                conn, earlier, later, currency=currency, today=today
            )
            currency_info = currencies.get(comparison.currency)

            ranked = sorted(
                comparison.categories.values(),
                key=lambda change: max(abs(change.earlier), abs(change.later)),
                reverse=True,
            )

            return Response(
                {
                    "currency": currency_info.code,
                    "currency_digits": currency_info.decimal_digits,
                    "earlier": {
                        "period": comparison.earlier.as_dict(),
                        "totals": _totals(comparison.earlier_totals),
                        "is_complete": comparison.earlier_is_complete,
                    },
                    "later": {
                        "period": comparison.later.as_dict(),
                        "totals": _totals(comparison.later_totals),
                        "is_complete": comparison.later_is_complete,
                    },
                    "lines": [_change(line) for line in comparison.lines],
                    "categories": [
                        {
                            "category": change.key,
                            "label": category_catalogue.label_for(
                                change.key, category_catalogue.EXPENSE
                            ),
                            "earlier_minor": change.earlier,
                            "later_minor": change.later,
                            "delta_minor": change.delta,
                            "percent_change": change.percent,
                        }
                        for change in ranked
                    ],
                }
            )


class CategoryBreakdown(APIView):
    """`GET /api/v1/reports/categories/` — the drill-down on its own.

    The same analysis `/reports/summary/` carries, without the trend and
    the metrics, for a screen that only wants where the money went.
    """

    def get(self, request):
        try:
            window = _window(request.query_params)
            currency = _currency_param(request.query_params)
            today = _today(request.query_params)
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=status.HTTP_400_BAD_REQUEST
            )

        with ledger() as conn:
            report = services.period_report(
                conn, window, currency=currency, today=today, with_previous=False
            )
            currency_info = currencies.get(report.currency)

            return Response(
                {
                    "period": report.period.as_dict(),
                    "currency": currency_info.code,
                    "currency_digits": currency_info.decimal_digits,
                    "other_currencies": report.currencies,
                    "totals": _totals(report.totals),
                    "categories": [_category(c) for c in report.categories],
                }
            )


class ReportYears(APIView):
    """`GET /api/v1/reports/years/` — the years that hold records.

    So a year picker offers years with something in them rather than a
    free range in which a user can select two empty ones and conclude the
    feature is broken.
    """

    def get(self, request):
        try:
            currency = _currency_param(request.query_params)
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=status.HTTP_400_BAD_REQUEST
            )

        with ledger() as conn:
            return Response(
                {"results": reports.available_years(conn, currency=currency)}
            )

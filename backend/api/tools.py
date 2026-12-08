"""The figures the assistant is allowed to quote.

## One calculation path, not a second opinion

Every tool here delegates to `lifepilot.services` — the same functions
the dashboard, the reports, the budgets and the goals screens read. None
of them computes a total of its own.

That is the point. An assistant with its own arithmetic is a second
opinion about someone's money, and the first time it disagreed with the
Reports screen the user would be right to stop trusting both. Here, if
the assistant says 637,000 then Reports says 637,000, because it is the
same query.

## What a tool returns

A plain dict of already-calculated figures, plus `figures` — the set of
formatted amounts it produced. That set is what a model provider's prose
is checked against before anyone sees it, so a model cannot state an
amount the ledger did not produce. It is the difference between a model
that words an answer and a model that invents one.

## Only what the question needs

Tools are selected by intent. A question about savings does not fetch
the year's transactions, and nothing ever sends a transaction history to
a provider — a tool returns totals, shares and a handful of named
largest expenses, which is what answering actually requires.
"""

from __future__ import annotations

from datetime import date as Date

from lifepilot import assistant as brain
from lifepilot import categories as catalogue
from lifepilot import currencies, periods, services

#: How many of anything a tool will name. Enough to answer "what are my
#: biggest expenses", small enough that nothing resembling a transaction
#: history ever leaves this process.
TOP_N = 5


def _digits(code: str) -> int:
    return currencies.get(code).decimal_digits


def _amount(value: int, code: str) -> dict:
    """An amount, as integer minor units and as the string to print.

    Both, because the client formats money its own way and a model
    provider needs the exact string it is permitted to repeat.
    """
    return {
        "amount_minor": value,
        "formatted": brain.money(value, code, _digits(code)),
    }


# --- the tools ------------------------------------------------------------


def _this_month(today: Date):
    return periods.resolve(periods.MONTH, anchor=today)


#: What the window before this one is called.
#:
#: None where it has no name anybody says: the week before last week,
#: and the day before the day before yesterday. A reply that cannot name
#: a period leaves the comparison out rather than inventing a phrase for
#: it.
_PREVIOUS_NAME = {
    brain.THIS_MONTH: brain.LAST_MONTH,
    brain.THIS_YEAR: brain.LAST_YEAR,
    brain.THIS_WEEK: brain.LAST_WEEK,
    brain.TODAY: brain.YESTERDAY,
    brain.YESTERDAY: brain.DAY_BEFORE,
    # The month before a named month is another named month.
    brain.LAST_MONTH: brain.NAMED_MONTH,
    brain.NAMED_MONTH: brain.NAMED_MONTH,
    brain.LAST_YEAR: None,
    brain.LAST_WEEK: None,
    brain.DAY_BEFORE: None,
}


def _previous_window(period, today: Date, name: str) -> dict | None:
    """The window before [period], named, or None when it has no name."""
    before = _PREVIOUS_NAME.get(name)
    if before is None:
        return None
    return _window(periods.previous(period), today, before)


def _window(period, today: Date, name: str = brain.THIS_MONTH) -> dict:
    """The window a tool measured, for the answer to name back.

    Every tool used to report `"period": "this month"` as a constant,
    which was true of the query and not of the question. A reply that
    names the period it was given cannot quietly answer about a
    different one.
    """
    return {
        "name": name,
        **period.as_dict(),
        "is_in_progress": period.is_in_progress(today),
        # Carried so a reply can tell "October" from "October 2025"
        # without a clock of its own.
        "today": today.isoformat(),
    }


def financial_summary(
    conn,
    *,
    today: Date,
    currency: str | None = None,
    period=None,
    period_name: str = brain.THIS_MONTH,
    owner_id: int,
) -> dict:
    """Income, expenses and net for [period], against the one before."""
    period = period or _this_month(today)
    report = services.period_report(conn, period, currency=currency, today=today,
                                    owner_id=owner_id)
    code = report.currency
    totals = report.totals
    previous = report.previous

    result = {
        "tool": "financial_summary",
        "period": _window(period, today, period_name),
        "currency": code,
        "currency_digits": _digits(code),
        "income": _amount(totals.income, code),
        "expense": _amount(totals.expense, code),
        # Income minus expenses. A movement, not a balance: LifePilot
        # has no connection to any account and cannot know what anyone
        # holds.
        "net": _amount(totals.net, code),
        "transaction_count": totals.count,
        "is_in_progress": report.is_in_progress,
        "has_records": totals.count > 0,
    }

    if previous is not None:
        result["previous"] = {
            "period": _previous_window(period, today, period_name),
            "income": _amount(previous.income, code),
            "expense": _amount(previous.expense, code),
            "net": _amount(previous.net, code),
            "transaction_count": previous.count,
        }

    return result


def expense_breakdown(
    conn,
    *,
    today: Date,
    currency: str | None = None,
    period=None,
    period_name: str = brain.THIS_MONTH,
    owner_id: int,
) -> dict:
    """Where [period]'s money went, biggest first."""
    period = period or _this_month(today)
    report = services.period_report(conn, period, currency=currency, today=today,
                                    owner_id=owner_id)
    code = report.currency

    return {
        "tool": "expense_breakdown",
        "period": _window(period, today, period_name),
        "currency": code,
        "currency_digits": _digits(code),
        "total": _amount(report.totals.expense, code),
        "categories": [
            {
                "category": share.category,
                "label": catalogue.label_for(share.category, catalogue.EXPENSE),
                **_amount(share.amount, code),
                "share": share.share,
                "share_percent": round(share.share * 100),
                "transaction_count": share.count,
            }
            for share in report.categories[:TOP_N]
        ],
        "has_records": report.totals.count > 0,
    }


def top_expenses(
    conn,
    *,
    today: Date,
    currency: str | None = None,
    period=None,
    period_name: str = brain.THIS_MONTH,
    owner_id: int,
) -> dict:
    """The largest single expenses in [period].

    Named, because "your biggest expense was rent" is the answer to a
    question people really ask — and capped at [TOP_N], because a list
    of everything is a transaction history by another name.
    """
    from lifepilot import db

    window = period or _this_month(today)
    code, _ = services.working_currency(conn, window, currency, owner_id=owner_id)

    rows = db.list_transactions(conn,
        start=window.start.isoformat(),
        end=window.end.isoformat(), owner_id=owner_id)

    # Currency filtered here rather than in SQL: `list_transactions`
    # takes no currency, and one month of rows is already a bounded set.
    # It is filtered all the same — naming a dollar expense as the
    # biggest in a shilling month would be comparing two things that
    # cannot be compared.
    expenses = sorted(
        (
            tx
            for tx in rows
            if tx.currency == code and services.kind_of(tx) == catalogue.EXPENSE
        ),
        key=lambda tx: abs(tx.amount_cents),
        reverse=True,
    )[:TOP_N]

    return {
        "tool": "top_expenses",
        "period": _window(window, today, period_name),
        "currency": code,
        "currency_digits": _digits(code),
        "expenses": [
            {
                "description": tx.description,
                "category": tx.category,
                "label": catalogue.label_for(tx.category, catalogue.EXPENSE),
                "date": tx.date.isoformat(),
                **_amount(abs(tx.amount_cents), code),
            }
            for tx in expenses
        ],
        "has_records": bool(expenses),
    }


def compare_periods(
    conn,
    *,
    today: Date,
    currency: str | None = None,
    period=None,
    period_name: str = brain.THIS_MONTH,
    owner_id: int,
) -> dict:
    """[period] against the one before it, line by line."""
    window = period or _this_month(today)
    comparison = services.compare(conn, periods.previous(window), window, currency=currency, today=today,
                                  owner_id=owner_id)
    code = comparison.currency

    return {
        "tool": "compare_periods",
        "period": _window(window, today, period_name),
        # Both sides, because this reply names both. Falls back to the
        # vague name where the earlier window has no real one.
        "earlier_period": (
            _previous_window(window, today, period_name)
            or _window(periods.previous(window), today, brain.EARLIER)
        ),
        "currency": code,
        "currency_digits": _digits(code),
        "earlier": {
            "income": _amount(comparison.earlier_totals.income, code),
            "expense": _amount(comparison.earlier_totals.expense, code),
            "net": _amount(comparison.earlier_totals.net, code),
            "transaction_count": comparison.earlier_totals.count,
        },
        "later": {
            "income": _amount(comparison.later_totals.income, code),
            "expense": _amount(comparison.later_totals.expense, code),
            "net": _amount(comparison.later_totals.net, code),
            "transaction_count": comparison.later_totals.count,
        },
        "lines": [
            {
                "key": change.key,
                **_amount(change.delta, code),
                # None where there is no honest percentage: a zero
                # baseline has no "up 100%", and neither does a negative
                # one.
                "percent": change.percent,
            }
            for change in comparison.lines
        ],
        "categories": [
            {
                "category": key,
                "label": catalogue.label_for(key, catalogue.EXPENSE),
                **_amount(change.delta, code),
                "percent": change.percent,
            }
            for key, change in sorted(
                comparison.categories.items(),
                key=lambda item: item[1].delta,
                reverse=True,
            )[:TOP_N]
        ],
        "later_is_complete": comparison.later_is_complete,
        "has_records": (
            comparison.later_totals.count > 0
            or comparison.earlier_totals.count > 0
        ),
    }


def income_summary(
    conn,
    *,
    today: Date,
    currency: str | None = None,
    period=None,
    period_name: str = brain.THIS_MONTH,
    owner_id: int,
) -> dict:
    """Income in [period], and in the year holding it.

    The year is reported alongside because "and so far this year" is
    worth knowing when somebody asks about a month — but it is the year
    the period sits in, not whatever year it is now. Asked about last
    December, the year is 2025.
    """
    period = period or _this_month(today)
    window = services.period_report(conn, period, currency=currency, today=today,
                                    owner_id=owner_id)
    year_window = periods.resolve(periods.YEAR, anchor=period.start)
    year = services.period_report(conn, year_window, currency=currency, today=today,
                                  owner_id=owner_id)
    code = window.currency

    result = {
        "tool": "income_summary",
        "period": _window(period, today, period_name),
        "year": _window(year_window, today, brain.THIS_YEAR),
        "currency": code,
        "currency_digits": _digits(code),
        "in_period": _amount(window.totals.income, code),
        "in_year": _amount(year.totals.income, code),
        # The year is the same window when the question was about a
        # year, and repeating the figure as though it were a second fact
        # reads as a mistake.
        "year_is_the_period": year_window == period,
        # Separately, because "you received TSh 0 last month" is a claim
        # about somebody's life and `has_records` is true whenever the
        # year holds anything at all.
        "period_has_records": window.totals.count > 0,
        "has_records": window.totals.count > 0 or year.totals.count > 0,
    }

    if window.previous is not None:
        result["before_period"] = _amount(window.previous.income, code)
        result["before_period_window"] = _previous_window(
            period, today, period_name
        )
    if year.previous is not None:
        result["before_year"] = _amount(year.previous.income, code)

    return result


def budget_status(
    conn,
    *,
    today: Date,
    currency: str | None = None,
    period=None,
    period_name: str = brain.THIS_MONTH,
    owner_id: int,
) -> dict:
    """Every budget for [period]'s month, measured.

    A budget is set per calendar month and there is no such thing as a
    weekly or yearly one, so a period that is not a month is answered
    with the month its start falls in. That is reported in `period` so
    the reply names the month it actually measured rather than implying
    it measured the window asked for.
    """
    period = period or _this_month(today)
    month = periods.resolve(periods.MONTH, anchor=period.start)
    summary = services.budget_summary(conn, year=month.start.year, month=month.start.month, currency=currency,
                                      owner_id=owner_id)
    board = summary["board"]
    code = board.currency

    def one(progress) -> dict:
        plan = progress.plan
        return {
            "category": plan.category,
            "label": (
                "Overall budget"
                if plan.is_overall
                else catalogue.label_for(plan.category, catalogue.EXPENSE)
            ),
            "limit": _amount(plan.amount, code),
            "spent": _amount(progress.spent, code),
            # Negative once the limit is passed. The sign is the point.
            "remaining": _amount(progress.remaining, code),
            "utilization": progress.ratio,
            "utilization_percent": round(progress.ratio * 100),
            "status": progress.status,
        }

    return {
        "tool": "budget_status",
        "period": _window(
            month,
            today,
            period_name if month == period else brain.NAMED_MONTH,
        ),
        "currency": code,
        "currency_digits": _digits(code),
        "overall": one(board.overall) if board.overall else None,
        "categories": [one(p) for p in board.categories],
        "counts": summary["counts"],
        "unbudgeted_spending": _amount(board.unbudgeted_spending, code),
        # No budget set is not a budget of zero.
        "has_budgets": not board.is_empty,
    }


def savings_summary(conn, *, today: Date, currency: str | None = None, owner_id: int) -> dict:
    """Every goal, measured, with what is left to go."""
    summary = services.savings_summary(conn, currency=currency, owner_id=owner_id)
    board = summary["board"]
    code = board.currency

    def one(progress) -> dict:
        return {
            "name": progress.goal.name,
            "target": _amount(progress.goal.target, code),
            "saved": _amount(progress.saved, code),
            "remaining": _amount(progress.remaining, code),
            "progress": progress.ratio,
            "progress_percent": round(progress.ratio * 100),
            "status": progress.status,
            "target_date": progress.goal.target_date,
            "movement_count": progress.movement_count,
        }

    return {
        "tool": "savings_summary",
        "currency": code,
        "currency_digits": _digits(code),
        "active": [one(p) for p in board.active],
        "completed": [one(p) for p in board.completed],
        "total_saved": _amount(board.total_saved, code),
        "total_target": _amount(board.total_target, code),
        "total_remaining": _amount(board.total_remaining, code),
        "progress": board.ratio,
        "progress_percent": round(board.ratio * 100),
        "has_goals": not board.is_empty,
    }


def savings_plan(conn, *, today: Date, currency: str | None = None, owner_id: int) -> dict:
    """What reaching the nearest goal would take, per month.

    A projection, and labelled as one everywhere it is used. The months
    figure assumes a steady contribution and no withdrawals, which is an
    assumption about the future and not a fact about the ledger.
    """
    summary = savings_summary(conn, today=today, currency=currency, owner_id=owner_id)
    if not summary["active"]:
        return {
            "tool": "savings_plan",
            "currency": summary["currency"],
            "currency_digits": summary["currency_digits"],
            "goal": None,
            "has_goals": summary["has_goals"],
        }

    # Closest to done first, which is the order savings_board returns.
    goal = summary["active"][0]
    code = summary["currency"]
    remaining = goal["remaining"]["amount_minor"]

    months = services.months_to_reach(
        remaining=remaining,
        monthly=_suggested_monthly(conn, today=today, currency=code, owner_id=owner_id),
    )

    return {
        "tool": "savings_plan",
        "currency": code,
        "currency_digits": summary["currency_digits"],
        "goal": goal,
        "assumed_monthly": _amount(
            _suggested_monthly(conn, today=today, currency=code, owner_id=owner_id), code
        ),
        "months_to_reach": months,
        "is_projection": True,
        "assumptions": (
            "a steady monthly contribution and no withdrawals"
        ),
        "has_goals": True,
    }


def _suggested_monthly(conn, *, today: Date, currency: str, owner_id: int) -> int:
    """What this month left over, as a contribution to assume.

    Someone's own surplus is a far better assumption than a round
    number, and when there is none the projection says so rather than
    inventing one.
    """
    report = services.period_report(conn, _this_month(today), currency=currency, today=today,
                                    owner_id=owner_id)
    return max(0, report.totals.net)


#: Which tools answer which question. Selected by intent so a question
#: about savings does not drag the year's transactions into memory.
BY_INTENT: dict[str, tuple] = {
    brain.SPENDING_TOTAL: (financial_summary,),
    brain.TOP_CATEGORY: (expense_breakdown,),
    brain.TOP_EXPENSES: (top_expenses,),
    brain.REDUCE_SPENDING: (expense_breakdown, budget_status),
    brain.INCOME_TOTAL: (income_summary,),
    brain.INCOME_COMPARISON: (income_summary, compare_periods),
    brain.BUDGET_STATUS: (budget_status,),
    brain.BUDGET_PRESSURE: (budget_status,),
    brain.SAVINGS_TOTAL: (savings_summary,),
    brain.SAVINGS_ADVICE: (savings_plan,),
    brain.SUMMARY: (financial_summary, expense_breakdown, budget_status),
    brain.PERIOD_COMPARISON: (compare_periods,),
    brain.HELP: (),
}


#: The tools that measure a window, and so need to be told which one.
#: The rest — the savings board, the savings projection — are balances
#: and forecasts that no period applies to.
TAKES_A_PERIOD = frozenset(
    {
        "financial_summary",
        "expense_breakdown",
        "top_expenses",
        "compare_periods",
        "income_summary",
        "budget_status",
    }
)


def gather(
    conn,
    intent: str,
    *,
    today: Date,
    currency: str | None = None,
    period=None,
    period_name: str = brain.THIS_MONTH,
    owner_id: int,
) -> dict:
    """Run the tools that answer [intent], keyed by tool name.

    [period] is the window the question named, or None for this month —
    which is what somebody who names none means.
    """
    window = period or _this_month(today)
    results = {}

    # Called through a variable, so no amount of grepping for a function
    # name finds these two sites — which is exactly why every tool takes
    # `owner_id` as a required argument. Forget it here and the whole
    # assistant raises rather than quietly answering about the wrong
    # person's money.
    for tool in BY_INTENT.get(intent, ()):
        if tool.__name__ in TAKES_A_PERIOD:
            results[tool.__name__] = tool(
                conn,
                today=today,
                currency=currency,
                period=window,
                period_name=period_name,
                owner_id=owner_id,
            )
        else:
            results[tool.__name__] = tool(
                conn, today=today, currency=currency, owner_id=owner_id
            )

    return results


def figures_in(results: dict) -> frozenset[str]:
    """Every formatted amount the tools produced.

    What a model provider's prose is checked against. A model may
    rearrange these words; it may not introduce a figure that is not
    among them.
    """
    found: set[str] = set()

    def walk(value) -> None:
        if isinstance(value, dict):
            formatted = value.get("formatted")
            if isinstance(formatted, str):
                found.add(formatted)
            for item in value.values():
                walk(item)
        elif isinstance(value, list):
            for item in value:
                walk(item)

    walk(results)
    return frozenset(found)

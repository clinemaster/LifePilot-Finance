"""Aggregate reports over stored transactions.

Stored amounts are signed (expenses negative). Reports convert expense figures
to positive magnitudes, because "spent 420.00" reads better than "spent -420.00";
`net_cents` keeps its sign so a deficit shows as negative.
"""

from __future__ import annotations

import calendar
from dataclasses import dataclass
from datetime import date as Date

from . import budgets as plans
from .dialect import Connection
from .filters import CurrencyTotals, TransactionQuery
from . import positions
from .models import CONFIRMED
from .refusals import Refused


def month_bounds(month: str) -> tuple[str, str]:
    """Inclusive ISO date bounds for a 'YYYY-MM' month key."""
    try:
        year_s, month_s = month.split("-")
        year, mon = int(year_s), int(month_s)
        if not 1 <= mon <= 12:
            raise ValueError
    except ValueError:
        raise Refused("month", "parse.month.invalid", value=repr(month)) from None
    last_day = calendar.monthrange(year, mon)[1]
    return f"{year:04d}-{mon:02d}-01", f"{year:04d}-{mon:02d}-{last_day:02d}"


def current_month() -> str:
    return Date.today().strftime("%Y-%m")


@dataclass(slots=True)
class Summary:
    income_cents: int = 0
    expense_cents: int = 0  # positive magnitude
    count: int = 0

    @property
    def net_cents(self) -> int:
        return self.income_cents - self.expense_cents

    @property
    def savings_rate(self) -> float:
        """Share of income not spent, 0.0 when there is no income."""
        if self.income_cents <= 0:
            return 0.0
        return self.net_cents / self.income_cents


@dataclass(slots=True)
class CategoryTotal:
    category: str
    total_cents: int
    count: int
    share: float = 0.0  # fraction of the report's grand total


@dataclass(slots=True)
class BudgetLine:
    category: str
    budget_cents: int
    spent_cents: int

    @property
    def remaining_cents(self) -> int:
        return self.budget_cents - self.spent_cents

    @property
    def used_share(self) -> float:
        if self.budget_cents <= 0:
            return 0.0
        return self.spent_cents / self.budget_cents

    @property
    def over_budget(self) -> bool:
        return self.spent_cents > self.budget_cents


def _owner(owner_id: int) -> int:
    """Validate an owner before it reaches a query — see `db._owner`.

    Spelled out here rather than imported: `db` imports this module's
    neighbours, and four lines beat an import cycle.
    """
    value = int(owner_id)
    if value <= 0:
        raise ValueError(
            f"owner_id must be a positive account id, got {value}; "
            "0 is the unassigned sentinel and owns nothing"
        )
    return value


#: What a figure is computed from: money that moved, and nothing else.
#:
#: Release 2 Phase B, the owner's decision **Q6**. A transaction generated
#: by a schedule is a record the product made, not evidence the money
#: arrived, so it does not reach a total until somebody says it did --
#: either by confirming it, or in advance by marking the schedule as one
#: that confirms its own entries. `models.CONFIRMED` says the rest.
#:
#: **This appears in every statement in this module**, spelled at each
#: site rather than folded into `_range_clause`, for the same reason
#: `{clause}` is visible at each site: a reader of one query should be
#: able to see what it counts without going looking. Ten statements, ten
#: appearances, one definition.
#:
#: It is a literal rather than a `?` parameter, which is a deliberate
#: exception to this module's habit. The value is a module constant from a
#: closed vocabulary of two and can never be caller input, and making it a
#: parameter would mean inserting a value at the right position in ten
#: argument lists that are built four different ways -- a positional
#: mistake waiting to happen in exchange for nothing.
#: `tests/test_transaction_status.py` holds the fragment to
#: `models.CONFIRMED` so the two cannot drift, and counts the statements
#: so a query added later without it fails the build.
_COUNTED = f" AND status = '{CONFIRMED}'"

#: And a report counts what was **earned or spent**, which is narrower
#: than what was recorded.
#:
#: Release 2 Phase J, and the clause that took two attempts to get right.
#:
#: §3 of the directive says four things that are one thing: a transfer is
#: *"not income or expense"*, loan proceeds are *"not income"*, principal
#: repayments *"must not be classified as expenses"*, and buying an asset
#: converts money rather than spending it. In all four the money moved
#: between things the person already owns or owes, and their net worth did
#: not change at all.
#:
#: `transactions` is where reports read from, and until this phase the
#: only thing standing between them and those four was
#: `exclude_categories=("transfers",)` — which has a hole the size of the
#: feature. `transfers` is **not in the category catalogue**: it is an id
#: the seeded import rules match descriptions under (`categorize.py`), so
#: a CSV import produced it and nothing else could. `services._valid_
#: category` refuses it from a hand-entered row, because
#: `categories.for_kind` has never offered it. So every transfer somebody
#: recorded in the app was filed under an ordinary category and counted on
#: both sides of their month.
#:
#: What identifies all four instead is the thing v18 made true: the
#: transaction **points at one of the owner's own records**. The first
#: version of this clause excluded only the transfers, and the smoke test
#: for §3 showed the rest of the hole immediately — a loan of a million
#: shillings read as a million of income, which is the single thing the
#: directive is most explicit about.
#:
#: So the clause is positive rather than a list of exclusions: an empty
#: counterpart is ordinary income or an ordinary expense, and nothing else
#: belongs in a report.
#:
#: **One figure this cannot get right, and it is disclosed rather than
#: fudged:** the *interest* part of a loan repayment is an expense (§3 says
#: so) and lives in the ledger as one, but it is a **part of a row** rather
#: than a row, and these statements count rows. A report therefore
#: understates expenses by the interest somebody paid. The ledger has it;
#: `docs/RELEASE_2_PHASE_J.md` names it; Phase 3's reporting reads the
#: ledger and will not have the problem.
#:
#: **No existing figure moves.** Nothing wrote `counterpart_kind` before
#: v18, so every row in every ledger in existence holds the empty string —
#: which is v13's and v16's test for an additive change, applied to a
#: report rather than to a column.
#:
#: Spelled at each site beside `_COUNTED`, for that constant's reason, and
#: a literal rather than a `?` for the same reason.
_EARNED_OR_SPENT = f" AND counterpart_kind = '{positions.NO_COUNTERPART}'"


def _range_clause(start: str | None, end: str | None) -> tuple[str, list[object]]:
    sql, params = "", []
    if start:
        sql += " AND date >= ?"
        params.append(start)
    if end:
        sql += " AND date <= ?"
        params.append(end)
    return sql, params


def _currency_clause(currency: str | None) -> tuple[str, list[object]]:
    """Narrow a report to one currency.

    Optional, and absent by default, so every existing caller keeps the
    behaviour it was written and tested against. A report that spans two
    currencies and adds them together is wrong — there is no rate — so
    anything with more than one currency in it asks per currency and
    presents the answers separately.
    """
    if not currency:
        return "", []
    return " AND currency = ?", [currency]


def summary(
    conn: Connection,
    *,
    owner_id: int,
    start: str | None = None,
    end: str | None = None,
    currency: str | None = None,
    exclude_categories: tuple[str, ...] = ("transfers",),
) -> Summary:
    """Income, expenses and count over a date range.

    Transfers are excluded by default: money moved between your own accounts is
    not income or spending, and counting it double-skews every total.
    """
    clause, params = _range_clause(start, end)
    currency_sql, currency_params = _currency_clause(currency)
    clause += currency_sql
    params.extend(currency_params)
    if exclude_categories:
        placeholders = ",".join("?" for _ in exclude_categories)
        clause += f" AND category NOT IN ({placeholders})"
        params.extend(exclude_categories)

    row = conn.execute(
        f"""SELECT
                COALESCE(SUM(CASE WHEN amount_cents > 0 THEN amount_cents END), 0)  AS income,
                COALESCE(SUM(CASE WHEN amount_cents < 0 THEN -amount_cents END), 0) AS expense,
                COUNT(*)                                                            AS n
            FROM transactions WHERE user_id = ?{_COUNTED}{_EARNED_OR_SPENT}{clause}""",
        [_owner(owner_id), *params],
    ).fetchone()
    return Summary(income_cents=row["income"], expense_cents=row["expense"], count=row["n"])


def by_category(
    conn: Connection,
    *,
    owner_id: int,
    start: str | None = None,
    end: str | None = None,
    currency: str | None = None,
    expenses_only: bool = True,
    exclude_categories: tuple[str, ...] = ("transfers",),
) -> list[CategoryTotal]:
    """Totals per category, largest first."""
    clause, params = _range_clause(start, end)
    currency_sql, currency_params = _currency_clause(currency)
    clause += currency_sql
    params.extend(currency_params)
    if expenses_only:
        clause += " AND amount_cents < 0"
    if exclude_categories:
        placeholders = ",".join("?" for _ in exclude_categories)
        clause += f" AND category NOT IN ({placeholders})"
        params.extend(exclude_categories)

    rows = conn.execute(
        f"""SELECT category, SUM(amount_cents) AS total, COUNT(*) AS n
            FROM transactions WHERE user_id = ?{_COUNTED}{_EARNED_OR_SPENT}{clause}
            GROUP BY category""",
        [_owner(owner_id), *params],
    ).fetchall()

    totals = [
        CategoryTotal(
            category=r["category"],
            total_cents=-r["total"] if expenses_only else r["total"],
            count=r["n"],
        )
        for r in rows
    ]
    grand = sum(abs(t.total_cents) for t in totals)
    if grand:
        for t in totals:
            t.share = abs(t.total_cents) / grand
    totals.sort(key=lambda t: abs(t.total_cents), reverse=True)
    return totals


def monthly_trend(
    conn: Connection,
    *,
    owner_id: int,
    months: int = 6,
    exclude_categories: tuple[str, ...] = ("transfers",),
) -> list[tuple[str, Summary]]:
    """Per-month summaries for the most recent `months` with activity, oldest first."""
    clause, params = "", []
    if exclude_categories:
        placeholders = ",".join("?" for _ in exclude_categories)
        clause = f" AND category NOT IN ({placeholders})"
        params.extend(exclude_categories)

    rows = conn.execute(
        f"""SELECT substr(date, 1, 7) AS month,
                   COALESCE(SUM(CASE WHEN amount_cents > 0 THEN amount_cents END), 0)  AS income,
                   COALESCE(SUM(CASE WHEN amount_cents < 0 THEN -amount_cents END), 0) AS expense,
                   COUNT(*) AS n
            FROM transactions WHERE user_id = ?{_COUNTED}{_EARNED_OR_SPENT}{clause}
            GROUP BY month
            ORDER BY month DESC
            LIMIT ?""",
        [_owner(owner_id), *params, months],
    ).fetchall()

    trend = [
        (r["month"], Summary(income_cents=r["income"], expense_cents=r["expense"], count=r["n"]))
        for r in rows
    ]
    trend.reverse()
    return trend


def budget_report(conn: Connection, month: str, *, owner_id: int) -> list[BudgetLine]:
    """Budget vs actual for one month, worst overrun first.

    Categories with a budget but no spend are included (spent 0); categories
    with spend but no budget are not — set a budget to track them.

    Which budgets apply to a month is a domain question — a plan written
    for that month beats a standing one — so it is answered by
    `budgets.resolve` rather than by a clever GROUP BY. The SQL that
    would pick a row per group in SQLite does not mean the same thing in
    PostgreSQL, and this has to survive that move.
    """
    from . import db as storage

    start, end = month_bounds(month)

    in_force = plans.resolve(
        storage.list_budget_plans(conn, owner_id=owner_id, month=month), month
    )
    category_plans = [plan for plan in in_force if plan.kind == plans.CATEGORY]

    spent_by_category = {
        row["category"]: row["spent"]
        for row in conn.execute(
            f"""SELECT category, SUM(-amount_cents) AS spent
                 FROM transactions
                WHERE user_id = ?{_COUNTED}{_EARNED_OR_SPENT} AND amount_cents < 0
                  AND date BETWEEN ? AND ?
                GROUP BY category""",
            (_owner(owner_id), start, end),
        ).fetchall()
    }

    rows = [
        {
            "category": plan.category,
            "budget": plan.amount,
            "spent": spent_by_category.get(plan.category, 0),
        }
        for plan in sorted(category_plans, key=lambda plan: plan.category or "")
    ]

    lines = [
        BudgetLine(category=r["category"], budget_cents=r["budget"], spent_cents=r["spent"])
        for r in rows
    ]
    lines.sort(key=lambda line: line.used_share, reverse=True)
    return lines


# --- yearly ---------------------------------------------------------------


def year_bounds(year: int) -> tuple[str, str]:
    """Inclusive ISO date bounds for a calendar year."""
    year = int(year)
    if not 1 <= year <= 9999:
        raise Refused("year", "parse.year.out_of_range", year=year)
    return f"{year:04d}-01-01", f"{year:04d}-12-31"


def current_year() -> int:
    return Date.today().year


def available_years(
    conn: Connection, *, owner_id: int, currency: str | None = None
) -> list[int]:
    """Years that have transactions, newest first."""
    clause, params = _currency_clause(currency)
    rows = conn.execute(
        "SELECT DISTINCT substr(date, 1, 4) AS year FROM transactions "
        f"WHERE user_id = ?{_COUNTED}{_EARNED_OR_SPENT}{clause} ORDER BY year DESC",
        [_owner(owner_id), *params],
    ).fetchall()
    return [int(row["year"]) for row in rows]


def month_series(
    conn: Connection,
    year: int,
    *,
    owner_id: int,
    currency: str | None = None,
    exclude_categories: tuple[str, ...] = ("transfers",),
) -> list[Summary | None]:
    """Twelve slots, January to December, for one calendar year.

    A month with no transactions is None rather than a zeroed Summary: plotting
    an untouched month as 0.00 would claim you spent nothing, which is a
    different statement from having no records - and it would drag a trend line
    down to the axis for every month still in the future.
    """
    start, end = year_bounds(year)
    clause, params = "", [_owner(owner_id), start, end]
    currency_sql, currency_params = _currency_clause(currency)
    clause += currency_sql
    params.extend(currency_params)
    if exclude_categories:
        placeholders = ",".join("?" for _ in exclude_categories)
        clause += f" AND category NOT IN ({placeholders})"
        params.extend(exclude_categories)

    rows = conn.execute(
        f"""SELECT substr(date, 1, 7) AS month,
                   COALESCE(SUM(CASE WHEN amount_cents > 0 THEN amount_cents END), 0)  AS income,
                   COALESCE(SUM(CASE WHEN amount_cents < 0 THEN -amount_cents END), 0) AS expense,
                   COUNT(*) AS n
            FROM transactions
            WHERE user_id = ?{_COUNTED}{_EARNED_OR_SPENT} AND date BETWEEN ? AND ?{clause}
            GROUP BY month""",
        params,
    ).fetchall()

    found = {
        row["month"]: Summary(
            income_cents=row["income"], expense_cents=row["expense"], count=row["n"]
        )
        for row in rows
    }
    return [found.get(f"{int(year):04d}-{month:02d}") for month in range(1, 13)]


def yearly_summaries(
    conn: Connection,
    *,
    owner_id: int,
    exclude_categories: tuple[str, ...] = ("transfers",),
) -> list[tuple[int, Summary]]:
    """One summary per year with activity, oldest first."""
    clause, params = "", []
    if exclude_categories:
        placeholders = ",".join("?" for _ in exclude_categories)
        clause = f" AND category NOT IN ({placeholders})"
        params.extend(exclude_categories)

    rows = conn.execute(
        f"""SELECT substr(date, 1, 4) AS year,
                   COALESCE(SUM(CASE WHEN amount_cents > 0 THEN amount_cents END), 0)  AS income,
                   COALESCE(SUM(CASE WHEN amount_cents < 0 THEN -amount_cents END), 0) AS expense,
                   COUNT(*) AS n
            FROM transactions WHERE user_id = ?{_COUNTED}{_EARNED_OR_SPENT}{clause}
            GROUP BY year
            ORDER BY year""",
        [_owner(owner_id), *params],
    ).fetchall()
    return [
        (
            int(row["year"]),
            Summary(income_cents=row["income"], expense_cents=row["expense"], count=row["n"]),
        )
        for row in rows
    ]


def month_average(series: list[Summary | None]) -> int:
    """Mean monthly spend across the months that have records."""
    spends = [s.expense_cents for s in series if s is not None]
    return round(sum(spends) / len(spends)) if spends else 0


def totals_by_currency(
    conn: Connection, query: TransactionQuery | None = None, *, owner_id: int
) -> list[CurrencyTotals]:
    """What the filtered set adds up to, one entry per currency.

    ## Why this is not `summary`

    `summary` answers "how did this month go", and for that question money
    moved between your own accounts is noise, so it drops transfers. This
    answers "what is in the list I am looking at", and for that question
    dropping anything is wrong: a strip that reads "spent 40,000" above
    rows that visibly total 55,000 destroys trust in every other figure on
    the screen. So this excludes nothing, and takes the same filter the
    rows were selected with.

    ## Why it is grouped

    Shillings and dollars cannot be added without an exchange rate, and
    inventing one here would make up a number. Each currency is totalled on
    its own and the caller decides how to present several — which, at
    launch, means one.
    """
    clause, params = (query or TransactionQuery()).where()

    rows = conn.execute(
        f"""SELECT
                currency,
                COALESCE(SUM(CASE WHEN amount_cents > 0 THEN amount_cents END), 0)  AS income,
                COALESCE(SUM(CASE WHEN amount_cents < 0 THEN -amount_cents END), 0) AS expense,
                COUNT(*)                                                            AS n
            FROM transactions WHERE user_id = ?{_COUNTED}{_EARNED_OR_SPENT}{clause}
            GROUP BY currency
            ORDER BY n DESC, currency ASC""",
        [_owner(owner_id), *params],
    ).fetchall()

    return [
        CurrencyTotals(
            currency=r["currency"],
            income=r["income"],
            expense=r["expense"],
            count=r["n"],
        )
        for r in rows
    ]


def bucket_series(
    conn: Connection,
    windows: list[tuple[str, str]],
    *,
    owner_id: int,
    currency: str | None = None,
    exclude_categories: tuple[str, ...] = ("transfers",),
) -> list[Summary | None]:
    """One summary per window, in the order given, None where nothing fell.

    `windows` is a list of inclusive `(start, end)` ISO date pairs — a
    week's seven days, a month's six fifths, whatever the chart is drawing.
    None rather than a zeroed Summary for an empty window, for the reason
    `month_series` gives: a bucket with no records is a gap, and drawing it
    as zero claims nothing was spent.

    One query, not one per bucket. A six-bucket month would otherwise be
    six round trips to answer a question the database can answer once, and
    an annual chart would be twelve.
    """
    if not windows:
        return []

    clause, params = "", []
    currency_sql, currency_params = _currency_clause(currency)
    clause += currency_sql
    params.extend(currency_params)
    if exclude_categories:
        placeholders = ",".join("?" for _ in exclude_categories)
        clause += f" AND category NOT IN ({placeholders})"
        params.extend(exclude_categories)

    # The buckets are contiguous and ordered, so one scan over the whole
    # span is enough; each row is placed by comparing its date with the
    # bucket boundaries in Python, which is cheaper than a CASE expression
    # with one branch per bucket.
    span_start = min(start for start, _ in windows)
    span_end = max(end for _, end in windows)

    rows = conn.execute(
        f"""SELECT date,
                   COALESCE(SUM(CASE WHEN amount_cents > 0 THEN amount_cents END), 0)  AS income,
                   COALESCE(SUM(CASE WHEN amount_cents < 0 THEN -amount_cents END), 0) AS expense,
                   COUNT(*) AS n
            FROM transactions
            WHERE user_id = ?{_COUNTED}{_EARNED_OR_SPENT} AND date BETWEEN ? AND ?{clause}
            GROUP BY date
            ORDER BY date""",
        [_owner(owner_id), span_start, span_end, *params],
    ).fetchall()

    series: list[Summary | None] = [None] * len(windows)
    index = 0

    for row in rows:
        day = row["date"]
        # Advance to the bucket this day belongs to. Both lists are
        # ordered, so the walk is linear rather than a search per row.
        while index < len(windows) and day > windows[index][1]:
            index += 1
        if index >= len(windows):
            break
        if day < windows[index][0]:
            continue

        current = series[index] or Summary()
        series[index] = Summary(
            income_cents=current.income_cents + row["income"],
            expense_cents=current.expense_cents + row["expense"],
            count=current.count + row["n"],
        )

    return series


def currencies_present(
    conn: Connection,
    *,
    owner_id: int,
    start: str | None = None,
    end: str | None = None,
) -> list[str]:
    """Which currencies appear in a window, most rows first.

    What tells a report whether it can show one set of figures or has to
    say that it is showing one currency out of several.
    """
    clause, params = _range_clause(start, end)
    rows = conn.execute(
        f"""SELECT currency, COUNT(*) AS n FROM transactions
            WHERE user_id = ?{_COUNTED}{_EARNED_OR_SPENT}{clause}
            GROUP BY currency ORDER BY n DESC, currency ASC""",
        [_owner(owner_id), *params],
    ).fetchall()
    return [row["currency"] for row in rows if row["currency"]]

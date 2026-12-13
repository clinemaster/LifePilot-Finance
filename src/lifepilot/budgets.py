"""Budgets: what was planned, and how it is going.

## A plan is not a figure

A budget is a limit someone set. What they spent is a property of their
transactions. The two are deliberately separate types here — [BudgetPlan]
is the limit, [BudgetProgress] pairs it with what actually happened —
because a stored `spent` field goes stale the moment a transaction is
recorded, and a stale financial figure is worse than none.

## Months, and plans that outlive them

The app sets a budget for a month: "November, food, 250,000". The CLI has
always set a standing one: "food, 250,000", applying to every month it is
asked about. Both are real, so a plan carries an optional month:

* `month = "2026-11"` — this month only.
* `month = None` — every month, until changed.

Resolving a month takes the specific plan where there is one and the
standing plan otherwise, so a CLI user's budgets appear in the app and an
app user's November budget does not quietly become December's.

## Status

Four levels, because "fine" and "over" leaves nothing to say at 85% —
which is exactly when someone can still act on it. The thresholds live
here and nowhere else: the app renders what this decides, and the test
suite checks the two agree.
"""

from __future__ import annotations

from collections.abc import Sequence

from dataclasses import dataclass, field
from datetime import date as Date

from . import categories as catalogue
from . import currencies
from . import refusals

OVERALL = "overall"
CATEGORY = "category"
KINDS = (OVERALL, CATEGORY)

MONTHLY = "monthly"

ON_TRACK = "on_track"
APPROACHING = "approaching"
NEAR_LIMIT = "near_limit"
OVER = "over"


class InvalidBudget(refusals.Refused):
    """Input that cannot become a budget, with the field that caused it."""


@dataclass(frozen=True, slots=True)
class Thresholds:
    """Where one status ends and the next begins.

    Chosen so the first warning arrives while a quarter of the month's
    money is still there — early enough to change something. The same
    numbers as the app's `BudgetThresholds`, which is asserted by a test
    that reads the Dart source.
    """

    approaching: float = 0.75
    near_limit: float = 0.90
    over: float = 1.0


STANDARD = Thresholds()


def status_for(ratio: float, thresholds: Thresholds = STANDARD) -> str:
    """The status for a share of the limit.

    Boundaries belong to the higher band: exactly 75% is approaching, and
    exactly 100% is near the limit rather than over. Spending the last
    shilling of a budget is not overspending.
    """
    if ratio > thresholds.over:
        return OVER
    if ratio >= thresholds.near_limit:
        return NEAR_LIMIT
    if ratio >= thresholds.approaching:
        return APPROACHING
    return ON_TRACK


@dataclass(frozen=True, slots=True)
class BudgetPlan:
    """A limit someone set."""

    id: int
    kind: str
    amount: int
    currency: str

    #: None for an overall budget.
    category: str | None = None

    #: "YYYY-MM", or None for a plan that applies to every month.
    month: str | None = None

    period: str = MONTHLY
    note: str = ""
    is_active: bool = True
    created_at: str = ""
    updated_at: str = ""

    @property
    def is_overall(self) -> bool:
        return self.kind == OVERALL

    @property
    def is_recurring(self) -> bool:
        return self.month is None

    @property
    def key(self) -> tuple[str, str]:
        """What makes two plans the same budget: its side and its subject."""
        return (self.kind, self.category or "")


@dataclass(frozen=True, slots=True)
class BudgetProgress:
    """A plan, paired with what was spent against it."""

    plan: BudgetPlan

    #: A positive magnitude.
    spent: int

    #: How many transactions make up [spent]. Tells someone whether one
    #: big purchase or forty small ones did it.
    transaction_count: int = 0

    @property
    def remaining(self) -> int:
        """What is left. Negative once the limit is passed.

        The sign is the point, and the client reads it rather than
        recomputing it.
        """
        return self.plan.amount - self.spent

    @property
    def overspend(self) -> int:
        """How far past the limit, as a positive magnitude. Zero within."""
        return max(0, self.spent - self.plan.amount)

    @property
    def ratio(self) -> float:
        """Spent over budgeted. Above 1.0 means over.

        Not capped. A budget of 100,000 with 150,000 against it is at
        150%, and rounding that down to 100% would hide the overspend
        this whole feature exists to surface.

        A zero-amount plan cannot exist — the validator refuses one — so
        there is no division by zero to guard, but a defensive zero keeps
        a corrupted row from taking down a screen.
        """
        if self.plan.amount <= 0:
            return 0.0
        return self.spent / self.plan.amount

    @property
    def status(self) -> str:
        return status_for(self.ratio)


@dataclass(frozen=True, slots=True)
class BudgetBoard:
    """One month of budgets, measured."""

    year: int
    month: int
    currency: str

    overall: BudgetProgress | None = None
    categories: list[BudgetProgress] = field(default_factory=list)

    #: Everything budgeted across the category plans. Not the same as the
    #: overall limit: someone can budget 300,000 across three categories
    #: while their overall limit is 800,000, and both are true.
    total_budgeted: int = 0

    #: Spending across the month, budgeted or not.
    total_spent: int = 0

    #: Spending in categories with no budget. Shown because a list that
    #: adds up to less than the month's spending looks broken otherwise,
    #: and because unbudgeted spending is the thing people most often did
    #: not realise was happening.
    unbudgeted_spending: int = 0

    @property
    def limit(self) -> int:
        """What the month is measured against.

        The overall budget when there is one, and the category budgets
        added up otherwise. Someone who set only category budgets still
        has a total they are working to; someone who set an overall one
        meant that figure, not the sum of the parts.
        """
        if self.overall is not None:
            return self.overall.plan.amount
        return self.total_budgeted

    @property
    def measured_spend(self) -> int:
        """The spending that [limit] is about.

        The whole month against an overall budget, and only the
        budgeted categories against a set of category budgets —
        comparing a month total with the sum of three category limits
        would count unbudgeted spending against budgets that never
        covered it.
        """
        if self.overall is not None:
            return self.total_spent
        return sum(progress.spent for progress in self.categories)

    @property
    def total_remaining(self) -> int:
        """What is left of [limit]. Negative once it is passed."""
        return self.limit - self.measured_spend

    @property
    def ratio(self) -> float:
        """The share of [limit] used. Uncapped, like every other here."""
        if self.limit <= 0:
            return 0.0
        return self.measured_spend / self.limit

    @property
    def is_empty(self) -> bool:
        return self.overall is None and not self.categories


def month_key(year: int, month: int) -> str:
    return f"{year:04d}-{month:02d}"


def resolve(plans: list[BudgetPlan], key: str) -> list[BudgetPlan]:
    """The plans in force for one month.

    A plan written for that month wins over a standing one for the same
    budget; anything written for a different month is ignored. Ordered
    overall first, then by category, so a list is stable between calls.
    """
    chosen: dict[tuple[str, str], BudgetPlan] = {}

    for plan in plans:
        if not plan.is_active:
            continue
        if plan.month is not None and plan.month != key:
            continue

        existing = chosen.get(plan.key)
        if existing is None or (existing.is_recurring and not plan.is_recurring):
            chosen[plan.key] = plan

    return sorted(
        chosen.values(), key=lambda plan: (plan.kind != OVERALL, plan.category or "")
    )


# --- validation -----------------------------------------------------------


def validate(
    *,
    kind: str,
    amount: int | None,
    currency: str | None,
    category: str | None,
    month: str | None,
    custom: Sequence[catalogue.Category] = (),
) -> tuple[str, int, str, str | None, str | None]:
    """Check one budget's fields and return them normalised.

    Raises [InvalidBudget] naming the field, so a form can put the message
    beside the control that produced it.

    [custom] is the account's own categories (Release 2 Phase E2). It is
    one of **three** places in the engine that decide whether a category
    exists — the others are `services._valid_category` and
    `recurrence.validate` — and without it a budget under somebody's own
    category would be refused as unknown.
    """
    if kind not in KINDS:
        raise InvalidBudget("budget_type", "budget.type.invalid")

    if amount is None or isinstance(amount, bool) or not isinstance(amount, int):
        raise InvalidBudget("amount_minor", "budget.amount.required")
    if amount <= 0:
        raise InvalidBudget("amount_minor", "budget.amount.not_positive")

    code = currencies.normalize(currency) if currency else currencies.DEFAULT_CURRENCY
    if not currencies.is_supported(code):
        raise InvalidBudget("currency", "currency.unsupported", code=currency)

    if kind == OVERALL:
        if category:
            # Not silently dropped: a caller sending both has misunderstood
            # something, and the budget they get would not be the one they
            # meant.
            raise InvalidBudget("category", "budget.category.not_for_overall")
        resolved_category = None
    else:
        found = catalogue.find(category, catalogue.EXPENSE, custom=custom)
        if found is None:
            raise InvalidBudget(
                "category",
                "budget.category.unknown",
                category=category or "A category",
            )
        resolved_category = found.id

    return kind, amount, code, resolved_category, _valid_month(month)


def _valid_month(month: str | None) -> str | None:
    """A "YYYY-MM" key, or None for a standing budget."""
    if month is None or month == "":
        return None

    try:
        year_text, month_text = month.split("-")
        year, number = int(year_text), int(month_text)
        Date(year, number, 1)
    except (ValueError, TypeError):
        raise InvalidBudget("month", "month.format") from None

    if not 1900 <= year <= 2200:
        raise InvalidBudget("month", "budget.year.unsupported", year=year)

    return f"{year:04d}-{number:02d}"

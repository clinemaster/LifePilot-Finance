"""Savings goals: what someone is saving for, and what they have put aside.

## A balance is a history, added up

A goal is a name, a target and a picture. Nothing stores "saved so far".
Every figure — saved, remaining, the share of the target reached, whether
it is finished — is derived from the goal's [GoalMovement] records, so
the number on the card and the list of movements behind it cannot
disagree. A stored balance would be a second source of truth and the
first thing to go stale.

This is the same decision budgets make, for the same reason, and it is
why a correction to a movement needs no bookkeeping anywhere else.

## Setting money aside is not spending it

A contribution is recorded here and nowhere else. It never becomes a
transaction, so it cannot appear as an expense, cannot move the month's
net, cannot fill a budget bar, and cannot be counted twice by the
reports. A withdrawal is not income for the same reason: the money was
already the user's, and moving it back does not earn anything.

If someone separately records the matching expense or income, that
record stands on its own — because they said so.

## A goal balance is not a bank balance

Nothing here knows where the money physically is. "Saved" means "what
this person says they have set aside toward this", which is why no
figure in this module is ever labelled a cash or account balance.

## Status

Two states, derived, never stored: a goal is complete when its balance
has reached its target, and active otherwise. Deriving it means a
withdrawal that drops a finished goal below its target returns it to
active by itself, with no transition to get wrong.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import date as Date

from . import currencies

CONTRIBUTION = "contribution"
WITHDRAWAL = "withdrawal"
KINDS = (CONTRIBUTION, WITHDRAWAL)

ACTIVE = "active"
COMPLETED = "completed"

#: The pictures the form offers, by key. The app resolves each through
#: its own icon catalogue, so a goal stores a short string rather than a
#: glyph — which is what lets it cross this boundary at all.
ICONS = (
    "savings",
    "education",
    "travel",
    "housing",
    "transport",
    "business",
    "airtime",
    "other",
)

DEFAULT_ICON = "savings"

#: The same limits the app's `SavingsValidator` applies, so the form and
#: the server refuse the same things and a user never meets a rule the
#: screen did not warn them about.
MAX_NAME = 40
MAX_NOTE = 120
MAX_MINOR_UNITS = 10_000_000_000
MAX_YEARS_AHEAD = 20


class InvalidGoal(ValueError):
    """Input that cannot become a goal or a movement, and the field to blame."""

    def __init__(self, field_name: str, message: str) -> None:
        super().__init__(message)
        self.field = field_name
        self.message = message


@dataclass(frozen=True, slots=True)
class SavingsGoal:
    """Something a user is saving toward. The plan only — no balance here."""

    id: int
    name: str
    target: int
    currency: str

    icon: str = DEFAULT_ICON
    description: str = ""

    #: "YYYY-MM-DD", or None. A goal with no date is a goal all the same:
    #: "when I can" is how most emergency funds are actually saved.
    target_date: str | None = None

    created_at: str = ""
    updated_at: str = ""


@dataclass(frozen=True, slots=True)
class GoalMovement:
    """Money into a goal, or money back out of it.

    The amount is a positive magnitude and [kind] carries the direction.
    A savings goal has no ledger sign: putting 50,000 aside and taking
    50,000 back are the same quantity moving opposite ways.
    """

    id: int
    goal_id: int
    kind: str

    #: Always positive.
    amount: int
    currency: str

    #: The day the user says it happened, "YYYY-MM-DD".
    date: str

    note: str = ""

    #: When the server recorded it. Breaks ties between two movements on
    #: the same day, so a history has a stable order.
    created_at: str = ""

    @property
    def is_contribution(self) -> bool:
        return self.kind == CONTRIBUTION

    @property
    def signed(self) -> int:
        return self.amount if self.is_contribution else -self.amount


@dataclass(frozen=True, slots=True)
class GoalProgress:
    """A goal, paired with what has actually been put aside."""

    goal: SavingsGoal

    #: Everything ever put in, and everything ever taken back out. Both
    #: are kept so the current figure can be read as a history rather
    #: than a number that moved on its own.
    contributed: int = 0
    withdrawn: int = 0

    movement_count: int = 0

    #: The date of the most recent movement, or None.
    last_movement: str | None = None

    #: The day the balance first reached the target, or None. Derived by
    #: walking the movements, not stored: a goal that was completed,
    #: withdrawn from and completed again has one answer, and it is the
    #: most recent crossing.
    completed_on: str | None = None

    @property
    def saved(self) -> int:
        """Contributions less withdrawals, floored at zero.

        A goal cannot hold less than nothing. The floor is defensive —
        `db.add_goal_movement` refuses a withdrawal larger than the
        balance — but a corrupted row should not produce a negative
        balance on a screen.
        """
        return max(0, self.contributed - self.withdrawn)

    @property
    def remaining(self) -> int:
        """Still to go. Zero once the target is reached, never negative.

        "You need −120,000 more" is not a sentence anyone should read.
        Saving past the target is reported by [ratio] instead, which is
        the honest place for it.
        """
        return max(0, self.goal.target - self.saved)

    @property
    def ratio(self) -> float:
        """Saved over target. Can pass 1.0, and is not capped.

        Someone who keeps saving past their own target has done better
        than planned, and the figure says so.
        """
        if self.goal.target <= 0:
            return 0.0
        return self.saved / self.goal.target

    @property
    def is_complete(self) -> bool:
        return self.goal.target > 0 and self.saved >= self.goal.target

    @property
    def status(self) -> str:
        return COMPLETED if self.is_complete else ACTIVE


@dataclass(frozen=True, slots=True)
class SavingsBoard:
    """Every goal in one currency, measured."""

    currency: str

    #: Still being saved toward, closest to done first — the goal a user
    #: is about to finish is the one worth seeing, and the one most
    #: likely to get the next contribution.
    active: list[GoalProgress] = field(default_factory=list)

    #: Finished. Kept rather than archived away: they are the evidence
    #: that saving works, which is most of what makes someone start the
    #: next one.
    completed: list[GoalProgress] = field(default_factory=list)

    #: Across the active goals only. Rolling the completed ones in makes
    #: the headline climb every time one finishes, which reads as
    #: progress on what is left when it is the opposite.
    total_saved: int = 0
    total_target: int = 0

    #: Goals held in other currencies, as {code: count}. Never summed
    #: into the totals above — there are no exchange rates in LifePilot.
    other_currencies: dict[str, int] = field(default_factory=dict)

    @property
    def ratio(self) -> float:
        if self.total_target <= 0:
            return 0.0
        return self.total_saved / self.total_target

    @property
    def total_remaining(self) -> int:
        return max(0, self.total_target - self.total_saved)

    @property
    def active_count(self) -> int:
        return len(self.active)

    @property
    def completed_count(self) -> int:
        return len(self.completed)

    @property
    def is_empty(self) -> bool:
        return not self.active and not self.completed


def measure(goal: SavingsGoal, movements: list[GoalMovement]) -> GoalProgress:
    """A goal's progress, from its movements.

    One function, used by the board and by the detail view alike, so the
    figure on a card and the figure on the screen it opens cannot come
    from two different pieces of arithmetic.

    [movements] may arrive in any order; the completion date needs them
    chronological, so they are sorted here rather than trusted.
    """
    contributed = 0
    withdrawn = 0
    last: str | None = None

    for movement in movements:
        if movement.is_contribution:
            contributed += movement.amount
        else:
            withdrawn += movement.amount
        if last is None or movement.date > last:
            last = movement.date

    return GoalProgress(
        goal=goal,
        contributed=contributed,
        withdrawn=withdrawn,
        movement_count=len(movements),
        last_movement=last,
        completed_on=_completed_on(goal.target, movements),
    )


def _completed_on(target: int, movements: list[GoalMovement]) -> str | None:
    """The day the balance last reached the target, or None.

    Walked rather than stored, because a stored date would have to be
    maintained on every movement and unset on every withdrawal that
    dropped the goal back under — two more chances to be wrong about
    something the history already knows.
    """
    if target <= 0:
        return None

    running = 0
    crossed: str | None = None

    for movement in sorted(movements, key=lambda m: (m.date, m.created_at, m.id)):
        was_complete = running >= target
        running = max(0, running + movement.signed)
        if running >= target and not was_complete:
            crossed = movement.date

    return crossed if running >= target else None


def sort_active(progress: list[GoalProgress]) -> list[GoalProgress]:
    """Closest to done first, then the largest target.

    Sorting by amount alone would bury the goal a user is one
    contribution away from finishing under whichever happens to be
    biggest.
    """
    return sorted(progress, key=lambda p: (-p.ratio, -p.goal.target, p.goal.id))


def sort_completed(progress: list[GoalProgress]) -> list[GoalProgress]:
    """Most recently finished first."""
    return sorted(
        progress, key=lambda p: (p.completed_on or "", p.last_movement or ""), reverse=True
    )


# --- validation -----------------------------------------------------------


def validate_goal(
    *,
    name: str | None,
    target: int | None,
    currency: str | None,
    icon: str | None,
    description: str | None,
    target_date: str | None,
    today: Date,
    is_new: bool = True,
) -> dict:
    """Check one goal's fields and return them normalised.

    Raises [InvalidGoal] naming the field, so a form can put the message
    beside the control that produced it.
    """
    clean_name = (name or "").strip()
    if not clean_name:
        raise InvalidGoal("name", "Give this goal a name.")
    if len(clean_name) > MAX_NAME:
        raise InvalidGoal("name", f"Keep the name under {MAX_NAME} characters.")

    if target is None or isinstance(target, bool) or not isinstance(target, int):
        raise InvalidGoal("target_minor", "A target amount is required.")
    if target <= 0:
        # Zero is refused rather than treated as "no target": a goal with
        # nothing to reach has no progress to show, and the figure is
        # almost always half-typed.
        raise InvalidGoal("target_minor", "Enter an amount greater than zero.")
    if target > MAX_MINOR_UNITS:
        raise InvalidGoal("target_minor", "That amount looks too large — check the figure.")

    code = currencies.normalize(currency) if currency else currencies.DEFAULT_CURRENCY
    if not currencies.is_supported(code):
        raise InvalidGoal("currency", f"Unsupported currency: {currency}.")

    chosen_icon = (icon or DEFAULT_ICON).strip().lower()
    if chosen_icon not in ICONS:
        raise InvalidGoal("icon", f"{icon} is not one of the pictures on offer.")

    clean_description = (description or "").strip()
    if len(clean_description) > MAX_NOTE:
        raise InvalidGoal("description", f"Keep it under {MAX_NOTE} characters.")

    return {
        "name": clean_name,
        "target": target,
        "currency": code,
        "icon": chosen_icon,
        "description": clean_description,
        "target_date": _valid_target_date(target_date, today, is_new=is_new),
    }


def _valid_target_date(value: str | None, today: Date, *, is_new: bool) -> str | None:
    if value is None or value == "":
        return None

    try:
        chosen = Date.fromisoformat(str(value).strip())
    except (ValueError, TypeError):
        raise InvalidGoal("target_date", "A date looks like 2026-12-31.") from None

    # Only a newly chosen date has to be ahead. A goal whose date has
    # quietly passed keeps it: the date was true when it was set, and
    # erasing it would lose what the user planned.
    if is_new and chosen < today:
        raise InvalidGoal("target_date", "Choose a date in the future.")
    if chosen.year > today.year + MAX_YEARS_AHEAD:
        raise InvalidGoal("target_date", "That is further ahead than this app plans for.")

    return chosen.isoformat()


def validate_movement(
    *,
    kind: str | None,
    amount: int | None,
    date: str | None,
    note: str | None,
    today: Date,
) -> dict:
    """Check one contribution or withdrawal and return it normalised."""
    if kind not in KINDS:
        raise InvalidGoal(
            "movement_type", 'A movement is a "contribution" or a "withdrawal".'
        )

    if amount is None or isinstance(amount, bool) or not isinstance(amount, int):
        raise InvalidGoal("amount_minor", "An amount is required.")
    if amount <= 0:
        raise InvalidGoal("amount_minor", "Enter an amount greater than zero.")
    if amount > MAX_MINOR_UNITS:
        raise InvalidGoal("amount_minor", "That amount looks too large — check the figure.")

    clean_note = (note or "").strip()
    if len(clean_note) > MAX_NOTE:
        raise InvalidGoal("note", f"Keep it under {MAX_NOTE} characters.")

    return {
        "kind": kind,
        "amount": amount,
        "date": _valid_movement_date(date, today),
        "note": clean_note,
    }


def _valid_movement_date(value: str | None, today: Date) -> str:
    if value is None or value == "":
        return today.isoformat()

    try:
        chosen = Date.fromisoformat(str(value).strip())
    except (ValueError, TypeError):
        raise InvalidGoal("date", "A date looks like 2026-11-29.") from None

    # The user is recording something that happened, not scheduling one.
    if chosen > today:
        raise InvalidGoal("date", "Choose today or a past date.")

    return chosen.isoformat()

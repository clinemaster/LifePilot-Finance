"""When a repeating payment falls due, and nothing else.

Release 2 Phase A. A recurring income or expense is a **financial record
that produces transactions**, so it lives in the engine (Rule 1) behind the
engine's own migration runner, with no ORM model and no Django anywhere
near it (Rule 3). The CLI gets recurring schedules for free as a result.

## This module decides when, and never what

It answers one question — *which dates does this schedule owe?* — and it
writes nothing. Turning a date into a transaction is
`services.generate_due`'s job, and that is deliberate for the same reason
`sweeps.py` decides nothing: the thing holding the arithmetic should be
provable as a table of cases, without a database or a clock.

So, as in `wallet/expiry.py` and `periods.py`, **`today` is an argument
rather than something read from a clock**. `periods.py` states the rule
this follows:

> The one place a timezone matters is deciding what "today" is, and that
> is resolved by the caller: the app sends the anchor date it is showing,
> which it worked out on the device where the user actually is.

That is the whole answer to *the 25th in whose day?* — the same answer the
rest of this engine already gives, and the reason no account-level
timezone setting is needed here.

## The two rules that make it correct

**An occurrence is derived from the anchor, never from the one before it.**
Step from the previous date and a monthly schedule on the 31st goes 31 Jan
-> 28 Feb -> 28 Mar, and the error is permanent: the schedule has silently
become a 28th-of-the-month schedule. So occurrence *k* is computed from the
anchor's **unclamped** day every time, which gives 31 Jan, 28 Feb, 31 Mar,
30 Apr. `_Rhythm.day` is that unclamped day and is the reason this module
is arranged the way it is.

**A date that does not exist is clamped into its month, never spilled out
of it.** The 31st of February is the 28th (or the 29th), not the 3rd of
March. Spilling would move the record into the **next calendar month**, and
a month is the unit every budget in this product is keyed by, so a spill
would quietly bill February's rent to March's food budget. Clamping also
means `day_of_month = 31` is exactly "the last day of the month", which is
how somebody whose rent is due on the last day says so — there is no
separate flag for it, and there does not need to be one.

## A cursor, not a derivation

`Schedule.last_generated_date` is how far a schedule has been carried. Due
dates are the ones strictly after it, which makes a catch-up walk O(what
was missed) rather than O(every occurrence since the start date) — a
schedule running since 2019 would otherwise re-derive two thousand dates on
every request, for ever. It is also what a **paused** schedule resumes
from, and what makes recovery after downtime a walk rather than a
reconciliation.

## Pausing has to mean something

If resuming a schedule generated everything that fell due while it was
paused, pausing would do nothing at all — the rent nobody paid in January
would arrive in April. `resumed` moves the cursor up to the day before
`today`, so the paused window produces nothing and an occurrence falling
*on* the day of the resume still does. `due` returns nothing at all for a
schedule that is not active, so the two halves cannot disagree.

## The catch-up is capped

`MAX_CATCH_UP` bounds one run. A schedule configured with a start date
three years back would otherwise create about eleven hundred daily
transactions inside one request and move every figure in the product at
once. `Due.more` says a remainder is owed, because a remainder nobody is
told about is a silently incomplete ledger.
"""

from __future__ import annotations

import calendar
from collections.abc import Sequence
from dataclasses import dataclass, replace
from datetime import date as Date
from datetime import timedelta

from . import categories as catalogue
from . import currencies
from . import refusals

#: How often a schedule fires.
DAILY = "daily"
WEEKLY = "weekly"
MONTHLY = "monthly"
QUARTERLY = "quarterly"
ANNUALLY = "annually"
CUSTOM = "custom"

FREQUENCIES = (DAILY, WEEKLY, MONTHLY, QUARTERLY, ANNUALLY, CUSTOM)

#: The frequencies that step by whole months, and by how many.
#:
#: Quarterly is three monthly steps rather than its own arithmetic, which
#: is also why `periods.KINDS` was left alone: that tuple answers "which
#: window did they mean" and has no business growing a recurrence rhythm.
MONTH_STEPS = {MONTHLY: 1, QUARTERLY: 3, ANNUALLY: 12}

#: The frequencies that step by whole days.
DAY_STEPS = {DAILY: 1, WEEKLY: 7}

#: Whether a schedule is producing, held, or over.
#:
#: `cancelled` is terminal and deliberately not a deletion: the directive
#: requires that transactions already generated survive a schedule being
#: cancelled, and a row that is gone cannot explain where its transactions
#: came from.
ACTIVE = "active"
PAUSED = "paused"
CANCELLED = "cancelled"

STATUSES = (ACTIVE, PAUSED, CANCELLED)

#: The longest custom interval. A year and a day, so "every 365 days" fits
#: and "every 10 years" — which is a schedule somebody will never see fire
#: and almost certainly a typo — does not.
MAX_INTERVAL_DAYS = 366

#: Matching `savings.MAX_NAME`, because both name the same kind of thing:
#: a short label somebody reads in a list.
MAX_NAME = 40

#: Occurrences one run may generate for one schedule. See the module
#: docstring; the number itself is the owner's decision Q11.
MAX_CATCH_UP = 60

#: How far back a schedule may be anchored. Not a storage limit — a guard
#: against a start date of 1900 turning into a catch-up nobody asked for.
MAX_BACKDATE_DAYS = 366 * 3


class InvalidSchedule(refusals.Refused):
    """A schedule the engine will not store, and which field is wrong."""


@dataclass(frozen=True, slots=True)
class Schedule:
    """One repeating income or expense, as configured.

    Every field a caller may set is here; nothing derived is, because a
    stored "next occurrence" goes stale the moment the clock moves and a
    stale financial date is worse than none — the same reason
    `budgets.BudgetPlan` holds no `spent`.
    """

    kind: str
    name: str
    category: str
    amount_minor: int
    currency: str
    frequency: str
    start_date: Date

    #: Custom only: the gap in days. Zero for every other frequency.
    interval_days: int = 0

    #: Month-stepped only. Zero means "take it from `start_date`".
    day_of_month: int = 0

    #: Weekly only, ISO: 1 is Monday and 7 is Sunday. Zero means "take it
    #: from `start_date`".
    day_of_week: int = 0

    #: Annually only. Zero means "take it from `start_date`".
    month_of_year: int = 0

    #: None is open-ended, which is the ordinary case for a salary.
    end_date: Date | None = None

    status: str = ACTIVE

    #: Whether a generated transaction is already proof money moved.
    #:
    #: The owner's decision Q6, answer C. A salary that lands on the 25th
    #: every month is not a forecast and making somebody confirm it monthly
    #: is a chore they would switch off; variable rental income genuinely
    #: is a forecast. One flag serves both, and Phase B is where it decides
    #: whether a transaction counts.
    autoconfirm: bool = False

    #: How far this has been carried. None means nothing has been
    #: generated yet, so the walk starts at the first occurrence.
    last_generated_date: Date | None = None

    note: str = ""

    id: int | None = None
    created_at: str = ""
    updated_at: str = ""

    @property
    def is_income(self) -> bool:
        return self.kind == catalogue.INCOME

    @property
    def is_active(self) -> bool:
        return self.status == ACTIVE

    @property
    def is_cancelled(self) -> bool:
        return self.status == CANCELLED

    def is_over(self, *, today: Date) -> bool:
        """Whether this can never fire again.

        Cancelled, or past its end date. A **paused** schedule is not over:
        it is held, and the difference is the whole point of having two
        states rather than a boolean.
        """
        if self.is_cancelled:
            return True
        return self.end_date is not None and self.end_date < today


@dataclass(frozen=True, slots=True)
class Due:
    """What a schedule owes, and whether that is all of it."""

    occurrences: tuple[Date, ...] = ()

    #: The cap was reached and more are still owed. A caller says so to the
    #: user rather than letting a remainder sit unmentioned.
    more: bool = False

    def __bool__(self) -> bool:
        return bool(self.occurrences)

    def __len__(self) -> int:
        return len(self.occurrences)


# --- the arithmetic -------------------------------------------------------


@dataclass(frozen=True, slots=True)
class _Rhythm:
    """How one schedule steps, resolved once.

    Two shapes in one type because a caller never sees it: day-stepped
    carries `first` and `step_days`, month-stepped carries the anchor
    month and the **unclamped** day. Keeping the unclamped day is what
    stops a monthly schedule drifting — see the module docstring.
    """

    first: Date
    step_days: int = 0
    year: int = 0
    month: int = 0
    day: int = 0
    step_months: int = 0


def _last_day(year: int, month: int) -> int:
    return calendar.monthrange(year, month)[1]


def _clamped(year: int, month: int, day: int) -> Date:
    """The given day of that month, or its last day if it is shorter."""
    return Date(year, month, min(day, _last_day(year, month)))


def _shifted(year: int, month: int, months: int) -> tuple[int, int]:
    index = year * 12 + (month - 1) + months
    return index // 12, index % 12 + 1


def plus_months(when: Date, months: int) -> Date:
    """`when`, moved by whole months, clamped into the month it lands in.

    Public because this module is not the only thing in the engine that
    has to move a date by months: `voice.extract_goal` turns "within
    twelve months" into a deadline, and a second copy of the clamping
    rule is exactly what the module docstring above forbids. The rule is
    load-bearing in both places for the same reason — 31 January plus one
    month is 28 February, never 3 March.
    """
    year, month = _shifted(when.year, when.month, months)
    return _clamped(year, month, when.day)


def _rhythm(schedule: Schedule) -> _Rhythm:
    """Resolve a schedule's stepping, including its first occurrence.

    The first occurrence is on or after `start_date`, never before it: a
    schedule configured on the 26th for the 25th of the month starts next
    month, because the 25th has already gone.
    """
    if schedule.frequency in DAY_STEPS or schedule.frequency == CUSTOM:
        step = (
            schedule.interval_days
            if schedule.frequency == CUSTOM
            else DAY_STEPS[schedule.frequency]
        )
        first = schedule.start_date
        if schedule.frequency == WEEKLY:
            wanted = schedule.day_of_week or schedule.start_date.isoweekday()
            ahead = (wanted - schedule.start_date.isoweekday()) % 7
            first = schedule.start_date + timedelta(days=ahead)
        return _Rhythm(first=first, step_days=step)

    step_months = MONTH_STEPS[schedule.frequency]
    day = schedule.day_of_month or schedule.start_date.day
    year = schedule.start_date.year
    month = (
        schedule.month_of_year or schedule.start_date.month
        if schedule.frequency == ANNUALLY
        else schedule.start_date.month
    )

    # At most one step in every real case; bounded anyway rather than
    # trusting that, because a `while` over dates is where an infinite loop
    # would hide.
    for _ in range(13):
        candidate = _clamped(year, month, day)
        if candidate >= schedule.start_date:
            return _Rhythm(
                first=candidate,
                year=year,
                month=month,
                day=day,
                step_months=step_months,
            )
        year, month = _shifted(year, month, step_months)

    raise AssertionError("a first occurrence should be reachable in one step")


def _at(rhythm: _Rhythm, index: int) -> Date:
    """Occurrence [index], counting the first as zero."""
    if rhythm.step_days:
        return rhythm.first + timedelta(days=rhythm.step_days * index)
    year, month = _shifted(rhythm.year, rhythm.month, rhythm.step_months * index)
    return _clamped(year, month, rhythm.day)


def occurrence_on(schedule: Schedule, index: int) -> Date:
    """The date of occurrence [index], counting the first as zero.

    Public because it is the thing worth testing as a table: every
    month-end and leap-year case in this module is a statement about this
    function.
    """
    if index < 0:
        raise ValueError("an occurrence index is never negative")
    return _at(_rhythm(schedule), index)


def _first_index_after(rhythm: _Rhythm, when: Date) -> int:
    """The lowest index whose occurrence falls strictly after [when].

    Estimated, then walked **down**. What makes that enough is that the
    estimate is never too low:

    - **day-stepped.** The answer is the smallest *k* with
      `first + k*step > when`, which for a non-negative gap *d* is exactly
      `d // step + 1`. Below `first` the estimate goes negative and is
      clamped to zero, which is also exact — occurrence zero is already
      after `when`.
    - **month-stepped.** Write the months between the anchor and `when` as
      `k*step + rem`, with `0 <= rem < step`. The estimate is `k + 1`. If
      `rem > 0`, occurrence *k* is in an earlier month than `when`, so the
      answer is `k + 1` and the estimate is exact. If `rem == 0`,
      occurrence *k* is in `when`'s own month, so the answer is `k + 1`
      when the clamped day has already passed and *k* when it has not —
      never more than the estimate.

    So the estimate is an upper bound in every case, and the only
    correction that can be needed is downwards. That is not an argument I
    was willing to take on trust: the loops were written in both
    directions first, instrumented across ninety-six schedule shapes and
    twenty thousand calls, and the upward one never executed once while
    the downward one took five thousand steps. The dead half is gone, and
    what replaces it states the invariant instead of silently repairing a
    violation of it — a loop that cannot run is worse than no loop,
    because it makes the line it guards untestable.

    `tests/test_recurrence.py` holds the result against a walk from zero,
    which is the obviously-correct version of this and far too slow to
    ship.
    """
    if rhythm.step_days:
        estimate = (when - rhythm.first).days // rhythm.step_days + 1
    else:
        months = (when.year * 12 + when.month - 1) - (
            rhythm.year * 12 + rhythm.month - 1
        )
        estimate = months // rhythm.step_months + 1

    index = max(0, estimate)
    while index > 0 and _at(rhythm, index - 1) > when:
        index -= 1

    if _at(rhythm, index) <= when:
        raise AssertionError(
            "the occurrence estimate undershot, which the docstring above "
            "argues cannot happen"
        )
    return index


def due(
    schedule: Schedule, *, today: Date, limit: int = MAX_CATCH_UP
) -> Due:
    """Which occurrences this schedule owes, up to and including [today].

    Strictly after `last_generated_date`, never after `end_date`, never
    more than [limit] of them, and nothing at all unless the schedule is
    active — a paused schedule that quietly accrued would make pausing
    meaningless, and a cancelled one is over.
    """
    if not schedule.is_active:
        return Due()

    ceiling = today
    if schedule.end_date is not None and schedule.end_date < ceiling:
        ceiling = schedule.end_date
    if ceiling < schedule.start_date:
        return Due()

    rhythm = _rhythm(schedule)
    index = (
        0
        if schedule.last_generated_date is None
        else _first_index_after(rhythm, schedule.last_generated_date)
    )

    found: list[Date] = []
    while len(found) < limit:
        when = _at(rhythm, index)
        if when > ceiling:
            return Due(tuple(found))
        found.append(when)
        index += 1

    # The cap was reached. Whether anything is actually left is one more
    # step, asked rather than assumed: a schedule owing exactly `limit`
    # occurrences is complete, and reporting a remainder it does not have
    # would put a sentence on the screen about work nobody is waiting for.
    return Due(tuple(found), more=_at(rhythm, index) <= ceiling)


def next_after(schedule: Schedule, *, today: Date) -> Date | None:
    """The next occurrence strictly after [today], or None if there is none.

    What §6's "clearly display the next scheduled occurrence" renders. A
    **paused** schedule still projects a date, because *paused, would next
    be the 25th* is what somebody needs in order to decide whether to
    resume it; a cancelled or finished one answers None.
    """
    if schedule.is_over(today=today):
        return None

    rhythm = _rhythm(schedule)
    when = _at(rhythm, _first_index_after(rhythm, today))
    if schedule.end_date is not None and when > schedule.end_date:
        return None
    return when


def resumed(schedule: Schedule, *, today: Date) -> Schedule:
    """The same schedule, active, owing nothing from before [today].

    The cursor moves to the day before `today`, which skips every
    occurrence that fell due while the schedule was paused and keeps one
    falling *on* the day of the resume. Without this, resuming would
    generate the rent nobody paid in January — and pausing would mean
    nothing at all.

    `max` rather than a plain assignment, because a cursor is never moved
    backwards: that would re-generate what has already been carried, and
    the only thing stopping a duplicate at that point is the occurrence
    key, which is a guard rather than a plan.
    """
    yesterday = today - timedelta(days=1)
    carried = schedule.last_generated_date
    return replace(
        schedule,
        status=ACTIVE,
        last_generated_date=yesterday if carried is None else max(carried, yesterday),
    )


def occurrence_key(*, schedule_id: int, when: Date, owner_id: int) -> str:
    """The idempotency key for one occurrence of one schedule.

    This is the whole duplicate-prevention design, and it rests on two
    things that were already true:

    - `services.create_transaction` takes an `idempotency_key`, so a
      second attempt at the same occurrence returns the first attempt's
      record instead of writing another;
    - `db.update_transaction` **deliberately never recomputes the
      fingerprint**, because it records *where a row came from* and that
      does not change when somebody corrects a typo.

    Together they give both halves of a requirement that fights itself
    under a content hash: an occurrence cannot be generated twice, **and**
    the user may edit what was generated. Neither needed changing.

    The owner joins the key even though `schedule_id` already implies one.
    `services._fingerprint_for` hashes `"client:{key}"` without the owner
    and `transactions.fingerprint` is globally unique, so that namespace is
    shared between accounts; this key stays collision-free on its own terms
    rather than on an argument about how ids happen to be allocated.
    """
    return f"recurring:{int(owner_id)}:{int(schedule_id)}:{when.isoformat()}"


# --- validation -----------------------------------------------------------


def validate(
    *,
    kind: str,
    name: str,
    category: str | None,
    amount_minor: int | None,
    currency: str | None,
    frequency: str,
    start_date: Date,
    interval_days: int | None = None,
    day_of_month: int | None = None,
    day_of_week: int | None = None,
    month_of_year: int | None = None,
    end_date: Date | None = None,
    status: str = ACTIVE,
    autoconfirm: bool = False,
    note: str = "",
    today: Date | None = None,
    custom: Sequence[catalogue.Category] = (),
) -> Schedule:
    """Check one schedule's fields and return it normalised.

    Raises [InvalidSchedule] naming the field, so a form can put the
    sentence beside the control that produced it.

    The fields interact, which is why this validates the whole thing rather
    than one field at a time: an interval belongs to `custom` and to
    nothing else, a weekday belongs to `weekly`, and a window that no
    occurrence can fall inside is a schedule that will never do anything.

    [custom] is the account's own categories (Release 2 Phase E2), and is
    the awkwardly-named one: this module already uses the word `custom`
    for a frequency with its own interval. Two different meanings, both
    the user's word, and renaming either would be worse — so the
    parameter is named for what it holds and `frequency=CUSTOM` keeps its
    own spelling.
    """
    if kind not in (catalogue.INCOME, catalogue.EXPENSE):
        raise InvalidSchedule("kind", "recurring.kind.invalid")

    clean_name = (name or "").strip()
    if not clean_name:
        raise InvalidSchedule("name", "recurring.name.required")
    if len(clean_name) > MAX_NAME:
        raise InvalidSchedule("name", "recurring.name.too_long", limit=MAX_NAME)

    found = catalogue.find(category, kind, custom=custom)
    if found is None:
        raise InvalidSchedule(
            "category",
            "recurring.category.unknown",
            category=category or "A category",
        )

    if (
        amount_minor is None
        or isinstance(amount_minor, bool)
        or not isinstance(amount_minor, int)
    ):
        raise InvalidSchedule("amount_minor", "recurring.amount.required")
    if amount_minor <= 0:
        raise InvalidSchedule("amount_minor", "recurring.amount.not_positive")

    code = currencies.normalize(currency) if currency else currencies.DEFAULT_CURRENCY
    if not currencies.is_supported(code):
        raise InvalidSchedule("currency", "currency.unsupported", code=currency)

    # Neither of these names the value it rejected, and that is deliberate:
    # the value is an id like "monthly", and interpolating it would put an
    # English word in the middle of a Kiswahili sentence. `budget.type.
    # invalid` set the precedent — list the ids in quotes, identically in
    # both languages, and the sentence around them translates cleanly.
    if frequency not in FREQUENCIES:
        raise InvalidSchedule("frequency", "recurring.frequency.unknown")

    if status not in STATUSES:
        raise InvalidSchedule("status", "recurring.status.unknown")

    if not isinstance(start_date, Date):
        raise InvalidSchedule("start_date", "recurring.start.required")

    # Only asked when the caller supplied a day. "Too far back" is a
    # statement about now, and this module never reads a clock — so a
    # caller with no date to offer gets no opinion rather than one computed
    # against `start_date`, which would compare the value to itself and
    # pass whatever it was. Every HTTP caller has a day (`api._today`); the
    # argument is optional so the arithmetic stays testable without one.
    if today is not None and start_date < today - timedelta(days=MAX_BACKDATE_DAYS):
        raise InvalidSchedule(
            "start_date", "recurring.start.too_old", limit=MAX_BACKDATE_DAYS
        )

    if end_date is not None and end_date < start_date:
        raise InvalidSchedule("end_date", "recurring.window.backwards")

    interval = _interval_for(frequency, interval_days)
    month_day = _day_of_month_for(frequency, day_of_month)
    week_day = _day_of_week_for(frequency, day_of_week)
    month = _month_of_year_for(frequency, month_of_year)

    schedule = Schedule(
        kind=kind,
        name=clean_name,
        category=found.id,
        amount_minor=amount_minor,
        currency=code,
        frequency=frequency,
        start_date=start_date,
        interval_days=interval,
        day_of_month=month_day,
        day_of_week=week_day,
        month_of_year=month,
        end_date=end_date,
        status=status,
        autoconfirm=bool(autoconfirm),
        note=(note or "").strip(),
    )

    # Asked last, because it is the only check that needs the rhythm — and
    # the rhythm cannot be resolved until everything it reads is known to
    # be sane. A window with no occurrence in it is refused rather than
    # stored: the alternative is a row that looks configured, says
    # "active", and can never produce anything.
    if end_date is not None and _rhythm(schedule).first > end_date:
        raise InvalidSchedule("end_date", "recurring.window.empty")

    return schedule


def _interval_for(frequency: str, given: int | None) -> int:
    if frequency != CUSTOM:
        if given:
            # Not silently dropped: a caller sending "monthly, every 10
            # days" has misunderstood, and the schedule they would get is
            # not the one they meant. `budgets.validate` refuses an overall
            # budget with a category for the same reason.
            raise InvalidSchedule(
                "interval_days", "recurring.interval.custom_only"
            )
        return 0

    if not given or isinstance(given, bool) or not isinstance(given, int):
        raise InvalidSchedule("interval_days", "recurring.interval.required")
    if not 1 <= given <= MAX_INTERVAL_DAYS:
        raise InvalidSchedule(
            "interval_days",
            "recurring.interval.out_of_range",
            limit=MAX_INTERVAL_DAYS,
        )
    return given


def _day_of_month_for(frequency: str, given: int | None) -> int:
    if not given:
        return 0
    if frequency not in MONTH_STEPS:
        raise InvalidSchedule(
            "day_of_month", "recurring.day_of_month.monthly_only"
        )
    if not 1 <= given <= 31:
        raise InvalidSchedule("day_of_month", "recurring.day_of_month.invalid")
    return given


def _day_of_week_for(frequency: str, given: int | None) -> int:
    if not given:
        return 0
    if frequency != WEEKLY:
        raise InvalidSchedule(
            "day_of_week", "recurring.day_of_week.weekly_only"
        )
    if not 1 <= given <= 7:
        raise InvalidSchedule("day_of_week", "recurring.day_of_week.invalid")
    return given


def _month_of_year_for(frequency: str, given: int | None) -> int:
    if not given:
        return 0
    if frequency != ANNUALLY:
        raise InvalidSchedule(
            "month_of_year", "recurring.month_of_year.annually_only"
        )
    if not 1 <= given <= 12:
        raise InvalidSchedule("month_of_year", "recurring.month_of_year.invalid")
    return given

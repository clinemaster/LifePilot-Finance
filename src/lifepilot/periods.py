"""Windows of time, and where their edges are.

Every figure in a report is "this much, between these two dates", so the
dates have to be decided once, in one place, by the side that computes the
figures. A client that worked out its own month boundaries would eventually
disagree with the server about what October was — usually in the last hour
of the month, in a timezone nobody tested.

## The rules, stated once

* A **day** is one calendar date.
* A **week** runs Monday to Sunday. ISO, and what the app's own week
  selector already shows.
* A **month** is the first to the last of a calendar month.
* A **year** is 1 January to 31 December.
* A **custom** range is inclusive at both ends.

Every boundary is inclusive, because the storage layer compares dates as
`date >= start AND date <= end` and a half-open range would silently drop
whatever happened on the last day.

## Timezones

Transactions carry a plain date, not an instant: a person records lunch on
a day, not at an offset. So periods are plain dates too, and nothing here
converts anything.

The one place a timezone matters is deciding what "today" is, and that is
resolved by the caller: the app sends the anchor date it is showing, which
it worked out on the device where the user actually is. Only when no anchor
is given does the server fall back to its own configured timezone — a
deployment detail documented in `BACKEND_SETUP.md`, not a guess about where
the user is standing.
"""

from __future__ import annotations

import calendar

from . import refusals
from dataclasses import dataclass
from datetime import date as Date, timedelta

DAY = "day"
WEEK = "week"
MONTH = "month"
YEAR = "year"
CUSTOM = "custom"

#: The three Release 2 Phase K added, for §5 of the statements directive.
#:
#: `quarter` and `half` are calendar units like `month` and `year`: they
#: take an anchor anywhere inside the window and resolve to the whole of
#: it, so nobody has to send the 1st of April to mean Q2.
#:
#: **`months` is the one worth reading twice.** It is a span of *whole
#: months* — the first of one to the last of another — which is what §5
#: means by "custom month-to-month periods" and by its own examples:
#: *January to June 2026*, *November 2025 to February 2026*. It is not
#: `custom` with tidier edges: a reader of a statement headed *Jan–Jun
#: 2026* is entitled to assume it covers whole months, and `custom` makes
#: no such promise. Keeping them separate is what lets a comparison know
#: that the window before *Jan–Jun 2026* is *Jul–Dec 2025* rather than
#: "the preceding 181 days".
#:
#: It also carries §5's *multiple consecutive years*: January 2024 to
#: December 2026 is thirty-six whole months, and needs no fourth kind.
QUARTER = "quarter"
HALF = "half"
MONTHS = "months"

KINDS = (DAY, WEEK, MONTH, QUARTER, HALF, YEAR, MONTHS, CUSTOM)

#: Which kinds a **statement** may be asked for.
#:
#: A day and a week are dashboard windows: an income statement for a
#: Tuesday is a thing the arithmetic allows and nobody wants, and offering
#: it would put two entries in a document headed *Income Statement*. The
#: statements endpoints read this rather than `KINDS`.
STATEMENT_KINDS = (MONTH, QUARTER, HALF, YEAR, MONTHS, CUSTOM)

#: The longest custom range the API will answer.
#:
#: Not a database limit — SQLite would scan ten years without complaint —
#: but a guard against a client asking for the year 1 to 9999 and getting a
#: response nobody can use. Five years is longer than any report the screens
#: can draw.
MAX_CUSTOM_DAYS = 366 * 5


class InvalidPeriod(refusals.Refused):
    """A window that cannot be resolved, with the field that caused it."""


@dataclass(frozen=True, slots=True)
class Period:
    """One window, with both edges included."""

    kind: str
    start: Date
    end: Date

    @property
    def days(self) -> int:
        return (self.end - self.start).days + 1

    def is_in_progress(self, today: Date) -> bool:
        """Whether the window is still running.

        What lets a screen say "so far this month" instead of presenting a
        partial total as a finished one, and what stops a comparison
        measuring three weeks against a full month.
        """
        return today <= self.end

    def is_future(self, today: Date) -> bool:
        return self.start > today

    def as_dict(self) -> dict:
        return {
            "kind": self.kind,
            "from": self.start.isoformat(),
            "to": self.end.isoformat(),
            "days": self.days,
        }


def resolve(
    kind: str,
    *,
    anchor: Date | None = None,
    start: Date | None = None,
    end: Date | None = None,
    today: Date | None = None,
) -> Period:
    """The window named by [kind], around [anchor].

    `custom` takes [start] and [end]; everything else takes an [anchor]
    date, which is any day inside the window being asked for — the 17th
    resolves to the whole of that month, and nobody has to send the 1st.
    """
    if kind not in KINDS:
        raise InvalidPeriod("period", "period.unknown", kind=kind)

    today = today or Date.today()

    if kind == CUSTOM:
        return _custom(start, end)

    on = anchor or today

    if kind == DAY:
        return Period(DAY, on, on)

    if kind == WEEK:
        monday = on - timedelta(days=on.weekday())
        return Period(WEEK, monday, monday + timedelta(days=6))

    if kind == MONTH:
        last = calendar.monthrange(on.year, on.month)[1]
        return Period(MONTH, Date(on.year, on.month, 1), Date(on.year, on.month, last))

    if kind == QUARTER:
        first = ((on.month - 1) // 3) * 3 + 1
        return Period(QUARTER, Date(on.year, first, 1), _end_of(on.year, first + 2))

    if kind == HALF:
        first = 1 if on.month <= 6 else 7
        return Period(HALF, Date(on.year, first, 1), _end_of(on.year, first + 5))

    if kind == MONTHS:
        return _months(start, end)

    return Period(YEAR, Date(on.year, 1, 1), Date(on.year, 12, 31))


def _end_of(year: int, month: int) -> Date:
    """The last day of that month, with the month allowed to run past 12.

    So a quarter starting in October ends in month 12 and a half starting
    in July ends in month 12, without either caller doing the arithmetic.
    """
    year, month = year + (month - 1) // 12, (month - 1) % 12 + 1
    return Date(year, month, calendar.monthrange(year, month)[1])


def _months(start: Date | None, end: Date | None) -> Period:
    """A span of whole months, from the first of one to the last of another.

    Both edges are **widened** rather than refused: a caller that sends
    the 17th of March and the 3rd of September means March to September,
    which is what a month-to-month selector produces and what the heading
    on the statement will say. Refusing a date that is not the 1st would
    be refusing the thing the selector cannot avoid sending.
    """
    if start is None or end is None:
        raise InvalidPeriod("from", "period.custom.incomplete")

    first = Date(start.year, start.month, 1)
    last = _end_of(end.year, end.month)
    if first > last:
        raise InvalidPeriod("to", "period.range.backwards")

    span = (last - first).days + 1
    if span > MAX_CUSTOM_DAYS:
        raise InvalidPeriod("to", "period.range.too_long", days=MAX_CUSTOM_DAYS)

    return Period(MONTHS, first, last)


def _custom(start: Date | None, end: Date | None) -> Period:
    if start is None or end is None:
        raise InvalidPeriod("from", "period.custom.incomplete")
    if start > end:
        raise InvalidPeriod("to", "period.range.backwards")

    span = (end - start).days + 1
    if span > MAX_CUSTOM_DAYS:
        raise InvalidPeriod("to", "period.range.too_long", days=MAX_CUSTOM_DAYS)

    return Period(CUSTOM, start, end)


def previous(period: Period) -> Period:
    """The window immediately before this one, of comparable length.

    The comparison a user means by "versus last month" is the same calendar
    unit one step back, not the preceding thirty days — February against
    January is the comparison people make, even though February is shorter.
    A custom range has no calendar unit, so it gets the same number of days
    ending the day before it starts.
    """
    if period.kind == DAY:
        day = period.start - timedelta(days=1)
        return Period(DAY, day, day)

    if period.kind == WEEK:
        monday = period.start - timedelta(days=7)
        return Period(WEEK, monday, monday + timedelta(days=6))

    if period.kind == MONTH:
        first = period.start
        year = first.year - 1 if first.month == 1 else first.year
        month = 12 if first.month == 1 else first.month - 1
        last = calendar.monthrange(year, month)[1]
        return Period(MONTH, Date(year, month, 1), Date(year, month, last))

    if period.kind == QUARTER:
        return _shifted(period, months=3)

    if period.kind == HALF:
        return _shifted(period, months=6)

    if period.kind == YEAR:
        year = period.start.year - 1
        return Period(YEAR, Date(year, 1, 1), Date(year, 12, 31))

    if period.kind == MONTHS:
        # The same number of whole months, immediately before. *Jan–Jun
        # 2026* compares against *Jul–Dec 2025*, which is the comparison
        # §6 asks for by name — and is **not** what counting days back
        # would give, because half-years differ in length by a day or
        # two and the edges would stop being month edges.
        return _shifted(period, months=_months_in(period))

    end = period.start - timedelta(days=1)
    return Period(CUSTOM, end - timedelta(days=period.days - 1), end)


def _months_in(period: Period) -> int:
    return (
        (period.end.year - period.start.year) * 12
        + period.end.month
        - period.start.month
        + 1
    )


def _shifted(period: Period, *, months: int) -> Period:
    """The same window, that many whole months earlier."""
    total = period.start.year * 12 + (period.start.month - 1) - months
    year, month = divmod(total, 12)
    first = Date(year, month + 1, 1)

    return Period(period.kind, first, _end_of(year, month + 1 + months - 1))


@dataclass(frozen=True, slots=True)
class Bucket:
    """One column of a trend chart."""

    start: Date
    end: Date

    #: False for a bucket that has not happened yet. A Thursday in the
    #: future is not a day on which nothing was spent — it is a day that
    #: has not arrived, and a chart that draws it as zero invents a fact.
    possible: bool

    #: 1–12 on an annual chart, so tapping a bar can open that month.
    month_of_year: int | None = None


def buckets(period: Period, *, today: Date) -> list[Bucket]:
    """The trend columns for [period].

    Chosen to match what the approved charts draw:

    * a **day** has no trend — a single figure is not a shape;
    * a **week** is seven days;
    * a **year** is twelve months, always, including the ones that have
      not happened;
    * a **month** or a **custom range** gets up to six even buckets,
      because thirty-one labels do not fit across a phone.
    """
    if period.kind == DAY:
        return []

    if period.kind == WEEK:
        return [
            Bucket(
                start=period.start + timedelta(days=offset),
                end=period.start + timedelta(days=offset),
                possible=period.start + timedelta(days=offset) <= today,
            )
            for offset in range(7)
        ]

    if period.kind == YEAR:
        year = period.start.year
        return [
            Bucket(
                start=Date(year, month, 1),
                end=Date(year, month, calendar.monthrange(year, month)[1]),
                # A month is possible once it has begun. The current month
                # counts: it has days in it that have happened.
                possible=Date(year, month, 1) <= Date(today.year, today.month, 1),
                month_of_year=month,
            )
            for month in range(1, 13)
        ]

    days = period.days
    count = 1 if days <= 1 else (days if days <= 10 else 6)
    span = -(-days // count)  # ceiling division

    columns: list[Bucket] = []
    for index in range(count):
        start = period.start + timedelta(days=span * index)
        if start > period.end:
            # A short final bucket can fall past the end when the window
            # does not divide evenly. Kept so the column count is stable,
            # and marked impossible so it draws as a gap.
            columns.append(Bucket(start=period.end, end=period.end, possible=False))
            continue

        stop = min(start + timedelta(days=span - 1), period.end)
        columns.append(Bucket(start=start, end=stop, possible=start <= today))

    return columns

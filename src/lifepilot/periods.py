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
from dataclasses import dataclass
from datetime import date as Date, timedelta

DAY = "day"
WEEK = "week"
MONTH = "month"
YEAR = "year"
CUSTOM = "custom"

KINDS = (DAY, WEEK, MONTH, YEAR, CUSTOM)

#: The longest custom range the API will answer.
#:
#: Not a database limit — SQLite would scan ten years without complaint —
#: but a guard against a client asking for the year 1 to 9999 and getting a
#: response nobody can use. Five years is longer than any report the screens
#: can draw.
MAX_CUSTOM_DAYS = 366 * 5


class InvalidPeriod(ValueError):
    """A window that cannot be resolved, with the field that caused it."""

    def __init__(self, field: str, message: str) -> None:
        super().__init__(message)
        self.field = field
        self.message = message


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
        raise InvalidPeriod("period", f"Unknown period: {kind}.")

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

    return Period(YEAR, Date(on.year, 1, 1), Date(on.year, 12, 31))


def _custom(start: Date | None, end: Date | None) -> Period:
    if start is None or end is None:
        raise InvalidPeriod("from", "A custom period needs both a start and an end.")
    if start > end:
        raise InvalidPeriod("to", "The end of the range is before its start.")

    span = (end - start).days + 1
    if span > MAX_CUSTOM_DAYS:
        raise InvalidPeriod(
            "to", f"A range cannot be longer than {MAX_CUSTOM_DAYS} days."
        )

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

    if period.kind == YEAR:
        year = period.start.year - 1
        return Period(YEAR, Date(year, 1, 1), Date(year, 12, 31))

    end = period.start - timedelta(days=1)
    return Period(CUSTOM, end - timedelta(days=period.days - 1), end)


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

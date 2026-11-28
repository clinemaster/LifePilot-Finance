"""Where the edges of a window fall.

Almost every reporting bug is a date bug, and almost every date bug is at
a boundary: the last day of a month, the first week of a year, February in
a leap year, January's previous month. These are the cases a report gets
wrong silently — the total is simply a little off, and nobody notices for
a quarter.
"""

from datetime import date

import pytest

from lifepilot import periods


class TestResolving:
    def test_a_day_is_that_day(self):
        window = periods.resolve("day", anchor=date(2026, 11, 17))

        assert window.start == date(2026, 11, 17)
        assert window.end == date(2026, 11, 17)
        assert window.days == 1

    def test_a_week_runs_monday_to_sunday(self):
        # 2026-11-18 is a Wednesday.
        window = periods.resolve("week", anchor=date(2026, 11, 18))

        assert window.start == date(2026, 11, 16)
        assert window.end == date(2026, 11, 22)
        assert window.days == 7

    def test_a_week_anchored_on_its_monday_does_not_move(self):
        window = periods.resolve("week", anchor=date(2026, 11, 16))

        assert window.start == date(2026, 11, 16)

    def test_a_week_anchored_on_its_sunday_stays_in_that_week(self):
        # The off-by-one that turns Sunday into next week.
        window = periods.resolve("week", anchor=date(2026, 11, 22))

        assert window.start == date(2026, 11, 16)
        assert window.end == date(2026, 11, 22)

    def test_a_month_covers_its_whole_month(self):
        window = periods.resolve("month", anchor=date(2026, 11, 17))

        assert window.start == date(2026, 11, 1)
        assert window.end == date(2026, 11, 30)

    @pytest.mark.parametrize(
        "year,month,last",
        [(2026, 2, 28), (2024, 2, 29), (2026, 1, 31), (2026, 4, 30), (2026, 12, 31)],
    )
    def test_a_month_ends_on_its_own_last_day(self, year, month, last):
        window = periods.resolve("month", anchor=date(year, month, 15))

        assert window.end == date(year, month, last)

    def test_a_year_is_january_to_december(self):
        window = periods.resolve("year", anchor=date(2026, 7, 4))

        assert window.start == date(2026, 1, 1)
        assert window.end == date(2026, 12, 31)
        assert window.days == 365

    def test_a_leap_year_has_a_day_more(self):
        assert periods.resolve("year", anchor=date(2024, 7, 4)).days == 366

    def test_an_anchor_anywhere_in_the_window_resolves_the_same_window(self):
        # So a client can send the day it is showing rather than having to
        # work out the first of the month itself.
        for day in (1, 9, 17, 30):
            assert periods.resolve("month", anchor=date(2026, 11, day)).start == date(
                2026, 11, 1
            )

    def test_without_an_anchor_it_uses_today(self):
        window = periods.resolve("month", today=date(2026, 3, 9))

        assert window.start == date(2026, 3, 1)

    def test_an_unknown_period_is_refused(self):
        with pytest.raises(periods.InvalidPeriod) as raised:
            periods.resolve("fortnight")

        assert raised.value.field == "period"


class TestCustomRanges:
    def test_both_ends_are_included(self):
        window = periods.resolve(
            "custom", start=date(2026, 11, 1), end=date(2026, 11, 10)
        )

        assert window.days == 10

    def test_a_single_day_range_is_one_day(self):
        window = periods.resolve(
            "custom", start=date(2026, 11, 5), end=date(2026, 11, 5)
        )

        assert window.days == 1

    def test_backwards_is_refused(self):
        with pytest.raises(periods.InvalidPeriod) as raised:
            periods.resolve("custom", start=date(2026, 11, 20), end=date(2026, 11, 1))

        assert raised.value.field == "to"

    def test_half_a_range_is_refused(self):
        with pytest.raises(periods.InvalidPeriod):
            periods.resolve("custom", start=date(2026, 11, 1))

    def test_an_absurd_range_is_refused(self):
        # Not a database limit; a guard against a request whose answer
        # nobody could use.
        with pytest.raises(periods.InvalidPeriod):
            periods.resolve("custom", start=date(1900, 1, 1), end=date(2200, 1, 1))


class TestThePreviousWindow:
    def test_the_day_before(self):
        window = periods.previous(periods.resolve("day", anchor=date(2026, 11, 1)))

        assert window.start == date(2026, 10, 31)

    def test_the_week_before(self):
        window = periods.previous(periods.resolve("week", anchor=date(2026, 11, 18)))

        assert window.start == date(2026, 11, 9)
        assert window.end == date(2026, 11, 15)

    def test_the_month_before(self):
        window = periods.previous(periods.resolve("month", anchor=date(2026, 11, 17)))

        assert window.start == date(2026, 10, 1)
        assert window.end == date(2026, 10, 31)

    def test_january_goes_back_into_the_previous_year(self):
        # The one every hand-rolled "month - 1" gets wrong.
        window = periods.previous(periods.resolve("month", anchor=date(2026, 1, 9)))

        assert window.start == date(2025, 12, 1)
        assert window.end == date(2025, 12, 31)

    def test_march_goes_back_to_a_shorter_february(self):
        # February against January is the comparison people mean, even
        # though the windows are different lengths.
        window = periods.previous(periods.resolve("month", anchor=date(2026, 3, 9)))

        assert window.end == date(2026, 2, 28)

    def test_the_year_before(self):
        window = periods.previous(periods.resolve("year", anchor=date(2026, 5, 5)))

        assert window.start == date(2025, 1, 1)
        assert window.end == date(2025, 12, 31)

    def test_a_custom_range_gets_the_same_length_before_it(self):
        window = periods.previous(
            periods.resolve("custom", start=date(2026, 11, 10), end=date(2026, 11, 19))
        )

        assert window.end == date(2026, 11, 9)
        assert window.days == 10


class TestWhetherItHasFinished:
    def test_the_current_month_is_in_progress(self):
        window = periods.resolve("month", anchor=date(2026, 11, 1))

        assert window.is_in_progress(date(2026, 11, 17)) is True

    def test_the_last_day_still_counts_as_in_progress(self):
        # The month is not over until it is over: totals on the 30th are
        # still partial.
        window = periods.resolve("month", anchor=date(2026, 11, 1))

        assert window.is_in_progress(date(2026, 11, 30)) is True

    def test_a_finished_month_is_finished(self):
        window = periods.resolve("month", anchor=date(2026, 10, 1))

        assert window.is_in_progress(date(2026, 11, 1)) is False


class TestTrendColumns:
    def test_a_day_has_no_trend(self):
        # A single figure is not a shape.
        window = periods.resolve("day", anchor=date(2026, 11, 17))

        assert periods.buckets(window, today=date(2026, 11, 17)) == []

    def test_a_week_is_seven_days(self):
        window = periods.resolve("week", anchor=date(2026, 11, 18))

        columns = periods.buckets(window, today=date(2026, 11, 18))

        assert len(columns) == 7
        assert columns[0].start == date(2026, 11, 16)
        assert columns[-1].end == date(2026, 11, 22)

    def test_days_that_have_not_happened_are_not_possible(self):
        window = periods.resolve("week", anchor=date(2026, 11, 18))

        columns = periods.buckets(window, today=date(2026, 11, 18))

        assert [c.possible for c in columns] == [True, True, True, False, False, False, False]

    def test_a_year_is_always_twelve_months(self):
        # Including the ones that have not happened: a chart with eleven
        # columns in November would have nowhere to put December.
        window = periods.resolve("year", anchor=date(2026, 6, 1))

        columns = periods.buckets(window, today=date(2026, 6, 15))

        assert len(columns) == 12
        assert [c.month_of_year for c in columns] == list(range(1, 13))
        assert [c.possible for c in columns].count(True) == 6

    def test_a_month_gets_six_columns(self):
        window = periods.resolve("month", anchor=date(2026, 11, 1))

        columns = periods.buckets(window, today=date(2026, 11, 30))

        assert len(columns) == 6
        assert columns[0].start == date(2026, 11, 1)
        assert columns[-1].end == date(2026, 11, 30)

    def test_the_columns_of_a_month_cover_it_exactly_once(self):
        # No gaps and no overlaps, or the totals under the chart would not
        # match the columns in it.
        window = periods.resolve("month", anchor=date(2026, 1, 1))
        columns = periods.buckets(window, today=date(2026, 2, 1))

        covered = []
        for column in columns:
            covered.extend(
                (column.start.toordinal() + offset)
                for offset in range((column.end - column.start).days + 1)
            )

        assert sorted(covered) == list(
            range(window.start.toordinal(), window.end.toordinal() + 1)
        )

    def test_a_short_range_gets_one_column_per_day(self):
        window = periods.resolve(
            "custom", start=date(2026, 11, 1), end=date(2026, 11, 4)
        )

        columns = periods.buckets(window, today=date(2026, 11, 30))

        assert len(columns) == 4

    def test_a_long_range_is_still_six_columns(self):
        window = periods.resolve(
            "custom", start=date(2026, 1, 1), end=date(2026, 12, 31)
        )

        assert len(periods.buckets(window, today=date(2027, 1, 1))) == 6

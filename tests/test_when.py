"""Reading a moment somebody asked to be reminded at.

Phase 3, §5. A table of cases against a **pinned** day, because the whole
module is arithmetic on a date somebody said out loud and the one way to get
that wrong invisibly is to let it read today's real date — the trap
`tests/conftest.py` pins the entire suite against.
"""

from __future__ import annotations

from datetime import date as Date
from datetime import time as Time

import pytest

from lifepilot import voice, when

#: A Wednesday, mid-month, mid-year. Chosen so that no case lands on a month
#: or year boundary by accident and so that every weekday is reachable in
#: both directions.
WEDNESDAY = Date(2026, 12, 16)


def read(sentence: str, *, today: Date = WEDNESDAY) -> when.When:
    return when.read(voice._tokenise(sentence), today=today)


class TestTheDay:
    @pytest.mark.parametrize(
        "sentence,expected",
        [
            ("remind me today", Date(2026, 12, 16)),
            ("nikumbushe leo", Date(2026, 12, 16)),
            ("remind me tomorrow", Date(2026, 12, 17)),
            ("nikumbushe kesho", Date(2026, 12, 17)),
        ],
    )
    def test_days_counted_forward(self, sentence, expected):
        assert read(sentence).date == expected

    def test_a_weekday_is_the_next_one(self):
        # Wednesday the 16th → Monday the 21st.
        assert read('remind me on monday').date == Date(2026, 12, 21)
        assert read('nikumbushe jumatatu').date == Date(2026, 12, 21)

    def test_the_same_weekday_is_a_week_away_and_not_today(self):
        # Said on a Wednesday about Wednesday. Today is what somebody means
        # least often, and seven days is the reading that is stated rather
        # than the one that silently fires in an hour.
        answer = read('remind me on wednesday')

        assert answer.date == Date(2026, 12, 23)
        assert when.ASSUMED_NEXT_WEEK in answer.unclear

    def test_a_weekday_says_what_it_assumed(self):
        assert when.ASSUMED_NEXT_WEEK in read('remind me on friday').unclear

    def test_a_month_is_its_first_day(self):
        assert read('finish the proposal by march').date == Date(2027, 3, 1)

    def test_a_month_that_has_gone_is_next_year(self):
        # Said in December about March. A deadline cannot be in the past.
        assert read('by march', today=Date(2026, 12, 16)).date == Date(2027, 3, 1)

    def test_a_month_still_to_come_is_this_year(self):
        assert read('by december', today=Date(2026, 3, 1)).date == (
            Date(2026, 12, 1)
        )

    def test_next_week_and_next_month(self):
        assert read('remind me next week').date == Date(2026, 12, 23)
        assert read('renew my insurance next month').date == Date(2027, 1, 16)

    def test_a_weekday_wins_over_next_week(self):
        # *"Next Monday"* means the Monday, not seven days from now — the
        # two are different days and the weekday is the specific one.
        assert read('remind me next monday').date == Date(2026, 12, 21)

    def test_the_end_of_a_month_is_clamped_rather_than_spilled(self):
        # `recurrence.py`'s rule: the 31st of February is the 28th and never
        # the 3rd of March. A reminder that spilled would be filed against a
        # month nobody meant.
        assert read('next month', today=Date(2027, 1, 31)).date == (
            Date(2027, 2, 28)
        )

    def test_nothing_said_is_no_date(self):
        assert read('remind me to call john').date is None
        assert read('').is_empty


class TestTheHour:
    def test_an_hour_with_the_morning_named(self):
        answer = read('remind me tomorrow at ten in the morning')

        assert answer.time == Time(10, 0)
        assert when.AMBIGUOUS_MERIDIEM not in answer.unclear

    def test_an_hour_with_the_evening_named(self):
        assert read('remind me at eight in the evening').time == Time(20, 0)
        # *Saa mbili usiku* is eight at night: the Swahili clock starts at
        # sunrise, so its second hour is the clock's eighth.
        assert read('nikumbushe saa mbili usiku').time == Time(20, 0)

    def test_a_bare_hour_is_reported_rather_than_guessed(self):
        # §5's *if a date or time is ambiguous, ask the user to clarify*. A
        # reminder that fires twelve hours late is worse than one that asked.
        answer = read('remind me at ten')

        assert answer.time == Time(10, 0)
        assert when.AMBIGUOUS_MERIDIEM in answer.unclear

    def test_a_written_hour(self):
        assert read('remind me at 14 tomorrow').time == Time(14, 0)

    def test_a_number_that_is_not_an_hour_is_not_read_as_one(self):
        # *"Forty five thousand"* is an amount. Nothing introduces an hour,
        # so nothing is read.
        assert read('i spent forty five thousand on fuel').time is None

    def test_an_amount_after_the_word_at_is_not_an_hour(self):
        # Guarded by the range check rather than by hoping: 45 is not a time.
        assert read('bought it at 45 thousand').time is None

    def test_nothing_said_is_no_time(self):
        assert read('remind me on monday').time is None


class TestTheTwoHalvesAreIndependent:
    """A date without a time and a time without a date are both real."""

    def test_a_date_alone(self):
        answer = read('remind me on monday')

        assert answer.date is not None
        assert answer.time is None
        assert not answer.is_empty

    def test_a_time_alone(self):
        answer = read('remind me at ten in the morning')

        assert answer.date is None
        assert answer.time == Time(10, 0)

    def test_both(self):
        answer = read('nikumbushe kesho saa nne asubuhi')

        assert answer.date == Date(2026, 12, 17)
        # **Ten**, not four. *Saa nne asubuhi* is ten in the morning, and
        # the first version of this file asserted four — the same mistake
        # the reader made, written twice an hour apart.
        assert answer.time == Time(10, 0)


class TestTheRules:
    def test_every_reason_is_reachable(self):
        """A reason nothing can produce reads as handled and is not —
        the dead-ARB-key rule applied to this module's vocabulary."""
        produced = set()
        produced.update(read('remind me on wednesday').unclear)
        produced.update(read('remind me at ten').unclear)

        assert when.ASSUMED_NEXT_WEEK in produced
        assert when.AMBIGUOUS_MERIDIEM in produced

        # `ALREADY_PAST` is declared and produced by nothing **yet**: the
        # reader counts forward, so it cannot read a past date at all. It is
        # here for the caller that validates a date somebody typed over the
        # top of this one, and this assertion is what stops it being
        # forgotten — it fails the day somebody makes it reachable without
        # wording it.
        assert when.ALREADY_PAST in when.REASONS
        assert when.ALREADY_PAST not in produced

    def test_it_knows_no_clock(self):
        """Every rule is a function of the `today` it was given."""
        import pathlib

        source = pathlib.Path(when.__file__).read_text(encoding='utf-8')

        assert 'datetime.now' not in source
        assert 'Date.today' not in source
        assert 'import django' not in source

"""When a repeating payment falls due.

Release 2 Phase A. `recurrence.py` imports no database, no framework and
no clock, so every rule in it can be held as a **table of cases** — the
same arrangement `wallet/expiry.py` gets, and for the same reason: the
awkward cases of calendar arithmetic are most of the cases, and they are
unreadable through a database and a view.

The two properties everything else here is a consequence of:

- **no drift** — occurrence 12 of a 31st-of-the-month schedule is still
  the 31st, because each occurrence is derived from the anchor and never
  from the one before it;
- **no spill** — the 31st of February is the 28th, not the 3rd of March,
  because a month is the unit every budget in this product is keyed by.

A spill is the dangerous one and it is silent: nothing would raise, the
transaction would simply be filed against the next month's budget.
"""

from __future__ import annotations

import calendar
import tempfile
from datetime import date as Date
from datetime import timedelta
from pathlib import Path

import pytest

from lifepilot import db
from lifepilot import recurrence as r


def a_schedule(**overrides) -> r.Schedule:
    """A monthly rent, which is the shape every awkward case starts from."""
    fields = dict(
        kind="expense",
        name="House rent",
        category="housing",
        amount_minor=400_000,
        currency="TZS",
        frequency=r.MONTHLY,
        start_date=Date(2026, 1, 31),
    )
    fields.update(overrides)
    return r.Schedule(**fields)


def walk(schedule: r.Schedule, count: int) -> list[Date]:
    return [r.occurrence_on(schedule, k) for k in range(count)]


# --- the month-end rule ---------------------------------------------------


def test_the_31st_lands_on_the_last_day_of_a_shorter_month():
    """The case the whole module is arranged around.

    February has no 31st. The answer is the 28th — inside February, where
    the schedule says the money moves — and never the 3rd of March, which
    would bill February's rent against March's budget.
    """
    assert walk(a_schedule(), 6) == [
        Date(2026, 1, 31),
        Date(2026, 2, 28),
        Date(2026, 3, 31),
        Date(2026, 4, 30),
        Date(2026, 5, 31),
        Date(2026, 6, 30),
    ]


def test_a_clamped_month_does_not_drift_the_ones_after_it():
    """The property that separates an anchor from a running total.

    Step from the previous occurrence and February turns a 31st schedule
    into a 28th schedule permanently. A year later it must still be the
    31st.
    """
    dates = walk(a_schedule(), 25)

    thirty_firsts = [
        when
        for when in dates
        if when.day == calendar.monthrange(when.year, when.month)[1]
    ]
    assert len(thirty_firsts) == 25, "every occurrence is its month's last day"
    assert dates[12] == Date(2027, 1, 31)
    assert dates[24] == Date(2028, 1, 31)


@pytest.mark.parametrize("day", range(1, 32))
def test_no_occurrence_ever_spills_into_another_month(day):
    """Occurrence k of a monthly schedule is in month (anchor + k). Always.

    Parametrised over every day somebody can choose, for three years, which
    is the generalisation of the table above: a spill at any day on any
    month boundary fails here.
    """
    schedule = a_schedule(start_date=Date(2026, 1, 1), day_of_month=day)

    for index, when in enumerate(walk(schedule, 36)):
        expected = (2026 * 12 + index, )  # month index from January 2026
        assert when.year * 12 + when.month - 1 == expected[0], (index, when)
        assert when.day == min(day, calendar.monthrange(when.year, when.month)[1])


def test_the_29th_of_february_is_the_28th_in_a_common_year():
    assert walk(
        a_schedule(frequency=r.ANNUALLY, start_date=Date(2024, 2, 29)), 5
    ) == [
        Date(2024, 2, 29),
        Date(2025, 2, 28),
        Date(2026, 2, 28),
        Date(2027, 2, 28),
        Date(2028, 2, 29),
    ]


# --- the rhythms ----------------------------------------------------------


def test_quarterly_counts_three_months_from_the_anchor_month():
    """December anchors December, March, June, September — not Jan/Apr/Jul."""
    assert walk(
        a_schedule(frequency=r.QUARTERLY, start_date=Date(2026, 12, 15)), 5
    ) == [
        Date(2026, 12, 15),
        Date(2027, 3, 15),
        Date(2027, 6, 15),
        Date(2027, 9, 15),
        Date(2027, 12, 15),
    ]


def test_quarterly_clamps_as_monthly_does():
    assert walk(
        a_schedule(frequency=r.QUARTERLY, start_date=Date(2026, 12, 31)), 5
    ) == [
        Date(2026, 12, 31),
        Date(2027, 3, 31),
        Date(2027, 6, 30),
        Date(2027, 9, 30),
        Date(2027, 12, 31),
    ]


def test_weekly_finds_its_weekday_forwards_never_backwards():
    """A schedule starts on or after its start date, never before it."""
    sunday = Date(2026, 12, 13)
    assert sunday.isoweekday() == 7

    # Tuesday is earlier in the week than Sunday; the first occurrence is
    # the Tuesday *after* the start, not the one two days before it.
    assert walk(
        a_schedule(frequency=r.WEEKLY, start_date=sunday, day_of_week=2), 3
    ) == [Date(2026, 12, 15), Date(2026, 12, 22), Date(2026, 12, 29)]


def test_a_custom_interval_steps_from_the_anchor():
    assert walk(
        a_schedule(
            frequency=r.CUSTOM, start_date=Date(2026, 1, 20), interval_days=45
        ),
        4,
    ) == [Date(2026, 1, 20), Date(2026, 3, 6), Date(2026, 4, 20), Date(2026, 6, 4)]


def test_daily_is_every_day_including_the_start():
    assert walk(
        a_schedule(frequency=r.DAILY, start_date=Date(2026, 2, 27)), 4
    ) == [Date(2026, 2, 27), Date(2026, 2, 28), Date(2026, 3, 1), Date(2026, 3, 2)]


# --- the first occurrence -------------------------------------------------


def test_a_day_that_has_already_gone_starts_next_month():
    """Configured on the 26th for the 25th: this month's 25th has passed."""
    assert walk(a_schedule(start_date=Date(2026, 12, 26), day_of_month=25), 2) == [
        Date(2027, 1, 25),
        Date(2027, 2, 25),
    ]


def test_a_day_still_to_come_starts_this_month():
    assert walk(a_schedule(start_date=Date(2026, 12, 13), day_of_month=25), 2) == [
        Date(2026, 12, 25),
        Date(2027, 1, 25),
    ]


def test_an_annual_month_earlier_in_the_year_starts_next_year():
    assert walk(
        a_schedule(
            frequency=r.ANNUALLY,
            start_date=Date(2026, 12, 13),
            month_of_year=3,
            day_of_month=15,
        ),
        2,
    ) == [Date(2027, 3, 15), Date(2028, 3, 15)]


def test_an_occurrence_index_is_never_negative():
    with pytest.raises(ValueError):
        r.occurrence_on(a_schedule(), -1)


# --- what a schedule owes -------------------------------------------------


def test_what_is_owed_is_strictly_after_the_cursor_and_up_to_today():
    owed = r.due(
        a_schedule(last_generated_date=Date(2026, 3, 31)), today=Date(2026, 6, 15)
    )

    assert owed.occurrences == (Date(2026, 4, 30), Date(2026, 5, 31))
    assert not owed.more


def test_an_occurrence_falling_today_is_owed_today():
    """Inclusive, for the reason `periods.py` gives: a half-open range
    silently drops whatever happened on the last day."""
    owed = r.due(
        a_schedule(last_generated_date=Date(2026, 2, 28)), today=Date(2026, 3, 31)
    )

    assert owed.occurrences == (Date(2026, 3, 31),)


def test_nothing_is_owed_before_the_first_occurrence():
    assert r.due(a_schedule(), today=Date(2025, 12, 1)).occurrences == ()


def test_a_cursor_of_none_starts_at_the_first_occurrence():
    owed = r.due(a_schedule(), today=Date(2026, 3, 1))

    assert owed.occurrences == (Date(2026, 1, 31), Date(2026, 2, 28))


@pytest.mark.parametrize("held", [r.PAUSED, r.CANCELLED])
def test_a_schedule_that_is_not_active_owes_nothing(held):
    """If a paused schedule accrued, pausing would mean nothing at all."""
    assert r.due(a_schedule(status=held), today=Date(2027, 6, 1)).occurrences == ()


def test_the_end_date_is_a_ceiling_of_its_own():
    owed = r.due(a_schedule(end_date=Date(2026, 3, 15)), today=Date(2027, 1, 1))

    assert owed.occurrences == (Date(2026, 1, 31), Date(2026, 2, 28))


def test_every_occurrence_owed_is_in_order_and_inside_the_window():
    """A property rather than a case, over all six rhythms."""
    for frequency in r.FREQUENCIES:
        schedule = a_schedule(
            frequency=frequency,
            start_date=Date(2026, 1, 15),
            end_date=Date(2026, 11, 30),
            interval_days=11 if frequency == r.CUSTOM else 0,
        )
        owed = r.due(schedule, today=Date(2026, 12, 31)).occurrences

        assert list(owed) == sorted(owed), frequency
        assert len(set(owed)) == len(owed), frequency
        for when in owed:
            assert schedule.start_date <= when <= schedule.end_date, (frequency, when)


def test_the_shortcut_agrees_with_walking_from_the_beginning():
    """`_first_index_after` estimates and walks down; this is the slow,
    obviously-correct version it has to agree with.

    It exists because breaking this module's gates found that the function
    used to correct in *both* directions and the upward loop could never
    run — so the line was untestable, and the estimate's upper-bound
    property was load-bearing and unchecked. Ninety-six shapes against
    three years of cursors is what that property is worth.
    """
    shapes = []
    for frequency in r.FREQUENCIES:
        for start in (
            Date(2026, 1, 1),
            Date(2026, 1, 31),
            Date(2024, 2, 29),
            Date(2026, 12, 26),
        ):
            for day in (0, 1, 15, 28, 29, 30, 31):
                if day and frequency not in r.MONTH_STEPS:
                    continue
                shapes.append(
                    a_schedule(
                        frequency=frequency,
                        start_date=start,
                        day_of_month=day,
                        interval_days=45 if frequency == r.CUSTOM else 0,
                    )
                )

    assert len(shapes) == 96, "the sweep changed shape"
    days = [Date(2026, 1, 1) + timedelta(days=n) for n in range(0, 1100, 11)]
    calls = 0

    for schedule in shapes:
        rhythm = r._rhythm(schedule)
        for when in days:
            slow = 0
            while r._at(rhythm, slow) <= when:
                slow += 1
            assert r._first_index_after(rhythm, when) == slow, (schedule, when)
            calls += 1

    assert calls == 96 * 100


# --- the cap --------------------------------------------------------------


def test_a_long_catch_up_is_capped_and_says_so():
    """A start date three years back must not create a thousand rows."""
    owed = r.due(
        a_schedule(frequency=r.DAILY, start_date=Date(2026, 1, 1)),
        today=Date(2026, 12, 31),
    )

    assert len(owed) == r.MAX_CATCH_UP
    assert owed.more


def test_owing_exactly_the_cap_does_not_claim_a_remainder():
    """`more` is asked, not assumed.

    A schedule owing exactly `MAX_CATCH_UP` occurrences is complete, and
    reporting a remainder it does not have would put a sentence on the
    screen about work nobody is waiting for.
    """
    start = Date(2026, 1, 1)
    owed = r.due(
        a_schedule(frequency=r.DAILY, start_date=start),
        today=start + timedelta(days=r.MAX_CATCH_UP - 1),
    )

    assert len(owed) == r.MAX_CATCH_UP
    assert not owed.more


def test_the_cap_can_be_lowered_by_a_caller():
    owed = r.due(a_schedule(), today=Date(2026, 12, 31), limit=2)

    assert owed.occurrences == (Date(2026, 1, 31), Date(2026, 2, 28))
    assert owed.more


# --- pausing and resuming -------------------------------------------------


def test_resuming_does_not_generate_the_months_that_were_paused():
    """The rent nobody paid in January must not arrive in May.

    Without this, pausing a schedule would be indistinguishable from
    leaving it running.
    """
    paused = a_schedule(status=r.PAUSED, last_generated_date=Date(2026, 1, 31))

    back = r.resumed(paused, today=Date(2026, 5, 10))

    assert back.is_active
    assert r.due(back, today=Date(2026, 5, 10)).occurrences == ()
    assert r.due(back, today=Date(2026, 5, 31)).occurrences == (Date(2026, 5, 31),)


def test_an_occurrence_on_the_day_of_the_resume_is_still_owed():
    """The cursor moves to *yesterday*, not to today, for exactly this."""
    paused = a_schedule(
        frequency=r.DAILY,
        start_date=Date(2026, 1, 1),
        status=r.PAUSED,
        last_generated_date=Date(2026, 1, 5),
    )

    back = r.resumed(paused, today=Date(2026, 3, 1))

    assert r.due(back, today=Date(2026, 3, 1)).occurrences == (Date(2026, 3, 1),)


def test_a_cursor_is_never_moved_backwards_by_a_resume():
    ahead = a_schedule(status=r.PAUSED, last_generated_date=Date(2026, 9, 30))

    back = r.resumed(ahead, today=Date(2026, 5, 10))

    assert back.last_generated_date == Date(2026, 9, 30)


def test_resuming_a_schedule_that_never_generated_starts_from_the_resume():
    back = r.resumed(
        a_schedule(status=r.PAUSED, start_date=Date(2026, 1, 31)),
        today=Date(2026, 5, 10),
    )

    assert back.last_generated_date == Date(2026, 5, 9)
    assert r.due(back, today=Date(2026, 5, 31)).occurrences == (Date(2026, 5, 31),)


# --- the next one ---------------------------------------------------------


def test_the_next_occurrence_is_strictly_after_today():
    assert r.next_after(a_schedule(), today=Date(2026, 4, 30)) == Date(2026, 5, 31)


def test_a_paused_schedule_still_projects_a_next_occurrence():
    """*Paused, would next be the 30th* is what somebody needs in order to
    decide whether to resume it."""
    assert r.next_after(
        a_schedule(status=r.PAUSED), today=Date(2026, 4, 1)
    ) == Date(2026, 4, 30)


def test_a_cancelled_schedule_has_no_next_occurrence():
    assert r.next_after(a_schedule(status=r.CANCELLED), today=Date(2026, 4, 1)) is None


def test_a_schedule_past_its_end_date_has_no_next_occurrence():
    assert (
        r.next_after(a_schedule(end_date=Date(2026, 3, 1)), today=Date(2026, 4, 1))
        is None
    )


def test_the_last_occurrence_before_an_end_date_has_nothing_after_it():
    assert (
        r.next_after(a_schedule(end_date=Date(2026, 6, 10)), today=Date(2026, 6, 1))
        is None
    ), "the June occurrence is the 30th, which is past the end date"


# --- the occurrence key ---------------------------------------------------


def test_the_same_occurrence_always_has_the_same_key():
    first = r.occurrence_key(schedule_id=7, when=Date(2026, 12, 1), owner_id=3)
    again = r.occurrence_key(schedule_id=7, when=Date(2026, 12, 1), owner_id=3)

    assert first == again


def test_a_different_occurrence_has_a_different_key():
    keys = {
        r.occurrence_key(schedule_id=7, when=when, owner_id=3)
        for when in (Date(2026, 12, 1), Date(2027, 1, 1))
    }
    assert len(keys) == 2


def test_the_key_carries_the_owner_and_the_schedule():
    """`services._fingerprint_for` hashes the key without the owner and
    `transactions.fingerprint` is globally unique, so that namespace is
    shared between accounts. This key does not rely on how ids happen to
    be allocated to stay out of another account's way."""
    mine = r.occurrence_key(schedule_id=7, when=Date(2026, 12, 1), owner_id=3)
    theirs = r.occurrence_key(schedule_id=7, when=Date(2026, 12, 1), owner_id=4)
    other = r.occurrence_key(schedule_id=8, when=Date(2026, 12, 1), owner_id=3)

    assert mine != theirs
    assert mine != other


# --- validation -----------------------------------------------------------


def valid(**overrides) -> dict:
    fields = dict(
        kind="expense",
        name="House rent",
        category="housing",
        amount_minor=400_000,
        currency="TZS",
        frequency=r.MONTHLY,
        start_date=Date(2026, 1, 31),
    )
    fields.update(overrides)
    return fields


def test_a_good_schedule_comes_back_normalised():
    schedule = r.validate(**valid(name="  House rent  ", note="  ground floor  "))

    assert schedule.name == "House rent"
    assert schedule.note == "ground floor"
    assert schedule.status == r.ACTIVE
    assert schedule.autoconfirm is False
    assert schedule.last_generated_date is None


#: Every refusal this module can produce: the fields to send, the field it
#: must name, and the code it must carry.
#:
#: A table rather than a test each, for the reason `expiry.py` gives — the
#: awkward cases are most of the cases — and it doubles as the list a
#: reader checks against `refusals.CATALOGUE`.
REFUSALS = [
    (valid(kind="transfer"), "kind", "recurring.kind.invalid"),
    (valid(name="   "), "name", "recurring.name.required"),
    (valid(name="x" * 41), "name", "recurring.name.too_long"),
    (valid(category="salary"), "category", "recurring.category.unknown"),
    (valid(category=None), "category", "recurring.category.unknown"),
    (valid(amount_minor=None), "amount_minor", "recurring.amount.required"),
    (valid(amount_minor=True), "amount_minor", "recurring.amount.required"),
    (valid(amount_minor=0), "amount_minor", "recurring.amount.not_positive"),
    (valid(amount_minor=-1), "amount_minor", "recurring.amount.not_positive"),
    (valid(currency="XYZ"), "currency", "currency.unsupported"),
    (valid(frequency="fortnightly"), "frequency", "recurring.frequency.unknown"),
    (valid(status="stopped"), "status", "recurring.status.unknown"),
    (valid(start_date="2026-01-31"), "start_date", "recurring.start.required"),
    (
        valid(end_date=Date(2025, 12, 1)),
        "end_date",
        "recurring.window.backwards",
    ),
    (
        valid(start_date=Date(2026, 1, 1), day_of_month=31, end_date=Date(2026, 1, 20)),
        "end_date",
        "recurring.window.empty",
    ),
    (
        valid(frequency=r.CUSTOM),
        "interval_days",
        "recurring.interval.required",
    ),
    (
        valid(frequency=r.CUSTOM, interval_days=0),
        "interval_days",
        "recurring.interval.required",
    ),
    (
        valid(frequency=r.CUSTOM, interval_days=400),
        "interval_days",
        "recurring.interval.out_of_range",
    ),
    (
        valid(interval_days=10),
        "interval_days",
        "recurring.interval.custom_only",
    ),
    (
        valid(frequency=r.WEEKLY, day_of_month=10),
        "day_of_month",
        "recurring.day_of_month.monthly_only",
    ),
    (
        valid(day_of_month=32),
        "day_of_month",
        "recurring.day_of_month.invalid",
    ),
    (
        valid(day_of_week=3),
        "day_of_week",
        "recurring.day_of_week.weekly_only",
    ),
    (
        valid(frequency=r.WEEKLY, day_of_week=8),
        "day_of_week",
        "recurring.day_of_week.invalid",
    ),
    (
        valid(month_of_year=4),
        "month_of_year",
        "recurring.month_of_year.annually_only",
    ),
    (
        valid(frequency=r.ANNUALLY, month_of_year=13),
        "month_of_year",
        "recurring.month_of_year.invalid",
    ),
    (
        valid(start_date=Date(2020, 1, 1), today=Date(2026, 12, 13)),
        "start_date",
        "recurring.start.too_old",
    ),
]


@pytest.mark.parametrize("fields, field, code", REFUSALS)
def test_a_schedule_the_engine_will_not_store(fields, field, code):
    with pytest.raises(r.InvalidSchedule) as refused:
        r.validate(**fields)

    assert refused.value.field == field
    assert refused.value.code == code


def test_every_refusal_in_that_table_has_words_in_both_languages():
    """The catalogue is checked wholesale by `tests/test_api_refusals.py`;
    this asserts the subset this module raises, so a code added here
    without a sentence fails in the file that added it."""
    from lifepilot import refusals

    for _, _, code in REFUSALS:
        assert code in refusals.CATALOGUE, code
        words = refusals.CATALOGUE[code]
        assert words[refusals.ENGLISH].strip()
        assert words[refusals.SWAHILI].strip()
        assert words[refusals.ENGLISH] != words[refusals.SWAHILI], code


def test_a_backdated_start_is_allowed_when_no_day_was_offered():
    """"Too far back" is a statement about now, and this module never reads
    a clock. A caller with no date to offer gets no opinion."""
    assert r.validate(**valid(start_date=Date(2020, 1, 1))).start_date == Date(
        2020, 1, 1
    )


def test_the_window_check_allows_an_end_date_the_first_occurrence_reaches():
    schedule = r.validate(
        **valid(start_date=Date(2026, 1, 1), day_of_month=31, end_date=Date(2026, 2, 1))
    )

    assert schedule.end_date == Date(2026, 2, 1)
    assert r.due(schedule, today=Date(2026, 6, 1)).occurrences == (Date(2026, 1, 31),)


# --- storage --------------------------------------------------------------


@pytest.fixture()
def ledger():
    """A database of its own, because these tests write schedules.

    Not the shared `conn` fixture: this file is otherwise clock-free and
    database-free, and a storage test that borrowed the suite's connection
    would make the arithmetic above look like it needed one.
    """
    path = Path(tempfile.mkdtemp()) / "recurrence.db"
    with db.connect(path) as conn:
        db.migrate(conn)
        yield conn


def test_a_schedule_survives_a_round_trip(ledger):
    schedule = r.validate(
        **valid(
            frequency=r.CUSTOM,
            interval_days=45,
            end_date=Date(2027, 6, 30),
            note="ground floor",
        )
    )

    new_id = db.add_recurring_schedule(ledger, schedule, owner_id=1)
    stored = db.get_recurring_schedule(ledger, new_id, owner_id=1)

    assert stored.name == schedule.name
    assert stored.frequency == r.CUSTOM
    assert stored.interval_days == 45
    assert stored.start_date == schedule.start_date
    assert stored.end_date == Date(2027, 6, 30)
    assert stored.note == "ground floor"
    assert stored.last_generated_date is None
    assert stored.autoconfirm is False


def test_a_schedule_belongs_to_one_account(ledger):
    """Rule 5 at the storage layer: the owner is a required argument and a
    stranger's id answers nothing rather than somebody else's row."""
    new_id = db.add_recurring_schedule(
        ledger, r.validate(**valid()), owner_id=1
    )

    assert db.get_recurring_schedule(ledger, new_id, owner_id=2) is None
    assert db.list_recurring_schedules(ledger, owner_id=2) == []
    assert len(db.list_recurring_schedules(ledger, owner_id=1)) == 1


def test_the_cursor_only_moves_forward(ledger):
    """Conditional in the `WHERE` clause, the same shape as
    `jobs.queue.claim`: two generators at once cannot leave the cursor
    behind where one of them found it."""
    new_id = db.add_recurring_schedule(ledger, r.validate(**valid()), owner_id=1)

    assert db.carry_recurring_schedule(
        ledger, new_id, carried=Date(2026, 3, 31), owner_id=1
    )
    assert not db.carry_recurring_schedule(
        ledger, new_id, carried=Date(2026, 2, 28), owner_id=1
    )
    assert not db.carry_recurring_schedule(
        ledger, new_id, carried=Date(2026, 3, 31), owner_id=1
    ), "carrying to where it already is moves nothing"

    stored = db.get_recurring_schedule(ledger, new_id, owner_id=1)
    assert stored.last_generated_date == Date(2026, 3, 31)


def test_a_cursor_cannot_be_carried_by_another_account(ledger):
    new_id = db.add_recurring_schedule(ledger, r.validate(**valid()), owner_id=1)

    assert not db.carry_recurring_schedule(
        ledger, new_id, carried=Date(2026, 3, 31), owner_id=2
    )
    assert db.get_recurring_schedule(ledger, new_id, owner_id=1).last_generated_date is None


def test_an_edit_cannot_move_the_cursor(ledger):
    """"I corrected the amount" must not re-generate three months of
    transactions, so `update` does not write that column at all."""
    new_id = db.add_recurring_schedule(ledger, r.validate(**valid()), owner_id=1)
    db.carry_recurring_schedule(ledger, new_id, carried=Date(2026, 5, 31), owner_id=1)

    changed = r.validate(**valid(amount_minor=450_000))
    assert db.update_recurring_schedule(ledger, new_id, changed, owner_id=1)

    stored = db.get_recurring_schedule(ledger, new_id, owner_id=1)
    assert stored.amount_minor == 450_000
    assert stored.last_generated_date == Date(2026, 5, 31)


def test_an_edit_by_another_account_changes_nothing(ledger):
    new_id = db.add_recurring_schedule(ledger, r.validate(**valid()), owner_id=1)

    assert not db.update_recurring_schedule(
        ledger, new_id, r.validate(**valid(amount_minor=1)), owner_id=2
    )
    assert db.get_recurring_schedule(ledger, new_id, owner_id=1).amount_minor == 400_000


def test_schedules_can_be_listed_by_status(ledger):
    db.add_recurring_schedule(ledger, r.validate(**valid(name="Rent")), owner_id=1)
    db.add_recurring_schedule(
        ledger,
        r.validate(**valid(name="Internet", status=r.PAUSED)),
        owner_id=1,
    )

    assert [s.name for s in db.list_recurring_schedules(ledger, owner_id=1)] == [
        "Internet",
        "Rent",
    ]
    assert [
        s.name
        for s in db.list_recurring_schedules(ledger, owner_id=1, status=r.ACTIVE)
    ] == ["Rent"]


def test_a_purge_takes_the_schedules_with_it(ledger):
    """`OWNED_TABLES` is what makes this work, and
    `tests/test_ownership.py` is what fails the build if a table carrying
    `user_id` is left out of it."""
    db.add_recurring_schedule(ledger, r.validate(**valid()), owner_id=1)
    db.add_recurring_schedule(ledger, r.validate(**valid()), owner_id=2)

    removed = db.forget_owner(ledger, owner_id=1)

    assert removed["recurring_schedules"] == 1
    assert db.list_recurring_schedules(ledger, owner_id=1) == []
    assert len(db.list_recurring_schedules(ledger, owner_id=2)) == 1

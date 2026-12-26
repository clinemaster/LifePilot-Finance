"""When somebody wants to be reminded, read out of what they said.

Phase 3, §5. A **forward**-looking date and time reader, and that direction
is the whole reason this module exists rather than another branch in
`voice._date_in`.

## Why the existing reader could not be widened

`voice._date_in` reads the date of a **transaction** — money that has
already moved — and says so in its own code: *"a date in the future is a
misheard date, not a plan."* It takes `jana`/`yesterday`/`juzi` and refuses
anything after today. Every weekday name is in `_VAGUE_DATES`, which sends
the date to the user for review, because *"on Monday"* about a payment means
the Monday that has gone.

A reminder is the opposite in every one of those respects: *"on Monday"*
means the Monday that is coming, *"kesho"* is tomorrow rather than a
misheard yesterday, and a date in the past is the thing that is wrong.
Teaching one function both directions would mean a flag that reverses its
every rule, which is two functions sharing a name.

## Ambiguity is reported, never resolved

§5 asks that an ambiguous date or time be put to the user. So this returns
**three** things — a date, a time, and what was unclear — and the caller
puts the third on the confirmation screen. Two cases are deliberately
unclear rather than guessed:

- **A bare hour.** *"At ten"* is ten in the morning or ten at night, and
  Kiswahili's clock makes it worse: *saa nne* is ten o'clock, counting from
  dawn. Where nothing says which, the hour comes back with
  [AMBIGUOUS_MERIDIEM] rather than a guess, because a reminder that fires
  twelve hours late is worse than one that asked.
- **A weekday with no week.** *"Monday"* on a Monday is today or in seven
  days. This reads it as **the next one that is not today**, and says so
  with [ASSUMED_NEXT_WEEK] — an assumption that is stated is one somebody
  can correct in a tap.

## Nothing here knows the clock

`today` and `now` are arguments. The module imports no clock and no
database, so every rule is a table of cases — and a test can ask what
*"tomorrow"* means on a date of its choosing rather than on the day the
suite happens to run, which is the trap `tests/conftest.py` pins the whole
suite against.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date as Date
from datetime import time as Time

#: The hour was named without saying morning or evening.
AMBIGUOUS_MERIDIEM = "meridiem"

#: A weekday was named with no week, and the next one was assumed.
ASSUMED_NEXT_WEEK = "next_week"

#: A date was named that has already gone.
ALREADY_PAST = "past"

#: Every reason, so a caller can word them all without inventing one.
REASONS = (AMBIGUOUS_MERIDIEM, ASSUMED_NEXT_WEEK, ALREADY_PAST)


@dataclass(frozen=True, slots=True)
class When:
    """A moment somebody asked for, and what about it was unclear.

    [date] and [time] are independent: *"on Monday"* has a date and no time,
    *"at ten"* has a time and no date, and *"tomorrow at ten"* has both. A
    caller decides what to do with half an answer — a reminder with a date
    and no time is a reminder at whatever hour the product defaults to, and
    saying so is better than inventing an hour here.
    """

    date: Date | None = None
    time: Time | None = None

    #: What was unclear, from [REASONS]. Empty when nothing was.
    unclear: tuple[str, ...] = ()

    @property
    def is_empty(self) -> bool:
        return self.date is None and self.time is None


#: Weekdays, Monday first, in both languages.
_WEEKDAYS = {
    "monday": 0,
    "jumatatu": 0,
    "tuesday": 1,
    "jumanne": 1,
    "wednesday": 2,
    "jumatano": 2,
    "thursday": 3,
    "alhamisi": 3,
    "friday": 4,
    "ijumaa": 4,
    "saturday": 5,
    "jumamosi": 5,
    "sunday": 6,
    "jumapili": 6,
}

#: Days counted forward from today.
_DAYS_AHEAD = {
    "today": 0,
    "leo": 0,
    "tomorrow": 1,
    "kesho": 1,
    "overmorrow": 2,
    "kesho kutwa": 2,
}

#: Words that push a month forward. *"Next month"*, *"mwezi ujao"*.
_NEXT = frozenset({"next", "ujao", "unaofuata", "ijayo", "kijacho"})

#: The unit a `next` applies to.
_WEEK = frozenset({"week", "wiki"})
_MONTH = frozenset({"month", "mwezi"})

#: Months, for *"by December"* and *"ifikapo Desemba"*.
_MONTHS = {
    "january": 1,
    "januari": 1,
    "february": 2,
    "februari": 2,
    "march": 3,
    "machi": 3,
    "april": 4,
    "aprili": 4,
    "may": 5,
    "mei": 5,
    "june": 6,
    "juni": 6,
    "july": 7,
    "julai": 7,
    "august": 8,
    "agosti": 8,
    "september": 9,
    "septemba": 9,
    "october": 10,
    "oktoba": 10,
    "november": 11,
    "novemba": 11,
    "december": 12,
    "desemba": 12,
}

#: Words that say which half of the day an hour is in.
_MORNING = frozenset({"morning", "asubuhi", "am"})
_AFTERNOON = frozenset({"afternoon", "mchana"})
_EVENING = frozenset({"evening", "night", "jioni", "usiku", "pm"})

#: Numbers an hour can be said as, in both languages. Only one to twelve:
#: a clock does not go higher in speech, and *"saa kumi na tatu"* is thirteen
#: o'clock in Kiswahili's own reckoning rather than an hour anybody says.
_HOURS = {
    "one": 1,
    "moja": 1,
    "two": 2,
    "mbili": 2,
    "three": 3,
    "tatu": 3,
    "four": 4,
    "nne": 4,
    "five": 5,
    "tano": 5,
    "six": 6,
    "sita": 6,
    "seven": 7,
    "saba": 7,
    "eight": 8,
    "nane": 8,
    "nine": 9,
    "tisa": 9,
    "ten": 10,
    "kumi": 10,
    "eleven": 11,
    "kumi na moja": 11,
    "twelve": 12,
    "kumi na mbili": 12,
}

#: What a bare hour becomes where the sentence does not say.
#:
#: Nothing. The hour is returned with [AMBIGUOUS_MERIDIEM] and the caller
#: asks — see the module docstring on why a guess is worse than a question.
_AT = frozenset({"at", "saa", "majira"})

#: Which of those words introduces an hour counted **from dawn**.
#:
#: See `_hour_in`. Kept beside `_AT` rather than inferred from the language
#: of the sentence, because a bilingual speaker says *"remind me saa nne"*
#: and the word they used is the better evidence than the sentence's
#: dominant language.
_SWAHILI_CLOCK = frozenset({"saa", "majira"})


def read(words: list[str], *, today: Date) -> When:
    """What moment [words] asks for, forward from [today].

    [words] is a tokenised, lowercased sentence — `voice._tokenise`'s
    output, passed in so one sentence is split once and every reader sees
    the same words.
    """
    if not words:
        return When()

    unclear: list[str] = []
    date = _date_in(words, today=today, unclear=unclear)
    time = _time_in(words, unclear=unclear)

    return When(date=date, time=time, unclear=tuple(unclear))


def _date_in(words: list[str], *, today: Date, unclear: list[str]) -> Date | None:
    """The day, counting **forward**."""
    present = set(words)

    # 1. Today, tomorrow, the day after. The plainest thing somebody says.
    for word in words:
        ahead = _DAYS_AHEAD.get(word)
        if ahead is not None:
            return _plus_days(today, ahead)

    # 2. A weekday. The next one that is **not today**, which is the
    #    assumption named in the docstring and reported rather than hidden.
    for word in words:
        weekday = _WEEKDAYS.get(word)
        if weekday is None:
            continue
        ahead = (weekday - today.weekday()) % 7
        if ahead == 0:
            ahead = 7
        unclear.append(ASSUMED_NEXT_WEEK)
        return _plus_days(today, ahead)

    # 3. A named month: *"by December"*, *"ifikapo Desemba"*. The first of
    #    it, in the next year where it has already gone — a deadline said in
    #    December about March is next March.
    for word in words:
        month = _MONTHS.get(word)
        if month is None:
            continue
        year = today.year if month >= today.month else today.year + 1
        return Date(year, month, 1)

    # 4. *"Next week"*, *"next month"*. Last, because a sentence that also
    #    names a weekday meant the weekday.
    if present & _NEXT:
        if present & _WEEK:
            return _plus_days(today, 7)
        if present & _MONTH:
            return _next_month(today)

    return None


def _time_in(words: list[str], *, unclear: list[str]) -> Time | None:
    """The hour, where one was said."""
    hour = _hour_in(words)
    if hour is None:
        return None

    present = set(words)

    if present & _MORNING:
        return Time(hour % 12, 0)
    if present & _AFTERNOON:
        return Time(12 if hour == 12 else (hour % 12) + 12, 0)
    if present & _EVENING:
        return Time((hour % 12) + 12, 0)

    # Nothing said which half of the day. The hour stands as it was said and
    # the caller asks — a reminder twelve hours out is worse than a question.
    unclear.append(AMBIGUOUS_MERIDIEM)
    return Time(hour % 24, 0)


def _hour_in(words: list[str]) -> int | None:
    """An hour, written or spoken, after a word that introduces one.

    ## Kiswahili counts from dawn, and that is not a detail

    *Saa nne asubuhi* is **ten** in the morning, not four: the Swahili clock
    starts at sunrise, so its hour N is N + 6 on the clock a phone shows. The
    introducing word is what says which reckoning is in use — `saa` for one,
    `at` for the other — which is the only signal available and is reliable
    because nobody says *"saa"* about an English hour or *"at"* about a
    Swahili one.

    This was wrong in the first version of this module, and the test that
    passed over it was wrong in the same direction: it asserted that *"saa
    nne asubuhi"* was 04:00 because the same mistake was made twice, an hour
    apart, by somebody who knew better. A reminder six hours early is the
    kind of defect a user reports as *"it just does not work"*.
    """
    for index, word in enumerate(words):
        if word not in _AT:
            continue

        swahili = word in _SWAHILI_CLOCK

        for later in words[index + 1 : index + 4]:
            if later.isdigit():
                value = int(later)
                if 0 <= value <= 23:
                    return _from_dawn(value) if swahili else value
            spoken = _HOURS.get(later)
            if spoken is not None:
                return _from_dawn(spoken) if swahili else spoken

    return None


def _from_dawn(hour: int) -> int:
    """A Swahili hour as the hour a clock shows.

    Six later, wrapped into twelve — *saa sita* is noon or midnight, which
    is why the wrap is `% 12` and not a clamp.
    """
    return ((hour + 6 - 1) % 12) + 1


def _plus_days(day: Date, days: int) -> Date:
    from datetime import timedelta

    return day + timedelta(days=days)


def _next_month(day: Date) -> Date:
    """The same day next month, clamped into it.

    `recurrence.py`'s rule, and for its reason: the 31st of February is the
    28th and never the 3rd of March. A reminder that spilled into the next
    month would be filed against a month nobody meant.
    """
    import calendar

    year = day.year + (1 if day.month == 12 else 0)
    month = 1 if day.month == 12 else day.month + 1
    last = calendar.monthrange(year, month)[1]
    return Date(year, month, min(day.day, last))

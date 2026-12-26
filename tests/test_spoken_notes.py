"""Reading a note or a reminder out of a spoken sentence.

Phase 3, §4 and §5. A corpus again, because what this reader does — take a
sentence apart into a title and keep the rest — is exactly the kind of rule
that looks right on three hand-picked examples and mangles the fourth.
"""

from __future__ import annotations

from datetime import date as Date
from datetime import time as Time

import pytest

from lifepilot import intent, spoken_notes, when

#: A Wednesday, as in `test_when.py`, so the two files' dates agree.
WEDNESDAY = Date(2026, 12, 16)


def read(sentence: str, *, today: Date = WEDNESDAY) -> spoken_notes.SpokenNote:
    return spoken_notes.read(sentence, today=today)


# --- the corpus -----------------------------------------------------------

CORPUS = [
    # (sentence, intent, title)
    (
        'Remind me to submit the report on Monday',
        intent.REMINDER,
        'Submit the report',
    ),
    (
        'Nikumbushe kuwasilisha ripoti siku ya Jumatatu',
        intent.REMINDER,
        'Kuwasilisha ripoti',
    ),
    (
        'Remind me to call John tomorrow at ten in the morning',
        intent.REMINDER,
        'Call John',
    ),
    (
        'Nikumbushe kumpigia simu Juma kesho saa nne asubuhi',
        intent.REMINDER,
        'Kumpigia simu Juma',
    ),
    (
        'Create a task to renew my insurance next month',
        intent.REMINDER,
        'Renew my insurance',
    ),
    (
        'Create a note about the new business idea',
        intent.NOTE,
        'The new business idea',
    ),
    (
        'Remember that I discussed the project with my manager',
        intent.NOTE,
        'I discussed the project with my manager',
    ),
    (
        'Niandikie dokezo kuhusu wazo jipya la biashara',
        intent.NOTE,
        'Wazo jipya la biashara',
    ),
    (
        'Kumbuka nimezungumza na meneja kuhusu mradi',
        intent.NOTE,
        'Nimezungumza na meneja kuhusu mradi',
    ),
    (
        'Add these points to my meeting notes',
        intent.NOTE,
        'Add these points to my meeting notes',
    ),
]


@pytest.mark.parametrize('sentence,kind,title', CORPUS)
def test_the_corpus(sentence, kind, title):
    answer = read(sentence)

    assert answer.intent == kind, sentence
    assert answer.title == title, sentence


class TestNothingIsLost:
    """§4's safe reading of *title and content extraction*."""

    def test_the_body_is_every_word_that_was_said(self):
        said = 'Remind me to submit the report on Monday'

        assert read(said).body == said

    def test_even_when_the_title_is_a_fragment_of_it(self):
        answer = read('Create a note about the new business idea')

        assert answer.title == 'The new business idea'
        assert answer.body == 'Create a note about the new business idea'

    def test_a_sentence_with_no_lead_in_titles_as_itself(self):
        # Nothing to shorten is not a failure: the sentence is a usable
        # title, and an honest one.
        answer = read('Add these points to my meeting notes')

        assert answer.title == answer.body

    def test_a_long_sentence_is_cut_for_the_title_and_kept_in_the_body(self):
        said = 'Remember that ' + 'the quarterly review went well and ' * 6
        answer = read(said)

        assert len(answer.title) <= spoken_notes.MAX_TITLE
        # `.strip()`ped, which is not losing a word: a transcript has no
        # meaningful whitespace at its edges, and the claim this group makes
        # is about what was *said*.
        assert answer.body == said.strip()


class TestTheReminder:
    def test_a_day_and_an_hour(self):
        answer = read('Remind me to call John tomorrow at ten in the morning')

        assert answer.remind_on == Date(2026, 12, 17)
        assert answer.remind_at == Time(10, 0)
        assert answer.has_reminder

    def test_the_swahili_clock_counts_from_dawn(self):
        # *Saa nne asubuhi* is ten in the morning. The reader this delegates
        # to got that wrong once, and this is the second place it is held.
        answer = read('Nikumbushe kumpigia simu Juma kesho saa nne asubuhi')

        assert answer.remind_at == Time(10, 0)

    def test_what_was_unclear_is_carried_rather_than_resolved(self):
        # §5's *if a date or time is ambiguous, ask the user to clarify*. The
        # reader's job is to say so; the screen's job is to ask.
        answer = read('Remind me to call John at ten')

        assert when.AMBIGUOUS_MERIDIEM in answer.unclear

    def test_a_reminder_with_no_time_says_the_date_is_uncertain(self):
        answer = read('Remind me to buy milk')

        assert answer.has_reminder is False
        assert 'date' in answer.uncertain

    def test_a_note_is_not_given_a_reminder_it_did_not_ask_for(self):
        # The date reader is not even called for a note: *"Remember that we
        # met on Monday"* is about a Monday that has gone, and reading it
        # forward would set a reminder for next week.
        answer = read('Remember that we met on Monday')

        assert answer.intent == intent.NOTE
        assert answer.has_reminder is False


class TestTheTitle:
    def test_it_starts_with_a_capital(self):
        assert read('remind me to call john').title.startswith('C')

    def test_and_only_the_first_letter_changes(self):
        # *"Call John"* must not become *"Call john"*, which is what a
        # `.capitalize()` would do to every name after the first word.
        assert read('Remind me to call John').title == 'Call John'

    def test_a_date_phrase_at_the_very_start_is_not_cut(self):
        # Cutting there leaves nothing, and *"Tomorrow is the deadline"* is a
        # note whose whole subject is the day.
        answer = read('Tomorrow is the deadline for the proposal')

        assert answer.title.lower().startswith('tomorrow')

    def test_the_longest_lead_in_wins(self):
        # *"Remind me to"* and *"remind me"* are both real; taking the
        # shorter first would leave a stray *"to"*.
        assert read('Remind me to pay the rent').title == 'Pay the rent'

    def test_an_empty_sentence_titles_as_nothing(self):
        answer = read('')

        assert answer.title == ''
        assert 'title' in answer.uncertain


class TestWhatIsDeliberatelyAbsent:
    def test_there_is_no_priority(self):
        """§5 asks for a priority *where supported*, and it is not.

        `Note` has no priority column, so a reader that produced one would
        be producing a number stored nowhere — worse than a field nobody was
        asked for, because it would show on a confirmation screen and then
        vanish.
        """
        answer = read('Remind me urgently to submit the report')

        assert not hasattr(answer, 'priority')

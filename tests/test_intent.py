"""Which part of LifePilot a spoken sentence is about.

Phase 3, §2's Stage B. A corpus rather than a handful of cases, for the
reason `docs/RELEASE_2_PHASE_G.md` §10 gives about the merchant reader: a
rule that reads a sentence is only as good as the sentences it has been
measured against, and forty of them in two languages found five defects in
that reader that no hand-picked example did.

The corpus is deliberately full of sentences that carry **two** cues, because
those are the ones `intent.ORDER` exists for and the only ones a wrong
precedence shows up in.
"""

from __future__ import annotations

import pytest

from lifepilot import intent, voice


def read(sentence: str) -> str | None:
    """One sentence, tokenised the way the endpoint tokenises it."""
    return intent.read(voice._tokenise(sentence))


# --- the corpus -----------------------------------------------------------
#
# (sentence, intent). English and Kiswahili interleaved rather than grouped,
# so a change that helps one language and breaks the other fails next to the
# case it broke.

CORPUS = [
    # Money that has already moved.
    ("I spent 45,000 shillings on fuel", intent.TRANSACTION),
    ("Nimetumia shilingi elfu kumi kwa chakula", intent.TRANSACTION),
    ("I received 700,000 shillings from my salary", intent.TRANSACTION),
    ("Nimepokea mshahara wa milioni moja", intent.TRANSACTION),
    ("Nimelipia umeme elfu ishirini", intent.TRANSACTION),
    ("I paid twenty thousand for electricity today", intent.TRANSACTION),
    ("Nimenunua groceries kwa elfu arobaini na tano", intent.TRANSACTION),
    ("I bought lunch for five thousand", intent.TRANSACTION),
    # A limit per month.
    ("Bajeti ya chakula laki tatu kwa mwezi", intent.BUDGET),
    ("Set a budget of fifty thousand for transport", intent.BUDGET),
    ("Weka bajeti ya elfu hamsini kwa usafiri", intent.BUDGET),
    ("My monthly budget for food is three hundred thousand", intent.BUDGET),
    # Something being saved towards.
    ("I want to save 2 million shillings by December", intent.GOAL),
    ("Nataka kuweka akiba ya milioni mbili ifikapo Desemba", intent.GOAL),
    ("Add a goal to save money for a new car", intent.GOAL),
    ("Lengo langu ni kuweka akiba ya laki tano", intent.GOAL),
    ("I want to complete my masters research proposal by March", intent.GOAL),
    # Something to write down.
    ("Remember that I discussed the project with my manager", intent.NOTE),
    ("Create a note about the new business idea", intent.NOTE),
    ("Niandikie dokezo kuhusu wazo jipya la biashara", intent.NOTE),
    ("Kumbuka nimezungumza na meneja kuhusu mradi", intent.NOTE),
    ("Add these points to my meeting notes", intent.NOTE),
    # Something to be reminded of.
    ("Remind me to submit the report on Monday", intent.REMINDER),
    ("Nikumbushe kuwasilisha ripoti siku ya Jumatatu", intent.REMINDER),
    ("Remind me to call John tomorrow at ten in the morning", intent.REMINDER),
    ("Nikumbushe kumpigia simu Juma kesho saa nne asubuhi", intent.REMINDER),
    ("Create a task to renew my insurance next month", intent.REMINDER),
    # A question about what is already recorded.
    ("How much did I spend this month", intent.QUESTION),
    ("Nimetumia kiasi gani mwezi huu", intent.QUESTION),
    ("Show me my outstanding tasks", intent.QUESTION),
    ("Nionyeshe malengo yaliyochelewa", intent.QUESTION),
    ("Summarize my financial position", intent.QUESTION),
    ("Which goals are overdue", intent.QUESTION),
    ("Nimelipa kiasi gani kwa usafiri", intent.QUESTION),
    ("What did I earn last month", intent.QUESTION),
    ("Lini nililipa kodi", intent.QUESTION),
    # Nothing. A sentence with no cue is not forced into an intent.
    ("The weather is good today", None),
    ("Habari za asubuhi", None),
    ("Asante sana", None),
]


@pytest.mark.parametrize("sentence,expected", CORPUS)
def test_the_corpus_reads_as_intended(sentence, expected):
    assert read(sentence) == expected, sentence


def test_the_corpus_is_big_enough_to_mean_something():
    """A corpus that shrank would be a corpus somebody trimmed to pass.

    Forty is the figure `RELEASE_2_PHASE_G.md` settled on for the merchant
    reader and the reason is the same: fewer and a precedence mistake hides,
    more and nobody maintains it.
    """
    assert len(CORPUS) >= 38

    both = {sentence for sentence, _ in CORPUS}
    assert len(both) == len(CORPUS), 'a sentence is in the corpus twice'

    # Every intent is exercised, including the absence of one.
    assert {expected for _, expected in CORPUS} == {None, *intent.ORDER}


# --- precedence, which is what the module is ------------------------------


class TestWhenTwoCuesFire:
    """Each of these is wrong under a different order, which is the point."""

    def test_a_question_about_spending_is_not_an_expense(self):
        # Carries `spend`, the strongest expense cue there is. Read as a
        # transaction it opens a form asking somebody to confirm an expense
        # they were asking a question about.
        assert read('How much did I spend on transport') == intent.QUESTION

    def test_a_reminder_to_pay_is_not_a_payment(self):
        # The one that matters most: read as a transaction this files money
        # nobody has spent yet, which §3 forbids outright.
        assert read('Remind me to pay the rent on Monday') == intent.REMINDER
        assert read('Nikumbushe kulipa kodi Jumatatu') == intent.REMINDER

    def test_a_note_about_a_budget_is_not_a_budget(self):
        # Read as a budget it changes what the app calls overspending, from
        # a sentence that asked for a note.
        assert read('Create a note about my food budget') == intent.NOTE

    def test_a_goal_to_save_is_not_a_budget(self):
        # Both cues fire in Kiswahili — `akiba` opens a saving sentence and
        # `bajeti` a limit — and a goal is the more specific.
        assert read('Add a goal to save for a car') == intent.GOAL

    def test_a_reminder_to_write_a_note_is_a_reminder(self):
        assert read('Remind me to write a note about the meeting') == (
            intent.REMINDER
        )


class TestHowAQuestionIsRecognised:
    """Speech has no punctuation, so nothing is read off a question mark."""

    def test_a_marker_late_in_the_sentence_is_not_a_question(self):
        # `how much` in passing. Read as a question this sends somebody's
        # own expense to the assistant instead of recording it.
        assert read('I spent twenty thousand which is not how much I meant') == (
            intent.TRANSACTION
        )

    def test_filler_before_the_marker_is_allowed(self):
        assert read('So how much did I spend') == intent.QUESTION
        assert read('Kwa hiyo nimetumia kiasi gani') == intent.QUESTION

    def test_a_word_that_is_only_a_question_in_company(self):
        # *"Nimetumia"* opens the commonest expense sentence and the
        # commonest question, so the word alone cannot decide.
        assert read('Nimetumia elfu kumi kwa chakula') == intent.TRANSACTION
        assert read('Nimetumia kiasi gani') == intent.QUESTION


class TestTheRules:
    def test_no_word_points_at_two_intents(self):
        """A word in two lists makes the answer depend on `ORDER` by
        accident rather than by the deliberate decision `ORDER` is."""
        seen: dict[str, str] = {}
        clashes = []

        for name, words in intent.cues().items():
            for word in words:
                if word in seen:
                    clashes.append(f'{word}: {seen[word]} and {name}')
                seen[word] = name

        assert clashes == [], clashes

    def test_the_spending_words_are_not_copied(self):
        """The transaction cue is read from `voice.py` rather than restated.

        A second list of spending words is a second answer to *is this an
        expense*, and the two would drift the first time somebody taught one
        of them a new verb.

        The first version of this searched the **source text** for a spending
        word and failed on the module's own docstring, which cites
        *"nimelipa"* while explaining why it does not list it. A gate that a
        comment can trip is a gate that gets weakened to shut it up — so what
        is compared now is the cue sets themselves.
        """
        spending = voice._SPENT | voice._RECEIVED
        copied = {
            f'{word} ({name})'
            for name, words in intent.cues().items()
            for word in words
            if word in spending
        }

        assert copied == set(), copied

        # And the transaction cue really is those words rather than a list of
        # its own: every one of them reads as a transaction.
        for word in sorted(spending):
            assert intent.read([word]) == intent.TRANSACTION, word

    def test_nothing_is_guessed(self):
        assert read('') is None
        assert intent.read([]) is None

    def test_the_order_is_stated_rather_than_inferred(self):
        assert intent.ORDER == (
            intent.QUESTION,
            intent.REMINDER,
            intent.NOTE,
            intent.GOAL,
            intent.BUDGET,
            intent.TRANSACTION,
        )

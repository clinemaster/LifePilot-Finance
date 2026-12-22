"""Which of §8's questions somebody asked, as a table.

Release 2 Phase Q. `meetings/questions.py` imports no Django, so the
phrase lists in two languages are tested the way `cues.py`'s are — which
matters more here than anywhere else in this phase, because **a list of
words that nobody checks is a list that quietly works in one language.**

The property this file is really protecting is the one the module's own
docstring names: the cost of a wrong reading is asymmetric. A money
question answered from meetings says *"no meeting mentions that"*, which
is confusing; a meeting question answered from the ledger produces a
**figure**, which is worse, because a figure looks like an answer.
"""

from __future__ import annotations

import pytest

from meetings import questions


class TestWhetherItIsAboutAMeetingAtAll:
    """Two conditions, and both are needed."""

    @pytest.mark.parametrize(
        "asked",
        [
            "What decisions were made in the meeting?",
            "Maamuzi gani yalifanyika mkutanoni?",
            "Summarize the meeting",
            "Nieleze kwa kifupi kuhusu mkutano",
        ],
    )
    def test_a_meeting_word_and_a_question_it_can_read(self, asked):
        assert questions.asks_about_a_meeting(asked) is True

    @pytest.mark.parametrize(
        "asked",
        [
            "What did I spend last month?",
            "Nilitumia kiasi gani mwezi uliopita?",
            "How much is in my savings?",
        ],
    )
    def test_a_question_about_money_is_not_one(self, asked):
        assert questions.asks_about_a_meeting(asked) is False

    def test_a_meeting_word_alone_is_not_enough(self):
        """*"Tell me about the meeting"* names a meeting and asks nothing
        this module can answer, so it goes to the assistant's ordinary
        path — which has a help text for exactly that."""
        assert questions.asks_about_a_meeting("Tell me about the meeting") is False

    def test_and_neither_is_a_question_with_no_meeting_in_it(self):
        """*"What decisions"* reads as `DECISIONS` on its own, which is why
        `asks_about_a_meeting` needs the meeting word too."""
        assert questions.intent_of("What decisions were made?") == questions.DECISIONS
        assert questions.asks_about_a_meeting("What were the options?") is False

    @pytest.mark.parametrize("asked", ["", "   ", None])
    def test_nothing_is_not_a_question(self, asked):
        assert questions.asks_about_a_meeting(asked) is False
        assert questions.intent_of(asked) is None


class TestTheSevenQuestions:
    """§8 lists seven. Each one, in both languages."""

    @pytest.mark.parametrize(
        "asked,intent",
        [
            ("What were the main issues discussed?", questions.TOPICS),
            ("Mada gani zilijadiliwa?", questions.TOPICS),
            ("What decisions were made?", questions.DECISIONS),
            ("Tuliamua nini?", questions.DECISIONS),
            ("What tasks were assigned to me?", questions.ACTIONS),
            ("Kazi zangu ni zipi?", questions.ACTIONS),
            ("What did Asha say?", questions.SPEAKER),
            ("Asha alisema nini?", questions.SPEAKER),
            ("What issues remain unresolved?", questions.OPEN_MATTERS),
            ("Ni mambo gani hayajatatuliwa?", questions.OPEN_MATTERS),
            ("What should I follow up on?", questions.FOLLOW_UP),
            ("Nifuatilie nini?", questions.FOLLOW_UP),
            ("Summarize the meeting", questions.SUMMARY),
            ("Fupisha mkutano", questions.SUMMARY),
        ],
    )
    def test_each_one_is_read(self, asked, intent):
        assert questions.intent_of(asked) == intent

    def test_every_intent_is_reachable(self):
        """The dead-key rule applied to a phrase table: an intent nothing
        can produce reads as covered and is not."""
        reachable = {
            questions.intent_of(phrase)
            for by_language in questions.PHRASES.values()
            for phrases in by_language.values()
            for phrase in phrases
        }
        assert set(questions.INTENTS) <= reachable | {None}
        assert None not in {
            questions.intent_of(next(iter(by_language["en"])))
            for by_language in questions.PHRASES.values()
        }


class TestWhichReadingWins:
    """`PRECEDENCE`, and the direction it points."""

    def test_the_narrower_question_wins(self):
        """*"What tasks were assigned to me that are still open?"* is both
        an action question and an open-matters one, and it is actions: an
        answer listing every unresolved thing in every meeting would bury
        the two tasks they asked about."""
        asked = "What tasks were assigned to me that are still open?"

        assert questions.intent_of(asked) == questions.ACTIONS

    def test_summarize_the_decisions_is_a_decisions_question(self):
        """`SUMMARY` is last for this reason: a summary that swallowed a
        narrower question would answer a different one."""
        assert (
            questions.intent_of("Summarize the decisions from the meeting")
            == questions.DECISIONS
        )

    def test_precedence_covers_every_intent(self):
        assert set(questions.PRECEDENCE) == set(questions.INTENTS)


class TestTheSpeakerAQuestionNames:
    """A name **as spoken**, never an account."""

    @pytest.mark.parametrize(
        "asked,name",
        [
            ("What did Asha say?", "Asha"),
            ("Asha Mwinamira alisema nini?", "Asha Mwinamira"),
            ("What did Juma say about the budget?", "Juma"),
        ],
    )
    def test_it_reads_the_capitalised_run(self, asked, name):
        assert questions.speaker_in(asked) == name

    def test_a_question_with_no_name_reads_none(self):
        """Honest rather than a guess: *"what did he say"* names nobody,
        and the caller asks for a name instead of picking a voice."""
        assert questions.speaker_in("What did he say?") == ""

    def test_the_first_word_is_never_the_name(self):
        """Every question starts with a capital, and *"What"* is not a
        person."""
        assert questions.speaker_in("What was decided?") == ""


class TestTheModuleImportsNoDjango:
    """D67's division, and the reason this file can be a table at all."""

    def test_it_really_does_not(self):
        import pathlib

        source = (
            pathlib.Path(questions.__file__).read_text(encoding="utf-8")
        )
        assert "import django" not in source
        assert "from django" not in source

    def test_and_the_phrase_lists_have_both_languages(self):
        for intent, by_language in questions.PHRASES.items():
            assert set(by_language) == {"en", "sw"}, intent
            for tongue, phrases in by_language.items():
                assert phrases, (intent, tongue)
                assert all(phrase.strip() for phrase in phrases), (intent, tongue)

    def test_and_the_kiswahili_is_not_the_english(self):
        """`cues.py`'s rule: translating word for word produces a list
        that is grammatical and that nobody says."""
        for intent, by_language in questions.PHRASES.items():
            assert set(by_language["en"]).isdisjoint(by_language["sw"]), intent

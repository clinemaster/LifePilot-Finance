"""The arithmetic behind risk R16's measurement.

A scoring function that is wrong does not fail loudly — it produces a
confident number, which is worse than no measurement at all. So every
case here is a hand-worked example rather than a round trip through the
thing being measured.

`backend/meetings/accuracy.py` has no Django and no network, which is
what lets this be a table.
"""

import pytest

from meetings import accuracy


class TestNormalising:
    def test_punctuation_is_style_not_error(self):
        # An engine that writes "elfu ishirini." and one that writes
        # "elfu ishirini" heard the same thing. Counting the full stop
        # would rank the politer engine worse.
        assert accuracy.normalised("Elfu ishirini.") == ["elfu", "ishirini"]

    def test_case_does_not_count(self):
        assert accuracy.normalised("NIMELIPA") == accuracy.normalised("nimelipa")

    def test_composed_and_decomposed_are_one_word(self):
        # A provider may return the composed character where a reference
        # file written by hand holds the decomposed one. They look
        # identical on screen, and without NFKC they would score as a
        # substitution.
        assert accuracy.normalised("\u00e9") == accuracy.normalised("e\u0301")

    def test_runs_of_whitespace_collapse(self):
        assert accuracy.normalised("elfu   ishirini\n") == ["elfu", "ishirini"]


class TestWordErrors:
    def test_identical_is_no_errors(self):
        e = accuracy.word_errors("nimelipa elfu kumi", "nimelipa elfu kumi")
        assert (e.substitutions, e.deletions, e.insertions) == (0, 0, 0)
        assert e.rate == 0.0

    def test_one_word_misheard_is_a_substitution(self):
        e = accuracy.word_errors("nimelipa elfu kumi", "nimelipa elfu tano")
        assert (e.substitutions, e.deletions, e.insertions) == (1, 0, 0)
        assert e.reference_words == 3
        assert e.rate == pytest.approx(1 / 3)

    def test_a_missed_word_is_a_deletion(self):
        e = accuracy.word_errors("nimelipa elfu kumi", "nimelipa kumi")
        assert (e.substitutions, e.deletions, e.insertions) == (0, 1, 0)

    def test_an_invented_word_is_an_insertion(self):
        e = accuracy.word_errors("nimelipa elfu kumi", "nimelipa elfu kumi leo")
        assert (e.substitutions, e.deletions, e.insertions) == (0, 0, 1)

    def test_the_three_are_counted_apart(self):
        # They mean different things to a reader: a deletion is a word
        # missed, an insertion one invented, a substitution one misheard,
        # and only the third can turn an amount into another amount.
        e = accuracy.word_errors("a b c d", "a x c d e")
        assert e.substitutions == 1
        assert e.insertions == 1
        assert e.deletions == 0

    def test_nothing_in_common_is_every_word_wrong(self):
        e = accuracy.word_errors("moja mbili tatu", "nne tano sita")
        assert e.substitutions == 3
        assert e.rate == 1.0

    def test_hallucination_scores_above_one_rather_than_capping(self):
        # Capping would make an engine that invents a paragraph over a
        # three-word clip indistinguishable from one that merely gets
        # everything wrong.
        e = accuracy.word_errors("moja mbili tatu", "a b c d e f g h i")
        assert e.rate > 1.0

    def test_an_empty_reference_reports_a_count_and_not_a_rate(self):
        e = accuracy.word_errors("", "something heard")
        assert e.insertions == 2
        assert e.rate == 0.0  # dividing by no words would mean nothing


class _Reading:
    """Stands in for an `Extraction`, which needs no import here."""

    def __init__(self, kind=None, amount=None, category=None, date=None):
        self.kind, self.amount, self.category, self.date = (
            kind, amount, category, date,
        )


class TestAgreement:
    def test_same_reading_agrees(self):
        a = accuracy.agreement(
            _Reading("expense", 20_000, "food"), _Reading("expense", 20_000, "food")
        )
        assert a.agrees
        assert a.amount_agrees

    def test_a_different_amount_is_the_one_that_costs_money(self):
        a = accuracy.agreement(
            _Reading("expense", 20_000, "food"), _Reading("expense", 60_000, "food")
        )
        assert not a.agrees
        assert not a.amount_agrees
        assert a.differences["amount"] == (20_000, 60_000)

    def test_a_different_category_is_a_tap_to_fix(self):
        a = accuracy.agreement(
            _Reading("expense", 20_000, "food"),
            _Reading("expense", 20_000, "shopping"),
        )
        assert not a.agrees
        # The amount is what reaches the ledger, and it survived.
        assert a.amount_agrees


class TestSummarising:
    def _clip(self, name, reference, hypothesis, agreed=None):
        return accuracy.Clip(
            name, reference, hypothesis,
            accuracy.word_errors(reference, hypothesis), agreed,
        )

    def test_the_rate_is_pooled_and_not_a_mean_of_rates(self):
        """Averaging rates flatters an engine that is good at short clips.

        Here one clip is three words with one error and the other is
        twelve with none. The pooled rate is 1/15 = 6.7%; the mean of the
        two rates would be 16.7%, which is a different claim about the
        same engine -- and short sentences are exactly what voice input
        is made of, so the distortion would be invisible.
        """
        clips = [
            self._clip("short", "moja mbili tatu", "moja mbili nne"),
            self._clip(
                "long",
                "a b c d e f g h i j k l",
                "a b c d e f g h i j k l",
            ),
        ]
        figures = accuracy.summarise(clips)

        assert figures["reference_words"] == 15
        assert figures["errors"] == 1
        assert figures["word_error_rate"] == pytest.approx(1 / 15)

    def test_perfect_clips_are_counted(self):
        clips = [
            self._clip("a", "moja mbili", "moja mbili"),
            self._clip("b", "moja mbili", "moja tatu"),
        ]
        assert accuracy.summarise(clips)["perfect"] == 1

    def test_readings_are_only_counted_where_they_were_compared(self):
        # `--extract` is optional, so a run without it must not report
        # "0 agreeing" as though every reading disagreed.
        clips = [self._clip("a", "moja", "moja")]
        figures = accuracy.summarise(clips)

        assert figures["readings_compared"] == 0
        assert figures["readings_agreeing"] == 0

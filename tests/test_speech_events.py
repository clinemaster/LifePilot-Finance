"""Reconciling provisional and final speech events.

Phase 1 of the shared speech engine, §7. `backend/speech/events.py` imports
no Django and reaches no database, so every rule in it is tested here as a
**table of cases** — `wallet/expiry.py` and `recurrence.py`'s discipline,
and the reason it is worth the separate module: these are the rules a
regression would be quietest in. A transcript that duplicates a sentence or
loses a settled one still looks like a transcript.
"""

from __future__ import annotations

import pytest

from speech.events import (
    ALREADY_FINAL,
    BEFORE_WATERMARK,
    DUPLICATE,
    EMPTY,
    Event,
    Heard,
    reconcile,
    transcript_of,
)


def final(sequence: int, start: int, end: int, text: str, speaker: str = "") -> Event:
    return Event(
        sequence=sequence,
        start_ms=start,
        end_ms=end,
        text=text,
        speaker=speaker,
        is_final=True,
    )


def guess(start: int, end: int, text: str, speaker: str = "") -> Heard:
    return Heard(
        start_ms=start, end_ms=end, text=text, speaker=speaker, is_final=False
    )


def settled(start: int, end: int, text: str, speaker: str = "") -> Heard:
    return Heard(
        start_ms=start, end_ms=end, text=text, speaker=speaker, is_final=True
    )


class TestTheFirstFrame:
    def test_everything_is_stored_with_contiguous_sequences(self):
        done = reconcile([], [settled(0, 500, "Habari"), guess(500, 900, "yako")])

        assert [one.sequence for one in done.write] == [0, 1]
        assert [one.is_final for one in done.write] == [True, False]
        assert done.next_sequence == 2
        assert done.final_watermark_ms == 500

    def test_nothing_is_retired_because_nothing_was_provisional(self):
        assert reconcile([], [settled(0, 500, "Habari")]).retire == ()

    def test_an_empty_frame_writes_nothing_rather_than_failing(self):
        """A frame of silence is the ordinary case, not an error.

        A microphone in a bag streams perfectly and says nothing, and the
        reconciliation has to be able to say *nothing happened* without a
        caller treating it as a failure.
        """
        done = reconcile([], [])

        assert done.write == ()
        assert done.next_sequence == 0


class TestWhatSettlesStays:
    """§7's *preserve finalized transcript segments*, four ways."""

    def test_the_same_settled_event_arriving_again_is_dropped(self):
        standing = [final(0, 0, 500, "Habari")]

        done = reconcile(standing, [settled(0, 500, "Habari")])

        assert done.write == ()
        assert done.dropped[ALREADY_FINAL] == 1

    def test_a_provider_revising_settled_words_loses(self):
        """The one that matters most.

        A provider that sends different words for audio it has already
        settled is contradicting its own promise — the engine this was
        shaped against documented
        says a final token "will never change in future responses". The
        stored version wins, because *preserved* has to mean preserved
        against the provider too or it means nothing.
        """
        standing = [final(0, 0, 500, "Habari")]

        done = reconcile(standing, [settled(0, 500, "Kwaheri")])

        assert done.write == ()
        assert done.dropped[BEFORE_WATERMARK] == 1

    def test_a_settled_event_is_never_given_a_sequence_twice(self):
        standing = [final(0, 0, 500, "Habari"), final(1, 500, 900, "yako")]

        done = reconcile(standing, [settled(900, 1400, "rafiki")])

        assert [one.sequence for one in done.write] == [2]

    def test_a_provisional_tail_does_not_hold_the_watermark_back(self):
        """A guess at 2,000ms must not stop a settled event at 600ms.

        The watermark is the end of the **settled** audio, and reading it
        off every event would let one provisional guess about the far
        future lock out everything behind it.
        """
        standing = [final(0, 0, 500, "Habari"), Event(1, 500, 2_000, "yako", is_final=False)]

        done = reconcile(standing, [settled(500, 600, "yako")])

        assert [one.text for one in done.write] == ["yako"]
        assert done.dropped[BEFORE_WATERMARK] == 0


class TestTheProvisionalTail:
    def test_it_is_retired_whole_when_a_frame_arrives(self):
        standing = [
            final(0, 0, 500, "Habari"),
            Event(1, 500, 900, "yako", is_final=False),
            Event(2, 900, 1_200, "raf", is_final=False),
        ]

        done = reconcile(standing, [settled(500, 1_300, "yako rafiki")])

        assert done.retire == (1, 2)

    def test_a_frame_of_only_finals_still_retires_it(self):
        """Because the words it was guessing at have now settled.

        The alternative — retire only what the new frame replaces — leaves
        a stale guess on screen for ever when a provider finalises and then
        says nothing more.
        """
        standing = [Event(0, 0, 400, "Hab", is_final=False)]

        done = reconcile(standing, [settled(0, 500, "Habari")])

        assert done.retire == (0,)

    def test_a_guess_that_has_not_changed_is_still_rewritten(self):
        """Idempotence is not the goal here; the tail is one unit.

        Worth stating because it looks wasteful: the same guess arriving
        twice is retired and written again rather than recognised. That is
        deliberate — recognising it would mean comparing a tail to a tail,
        and a tail whose *middle* changed would then be half replaced.
        """
        standing = [Event(0, 600, 900, "yako", is_final=False)]

        done = reconcile(standing, [guess(600, 900, "yako")])

        assert done.retire == (0,)
        assert [one.text for one in done.write] == ["yako"]


class TestDuplicatesAndOrder:
    def test_two_identical_events_in_one_frame_keep_one(self):
        done = reconcile([], [settled(0, 500, "Habari"), settled(0, 500, "Habari")])

        assert len(done.write) == 1
        assert done.dropped[DUPLICATE] == 1

    def test_the_same_words_at_a_different_moment_are_two_events(self):
        """*"Ndiyo"* twice in a meeting is two answers, not one duplicate."""
        done = reconcile([], [settled(0, 400, "Ndiyo"), settled(5_000, 5_400, "Ndiyo")])

        assert len(done.write) == 2

    def test_the_same_words_from_two_speakers_are_two_events(self):
        done = reconcile(
            [],
            [
                settled(0, 400, "Ndiyo", speaker="1"),
                settled(0, 400, "Ndiyo", speaker="2"),
            ],
        )

        assert len(done.write) == 2

    def test_a_frame_that_arrives_out_of_order_is_stored_in_order(self):
        done = reconcile(
            [], [settled(900, 1_400, "rafiki"), settled(0, 500, "Habari")]
        )

        assert [one.text for one in done.write] == ["Habari", "rafiki"]
        assert [one.sequence for one in done.write] == [0, 1]

    @pytest.mark.parametrize("blank", ["", "   ", "\n", "\t "])
    def test_nothing_empty_is_stored(self, blank):
        done = reconcile([], [Heard(0, 100, blank, is_final=True)])

        assert done.write == ()
        assert done.dropped[EMPTY] == 1

    def test_surrounding_whitespace_is_trimmed_but_the_words_are_not(self):
        done = reconcile([], [settled(0, 500, "  Habari yako  ")])

        assert done.write[0].text == "Habari yako"


class TestTheOutputFeedsBackIn:
    """The property that makes a long session testable at all.

    A reconciliation's `write` is the same shape as its `existing`, so a
    whole conversation can be replayed frame by frame in a test with no
    database anywhere near it — which is how the ordering cases above stay
    honest about what a second frame actually sees.
    """

    def test_a_three_frame_conversation_settles_once(self):
        standing: list[Event] = []

        for frame in (
            [guess(0, 400, "Hab")],
            [settled(0, 500, "Habari"), guess(500, 800, "ya")],
            [settled(0, 500, "Habari"), settled(500, 900, "yako")],
        ):
            done = reconcile(standing, frame)
            retired = set(done.retire)
            standing = [one for one in standing if one.sequence not in retired]
            standing.extend(done.write)
            standing.sort(key=lambda one: one.sequence)

        assert [(one.sequence, one.text, one.is_final) for one in standing] == [
            (0, "Habari", True),
            (1, "yako", True),
        ]

    def test_and_the_transcript_reads_as_one_sentence(self):
        standing = [final(0, 0, 500, "Habari"), final(1, 500, 900, "yako")]

        assert transcript_of(standing) == "Habari yako"


class TestTheText:
    def test_a_provisional_word_is_not_in_the_finalised_text(self):
        standing = [
            final(0, 0, 500, "Habari"),
            Event(1, 500, 900, "yak", is_final=False),
        ]

        assert transcript_of(standing) == "Habari"
        assert transcript_of(standing, finals_only=False) == "Habari yak"

    def test_the_order_is_the_sequence_and_not_the_list(self):
        standing = [final(1, 500, 900, "yako"), final(0, 0, 500, "Habari")]

        assert transcript_of(standing) == "Habari yako"

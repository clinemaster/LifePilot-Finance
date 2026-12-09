"""The rules of Module C, as tables. No database, no Django, no audio.

Phase 2 Stage 9. Four modules under `backend/meetings/` import no Django —
`consent`, `languages`, `limits`, `segments` — which is decision D67's
division and the reason every awkward case below can be a line in a table
rather than an HTTP request and a transcription engine.

What is here is most of the stage's actual thinking:

- **Consent**, which is the directive's distinguishing requirement for this
  module and the one rule that has a `NOT NULL` column behind it.
- **The language hint**, and why `mixed` tells a provider nothing.
- **Segment normalising**, which is where every malformed thing a speech
  model can emit gets dealt with — including the one that would make Stage
  10's citations useless.
- **Whisper-shaped JSON**, parsed as a dict, with no binary and no audio.

The job, the endpoints and the provider seam are `tests/test_api_recordings.py`.
"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone as tz

import pytest

from meetings import consent, languages, limits, segments


NOW = datetime(2026, 12, 9, 14, 30, tzinfo=tz.utc)


# --- consent ---------------------------------------------------------------


class TestConsentIsRequired:
    """The one rule in this product with a prohibition behind it.

    *No covert recording.* Everything below is that sentence as a table.
    """

    @pytest.mark.parametrize("said", [True, "true", "True", "TRUE"])
    def test_yes_is_yes(self, said):
        assert consent.given(said) is True
        assert consent.stamp(said, now=NOW) == NOW

    @pytest.mark.parametrize(
        "said",
        [
            None,
            False,
            "",
            "false",
            "False",
            # Truthy in Python and *not* consent. This is the row the
            # whole function exists for: `bool("no")` is True, and a
            # client sending it would have its user recorded having
            # declined.
            "no",
            "No",
            "maybe",
            0,
            1,
            "1",
            "yes",
            [],
            ["true"],
            {},
            {"consent": True},
        ],
    )
    def test_and_everything_else_is_not(self, said):
        assert consent.given(said) is False
        with pytest.raises(consent.ConsentRequired):
            consent.stamp(said, now=NOW)

    def test_the_refusal_carries_a_code_and_a_field(self):
        """A rule is enforced once and worded twice: this raises the code,
        and the edge writes the sentence in the reader's language."""
        with pytest.raises(consent.ConsentRequired) as refused:
            consent.stamp(None, now=NOW)

        assert refused.value.code == "meetings.consent.required"
        assert refused.value.field == "consent_acknowledged"

    def test_the_server_stamps_the_time_and_a_client_cannot(self):
        """Evidence written by the party being evidenced is not evidence.

        There is deliberately no parameter through which a caller can
        supply the moment — the only time this function can return is the
        one it was handed as `now`, which in the view is the server's
        clock.
        """
        import inspect

        parameters = inspect.signature(consent.stamp).parameters

        assert list(parameters) == ["acknowledged", "now"]
        assert parameters["now"].kind is inspect.Parameter.KEYWORD_ONLY
        # And it is required: a default would be a clock nobody chose.
        assert parameters["now"].default is inspect.Parameter.empty

    def test_a_client_supplied_timestamp_is_not_consent(self):
        """It is a string, and not one of the four that mean yes.

        Somebody trying to backdate a consent acknowledgement gets the
        ordinary refusal rather than a stamp of their choosing.
        """
        with pytest.raises(consent.ConsentRequired):
            consent.stamp("2026-03-01T09:00:00Z", now=NOW)


# --- the language hint -----------------------------------------------------


class TestWhichLanguageAMeetingWasIn:
    def test_the_four_are_the_four(self):
        assert languages.HINTS == ("en", "sw", "mixed", "unknown")

    def test_the_default_is_unknown_and_not_english(self):
        """Defaulting to English would make the common Kiswahili meeting
        the one that needs configuring, in a product built for a market
        where that is the wrong way round."""
        assert languages.DEFAULT == "unknown"
        assert languages.normalised(None) == "unknown"
        assert languages.normalised("") == "unknown"
        assert languages.normalised("   ") == "unknown"

    @pytest.mark.parametrize("hint", ["en", "sw", "mixed", "unknown"])
    def test_each_is_valid_and_survives_normalising(self, hint):
        assert languages.is_valid(hint)
        assert languages.normalised(hint) == hint
        assert languages.normalised(hint.upper()) == hint
        assert languages.normalised(f"  {hint} ") == hint

    @pytest.mark.parametrize("hint", ["sw-TZ", "en_GB", "swahili", "fr", "", None, 7])
    def test_anything_else_is_not_a_hint(self, hint):
        assert not languages.is_valid(hint)

    def test_an_unrecognised_hint_is_refused_rather_than_defaulted(self):
        """`is_valid` is what the edge calls, and it says no.

        The contract's rule for every query value in this API is *a 400
        and not silence*: a client sending `sw-TZ` and being quietly given
        `unknown` would be a client whose Kiswahili meetings were
        transcribed as English for a year.
        """
        assert not languages.is_valid("sw-TZ")

    @pytest.mark.parametrize(
        ("hint", "told"),
        [
            ("en", "en"),
            ("sw", "sw"),
            # The two that tell the provider nothing, which is the whole
            # point: a multilingual model given no language detects, and
            # one told the wrong language produces confident nonsense.
            ("mixed", None),
            ("unknown", None),
            (None, None),
            ("", None),
        ],
    )
    def test_what_the_provider_is_told(self, hint, told):
        assert languages.for_provider(hint) == told

    def test_neither_mixed_nor_unknown_is_a_language(self):
        assert set(languages.SPOKEN) == {"en", "sw"}
        assert "mixed" not in languages.SPOKEN
        assert "unknown" not in languages.SPOKEN


# --- segments --------------------------------------------------------------


def raw(start, end, text, speaker=""):
    return (start, end, text, speaker)


class TestIndexesAreAssignedAndNotTrusted:
    """Because the API addresses a segment **by index**.

    A gap would be a 404 on something that exists, and a provider's own
    numbering is not something to rely on.
    """

    def test_they_are_contiguous_from_zero(self):
        heard = segments.normalise(
            [raw(0, 1_000, "One."), raw(1_000, 2_000, "Two."), raw(2_000, 3_000, "Three.")]
        )

        assert [one.index for one in heard.segments] == [0, 1, 2]

    def test_and_they_are_contiguous_after_something_is_dropped(self):
        """An empty segment in the middle must not leave a hole."""
        heard = segments.normalise(
            [raw(0, 1_000, "One."), raw(1_000, 2_000, "   "), raw(2_000, 3_000, "Three.")]
        )

        assert [one.index for one in heard.segments] == [0, 1]
        assert [one.text for one in heard.segments] == ["One.", "Three."]


class TestOrderIsByTime:
    def test_a_provider_may_answer_out_of_order(self):
        heard = segments.normalise(
            [raw(5_000, 6_000, "Last."), raw(0, 1_000, "First."), raw(2_000, 3_000, "Middle.")]
        )

        assert [one.text for one in heard.segments] == ["First.", "Middle.", "Last."]
        assert [one.start_ms for one in heard.segments] == [0, 2_000, 5_000]

    def test_two_in_the_same_millisecond_order_stably(self):
        """A transcript that reordered itself between two runs over the
        same audio would move every one of Stage 10's citations."""
        first = segments.normalise([raw(0, 100, "Bravo."), raw(0, 100, "Alpha.")])
        again = segments.normalise([raw(0, 100, "Alpha."), raw(0, 100, "Bravo.")])

        assert [one.text for one in first.segments] == [
            one.text for one in again.segments
        ]


class TestTimesAreMadeSane:
    def test_a_segment_ending_before_it_starts_is_collapsed(self):
        """Real engines emit this on silence. The start is the half that is
        usually right, so the segment becomes zero-length there rather
        than being thrown away — the words were spoken somewhere."""
        heard = segments.normalise([raw(5_000, 2_000, "Said something.")])

        [one] = heard.segments
        assert one.start_ms == 5_000
        assert one.end_ms == 5_000
        assert one.duration_ms == 0

    @pytest.mark.parametrize("broken", [None, "", "abc", -500, [1]])
    def test_a_broken_timestamp_becomes_zero_rather_than_an_exception(
        self, broken
    ):
        """A provider that emitted a broken time has still produced words
        worth keeping, and a transcript starting at zero is wrong in a way
        somebody can see and fix."""
        heard = segments.normalise([raw(broken, 1_000, "Still worth keeping.")])

        [one] = heard.segments
        assert one.start_ms == 0
        assert one.text == "Still worth keeping."

    def test_whitespace_is_collapsed_because_a_segment_is_a_line(self):
        heard = segments.normalise([raw(0, 1, "  Habari\n\n  za   asubuhi.  ")])

        assert heard.segments[0].text == "Habari za asubuhi."


class TestASegmentMustBeShortEnoughToBeEvidence:
    """The case that would make Stage 10's citations useless.

    Whisper-family models occasionally emit one "segment" holding a whole
    transcript. A citation into that points at everything, which is the
    same as pointing at nothing.
    """

    def test_one_long_block_is_split_and_not_cut(self):
        words = "neno " * 1_000  # 5,000 characters
        heard = segments.normalise([raw(0, 60_000, words)])

        assert len(heard.segments) > 1
        assert all(
            len(one.text) <= limits.MAX_SEGMENT_CHARACTERS for one in heard.segments
        )
        # Nothing was lost: the words are all still there.
        assert heard.character_count >= len(words.strip()) - len(heard.segments)

    def test_the_pieces_divide_the_time_in_proportion(self):
        """So a citation into the third piece plays from the third piece.

        A guess, and the honest kind: the alternative is every piece
        claiming the whole span, which would play every citation from the
        beginning of the block.
        """
        words = "neno " * 1_000
        heard = segments.normalise([raw(0, 60_000, words)])

        assert heard.segments[0].start_ms == 0
        assert heard.segments[-1].end_ms == 60_000
        # Each one starts where the last ended, so there are no gaps and
        # no overlaps in the timeline a client draws.
        for earlier, later in zip(heard.segments, heard.segments[1:]):
            assert later.start_ms == earlier.end_ms

    def test_splitting_breaks_at_a_space_rather_than_mid_word(self):
        heard = segments.normalise([raw(0, 10_000, "kikao " * 700)])

        for one in heard.segments:
            assert not one.text.startswith("kao")
            assert one.text == one.text.strip()

    def test_a_single_very_long_token_is_cut_because_it_has_to_be(self):
        """No space in the whole window. Cutting mid-token is better than
        letting a segment through that nothing can cite."""
        heard = segments.normalise([raw(0, 1_000, "x" * 5_000)])

        assert len(heard.segments) == 3
        assert all(
            len(one.text) <= limits.MAX_SEGMENT_CHARACTERS for one in heard.segments
        )

    def test_the_split_pieces_keep_the_speaker(self):
        heard = segments.normalise(
            [raw(0, 10_000, "neno " * 1_000, "S2")], has_speaker_labels=True
        )

        assert {one.speaker_label for one in heard.segments} == {"S2"}


class TestTheCeilingsCutAndSaySo:
    """Ninety minutes of somebody's meeting is not worth losing because
    its last four minutes would not fit."""

    def test_too_many_segments_are_truncated_not_refused(self, monkeypatch):
        monkeypatch.setattr(limits, "MAX_SEGMENTS", 3)

        heard = segments.normalise(
            [raw(index * 1_000, index * 1_000 + 500, f"Point {index}.") for index in range(10)]
        )

        assert len(heard.segments) == 3
        assert heard.was_truncated is True
        # The *beginning* is kept, because a meeting is read forwards.
        assert heard.segments[0].text == "Point 0."

    def test_too_much_text_is_truncated_too(self, monkeypatch):
        monkeypatch.setattr(limits, "MAX_TRANSCRIPT_CHARACTERS", 20)

        heard = segments.normalise(
            [raw(0, 1_000, "Twelve chars"), raw(1_000, 2_000, "And some more here")]
        )

        assert heard.was_truncated is True
        assert heard.character_count <= 20

    def test_a_transcript_that_fits_is_not_marked_truncated(self):
        heard = segments.normalise([raw(0, 1_000, "Short enough.")])

        assert heard.was_truncated is False


class TestSpeakerLabels:
    def test_a_label_is_kept_and_trimmed_to_something_that_fits(self):
        heard = segments.normalise(
            [raw(0, 1_000, "Said it.", "A speaker with a very long name indeed")],
            has_speaker_labels=True,
        )

        assert len(heard.segments[0].speaker_label) == limits.MAX_SPEAKER_LABEL

    def test_a_provider_that_claims_labels_and_gives_none_has_none(self):
        """The flag is what a client draws a speaker column from, so it is
        claimed by the provider **and** evidenced by the output."""
        heard = segments.normalise(
            [raw(0, 1_000, "Nobody is named here.")], has_speaker_labels=True
        )

        assert heard.has_speaker_labels is False

    def test_and_one_that_gives_them_has_them(self):
        heard = segments.normalise(
            [raw(0, 1_000, "S1 speaking.", "S1")], has_speaker_labels=True
        )

        assert heard.has_speaker_labels is True

    def test_labels_without_the_claim_are_still_not_claimed(self):
        """A provider that did not say it diarises is taken at its word."""
        heard = segments.normalise([raw(0, 1_000, "Said it.", "S1")])

        assert heard.has_speaker_labels is False
        # The label is still carried: it is information, and dropping it
        # would be deciding the provider was wrong about its own output.
        assert heard.segments[0].speaker_label == "S1"


class TestTheWholeTranscript:
    def test_nothing_in_produces_nothing_out(self):
        heard = segments.normalise([])

        assert heard.segments == ()
        assert heard.character_count == 0
        assert heard.duration_ms == 0
        assert heard.was_truncated is False

    def test_the_duration_is_where_speech_ends_not_where_audio_does(self):
        """A recording whose final minute is silence transcribes shorter
        than it is, and the two figures are different things."""
        heard = segments.normalise([raw(0, 1_000, "Start."), raw(1_000, 4_000, "End.")])

        assert heard.duration_ms == 4_000

    def test_the_language_is_lowercased_and_stripped(self):
        heard = segments.normalise([raw(0, 1, "Hello.")], language="  SW ")

        assert heard.language == "sw"


# --- editing a segment -----------------------------------------------------


class TestEditingOneSegment:
    """The directive asks for *editable timestamped transcripts*."""

    def test_an_edit_is_kept_as_one_line(self):
        assert segments.edited("  Habari\n za  asubuhi. ") == "Habari za asubuhi."

    @pytest.mark.parametrize("nothing", ["", "   ", "\n\n", None])
    def test_empty_is_refused_rather_than_stored(self, nothing):
        """Hollowing out a segment would leave a citation target with no
        evidence in it, and Stage 10's items cite segments."""
        with pytest.raises(segments.SegmentRefused) as refused:
            segments.edited(nothing)

        assert refused.value.code == "meetings.transcript.segment.empty"

    def test_too_long_is_refused_rather_than_split(self):
        """Unlike a provider's output. Silently splitting what somebody
        typed would renumber everything after it and move every citation.
        """
        with pytest.raises(segments.SegmentRefused) as refused:
            segments.edited("x" * (limits.MAX_SEGMENT_CHARACTERS + 1))

        assert refused.value.code == "meetings.transcript.segment.too_long"
        assert refused.value.params["characters"] == limits.MAX_SEGMENT_CHARACTERS

    def test_exactly_at_the_ceiling_is_allowed(self):
        at_the_edge = "x" * limits.MAX_SEGMENT_CHARACTERS

        assert segments.edited(at_the_edge) == at_the_edge


# --- whisper-shaped output -------------------------------------------------


class TestReadingWhisperJson:
    """Every malformed thing a model can emit, as a dict.

    Which is the point of the parser being pure: none of this needs a
    binary, a model file, or a single second of audio.
    """

    @staticmethod
    def payload(**extra):
        body = {
            "text": " Habari za asubuhi. Tuanze kikao.",
            "language": "sw",
            "segments": [
                {"id": 0, "start": 0.0, "end": 2.5, "text": " Habari za asubuhi."},
                {"id": 1, "start": 2.5, "end": 4.75, "text": " Tuanze kikao."},
            ],
        }
        body.update(extra)
        return body

    def test_seconds_become_milliseconds(self):
        """One unit, integer, everywhere — Rule 2's discipline applied to
        time rather than to money."""
        heard = segments.from_whisper(self.payload())

        assert [one.start_ms for one in heard.segments] == [0, 2_500]
        assert [one.end_ms for one in heard.segments] == [2_500, 4_750]
        assert all(isinstance(one.start_ms, int) for one in heard.segments)

    def test_the_text_is_stripped_of_the_leading_space_models_add(self):
        heard = segments.from_whisper(self.payload())

        assert heard.segments[0].text == "Habari za asubuhi."

    def test_the_language_the_model_found_is_carried(self):
        heard = segments.from_whisper(self.payload())

        assert heard.language == "sw"

    def test_a_missing_language_is_blank_and_not_guessed(self):
        heard = segments.from_whisper(self.payload(language=None))

        assert heard.language == ""

    def test_rounding_is_to_the_nearest_millisecond(self):
        heard = segments.from_whisper(
            self.payload(segments=[{"start": 1.2345, "end": 2.6789, "text": "x"}])
        )

        assert heard.segments[0].start_ms == 1_234
        assert heard.segments[0].end_ms == 2_679

    def test_a_diarising_wrapper_s_speaker_is_read(self):
        """Not whisper's own output — wrappers add it — and reading it
        costs nothing on a payload that has none."""
        heard = segments.from_whisper(
            self.payload(
                segments=[
                    {"start": 0, "end": 1, "text": "First.", "speaker": "S1"},
                    {"start": 1, "end": 2, "text": "Second.", "speaker": "S2"},
                ]
            )
        )

        assert heard.has_speaker_labels is True
        assert [one.speaker_label for one in heard.segments] == ["S1", "S2"]

    def test_text_with_no_segments_becomes_one_segment(self):
        """Some engines answer that way for very short audio, and a
        transcript with words in it is worth more than an empty one that
        is better shaped."""
        heard = segments.from_whisper({"text": "Asante.", "language": "sw", "segments": []})

        assert len(heard.segments) == 1
        assert heard.segments[0].text == "Asante."
        assert heard.language == "sw"

    def test_nothing_at_all_is_an_empty_transcript_and_not_a_crash(self):
        for nothing in ({}, {"segments": []}, {"text": "   "}, None, [], "", 7):
            heard = segments.from_whisper(nothing)
            assert heard.segments == ()

    def test_a_row_that_is_not_a_dict_is_skipped(self):
        heard = segments.from_whisper(
            self.payload(segments=["not a dict", {"start": 0, "end": 1, "text": "Kept."}])
        )

        assert [one.text for one in heard.segments] == ["Kept."]

    def test_an_empty_segment_is_dropped(self):
        heard = segments.from_whisper(
            self.payload(
                segments=[
                    {"start": 0, "end": 1, "text": " "},
                    {"start": 1, "end": 2, "text": "Kept."},
                ]
            )
        )

        assert [one.text for one in heard.segments] == ["Kept."]
        assert [one.index for one in heard.segments] == [0]

    def test_the_whole_thing_goes_through_the_normaliser(self):
        """So a whisper payload cannot smuggle in the shapes every test
        above rules out: out of order, inverted, or one huge block."""
        heard = segments.from_whisper(
            self.payload(
                segments=[
                    {"start": 9.0, "end": 10.0, "text": "Last."},
                    {"start": 3.0, "end": 1.0, "text": "Inverted."},
                    {"start": 0.0, "end": 1.0, "text": "First."},
                ]
            )
        )

        assert [one.text for one in heard.segments] == ["First.", "Inverted.", "Last."]
        assert [one.index for one in heard.segments] == [0, 1, 2]
        assert heard.segments[1].end_ms == heard.segments[1].start_ms


# --- the ceilings themselves ----------------------------------------------


def test_the_ceilings_are_where_the_documentation_says():
    """A limit written twice is a limit that disagrees with itself, so the
    app and the server are held to these by
    `tests/test_api_recordings.py` and the stage's own report."""
    assert limits.MAX_TITLE == 160
    assert limits.MAX_SEGMENTS == 10_000
    assert limits.MAX_SEGMENT_CHARACTERS == 2_000
    assert limits.MAX_TRANSCRIPT_CHARACTERS == 500_000
    assert limits.MAX_SPEAKER_LABEL == 16
    assert limits.MAX_RECORDINGS_PER_ACCOUNT == 1_000


def test_the_audio_ceilings_are_the_storage_seam_s_and_not_a_second_copy():
    """Ninety minutes and 150 MB live in `lifepilot_api.storage`, because
    a wallet scan and a meeting recording go through the same ticket and
    must not disagree about what too big means. Decision D72."""
    from lifepilot_api import storage

    assert storage.MAX_DURATION_MS == 90 * 60 * 1000
    assert storage.MAX_BYTES["audio/mp4"] == 150 * 1024 * 1024
    assert storage.MAX_BYTES["audio/wav"] == 150 * 1024 * 1024
    # And `limits.py` does not hold its own.
    assert not hasattr(limits, "MAX_DURATION_MS")


def test_no_module_in_meetings_imports_django_except_the_two_that_must():
    """Decision D67's division, as a property rather than a habit.

    `models.py` is a Django model and `transcribe.py` holds the job and
    the provider seam, both of which need the framework. The four rule
    modules do not, which is what makes everything above testable as a
    table.
    """
    import pathlib

    root = pathlib.Path(__file__).resolve().parent.parent / "backend/meetings"
    allowed = {"models.py", "transcribe.py", "apps.py"}

    for path in sorted(root.glob("*.py")):
        if path.name in allowed or path.name == "__init__.py":
            continue
        source = path.read_text(encoding="utf-8")
        assert "import django" not in source, path.name
        assert "from django" not in source, path.name

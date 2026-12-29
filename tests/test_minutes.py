"""Minutes, the citation gate, the cue phrases, and the export. As tables.

Phase 2 Stage 10. Four modules under `backend/meetings/` that import no
Django — `minutes`, `cues`, `export`, and `segments` from Stage 9 — which
is decision D67's division and the reason the whole of this file needs no
database, no request and no engine.

The one thing being protected here is the stage's own gate:

> **Every generated item cites a segment.**

`minutes.resolve` is where that is true or not, and most of the first
section is it being pushed at from every direction a misbehaving model
could push from — because a provider is the one thing in this product that
is allowed to be wrong, and the rule has to hold anyway.

`tests/test_api_minutes.py` is the HTTP half: the job, approval, the note
it writes, and the export as a file.
"""

from __future__ import annotations

from datetime import date as Date

import pytest

from lifepilot import phrases
from meetings import cues, export, minutes


# --- the citation gate ----------------------------------------------------


def item(**extra):
    body = {
        "kind": minutes.ACTION,
        "text": "Juma will send the quotation by Friday.",
        "source_index": 3,
    }
    body.update(extra)
    return body


class TestEveryItemCitesASegment:
    """The gate. A provider may summarise segments it was given, and every
    extracted item points at one."""

    def test_an_item_with_a_real_citation_survives(self):
        kept, uncited = minutes.resolve([item()], segment_count=10)

        assert len(kept) == 1
        assert kept[0].source_index == 3
        assert uncited == 0

    def test_an_item_with_no_citation_is_dropped(self):
        kept, uncited = minutes.resolve(
            [item(source_index=None)], segment_count=10
        )

        assert kept == ()
        assert uncited == 1

    def test_an_item_citing_past_the_end_is_dropped(self):
        """Index 400 of a twelve-segment meeting is a model counting
        rather than reading."""
        kept, uncited = minutes.resolve([item(source_index=400)], segment_count=12)

        assert kept == ()
        assert uncited == 1

    def test_a_negative_citation_is_dropped(self):
        kept, uncited = minutes.resolve([item(source_index=-1)], segment_count=10)

        assert kept == ()
        assert uncited == 1

    @pytest.mark.parametrize("nonsense", ["", "three", {}, [], None, 1.5j])
    def test_a_citation_that_is_not_a_number_is_dropped(self, nonsense):
        kept, uncited = minutes.resolve(
            [item(source_index=nonsense)], segment_count=10
        )

        assert kept == ()
        assert uncited == 1

    def test_true_is_not_a_citation_of_segment_one(self):
        """`True` is an integer in Python, and reading it as a citation
        would put a confident wrong reference in front of a reader. The
        same class of bug as `consent.given` reading `1` as yes."""
        kept, uncited = minutes.resolve([item(source_index=True)], segment_count=10)

        assert kept == ()
        assert uncited == 1

    def test_a_string_number_is_accepted_because_it_is_one(self):
        """A provider sending `"3"` has cited segment three. Refusing that
        would be refusing a real citation over its type."""
        kept, uncited = minutes.resolve([item(source_index="3")], segment_count=10)

        assert len(kept) == 1
        assert kept[0].source_index == 3
        assert uncited == 0

    def test_segment_zero_is_a_real_citation(self):
        """The off-by-one that would silently drop the first thing said in
        every meeting."""
        kept, uncited = minutes.resolve([item(source_index=0)], segment_count=10)

        assert len(kept) == 1
        assert uncited == 0

    def test_the_last_segment_is_in_range(self):
        kept, _ = minutes.resolve([item(source_index=9)], segment_count=10)

        assert len(kept) == 1

    def test_and_one_past_it_is_not(self):
        kept, uncited = minutes.resolve([item(source_index=10)], segment_count=10)

        assert kept == ()
        assert uncited == 1

    def test_a_transcript_with_no_segments_admits_nothing(self):
        kept, uncited = minutes.resolve([item(source_index=0)], segment_count=0)

        assert kept == ()
        assert uncited == 1

    def test_the_good_ones_survive_the_bad_ones(self):
        """A model that fabricates one citation has not invalidated the
        rest of what it found."""
        kept, uncited = minutes.resolve(
            [
                item(text="Real one.", source_index=1),
                item(text="Invented.", source_index=999),
                item(text="Also real.", source_index=2),
            ],
            segment_count=5,
        )

        assert [one.text for one in kept] == ["Real one.", "Also real."]
        assert uncited == 1

    def test_how_many_were_dropped_is_reported_and_not_swallowed(self):
        """*How often a model fabricates a citation* is the one number
        that decides whether a provider is fit to use, and a number
        nobody records is a question nobody can answer."""
        _, uncited = minutes.resolve(
            [item(source_index=99) for _ in range(4)], segment_count=3
        )

        assert uncited == 4


class TestWhatElseIsDropped:
    @pytest.mark.parametrize("kind", ["note", "task", "", None, "DECISION"])
    def test_an_unknown_kind_is_dropped(self, kind):
        """A provider inventing a fourth category is a provider whose
        output nothing in the product knows how to draw."""
        kept, _ = minutes.resolve([item(kind=kind)], segment_count=10)

        assert kept == ()

    @pytest.mark.parametrize("nothing", ["", "   ", "\n", None])
    def test_an_item_with_no_text_is_dropped(self, nothing):
        """An empty item is a citation with no claim attached."""
        kept, _ = minutes.resolve([item(text=nothing)], segment_count=10)

        assert kept == ()

    @pytest.mark.parametrize("junk", ["a string", 7, None, ["kind", "text"]])
    def test_something_that_is_not_an_item_at_all_is_dropped(self, junk):
        kept, _ = minutes.resolve([junk], segment_count=10)

        assert kept == ()

    def test_the_text_is_collapsed_to_one_line(self):
        kept, _ = minutes.resolve(
            [item(text="  Tutatuma\n\n  barua  pepe. ")], segment_count=10
        )

        assert kept[0].text == "Tutatuma barua pepe."

    def test_a_very_long_item_is_cut_rather_than_dropped(self):
        """It cited a real segment and says something; the length is the
        model pasting a paragraph in, not a reason to lose the claim."""
        kept, uncited = minutes.resolve(
            [item(text="x" * 5_000)], segment_count=10
        )

        assert len(kept) == 1
        assert len(kept[0].text) == minutes.MAX_ITEM_CHARACTERS
        assert uncited == 0

    def test_past_the_item_ceiling_the_rest_stop(self, monkeypatch):
        """A model that emits two hundred items has summarised nothing: it
        has relabelled the transcript."""
        monkeypatch.setattr(minutes, "MAX_ITEMS", 3)

        kept, uncited = minutes.resolve(
            [item(text=f"Point {n}.", source_index=n) for n in range(10)],
            segment_count=20,
        )

        assert len(kept) == 3
        # Not counted as uncited: they cited fine, and saying otherwise
        # would corrupt the one number that measures a provider.
        assert uncited == 0

    def test_an_unknown_state_becomes_open_rather_than_dropping_the_item(self):
        kept, _ = minutes.resolve([item(state="pending")], segment_count=10)

        assert kept[0].state == minutes.OPEN

    def test_a_due_date_that_is_not_a_date_is_forgotten(self):
        kept, _ = minutes.resolve([item(due_on="next Friday")], segment_count=10)

        assert kept[0].due_on is None

    def test_a_real_date_is_kept(self):
        kept, _ = minutes.resolve(
            [item(due_on=Date(2026, 12, 18))], segment_count=10
        )

        assert kept[0].due_on == Date(2026, 12, 18)

    def test_a_responsible_name_is_trimmed_not_resolved(self):
        """A name as spoken, never an account. Nothing here looks anybody
        up, which is why a long one is cut rather than rejected."""
        kept, _ = minutes.resolve(
            [item(responsible_name="  Juma   Said  " + "x" * 200)],
            segment_count=10,
        )

        assert len(kept[0].responsible_name) == minutes.MAX_RESPONSIBLE_NAME
        assert kept[0].responsible_name.startswith("Juma Said")


class TestReadingOrder:
    def test_decisions_then_actions_then_risks(self):
        ordered = minutes.ordered(
            [
                minutes.Item(kind=minutes.RISK, text="r", source_index=0),
                minutes.Item(kind=minutes.ACTION, text="a", source_index=1),
                minutes.Item(kind=minutes.DECISION, text="d", source_index=2),
            ]
        )

        assert [one.kind for one in ordered] == [
            minutes.DECISION,
            minutes.ACTION,
            minutes.RISK,
        ]

    def test_within_a_kind_the_order_said_survives(self):
        """Which for a transcript is the order they were said in, and a
        set of minutes that reordered what was said would be harder to
        follow than the recording."""
        ordered = minutes.ordered(
            [
                minutes.Item(kind=minutes.ACTION, text="second", source_index=5),
                minutes.Item(kind=minutes.ACTION, text="first", source_index=1),
            ]
        )

        assert [one.text for one in ordered] == ["second", "first"]


# --- editing --------------------------------------------------------------


class TestCorrectingADraft:
    def test_a_body_is_kept_exactly_including_its_layout(self):
        """The layout is part of what somebody wrote, and a server that
        normalised it would be editing the document."""
        written = "## Notes\n\n- one\n- two\n\n\nAnd a trailing thought.\n"

        assert minutes.body_of(written) == written

    def test_an_empty_body_is_allowed(self):
        """The extractive provider leaves it empty on purpose: it can find
        what was said and only a person who was there can say what the
        meeting was about."""
        assert minutes.body_of("") == ""
        assert minutes.body_of(None) == ""

    def test_a_body_past_the_ceiling_is_refused(self):
        with pytest.raises(minutes.MinutesRefused) as refused:
            minutes.body_of("x" * (minutes.MAX_BODY_CHARACTERS + 1))

        assert refused.value.code == "meetings.minutes.too_long"
        assert refused.value.field == "body"

    def test_the_body_ceiling_matches_a_notes_so_approval_cannot_fail(self):
        """Approval copies this text into a note. A ceiling here that was
        higher than the one there would produce minutes that cannot be
        approved — a refusal at the last step of a flow, which is the
        worst place to put one."""
        from notes import limits as note_limits

        assert minutes.MAX_BODY_CHARACTERS == note_limits.MAX_BODY_CHARACTERS

    def test_an_item_edit_is_collapsed_to_one_line(self):
        assert minutes.edited_item_text(" Juma  to\nsend it. ") == "Juma to send it."

    @pytest.mark.parametrize("nothing", ["", "   ", None])
    def test_emptying_an_item_is_refused(self, nothing):
        with pytest.raises(minutes.MinutesRefused) as refused:
            minutes.edited_item_text(nothing)

        assert refused.value.code == "meetings.minutes.item.empty"

    def test_an_over_long_item_edit_is_refused_and_not_cut(self):
        """Unlike a provider's: a person typing past the ceiling should be
        told, where a model's paragraph is cut because nobody is waiting
        to hear about it."""
        with pytest.raises(minutes.MinutesRefused) as refused:
            minutes.edited_item_text("x" * (minutes.MAX_ITEM_CHARACTERS + 1))

        assert refused.value.code == "meetings.minutes.item.too_long"

    @pytest.mark.parametrize("state", ["open", "done", "dropped", "DONE", " open "])
    def test_the_three_states_are_accepted(self, state):
        assert minutes.checked_state(state) in minutes.STATES

    @pytest.mark.parametrize("state", ["pending", "", "finished", None])
    def test_and_nothing_else_is(self, state):
        with pytest.raises(minutes.MinutesRefused) as refused:
            minutes.checked_state(state)

        assert refused.value.code == "meetings.minutes.item.state.unknown"
        assert "open" in refused.value.params["options"]

    @pytest.mark.parametrize("kind", ["decision", "action", "risk", "ACTION"])
    def test_the_three_kinds_are_accepted(self, kind):
        assert minutes.checked_kind(kind) in minutes.KINDS

    def test_a_dropped_item_is_not_a_deleted_one(self):
        """An action somebody decided not to do is part of the record. An
        item that vanished would leave the minutes saying the thing was
        never raised."""
        assert minutes.DROPPED in minutes.STATES


class TestApproval:
    def test_a_draft_may_be_approved(self):
        assert minutes.may_be_approved(minutes.DRAFT) is None

    def test_an_approved_one_may_not_be_approved_again(self):
        with pytest.raises(minutes.MinutesRefused) as refused:
            minutes.may_be_approved(minutes.APPROVED)

        assert refused.value.code == "meetings.minutes.already_approved"


# --- the cue phrases ------------------------------------------------------


class TestWhatASentenceAnnouncesItselfAs:
    @pytest.mark.parametrize(
        "said",
        [
            "So we agreed to use the Ubungo supplier.",
            "It was decided that the budget stands.",
            "We have decided to postpone the launch.",
            "The decision is to proceed in January.",
        ],
    )
    def test_an_english_decision(self, said):
        assert cues.kind_of(said) == minutes.DECISION

    @pytest.mark.parametrize(
        "said",
        [
            "Tumeamua kutumia muuzaji wa Ubungo.",
            "Tumekubaliana kuahirisha uzinduzi.",
            "Uamuzi ni kuendelea mwezi Januari.",
            "Iliamuliwa kuwa bajeti inabaki hivyo.",
        ],
    )
    def test_a_kiswahili_decision(self, said):
        assert cues.kind_of(said) == minutes.DECISION

    @pytest.mark.parametrize(
        "said",
        [
            "Action for Juma to send the quotation.",
            "I will follow up with the bank tomorrow.",
            "She needs to confirm the venue by Friday.",
            "Please send the figures before the end of the week.",
        ],
    )
    def test_an_english_action(self, said):
        assert cues.kind_of(said) == minutes.ACTION

    @pytest.mark.parametrize(
        "said",
        [
            "Nitafuatilia na benki kesho.",
            "Atatuma bei ifikapo Ijumaa.",
            "Jukumu la Amina ni kuandaa ripoti.",
            "Anapaswa kuhakikisha ukumbi umepatikana.",
        ],
    )
    def test_a_kiswahili_action(self, said):
        assert cues.kind_of(said) == minutes.ACTION

    @pytest.mark.parametrize(
        "said",
        [
            "The risk is that the permit does not arrive in time.",
            "The problem is nobody has the key.",
            "I am worried about the rains.",
            "It is still unclear who signs this off.",
        ],
    )
    def test_an_english_risk(self, said):
        assert cues.kind_of(said) == minutes.RISK

    @pytest.mark.parametrize(
        "said",
        [
            "Tatizo ni hakuna mtu na kibali.",
            "Changamoto ni mvua.",
            "Nina wasiwasi kuhusu muda.",
            "Bado haijulikani nani atasaini.",
        ],
    )
    def test_a_kiswahili_risk(self, said):
        assert cues.kind_of(said) == minutes.RISK

    @pytest.mark.parametrize(
        "said",
        [
            "Good morning everyone.",
            "Habari za asubuhi.",
            "Can everybody hear me?",
            "",
            "   ",
        ],
    )
    def test_ordinary_talk_announces_nothing(self, said):
        """Which is most of a meeting, and is why the extractive provider
        is a *start* rather than a summary."""
        assert cues.kind_of(said) is None

    def test_a_mixed_language_sentence_is_still_matched(self):
        """A `mixed` meeting switches mid sentence and the transcript does
        not say where, so both lists are tried against every segment."""
        assert cues.kind_of("Okay, tumeamua we go with the second quote.") == (
            minutes.DECISION
        )

    def test_matching_ignores_case(self):
        assert cues.kind_of("WE AGREED TO PROCEED.") == minutes.DECISION
        assert cues.kind_of("TUMEAMUA KUENDELEA.") == minutes.DECISION

    def test_an_action_beats_a_decision_in_the_same_sentence(self):
        """*"We agreed Juma will send the quotation by Friday"* is both,
        and it is an action: the decision is in the body either way, and
        an action with nobody assigned is the thing that gets forgotten.
        """
        said = "We agreed that Juma will send the quotation by Friday."

        assert cues.kind_of(said) == minutes.ACTION

    def test_and_a_risk_loses_to_both(self):
        """A sentence that settles something is not an open concern
        however worried it sounds."""
        said = "The problem is the rains, so we decided to start in March."

        assert cues.kind_of(said) == minutes.DECISION

    def test_the_precedence_covers_every_kind(self):
        """Or `kind_of` could find a cue and return None."""
        assert set(cues.PRECEDENCE) == set(minutes.KINDS)


class TestFindingWhoIsResponsible:
    def test_a_name_after_an_english_marker(self):
        assert cues.responsible_in("Action for Juma to send it.") == "Juma"

    def test_a_name_after_a_kiswahili_marker(self):
        assert cues.responsible_in("Jukumu la Amina ni kuandaa ripoti.") == "Amina"

    def test_two_names_worth_of_a_name(self):
        assert cues.responsible_in("Action for Juma Said to send it.") == "Juma Said"

    def test_punctuation_is_stripped(self):
        assert cues.responsible_in("Assigned to Amina, who will confirm.") == "Amina"

    def test_no_marker_means_no_name(self):
        """Rather than guessing from the first capitalised word, which
        would make *"Friday"* the responsible party."""
        assert cues.responsible_in("Juma will send it by Friday.") == ""

    def test_a_lowercase_word_after_a_marker_is_not_a_name(self):
        assert cues.responsible_in("Action for everybody to review it.") == ""

    def test_there_is_no_fallback_to_the_speaker(self):
        """A wrong name on an action item in a document people act on is
        worse than no name, and a reviewer who sees a blank can fill it in
        from the citation in one tap."""
        assert cues.responsible_in("Somebody has to call the office.") == ""

    @pytest.mark.parametrize("nothing", ["", None])
    def test_nothing_in_nothing_out(self, nothing):
        assert cues.responsible_in(nothing) == ""


def test_every_cue_list_has_both_languages_and_nothing_blank():
    """These are **words**, and a list of them that nobody checks is a
    list that quietly works in one language."""
    for kind, phrases_by_language in cues.BY_KIND.items():
        assert set(phrases_by_language) == {"en", "sw"}, kind
        for language, found in phrases_by_language.items():
            assert found, (kind, language)
            for cue in found:
                assert cue.strip(), (kind, language)
                # Lowercase, because matching is done on a casefolded
                # segment and a capitalised cue would never match.
                assert cue == cue.casefold(), cue


def test_the_kiswahili_cues_are_not_the_english_ones():
    """Translating the English list word for word would produce phrases
    that are grammatical and that nobody says."""
    for phrases_by_language in cues.BY_KIND.values():
        assert not set(phrases_by_language["en"]) & set(phrases_by_language["sw"])


# --- the export -----------------------------------------------------------


def line(**extra):
    body = {
        "kind": minutes.ACTION,
        "text": "Juma to send the quotation.",
        "at_ms": 754_000,
    }
    body.update(extra)
    return export.Line(**body)


def rendered(fmt=export.MARKDOWN, tongue=phrases.ENGLISH, **extra):
    body = {
        "title": "Board meeting",
        "started_at": "2026-12-09T14:30:00+00:00",
        "duration_ms": 25 * 60_000,
        "language": "sw",
        "body": "We talked about the supplier.",
        "items": [line()],
        "state": minutes.DRAFT,
    }
    body.update(extra)
    return export.render(fmt=fmt, tongue=tongue, **body)


class TestTheExportedDocument:
    def test_markdown_has_headings_and_bullets(self):
        out = rendered()

        assert out.startswith("# Board meeting")
        assert "## Summary" in out
        assert "## Action items" in out
        assert "- Juma to send the quotation." in out

    def test_text_has_the_same_structure_with_underlines(self):
        """A record of a meeting is a structured document in plain text
        too; a wall of prose would be a worse file, not a simpler one."""
        out = rendered(fmt=export.TEXT)

        assert "Board meeting\n====" in out
        assert "Action items\n----" in out
        assert "* Juma to send the quotation." in out
        assert "#" not in out

    def test_every_item_carries_its_timestamp(self):
        """The exported form of the citation: a reader with the recording
        can find the moment, and one without it can see there was one."""
        assert "`12:34`" in rendered()
        assert "[12:34]" in rendered(fmt=export.TEXT)

    def test_a_meeting_past_the_hour_shows_hours(self):
        out = rendered(items=[line(at_ms=3_723_000)])

        assert "1:02:03" in out

    def test_the_items_are_in_reading_order(self):
        out = rendered(
            items=[
                line(kind=minutes.RISK, text="A risk."),
                line(kind=minutes.ACTION, text="An action."),
                line(kind=minutes.DECISION, text="A decision."),
            ]
        )

        assert out.index("Decisions") < out.index("Action items")
        assert out.index("Action items") < out.index("Open concerns")

    def test_an_empty_kind_gets_no_heading(self):
        out = rendered(items=[line(kind=minutes.DECISION)])

        assert "Decisions" in out
        assert "Action items" not in out
        assert "Open concerns" not in out

    def test_who_and_when_are_shown_when_an_item_has_them(self):
        out = rendered(
            items=[line(responsible_name="Juma Said", due_on=Date(2026, 12, 18))]
        )

        assert "who: Juma Said" in out
        assert "by: 2026-12-18" in out

    def test_a_done_item_says_so_and_a_dropped_one_too(self):
        done = rendered(items=[line(state=minutes.DONE)])
        dropped = rendered(items=[line(state=minutes.DROPPED)])

        assert "[done]" in done
        assert "[dropped]" in dropped

    def test_the_body_is_reproduced_exactly(self):
        written = "## Mine\n\n- one\n- two"

        assert written in rendered(body=written)

    def test_an_approved_set_says_when(self):
        out = rendered(state=minutes.APPROVED, approved_at="2026-12-09T15:00:00")

        assert "Approved 2026-12-09T15:00:00" in out

    def test_a_draft_says_draft(self):
        assert "Draft" in rendered()

    def test_the_length_is_in_whole_minutes(self):
        assert "25 minutes" in rendered()

    def test_nothing_drafted_says_so_rather_than_being_blank(self):
        out = rendered(body="", items=[])

        assert "Nothing was drafted" in out

    def test_the_transcript_is_absent_unless_asked_for(self):
        assert "Transcript" not in rendered()

    def test_and_present_when_it_is(self):
        out = rendered(
            segments=[
                export.Spoken(at_ms=0, speaker_label="S1", text="Habari za asubuhi."),
                export.Spoken(at_ms=2_500, speaker_label="", text="Tuanze."),
            ]
        )

        assert "## Transcript" in out
        assert "**S1** Habari za asubuhi." in out
        # A segment with no speaker is not given a blank label.
        assert "**** " not in out

    def test_the_file_ends_in_exactly_one_newline(self):
        """A file that ends in four blank lines is a file that was
        assembled rather than written."""
        out = rendered()

        assert out.endswith("\n")
        assert not out.endswith("\n\n")


class TestTheExportIsInTheReadersLanguage:
    def test_the_headings_are_translated(self):
        out = rendered(tongue=phrases.SWAHILI)

        assert "## Muhtasari" in out
        assert "## Hatua za kuchukua" in out
        assert "Summary" not in out
        assert "Action items" not in out

    def test_but_what_was_said_is_not(self):
        """Translating an item would be rewriting what somebody said."""
        out = rendered(
            tongue=phrases.SWAHILI, items=[line(text="Juma to send the quotation.")]
        )

        assert "Juma to send the quotation." in out

    def test_and_neither_is_the_body_somebody_wrote(self):
        out = rendered(tongue=phrases.SWAHILI, body="My own summary.")

        assert "My own summary." in out

    def test_the_two_languages_differ(self):
        assert rendered(tongue=phrases.ENGLISH) != rendered(tongue=phrases.SWAHILI)

    def test_every_heading_code_exists_in_the_catalogue(self):
        """`phrases.written` returns an unknown code verbatim rather than
        raising, so a missing one shows up as a dotted code in somebody's
        document. This is the cheap check; `test_phrases.py` holds the
        thorough one."""
        for code in export.HEADINGS.values():
            assert code in phrases.CATALOGUE

        out = rendered()
        assert "meetings.export." not in out


class TestTheFilename:
    def test_the_date_comes_first_so_a_folder_sorts(self):
        name = export.filename_for(
            title="Board meeting",
            started_at="2026-12-09T14:30:00+00:00",
            fmt=export.MARKDOWN,
        )

        assert name == "2026-12-09-Board-meeting.md"

    def test_nothing_unsafe_survives(self):
        """It goes into a `Content-Disposition` header, and a title with a
        quote in it must not produce a header that means something else."""
        name = export.filename_for(
            title='../../etc/passwd "; drop',
            started_at="2026-12-09T14:30:00+00:00",
            fmt=export.TEXT,
        )

        assert "/" not in name
        assert '"' not in name
        assert ".." not in name
        assert name.endswith(".txt")

    def test_a_meeting_with_no_title_still_gets_a_name(self):
        name = export.filename_for(title="", started_at="", fmt=export.MARKDOWN)

        assert name == "meeting.md"

    def test_an_unknown_format_falls_back_rather_than_crashing(self):
        """The view refuses one before reaching here; this is the second
        line, because a filename is not where a refusal belongs."""
        name = export.filename_for(title="x", started_at="", fmt="pdf")

        assert name.endswith(".txt")

    def test_a_long_title_is_cut(self):
        name = export.filename_for(
            title="word " * 100, started_at="2026-12-09", fmt=export.TEXT
        )

        assert len(name) <= 84


def test_the_two_formats_decision_D78_settled():
    """Markdown and plain text first; PDF adds a rendering dependency and
    waits until somebody wants it."""
    assert export.FORMATS == ("md", "txt")
    assert set(export.CONTENT_TYPES) == {"md", "txt"}


def test_the_ceilings_are_where_the_documentation_says():
    assert minutes.MAX_ITEMS == 40
    assert minutes.MAX_ITEM_CHARACTERS == 300
    assert minutes.MAX_BODY_CHARACTERS == 50_000
    assert minutes.MAX_RESPONSIBLE_NAME == 80


def test_the_rule_modules_still_import_no_django():
    """Decision D67's division, as a property rather than a habit. Stage 9
    asserted this over three modules; Stage 10 added three more, and Stage
    16's reader is the first one this assertion caught before a human
    did."""
    import pathlib

    root = pathlib.Path(__file__).resolve().parent.parent / "backend/meetings"
    allowed = {
        "models.py",
        "transcribe.py",
        "draft.py",
        "apps.py",
        "__init__.py",
        # Stage 15. Textually clean, and still not framework-free: it
        # reaches `lifepilot_api.fieldcrypt`, which reads a Django
        # setting for the keys. Listing it here says that out loud rather
        # than letting it pass a check it only passes on a technicality.
        "encrypted.py",
        # Release 2 Phase M. Three, and each is here for a reason worth
        # reading rather than because it was convenient:
        #
        # `soniox.py` reads a Django setting for its credentials and is a
        # provider, which is `transcribe.py`'s own category.
        # `live.py` writes rows and reads settings.
        # `revisions.py` writes rows in a transaction.
        #
        # None of them holds a *rule* — the rules this phase added are in
        # `status.py` and in `segments.from_soniox`, both of which are
        # checked below. That is the division D67 is about, and these
        # three are on the custody side of it.
        "soniox.py",
        "live.py",
        "revisions.py",
    }

    checked = []
    for path in sorted(root.glob("*.py")):
        if path.name in allowed:
            continue
        source = path.read_text(encoding="utf-8")
        assert "import django" not in source, path.name
        assert "from django" not in source, path.name
        checked.append(path.name)

    assert set(checked) == {
        # Risk R16's arithmetic: word error rate, and whether the
        # reading survived the transcription. Pure for the same reason
        # `segments.py` is — every case is then a table instead of a paid
        # API call — and checked here rather than allowed, which is what
        # this assertion exists to force somebody to say out loud.
        "accuracy.py",
        # Stage 16. Reading a duration out of an m4a header is audio
        # knowledge and needs nothing but `struct`, so it is checked
        # rather than allowed — and this assertion is what noticed it
        # existed.
        "audio.py",
        "consent.py",
        "cues.py",
        "export.py",
        "languages.py",
        "limits.py",
        "minutes.py",
        # Release 2 Phase Q. Which of §8's seven questions somebody asked
        # is a reading of words in two languages and nothing else — no
        # database, no framework — which is what lets
        # `tests/test_meeting_questions.py` cross the phrase lists as a
        # table. What the answer is *made of* needs four Django tables and
        # lives in `lifepilot_api/meeting_answers.py`, which is where a
        # read across several apps belongs.
        "questions.py",
        # Release 2 Phase Q. What the words of a search are, and what
        # counts as a match. The ORM decides nothing here, because none of
        # what §10 searches can be a `WHERE` clause — it is encrypted.
        "search.py",
        # Release 2 Phase P. Counting what an account's meetings add up to
        # reads `status.of` for every row and adds four integers. It takes
        # an iterable of plain dicts for exactly this reason — so the
        # figures a screen shows are tested as a table of cases rather
        # than against a database.
        "overview.py",
        "segments.py",
        # Release 2 Phase M. Deriving a meeting's status from the columns
        # that hold facts is a rule and nothing else — no database, no
        # framework, no clock — which is what lets
        # `tests/test_meeting_status.py` cross every combination of its
        # inputs as a table.
        "status.py",
    }


# --- Release 2 Phase Q: two more kinds, and two fields no model may set ---


class TestTheTwoNewKinds:
    """Topics and points, which §2 and §3 of the Phase 3 directive ask for.

    They are **kinds of item** and not fields on the minutes, and that is
    the decision this class exists to hold: §11 asks that AI-generated
    content link to supporting transcript evidence, and an item is the only
    shape in this module that carries a citation. A list of topic strings
    on the minutes row could not be checked against anything.
    """

    def test_a_topic_and_a_point_are_items_like_any_other(self):
        items, uncited = minutes.resolve(
            [
                {"kind": "topic", "text": "The budget.", "source_index": 0},
                {"kind": "point", "text": "March is the deadline.", "source_index": 1},
            ],
            segment_count=2,
        )

        assert uncited == 0
        assert [one.kind for one in items] == ["topic", "point"]

    def test_and_one_with_no_citation_is_dropped_the_same_way(self):
        """The property the whole module exists for, extended to the new
        kinds rather than assumed to extend."""
        items, uncited = minutes.resolve(
            [
                {"kind": "topic", "text": "The budget."},
                {"kind": "point", "text": "Note that.", "source_index": 99},
            ],
            segment_count=2,
        )

        assert items == ()
        assert uncited == 2

    def test_the_reading_order_puts_them_above_the_three_that_existed(self):
        """A topic is a heading, so it reads above what is under it — and
        the last three keep the order Phase 2 gave them, so an existing set
        of minutes reads exactly as it did."""
        assert minutes.READING_ORDER == (
            "topic",
            "point",
            "decision",
            "action",
            "risk",
        )
        assert minutes.READING_ORDER[2:] == ("decision", "action", "risk")

    def test_ordered_sorts_by_it(self):
        items = (
            minutes.Item(kind="risk", text="A worry.", source_index=0),
            minutes.Item(kind="topic", text="The budget.", source_index=1),
            minutes.Item(kind="action", text="Juma will send it.", source_index=2),
        )

        assert [one.kind for one in minutes.ordered(items)] == [
            "topic",
            "action",
            "risk",
        ]


class TestWhatAProviderMayNotDecide:
    """Priority and review are the reviewer's, structurally.

    §5 says *if an owner or due date is unclear, request user input
    instead of inventing one*, and the same argument covers the other two
    columns a draft could fill in. A provider that sent `priority: high`
    would be deciding what matters to somebody else; one that sent
    `review: confirmed` would be marking its own homework.

    `resolve` therefore **ignores both**, which makes it structural rather
    than a convention a future call site could forget.
    """

    def test_a_priority_in_a_draft_is_discarded(self):
        items, _ = minutes.resolve(
            [
                {
                    "kind": "action",
                    "text": "Juma will send the quotation.",
                    "source_index": 0,
                    "priority": "high",
                }
            ],
            segment_count=1,
        )

        assert items[0].priority == minutes.NORMAL

    def test_a_review_in_a_draft_is_discarded(self):
        items, _ = minutes.resolve(
            [
                {
                    "kind": "decision",
                    "text": "We agreed to proceed.",
                    "source_index": 0,
                    "review": "confirmed",
                }
            ],
            segment_count=1,
        )

        assert items[0].review == minutes.PENDING

    def test_a_description_and_a_topic_are_taken(self):
        """The other two new fields **are** a provider's to send, because
        neither is a judgement about the reviewer: a description restates
        what the sentence said, and a topic files it under a heading the
        same draft produced."""
        items, _ = minutes.resolve(
            [
                {
                    "kind": "decision",
                    "text": "We agreed to proceed.",
                    "source_index": 0,
                    "detail": "Discussed at length;\nnobody objected.",
                    "topic": "The budget",
                }
            ],
            segment_count=1,
        )

        assert items[0].detail == "Discussed at length;\nnobody objected."
        assert items[0].topic == "The budget"

    def test_a_description_keeps_its_newlines_and_a_topic_does_not(self):
        """A description is allowed to be a paragraph; a topic is a label
        on one line, like the title above it."""
        items, _ = minutes.resolve(
            [
                {
                    "kind": "topic",
                    "text": "The budget.",
                    "source_index": 0,
                    "topic": "two\nlines",
                }
            ],
            segment_count=1,
        )

        assert "\n" not in items[0].topic

    def test_both_are_cut_to_their_ceilings(self):
        items, _ = minutes.resolve(
            [
                {
                    "kind": "point",
                    "text": "Note that.",
                    "source_index": 0,
                    "detail": "x" * 5_000,
                    "topic": "y" * 500,
                }
            ],
            segment_count=1,
        )

        assert len(items[0].detail) == minutes.MAX_DETAIL_CHARACTERS
        assert len(items[0].topic) == minutes.MAX_TOPIC_CHARACTERS


class TestReviewIsNotState:
    """Two columns, two questions, and conflating them loses the one §11
    is about.

    `state` is *what happened to the thing the item describes*; `review` is
    *whether a person has checked the item at all*. An action nobody has
    verified and an action nobody has started are both `open`.
    """

    def test_they_are_different_vocabularies(self):
        assert set(minutes.STATES).isdisjoint(minutes.REVIEWS)

    def test_a_fresh_item_is_open_and_unreviewed(self):
        items, _ = minutes.resolve(
            [{"kind": "action", "text": "Juma will send it.", "source_index": 0}],
            segment_count=1,
        )

        assert items[0].state == minutes.OPEN
        assert items[0].review == minutes.PENDING

    def test_rejected_is_a_review_and_dropped_is_a_state(self):
        """Both mean *not going to happen* about different things: one says
        the model was wrong, the other says the room changed its mind."""
        assert minutes.REJECTED in minutes.REVIEWS
        assert minutes.DROPPED in minutes.STATES
        assert minutes.REJECTED not in minutes.STATES


class TestTheNewCues:
    """What a chair says out loud, in both languages."""

    def test_an_agenda_item_announces_itself(self):
        assert cues.kind_of("Next item, the budget.") == "topic"
        assert cues.kind_of("Ajenda ya pili ni bajeti.") == "topic"

    def test_an_important_point_announces_itself(self):
        assert cues.kind_of("The key point is that March is fixed.") == "point"
        assert cues.kind_of("Jambo muhimu ni tarehe.") == "point"

    def test_a_sentence_that_settles_something_is_not_a_heading(self):
        """**The direction that matters.** A loose cue in either new list
        can only add a weak item; it must not be able to relabel a decision
        as a heading, which would lose the thing people act on."""
        assert (
            cues.kind_of("Let's discuss the budget — we agreed to cut it.")
            == "decision"
        )
        assert (
            cues.kind_of("Next item: action for Juma to send the quotation.")
            == "action"
        )
        assert cues.kind_of("The key point is we agreed to proceed.") == "decision"

    def test_kuhusu_is_not_a_cue(self):
        """It means *about*, and appears in ordinary sentences all day.
        This is `"is to"`'s lesson applied before it could cost anything."""
        assert cues.kind_of("Tulizungumza kuhusu bei ya mafuta.") is None

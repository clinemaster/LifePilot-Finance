"""The notepad's rules, without a database.

`notes.folders`, `notes.tags`, `notes.search`, `notes.reminders` and
`notes.limits` import no Django — decision D67 — so every awkward case here
is a table rather than three requests. What HTTP adds is
`tests/test_api_notes.py`'s, and what two accounts cannot do to each other
is `tests/test_isolation.py`'s.
"""

from __future__ import annotations

from datetime import datetime, timedelta

import pytest

from notes import folders, limits, reminders, search, tags

#: A tree shaped like somebody's actual filing:
#:
#:   1 Work
#:     2 Projects
#:       3 Bridge
#:     4 Payroll
#:   5 Home
TREE_PARENTS = {1: None, 2: 1, 3: 2, 4: 1, 5: None}
TREE_CHILDREN = {None: [1, 5], 1: [2, 4], 2: [3]}
TREE_NAMES = {1: "Work", 2: "Projects", 3: "Bridge", 4: "Payroll", 5: "Home"}


class TestFolderShape:
    def test_a_root_is_one_level_down(self):
        assert folders.depth_of(1, TREE_PARENTS) == 1

    def test_depth_counts_the_whole_chain(self):
        assert folders.depth_of(3, TREE_PARENTS) == 3

    def test_no_folder_at_all_is_zero_rather_than_one(self):
        """Where an unfiled note lives. It is not a folder, so it is not a
        level."""
        assert folders.depth_of(None, TREE_PARENTS) == 0

    def test_ancestors_run_upwards_from_the_folder_itself(self):
        assert folders.ancestors(3, TREE_PARENTS) == [3, 2, 1]

    def test_a_path_reads_downwards_for_a_breadcrumb(self):
        assert folders.path_of(3, TREE_PARENTS, TREE_NAMES) == [
            "Work",
            "Projects",
            "Bridge",
        ]

    def test_a_path_to_nowhere_is_empty(self):
        assert folders.path_of(None, TREE_PARENTS, TREE_NAMES) == []

    def test_a_name_is_trimmed_and_its_whitespace_collapsed(self):
        assert folders.normalise_name("  My   Notes  ") == "My Notes"

    def test_a_name_of_only_spaces_is_no_name(self):
        assert folders.normalise_name("   ") == ""
        assert folders.normalise_name(None) == ""

    def test_a_name_is_cut_at_the_ceiling(self):
        assert len(folders.normalise_name("x" * 500)) == limits.MAX_FOLDER_NAME


class TestCycles:
    def test_a_folder_cannot_be_its_own_parent(self):
        assert folders.would_cycle(1, 1, TREE_PARENTS) is True

    def test_a_folder_cannot_move_into_its_own_child(self):
        """The one somebody does by dragging."""
        assert folders.would_cycle(1, 2, TREE_PARENTS) is True

    def test_nor_into_a_deeper_descendant(self):
        assert folders.would_cycle(1, 3, TREE_PARENTS) is True

    def test_a_sideways_move_is_fine(self):
        assert folders.would_cycle(4, 2, TREE_PARENTS) is False

    def test_a_move_to_the_top_can_never_cycle(self):
        """The root is not a folder, so nothing can be inside it twice."""
        assert folders.would_cycle(3, None, TREE_PARENTS) is False

    def test_a_parent_map_that_already_holds_a_cycle_does_not_hang(self):
        """A database that somehow holds one must not take the request with
        it. Every walk here is bounded."""
        broken = {1: 2, 2: 3, 3: 1}

        assert folders.ancestors(1, broken) == [1, 2, 3]
        assert folders.depth_of(1, broken) == 3

    def test_the_refusal_names_the_cycle_before_the_depth(self):
        """A cycle makes any depth answer meaningless, so it is checked
        first."""
        assert (
            folders.refuse_move(1, 3, TREE_PARENTS, TREE_CHILDREN) == folders.CYCLE
        )


class TestDepthCeiling:
    def test_a_new_folder_inside_a_legal_tree_is_allowed(self):
        assert folders.refuse_new(3, TREE_PARENTS) is None

    def test_a_new_folder_at_the_ceiling_is_refused(self):
        deep = {n: (n - 1 if n > 1 else None) for n in range(1, limits.MAX_FOLDER_DEPTH + 1)}

        assert folders.depth_of(limits.MAX_FOLDER_DEPTH, deep) == (
            limits.MAX_FOLDER_DEPTH
        )
        assert folders.refuse_new(limits.MAX_FOLDER_DEPTH, deep) == folders.TOO_DEEP

    def test_a_subtree_carries_its_own_height(self):
        """A leaf is one level; a branch is as deep as its deepest child."""
        assert folders.subtree_height(3, TREE_CHILDREN) == 1
        assert folders.subtree_height(1, TREE_CHILDREN) == 3

    def test_a_move_is_judged_by_the_whole_subtree_and_not_the_folder(self):
        """Moving a folder moves everything under it, which is the case a
        depth check on the folder alone would miss."""
        # A six-deep chain with ids of its own, so nothing collides with
        # the tree above: 101 at the top, 106 at the bottom.
        chain = {100 + n: (100 + n - 1 if n > 1 else None) for n in range(1, 7)}
        deep = {**TREE_PARENTS, **chain, 1: 106}

        assert folders.depth_of(106, deep) == 6
        assert folders.subtree_height(1, TREE_CHILDREN) == 3

        # `Work` is three levels tall. Hanging it under a folder already
        # six deep would make nine, which is past the ceiling.
        assert folders.depth_after(1, 106, deep, TREE_CHILDREN) == 9
        assert (
            folders.refuse_move(1, 106, deep, TREE_CHILDREN) == folders.TOO_DEEP
        )

    def test_a_children_map_holding_a_loop_returns_the_ceiling(self):
        looped = {1: [2], 2: [1]}

        assert folders.subtree_height(1, looped) <= limits.MAX_FOLDER_DEPTH + 1


class TestTags:
    def test_case_does_not_make_a_second_tag(self):
        assert tags.fold("Work") == tags.fold("work") == tags.fold("  WORK ")

    def test_the_spelling_first_typed_is_what_is_kept(self):
        assert tags.clean(["NSSF", "nssf"]) == ["NSSF"]

    def test_punctuation_clients_split_on_is_stripped_rather_than_refused(self):
        assert tags.normalise("#work") == "work"
        assert tags.normalise("work,") == "work"

    def test_whitespace_is_collapsed_so_one_tag_is_one_tag(self):
        assert tags.normalise("  my   tag ") == "my tag"

    def test_a_tag_of_only_punctuation_is_nothing(self):
        assert tags.normalise("#,#") == ""
        assert tags.clean(["#", ",", "  "]) == []

    def test_a_long_tag_is_cut_at_the_ceiling(self):
        assert len(tags.normalise("x" * 200)) == limits.MAX_TAG_LENGTH

    def test_a_submitted_list_is_truncated_rather_than_refused(self):
        """A client that sends eleven has a UI problem; the person typing
        has a note to save."""
        many = [f"tag{n}" for n in range(limits.MAX_TAGS_PER_NOTE + 5)]

        assert len(tags.clean(many)) == limits.MAX_TAGS_PER_NOTE
        assert tags.is_too_many(many) is True

    def test_order_is_kept_because_the_first_tags_are_the_ones_meant_most(self):
        assert tags.clean(["b", "a", "c"]) == ["b", "a", "c"]


class TestSearchTerms:
    def test_a_search_is_its_words(self):
        assert search.terms("bridge payroll") == ["bridge", "payroll"]

    def test_an_empty_search_asks_for_nothing(self):
        assert search.terms("") == []
        assert search.terms("   ") == []
        assert search.terms(None) == []

    def test_the_same_word_twice_is_one_term(self):
        assert search.terms("bridge Bridge BRIDGE") == ["bridge"]

    def test_terms_are_capped(self):
        assert len(search.terms(" ".join(f"w{n}" for n in range(30)))) == (
            limits.MAX_SEARCH_TERMS
        )

    def test_punctuation_is_part_of_a_term_and_not_dropped(self):
        """A search that stripped punctuation could not find
        `invoice #40/2026`."""
        assert search.terms("#40/2026") == ["#40/2026"]

    def test_a_second_word_narrows(self):
        """The whole of the matching rule, as a predicate. The ORM says the
        same thing in `Q` objects — see `api/notes_views._narrowed`."""
        title, body = "Bridge meeting", "Payroll was discussed"

        assert search.all_match("bridge", title, body) is True
        assert search.all_match("bridge payroll", title, body) is True
        assert search.all_match("bridge nairobi", title, body) is False

    def test_a_term_may_match_either_field(self):
        assert search.matches("payroll", "Bridge meeting", "Payroll") is True
        assert search.matches("payroll", "Bridge meeting") is False

    def test_matching_ignores_case_in_both_directions(self):
        assert search.matches("BRIDGE", "the bridge") is True
        assert search.matches("bridge", "The BRIDGE") is True


class TestReminders:
    now = datetime(2026, 12, 9, 11, 30)

    def test_no_reminder_is_not_a_refusal(self):
        assert reminders.refuse(None, now=self.now) is None
        assert reminders.state_of(None, None, now=self.now) == reminders.NONE

    def test_a_reminder_in_the_past_is_refused(self):
        when = self.now - timedelta(days=1)

        assert reminders.refuse(when, now=self.now) == reminders.IN_THE_PAST

    def test_a_reminder_a_moment_late_is_allowed_and_fires_at_once(self):
        """A client composes "in one minute", the request crosses a slow
        network, and the moment it names has just passed. Refusing that
        would be technically right and useless."""
        when = self.now - timedelta(seconds=30)

        assert reminders.refuse(when, now=self.now) is None
        assert reminders.is_due(when, now=self.now) is True

    def test_a_reminder_past_the_ceiling_is_refused(self):
        when = self.now + timedelta(days=limits.MAX_REMINDER_DAYS + 1)

        assert reminders.refuse(when, now=self.now) == reminders.TOO_FAR

    def test_a_reminder_at_the_ceiling_is_allowed(self):
        when = self.now + timedelta(days=limits.MAX_REMINDER_DAYS)

        assert reminders.refuse(when, now=self.now) is None

    def test_the_four_states(self):
        soon = self.now + timedelta(days=2)
        passed = self.now - timedelta(days=2)

        assert reminders.state_of(soon, None, now=self.now) == reminders.SCHEDULED
        assert reminders.state_of(passed, None, now=self.now) == reminders.DUE
        assert (
            reminders.state_of(passed, self.now, now=self.now) == reminders.SENT
        )

    def test_sent_wins_over_due_so_nothing_nags_twice(self):
        passed = self.now - timedelta(days=30)

        assert reminders.state_of(passed, passed, now=self.now) == reminders.SENT

    def test_days_until_keeps_its_sign(self):
        assert reminders.days_until(self.now + timedelta(days=3), now=self.now) == 3
        assert reminders.days_until(self.now - timedelta(days=3), now=self.now) == -3
        assert reminders.days_until(None, now=self.now) is None


class TestLimits:
    def test_a_body_at_the_ceiling_fits(self):
        assert limits.fits_body("x" * limits.MAX_BODY_CHARACTERS) is True

    def test_one_character_more_does_not(self):
        assert limits.fits_body("x" * (limits.MAX_BODY_CHARACTERS + 1)) is False

    def test_nothing_fits(self):
        assert limits.fits_body("") is True
        assert limits.fits_body(None) is True

    @pytest.mark.parametrize(
        "name",
        [
            "MAX_TITLE",
            "MAX_BODY_CHARACTERS",
            "MAX_TAGS_PER_NOTE",
            "MAX_TAG_LENGTH",
            "MAX_DOCUMENTS_PER_NOTE",
            "MAX_FOLDER_NAME",
            "MAX_FOLDER_DEPTH",
            "MAX_SEARCH_TERMS",
            "MAX_REMINDER_DAYS",
        ],
    )
    def test_every_ceiling_is_a_positive_integer(self, name):
        """A limit module whose numbers drifted into strings or None would
        refuse everything or nothing, and both read as the feature being
        broken."""
        value = getattr(limits, name)

        assert isinstance(value, int)
        assert value > 0

    def test_the_reminder_ceiling_agrees_with_the_wallets(self):
        """Two years in both places: a passport is the case that justifies a
        long window and nothing justifies longer, and two features
        disagreeing about it would be two answers to one question."""
        from wallet import expiry

        assert limits.MAX_REMINDER_DAYS == expiry.MAX_REMIND_DAYS

    def test_a_note_holds_as_many_documents_as_a_document_holds_files(self):
        from wallet import limits as wallet_limits

        assert (
            limits.MAX_DOCUMENTS_PER_NOTE
            == wallet_limits.MAX_FILES_PER_DOCUMENT
        )


class TestTheRulesImportNoFramework:
    """Decision D67's division, enforced rather than remembered.

    The same property `tests/test_wallet.py` holds for the wallet's rule
    modules: a Django import here would mean the awkward cases could no
    longer be tested as a table, and the next person would reach for a
    database to ask what three dates do.
    """

    @pytest.mark.parametrize(
        "module", [folders, limits, reminders, search, tags]
    )
    def test_no_django_anywhere_in_the_rules(self, module):
        import pathlib

        source = pathlib.Path(module.__file__).read_text(encoding="utf-8")

        assert "import django" not in source
        assert "from django" not in source
        assert "rest_framework" not in source

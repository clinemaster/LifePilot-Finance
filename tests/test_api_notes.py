"""Notepad over HTTP: folders, notes, tags, attachments and drafts.

The rules themselves are `test_notes.py`'s — they need no database. What is
here is what HTTP adds: the refusals a client meets, the figures that come
down the wire computed, the search that has to narrow on **both** engines,
and the soft delete that hides without destroying. Two accounts are
`test_isolation.py`'s.

These run on SQLite by default and on PostgreSQL when
`LIFEPILOT_TEST_DATABASE_URL` is set, which is how "on both engines" is
actually checked rather than asserted.
"""

from __future__ import annotations

from datetime import timedelta

import pytest
from django.utils import timezone

FOLDERS = "/api/v1/folders/"
NOTES = "/api/v1/notes/"
TAGS = "/api/v1/note-tags/"
DOCUMENTS = "/api/v1/documents/"


@pytest.fixture
def notepad(api):
    """An authenticated client. Notes need no store and no field key."""
    return api


def a_folder(client, name="Work", parent=None) -> int:
    body = {"name": name}
    if parent is not None:
        body["parent"] = parent
    created = client.post(FOLDERS, body, format="json")
    assert created.status_code == 201, created.json()
    return created.json()["id"]


def a_note(client, **overrides) -> int:
    body = {"title": "Bridge meeting", "body": "Payroll was discussed."}
    body.update(overrides)
    created = client.post(NOTES, body, format="json")
    assert created.status_code == 201, created.json()
    return created.json()["id"]


def titles(payload) -> list[str]:
    return [row["title"] for row in payload["results"]]


# --- folders --------------------------------------------------------------


class TestFolders:
    def test_a_folder_is_created_with_its_figures_already_worked_out(self, notepad):
        created = notepad.post(FOLDERS, {"name": "  Work  "}, format="json")

        assert created.status_code == 201
        body = created.json()
        assert body["name"] == "Work", "trimmed on the way in"
        assert body["parent"] is None
        assert body["depth"] == 1
        assert body["path"] == ["Work"]
        assert body["note_count"] == 0
        assert body["child_count"] == 0

    def test_a_nested_folder_carries_its_breadcrumb(self, notepad):
        work = a_folder(notepad)
        projects = a_folder(notepad, "Projects", parent=work)

        one = notepad.get(f"{FOLDERS}{projects}/").json()

        assert one["depth"] == 2
        assert one["path"] == ["Work", "Projects"]

    def test_a_blank_name_is_refused_in_the_readers_language(self, notepad):
        refused = notepad.post(
            FOLDERS, {"name": "   "}, format="json", HTTP_ACCEPT_LANGUAGE="sw"
        )

        assert refused.status_code == 400
        assert "jina" in refused.json()["name"][0].lower()

    def test_a_parent_that_is_not_yours_is_not_a_parent(self, notepad):
        refused = notepad.post(FOLDERS, {"name": "Work", "parent": 9999}, format="json")

        assert refused.status_code == 400
        assert "parent" in refused.json()

    def test_the_list_says_how_deep_a_tree_may_go(self, notepad):
        """A client drawing a tree needs the ceiling to grey out "new
        subfolder", and guessing it would be a second copy of the rule."""
        from notes import limits

        listed = notepad.get(FOLDERS).json()

        assert listed["max_depth"] == limits.MAX_FOLDER_DEPTH

    def test_counts_are_of_live_notes_only(self, notepad):
        work = a_folder(notepad)
        kept = a_note(notepad, folder=work, title="Kept")
        binned = a_note(notepad, folder=work, title="Binned")
        notepad.delete(f"{NOTES}{binned}/")

        one = notepad.get(f"{FOLDERS}{work}/").json()

        assert one["note_count"] == 1
        assert kept

    def test_renaming_keeps_everything_in_it(self, notepad):
        work = a_folder(notepad)
        note = a_note(notepad, folder=work)

        renamed = notepad.patch(f"{FOLDERS}{work}/", {"name": "Kazi"}, format="json")

        assert renamed.status_code == 200
        assert renamed.json()["name"] == "Kazi"
        assert notepad.get(f"{NOTES}{note}/").json()["folder_name"] == "Kazi"


class TestFolderCycles:
    def test_a_folder_cannot_be_moved_inside_itself(self, notepad):
        work = a_folder(notepad)

        refused = notepad.patch(
            f"{FOLDERS}{work}/", {"parent": work}, format="json"
        )

        assert refused.status_code == 400
        assert "inside itself" in refused.json()["parent"][0]

    def test_a_folder_cannot_be_moved_into_its_own_child(self, notepad):
        """The acceptance gate for this stage, and the one somebody does by
        dragging."""
        work = a_folder(notepad)
        projects = a_folder(notepad, "Projects", parent=work)

        refused = notepad.patch(
            f"{FOLDERS}{work}/", {"parent": projects}, format="json"
        )

        assert refused.status_code == 400
        assert "parent" in refused.json()

    def test_nor_into_a_grandchild(self, notepad):
        work = a_folder(notepad)
        projects = a_folder(notepad, "Projects", parent=work)
        bridge = a_folder(notepad, "Bridge", parent=projects)

        refused = notepad.patch(
            f"{FOLDERS}{work}/", {"parent": bridge}, format="json"
        )

        assert refused.status_code == 400

    def test_a_cycle_refused_leaves_the_tree_as_it_was(self, notepad):
        work = a_folder(notepad)
        projects = a_folder(notepad, "Projects", parent=work)

        notepad.patch(f"{FOLDERS}{work}/", {"parent": projects}, format="json")

        assert notepad.get(f"{FOLDERS}{work}/").json()["parent"] is None
        assert notepad.get(f"{FOLDERS}{projects}/").json()["parent"] == work

    def test_a_tree_past_the_ceiling_is_refused(self, notepad):
        from notes import limits

        parent = None
        for level in range(limits.MAX_FOLDER_DEPTH):
            parent = a_folder(notepad, f"Level {level}", parent=parent)

        refused = notepad.post(
            FOLDERS, {"name": "One too deep", "parent": parent}, format="json"
        )

        assert refused.status_code == 400
        assert str(limits.MAX_FOLDER_DEPTH) in refused.json()["parent"][0]

    def test_moving_a_branch_is_judged_by_the_branch(self, notepad):
        """Moving a folder moves everything under it, so a three-level
        branch cannot go under a six-level parent."""
        from notes import limits

        deep = None
        for level in range(limits.MAX_FOLDER_DEPTH - 2):
            deep = a_folder(notepad, f"Deep {level}", parent=deep)

        branch = a_folder(notepad, "Branch")
        middle = a_folder(notepad, "Middle", parent=branch)
        a_folder(notepad, "Leaf", parent=middle)

        refused = notepad.patch(
            f"{FOLDERS}{branch}/", {"parent": deep}, format="json"
        )

        assert refused.status_code == 400


class TestDeletingAFolder:
    def test_it_hides_without_destroying(self, notepad):
        work = a_folder(notepad)

        notepad.delete(f"{FOLDERS}{work}/")

        assert notepad.get(FOLDERS).json()["count"] == 0
        assert notepad.get(f"{FOLDERS}{work}/").json()["deleted_at"] is not None
        with_deleted = notepad.get(f"{FOLDERS}?include_deleted=true").json()
        assert with_deleted["count"] == 1

    def test_the_notes_in_it_move_up_rather_than_going_with_it(self, notepad):
        """A folder is a container, and tidying a container should not take
        what was in it."""
        work = a_folder(notepad)
        projects = a_folder(notepad, "Projects", parent=work)
        note = a_note(notepad, folder=projects, title="Bridge")

        notepad.delete(f"{FOLDERS}{projects}/")

        one = notepad.get(f"{NOTES}{note}/").json()
        assert one["deleted_at"] is None, "the note is untouched"
        assert one["folder"] == work, "and has moved up one level"

    def test_child_folders_move_up_too(self, notepad):
        work = a_folder(notepad)
        projects = a_folder(notepad, "Projects", parent=work)
        bridge = a_folder(notepad, "Bridge", parent=projects)

        notepad.delete(f"{FOLDERS}{projects}/")

        assert notepad.get(f"{FOLDERS}{bridge}/").json()["parent"] == work

    def test_deleting_a_top_level_folder_leaves_its_notes_unfiled(self, notepad):
        work = a_folder(notepad)
        note = a_note(notepad, folder=work)

        notepad.delete(f"{FOLDERS}{work}/")

        assert notepad.get(f"{NOTES}{note}/").json()["folder"] is None

    def test_a_folder_that_is_gone_is_a_404(self, notepad):
        assert notepad.delete(f"{FOLDERS}9999/").status_code == 404


# --- notes ----------------------------------------------------------------


class TestWritingANote:
    def test_a_note_comes_back_with_its_figures_computed(self, notepad):
        created = notepad.post(
            NOTES,
            {"title": "Bridge meeting", "body": "Payroll was discussed."},
            format="json",
        )

        assert created.status_code == 201
        body = created.json()
        assert body["excerpt"] == "Payroll was discussed."
        assert body["character_count"] == len("Payroll was discussed.")
        assert body["source"] == "written"
        assert body["reminder_state"] == "none"
        assert body["has_draft"] is False
        assert body["document_count"] == 0

    def test_a_note_may_have_no_title(self, notepad):
        """Somebody jotting a phone number down should not have to name it
        first."""
        created = notepad.post(NOTES, {"body": "0754 123 456"}, format="json")

        assert created.status_code == 201
        assert created.json()["title"] == ""

    def test_a_note_may_have_no_body(self, notepad):
        created = notepad.post(NOTES, {"title": "Call Juma"}, format="json")

        assert created.status_code == 201

    def test_a_note_with_nothing_in_it_is_refused(self, notepad):
        refused = notepad.post(NOTES, {"title": "  ", "body": " "}, format="json")

        assert refused.status_code == 400
        assert "title or something written" in refused.json()["body"][0]

    def test_the_same_refusal_in_kiswahili(self, notepad):
        refused = notepad.post(
            NOTES, {}, format="json", HTTP_ACCEPT_LANGUAGE="sw"
        )

        assert refused.status_code == 400
        assert "Dokezo" in refused.json()["body"][0]

    def test_a_body_past_the_ceiling_is_refused(self, notepad):
        from notes import limits

        refused = notepad.post(
            NOTES,
            {"title": "Long", "body": "x" * (limits.MAX_BODY_CHARACTERS + 1)},
            format="json",
        )

        assert refused.status_code == 400
        assert str(limits.MAX_BODY_CHARACTERS) in refused.json()["body"][0]

    def test_a_long_body_is_excerpted_at_a_word(self, notepad):
        from api import notes_views

        words = "bajeti " * 200
        created = notepad.post(
            NOTES, {"title": "Long", "body": words}, format="json"
        ).json()

        assert len(created["excerpt"]) <= notes_views.EXCERPT_CHARACTERS
        assert not created["excerpt"].endswith("baje"), "cut at a word"
        assert created["character_count"] == len(words)

    def test_a_folder_that_is_not_yours_is_refused(self, notepad):
        refused = notepad.post(
            NOTES, {"title": "Note", "folder": 9999}, format="json"
        )

        assert refused.status_code == 400
        assert "folder" in refused.json()

    def test_editing_changes_only_what_was_sent(self, notepad):
        note = a_note(notepad)

        changed = notepad.patch(
            f"{NOTES}{note}/", {"title": "Renamed"}, format="json"
        ).json()

        assert changed["title"] == "Renamed"
        assert changed["body"] == "Payroll was discussed.", "untouched"

    def test_a_note_cannot_be_emptied_by_editing(self, notepad):
        note = a_note(notepad, title="Only a title", body="")

        refused = notepad.patch(f"{NOTES}{note}/", {"title": ""}, format="json")

        assert refused.status_code == 400

    def test_a_note_that_is_gone_is_a_404(self, notepad):
        assert notepad.get(f"{NOTES}9999/").status_code == 404
        assert notepad.patch(f"{NOTES}9999/", {}, format="json").status_code == 404


class TestRefusalsAreWordedInBothLanguages:
    """Not only this feature's own refusals — DRF's too.

    A view that returns `form.errors` skips the exception handler, and the
    handler is what turns DRF's `required` and `blank` into this project's
    catalogue. The result is a client that asked in Kiswahili being told
    *"This field may not be blank."* in English, which is the one thing the
    localization tests exist to prevent. `api/notes_views._read` is where
    that is avoided, and these are what hold it.
    """

    def test_a_missing_field_is_refused_in_kiswahili(self, notepad):
        refused = notepad.post(
            f"{NOTES}1/documents/", {}, format="json", HTTP_ACCEPT_LANGUAGE="sw"
        )

        assert refused.status_code in {400, 404}
        if refused.status_code == 400:
            assert "inahitajika" in refused.json()["document_id"][0]

    def test_a_field_that_is_not_a_number_is_refused_in_kiswahili(self, notepad):
        refused = notepad.post(
            NOTES,
            {"title": "x", "body": "y", "folder": "not-a-number"},
            format="json",
            HTTP_ACCEPT_LANGUAGE="sw",
        )

        assert refused.status_code == 400
        # The engine's own words for it, from `field.invalid_integer`.
        assert "namba kamili" in refused.json()["folder"][0].lower()

    def test_a_title_past_its_length_says_the_number_in_kiswahili(self, notepad):
        """The refusal only a form can word: the `ErrorDetail` does not know
        the limit and the field does."""
        from notes import limits

        refused = notepad.post(
            NOTES,
            {"title": "x" * (limits.MAX_TITLE + 1), "body": "y"},
            format="json",
            HTTP_ACCEPT_LANGUAGE="sw",
        )

        assert refused.status_code == 400
        message = refused.json()["title"][0]
        assert str(limits.MAX_TITLE) in message
        assert "herufi" in message.lower(), message

    def test_a_blank_folder_name_gets_this_features_own_words(self, notepad):
        """Not DRF's "may not be blank", which names nothing."""
        refused = notepad.post(FOLDERS, {"name": "   "}, format="json")

        assert refused.status_code == 400
        assert refused.json()["name"][0] == "A folder needs a name."


class TestABodyIsStoredExactlyAsTyped:
    def test_trailing_spaces_survive(self, notepad):
        """Two trailing spaces are a line break in Markdown, and a draft
        that loses the space somebody has just typed fights the person
        typing it."""
        typed = "Line one  " + chr(10) + "Line two"
        note = a_note(notepad, body=typed)

        assert notepad.get(f"{NOTES}{note}/").json()["body"] == typed

    def test_a_drafts_whitespace_survives_too(self, notepad):
        note = a_note(notepad)

        notepad.put(
            f"{NOTES}{note}/draft/", {"body": "Half a thought "}, format="json"
        )

        draft = notepad.get(f"{NOTES}{note}/").json()["draft"]
        assert draft["body"] == "Half a thought "

    def test_a_body_of_only_whitespace_is_still_an_empty_note(self, notepad):
        refused = notepad.post(
            NOTES, {"body": "  " + chr(10) + "  "}, format="json"
        )

        assert refused.status_code == 400

    def test_a_title_is_trimmed_because_a_leading_space_is_a_mistake(self, notepad):
        created = notepad.post(
            NOTES, {"title": "  Bridge  ", "body": "x"}, format="json"
        ).json()

        assert created["title"] == "Bridge"


class TestListingNotes:
    def test_a_list_carries_an_excerpt_and_not_a_body(self, notepad):
        """Fifty notes with full bodies is a payload measured in hundreds of
        kilobytes, most of it never shown."""
        a_note(notepad)

        row = notepad.get(NOTES).json()["results"][0]

        assert "excerpt" in row
        assert "body" not in row
        assert "draft" not in row

    def test_the_detail_endpoint_carries_the_body(self, notepad):
        note = a_note(notepad)

        one = notepad.get(f"{NOTES}{note}/").json()

        assert one["body"] == "Payroll was discussed."
        assert one["draft"] is None
        assert one["documents"] == []

    def test_the_default_order_is_what_was_touched_last(self, notepad):
        first = a_note(notepad, title="First")
        a_note(notepad, title="Second")
        notepad.patch(f"{NOTES}{first}/", {"title": "First, edited"}, format="json")

        assert titles(notepad.get(NOTES).json())[0] == "First, edited"

    def test_an_unknown_ordering_is_refused_rather_than_ignored(self, notepad):
        refused = notepad.get(f"{NOTES}?ordering=whatever")

        assert refused.status_code == 400
        assert "ordering" in refused.json()

    def test_by_folder(self, notepad):
        work = a_folder(notepad)
        a_note(notepad, folder=work, title="Filed")
        a_note(notepad, title="Unfiled")

        assert titles(notepad.get(f"{NOTES}?folder={work}").json()) == ["Filed"]

    def test_what_has_not_been_filed_is_a_filter_of_its_own(self, notepad):
        work = a_folder(notepad)
        a_note(notepad, folder=work, title="Filed")
        a_note(notepad, title="Unfiled")

        assert titles(notepad.get(f"{NOTES}?folder=none").json()) == ["Unfiled"]

    def test_a_folder_filter_that_is_not_yours_is_refused(self, notepad):
        refused = notepad.get(f"{NOTES}?folder=9999")

        assert refused.status_code == 400

    def test_notes_with_a_reminder(self, notepad):
        soon = (timezone.now() + timedelta(days=2)).isoformat()
        a_note(notepad, title="Remembered", remind_at=soon)
        a_note(notepad, title="Forgotten")

        listed = notepad.get(f"{NOTES}?has_reminder=true").json()

        assert titles(listed) == ["Remembered"]

    def test_paging_reports_what_is_left(self, notepad):
        for n in range(3):
            a_note(notepad, title=f"Note {n}")

        page = notepad.get(f"{NOTES}?limit=2").json()

        assert page["count"] == 2
        assert page["total_count"] == 3
        assert page["next_offset"] == 2

    def test_the_last_page_says_so(self, notepad):
        a_note(notepad)

        assert notepad.get(f"{NOTES}?limit=50").json()["next_offset"] is None


class TestSearch:
    """The acceptance gate: a second search word **narrows**, on both
    engines. These run against whichever one the suite was pointed at."""

    @pytest.fixture
    def written(self, notepad):
        a_note(notepad, title="Bridge meeting", body="Payroll was discussed.")
        a_note(notepad, title="Payroll review", body="Nothing about the bridge.")
        a_note(notepad, title="Shopping", body="Rice, beans, oil.")
        return notepad

    def test_one_word_finds_everything_holding_it(self, written):
        found = written.get(f"{NOTES}?search=payroll").json()

        assert sorted(titles(found)) == ["Bridge meeting", "Payroll review"]

    def test_a_second_word_narrows(self, written):
        found = written.get(f"{NOTES}?search=payroll bridge").json()

        assert found["total_count"] == 2, "both hold both words"

        narrower = written.get(f"{NOTES}?search=payroll rice").json()
        assert narrower["total_count"] == 0, "nothing holds both"

    def test_a_term_may_match_the_title_or_the_body(self, written):
        assert written.get(f"{NOTES}?search=shopping").json()["total_count"] == 1
        assert written.get(f"{NOTES}?search=beans").json()["total_count"] == 1

    def test_case_does_not_matter(self, written):
        assert written.get(f"{NOTES}?search=PAYROLL").json()["total_count"] == 2
        assert written.get(f"{NOTES}?search=payroll").json()["total_count"] == 2

    def test_a_wildcard_is_a_character_and_not_a_pattern(self, written):
        """Django escapes `LIKE` wildcards, so a search for `%` finds a
        literal percent — and `%` does not match everything."""
        a_note(written, title="Interest at 5%", body="Per year.")

        assert written.get(f"{NOTES}?search=%").json()["total_count"] == 1

    def test_an_underscore_is_a_character_too(self, written):
        a_note(written, title="file_name", body="An awkward one.")

        assert written.get(f"{NOTES}?search=file_name").json()["total_count"] == 1
        assert written.get(f"{NOTES}?search=file_").json()["total_count"] == 1
        assert written.get(f"{NOTES}?search=filex").json()["total_count"] == 0

    def test_an_empty_search_is_not_a_filter(self, written):
        assert written.get(f"{NOTES}?search=").json()["total_count"] == 3
        assert written.get(f"{NOTES}?search=   ").json()["total_count"] == 3

    def test_search_does_not_reach_a_deleted_note(self, written):
        note = a_note(written, title="Secret bridge plan", body="Hidden.")
        written.delete(f"{NOTES}{note}/")

        found = written.get(f"{NOTES}?search=hidden").json()

        assert found["total_count"] == 0

    def test_a_search_in_kiswahili_finds_kiswahili(self, notepad):
        a_note(notepad, title="Mkutano wa bajeti", body="Tulikubaliana kuhusu bajeti.")

        assert notepad.get(f"{NOTES}?search=bajeti").json()["total_count"] == 1
        assert notepad.get(f"{NOTES}?search=mkutano bajeti").json()["total_count"] == 1
        assert notepad.get(f"{NOTES}?search=mkutano chakula").json()["total_count"] == 0


class TestDeletingANote:
    def test_it_hides_without_destroying(self, notepad):
        note = a_note(notepad)

        assert notepad.delete(f"{NOTES}{note}/").status_code == 204
        assert notepad.get(NOTES).json()["total_count"] == 0

        one = notepad.get(f"{NOTES}{note}/").json()
        assert one["deleted_at"] is not None
        assert one["body"] == "Payroll was discussed.", "still there"

    def test_the_bin_can_be_listed(self, notepad):
        note = a_note(notepad)
        notepad.delete(f"{NOTES}{note}/")

        assert notepad.get(f"{NOTES}?include_deleted=true").json()["total_count"] == 1

    def test_a_restore_brings_it_back(self, notepad):
        note = a_note(notepad)
        notepad.delete(f"{NOTES}{note}/")

        restored = notepad.post(f"{NOTES}{note}/restore/")

        assert restored.status_code == 200
        assert restored.json()["deleted_at"] is None
        assert notepad.get(NOTES).json()["total_count"] == 1

    def test_restoring_something_that_was_never_deleted_is_not_an_error(
        self, notepad
    ):
        """A client retrying after a dropped connection should not meet a
        refusal for having succeeded."""
        note = a_note(notepad)

        assert notepad.post(f"{NOTES}{note}/restore/").status_code == 200

    def test_a_deleted_note_cannot_be_edited(self, notepad):
        note = a_note(notepad)
        notepad.delete(f"{NOTES}{note}/")

        refused = notepad.patch(f"{NOTES}{note}/", {"title": "No"}, format="json")

        assert refused.status_code == 404


class TestDrafts:
    def test_a_draft_is_kept_apart_from_the_body(self, notepad):
        note = a_note(notepad)

        saved = notepad.put(
            f"{NOTES}{note}/draft/",
            {"title": "Bridge meeting", "body": "Half a sentence"},
            format="json",
        )

        assert saved.status_code == 200
        one = notepad.get(f"{NOTES}{note}/").json()
        assert one["body"] == "Payroll was discussed.", "the saved note is untouched"
        assert one["draft"]["body"] == "Half a sentence"
        assert one["has_draft"] is True

    def test_a_list_says_a_draft_exists_without_carrying_it(self, notepad):
        note = a_note(notepad)
        notepad.put(f"{NOTES}{note}/draft/", {"body": "typing"}, format="json")

        row = notepad.get(NOTES).json()["results"][0]

        assert row["has_draft"] is True
        assert "draft" not in row

    def test_autosaving_does_not_reshuffle_the_list(self, notepad):
        """A list ordered by what was touched last must not move while
        somebody types."""
        first = a_note(notepad, title="First")
        a_note(notepad, title="Second")
        before = titles(notepad.get(NOTES).json())

        notepad.put(f"{NOTES}{first}/draft/", {"body": "typing"}, format="json")

        assert titles(notepad.get(NOTES).json()) == before

    def test_saving_the_note_clears_the_draft(self, notepad):
        note = a_note(notepad)
        notepad.put(f"{NOTES}{note}/draft/", {"body": "typing"}, format="json")

        notepad.patch(f"{NOTES}{note}/", {"body": "Finished."}, format="json")

        one = notepad.get(f"{NOTES}{note}/").json()
        assert one["has_draft"] is False
        assert one["draft"] is None

    def test_a_draft_can_be_thrown_away(self, notepad):
        note = a_note(notepad)
        notepad.put(f"{NOTES}{note}/draft/", {"body": "typing"}, format="json")

        assert notepad.delete(f"{NOTES}{note}/draft/").status_code == 204
        assert notepad.get(f"{NOTES}{note}/").json()["has_draft"] is False

    def test_discarding_twice_is_not_an_error(self, notepad):
        note = a_note(notepad)

        assert notepad.delete(f"{NOTES}{note}/draft/").status_code == 204
        assert notepad.delete(f"{NOTES}{note}/draft/").status_code == 204

    def test_an_emptied_draft_is_still_a_draft(self, notepad):
        """Somebody who selected everything and deleted it has made a change
        worth recovering."""
        note = a_note(notepad)

        notepad.put(f"{NOTES}{note}/draft/", {"body": ""}, format="json")

        assert notepad.get(f"{NOTES}{note}/").json()["has_draft"] is True

    def test_a_draft_past_the_ceiling_is_refused(self, notepad):
        from notes import limits

        note = a_note(notepad)

        refused = notepad.put(
            f"{NOTES}{note}/draft/",
            {"body": "x" * (limits.MAX_BODY_CHARACTERS + 1)},
            format="json",
        )

        assert refused.status_code == 400

    def test_a_draft_for_a_note_that_is_gone_is_a_404(self, notepad):
        assert (
            notepad.put(f"{NOTES}9999/draft/", {"body": "x"}, format="json").status_code
            == 404
        )

    def test_no_draft_save_reaches_the_activity_trail(self, notepad):
        """Recording a keystroke batch would bury every entry that means
        something under entries that mean "still typing"."""
        note = a_note(notepad)

        for _ in range(5):
            notepad.put(f"{NOTES}{note}/draft/", {"body": "typing"}, format="json")

        history = notepad.get(f"{NOTES}{note}/activity/").json()

        assert [row["event"] for row in history["results"]] == ["note_created"]


class TestTags:
    def test_tags_arrive_with_a_note(self, notepad):
        created = notepad.post(
            NOTES,
            {"title": "Bridge", "body": "x", "tags": ["Work", "bridge"]},
            format="json",
        ).json()

        assert created["tags"] == ["Work", "bridge"]

    def test_case_does_not_make_a_second_tag(self, notepad):
        a_note(notepad, title="One", tags=["Work"])
        a_note(notepad, title="Two", tags=["work"])

        listed = notepad.get(TAGS).json()

        assert [row["name"] for row in listed["results"]] == ["Work"]
        assert listed["results"][0]["note_count"] == 2

    def test_the_spelling_first_used_is_the_one_kept(self, notepad):
        a_note(notepad, title="One", tags=["NSSF"])
        second = notepad.post(
            NOTES, {"title": "Two", "body": "x", "tags": ["nssf"]}, format="json"
        ).json()

        assert second["tags"] == ["NSSF"]

    def test_filtering_by_tag_ignores_case(self, notepad):
        a_note(notepad, title="Tagged", tags=["Work"])
        a_note(notepad, title="Untagged")

        assert titles(notepad.get(f"{NOTES}?tag=work").json()) == ["Tagged"]
        assert titles(notepad.get(f"{NOTES}?tag=WORK").json()) == ["Tagged"]

    def test_an_unknown_tag_is_an_empty_list_rather_than_a_refusal(self, notepad):
        a_note(notepad)

        found = notepad.get(f"{NOTES}?tag=nothing-like-this")

        assert found.status_code == 200
        assert found.json()["total_count"] == 0

    def test_a_note_tagged_twice_is_still_one_note(self, notepad):
        a_note(notepad, title="One", tags=["work", "bridge"])

        found = notepad.get(f"{NOTES}?search=one").json()

        assert found["total_count"] == 1

    def test_tags_are_replaced_and_not_added_to(self, notepad):
        note = a_note(notepad, tags=["work", "bridge"])

        changed = notepad.patch(
            f"{NOTES}{note}/", {"tags": ["payroll"]}, format="json"
        ).json()

        assert changed["tags"] == ["payroll"]

    def test_tags_can_be_cleared(self, notepad):
        note = a_note(notepad, tags=["work"])

        changed = notepad.patch(f"{NOTES}{note}/", {"tags": []}, format="json").json()

        assert changed["tags"] == []

    def test_too_many_tags_are_truncated_rather_than_refusing_the_save(self, notepad):
        from notes import limits

        created = notepad.post(
            NOTES,
            {
                "title": "Many",
                "body": "x",
                "tags": [f"tag{n}" for n in range(limits.MAX_TAGS_PER_NOTE + 5)],
            },
            format="json",
        )

        assert created.status_code == 201
        assert len(created.json()["tags"]) == limits.MAX_TAGS_PER_NOTE

    def test_an_account_at_its_tag_ceiling_is_refused_a_new_one(self, notepad):
        """A ceiling nothing enforces is a comment. Only *new* tags count:
        reusing what is already there is always allowed."""
        from django.contrib.auth import get_user_model

        from notes import limits
        from notes import tags as tag_rules
        from notes.models import Tag

        # Filled directly: two hundred notes over HTTP to prove a limit
        # would be a slow test that checks the same thing. The account
        # exists because the fixture signed in.
        notepad.get(NOTES)
        owner = get_user_model().objects.get()
        for n in range(limits.MAX_TAGS_PER_ACCOUNT):
            Tag.objects.create_for(
                owner, name=f"tag{n}", folded=tag_rules.fold(f"tag{n}")
            )

        refused = notepad.post(
            NOTES,
            {"title": "One more", "body": "x", "tags": ["brand new"]},
            format="json",
        )

        assert refused.status_code == 400
        assert str(limits.MAX_TAGS_PER_ACCOUNT) in refused.json()["tags"][0]

        # And reusing an existing one still works.
        allowed = notepad.post(
            NOTES, {"title": "Reused", "body": "x", "tags": ["tag1"]}, format="json"
        )
        assert allowed.status_code == 201

    def test_a_tag_count_is_of_live_notes(self, notepad):
        note = a_note(notepad, tags=["work"])
        notepad.delete(f"{NOTES}{note}/")

        listed = notepad.get(TAGS).json()

        assert listed["results"][0]["note_count"] == 0


class TestWhereANoteCameFrom:
    """`source` is the server's to set, and Stage 10 is what sets it.

    A note written from approved meeting minutes says so, and a reader is
    entitled to know that what they are looking at was generated from a
    recording rather than typed. Which means a client must not be able to
    claim it.
    """

    def test_a_client_cannot_claim_a_note_came_from_a_meeting(self, notepad):
        created = notepad.post(
            NOTES,
            {"title": "Not really minutes", "body": "x", "source": "minutes"},
            format="json",
        )

        assert created.status_code == 201
        assert created.json()["source"] == "written"

    def test_nor_by_editing_one(self, notepad):
        note = a_note(notepad)

        changed = notepad.patch(
            f"{NOTES}{note}/", {"source": "minutes"}, format="json"
        )

        assert changed.status_code == 200
        assert changed.json()["source"] == "written"

    def test_the_filter_knows_both_values(self, notepad):
        a_note(notepad, title="Typed")

        assert titles(notepad.get(f"{NOTES}?source=written").json()) == ["Typed"]
        assert notepad.get(f"{NOTES}?source=minutes").json()["total_count"] == 0

    def test_a_source_that_is_neither_is_refused(self, notepad):
        refused = notepad.get(f"{NOTES}?source=invented")

        assert refused.status_code == 400
        assert "source" in refused.json()


class TestOrderingByReminder:
    """`nulls_last` is the one piece of ordering here that differs between
    the two engines if it is left to the dialect, which is why the ordering
    says what it wants."""

    def test_soonest_first_with_the_unremembered_last(self, notepad):
        later = (timezone.now() + timedelta(days=10)).isoformat()
        sooner = (timezone.now() + timedelta(days=2)).isoformat()
        a_note(notepad, title="No reminder")
        a_note(notepad, title="Later", remind_at=later)
        a_note(notepad, title="Sooner", remind_at=sooner)

        listed = notepad.get(f"{NOTES}?ordering=remind_at").json()

        assert titles(listed) == ["Sooner", "Later", "No reminder"]


class TestAttachments:
    @pytest.fixture
    def with_a_document(self, api):
        """A client holding one wallet document, for attaching."""
        created = api.post(
            DOCUMENTS,
            {"kind": "driving_licence", "title": "Driving licence", "expires_on": "2027-01-01"},
            format="json",
        )
        assert created.status_code == 201, created.json()
        return api, created.json()["id"]

    def test_a_wallet_document_can_be_attached(self, with_a_document):
        client, document = with_a_document
        note = a_note(client)

        attached = client.post(
            f"{NOTES}{note}/documents/", {"document_id": document}, format="json"
        )

        assert attached.status_code == 201
        body = attached.json()
        assert body["id"] == document
        assert body["kind"] == "driving_licence"
        assert body["kind_label"] == "Driving licence"
        assert body["expiry_state"] in {"valid", "expiring_soon", "expired"}

    def test_an_attachment_carries_no_document_number(self, with_a_document):
        """Not even the mask. A note showing an attachment needs a name and
        a kind, and sending the rest would put a number in a payload that
        did not ask for one."""
        client, document = with_a_document
        client.patch(
            f"{DOCUMENTS}{document}/",
            {"document_number": "4001123456"},
            format="json",
        )
        note = a_note(client)

        attached = client.post(
            f"{NOTES}{note}/documents/", {"document_id": document}, format="json"
        ).json()

        assert "document_number" not in attached
        assert "4001" not in str(attached)
        assert "1234" not in str(attached)

    def test_the_note_reports_how_many_it_holds(self, with_a_document):
        client, document = with_a_document
        note = a_note(client)
        client.post(
            f"{NOTES}{note}/documents/", {"document_id": document}, format="json"
        )

        assert client.get(f"{NOTES}{note}/").json()["document_count"] == 1
        assert client.get(NOTES).json()["results"][0]["document_count"] == 1

    def test_attaching_twice_is_the_same_state(self, with_a_document):
        client, document = with_a_document
        note = a_note(client)
        body = {"document_id": document}

        first = client.post(f"{NOTES}{note}/documents/", body, format="json")
        second = client.post(f"{NOTES}{note}/documents/", body, format="json")

        assert first.status_code == 201
        assert second.status_code == 200
        assert client.get(f"{NOTES}{note}/").json()["document_count"] == 1

    def test_a_document_that_is_not_yours_cannot_be_attached(self, notepad):
        note = a_note(notepad)

        refused = notepad.post(
            f"{NOTES}{note}/documents/", {"document_id": 9999}, format="json"
        )

        assert refused.status_code == 400
        assert "document_id" in refused.json()

    def test_detaching_leaves_the_document_alone(self, with_a_document):
        """A note is a place a document is mentioned, not a place it
        lives."""
        client, document = with_a_document
        note = a_note(client)
        client.post(
            f"{NOTES}{note}/documents/", {"document_id": document}, format="json"
        )

        removed = client.delete(f"{NOTES}{note}/documents/{document}/")

        assert removed.status_code == 204
        assert client.get(f"{DOCUMENTS}{document}/").status_code == 200
        assert client.get(f"{NOTES}{note}/").json()["document_count"] == 0

    def test_detaching_twice_is_not_an_error(self, with_a_document):
        client, document = with_a_document
        note = a_note(client)

        assert client.delete(f"{NOTES}{note}/documents/{document}/").status_code == 204
        assert client.delete(f"{NOTES}{note}/documents/{document}/").status_code == 204

    def test_a_deleted_document_drops_out_of_the_list(self, with_a_document):
        client, document = with_a_document
        note = a_note(client)
        client.post(
            f"{NOTES}{note}/documents/", {"document_id": document}, format="json"
        )

        client.delete(f"{DOCUMENTS}{document}/")

        assert client.get(f"{NOTES}{note}/documents/").json()["results"] == []
        # And the count agrees with the list, which is the half that is easy
        # to get wrong: a paperclip drawn for an attachment nobody can open.
        assert client.get(f"{NOTES}{note}/").json()["document_count"] == 0
        assert client.get(NOTES).json()["results"][0]["document_count"] == 0

    def test_too_many_attachments_are_refused(self, api):
        from notes import limits

        note = a_note(api)
        for n in range(limits.MAX_DOCUMENTS_PER_NOTE):
            created = api.post(
                DOCUMENTS, {"kind": "other", "title": f"Doc {n}"}, format="json"
            ).json()
            attached = api.post(
                f"{NOTES}{note}/documents/",
                {"document_id": created["id"]},
                format="json",
            )
            assert attached.status_code == 201, attached.json()

        one_more = api.post(
            DOCUMENTS, {"kind": "other", "title": "One too many"}, format="json"
        ).json()
        refused = api.post(
            f"{NOTES}{note}/documents/", {"document_id": one_more["id"]}, format="json"
        )

        assert refused.status_code == 400
        assert str(limits.MAX_DOCUMENTS_PER_NOTE) in refused.json()["document_id"][0]


class TestReminders:
    def test_a_reminder_comes_back_with_its_state(self, notepad):
        soon = timezone.now() + timedelta(days=3)

        created = notepad.post(
            NOTES,
            {"title": "Renew", "body": "x", "remind_at": soon.isoformat()},
            format="json",
        ).json()

        assert created["reminder_state"] == "scheduled"
        assert created["days_until_reminder"] == 2, "whole days, not rounded up"

    def test_a_reminder_in_the_past_is_refused(self, notepad):
        passed = (timezone.now() - timedelta(days=1)).isoformat()

        refused = notepad.post(
            NOTES, {"title": "Late", "body": "x", "remind_at": passed}, format="json"
        )

        assert refused.status_code == 400
        assert "remind_at" in refused.json()

    def test_a_reminder_past_the_ceiling_is_refused(self, notepad):
        from notes import limits

        far = (
            timezone.now() + timedelta(days=limits.MAX_REMINDER_DAYS + 2)
        ).isoformat()

        refused = notepad.post(
            NOTES, {"title": "Far", "body": "x", "remind_at": far}, format="json"
        )

        assert refused.status_code == 400
        assert str(limits.MAX_REMINDER_DAYS) in refused.json()["remind_at"][0]

    def test_a_reminder_can_be_cleared(self, notepad):
        soon = (timezone.now() + timedelta(days=3)).isoformat()
        note = a_note(notepad, remind_at=soon)

        changed = notepad.patch(
            f"{NOTES}{note}/", {"remind_at": None}, format="json"
        ).json()

        assert changed["remind_at"] is None
        assert changed["reminder_state"] == "none"


class TestActivity:
    def test_a_notes_history_starts_with_its_creation(self, notepad):
        note = a_note(notepad)

        history = notepad.get(f"{NOTES}{note}/activity/").json()

        assert [row["event"] for row in history["results"]] == ["note_created"]
        assert history["results"][0]["label"] == "Note created"

    def test_editing_deleting_and_restoring_are_all_recorded(self, notepad):
        note = a_note(notepad)
        notepad.patch(f"{NOTES}{note}/", {"title": "Changed"}, format="json")
        notepad.delete(f"{NOTES}{note}/")
        notepad.post(f"{NOTES}{note}/restore/")

        events = [
            row["event"]
            for row in notepad.get(f"{NOTES}{note}/activity/").json()["results"]
        ]

        assert events == [
            "note_restored",
            "note_deleted",
            "note_updated",
            "note_created",
        ]

    def test_attaching_a_document_is_recorded_against_the_note(self, api):
        document = api.post(
            DOCUMENTS, {"kind": "other", "title": "Doc"}, format="json"
        ).json()["id"]
        note = a_note(api)

        api.post(
            f"{NOTES}{note}/documents/", {"document_id": document}, format="json"
        )

        events = [
            row["event"]
            for row in api.get(f"{NOTES}{note}/activity/").json()["results"]
        ]
        assert events[0] == "note_document_attached"

    def test_a_history_holds_nothing_that_was_written_in_the_note(self, notepad):
        """There is deliberately no free-text column to leak — see
        `audit/models.py` for why that absence is the design."""
        note = a_note(
            notepad, title="My bank details", body="Account 0123456789"
        )
        notepad.patch(f"{NOTES}{note}/", {"body": "Account 0123456789"}, format="json")

        history = str(notepad.get(f"{NOTES}{note}/activity/").json())

        assert "0123456789" not in history
        assert "bank details" not in history

    def test_one_notes_history_is_not_anothers(self, notepad):
        first = a_note(notepad, title="First")
        second = a_note(notepad, title="Second")
        notepad.patch(f"{NOTES}{first}/", {"title": "Changed"}, format="json")

        history = notepad.get(f"{NOTES}{second}/activity/").json()

        assert [row["event"] for row in history["results"]] == ["note_created"]

    def test_a_folders_events_are_recorded_too(self, notepad):
        work = a_folder(notepad)
        notepad.patch(f"{FOLDERS}{work}/", {"name": "Kazi"}, format="json")
        notepad.delete(f"{FOLDERS}{work}/")

        history = notepad.get("/api/v1/account/activity/").json()
        events = [row["event"] for row in history["results"]]

        assert "folder_created" in events
        assert "folder_updated" in events
        assert "folder_deleted" in events


# --- the Flutter half, kept in step ---------------------------------------
#
# The same arrangement `test_api_documents.py` has, and for the same reason
# it earned there: `mock_notes_repository.dart` *plays this server* when the
# app is built without a backend, so every notepad screen is designed and
# reviewed against its figures. The wallet's mock had drifted in three
# places within an hour of being written, and nothing would have noticed.

from pathlib import Path  # noqa: E402  (grouped with the Dart-reading tests)
import re  # noqa: E402

DART_NOTES_MOCK = (
    Path(__file__).resolve().parent.parent
    / "mobile/lib/features/notes/data/mock_notes_repository.dart"
)
DART_REMINDER_STATE = (
    Path(__file__).resolve().parent.parent
    / "mobile/lib/features/notes/domain/reminder_state.dart"
)


def _dart_const(source: str, name: str) -> int:
    match = re.search(rf"static const int {name} = ([0-9 */+]+);", source)
    assert match, f"{name} is no longer declared in the Dart"
    return int(eval(match.group(1), {"__builtins__": {}}))  # noqa: S307


class TestTheAppAgreesWithTheServer:
    def test_every_ceiling_is_the_same_number(self):
        from notes import limits

        source = DART_NOTES_MOCK.read_text(encoding="utf-8")

        assert _dart_const(source, "maxTitle") == limits.MAX_TITLE
        assert (
            _dart_const(source, "maxBodyCharacters")
            == limits.MAX_BODY_CHARACTERS
        )
        assert _dart_const(source, "maxTagsPerNote") == limits.MAX_TAGS_PER_NOTE
        assert _dart_const(source, "maxTagLength") == limits.MAX_TAG_LENGTH
        assert (
            _dart_const(source, "maxDocumentsPerNote")
            == limits.MAX_DOCUMENTS_PER_NOTE
        )
        assert _dart_const(source, "maxFolderName") == limits.MAX_FOLDER_NAME
        assert (
            _dart_const(source, "folderDepthLimit") == limits.MAX_FOLDER_DEPTH
        )
        assert _dart_const(source, "maxSearchTerms") == limits.MAX_SEARCH_TERMS
        assert (
            _dart_const(source, "maxReminderDays") == limits.MAX_REMINDER_DAYS
        )

    def test_the_excerpt_and_the_page_are_the_same_size(self):
        """Both are `api/notes_views`' numbers rather than `limits`', because
        both are about a payload rather than about what a note may be."""
        from api import notes_views

        source = DART_NOTES_MOCK.read_text(encoding="utf-8")

        assert (
            _dart_const(source, "excerptCharacters")
            == notes_views.EXCERPT_CHARACTERS
        )
        assert _dart_const(source, "pageSize") == notes_views.DEFAULT_LIMIT

    def test_the_apps_reminder_states_are_the_servers(self):
        from notes import reminders

        source = DART_REMINDER_STATE.read_text(encoding="utf-8")

        parsed = set(re.findall(r"'([a-z]+)' => ReminderState\.", source))
        # `none` is the fallback rather than a parsed word, which is why it
        # is the one state the Dart does not spell in its switch.
        assert parsed | {reminders.NONE} == set(reminders.STATES)

    def test_the_app_knows_both_sources_a_note_can_have(self):
        from notes.models import Source

        source = (
            Path(__file__).resolve().parent.parent
            / "mobile/lib/features/notes/domain/note.dart"
        ).read_text(encoding="utf-8")

        # A closed set of two, and the second is the one Stage 10 writes.
        assert "NoteSource.minutes" in source
        assert set(Source.values) == {"written", "minutes"}

    def test_the_app_sends_no_source_at_all(self):
        """`source` is the server's to set. The app parses it and never
        sends it, which is the half of that rule living in Dart."""
        repository = (
            Path(__file__).resolve().parent.parent
            / "mobile/lib/features/notes/data/api_notes_repository.dart"
        ).read_text(encoding="utf-8")

        body = repository[repository.index("_editBody") :]
        body = body[: body.index("_folderBody")]

        assert "'source'" not in body


class TestTheNotesMockRecordsWhatTheServerRecords:
    """The notepad's mock may only write events the server can write.

    Phase 2 Stage 36, and the same gate `tests/test_api_documents.py`
    grew in Stage 31 — written at the same time as the mock it guards,
    this time, because that stage found the wallet's mock inventing
    `number_revealed` for an event the server calls `document_revealed`
    and a `file_stored` entry for something nothing audits.

    A note's history is shown in the app from this stage (risk R79), so
    the mock's rows are what a reviewer reads.
    """

    MOCK = (
        Path(__file__).resolve().parent.parent
        / "mobile/lib/features/notes/data/mock_notes_repository.dart"
    )

    def recorded(self) -> set[str]:
        source = self.MOCK.read_text(encoding="utf-8")
        return set(re.findall(r"_record\(held, '([a-z_]+)'\)", source))

    def test_every_event_the_mock_writes_is_one_the_server_has(self):
        from audit.models import Event

        written = self.recorded()
        assert written, "the mock no longer records anything"

        unknown = sorted(written - set(Event.values))
        assert unknown == [], (
            "the notepad's mock writes an audit event the server does not "
            f"have, so its history is one no account can hold — {unknown}"
        )

    def test_and_writes_one_for_everything_the_server_audits(self):
        """The other direction, which the wallet's gate does not ask.

        `notes_views.py` audits six things about a note. A mock that
        recorded four of them would show a history with holes in it — and
        a reviewer would read the gaps as *nothing happened*.
        """
        source = (
            Path(__file__).resolve().parent.parent
            / "backend/api/notes_views.py"
        ).read_text(encoding="utf-8")

        served = set(re.findall(r"_audit\(\s*Event\.([A-Z_]+)", source))
        from audit.models import Event

        values = {getattr(Event, name).value for name in served}
        # Folders are their own screen and have no history section yet.
        about_a_note = {one for one in values if one.startswith("note_")}

        missing = sorted(about_a_note - self.recorded())
        assert missing == [], (
            "the server records this about a note and the mock does not, "
            f"so a demo build shows a history with a hole in it — {missing}"
        )

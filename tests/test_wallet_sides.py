"""Which face of a document a scan is.

Release 2 Phase R. `wallet/sides.py` imports no Django, so the rules about
what a side *is* are a table here — decision D67's division, the same one
`kinds.py` and `expiry.py` sit on the other side of.

The property worth stating up front, because three of these tests exist
only to hold it: **blank means nobody said.** Not *front by default*, not
*missing*. Every scan uploaded before this column existed was uploaded by
a client that was never asked, and a product that guessed would be a
product showing somebody the back of their ID labelled as the front.
"""

from __future__ import annotations

import pytest

from wallet import kinds, sides


class TestTheVocabulary:
    def test_a_picker_offers_two_and_the_column_takes_three(self):
        """The third is the empty string, and it is not a picker option —
        *nobody said* is what happens when nobody picks."""
        assert sides.ALL == ("front", "back")
        assert sides.VALUES == ("", "front", "back")
        assert sides.UNSTATED == ""
        assert sides.DEFAULT == sides.UNSTATED

    def test_blank_is_valid(self):
        """A client that omits the field and one that sends `""` are
        saying the same thing. Refusing one would refuse a sentence this
        module has a word for."""
        assert sides.is_valid("") is True
        assert sides.is_valid("front") is True
        assert sides.is_valid("back") is True

    @pytest.mark.parametrize("nonsense", ["rear", "FRONT SIDE", "1", None, 7, []])
    def test_and_anything_else_is_not(self, nonsense):
        assert sides.is_valid(nonsense) is False

    @pytest.mark.parametrize(
        "sent,read",
        [
            ("FRONT", "front"),
            ("  back ", "back"),
            ("rear", ""),
            (None, ""),
            (7, ""),
        ],
    )
    def test_reading_one_is_forgiving(self, sent, read):
        """`normalised` is for reading a value already stored, where
        forgiving is right. The **edge** refuses an unknown side so a
        client learns — see `tests/test_api_documents.py`."""
        assert sides.normalised(sent) == read


class TestWhichKindsHaveTwoFaces:
    def test_every_two_sided_kind_is_a_real_kind(self):
        """**The gate that earned its place immediately.**

        The first draft of `TWO_SIDED` named eight kinds and five of them
        did not exist — `national_id`, `voter_id`, `student_id` and two
        more, guessed from what a wallet usually holds rather than read
        from `kinds.ALL`.

        Nothing would have failed. A kind that does not exist can never
        match, so `asks_for_sides` would simply have answered false for
        every document, the capture screen would never have offered the
        choice, and no test anywhere would have said why. A list of
        guesses nobody checks is a list that silently does nothing.
        """
        real = {kind.id for kind in kinds.ALL}

        assert sides.TWO_SIDED <= real, sorted(sides.TWO_SIDED - real)

    def test_the_cards_are_in_it(self):
        for kind in ("nida", "nssf", "driving_licence"):
            assert sides.asks_for_sides(kind) is True, kind

    def test_and_the_things_with_pages_are_not(self):
        """*Front or back?* is a question with no right answer about a
        certificate — or about a **passport**, which is a booklet whose
        photographed page is the data page."""
        for kind in ("academic_certificate", "professional_certificate",
                     "passport", "other"):
            assert sides.asks_for_sides(kind) is False, kind

    def test_it_is_advice_and_not_a_constraint(self):
        """Nothing here refuses a `back` on a certificate. The list is a
        guess about which documents people photograph twice, and a guess
        hardened into a refusal is a guess somebody has to work around."""
        assert sides.is_valid("back") is True
        assert sides.normalised("back") == "back"

    @pytest.mark.parametrize("nonsense", [None, 7, [], ""])
    def test_asking_about_a_non_kind_is_false_rather_than_a_raise(self, nonsense):
        assert sides.asks_for_sides(nonsense) is False


class TestWhatIsMissing:
    """The sentence the whole module exists to make possible."""

    def test_neither_face_means_both_are_missing(self):
        assert sides.missing_from([]) == ("front", "back")

    def test_one_face_means_the_other_is(self):
        assert sides.missing_from(["front"]) == ("back",)
        assert sides.missing_from(["back"]) == ("front",)

    def test_both_means_nothing_is(self):
        assert sides.missing_from(["front", "back"]) == ()

    def test_unstated_scans_count_for_nothing(self):
        """Four photographs of a certificate do not add up to a front and
        a back, and a document with three unlabelled scans is still
        missing both faces — which is the truth about it."""
        assert sides.missing_from(["", "", ""]) == ("front", "back")

    def test_duplicates_do_not_confuse_it(self):
        """Two photographs of the front is a thing people do."""
        assert sides.missing_from(["front", "front"]) == ("back",)

    def test_the_order_is_the_picker_s(self):
        """So a document with neither face reads *front, back* rather than
        in whatever order a set iterated."""
        assert sides.missing_from([]) == sides.ALL


def test_the_module_imports_no_django():
    """D67's division, and the reason this file can be a table at all."""
    import pathlib

    source = pathlib.Path(sides.__file__).read_text(encoding="utf-8")

    assert "import django" not in source
    assert "from django" not in source

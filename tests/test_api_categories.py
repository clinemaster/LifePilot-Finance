"""The category and currency catalogues, and their agreement with the app."""

import json
import re
from pathlib import Path

from lifepilot import categories, currencies

DART_CATEGORIES = (
    Path(__file__).resolve().parent.parent
    / "mobile/lib/features/transactions/domain/transaction_category.dart"
)
DART_MONEY = (
    Path(__file__).resolve().parent.parent / "mobile/lib/core/money/money.dart"
)
ARB_EN = (
    Path(__file__).resolve().parent.parent / "mobile/lib/l10n/app_en.arb"
)
ARB_SW = (
    Path(__file__).resolve().parent.parent / "mobile/lib/l10n/app_sw.arb"
)
DART_ICONS = (
    Path(__file__).resolve().parent.parent
    / "mobile/lib/core/design_system/tokens/app_icons.dart"
)
DART_CUSTOM = (
    Path(__file__).resolve().parent.parent
    / "mobile/lib/features/transactions/data/mock_category_repository.dart"
)
DART_CATEGORY_MODEL = (
    Path(__file__).resolve().parent.parent
    / "mobile/lib/features/transactions/domain/transaction_category.dart"
)


class TestCategoryEndpoint:
    def test_lists_both_sides_of_the_ledger(self, api):
        body = api.get("/api/v1/categories/").json()

        kinds = {c["type"] for c in body["results"]}
        assert kinds == {"income", "expense"}

    def test_every_entry_has_an_id_a_label_and_a_side(self, api):
        for category in api.get("/api/v1/categories/").json()["results"]:
            assert category["id"]
            assert category["label"]
            assert category["type"] in ("income", "expense")

    def test_other_appears_on_both_sides(self, api):
        # The id alone does not identify a category, which is why every
        # lookup in the system is scoped by type.
        results = api.get("/api/v1/categories/").json()["results"]

        others = [c for c in results if c["id"] == "other"]
        assert {c["type"] for c in others} == {"income", "expense"}


class TestCurrencyEndpoint:
    def test_names_the_default(self, api):
        assert api.get("/api/v1/currencies/").json()["default"] == "TZS"

    def test_says_how_many_digits_each_currency_carries(self, api):
        results = {c["code"]: c for c in api.get("/api/v1/currencies/").json()["results"]}

        # The fact the whole currency design turns on: the shilling has no
        # subunit, so "TSh 12,500.00" is wrong on a Tanzanian price tag.
        assert results["TZS"]["decimal_digits"] == 0
        assert results["USD"]["decimal_digits"] == 2


class TestTheAppAgrees:
    """The two catalogues are written out twice, so they are checked twice.

    A category the server rejects but the app offers is a save that fails
    for no reason the user can see. These read the Dart source rather than
    trusting a comment to keep the two in step.
    """

    def test_the_category_lists_match(self):
        """The ids, which are the thing both sides key on.

        Labels are no longer compared: Phase 19 moved the app's wording
        into its translation files, because "Food" in Kiswahili is not a
        fact this module knows. The *id* is the contract — it is what a
        save sends, what the icons key on, and what the app looks a
        translation up by — so that is what is checked.
        """
        dart = DART_CATEGORIES.read_text(encoding="utf-8")

        # TransactionCategory(id: 'food', type: TransactionType.expense)
        found = set()
        for match in re.finditer(
            r"id:\s*'([a-z]+)',\s*type:\s*TransactionType\.(\w+)",
            dart,
        ):
            found.add((match.group(1), match.group(2)))

        mine = {(c.id, c.kind) for c in categories.ALL}

        assert found, "could not read the Dart category list"
        assert found == mine

    def test_every_category_is_named_in_both_languages(self):
        """A category with no translation shows the app a raw key.

        The fallback capitalises an id rather than printing nothing, so
        a missing entry would be quiet rather than loud. This is the
        thing that makes it loud.
        """
        english = json.loads(ARB_EN.read_text(encoding="utf-8"))
        swahili = json.loads(ARB_SW.read_text(encoding="utf-8"))

        for category in categories.ALL:
            key = "category" + category.id[0].upper() + category.id[1:]
            assert english.get(key), f"{category.id} has no English label"
            assert swahili.get(key), f"{category.id} has no Kiswahili label"

    def test_every_category_has_an_icon(self):
        """The one of the seven places that fails silently.

        `AppIcons.forCategory` falls back to the generic icon rather than
        raising, which is right at runtime -- a row from a newer server
        still has to render -- and means a category added without an icon
        looks deliberate on a grid of labelled icons. Release 2 Phase E
        added twenty-one at once, with a generator that was run twice.

        Two *offered* categories sharing an icon is the same defect from
        the other side, because the picker's affordance is that the
        picture tells them apart. Retired ones are excluded: no picker
        shows them, and `bills` deliberately keeps the icon `utilities`
        now has so a stored row still looks like what it is.
        """
        dart = DART_ICONS.read_text(encoding="utf-8")

        # The first map only. The document-kind map below it has keys of
        # its own, two of which (`insurance`, `other`) are also category
        # ids -- so a pattern reaching both would compare the wrong one.
        block = re.search(r"byCategory = \{(.*?)\n  \};", dart, re.S)
        assert block, "could not read the icon map"

        mapped = dict(
            re.findall(r"^\s+'([a-z_]+)': (\w+),", block.group(1), re.M)
        )

        missing = sorted(c.id for c in categories.ALL if c.id not in mapped)
        assert not missing, f"no icon for {missing}"

        shared: dict[str, list[str]] = {}
        for kind in ("expense", "income"):
            for category in categories.offered(kind):
                shared.setdefault(mapped[category.id], []).append(category.id)

        doubled = {
            icon: sorted(set(ids))
            for icon, ids in shared.items()
            if len(set(ids)) > 1
        }
        assert not doubled, f"one icon for several offered: {doubled}"

    def test_the_category_names_match_word_for_word(self):
        """Both sides name a category, so both names have to be the same.

        Phase 19 gave the app the wording, because a phone offline cannot
        ask the server what a category is called. Phase 20 then needed a
        name on the server too, for the one refusal that says a category
        in prose rather than echoing an id — "There is already a Food
        budget for 2026-11" — and Phase 21 reused it for the dashboard.

        That is two copies of a label, and two copies drift. They had:
        `freelance` was "Kazi za ujira" on the server and "Kazi za
        kujitegemea" in the app, which is wage work against
        self-employment, and the server's was simply wrong. This is what
        makes the next one loud.

        Only the ids the *server* defines are compared. The app may know
        more than the catalogue does — it carries `savings` defensively,
        against an id it might one day be sent — and being ready for a
        category this list has not got is not a disagreement.
        """
        from lifepilot import wording

        english = json.loads(ARB_EN.read_text(encoding="utf-8"))
        swahili = json.loads(ARB_SW.read_text(encoding="utf-8"))

        disagreeing = {}
        for category in categories.ALL:
            names = wording.CATEGORY_NAMES.get(category.id)
            assert names, f"{category.id} is not named in wording.py"
            key = "category" + category.id[0].upper() + category.id[1:]
            app = {"en": english.get(key), "sw": swahili.get(key)}
            if app != {"en": names["en"], "sw": names["sw"]}:
                disagreeing[category.id] = {"server": names, "app": app}

        assert disagreeing == {}

    def test_and_the_english_is_the_catalogue_s_own_label(self):
        """A third copy: `categories.label_for`, which the API serves.

        A budget called "Food" in a list and "food" in the refusal about
        it would be the same bug one level quieter.
        """
        from lifepilot import wording

        disagreeing = {
            category.id: (category.label, wording.CATEGORY_NAMES[category.id]["en"])
            for category in categories.ALL
            if wording.CATEGORY_NAMES[category.id]["en"] != category.label
        }

        assert disagreeing == {}

    def test_the_currency_lists_match(self):
        dart = DART_MONEY.read_text(encoding="utf-8")

        found = {}
        for match in re.finditer(
            r"code:\s*'([A-Z]{3})',\s*symbol:[^,]+,\s*decimalDigits:\s*(\d+)", dart
        ):
            found[match.group(1)] = int(match.group(2))

        mine = {c.code: c.decimal_digits for c in currencies.SUPPORTED.values()}

        assert found, "could not read the Dart currency list"
        assert found == mine


class TestTheSentinelIsNamedToo:
    """`uncategorized` is not a category, and is still shown like one.

    The CSV importer assigns it to every row no rule matched, so it
    reaches a report, a chart and a transaction list exactly as a real
    category id does — and `CATEGORY_NAMES` covered only the ids in
    `categories.ALL`, so it fell through to the capitalised id and
    appeared as the English word "Uncategorized" on a Kiswahili reports
    screen. Found by running the app, not by a test.
    """

    def test_the_server_names_it_in_both_languages(self):
        from lifepilot import wording
        from lifepilot.models import UNCATEGORIZED

        names = wording.CATEGORY_NAMES.get(UNCATEGORIZED)

        assert names, f"{UNCATEGORIZED} is not named in wording.py"
        assert names["en"] != names["sw"]

    def test_and_so_does_the_app(self):
        from lifepilot.models import UNCATEGORIZED

        english = json.loads(ARB_EN.read_text(encoding="utf-8"))
        swahili = json.loads(ARB_SW.read_text(encoding="utf-8"))
        key = "category" + UNCATEGORIZED[0].upper() + UNCATEGORIZED[1:]

        assert english.get(key), f"{key} has no English"
        assert swahili.get(key), f"{key} has no Kiswahili"
        assert english[key] != swahili[key]

    def test_and_the_two_agree(self):
        from lifepilot import wording
        from lifepilot.models import UNCATEGORIZED

        english = json.loads(ARB_EN.read_text(encoding="utf-8"))
        swahili = json.loads(ARB_SW.read_text(encoding="utf-8"))
        key = "category" + UNCATEGORIZED[0].upper() + UNCATEGORIZED[1:]
        names = wording.CATEGORY_NAMES[UNCATEGORIZED]

        assert english[key] == names["en"]
        assert swahili[key] == names["sw"]


class TestTheMockAgreesAboutCustomCategories:
    """Release 2 Phase E2.

    `MockCategoryRepository` plays the server's refusals so the screens
    are reviewable with no backend, which means it reproduces four of the
    server's rules. A mock that disagreed would accept names the server
    refuses, and every review of the add sheet would be a review of
    behaviour that does not ship.

    The sentences are **not** compared. Those come from `refusals.py` in
    the reader's language, and a mock inventing Kiswahili would be
    inventing a translation — so what is held equal is the *rules*.
    """

    def test_the_prefix_and_the_group_match(self):
        dart = DART_CATEGORY_MODEL.read_text(encoding="utf-8")

        prefix = re.search(r"customPrefix = '([^']+)'", dart)
        group = re.search(r"customGroup = '([^']+)'", dart)

        assert prefix, "could not read the custom prefix"
        assert group, "could not read the custom group"
        assert prefix.group(1) == categories.CUSTOM_PREFIX
        assert group.group(1) == categories.CUSTOM_GROUP

    def test_both_ceilings_match(self):
        dart = DART_CUSTOM.read_text(encoding="utf-8")

        label = re.search(r"maxCustomLabel = (\d+)", dart)
        per_side = re.search(r"maxCustomPerSide = (\d+)", dart)

        assert label, "could not read the label ceiling"
        assert per_side, "could not read the per-side ceiling"
        assert int(label.group(1)) == categories.MAX_LABEL
        assert int(per_side.group(1)) == categories.MAX_CUSTOM

    def test_the_slug_agrees_on_every_shape_that_matters(self):
        """Run the Dart rule against the Python one, as data.

        The Dart is two `replaceAll`s with the same two patterns, so
        rather than parse it this applies the same transformation and
        compares the answers — which is what the mock's own docstring
        promises: *"a mock that slugged differently would accept names the
        server refuses"*.
        """
        dart = DART_CUSTOM.read_text(encoding="utf-8")

        # The two patterns, read out of the mock so a change to either
        # fails here rather than drifting.
        assert "RegExp('[^a-z0-9]+')" in dart, "the slug's keep-set moved"
        assert r"RegExp(r'^-+|-+$')" in dart, "the slug's trim moved"

        for label in (
            "Shule",
            "Shule ya Juma",
            "  Shule  ",
            "Mama's shop",
            "Boda 2024",
            "!!!",
            "--x--",
            "A  B",
        ):
            expected = categories.slug_for(label)
            # The same two steps the Dart does, in the same order.
            import re as _re

            lowered = label.strip().lower()
            stepped = _re.sub("[^a-z0-9]+", "-", lowered)
            stepped = _re.sub(r"^-+|-+$", "", stepped)

            assert stepped == expected, (label, stepped, expected)

"""The category and currency catalogues, and their agreement with the app."""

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
        dart = DART_CATEGORIES.read_text(encoding="utf-8")

        # TransactionCategory(id: 'food', label: 'Food', type: TransactionType.expense)
        found = set()
        for match in re.finditer(
            r"id:\s*'([a-z]+)',\s*label:\s*'([^']+)',\s*type:\s*TransactionType\.(\w+)",
            dart,
        ):
            found.add((match.group(1), match.group(2), match.group(3)))

        mine = {(c.id, c.label, c.kind) for c in categories.ALL}

        assert found, "could not read the Dart category list"
        assert found == mine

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

"""The country and currency catalogues, as tables of cases.

Release 2 Phase L. `countries.py` and `currencies.py` import no database,
no framework and no clock, so every rule in them is tested the way
`recurrence.py` and `statements.py` are.

Two of these are **gates** rather than tests: they read the Flutter app's
generated tables and fail if either has drifted from the engine's. A
currency the client offers and the server refuses — or the reverse — is a
bug nobody sees until somebody hits it, which is the sentence
`money.dart` has carried since there were five of them.
"""

from __future__ import annotations

import pathlib
import re

import pytest

from lifepilot import countries, currencies

ROOT = pathlib.Path(__file__).resolve().parent.parent
DART_MONEY = ROOT / "mobile/lib/core/money/money.dart"
# `core/geo/`, not `features/onboarding/`: Phase L moved it, because
# the settings screens read it and `CountryField` is a design-system
# control, so `core/` importing a feature for it was a layering
# violation. `Currency` has lived in `core/money/` all along.
DART_COUNTRY = ROOT / "mobile/lib/core/geo/country.dart"


class TestTheCurrencyCatalogue:
    """What `currencies.SUPPORTED` must hold."""

    def test_it_is_the_whole_of_iso_4217_rather_than_a_launch_set(self):
        """The point of Phase L, as a number.

        Five currencies is what shipped, and the comment beside them said
        adding one "means adding it in both places, and that is the whole
        of the work" — true, and the reason somebody in Lagos or Osaka
        could not record what they hold. A hundred-and-fifty-odd is the
        answer; the exact figure is not worth pinning, so this asks only
        that nobody has quietly gone back to a short list.
        """
        assert len(currencies.SUPPORTED) > 150

    @pytest.mark.parametrize(
        "code",
        ["TZS", "KES", "UGX", "USD", "GBP", "EUR", "INR", "JPY", "ZAR", "NGN", "AED"],
    )
    def test_every_currency_the_directive_names_is_there(self, code):
        """§1's eleven examples, which it calls examples and not a list."""
        assert currencies.is_supported(code)

    @pytest.mark.parametrize(
        ("code", "digits"),
        [
            # The ones where assuming two is wrong by a factor of a hundred.
            ("JPY", 0),
            ("KRW", 0),
            ("VND", 0),
            ("UGX", 0),
            ("RWF", 0),
            ("XOF", 0),
            ("XAF", 0),
            ("ISK", 0),
            ("CLP", 0),
            # And the ones where it is wrong by a factor of ten.
            ("KWD", 3),
            ("BHD", 3),
            ("JOD", 3),
            ("OMR", 3),
            ("TND", 3),
            # The ordinary case.
            ("USD", 2),
            ("EUR", 2),
            ("GBP", 2),
            ("KES", 2),
            ("NGN", 2),
        ],
    )
    def test_the_minor_units_are_iso_s(self, code, digits):
        assert currencies.get(code).decimal_digits == digits

    def test_tzs_departs_from_iso_deliberately(self):
        """Zero where ISO 4217 says two, and why that is not a bug.

        Every stored integer in every Tanzanian ledger in this product
        means **whole shillings** — `transactions.amount_cents` has held
        them that way since the currency column arrived, and `12500` is
        TSh 12,500. Giving TZS its ISO digits would make that same stored
        integer mean TSh 125.00: every transaction, budget, goal, opening
        balance and journal line out by a hundred, with nothing able to
        say which reading a given row was written under.

        Phase L put the choice to the owner rather than taking it. The
        answer was to keep 0, which is also what §3, §9 and §12 of the
        directive each ask for in their own words.
        """
        assert currencies.get("TZS").decimal_digits == 0
        assert currencies.TZS_DEPARTS
        assert "TZS" in currencies.TZS_DEPARTS

    def test_every_currency_has_a_code_a_symbol_and_digits(self):
        for code, currency in currencies.SUPPORTED.items():
            assert currency.code == code
            assert len(code) == 3 and code.isupper(), code
            assert currency.symbol, code
            assert 0 <= currency.decimal_digits <= 4, code

    def test_every_currency_has_a_name_for_a_picker_to_search(self):
        """§11 asks for search by name, so a blank one is unsearchable."""
        nameless = [c.code for c in currencies.SUPPORTED.values() if not c.name]
        assert nameless == []

    def test_minor_units_per_unit_follows_the_digits(self):
        assert currencies.get("TZS").minor_units_per_unit == 1
        assert currencies.get("USD").minor_units_per_unit == 100
        assert currencies.get("KWD").minor_units_per_unit == 1000


class TestAnUnknownCurrencyCode:
    """The correction Phase L made, and why it mattered more than it looked.

    `get` answered an unrecognised code with `SUPPORTED[DEFAULT_CURRENCY]`
    — so the amount came back **as Tanzanian shillings**. With five
    currencies that was close to unreachable. With 155 it is a
    mislabelling hazard with real money behind it, and a reader has no way
    to tell *TSh 12,500* that is wrong from *TSh 12,500* that is right.
    """

    def test_it_comes_back_as_itself_and_not_as_shillings(self):
        found = currencies.get("XYZ")

        assert found.code == "XYZ"
        assert found.symbol == "XYZ"
        assert found.code != currencies.DEFAULT_CURRENCY

    def test_it_assumes_two_digits_and_says_nothing_it_does_not_know(self):
        """Two is ISO's modal value and it is still a guess.

        The amount may render with the wrong number of decimals, which is
        visible and recoverable. Wearing another currency's symbol is
        neither, which is why that is the half that was fixed.
        """
        found = currencies.get("XYZ")

        assert found.decimal_digits == 2
        assert found.name == ""

    def test_an_empty_code_still_answers_with_the_default(self):
        """A different question, and the one the default exists for.

        *Nobody said* is what every row written before the currency column
        means, and `DEFAULT_CURRENCY` is the documented answer to it.
        """
        assert currencies.get(None).code == currencies.DEFAULT_CURRENCY
        assert currencies.get("").code == currencies.DEFAULT_CURRENCY

    def test_it_is_not_writable(self):
        """The read path tolerates it; the write path refuses it."""
        assert not currencies.is_supported("XYZ")
        assert currencies.is_supported("jpy")


class TestTheCountryCatalogue:
    """`countries.py`, which exists to *suggest* and never to constrain."""

    def test_it_covers_the_world_rather_than_five_markets(self):
        assert len(countries.SUPPORTED) > 150

    @pytest.mark.parametrize(
        ("country", "currency"),
        [
            # §2's own five examples.
            ("TZ", "TZS"),
            ("KE", "KES"),
            ("US", "USD"),
            ("GB", "GBP"),
            ("JP", "JPY"),
            # And §1's, which name countries this has to agree with.
            ("UG", "UGX"),
            ("IN", "INR"),
            ("ZA", "ZAR"),
            ("NG", "NGN"),
            ("AE", "AED"),
            # A shared currency is correct and occasionally surprising.
            ("DE", "EUR"),
            ("FR", "EUR"),
            ("SN", "XOF"),
            ("CM", "XAF"),
            # And a country that uses somebody else's notes officially.
            ("EC", "USD"),
            ("SV", "USD"),
        ],
    )
    def test_a_country_suggests_its_own_currency(self, country, currency):
        assert countries.currency_for(country) == currency

    def test_every_suggestion_is_a_currency_the_catalogue_holds(self):
        """The invariant the app's own docstring has always claimed.

        A country whose currency is not in `SUPPORTED` hands a picker a
        value it cannot display, and hands the server one it will refuse.
        """
        unknown = [
            c.code
            for c in countries.SUPPORTED.values()
            if not currencies.is_supported(c.currency)
        ]
        assert unknown == []

    def test_the_table_is_sorted_by_code(self):
        """Which is the cheap guard against a duplicate row."""
        codes = list(countries.SUPPORTED)
        assert codes == sorted(codes)

    def test_every_country_has_a_name_and_a_dial_code(self):
        for code, country in countries.SUPPORTED.items():
            assert country.code == code
            assert len(code) == 2 and code.isupper(), code
            assert country.name, code
            assert country.dial_code.startswith("+"), code
            assert country.dial_code[1:].isdigit(), code

    def test_the_launch_market_is_the_default(self):
        assert countries.DEFAULT_COUNTRY == "TZ"
        assert countries.get("TZ") is not None

    def test_an_unknown_country_is_none_rather_than_a_default(self):
        """The opposite of `currencies.get`, deliberately.

        An unknown currency still has an amount somebody is looking at and
        has to render somehow. An unknown country has nothing to render,
        so a caller that wants the launch market asks for it.
        """
        assert countries.get("XX") is None
        assert countries.get(None) is None

        # The *suggestion* still answers, because a form needs a value.
        assert countries.currency_for("XX") == currencies.DEFAULT_CURRENCY

    def test_suggested_resolves_to_a_currency(self):
        assert countries.SUPPORTED["JP"].suggested.decimal_digits == 0
        assert countries.SUPPORTED["KW"].suggested.decimal_digits == 3


class TestTheAppAgrees:
    """The two gates, reading the Flutter app's generated tables.

    Both tables are generated from the engine's, so a disagreement means
    somebody hand-edited a row or forgot to regenerate — and either way the
    client and the server now disagree about what may be stored.
    """

    def test_the_currency_tables_match(self):
        dart = DART_MONEY.read_text(encoding="utf-8")

        found = {
            m.group(1): int(m.group(2))
            for m in re.finditer(
                r"code:\s*'([A-Z]{3})',\s*symbol:[^,]+,\s*decimalDigits:\s*(\d+)",
                dart,
            )
        }
        mine = {c.code: c.decimal_digits for c in currencies.SUPPORTED.values()}

        assert found, "could not read the Dart currency list"
        assert found == mine

    def test_the_country_tables_match(self):
        dart = DART_COUNTRY.read_text(encoding="utf-8")

        found = {
            m.group(1): m.group(2)
            for m in re.finditer(
                r"code:\s*'([A-Z]{2})',\s*name:[^,]+,\s*dialCode:\s*'([^']+)'",
                dart,
            )
        }
        mine = {c.code: c.dial_code for c in countries.SUPPORTED.values()}

        assert found, "could not read the Dart country list"
        assert found == mine

    def test_the_country_to_currency_map_matches(self):
        """The half that is a **rule** rather than a label.

        A dial code drifting is cosmetic. A country suggesting the wrong
        currency pre-fills somebody's ledger with the wrong unit on the
        first screen they ever see.
        """
        dart = DART_COUNTRY.read_text(encoding="utf-8")

        found = {
            m.group(1): m.group(2)
            for m in re.finditer(
                r"code:\s*'([A-Z]{2})',\s*name:[^,]+,\s*dialCode:\s*'[^']+',"
                r"\s*currencyCode:\s*'([A-Z]{3})'",
                dart,
            )
        }
        mine = {c.code: c.currency for c in countries.SUPPORTED.values()}

        assert found, "could not read the Dart country currencies"
        assert found == mine

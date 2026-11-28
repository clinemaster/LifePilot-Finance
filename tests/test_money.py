import pytest

from lifepilot import currencies, money
from lifepilot.money import format_money, parse_money


@pytest.mark.parametrize(
    "text,cents",
    [
        ("12.34", 1234),
        ("-12.34", -1234),
        ("$1,234.56", 123456),
        ("(45.00)", -4500),
        ("+7", 700),
        ("0.005", 1),  # rounds half up
        ("1234", 123400),
    ],
)
def test_parse_money(text, cents):
    assert parse_money(text) == cents


def test_parse_money_numeric_types():
    assert parse_money(10) == 1000
    assert parse_money(10.5) == 1050


@pytest.mark.parametrize("bad", ["", "   ", "abc", "1.2.3", "$"])
def test_parse_money_rejects_junk(bad):
    with pytest.raises(ValueError):
        parse_money(bad)


@pytest.mark.parametrize(
    "cents,text",
    [(1234, "12.34"), (-1234, "-12.34"), (0, "0.00"), (5, "0.05"), (123456789, "1,234,567.89")],
)
def test_format_money(cents, text):
    assert format_money(cents) == text


def test_round_trip():
    for cents in (-99999, -1, 0, 1, 250, 123456):
        assert parse_money(format_money(cents)) == cents


class TestDisplayDigits:
    """The escape hatch for a ledger whose money has no subunit."""

    def test_two_decimals_by_default(self):
        assert money.format_money(123456) == "1,234.56"

    def test_whole_units_when_asked(self, monkeypatch):
        # A TZS account: 2150000 minor units is TSh 2,150,000, and the
        # CLI rendering it as 21,500.00 is wrong by a factor of a hundred.
        monkeypatch.setenv("LIFEPILOT_DISPLAY_DIGITS", "0")

        assert money.format_money(2150000) == "2,150,000"

    def test_a_nonsense_setting_is_ignored(self, monkeypatch):
        monkeypatch.setenv("LIFEPILOT_DISPLAY_DIGITS", "lots")

        assert money.format_money(123456) == "1,234.56"

    def test_an_absurd_setting_is_ignored(self, monkeypatch):
        monkeypatch.setenv("LIFEPILOT_DISPLAY_DIGITS", "12")

        assert money.format_money(123456) == "1,234.56"

    def test_the_sign_survives(self, monkeypatch):
        monkeypatch.setenv("LIFEPILOT_DISPLAY_DIGITS", "0")

        assert money.format_money(-7500) == "-7,500"


class TestFormatAmount:
    """The per-currency renderer, for the API and anything newer."""

    def test_a_whole_unit_currency_has_no_decimal_part(self):
        assert money.format_amount(12500, currencies.TZS) == "12,500"

    def test_a_two_decimal_currency_keeps_its_cents(self):
        assert money.format_amount(-123456, currencies.USD) == "-1,234.56"

    def test_an_amount_under_one_unit(self):
        assert money.format_amount(5, currencies.USD) == "0.05"

    def test_it_ignores_the_display_setting(self, monkeypatch):
        # The currency decides, not the environment: this one is used
        # where the row's own currency is known.
        monkeypatch.setenv("LIFEPILOT_DISPLAY_DIGITS", "0")

        assert money.format_amount(123456, currencies.USD) == "1,234.56"

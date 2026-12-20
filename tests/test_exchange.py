"""What a currency is worth in another, and the arithmetic of saying so.

Release 2 Phase J, §8. `exchange.py` has no database, no clock and no
framework in it, so every rule is a table of cases — the discipline
`tests/test_positions.py` and `tests/test_recurrence.py` keep.
"""

from __future__ import annotations

import pytest

from lifepilot import exchange


def rate(source="USD", target="TZS", from_minor=100, to_minor=2_550) -> exchange.Rate:
    return exchange.Rate(
        source=source, target=target, from_minor=from_minor, to_minor=to_minor
    )


class TestWhatARateIs:
    def test_a_pair_of_integers_in_each_currencys_own_minor_unit(self):
        """*1 USD = 2,550 TZS*, exactly, with no scale to agree on.

        The dollar has two decimal digits and the shilling none, so one
        dollar is 100 of its minor units and 2,550 shillings is 2,550 of
        theirs. That is what a bureau's board says and it is two integers.
        """
        one = rate()

        assert one.from_minor == 100
        assert one.to_minor == 2_550

    @pytest.mark.parametrize(
        "source, target, code",
        [
            ("USD", "USD", "rate.same_currency"),
            ("ZZZ", "TZS", "currency.unsupported"),
            ("USD", "ZZZ", "currency.unsupported"),
        ],
    )
    def test_what_is_not_a_rate(self, source, target, code):
        with pytest.raises(exchange.InvalidRate) as raised:
            rate(source=source, target=target)

        assert raised.value.code == code

    @pytest.mark.parametrize("from_minor, to_minor", [(0, 100), (100, 0), (-1, 100)])
    def test_neither_side_can_be_zero_or_less(self, from_minor, to_minor):
        with pytest.raises(exchange.InvalidRate) as raised:
            rate(from_minor=from_minor, to_minor=to_minor)

        assert raised.value.code == "rate.not_positive"

    def test_a_decimal_point_in_the_wrong_place_is_caught(self):
        """The sanity ceiling, and what it is for.

        A million to one is absurd for any pair of currencies a person
        holds and still an order of magnitude above the real extremes --
        which is what a ceiling should be: it catches a typo without ever
        refusing something true.
        """
        with pytest.raises(exchange.InvalidRate):
            rate(from_minor=1, to_minor=exchange.MAX_MULTIPLE * 2)

        # And does not refuse a real one.
        assert rate(from_minor=1, to_minor=10_000).to_minor == 10_000

    def test_a_rate_can_be_read_the_other_way_round(self):
        """So a table holding one direction answers both.

        The reciprocal is **derived**, never stored: a second figure to
        keep in step, and one that cannot be exactly the reciprocal of the
        first in integers.
        """
        back = rate().inverted

        assert back.source == "TZS"
        assert back.target == "USD"
        assert back.from_minor == 2_550
        assert back.to_minor == 100


class TestConverting:
    @pytest.mark.parametrize(
        "minor, expected",
        [
            (0, 0),
            (100, 2_550),
            (1, 26),  # 25.5 rounds half away from zero
            (12_050, 307_275),
            (-100, -2_550),
        ],
    )
    def test_the_arithmetic(self, minor, expected):
        assert exchange.convert(minor, rate=rate()) == expected

    def test_a_debit_and_the_credit_mirroring_it_convert_to_the_same_size(self):
        """Why the rounding is on the magnitude and not on the signed value.

        Rounding -25.5 towards negative infinity and +25.5 towards
        positive would make the two sides of a converted entry differ by
        one minor unit, and a reader would find a one-shilling imbalance
        with no cause.
        """
        for minor in range(1, 50):
            assert exchange.convert(minor, rate=rate()) == -exchange.convert(
                -minor, rate=rate()
            )

    def test_converting_back_does_not_always_return_the_original(self):
        """A property of exchange rates, stated rather than hidden.

        This is the honest half of §8's *"clearly identify converted
        balances"*: a converted figure is a **converted** figure, and
        pretending the round trip is lossless would be the kind of quiet
        wrongness this project refuses elsewhere.
        """
        one = rate()
        there = exchange.convert(1, rate=one)  # 26 shillings
        back = exchange.convert(there, rate=one.inverted)  # a cent, and a bit

        assert there == 26
        assert back == 1  # here it survives
        # And here it does not: 7 shillings is not a whole number of cents.
        assert exchange.convert(7, rate=one.inverted) == 0

    def test_a_large_figure_stays_exact(self):
        """No float, ever. Python's integers do not overflow, which is the
        whole reason this can be done exactly rather than nearly."""
        huge = 10**15

        assert exchange.convert(huge, rate=rate()) == huge * 2_550 // 100

    def test_the_same_currency_needs_no_rate(self):
        assert exchange.same_currency(500, source="TZS", target="TZS") == 500
        assert exchange.same_currency(500, source="TZS", target="USD") is None

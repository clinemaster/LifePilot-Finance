"""Turning an amount in one currency into an amount in another.

Release 2 Phase J. The arithmetic and the vocabulary of exchange rates,
with no database, no clock and no framework in it — so every rule here is
tested as a table of cases, the way `positions.py` and `recurrence.py`
are.

## This reverses a decision, and the reversal is narrower than it looks

`positions.py` shipped saying *"there are no exchange rates anywhere in
this product, and inventing one inside a bookkeeping entry would be the
worst place in the system to put a guess"*, and `reports.py` has refused
to add a dollar to a shilling since Phase 1 — `totals` is a list, one
entry per currency.

Both of those survive. What §8 of the Phase 2 directive asks for is a
*reporting* conversion:

> Preserve the original currency of every account and transaction. When
> reporting in a user's selected reporting currency: use documented
> exchange rates, preserve the original amount and currency, record the
> exchange rate and effective date, avoid combining different currencies
> without conversion, clearly identify converted balances.

Every clause of that is about the moment somebody **reads** a figure. So
the rule this module is built around is:

> **A rate never reaches a journal line.**

The books stay in the currency the money was actually in. A conversion
happens above them, carries the rate and the date it used, and is
reproducible from what it recorded. `services._post` still refuses a
cross-currency entry, and nothing here is allowed to make it stop.

## A rate is a pair of integers, not a decimal

Rule 2 applied to something that is not money. *1 USD = 2,550 TZS* is
stored as `from_minor = 100` (one dollar in cents) and `to_minor = 2550`
(2,550 shillings, which has no subunit) — which is how a person writes a
rate down and is exactly an integer on both sides.

The alternative was a scaled fixed-point number, and the pair is better
for three reasons that each cost something to learn elsewhere in this
product:

- **No scale to agree on.** A `rate_ppm` column needs every reader to
  know the scale; a pair carries its own.
- **The minor units are already right.** Both sides are in the currency's
  own minor unit, so a currency with no subunit and one with two need no
  special case — the same mistake `currency_digits` exists to prevent on
  the wire.
- **It is exactly what a receipt says.** A bureau's board reads *1 USD /
  2,550 TZS*, and a rate somebody can check against the thing they were
  told is a rate somebody can audit.

## Rounding is stated, not inherited

[convert] rounds **half away from zero** on the magnitude, which is the
rule a person doing it by hand uses. The remainder is real and is not
hidden: a converted total is a *converted* total, and
`tests/test_exchange.py` holds that converting and converting back does
not always return the original figure. That is a property of exchange
rates rather than a defect, and the honest thing is to say so rather than
to pretend a conversion is lossless.
"""

from __future__ import annotations

from dataclasses import dataclass

from . import currencies
from . import refusals


class InvalidRate(refusals.Refused):
    """An exchange rate that is not one.

    Its own class rather than `InvalidPosition`, because a rate is not a
    position: the same refusal shape, raised about a different subject, so
    a caller can tell "your ledger is wrong" from "your rate table is".
    """


#: The highest sane rate, as a multiple.
#:
#: A million-to-one. Absurd for any pair of currencies a person holds, and
#: still far above the real extremes — which is what a sanity ceiling
#: should be: it catches a decimal point typed in the wrong place without
#: ever refusing something true.
MAX_MULTIPLE = 1_000_000


@dataclass(frozen=True, slots=True)
class Rate:
    """How many minor units of one currency make how many of another.

    `from_minor` of [source] is worth `to_minor` of [target]. Both are
    integers in the currency's own minor unit, so `Rate("USD", "TZS", 100,
    2550)` reads as *one dollar is 2,550 shillings* and needs no scale.
    """

    source: str
    target: str
    from_minor: int
    to_minor: int

    def __post_init__(self) -> None:
        for field, code in (("source", self.source), ("target", self.target)):
            if not currencies.is_supported(code):
                raise InvalidRate(field, "currency.unsupported", code=str(code))

        if self.source == self.target:
            raise InvalidRate("target", "rate.same_currency")

        if self.from_minor <= 0 or self.to_minor <= 0:
            raise InvalidRate("rate", "rate.not_positive")

        if (
            self.to_minor > self.from_minor * MAX_MULTIPLE
            or self.from_minor > self.to_minor * MAX_MULTIPLE
        ):
            raise InvalidRate("rate", "rate.not_positive")

    @property
    def inverted(self) -> "Rate":
        """The same rate, the other way round.

        So a table holding USD→TZS can answer a TZS→USD question without
        anybody storing the reciprocal — which would be a second figure to
        keep in step, and one that cannot be exactly the reciprocal of the
        first in integers.
        """
        return Rate(
            source=self.target,
            target=self.source,
            from_minor=self.to_minor,
            to_minor=self.from_minor,
        )

    def describes(self, source: str, target: str) -> bool:
        return self.source == source and self.target == target


def convert(minor: int, *, rate: Rate) -> int:
    """[minor] of the rate's source currency, in its target currency.

    Integer arithmetic throughout, rounded **half away from zero** on the
    magnitude — so 2,549.5 shillings becomes 2,550 and -2,549.5 becomes
    -2,550, which is what somebody doing it by hand would write and keeps
    a converted debit and the credit it mirrors the same size.

    Never a float. `minor * to_minor` can be large and Python's integers
    do not care, which is the whole reason this is possible to do exactly.
    """
    if minor == 0:
        return 0

    magnitude = abs(minor)
    numerator = magnitude * rate.to_minor
    quotient, remainder = divmod(numerator, rate.from_minor)
    if remainder * 2 >= rate.from_minor:
        quotient += 1

    return quotient if minor > 0 else -quotient


def same_currency(minor: int, *, source: str, target: str) -> int | None:
    """[minor] unchanged when the two currencies are the same, else None.

    The case every caller has to handle and none should handle itself: a
    position in shillings read in shillings needs no rate, and a reader
    that asked the rate table for one would get a refusal for a question
    that has an obvious answer.
    """
    return minor if source == target else None

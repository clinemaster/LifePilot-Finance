"""Currencies, and how many minor units make one.

## Why this exists

`money.py` was written when every amount was in one unnamed currency with
two decimal places, which is why its functions talk about cents. Tanzania
breaks that assumption on the first screen: the shilling is quoted in whole
units, so TSh 12,500 has no fractional part and "TSh 12,500.00" looks like it
was localised by someone who has never seen a Tanzanian price tag.

So an amount now needs its currency to be interpretable, and a currency needs
to say how many digits it carries. That is all this module is: a small table,
and the two facts the rest of the system asks of it.

## What the stored integer means

`transactions.amount_cents` holds **the amount in its currency's minor
units**. For the two-decimal currencies the column was built for, a minor unit
is a cent and nothing has changed. For TZS a minor unit is one shilling, so
12500 means TSh 12,500 — not TSh 125.00.

That is a change in meaning for a column that cannot be renamed without
breaking the rule against destructive migrations, so the rule that keeps it
honest is: **a row's integer is only meaningful next to its `currency`.** Rows
written before the currency column existed are stamped with
[LEGACY_CURRENCY] by the migration precisely so that their cents keep meaning
cents.

No conversion happens anywhere. A rate table would be the only honest way to
add one, and an app that silently converts currencies is an app that quietly
invents figures.
"""

from __future__ import annotations

import os
from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class Currency:
    """One currency, with the facts needed to store and render an amount."""

    code: str
    symbol: str
    decimal_digits: int

    @property
    def minor_units_per_unit(self) -> int:
        """100 for a two-decimal currency, 1 for a whole-unit one."""
        return 10**self.decimal_digits


# The launch set. Deliberately the same five the Flutter app offers
# (`mobile/lib/core/money/money.dart`): a currency the client can select and
# the server rejects, or the reverse, is a bug nobody sees until a user hits
# it. Adding a currency means adding it in both places, and that is the whole
# of the work.
TZS = Currency(code="TZS", symbol="TSh", decimal_digits=0)
KES = Currency(code="KES", symbol="KSh", decimal_digits=2)
USD = Currency(code="USD", symbol="$", decimal_digits=2)
EUR = Currency(code="EUR", symbol="€", decimal_digits=2)
GBP = Currency(code="GBP", symbol="£", decimal_digits=2)

SUPPORTED: dict[str, Currency] = {c.code: c for c in (TZS, KES, USD, EUR, GBP)}

#: What a transaction gets when the client does not say. Tanzania ships first.
DEFAULT_CURRENCY = "TZS"

#: What rows written before the currency column existed are stamped with.
#:
#: Those rows hold cents, because every amount in the system was cents when
#: they were written. Stamping them with a two-decimal currency is what keeps
#: their stored integers meaning exactly what they meant before the migration
#: ran — the alternative, defaulting them to TZS, would multiply every
#: historical amount by a hundred in one statement.
#:
#: A database whose history is in shillings rather than dollars can set
#: ``LIFEPILOT_LEGACY_CURRENCY`` before the migration runs. It is read once,
#: at migration time, and never again.
LEGACY_CURRENCY = "USD"


def legacy_currency() -> str:
    """The currency stamped onto pre-currency rows."""
    code = os.environ.get("LIFEPILOT_LEGACY_CURRENCY", LEGACY_CURRENCY).upper()
    return code if code in SUPPORTED else LEGACY_CURRENCY


def get(code: str | None) -> Currency:
    """The currency for [code], falling back to the default.

    Unknown codes fall back rather than raising because this is also the
    read path: a row written by a later version of the app, carrying a
    currency this one has never heard of, should still be listable. The
    *write* path validates instead — see `is_supported`.
    """
    if not code:
        return SUPPORTED[DEFAULT_CURRENCY]
    return SUPPORTED.get(code.upper(), SUPPORTED[DEFAULT_CURRENCY])


def is_supported(code: str | None) -> bool:
    return bool(code) and code.upper() in SUPPORTED


def normalize(code: str | None) -> str:
    """The canonical code to store: upper case, defaulted when absent."""
    if not code:
        return DEFAULT_CURRENCY
    return code.upper()

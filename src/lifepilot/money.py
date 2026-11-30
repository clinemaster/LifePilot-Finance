"""Money handling.

Amounts are stored as integer cents everywhere. Floats are never used for
money, so totals stay exact no matter how many transactions are summed.

Sign convention: expenses are negative, income is positive.
"""

from __future__ import annotations

import os
import re
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP
from .refusals import Refused

_CURRENCY_NOISE = re.compile(r"[$\u00a3\u20ac\u00a5,\s]")


def parse_money(value: str | int | float | Decimal) -> int:
    """Parse a human-written amount into integer cents.

    Accepts "12.34", "$1,234.56", "(45.00)" (accounting negative), "-7",
    and numeric types. Raises ValueError on anything else.
    """
    if isinstance(value, int) and not isinstance(value, bool):
        return value * 100
    if isinstance(value, (float, Decimal)):
        return _to_cents(Decimal(str(value)))

    text = str(value).strip()
    if not text:
        raise Refused("amount", "parse.amount.empty")

    negative = False
    if text.startswith("(") and text.endswith(")"):
        negative = True
        text = text[1:-1]

    text = _CURRENCY_NOISE.sub("", text)
    if text.startswith("+"):
        text = text[1:]
    if not text:
        raise Refused("amount", "parse.amount.empty")

    try:
        amount = Decimal(text)
    except InvalidOperation:
        raise Refused("amount", "parse.amount.invalid", value=repr(value)) from None

    if negative:
        amount = -amount
    return _to_cents(amount)


def _to_cents(amount: Decimal) -> int:
    return int((amount * 100).quantize(Decimal("1"), rounding=ROUND_HALF_UP))


def display_digits() -> int:
    """How many decimal places the CLI and the web dashboard render.

    Two, as it has always been, unless `LIFEPILOT_DISPLAY_DIGITS` says
    otherwise.

    ## Why this knob exists

    `format_money` was written when every amount in the system was cents,
    and it is called from seventy-odd places across `cli.py`, `render.py`
    and `web.py`. Once the phone started recording in TZS — which has no
    subunit, so its minor unit is a whole shilling — those seventy-odd
    places began rendering `2150000` as "21,500.00" instead of "2,150,000".
    The stored figure is right; the two-decimal assumption in the renderer
    is not.

    Teaching every one of those call sites about the currency of the row it
    is printing is the proper fix, and it is a change to two retained
    interfaces that this phase does not touch. One environment variable
    lets an account whose money is in shillings read its own CLI correctly
    today, and changes nothing for anyone else.

    Read per call rather than cached: the CLI is a short-lived process and
    a test needs to be able to set it.
    """
    raw = os.environ.get("LIFEPILOT_DISPLAY_DIGITS", "")
    if raw.isdigit():
        digits = int(raw)
        if 0 <= digits <= 4:
            return digits
    return 2


def format_money(cents: int, *, symbol: str = "") -> str:
    """Render an amount as a signed string, e.g. -1234 -> '-12.34'.

    Assumes [display_digits] decimal places for every amount, which is
    what a single-currency ledger needs and all the CLI has ever had.
    `format_amount` is the per-currency version, used by anything new.
    """
    digits = display_digits()
    sign = "-" if cents < 0 else ""
    magnitude = abs(cents)

    if digits == 0:
        return f"{sign}{symbol}{magnitude:,}"

    scale = 10**digits
    whole, rem = divmod(magnitude, scale)
    return f"{sign}{symbol}{whole:,}.{rem:0{digits}d}"


def format_amount(minor_units: int, currency) -> str:
    """Render an amount in a currency's own minor units.

    `format_money` assumes two decimal places, because every amount was cents
    when it was written, and its output is relied on by the CLI and the web
    dashboard. This is the currency-aware version for the API and anything
    newer: TZS has no subunit, so 12500 renders as "12,500" rather than
    "125.00".

    `currency` is a `currencies.Currency`; it is not imported here so that
    this module keeps its place at the bottom of the dependency order.
    """
    digits = currency.decimal_digits
    sign = "-" if minor_units < 0 else ""
    magnitude = abs(minor_units)

    if digits == 0:
        return f"{sign}{magnitude:,}"

    scale = 10**digits
    whole, rem = divmod(magnitude, scale)
    return f"{sign}{whole:,}.{rem:0{digits}d}"


def percent(ratio: float) -> int:
    """A ratio as a whole percent, rounded half away from zero.

    Python's built-in `round` rounds halves to even, so 0.425 becomes 42
    rather than 43 — which is defensible statistically and surprising on
    a card. Dart's `round` goes half away from zero, and the app rounds
    its own ratios for display, so matching it here keeps the figure the
    server sends and the figure the screen shows from differing by one.
    """
    return int(Decimal(str(ratio * 100)).quantize(Decimal("1"), rounding=ROUND_HALF_UP))

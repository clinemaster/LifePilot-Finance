"""Render `currencies.SUPPORTED` into `mobile/lib/core/money/money.dart`.

Run from the repo root. See `tools/README.md` for the rule this keeps.

Replaces **only** what sits between the GENERATED markers, so it is safe
to run any number of times. The first version of this script was a
one-shot migration that patched the five-currency file and could never run
again, which made the README claim something untrue.
"""

from __future__ import annotations

import io
import sys

sys.path.insert(0, "src")

from lifepilot import currencies  # noqa: E402

TARGET = "mobile/lib/core/money/money.dart"

BEGIN = "  // --- GENERATED: tools/generate_dart_currencies.py ---------------"
END = "  // --- END GENERATED ---------------------------------------------"

#: The five with a name of their own, declared `const` and referenced from
#: the list rather than written twice.
#:
#: `const` is load-bearing: `Money`'s constructor defaults its currency to
#: `Currency.tzs`, and a default value has to be a compile-time constant.
NAMED = {"TZS": "tzs", "KES": "kes", "USD": "usd", "EUR": "eur", "GBP": "gbp"}


def dart_string(value: str) -> str:
    """A Dart literal for a symbol or a name.

    Three shapes, because symbols are awkward: a **raw** string where it
    contains `$` (Dart reads that as interpolation), double quotes where it
    contains an apostrophe (`so'm`), single quotes otherwise. None contains
    a comma, which the gate's regex relies on.
    """
    if "$" in value:
        assert "'" not in value, value
        return "r'" + value + "'"
    if "'" in value:
        assert '"' not in value, value
        return '"' + value + '"'
    return "'" + value + "'"


def literal(currency) -> str:
    # No space between a single-glyph symbol and the amount ($12.50), a
    # space after a lettered one (TSh 12,500) — how each reads on a price tag.
    tight = len(currency.symbol) <= 2 and not currency.symbol.isalpha()
    parts = [
        "code: '" + currency.code + "'",
        "symbol: " + dart_string(currency.symbol),
        "decimalDigits: " + str(currency.decimal_digits),
        "name: " + dart_string(currency.name),
    ]
    if tight:
        parts.append("spaceBetweenSymbolAndAmount: false")
    return "Currency(" + ", ".join(parts) + ")"


def rendered() -> str:
    named = "\n\n".join(
        "  static const Currency "
        + field
        + " = "
        + literal(currencies.SUPPORTED[code])
        + ";"
        for code, field in NAMED.items()
    )

    rows = []
    for code in sorted(currencies.SUPPORTED):
        if code in NAMED:
            rows.append("    " + NAMED[code] + ",")
        else:
            rows.append("    " + literal(currencies.SUPPORTED[code]) + ",")

    return (
        "  /// The five this product shipped with, and the only ones named here.\n"
        "  ///\n"
        "  /// `const`, not `final`, and that is load-bearing: `Money`'s\n"
        "  /// constructor defaults its currency to `Currency.tzs`, and a default\n"
        "  /// value has to be a compile-time constant.\n"
        "  ///\n"
        "  /// They are **referenced** from [supported] rather than declared a\n"
        "  /// second time, so every currency in this file has one literal.\n"
        + named
        + "\n\n"
        "  /// Every currency this app knows, which is the whole of ISO 4217.\n"
        "  ///\n"
        "  /// Release 2 Phase L. This was five until then, under a comment\n"
        "  /// calling the list \"the whole extent of adding a currency to the\n"
        "  /// UI\" — true, and the reason somebody in Lagos or Osaka could not\n"
        "  /// record what they actually hold.\n"
        "  ///\n"
        "  /// Sorted **by code**, which is what lets a test catch a duplicate\n"
        "  /// row — and is not an order anybody should scroll, since it puts\n"
        "  /// AED first and TZS between TRY and UAH. [offered] is the order a\n"
        "  /// person sees.\n"
        "  ///\n"
        "  /// It is a **catalogue, not a menu**: 155 entries in a dropdown is\n"
        "  /// not a picker, which is why `CurrencyField` searches it. Eight\n"
        "  /// other call sites read it as a lookup table, which is what it is\n"
        "  /// for.\n"
        "  static const List<Currency> supported = [\n"
        + "\n".join(rows)
        + "\n  ];\n"
    )


def main() -> int:
    text = io.open(TARGET, encoding="utf-8").read()

    if BEGIN not in text or END not in text:
        print("markers missing in " + TARGET, file=sys.stderr)
        return 1

    head, _, rest = text.partition(BEGIN)
    _, _, tail = rest.partition(END)

    body = (
        BEGIN
        + "\n"
        + "  //\n"
        + "  // Everything to the END marker is rendered from\n"
        + "  // `src/lifepilot/currencies.py`. Do not hand-edit a row: change the\n"
        + "  // engine's table and regenerate. `tests/test_countries.py` fails the\n"
        + "  // build on any drift between the two.\n\n"
        + rendered()
        + "\n"
        + END
    )

    io.open(TARGET, "w", encoding="utf-8", newline="\n").write(head + body + tail)
    print("wrote " + TARGET + " with " + str(len(currencies.SUPPORTED)) + " currencies")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

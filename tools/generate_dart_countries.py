"""Render `countries.SUPPORTED` into `mobile/lib/core/geo/country.dart`.

Run from the repo root. See `tools/README.md` for the rule this keeps.

Replaces **only** what sits between the GENERATED markers, so it is safe
to run any number of times.
"""

from __future__ import annotations

import io
import sys

sys.path.insert(0, "src")

from lifepilot import countries  # noqa: E402

TARGET = "mobile/lib/core/geo/country.dart"

BEGIN = "  // --- GENERATED: tools/generate_dart_countries.py ----------------"
END = "  // --- END GENERATED ---------------------------------------------"

#: The five with a name of their own, because `initial` and several tests
#: read them. `const`, and referenced from the list rather than repeated.
NAMED = {
    "TZ": "tanzania",
    "KE": "kenya",
    "US": "unitedStates",
    "GB": "unitedKingdom",
    "DE": "germany",
}


def dart_string(value: str) -> str:
    """Double quotes where a name contains an apostrophe (Côte d'Ivoire)."""
    if "'" in value:
        assert '"' not in value, value
        return '"' + value + '"'
    return "'" + value + "'"


def literal(country) -> str:
    return (
        "Country(code: '"
        + country.code
        + "', name: "
        + dart_string(country.name)
        + ", dialCode: '"
        + country.dial_code
        + "', currencyCode: '"
        + country.currency
        + "')"
    )


def rendered() -> str:
    named = "\n\n".join(
        "  static const Country "
        + field
        + " = "
        + literal(countries.SUPPORTED[code])
        + ";"
        for code, field in NAMED.items()
    )

    rows = []
    for code in sorted(countries.SUPPORTED):
        if code in NAMED:
            rows.append("    " + NAMED[code] + ",")
        else:
            rows.append("    " + literal(countries.SUPPORTED[code]) + ",")

    return (
        named
        + "\n\n"
        "  /// Every country, by code.\n"
        "  ///\n"
        "  /// Ordered by **code**, which is not the order a person should see\n"
        "  /// them in — [offered] puts the launch market first and sorts the\n"
        "  /// rest by name. Sorting the table itself is what lets a test check\n"
        "  /// it is sorted, which is the cheap guard against a duplicate row.\n"
        "  static const List<Country> supported = [\n"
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
        + "  // `src/lifepilot/countries.py`. Do not hand-edit a row: change the\n"
        + "  // engine's table and regenerate. `tests/test_countries.py` fails the\n"
        + "  // build on any drift between the two.\n\n"
        + rendered()
        + "\n"
        + END
    )

    io.open(TARGET, "w", encoding="utf-8", newline="\n").write(head + body + tail)
    print("wrote " + TARGET + " with " + str(len(countries.SUPPORTED)) + " countries")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

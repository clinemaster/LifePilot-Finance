# tools/

Scripts that **write code that is committed**. Run them from the repo
root, never from here.

They exist because two tables have to be identical on both sides of the
wire and neither side can import the other: `src/lifepilot/` is the
authority and `mobile/lib/` has to carry the same facts offline, because
`Money` cannot render an amount without knowing how many decimals its
currency has.

```bash
python tools/generate_dart_currencies.py   # -> mobile/lib/core/money/money.dart
python tools/generate_dart_countries.py    # -> mobile/lib/core/geo/country.dart
```

## The rule

**Edit the engine's table, then regenerate.** Never hand-edit a generated
row — `tests/test_countries.py` reads both Dart files and fails the build
on any drift from `currencies.SUPPORTED` and `countries.SUPPORTED`, in
both directions and separately for the country-to-currency map.

That gate is the reason these scripts can be this blunt: they do a
string replacement against an anchor and assert it matched. If an anchor
stops matching, the script fails loudly rather than writing half a file,
and if somebody bypasses the script the gate fails instead.

## Why they are in the repository at all

Release 2 Phase L wrote them in a scratch directory and listed *the
generators are not in the repository* as its own first outstanding risk:
the gates would catch a hand-edit, but somebody adding a currency would
have had to re-derive the generator from the output. That is the kind of
risk worth half an hour rather than a sentence in a report.

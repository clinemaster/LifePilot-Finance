> **This is the pull-request description for Release 2 Phase L, kept for the record.** It is a summary written for a
> reviewer, and it is **not** the authority on anything: `docs/RELEASE_2_PHASE_L.md`
> is the design record, and the code is the authority over both. Where this
> file and the design record disagree, the design record is the one that was
> maintained.

# Global multi-currency support

The global-currency directive, on top of `release-2/phase-k`.

155 ISO 4217 currencies and 184 countries where there were five of each,
with the minor units ISO actually assigns, and pickers somebody can use.

**Base this on `release-2/phase-k`**, not `main` — Phases I, J and K are
all still open, and basing on `main` would swallow their ~16,000 lines
into this diff.

---

## Read this first: it is not the whole directive

§5's **live exchange-rate retrieval** and §10's **currency-exchange
transaction** are not built, and §7's statement conversion is Phase J and
K's work rather than this phase's. `docs/RELEASE_2_PHASE_L.md` §8 is the
full list of six limitations, with reasons.

§10 in particular is not a small follow-up: exchanging TZS for USD
between two of somebody's own accounts, as one linked event with balanced
entries and the fee recorded separately as an expense, is an **eighth
posting event** beside Phase J's seven, and it touches the ledger.

---

## And: §8 was not followed literally, on purpose

> §8: TZS: 2 decimal places for supported monetary calculations.

ISO 4217 agrees. **This product deliberately stores whole shillings** —
`transactions.amount_cents` holds minor units, so `12500` means TSh
12,500. Changing the digit count makes that same stored integer mean
**TSh 125.00**: every transaction, budget, goal, opening balance and
journal line in every Tanzanian ledger out by a factor of a hundred, with
nothing in the system able to say which reading a given row was written
under.

That collides with three other clauses of the same directive — §3
(*preserve the original transaction amount*), §9 (*not by destroying the
original balance*), §12 (*without changing their monetary values*) — and
with acceptance criterion 4.

**The owner was asked rather than guessed**, and chose to keep TZS at 0
and adopt ISO digits for every other currency. No migration, no stored
integer changes meaning. `currencies.TZS_DEPARTS` records the departure
beside the table and `tests/test_countries.py` pins it with the
reasoning, so nobody puts it "right" without reading why.

**If that reading of the answer is wrong, stop here** — everything else
rests on it.

---

## What the inspection found (§14)

Most of §5–§7 and §9 was already built, which cut the work a long way:

| Asked for | Already there on `phase-k` |
|---|---|
| Currency on every financial record (§12) | `currency` column on `transactions` + 10 tables |
| Per-currency precision (§8) | `Currency(code, symbol, decimal_digits)` |
| Rates with precision and history (§5, §12) | `exchange_rates`, append-only, effective-dated |
| Rate stored adequately (§12) | an **integer pair** — self-describing scale |
| Originals never overwritten (§3, §5, §9) | *a rate never reaches a journal line* |
| Unconverted balances identified (§5, §7) | `unconvertible`, `combined` withheld |
| Country and currency separate (§2) | two separate columns on `User` |
| A currency catalogue endpoint (§11) | `GET /currencies/` |
| Incompatible operations prevented (§4) | `services._post` refuses a cross-currency entry |

So this phase is §1, §2, §8 and §11: the catalogues, the country map, the
digits, and controls.

### Where a currency was hardcoded

Five in `currencies.SUPPORTED`, five in `money.dart`, five countries in
Dart, five in a private symbol table in `assistant.py`, **thirteen**
hand-rolled `_currencyFor` loops across the Flutter features, and
**seven** dropdowns that would each have rendered a whole catalogue.

`voice.py`'s spoken currency words were **left alone**: that is a
vocabulary, not a definition. You cannot generate *"shilingi"* from an
ISO code, and §12's concern is duplicate definitions.

---

## What was built

| § | Work |
|---|---|
| §1, §8 | **155** ISO 4217 currencies — 17 zero-digit, 7 three-digit, 131 two-digit |
| §2 | New `src/lifepilot/countries.py` — **184** countries, dial code and suggested currency |
| §3 | Currency selection on the transaction form |
| §6 | `User.reporting_currency` (migration `0005`), API field, app persistence |
| §9 | The position forms' currency control, made searchable |
| §11 | Searchable currency and country pickers |
| §12 | Thirteen lookups collapsed into `Currency.byCode`; the assistant reads the catalogue |
| §14 | `tools/` — two repeatable generators with the rule written beside them |

### Four things are load-bearing

**The engine owns both catalogues; the app's are generated.**
`tests/test_countries.py` reads the two Dart files and fails on drift in
both directions, and separately on the country-to-currency map — a dial
code drifting is cosmetic where a wrong suggested currency pre-fills
somebody's ledger with the wrong unit on the first screen they ever see.

**A catalogue is not a menu.** `supported` is sorted **by code**, which is
what catches a duplicate row the generator emitted twice, and is not an
order anybody should scroll — it puts AED first and TZS between TRY and
UAH. `offered` is the order a person sees: launch set first, then sorted.
Pickers read the second; the gates read the first.

**An unknown currency code comes back as itself.** It came back as
Tanzanian shillings before — almost unreachable at five currencies, a
mislabelling bug with money behind it at 155, because a reader cannot
tell *TSh 12,500* that is wrong from one that is right. Two lookups
deliberately keep their own code: `api_position_repository` and
`api_statements_repository` are **told** the digit count by the server,
and a fact beats this build's guess of two.

**The reporting currency is a setting rather than a session.**
`ReportingCurrencyController.build()` returned `null` every time, so
choosing *show everything in shillings* lasted exactly as long as the
process did. Migration `0005` adds the column with an **empty** default,
which is the whole of its safety: defaulting to `"TZS"` would have
switched every existing account into converted reporting the day it ran.

### `Country` moved into `core/`

From `features/onboarding/domain/` to `core/geo/`. It is generated
app-wide data now — the settings screens read it and `CountryField` is a
design-system control, so `core/` importing a feature for it would have
been a layering violation. `Currency` has lived in `core/money/` all
along for the same reason.

---

## Consequences worth knowing

**The transaction form is taller.** The currency selector added a row,
which pushed the description below the fold — and in a lazy `ListView`
that means **absent from the widget tree**, not merely off screen (D391's
lesson, from a new direction). Four tests failed on it and now scroll.
The alternative was putting the currency beside the amount in a `Row`,
which keeps the height at the cost of two intrinsic children in one row —
the shape that overflows at 2.0× text in this codebase. **Say so if you
would rather have that trade.**

**The reporting-currency picker offers what the account holds**, plus
*each on its own*, rather than all 155 — converting into a currency you
hold nothing in needs a rate nobody has recorded, and §5's answer to a
missing rate is to disclose it, which is a poor thing to walk somebody
into from a picker. A currency already chosen stays on the list even if
the account no longer holds it, because a picker that cannot display its
own value re-picks for the user the moment they open it.

**Seven dropdowns, and how the last ones were found.** Three were typed
`AppDropdown<String>` rather than `<Currency>` and were invisible to the
first grep. One turned up only by chasing a failing test — and it was the
worst of them, `preferences_screen`, where the preferred currency is the
setting every form inherits. There are none left in `lib/`.

---

## Verification

```
pytest                              3672 passed, 23 skipped   (7m 42s)
flutter test --exclude-tags golden  3941 passed               (8m 06s)
flutter analyze                     No issues found
```

71 new Python tests (65 in `test_countries.py`, 6 in `test_api_account.py`)
plus the Dart ones. Among them, §6's central promise checked rather than
asserted: a transaction is recorded, the reporting currency is set,
changed and cleared, and the transaction's amount and currency are read
back unchanged — which they are, because nothing in the write path reads
that column.

**Not run on PostgreSQL.** Nothing in this phase is dialect-dependent —
one additive Django column and no engine SQL — but that is reasoning, not
a measurement. Dispatch `ci.yml` if you want the fact.

---

## One risk fixed rather than listed

`tools/` was going to be an outstanding risk: the generators lived in a
scratch directory, so the gates would catch a hand-edit but anybody
adding a currency would have had to re-derive the generator from its own
output.

Fixing it found a second problem. The scripts were **one-shot
migrations**, not generators: they patched the five-currency file against
an anchor that no longer existed, so they could never run twice — and
`tools/README.md` said *regenerate* over a script that could not. Both
Dart tables now carry explicit `GENERATED` regions, the scripts replace
only what is between the markers, and running either twice is a verified
no-op.

---

## Review order

1. `docs/RELEASE_2_PHASE_L.md` §2 — the TZS conflict and the owner's
   answer. Everything rests on it.
2. §8 of the same report — the six things this does not do.
3. `src/lifepilot/currencies.py` — the catalogue and `TZS_DEPARTS`, then
   `get()`'s unknown-code behaviour and the reasoning on it.
4. `src/lifepilot/countries.py` — the country table and why a dial code is
   in a financial engine at all.
5. `tests/test_countries.py` — the three gates.
6. `tools/README.md` — the rule the generators keep.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

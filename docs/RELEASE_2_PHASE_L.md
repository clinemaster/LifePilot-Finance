# Release 2, Phase L — Global multi-currency support

The global-currency directive. This is §14's report: what was inspected,
what was built, what it was measured to do, and what it does **not** do.

Every section is built. §7 is satisfied by work that predates this phase
rather than by anything in it; what remains outstanding is in §8 below,
with reasons.

---

## 1. What the inspection found (§14)

Two findings shaped everything else.

**The directive's subject is not on `main`.** §4 (My Accounts), §5
(exchange rates), §7 (statements), §9 (opening balances, assets,
liabilities), §10 (balanced accounting entries) and §12 (ledger entries)
all presuppose Release 2 Phases I, J and K — and on `main`,
`positions.py`, `exchange.py` and `statements.py` do not exist. This work
branches from `release-2/phase-k`.

**Most of §5–§7 and §9 was already built**, which cut the work
substantially:

| Asked for | Already there, on `release-2/phase-k` |
|---|---|
| Currency on every financial record (§12) | `currency` column on `transactions` + 10 tables |
| Per-currency precision (§8) | `Currency(code, symbol, decimal_digits)` |
| Rates with precision and history (§5, §12) | `exchange_rates`, append-only, effective-dated |
| Rate stored adequately (§12) | an **integer pair**, self-describing scale |
| Originals never overwritten (§3, §5, §9) | *a rate never reaches a journal line* — conversion at read time only |
| Unconverted balances identified (§5, §7) | `unconvertible`, with `combined` withheld |
| Country and currency separate (§2) | `User.country` and `User.preferred_currency`, separate columns |
| A currency catalogue endpoint (§11) | `GET /currencies/` |
| Incompatible operations prevented (§4) | `services._post` refuses a cross-currency entry |

So this phase is mostly about §1, §2, §8 and §11: the catalogues, the
country map, ISO minor units, and controls a person can actually use.

### Where a currency was hardcoded

- `currencies.SUPPORTED` — **five** currencies.
- `Country.supported` in Dart — **five** countries.
- `Currency.supported` in `money.dart` — the same five, by hand.
- `assistant.py` — a private symbol table of five.
- `voice.py` — spoken currency words. **Left alone**: that is a
  vocabulary, not a definition. You cannot generate *"shilingi"* from an
  ISO code, and §12's concern is duplicate definitions.
- **Thirteen** hand-rolled `_currencyFor` loops across the Flutter
  features, each walking the list and falling back to `Currency.tzs`.
- **Seven** dropdowns rendering a whole catalogue.

---

## 2. The conflict in the directive, and who settled it

> §8: TZS: 2 decimal places for supported monetary calculations.

ISO 4217 agrees — TZS officially has two minor units. **This product
deliberately has nought**, and `transactions.amount_cents` holds minor
units, so `12500` means **TSh 12,500**.

Changing the digit count makes that same stored integer mean **TSh
125.00**: every transaction, budget, goal, opening balance and journal
line in every Tanzanian ledger out by a factor of a hundred, with nothing
in the system able to say which reading a given row was written under.

That collides with three other clauses of the same directive — §3
(*preserve the original transaction amount*), §9 (*not by destroying the
original balance*), §12 (*without changing their monetary values*) — and
with acceptance criterion 4.

**The owner was asked rather than guessed**, and chose to keep TZS at 0
and adopt ISO digits for every other currency. No migration, no stored
integer changes meaning. `currencies.TZS_DEPARTS` records the departure
beside the table, and `tests/test_countries.py` pins it with the
reasoning.

---

## 3. What was built

| § | Work |
|---|---|
| §1, §8 | `currencies.py` carries all **155** ISO 4217 currencies with ISO minor units — 17 zero-digit, 7 three-digit, 131 two-digit |
| §2 | New `src/lifepilot/countries.py`: **184** countries, each with a dial code and a suggested currency |
| §3 | Currency selection on the transaction form, seeded from the record and re-parsing the amount when it changes |
| §6 | `User.reporting_currency` (migration `0005`), the API field, and the app persisting it |
| §9 | The position forms' currency control, made searchable |
| §11 | Searchable **currency** and **country** pickers, replacing seven dropdowns |
| §12 | Thirteen duplicate lookups collapsed into `Currency.byCode`; the assistant's symbol table reads the catalogue |
| §14 | `tools/` — the two generators, repeatable, with the rule they keep written beside them |
| §5 | `backend/lifepilot_api/rates.py` — the **seventh** provider seam, plus `rate_source` on every rate and `POST /position/rates/fetch/` |
| §10 | `positions.FX_CLEARING`, `exchange_lines`, `services.record_currency_exchange`, `POST /position/exchange/` — schema **v20** — and `/position/exchange` in the app, with the mock posting the same two entries |

### Both catalogues are generated, and held equal by gates

`currencies.py` and `countries.py` are the authority; `money.dart` and
`core/geo/country.dart` are rendered from them.
`tests/test_countries.py` reads the Dart files and fails on any drift —
in **both** directions, and separately for the country-to-currency map,
because a dial code drifting is cosmetic where a wrong suggested currency
pre-fills somebody's ledger with the wrong unit on the first screen they
ever see.

That is `test_api_categories.py`'s arrangement, which `money.dart` had
already stated the reason for: *a currency the client can select and the
server rejects, or the reverse, is a bug nobody sees until a user hits
it.*

### `Country` moved into `core/`

From `features/onboarding/domain/` to `core/geo/`. It is generated
app-wide data now — the settings screens read it and `CountryField` is a
design-system control, so `core/` importing a feature for it would have
been a layering violation. `Currency` has lived in `core/money/` all
along for the same reason.

### A catalogue is not a menu

`Currency.supported` and `Country.supported` are sorted **by code**,
which is what lets a test catch a duplicate row the generator emitted
twice — and is not an order anybody should scroll, since it puts AED
first and TZS between TRY and UAH. `Currency.offered` and
`Country.offered` are the order a person sees: the launch set first, then
sorted. The pickers default to `offered`; the gates read `supported`.

---

## 3a. §5: live retrieval, and the six clauses already built

Six of §5's seven clauses have existed since Phase J. `exchange_rates` is
append-only and effective-dated, so **history** and **historical
retrieval** are what the table *is*; `created_at` is the **timestamp**;
**manual entry** was the only way in. Phase L added `rate_source` for
**source identification** and the seam for **live retrieval**.

**Caching is the table, not a cache.** A fetched rate is written to
`exchange_rates` and every reader goes through *the newest rate for this
pair on or before this date* — so a second read on the same day costs no
network call, and a rate fetched in March is still what a March statement
converts at. A separate cache would be a second place a rate lives, and
the first thing to go out of step is the one nobody watches.

**The only provider shipped is `Manual`, and it fetches nothing.** It
refuses with `rate.fetch.unavailable`, whose sentence carries the way
forward: *record one yourself and it will be used*. §14 asks for no mock
rates in production and that is how it is kept — there is nothing to
configure `LIFEPILOT_RATE_PROVIDER` to. A guessed rate converts somebody's
net worth into a number nobody can check, which is the opposite of what
§5 asks for in the same breath as source identification.

The column is `rate_source` and not `source`, because `source` on that
table is the source **currency** — the USD in USD→TZS — and has been since
Phase J. The clumsier name costs less than two columns a reader has to
tell apart by context.

---

## 3b. §10: an exchange is two entries

Phase I's rule is that **an entry is single-currency**, enforced by
`services._post` against the chart: an entry debiting a shilling account
and crediting a dollar one would *balance* — the integers would match —
and mean nothing, because the two figures are not in the same unit.

An exchange is the one event that genuinely spans two currencies. So it
posts **two** entries bridged by a new equity account, `fx_clearing`, one
per currency:

```
TZS:  Cr CRDB current  2,700,000  /  Dr fx_clearing (TZS)  2,700,000
USD:  Dr Offshore          1,000  /  Cr fx_clearing (USD)      1,000
```

Each balances in its own currency, neither mixes a unit, and both carry
the same `exchange_of` — the first entry's own id, which is
self-describing and needs no sequence table. §10 asks for *one linked
financial event with balanced accounting entries*, and this is the only
arrangement that is both. **It needed no exception to a rule this product
already had**, which is the part worth noticing: the obvious shortcut was
to relax the single-currency check, and that would have let every future
caller post a meaningless entry.

Three consequences:

- **The principal is neither income nor expense** (§10's own emphasis),
  structurally: `fx_clearing` is equity, so neither half can reach an
  income statement however it is read — the same guarantee a transfer has.
- **A fee is a third entry**, an ordinary expense in the source account's
  currency, linked by the same group. So a group is two entries, or three.
  Folding it into either half would be an expense hiding inside equity.
- **The realised exchange difference is visible.** What the clearing
  account is left holding is offsetting balances in two currencies whose
  *values* differ by whatever the rate was, which is §7's *exchange
  differences must be handled consistently and transparently* rather than
  absorbing it into a balance where nobody would find it.

Two accounts in the same currency is refused with
`position.exchange.same_currency`, whose sentence says *record a transfer
instead* — that event already exists and needs no rate and no clearing
account.

`db.link_exchange` is the **only** update this product makes to a journal
entry, and it is narrow on purpose: one column, on a row written moments
earlier inside the same transaction, naming the group the caller just
created. Nothing else rewrites an entry and nothing may — a correction is
a reversal, which is a new entry.

---

## 3c. §10's screen, and the gap it uncovered

The form asks for **both amounts** rather than a rate, each in its own
account's currency — so a shilling field accepts no decimal point and a
dollar field does, which is the whole reason the two cannot share one
control. It says what will be recorded before the button: *two balanced
entries, one in each currency; neither counts as income or spending*, and
a different sentence when a fee is entered.

Two accounts in one currency is caught **on the screen** with the same
advice the server gives, because a round trip to be told what the screen
already knows is one nobody needed. The rule still lives on the server,
which is where a rule has to be.

**The mock posts the same two entries**, into the same kind of equity
clearing account, and `mock_position_repository_test.dart` holds that
both currencies still balance afterwards — the same question
`test_exchange_event.py` asks the server. A mock that stored a balance
here would let the screen be reviewed against arithmetic that cannot
ship, which is this project's standing rule for mocks.

### And the gap: `/position/rates` was unreachable

Adding a row to the position hub for the exchange turned up that
`Routes.positionRates` was referenced by **the router, and by tests, and
by nothing a person could tap**. Phase J built the exchange-rates screen,
tested it, swept it for layout and accessibility — and never put a way in.
So the rates every conversion depends on could be neither seen nor
recorded from the app since that phase shipped.

Both rows are on the hub now. It is worth noting how it was found: not by
a gate, because every gate this project has asks *is this screen
correct?* and none asks *can anybody get to it?*. The sweeps navigate by
route constant, which is exactly the thing that was present.

---

## 4. The bugs this found

**`currencies.get()` rendered an unknown code as Tanzanian shillings.**
A row genuinely stored in a currency this build had never heard of came
back wearing the shilling's symbol, and a reader has no way to tell *TSh
12,500* that is wrong from *TSh 12,500* that is right. Harmless-looking
at five currencies; a mislabelling hazard with real money behind it at
155. It now comes back **as itself** — the code as its own symbol, ISO's
modal two digits, no name. The amount may render with the wrong number of
decimals, which is visible and recoverable; wearing another currency's
symbol is neither.

The same fallback existed in **thirteen** Dart lookups, and a persistence
test *pinned the old behaviour*. That test now pins the new one, with the
reversal written down in it — the shape Phase K's dialect test had.

Two lookups deliberately keep their own code: `api_position_repository`
and `api_statements_repository` take the server's `currency_digits`, and
a digit count the server **sent** beats this build's guess for a code it
does not know. Two is a guess; `currency_digits` is a fact.

**Seven dropdowns would have rendered a whole catalogue.** Two currency
and one country found first; chasing a failing test found a fourth
(`preferences_screen`, the worst of them — the preferred currency is the
setting every form inherits); a broader grep found three more typed
`AppDropdown<String>` rather than `<Currency>`, which the first grep
could not see. There are now none left in `lib/`.

**The reporting currency was a setting in name only.** The app has let
somebody read a multi-currency position in one currency since Phase J,
and `ReportingCurrencyController.build()` returned `null` every time — so
the choice lasted exactly as long as the process did.

---

## 5. Consequences worth knowing

**The transaction form is taller.** §3's currency selector added a row,
which pushed the description below the fold — and in a lazy `ListView`
that means **absent from the widget tree**, not merely off screen (D391's
lesson, from a new direction). Four tests failed on it and now scroll.
The alternative was putting the currency beside the amount in a `Row`,
which keeps the height at the cost of two intrinsic children in one row —
the shape that overflows at 2.0× text in this codebase.

**The reporting-currency picker offers what the account holds**, plus
*each on its own*, rather than all 155. Converting a position into a
currency somebody holds nothing in is a question nobody asks, and the
rate for it is one nobody has recorded — §5's answer to a missing rate is
to disclose it, which is a poor thing to walk somebody into from a
picker. A currency already chosen stays on the list even if the account
no longer holds it, because a picker that cannot display its own value
re-picks for the user the moment they open it.

---

## 6. Migrations

Three, and every one is additive with a default that is already true of
every existing row.

```
accounts/0005_user_reporting_currency.py
    + User.reporting_currency  CharField(max_length=3, default="", blank=True)

audit/0013_phase_l_exchange_event.py
    ~ AuditEntry.event          one more name in the closed list

engine schema v20  (db._to_v20)
    + exchange_rates.rate_source   TEXT    NOT NULL DEFAULT ''
    + journal_entries.exchange_of  INTEGER NOT NULL DEFAULT 0
    + idx_entries_exchange
```

**v20's two defaults are each a true statement about the past.** Every
rate in the product was typed by somebody, so an empty `rate_source` is
not a gap; and no entry written before this phase was part of an
exchange, so zero is right for all of them. Neither needs a backfill.

Both `ALTER`s are **guarded by `table_columns`**, because the runner
stamps a version only after a step commits — so an interrupted migration
is retried rather than skipped, and a bare `ADD COLUMN` on the retry
fails with *duplicate column* and leaves the database stuck at 19. That
is the idiom `_to_v9` wrote down, and the first draft of v20 ignored it:
`tests/test_migrations.py`'s *the step survives being retried* caught it.

The audit migration was **generated** rather than hand-written. The first
attempt was by hand and `makemigrations --check` — held as a test since
Stage 16, because a check nobody runs is not a check — caught that it did
not match the field Django would have produced.

**The default is empty, and that is the whole of its safety.** Every
account that exists today reads each currency on its own, and an empty
string is what says so. Defaulting to `"TZS"` would have switched every
one of them into converted reporting on the day it ran — the opposite of
§12's *existing users must retain their current configuration*. No
backfill, because the default is already right for every row.

**No engine migration was needed for the catalogues.** The currency
columns §12 asks for have existed since v12–v18; widening the catalogue
behind `currencies.get`, `is_supported` and `normalize` reached all 113
call sites without touching the schema, which is the dividend of those
three functions being the only way in. v20 exists for §5 and §10, not for
§1.

---

## 7. Tests

| | |
|---|---|
| `tests/test_countries.py` | **65 new** — the two catalogues as tables of cases, plus three gates holding the Dart tables equal to the engine's |
| `tests/test_api_account.py` | **6 new** — §6, including that changing the reporting currency modifies no stored record |
| `mobile/test/money_test.dart` | `offered` versus `supported`, and that the catalogue is sorted |
| `mobile/test/persistence/` | the reporting currency survives a relaunch, clears, and reads as *each on its own* for a profile written before this phase |
| `mobile/test/onboarding/` | the country list's two orderings |

Measured:

```
pytest                       3708 passed, 23 skipped   (before this phase: 3597)
flutter test --exclude-tags golden      3960 passed
flutter analyze                         No issues found
```

§5 adds `tests/test_rates.py` (12), §10 `tests/test_exchange_event.py`
(24) and six more in `mock_position_repository_test.dart`. The one worth reading is
`TestTheEndpoint::test_both_currencies_still_balance_afterwards`: it
records an exchange **with a fee** and then asks the server's own
`reconcile` endpoint whether the ledger agrees with itself. That is the
check the two-entry design exists to pass, asked the way a reviewer would
ask it.

---

## 8. What this does **not** do

1. **No live rate provider exists to configure.** The seam is built and
   the default refuses with advice, which is §14's instruction rather than
   a shortfall — but it does mean *live retrieval* is a capability this
   product can accept rather than one it performs.
2. **§7's statement conversion is Phase J and K's work, not this
   phase's.** It is present and tested; nothing here extended it. What a
   wider catalogue changes is only which currencies can appear.
3. **The app never syncs the profile to the server.** `PATCH /account/`
   exists and is tested, and no client calls it — the country, preferred
   currency and language are all local-only, and `reporting_currency` now
   matches its siblings. Pre-existing and not introduced here, but it
   means §6 persists on the device rather than across devices.
4. **Formatting is not localised beyond the currency.** §8's thousands
   separators, decimal separators and negative-number conventions follow
   the app's existing formatter, which is not locale-aware. The currency's
   **digits** are honoured everywhere, which is the half that changes a
   figure's value rather than its appearance.
5. **155, not every code ISO has ever issued.** Historical and fund codes
   (`XAU`, `CLF`, withdrawn currencies) are out. The test asserts a floor
   rather than an exact number, so adding one is a table edit and a
   regeneration.
6. **The app has no reporting-currency picker.** The server takes
   `?currency=`, converts at the rate recorded for the date, and names any
   currency it could not convert; `StatementRequest.currency` carries it
   and `ApiStatementsRepository` sends it — so the contract is whole and
   nothing in the app sets it. The reason is reviewability: the mock holds
   one currency, so a picker would be a control nobody could exercise in
   the build this product is designed in, which this project treats as
   worse than an absence. (`reportIn` was written and then deleted for
   exactly this reason, along with `StatementPeriod.isInProgress`, which
   nothing read.)
7. **A currency with no rate has no combined total**, which is §8's own
   instruction rather than a shortfall: it is **disclosed** and left out
   rather than converted at a guess. The consequence worth stating is that
   such an account has no single-currency statement at all — only a
   per-currency one and a note saying why.
8. **No golden screenshots**, by project convention: font hinting differs
   between machines, so they are tagged `golden` and excluded from CI. The
   portable substitute is the layout sweep — three widths × three text
   scales, which `/position/exchange` now goes through.

---

## 9. Outstanding risks

- ~~The generators are not in the repository.~~ **Fixed during this
  phase**, and the fixing found a second problem worth recording: the
  first versions were *one-shot migrations* rather than generators — they
  patched the five-currency file against an anchor that no longer exists,
  so they could never run twice, and `tools/README.md` said *regenerate*
  over a script that could not. Both Dart tables now carry explicit
  `GENERATED` regions, `tools/generate_dart_*.py` replace only what is
  between the markers, and running either twice is a verified no-op.
- **An unknown currency renders with two decimals.** Honest, and still a
  guess: a JPY-like code this build has never heard of shows a decimal
  point it should not have. The code is right, which is the half that
  matters.
- **184 countries, hand-written.** Every suggested currency is checked to
  be in the catalogue and the table is checked to be sorted, but nothing
  verifies that *Senegal uses XOF* beyond review. Sixteen spot-checks are
  pinned, including every example the directive names.

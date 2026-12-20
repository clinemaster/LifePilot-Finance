# Release 2, Phase I — Financial Position Management

Where somebody stands: what they own, what they owe, and the double-entry
books behind both. Schema **v17**, seven engine tables, fourteen endpoints,
four screens.

**Phase 1 only.** Ordinary income and expense transactions still do not post
to this ledger, and there is no Statement of Financial Position report or
export. Both are deliberately out of scope — see §13 at the bottom, which is
the list of things this phase was asked *not* to do and did not do.

---

## 1. The decision the brief made mandatory

> *Support both user-entered opening balances and automatic balance updates
> via later transactions. Opening balances must have an effective date and
> must not be treated as income or expenses.*

Both halves are honoured by the same mechanism, and the second half is what
decides the shape of the first.

An opening balance is a **balanced journal entry** against an equity account
(`opening_balances`), not a transaction. So:

- it never reaches `reports.py`, because every statement there reads
  `transactions` and nothing in this phase writes one;
- it carries an **effective date** of its own, which is the day the figure was
  true rather than the day it was typed;
- a later transaction can move the same balance without contradiction,
  because a balance is **derived by summing journal lines** and is not a
  column anybody writes.

That last point is the architectural decision worth stating plainly:

> **There is no `current_balance` column, and there must never be one.**

`db.ledger_balances` sums the lines. A stored balance would be a second
source of truth that Phase 2's automatic posting would have to keep in step
with, and the first thing to go out of step is the one nobody is watching.
Fifteen years of savings recorded as an opening balance is fifteen years of
savings, not fifteen years of income — and it is that way because of where the
row goes, not because of a flag on it.

## 2. No second account system

> *Do not create duplicate models or competing financial account systems.*

The assessment this started from, and what it found:

| Already existed | What it is | Reused how |
|---|---|---|
| `transactions` | money that moved | untouched; nothing in this phase writes one |
| `savings_goals` | money set aside toward something | untouched; a goal is an intention, an account is a holding |
| `categories` | how spending is classified | **not** reused for assets or debts — see below |
| `currencies` + `Money` | Rule 2's value type | reused exactly, both sides of the wire |
| `refusals` / `wording` | one rule, worded twice | nineteen new codes, both languages |
| `audit.trail` | what happened to somebody's records | ten new events |
| `documents` (wallet) | scans somebody keeps | reused: an asset points at one, and does not copy it |
| `idempotency_key` | how a write is made safe to repeat | the convention, not a new one |

The one place a shared taxonomy was **rejected**: an asset's category is not a
spending category. They overlap by one id (`other`) and by nothing else, and a
plot of land filed under a spending taxonomy would appear in a category picker
the day somebody added a rule for it. `db.CATEGORY_HOLDERS_UNRELATED` names
`assets` and `liabilities` so `tests/test_categories_custom.py` — which reads
`db.py`'s own `CREATE TABLE` statements and fails on a table nobody classified
— does not have to guess.

A supporting document is **pointed at, never copied**: `asset_documents` holds
`(asset_id, document_id)` and the bytes stay in the wallet, where the custody
rules already are. That is the one cross-runner read in this feature
(`_document_of` in `backend/api/positions.py`), and it checks the document
belongs to the same account before the link is written — there is no foreign
key that could do it, because the two runners never touch each other's tables.

## 3. Where it lives

A financial position is a **financial record that computes figures**, holds no
bytes and needs no custody — so by decision D67's own test it belongs behind
the engine's migration runner and not in the ORM. `recurring_schedules` (v12)
set that precedent and this follows it: seven tables in `db.py`, no Django
model, and three things for nothing — the CLI could grow these commands
without new plumbing, `tests/test_isolation.py` covers every new function by
walking the engine with `inspect`, and Rule 3 is not strained.

```
src/lifepilot/positions.py     the rules: classifications, balance, restatement
src/lifepilot/services.py      orchestration: validate, post, read back
src/lifepilot/db.py            v17 — seven tables and their SQL
backend/api/positions.py       fourteen endpoints, the payload shapes
mobile/lib/features/position/  four screens over two repositories
```

`positions.py` imports no database, no framework and no clock, so every rule
in it is tested as a table of cases the way `wallet/expiry.py` is —
`tests/test_positions.py` is 79 of them.

## 4. Schema v17

Seven tables, all new, every column defaulted where a default is meaningful
(Rule 4). **Nothing existing is touched**: no column is added to
`transactions`, and a database that has run this migration behaves exactly like
one that has not until somebody records their first account.

| Table | What one row is |
|---|---|
| `ledger_accounts` | one account in the chart: a name, a classification, a currency, and `system_key` for the engine's own |
| `journal_entries` | one posting: an effective date, a source, a reference, a memo, and what it reverses |
| `journal_lines` | one side of one posting: a ledger account, a debit, a credit |
| `financial_accounts` | cash, bank, mobile money, savings, investment, other |
| `assets` | land, a building, a vehicle, equipment, a cash equivalent, other |
| `liabilities` | a loan, a mortgage, vehicle finance, a card, other |
| `asset_documents` | an asset and a wallet document, pointed at rather than copied |

Two things about the shape:

- **`journal_lines` carries no `user_id`.** It is owned *through* its entry, and
  `db.journal_lines_of` joins to `journal_entries` to scope it — a query by
  `entry_id` alone would hand another account's lines to anybody who guessed an
  id. `OWNED_THROUGH` records that so `tests/test_ownership.py`'s purge walk and
  the data-rights export both reach it.
- **A balance is never stored.** See §1.

## 5. Double entry, and what makes it provable

`positions.balanced` is called in exactly one place — `services._post`, the only
function that writes a line — and it refuses four distinct ways: an entry with
no lines, a line that is both a debit and a credit, a line that is neither, and
sides that do not sum to each other. Assets increase on debit; liabilities and
equity on credit (`INCREASES_ON_DEBIT`).

Three operations and nothing else produce a line:

- an **opening balance** debits the record and credits `opening_balances`
  (a liability is the mirror of that);
- a **restatement** — a valuation, or an adjustment to what is left to pay —
  posts the **difference** against `revaluations`, never the figure. Posting the
  whole new value would double the asset, and the history would show a plot of
  land bought twice;
- a **reversal** posts the mirror image of an entry and keeps both.

`assets = liabilities + net worth` is checked per currency and travels on the
wire as `balances`. **It is a comparison, not an assertion**, and that
distinction cost two defects to learn:

- the first version of the Dart mock's half of it read
  `assets - liabilities == assets - liabilities`, which is true for every input
  there is. A check that cannot fail is worse than no check, because the screen
  says *balanced* over a ledger that is not. The server's half
  (`positions.equation_holds`) was always a comparison, and
  `tests/test_positions.py` drives it with an unbalanced ledger so it can be
  seen coming out false;
- the fix then summed the equity side **unsigned**, so every ledger holding a
  debt came out of balance — the hub showed *these figures do not balance*
  under figures that were right. An asset's opening credits equity and a
  debt's opening debits it; the sign is the whole of it.

`mobile/test/position/mock_position_repository_test.dart` and
`mobile/test/position/position_screens_test.dart` now hold both halves — the
figures, *and* the absence of the warning.

## 6. Multi-currency without an exchange rate

> *Handle multiple currencies without incorrectly combining different
> currency values.*

**One entry is single-currency**, refused otherwise (`position.currency.mixed`),
and there is one equity account per currency — so a shilling opening balance and
a dollar one can never meet in the same account. Totals are a **list**, one row
per currency, which is Rule 2 as written. Nothing in this phase converts
anything, and no screen shows a combined net worth, because the honest combined
figure needs a rate this product does not have.

## 7. Correcting a figure, and the field that is not there

> *Allow balance updates while preserving historical information.*

An edit form has **no amount field at all**. That absence is the mechanism, not
an oversight: a text field there would overwrite the figure and the evidence
with it. What it offers instead is **Revalue** / **Adjust**, which posts the
difference and leaves the earlier entry standing where the history screen shows
it.

`PositionRepository` is the same rule expressed as an interface: there is no
`setBalance` and no `postEntry`, and `test/position/architecture_test.dart`
fails the build if either appears. §7 asks for corrections to be auditable, and
the way to make that true is to offer no unauditable alternative.

An **account's** balance is not restatable in this phase at all. It moves when
money moves, which is Phase 2's job; a button that wrote one by hand would be
the shortcut this design exists to refuse.

## 8. Setting up, and being allowed not to finish

> *Users must be able to skip optional categories and complete setup later.*

Four steps — accounts, what is owned, what is owed, and what that leaves. Every
step can be skipped, nothing blocks the next one, and **each step writes
immediately** through the same forms the lists use. A wizard holding four
screens of input would lose all of it to a backgrounded app and would need a
second code path for the same records, which is how two paths end up
disagreeing.

A record created and skipped is a real record with **no balance** — which is a
useful thing to have, and is not the same as a balance of zero. The screens say
*no balance yet* rather than *TSh 0*, the hub counts them so the flow is
re-entered rather than restarted, and `POST /position/opening-balance/` is how
the figure arrives afterwards. A record that already has one is refused, with
the adjustment named as the thing to do instead.

## 9. The API

Fourteen endpoints under `/api/v1/position/`, every one of them scoped to
`request.user` through the engine's required-keyword owner (Rule 5).

| | |
|---|---|
| `GET position/` | the whole position: totals per currency, the three lists, possible duplicates |
| `GET position/history/` | the audit history, paged by offset |
| `GET position/kinds/` | the ids a form may send, named in the reader's language |
| `POST position/opening-balance/` | give a skipped record its figure |
| `GET/POST position/accounts/`, `GET/PATCH position/accounts/{id}/` | |
| `GET/POST position/assets/`, `GET/PATCH position/assets/{id}/` | |
| `POST position/assets/{id}/valuation/` | restate what it is worth |
| `POST/DELETE position/assets/{id}/documents/` | point at a scan, or stop |
| `GET/POST position/liabilities/`, `GET/PATCH position/liabilities/{id}/` | |
| `POST position/liabilities/{id}/adjustment/` | restate what is left to pay |
| `POST position/entries/{id}/reversal/` | undo by posting the opposite |

Every amount takes Rule 2's shape — `{amount_minor, currency, currency_digits}`
— and an interest rate is **basis points** (`interest_rate_bp`: 15.5% is 1550),
because a rate is the one figure on a loan that would have reintroduced a float.

**A system account's name is worded at the edge.** Its `name` column holds its
key, because the engine has no reader to word it for, so `_line_name` turns
`opening_balances` into *Opening balances* / *Salio za kuanzia*. Sending the
column through was live for one commit and the history screen showed the key —
in both languages, since a key is in neither. No refusal gate and no language
sweep looks at a field that is neither a refusal nor a declared label, which is
why `tests/test_api_positions.py` now has a test of its own for it.

## 10. The app

```
position_screen.dart        the hub: net worth, the two sides, what is unfinished
position_lists.dart         My Accounts / My Assets / My Liabilities, and the history
position_form_screen.dart   one form for the three kinds, and for correcting one
position_setup_screen.dart  §7's four steps
```

The hub and the three lists are **destinations** and keep the bottom bar —
*where do I stand* is a question people ask again. The forms, the setup flow and
the history are **errands** and cover it. No path in `routes.dart` changed
shape, and `/position/accounts/new` is declared before `/position/accounts/:id/edit`
for the reason every other `new` route is.

Two repositories, as every feature has: `api_position_repository.dart` does
translation only, and `mock_position_repository.dart` **keeps a real ledger** —
double entry, the same balanced-entry rule, a restatement that posts the
difference — so a screen reviewed in a build with no backend is reviewed against
the arithmetic that ships. It takes the `readsFail` callback, so *Break every
read* reaches every list here (R72).

## 11. What the tests cover

| Suite | |
|---|---|
| `tests/test_positions.py` | 79 — the pure rules, as tables of cases |
| `tests/test_api_positions.py` | 51 — the endpoints, the refusals, both languages, cross-account isolation, and twenty-one unauthenticated calls |
| `test/position/domain_test.dart` | 14 — what the app decides, which is almost nothing |
| `test/position/mock_position_repository_test.dart` | 23 — the mock against the server's answers |
| `test/position/api_position_repository_test.dart` | 20 — the wire, with the fixtures `tests/test_app_contract.py` holds to the payload |
| `test/position/position_screens_test.dart` | 21 — the screens, in both languages |
| `test/position/layout_test.dart` | 111 — three widths × three text scales, plus Kiswahili |
| `test/position/architecture_test.dart` | 8 — the absences that are the design |

Plus the existing gates, which were extended rather than exempted:
`test_isolation.py` (two accounts, the engine walked with `inspect`),
`test_ownership.py` (every new table in the purge), `test_api_refusals.py` (all
nineteen codes reach the edge), `test_api_language.py` (every write endpoint
refuses in both languages), `test_audit.py` (ten events, each written and each
with a sentence in the app), `test_migrations.py` (the seven tables, reached from a
database built by an earlier version, starting empty, with nothing a report
reads touched), `test_app_contract.py` (ten new fixtures compared
against real payloads), `router_test.dart`, `sweep_coverage_test.dart`,
`form_defaults_test.dart`, `screen_accessibility_test.dart`,
`translations_test.dart`, `mock_coverage_test.dart`, `broken_reads_test.dart`.

**Three defects this feature's own tests found in it**, each noted above where
it belongs: the mock refusing every record dated *today* (it compared a
timestamp against a date, where the wire carries a date); the history showing
`opening_balances` to a reader; and `balances` reading false for every ledger
holding a debt. A fourth was found by a gate that already existed —
`router_test.dart`'s regex missed a two-line route declaration, which was a hole
in the gate rather than in this feature, and is now widened.

## 12. What this phase deliberately did not do

- **No automatic posting of income and expenses.** Nothing in this feature
  writes a transaction, and `architecture_test.dart` fails the build on a call
  into the transactions feature from this one.
- **No Statement of Financial Position report, and no export of one.**
  `GET /position/` is the data a screen needs; it is not a statement.
- **No exchange rates.** See §6.
- **No change to any existing figure.** No report, budget, goal or dashboard
  number moves by a shilling: the only thing added to the existing schema is
  seven tables nothing else reads.

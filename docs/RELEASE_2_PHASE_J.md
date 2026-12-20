# Release 2, Phase J — Automatic Financial Tracking and Historical Balances

Phase 2 of the Financial Position directive. Phase I built a ledger that
only opening balances and valuations could reach; this connects the
transactions people actually record to it, and makes the position
readable as it was on any past date.

Schema **v18** — four columns and one table, all additive. Three new
endpoints and two new parameters on an existing one. 103 new tests.

The app records against an account, reads the position as it was, checks
the books and keeps exchange rates. §13 is what is still not done.

---

## 1. The column that had to exist

§3 asks for an expense to *"decrease the selected cash or financial
account"*, and nothing could: a transaction said **what** moved and never
**where from**.

`transactions.account` looks like the answer and is not. It is a free-text
statement label with a default of `'default'` — the field a CSV import
puts the file's name in — and it has no relationship to
`financial_accounts` at all. That discovery is what shaped the whole
phase: §3 is not a rule to add, it is a column to add first.

So v18 puts four on `transactions`:

| Column | What it says |
|---|---|
| `financial_account_id` | which account the money moved through; **0 means nobody said** |
| `counterpart_kind` | what was on the other side: `account`, `liability`, `asset`, or nothing |
| `counterpart_id` | which one |
| `interest_minor` | the interest part of a loan repayment |

Zero and the empty string are the truth about every row written before
this phase, which is what makes the migration additive **in meaning** as
well as in schema — v13's and v16's test. A row that says nobody named an
account is not posted and `services.posting_state` says so, rather than
leaving a reader to infer it from a missing entry.

## 2. The event is derived, never stored

There is no `event` column, and that is the decision the rest rests on.

`services.kind_of` has always said *"the sign is the type. Storing a
separate type column would create a second source of truth that could
contradict the amount, and the contradiction would be invisible until a
total came out wrong."* `positions.event_for` is that rule carried one
step further: the **sign** says which way the money went, the
**counterpart** says what was on the other side, and between them there is
exactly one of §3's seven events.

| sign | counterpart | event |
|---|---|---|
| in | — | income |
| out | — | expense |
| either | account | transfer |
| in | liability | loan disbursement |
| out | liability | loan repayment |
| out | asset | asset purchase |
| in | asset | asset sale |

All eight combinations of the two are either an event or deliberately
absent, and the two absences are the same absence: an asset bought with
money coming *in* is not a thing that happens.

An `event` column could say *loan repayment* on a row whose counterpart is
an asset, and nothing would notice.

## 3. The accounting, event by event

`positions.py` gained `INCOME` and `EXPENSE` — the two classifications
Phase I left out under a note saying *"a classification nothing can post
to would be a declared thing nothing reads… adding the other two is
additive, in the phase that earns them."* This is that phase.

**Expense sits with asset in `INCREASES_ON_DEBIT`**, which is the pairing
people misremember: spending money is `Dr Expense / Cr Cash`, so the
expense side has to be the debit side for the entry to balance against an
asset that fell.

| Event | Lines |
|---|---|
| Income | `Dr Account / Cr Income:category` |
| Expense | `Dr Expense:category / Cr Account` |
| Transfer | `Dr Destination / Cr Source` — neither side a result |
| Loan disbursement | `Dr Account / Cr Liability` — **not income** |
| Loan repayment | `Dr Liability (principal) / Dr Expense (interest) / Cr Account (total)` |
| Asset purchase | `Dr Asset / Cr Account` — **not an expense** |
| Asset sale | `Dr Account (proceeds) / Cr Asset (carrying) / Dr Loss or Cr Gain` |

Three of these are the directive's own emphases, and each is wrong in a
way that looks right:

- **Borrowed money is not income.** A million more in the bank and a
  million more owed leaves net worth exactly where it was. Recorded as
  income it inflates a month's earnings and a savings rate and leaves the
  loan invisible.
- **A principal repayment is not an expense.** Paying 240,000 of which
  40,000 is interest leaves somebody 240,000 poorer in cash, 200,000 less
  in debt and 40,000 worse off — and only the last is an expense. Post it
  all as an expense and the debt never falls; post it all against the debt
  and the interest disappears. That is why the repayment is the one event
  with three lines.
- **Buying something is not spending it.** A month in which somebody
  bought a car is not a month in which they spent its price.

**The cost basis exists whenever the asset was recorded here.** A sale
measures the proceeds against the ledger's own carrying amount for the
asset, which is why §3's *"where the required cost-basis information
exists"* never has to be guessed at — and why selling a vehicle revalued
from 20,000,000 to 17,000,000 for 17,000,000 is neither a gain nor a loss.
`gain_on_disposal` and `loss_on_disposal` are the two accounts the
difference lands in, kept apart so a reader asking *did I sell anything at
a loss* does not have to read the sign of a figure.

**One account per category per currency** — `income:salary`,
`expense:food` — created on first use the way the equity accounts are. The
alternative was a single income account with the category in a line memo,
and a chart of accounts that cannot be read by category is not a chart of
accounts.

## 4. The equation grew two terms

```
assets = liabilities + equity + income - expense
```

Nothing in this product closes a period, so a year's result sits in its
own accounts rather than having been folded into equity — and the
equation has to carry it explicitly, or every ledger that has ever posted
a transaction would read as out of balance. `equation_holds` takes both
and defaults them to zero, so a Phase I caller asking the Phase I question
still gets the Phase I answer.

## 5. Reports had a hole the size of the feature

This is the finding the phase's own smoke test produced, and it took two
attempts to fix.

§3 says four things that are one thing: a transfer is *not income or
expense*, loan proceeds are *not income*, principal repayments *must not
be classified as expenses*, and buying an asset converts money rather than
spending it. `reports.py` reads `transactions`, and the only thing
standing between it and those four was
`exclude_categories=("transfers",)`.

**`transfers` is not in the category catalogue.** It is an id the seeded
import rules match descriptions under (`categorize.py`), so a CSV import
produced it and nothing else could: `services._valid_category` refuses it
from a hand-entered row, because `categories.for_kind` has never offered
it. So every transfer somebody recorded in the app was filed under an
ordinary category and counted on **both sides** of their month.

The first fix excluded transfers by counterpart. The smoke test then
showed the rest of the hole immediately — a loan of a million shillings
read as a million of income, which is the single thing the directive is
most explicit about.

So the clause is positive rather than a list of exclusions:

```python
_EARNED_OR_SPENT = f" AND counterpart_kind = '{positions.NO_COUNTERPART}'"
```

An empty counterpart is ordinary income or an ordinary expense, and
nothing else belongs in a report. It is spelled at all ten statements
beside `_COUNTED`, and `tests/test_transaction_status.py` counts both so a
report added later without it fails the build.

**No existing figure moves**, because nothing wrote `counterpart_kind`
before v18.

## 6. Reading the position as it was

§5, and it cost one `WHERE` clause.

`db.ledger_balances(as_of=…)` counts only entries whose **effective date**
is on or before the date asked for. That is the dividend of Phase I's
decision that a balance is a history added up: there is no snapshot to
invalidate, no recomputation to trigger, and no second code path that
could disagree with the first.

- A transaction recorded in June for a May date moves May and not April.
- One recorded in June for June does not move March at all.
- `posted_at` is deliberately **not** what it filters on: when an entry was
  typed is an audit fact, and when it took effect is the financial one.

**A record that did not exist yet is named rather than hidden.**
`opened_after` lists accounts opened after the reading's date, and they
stay in the response with a balance of nothing — §6 asks for a limitation
to be disclosed instead of invented, and a reader who sees an account at
zero knows more than one who sees a shorter list.

## 7. Reconciliation writes nothing

§7 asks for an imbalance to be *"investigated instead of silently
adjusted"*, so `GET /position/reconcile/` finds and reports, and there is
no `POST` beside it and no `fix` parameter. **The absence is the
feature**, and `tests/test_api_posting.py` asserts the 405.

A reconciliation that could fix what it found would be the most dangerous
code in this product: the one legitimate reason this ledger disagrees with
itself is a defect, and a defect papered over with a balancing entry is
one nobody will ever find.

Five checks, and the last two are the ones worth having. The first three —
every entry balances, every line's account exists, the equation holds —
are invariants the posting code already enforces, so the value of checking
them is being able to say so. `unposted_transactions` and
`doubled_transactions` are about the **relationship** between two tables,
which nothing enforces and everything depends on: they are what a crashed
worker, a restored backup or a broken idempotency guard looks like.

## 8. Exchange rates, and where they are not

§8 reverses a Phase I sentence — *"there are no exchange rates anywhere in
this product"* — and the reversal is narrower than it looks, because of
**where** the rates are:

> A rate never reaches a journal line.

The books stay in the currency the money was actually in. `services._post`
still refuses a cross-currency entry, and an expense in dollars from a
shilling account is refused with `position.account.currency` rather than
converted. A conversion happens above the books, at the moment somebody
reads a figure, and carries the rate and the date it used.

**A rate is a pair of integers**, each in its own currency's minor unit: *1
USD = 2,550 TZS* is `from_minor: 100, to_minor: 2550`. Rule 2 applied to
something that is not money, and better than a scaled decimal for three
reasons — no scale for a reader to agree on, no special case for a
currency with no subunit, and it is exactly what a bureau's board says, so
it can be checked against the thing the person was told.

**Appended, never updated.** A rate is a fact about a date, so correcting
one means recording the right one for that date and both stay. A
historical position converts at the rate that was **in force then**, which
is §5 applied to §8: a March report must not move because of a June rate.

**A missing rate is disclosed, never raised.** `unconvertible` names the
pair and `combined` is withheld — §8's *avoid combining different
currencies without conversion*. A refusal there would make a whole
position unreadable because one currency in it had no rate, and the
refusal code written for it was deleted for having no honest call site.

Rounding is **half away from zero on the magnitude**, stated rather than
inherited, so a converted debit and the credit mirroring it are the same
size. `tests/test_exchange.py` holds that converting and converting back
does not always return the original — a property of exchange rates rather
than a defect, and the honest thing is to say so.

## 9. `with conn:` nests now

§4 asks that a transaction and its entries be written together. They could
not be: `dialect.Connection.__exit__` committed on every exit, so
`db.add_transaction`'s own `with conn:` committed the row and the block
around it had nothing left to roll back.

The context manager counts depth now — the outermost block commits or
rolls back, an inner one is a no-op — which is what every driver's nested
transaction support does. The single-block case, which is every existing
caller, is unchanged: depth goes one up and one down and the commit
happens where it used to.

So a refused posting takes its transaction back out with it, which
`tests/test_posting.py::test_a_refused_posting_leaves_no_transaction_behind`
holds. It failed before this change.

## 10. Idempotency is a read, not a flag

A retried request, a replayed offline queue and a client that lost the
response all arrive as *post this transaction*. The question *has it been
posted* is answered by looking for a standing entry under
`transaction:{id}` — no flag, no key, no window.

A flag could say *posted* over a ledger holding nothing, after a restore
or a bug, and the entries are the authority on whether they exist. It is
the same reason a balance is not stored.

An **edit** reverses what stood and posts what the record now says, in one
database transaction and unconditionally rather than by diffing — so there
is no field whose change somebody could forget to react to. A reader sees
three entries behind one transaction: what was posted, its reversal, and
what is posted now. That is exactly what happened, and it is §4's *"must
not create duplicate ledger entries"* and *"corrections must preserve an
audit trail"* satisfied by one gesture.

A **delete** reverses and keeps. A ledger that silently lost both entries
would be one in which the transaction never happened, and somebody
reconciling against a bank statement would have nothing to find.

## 11. The app

### The mock's ledger was rebuilt, and that was the work

Phase I's mock keyed everything on a **reference**: one entry was one
record plus equity, and a balance was the sum of the entries mentioning
that record. Enough while the only things posting were opening balances
and valuations, which touch exactly one record each.

A **transfer** touches two accounts and neither is equity, and a loan
repayment touches three. A reference cannot name two records, so the model
could not express them — the mock had to become what the server is: a
chart of ledger accounts, entries made of explicit lines, balances summed
per account and signed by classification.

Three things fell out of it that a workaround would not have bought:

- the history screen shows the **real** account names, including the
  second account in a transfer, which the old model could not name at all;
- a reading as of a past date is the same sum with one more condition;
- and `reconcile` has something true to check.

`MockTransactionRepository` posts into it through **`PositionPostings`**,
a three-verb interface — `post`, `unpost`, `repost`. An interface rather
than a direct reference because one feature's mock reaching into another's
concrete class is how the wallet came to hold `StorageUsage` and the
recorder had to ask the wallet about its own uploads (risk R63). It has no
`setBalance` and no `postEntry`, for the reason `PositionRepository` has
neither.

So a reviewer with no backend records an expense and watches the account
balance move — which is what the server does, and what makes the position
screens worth reviewing at all.

### The form asks which account, and only then what else

One control in the ordinary case. **Which account?** appears the moment an
account exists, with *Not tracked* as a real answer and a sentence saying
what it means: *no account named, so this will not move any balance*.
**What was on the other side?** appears only once an account is chosen,
because there is nothing for a transfer to be *from* otherwise. The
**interest** field appears only on a repayment.

A form that showed all four at all times would ask a person recording
lunch to answer three questions about loans.

Each of the four events that is **not** earning or spending carries one
sentence saying what will be recorded — *recorded as money borrowed, it is
not income* — because each is wrong in a way that looks right. Ordinary
income and expense carry none: a note on every record teaches somebody to
stop reading the ones that matter.

### Three screens

**The hub** gained a date (*Today* / a date) above the figures rather than
below them — a reader who scrolled past it would be looking at March's net
worth believing it was today's — and a reporting-currency control, offered
only when there is more than one currency.

**Checking the books** reports and changes nothing. There is no *fix*
button and `positionReconcileNoFix` says why on the screen, which is the
half a person needs rather than a comment only a developer reads.

**Exchange rates** lists what has been recorded, as *US$ 1.00 = TSh 2,550*
with its date, and says that a rate is never changed.

### Two defects the app work surfaced

- **The account picker asserted on its own value.** An edit form opens
  before the position read returns, so the dropdown held an id its items
  did not contain and `AppDropdown` asserts on exactly that. The record's
  own account is now always in the list — D387's rule, which the category
  picker already states: *a form that cannot display the value a row holds
  re-files that row the moment somebody saves.*
- **Every harness that opens the transaction form now touches this
  feature**, because the form reads the account list — and the mock's
  250ms delay was a pending timer at the end of tests about speech.
  `test/position/fast_ledger.dart` is the one override, the arrangement
  `test/notifications/quiet_inbox.dart` already has.

`_PeriodChip` was promoted out of the dashboard into `AppChoiceChip`,
because the hub needed the same control and two copies of a selectable
pill is how the two come to look slightly different.

## 12. Tests

**Python: 3,468 passed, 22 skipped** on SQLite — 103 more than Phase I
left. **Flutter: 3,731 passed** — 94 more.

| Suite | |
|---|---|
| `tests/test_exchange.py` | 18 — the rate arithmetic, as tables |
| `tests/test_posting.py` | 57 — the seven events, the lifecycle, as-of, reconciliation, isolation |
| `tests/test_api_posting.py` | 28 — the wire, the refusals in both languages, somebody else's rate |
| `test/position/posting_test.dart` | 33 — the mock's ledger, held to the server's figures |
| `test/position/checks_screens_test.dart` | 18 — the date, the conversion, the two new screens |
| `test/transactions/posting_form_test.dart` | 15 — the form's controls and what they file |

Existing gates extended rather than exempted: the ownership purge
(`exchange_rates`), the data-rights export, the dialect registry, the
endpoint classification, the API reference, the audit vocabulary, the
report-clause count, and the export-size measurement — which **fired for
the reason it exists**: four more fields grew an exported transaction from
574 bytes to about 790, so the 256 MB ceiling holds ~330,000 of them where
its comment claimed 400,000. Nothing was broken; a claim about capacity
had quietly gone out of date because a feature added a column.

Two refusal codes were written and then deleted for having no honest call
site — `position.posted.locked` (nothing locks a posted transaction; an
edit reposts) and `rate.unknown` (a missing rate is reported, not raised).
`tests/test_api_refusals.py` is what refused to let them stand.

**Not run on PostgreSQL.** The 22 dialect-dependent tests unskip there and
this phase's SQL has not been through them — see §12.

## 13. What is not done

Stated plainly, because the directive asks for known limitations.

- **A report understates expenses by the interest somebody paid.** The
  interest part of a repayment is an expense and is in the ledger as one,
  but it is a *part of a row* and `reports.py` counts rows. Phase 3's
  reporting reads the ledger and will not have the problem.
- **A cross-currency transfer is refused.** Moving shillings into a dollar
  account needs a rate inside the entry, which the design forbids. Refusing
  is honest; the alternative is a rate in the books.
- **Reconciliation reads the whole history.** It cannot be paged — *is
  anything wrong anywhere* has no answer from the first fifty rows — so it
  belongs behind a button somebody presses, never on a screen that loads.
- **No balance snapshots.** §9 permits them if they can be reconciled
  against the ledger; none were needed, because the as-of read is the same
  query with one more clause over an index that already existed.
- **PostgreSQL is unverified for this phase**, as above.
- **The mock cannot find a transaction the books never heard of.** Two of
  reconciliation's five checks are about the relationship between
  `transactions` and `journal_entries`, and a mock position repository
  cannot see the transactions table — so `unpostedTransactions` is always
  empty in a build with no backend. The server makes that check and
  `tests/test_posting.py` drives it; the mock says so in its own docstring
  rather than reporting an empty list as a pass.
- **The transaction form crashes on a deep link.** `context.pop()` after a
  save throws *there is nothing to pop* when the form was reached by a
  route rather than pushed — the same defect this phase's Phase I
  counterpart fixed with `leave()`. It predates this phase and is
  unchanged by it; the tests open the form from the list, as the existing
  ones do.

## 14. Strict scope

Not implemented, deliberately: the complete financial statement reporting
interface, comparative analytics and export. Those are Phase 3.

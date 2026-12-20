# Release 2, Phase K — Financial Statements, Analytics and Exports

Phase 3 of the Financial Position directive. Phase I built the books,
Phase J connected the transactions to them, and this reads them: an
income statement, a statement of financial position, a comparison of two
periods, the postings behind any line, two export formats and a small
filing cabinet.

Schema **v19** — one table, additive. Eight new endpoints. One new engine
module and one new rendering module. A Financial Statements section in
the app, with five screens. 130 new Python tests and 178 new Flutter
ones; `docs/RELEASE_2_PHASE_K_DELIVERY.md` is §13's report, with the
measured figures and the limitations.

---

## 1. The reports this phase does not replace

`reports.py` has produced summaries, breakdowns and trends since Phase 1,
and this phase does not touch it. The two answer different questions and
both are correct:

| | `reports.py` | `statements.py` |
|---|---|---|
| counts | **transaction rows** | **journal lines** |
| sees a loan repayment's interest | no | yes |
| sees an opening balance | no | yes |
| answers | *what did I spend on food?* | *what does this period's statement say?* |
| is for | the dashboard | somebody who needs a statement |

The gap in the first column is what made the second necessary, and Phase
J had already disclosed it. `reports.py` reads `transactions`, so a loan
repayment appears there as one row with one amount — and §3 asks for the
**interest** part to be an expense while the principal is not. A reports
function cannot split it; a ledger already has, because Phase J's
`loan_repayment_lines` posts the interest to an expense account and the
principal against the liability.

That is the whole reason §14's *do not introduce a competing financial
ledger or balance calculation engine* is satisfied here rather than
strained: nothing new computes a balance. `statements.py` arranges what
`db.ledger_balances` already sums.

---

## 2. §3's three exclusions are structural

The brief asks that internal transfers, loan proceeds and loan principal
repayments be excluded from income and expense totals. **Nothing in this
phase filters anything.**

An income statement is built from the income and expense ledger accounts.
A transfer moves between two assets; a loan disbursement between an asset
and a liability; a principal repayment reduces a liability. None of the
three touches an account an income statement reads, so none of them can
appear on one — and a future phase cannot reintroduce them by forgetting
a `WHERE` clause, because there is no clause to forget.

Only the interest part of a repayment posts to an expense account, which
is the same sentence §3 asks for under *loan interest*.

This is the second time this shape has been worth more than a filter.
Phase J's first attempt at `reports.py`'s exclusions *was* a filter — one
that excluded transfers and let a loan read as a million shillings of
income until a smoke test caught it, and which needed a positive clause
(`_EARNED_OR_SPENT`) rather than a longer list of negatives.

---

## 3. §4's warning, honoured by having no other option

> Do not calculate asset and liability balances by simply summing
> transactions inside the selected reporting period.

`db.ledger_balances(..., as_of=)` sums **every** line on or before a
date — the opening balance, every posting since, every dated valuation.
The `since=` edge exists for the income statement, which genuinely is a
period sum, and the position endpoint never passes it.

The app enforces the same distinction by shape: the position screen has a
**date** picker and no period control at all, and `statementAsOfProvider`
is a separate piece of state from `statementRequestProvider`. Two
different questions, two pieces of state, and no screen that can
accidentally ask one of them the other.

`balances` is the check, and it can come out false. It compares the two
sums against the ledger's **own** equity and result accounts — never
against `net_worth_minor`, which would be the tautology Phase I's mock
shipped for one commit: `assets - liabilities == assets - liabilities` is
true for every input there is.

---

## 4. Eight period shapes, one parameter

§5 lists monthly, quarterly, half-yearly and annual statements, a custom
month-to-month span, arbitrary date ranges, spans crossing a year and
spans covering several consecutive years. That is one query parameter:

| `period` | with | means |
|---|---|---|
| `month` | `anchor` | the whole of that month |
| `quarter` | `anchor` | the whole of that quarter |
| `half` | `anchor` | that half of the year |
| `year` | `anchor` | that calendar year |
| `months` | `from`, `to` | first of one month to last of another |
| `custom` | `from`, `to` | exactly those two dates |

`periods.py` gained `QUARTER`, `HALF` and `MONTHS` plus `_months`,
`_months_in` and `_shifted`. An **anchor** is any day inside the window,
so the 17th resolves to the whole of that month and nobody has to send
the 1st.

`months` is not `custom` with tidier edges, and that distinction is
load-bearing: both edges widen to whole months, so a reader of a
statement headed *Jan–Jun 2026* is entitled to assume whole months and
`custom` makes no such promise. It is also what carries §5's cross-year
and multiple-consecutive-year examples — *November 2025 to February 2026*
is one window, and so is *January 2024 to December 2026*.

**`day` and `week` are refused** with `statement.period.unsuitable`. An
income statement for a Tuesday is a thing the arithmetic allows and
nobody wants, and the two kinds exist in `periods.py` because the
dashboard uses them.

---

## 5. §6's percentage, and the three available lies

> Avoid misleading percentages when the comparison baseline is zero or
> unavailable.

`Change.percent` returns **`None`**. All three answers it could have
given are worse than silence:

- **0%** says nothing changed, which is false — everything changed;
- **100%** says something a reader takes as measured;
- **infinity** is not a figure.

The absolute difference is always sent and always true. The app shows it
with *no comparison* where the percentage is absent, and a note at the
foot of the screen explains why — because a bare dash reads as a defect
and the sentence reads as the fact it is.

A negative baseline divides by its **magnitude**, so a deficit that
halves reads as a 50% improvement rather than a 50% decline. The sign of
the difference carries the direction; the percentage carries the size.

The default comparison window is the same calendar unit one step back,
and for a span of whole months the same number of months immediately
before. The position figures are read at each window's end **clamped to
today**, because §5 lets somebody select July to December in November and
a position on the 31st of December is a date that has not happened.

---

## 6. §9, and why nothing is frozen

> Do not allow later financial activity to silently change an already
> issued report.

The temptation is to freeze a saved statement. That would be wrong, and
the reason is bookkeeping rather than engineering: **a reversal is dated
at the original entry's date**, so putting a March mistake right in July
genuinely changes what a March statement says. That is correct, and it is
exactly what a reader of the earlier copy needs telling about.

So `saved_statements` keeps the figures a statement said and the
parameters that made it, and `GET /statements/saved/{id}/` returns three
things: the copy **as issued**, what the same parameters say **now**, and
`differs`. Nothing is frozen and nothing is hidden — the change is
allowed and it is never silent.

Two consequences:

- **There is no `PATCH`.** §9 exists to stop an issued report changing,
  and an endpoint that edited one would be the hole in it.
- **A client does not send the figures.** The server re-reads them from
  the ledger and stores its own answer, which is what makes a saved copy
  evidence rather than an assertion.

Removing a copy **is** allowed, because it changes no figure anywhere.

---

## 7. §8's exports, and where they are not

`backend/lifepilot_api/documents.py` renders a `Document` as a PDF or a
workbook. It is in `backend/` and not in the engine because it makes
**bytes**, which is decision D67's test — the same reason storage, OCR
and transcription live there.

> Ensure exported figures match the backend report calculations.

Satisfied structurally rather than by care: the export endpoint calls the
same `services` function the JSON endpoint does, with the same
parameters, and `documents.py` contains **no arithmetic on a `*_minor`
value at all**. Every number on the page arrives in `rows`, already
summed.

Both writers are imported **inside** the function that uses them, so a
deployment that never exports keeps `reportlab` and `openpyxl` off disk —
`storage.py`'s `s3` provider has the same shape for the same reason. A
missing writer is a coded, worded refusal (`statement.export.unavailable`)
rather than an `ImportError` from the middle of a request, and
`GET /statements/formats/` says in advance which are available so a
client need not offer a button that will refuse.

`?format=` needed `api/negotiation.py`. DRF's `URL_FORMAT_OVERRIDE` is
`"format"`, so it reads that parameter **before a view runs** and answers
**404** for a value that is not one of its renderers — every export
answered *not found* until the override was applied. `minutes_views.py`
had found the same wall a phase earlier with a private copy of the fix;
this phase promoted it, which is `quota.py`'s rule: a thing two features
need moves to where both can see it.

**The app does not export.** A PDF is bytes for the phone to keep, and
handing somebody a file needs a plugin this app does not carry — the same
note `document_file_screen.dart` carried about `url_launcher` before
Phase 2 Stage 21 met it. The statements hub says so in a sentence rather
than offering a button that cannot work, and §9's *Save a copy* — which
needs no plugin and is the more useful half — is on every statement
screen.

---

## 8. §10's four disclosures

Every statement carries `disclosures`, each with a stable `kind`, a
`count` or `code`, and a sentence.

| `kind` | means |
|---|---|
| `unposted_transactions` | confirmed transactions naming no account, so not in these figures |
| `stale_valuation` | assets last valued more than eighteen months ago |
| `unconverted_currency` | a currency with no rate, shown on its own |
| `out_of_balance` | the books do not balance for a currency |

**Nothing here refuses.** §10 asks for missing information to be
*identified*, not for a statement to be withheld: a person with one
unposted transaction still wants their statement, and what they must not
get is one that looks complete.

`is_reliable` is false only for the last. The other three are things a
reader should know and can act on, and a statement carrying them is still
a true statement of what is recorded. An unbalanced ledger is the only one
where the figures themselves cannot be relied on — §7 asks for an
imbalance to be *investigated*, which is a different instruction.

**A currency the account holds always produces a statement**, with zeros
if nothing moved. Nil activity is not missing information. The things
that are genuinely absent are in `disclosures`, and a period in which
nothing happened is a statement that says nothing happened rather than a
page of zeros — printing every category at nil would invent the shape of
a year somebody did not have.

---

## 9. The app, and the one catalogue it had to copy

Five screens, all over the shell, which is `/reports`' precedent: a
statement is opened, read and come back from.

`/statements` is §2's section **and** §7's dashboard, which are the same
screen. The hub's own job is to answer *how am I doing* — totals, two
charts, and the four statements as rows beneath them — and a separate
*Trends* screen beside four links would have been two screens where one
had nothing to say.

The server already words a section in the reader's language, so an API
build could have shown `section.label` and stopped. The **mock** could
not: a build with no backend has no reader to translate for, and a mock
that wrote English would make the Kiswahili review build a build nobody
can read. That is the inbox's lesson exactly —
`mock_notification_repository` sends templates and params, never
sentences, and `notice_wording.dart` writes the words.

So the mock sends the key with an empty label, `StatementLabels` supplies
this build's word, and the server's label is the fallback for a section a
newer server knows. The price is a second copy of the catalogue, and
`tests/test_api_statements.py::TestTheAppHasWordsForEverySection` is what
is paid for it: a section the server gains and the app has no word for
would read as a key, which is what risk R78 was.

### The mock sums postings

`MockStatementsRepository` keeps **dated postings** and sums them per
window, rather than holding finished statements. That is
`mock_position_repository`'s argument one phase on, and it is what makes
these screens reviewable: three of the properties this phase exists to
show are properties of that sum.

- a position read as at two dates must give two different answers;
- a comparison is one window against another over the same postings;
- a figure with nothing before it has **no** percentage, and in a build
  with no backend that is the default state rather than an edge case.

The seed includes a transfer, a loan repayment and two unfiled
transactions, so §3's exclusions and §10's first disclosure are visible
rather than asserted.

---

## 10. What the gates found

- **A `?format=` that never reached the view.** Diagnosed with a probe
  test showing `get` never ran; see §7.
- **A dead refusal code, twice.** `position.posted.locked` and
  `rate.unknown` were written and had no honest call site, which
  `test_api_refusals.py` fails on. Deleted rather than given one.
- **A ReportLab 500 on an empty statement.** A table with no rows is
  refused by the writer, and a statement with no rows is a real thing.
  The caller gives it a sentence and `_pdf` has a floor under it, so a
  renderer can never be the thing that fails.
- **A comparative 400** — *a position can only be read for a date that
  has happened* — from reading a still-running period's end date. Clamped
  to `min(period.end, horizon)`.
- **`ErrorState` overflowed by three pixels.** Found by this phase's
  layout sweep on a saved statement that is no longer there: an 88-pixel
  badge, a title, a sentence and a *Try again* button come to three
  pixels more than a 320-wide phone has at 2.0× text. `EmptyState` had
  carried *centred when it fits and scrollable when it does not* since
  Module C and `ErrorState` never had — so **every** error state in the
  app had this, in the one place a layout defect is worst: the screen is
  already telling somebody something went wrong. Three pixels is also why
  nobody found it by eye.
- **Every figure in the workbook was text.** `_xlsx` wrote `row.amount`,
  the formatted string the PDF shows, under a docstring saying the
  amounts were numbers and explaining why that mattered — *a figure they
  can sum, sort and chart*. Nothing noticed, because the tests checked
  the status, the media type, the filename and the byte count, and a
  spreadsheet of sentences passes all four. `Row` now carries `minor`
  beside `amount`, and the gate opens a produced workbook and reads it,
  which is what finding it required.
- **Rule 1's gate caught the new mock**, and caught two of its lines
  rather than all of them: `today.minorUnits - was.minorUnits` matches
  the heuristic's regex and `spent += section.total.minorUnits` does not.
  An exemption by file is the honest answer either way, and
  `mock_statements_repository_test.dart` is what holds the arithmetic to
  the server's.
- **Three translated keys nothing read**, caught by the dead-key gate.
  Two were deleted; the third, *Open the transaction*, became the
  `onTapHint` a screen reader needs — a chevron says *there is more* to
  anybody who can see it and nothing at all to anybody who cannot.

### And one the PostgreSQL run found

`tests/test_dialect.py::test_an_inner_commit_survives_an_outer_failure_on_both`
pinned the pre-Phase-J semantic that an inner `with conn:` commit
survives an enclosing failure. Phase J's depth counter in
`dialect.Connection` deliberately **reversed** it — that was the fix for
§4's atomicity requirement — and because the test takes the
`postgres_conn` fixture it never ran during that phase. Phase J shipped
with a test pinning the opposite of what it had just decided.

It is now `test_an_outer_failure_takes_an_inner_write_with_it_on_both`,
with a companion holding that the single-block case is unchanged.
`add_goal_movement` is unaffected: it uses `begin_immediate`, not
`with conn:`.

That is the argument for §12's *test against both SQLite and PostgreSQL*
being a thing somebody actually runs rather than a line in a report.

---

## 11. What is still not done

- **No export from the phone** (§7 above). The figures, the documents and
  the match between them are tested; handing the file to the device is
  not built, and the app says so.
- **No chart beyond a bar breakdown.** §7 asks for *charts* and this
  ships the section breakdown on both sides of the ledger, with the table
  equivalent every chart in this product carries. A trend line across
  several periods would need a multi-period endpoint, which nothing has
  asked for yet.
- **A position section's lines carry no record names.** The server sends
  ids deliberately — the section's own name is what a reader of a
  statement needs — so the position screen shows subtotals and the
  records stay on the position screens, where they can be corrected.
- **No golden screenshots.** They are a local review artefact in this
  project and excluded from CI; the layout sweep is the portable check.

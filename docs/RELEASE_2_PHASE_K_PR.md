> **This is the pull-request description for Release 2 Phase K, kept for the record.** It is a summary written for a
> reviewer, and it is **not** the authority on anything: `docs/RELEASE_2_PHASE_K.md` and `docs/RELEASE_2_PHASE_K_DELIVERY.md`
> are the design record, and the code is the authority over both. Where this
> file and the design record disagree, the design record is the one that was
> maintained.

# Financial statements, analytics and exports

Phase 3 of the Financial Position directive, on top of `release-2/phase-j`.

Phase I built the books, Phase J connected the transactions to them, and this
reads them: an income statement, a statement of financial position, a
comparison of two periods, the postings behind any line, two export formats
and a small filing cabinet.

**Base this on `release-2/phase-j`**, not `main` — Phase J is not merged yet.

---

## What is in it

| | |
|---|---|
| Schema | **v19** — one additive table, `saved_statements`, plus an owner index |
| Engine | `src/lifepilot/statements.py` (new), `periods.py` (+quarter, half, months), `db.py`, `services.py` |
| Rendering | `backend/lifepilot_api/documents.py` (new) — PDF and XLSX behind a lazily-imported seam |
| HTTP | `backend/api/statements.py` (new), `backend/api/negotiation.py` (promoted), 8 routes |
| Audit | three events — `statement_exported`, `statement_saved`, `statement_removed` |
| App | `mobile/lib/features/statements/` — 5 screens, 6 routes, both repositories |
| Words | 89 keys, both languages |
| Tests | 130 Python, 178 Flutter |

### Endpoints

| Method | Path | § |
|---|---|---|
| GET | `/api/v1/statements/income/` | 3 |
| GET | `/api/v1/statements/position/` | 4 |
| GET | `/api/v1/statements/comparative/` | 6 |
| GET | `/api/v1/statements/lines/{ledger_account_id}/` | 3 |
| GET | `/api/v1/statements/formats/` | 8 |
| GET | `/api/v1/statements/{kind}/export/` | 8 |
| GET, POST | `/api/v1/statements/saved/` | 9 |
| GET, DELETE | `/api/v1/statements/saved/{id}/` | 9 |

---

## The five decisions worth reviewing

**§3's three exclusions are structural, not filtered.** An income statement is
built from the income and expense ledger accounts. A transfer moves between two
assets, a loan between an asset and a liability, a principal repayment reduces a
liability — none of them touches an account this reads, so there is no `WHERE`
clause a later phase could forget. Only the **interest** part of a repayment
posts to an expense account, which is the other half of the same sentence.

Phase J's first attempt at the same rule in `reports.py` *was* a filter, and it
let a loan read as a million shillings of income until a smoke test caught it.

**A position is as at a date and never a period sum.** §4 says so in those
words. `db.ledger_balances(as_of=…)` sums every line on or before a date; the
`since=` edge exists for the income statement, which genuinely is a period sum,
and the position endpoint never passes it. The app enforces the same distinction
**by shape** — a date picker, no period control at all, and separate state
behind it, so the wrong question is unaskable rather than discouraged.

**A percentage is `null` where the baseline is zero.** §6 asks to avoid
misleading percentages, and all three available answers are worse than silence:
0% says nothing changed, 100% and infinity both say something a reader takes as
measured. The absolute difference is always sent and always true. A negative
baseline divides by its **magnitude**, so a deficit that halves reads as an
improvement rather than a decline.

**Nothing about a saved statement is frozen**, and that is a bookkeeping
decision rather than an engineering one. A reversal is dated at the **original**
entry's date, so putting a March mistake right in July genuinely changes what a
March statement says — which is correct, and exactly what a reader of the earlier
copy needs telling about. `GET /statements/saved/{id}/` returns the copy as
issued, what the same parameters say now, and `differs`. There is no `PATCH`,
and a client sends no figures: the server re-reads them, which is what makes a
saved copy evidence rather than an assertion.

**A disclosure is a note, never a refusal.** §10 asks for missing information to
be *identified*, not for a statement to be withheld: somebody with one unposted
transaction still wants their statement, and what they must not get is one that
looks complete. `is_reliable` is false for `out_of_balance` only — the other
three mean *incomplete* and that one means *wrong*.

### One `period` parameter for §5's eight shapes

`month`, `quarter`, `half` and `year` take an `anchor` — any day inside the
window, so the 17th resolves to the whole month and nobody sends the 1st.
`months` and `custom` take two dates.

`months` is **not** `custom` with tidier edges: both edges widen to whole
months, which is what lets a reader of a statement headed *Jan–Jun 2026* assume
whole months, and it is what carries the cross-year and
multiple-consecutive-year examples. `day` and `week` are refused — an income
statement for a Tuesday is a thing the arithmetic allows and nobody wants.

### §14: no competing engine

Nothing here computes a balance. `statements.py` arranges what
`db.ledger_balances` already sums, and `documents.py` contains no arithmetic on
a `*_minor` value at all.

`reports.py` is untouched and still right. It counts **transaction rows** and is
the dashboard's; this counts **journal lines** and is the accountant's. The
interest inside a repayment is visible to the second and invisible to the first,
which is the limitation Phase J disclosed — so adding a figure to `reports.py`
to "fix" it would have been the thing §14 forbids.

---

## What the gates found

Four defects, each now with a gate that would catch it again.

**Every figure in the exported workbook was text.** `_xlsx` wrote `row.amount` —
the formatted string the PDF shows — under a docstring saying the amounts were
numbers and explaining why it mattered: *a figure they can sum, sort and chart*.
Nothing noticed, because the tests checked the status code, the media type, the
filename and the byte count, and a spreadsheet of sentences passes all four.
`Row` now carries `minor` beside `amount`, written with a `#,##0` format derived
from the currency's own decimals, and `TestTheWorkbookIsASpreadsheet` does what
finding it required: opens a produced workbook and reads it.

**`ErrorState` overflowed by three pixels** at 320px and 2.0× text. `EmptyState`
had carried *centred when it fits and scrollable when it does not* since Module
C and its sibling never had, so **every** error state in the app had this — in
the one place a layout defect is worst, because the screen is already telling
somebody something went wrong. Three pixels is why nobody found it by eye.

**A test pinning the opposite of Phase J's own decision.**
`test_an_inner_commit_survives_an_outer_failure_on_both` held the pre-Phase-J
`with conn:` semantic. Phase J's depth counter reversed it deliberately — that
is the fix for §4's atomicity requirement — and because the test takes the
`postgres_conn` fixture it never ran, so Phase J shipped green over a test
asserting the opposite of what it had just built. Now
`test_an_outer_failure_takes_an_inner_write_with_it_on_both`, with a companion
holding the single-block case unchanged.

**Rule 1's gate caught the new mock**, and two of its lines rather than all of
them: `a.minorUnits - b.minorUnits` matches its regex and
`spent += section.total.minorUnits` does not. An exemption by file is the honest
answer either way, and `mock_statements_repository_test.dart` holds the
arithmetic to the server's.

Three smaller ones: `?format=pdf` answered **404** before the view ran (DRF
claims that query parameter, so `negotiation.py` was promoted out of
`minutes_views.py` — `quota.py`'s rule, that a thing two features need moves to
where both can see it); ReportLab **500**'d on a statement with no rows; and
three translated keys nothing read, two deleted and one turned into the
`onTapHint` a screen reader needs, because a chevron says *there is more* to
anybody who can see it and nothing at all to anybody who cannot.

---

## Verification

```
pytest (SQLite)                3597 passed, 23 skipped   8m 11s
flutter test --exclude-tags golden   3933 passed        17m 48s
flutter analyze                 No issues found
```

**On PostgreSQL**, every test SQLite skips was run and passes. The 23 skips all
say *PostgreSQL not configured* and sit in three files:

```
tests/test_dialect.py                             45 passed  (17 of the 23)
tests/test_harness.py + tests/test_migrations.py  67 passed  (6 of the 23)
+ test_api_statements.py + test_posting.py       150 passed
```

### Sample calculations

Produced by the running server and copied out of its JSON. A bank account opened
at 2,000,000, a vehicle at 20,000,000, an 8,000,000 loan, four months of salary
and spending, and on 10 Dec a repayment of 550,000 of which 150,000 is interest:

```
Income statement, Q4 2026
  Total income     9,000,000
  Total expenses   2,700,000
  Net surplus      6,300,000

Position, as at 2026-12-20
  Total assets    30,050,000     balances: true
  Total debts      7,600,000
  Net worth       22,450,000

Comparative, Q4 vs Q3
                     was          now    difference   percent
  income       3,000,000    9,000,000    +6,000,000   +200.0%
  liabilities  8,000,000    7,600,000      -400,000     -5.0%
  other (exp)          0      150,000      +150,000      null
```

Three things to read there. **The 400,000 principal is on neither statement**
and the 150,000 interest is on the first — §3's loan rule in one place. The bank
figure is checkable: 2,000,000 + 12,000,000 − 2,400,000 − 1,000,000 − 550,000 =
10,050,000, cumulative rather than a period sum. And the last row is §6 — *other*
had nothing in Q3, so there is no percentage and the difference is exact.

`docs/RELEASE_2_PHASE_K_DELIVERY.md` is §13's report, with the rest of the
figures and the export verification cell by cell.

---

## What this does not do

1. **The app cannot export a file.** The documents exist and the figures in them
   are verified; handing a binary file to the phone needs a plugin this app does
   not carry — the same note `document_file_screen.dart` carried about
   `url_launcher` before Phase 2 Stage 21 met it. The hub says so in a sentence
   rather than offering a button that would refuse, and §9's *Save a copy* —
   which needs no plugin — is on every statement screen.
2. **The charts are section breakdowns, not trend lines.** With the text
   equivalent every chart in this product carries. A line across several periods
   would need a multi-period endpoint, which nothing has asked for.
3. **No reporting-currency picker in the app.** The server takes `?currency=`
   and the repository sends it; nothing sets it, because the mock holds one
   currency and a control nobody could exercise in a review build is worse than
   an absence.
4. **The whole suite has not completed on PostgreSQL.** Every test SQLite skips
   has been run there, which is not the same thing. A local run went about five
   hours, progressing throughout, and was stopped without a summary line.
   **Please dispatch `ci.yml` and read `pytest (PostgreSQL, everything)` before
   merging** — the nightly fires hours late on this repository and dispatching
   needs a token this environment does not have.
5. **No screenshots.** The portable substitute is real — 108 layout cases over
   three widths × three text scales including Kiswahili, and 24 accessibility
   cases in both themes, all passing — but it is not what §13 asked for.

All five are in the delivery report §7 with the reasoning.

---

## Review order

1. `src/lifepilot/statements.py` — the rules, and `tests/test_statements.py`
   beside it as tables of cases.
2. `backend/api/statements.py` — the payloads, and where the words come from.
3. `backend/lifepilot_api/documents.py` — why it is in `backend/` and not the
   engine, and the `Row.minor` note.
4. `mobile/lib/features/statements/data/mock_statements_repository.dart` — why
   it sums postings instead of holding statements.
5. `docs/RELEASE_2_PHASE_K.md` for the reasoning, the delivery report for the
   measurements.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

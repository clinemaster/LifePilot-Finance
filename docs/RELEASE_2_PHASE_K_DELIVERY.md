# Release 2, Phase K — delivery report

Financial Position Management, Phase 3: *Financial Statements, Analytics
and Exports*. This is §13's report. `docs/RELEASE_2_PHASE_K.md` is the
design record and explains **why** each decision was taken; this says
**what** was built, what it was measured to do, and what it does not do.

---

## 1. What was built

| | |
|---|---|
| Schema | **v19** — one additive table, `saved_statements`, plus an owner index |
| Engine | `src/lifepilot/statements.py` (new), `periods.py` (+3 kinds), `db.py`, `services.py` |
| Rendering | `backend/lifepilot_api/documents.py` (new) |
| HTTP | `backend/api/statements.py` (new), `backend/api/negotiation.py` (promoted), 8 routes |
| Audit | three events — `statement_exported`, `statement_saved`, `statement_removed` |
| App | `mobile/lib/features/statements/` — 5 screens, 6 routes, 2 repositories |
| Words | 89 new keys in both ARB files |
| Tests | **130** new Python tests, **178** new Flutter tests |

### The endpoints

| Method | Path | §  |
|---|---|---|
| GET | `/api/v1/statements/income/` | 3 |
| GET | `/api/v1/statements/position/` | 4 |
| GET | `/api/v1/statements/comparative/` | 6 |
| GET | `/api/v1/statements/lines/{ledger_account_id}/` | 3 |
| GET | `/api/v1/statements/formats/` | 8 |
| GET | `/api/v1/statements/{kind}/export/` | 8 |
| GET, POST | `/api/v1/statements/saved/` | 9 |
| GET, DELETE | `/api/v1/statements/saved/{id}/` | 9 |

### The screens

| Route | What it is |
|---|---|
| `/statements` | §2's section **and** §7's dashboard: totals, two charts, four rows |
| `/statements/income` | §3, with sections that expand to categories and categories that open their entries |
| `/statements/position` | §4, as at a date |
| `/statements/comparative` | §6, two windows and every figure |
| `/statements/saved` | §9's filing cabinet |
| `/statements/saved/{id}` | §9's finding: as issued, as it reads now, and whether they differ |

---

## 2. Sample calculations

Every figure below was **produced by the running server** and copied out
of its JSON, not worked out by hand. The ledger behind them:

- a bank account opened 1 Jan 2026 with **2,000,000**;
- a vehicle valued at **20,000,000** on 1 Jan 2026;
- an NMB home loan with **8,000,000** outstanding;
- salary of **3,000,000** and groceries of **600,000** in each of
  September, October, November and December;
- electricity of **250,000** in each of those months;
- on 10 Dec, a loan repayment of **550,000**, of which **150,000** is
  interest.

### §3 — income statement, Q4 2026

```
period: quarter, 2026-10-01 to 2026-12-31 (92 days)

Income
  Earned income                      9,000,000
    Salary            (3 entries)    9,000,000
Expenses
  Everyday spending                  1,800,000
    Food              (3 entries)    1,800,000
  Home                                 750,000
    Power and water   (3 entries)      750,000
  Other                                150,000
    Other             (1 entry)        150,000

Total income                         9,000,000
Total expenses                       2,700,000
Net surplus                          6,300,000   is_surplus: true
```

**The 400,000 principal is not on this statement** and the 150,000
interest is, which is §3's loan rule in one place. The repayment was one
transaction of 550,000; the statement shows 150,000 of it, because the
ledger posted the interest to an expense account and the principal
against the liability. Nothing filtered anything.

`count` and `ledger_account_id` travel with each line — `salary` is
account 5 with 3 postings behind it — which is what the drill-through
takes.

### §4 — statement of financial position, as at 20 Dec 2026

```
as_of: 2026-12-20

Assets
  Bank and mobile money             10,050,000
  Vehicles and equipment            20,000,000
Total assets                        30,050,000

Liabilities
  Loans                              7,600,000
Total liabilities                    7,600,000

Net worth                           22,450,000   balances: true
```

The bank figure is **cumulative and checkable**: 2,000,000 opening
+ 12,000,000 salary − 2,400,000 groceries − 1,000,000 electricity
− 550,000 repayment = 10,050,000. The loan is 8,000,000 − 400,000 of
principal = 7,600,000 — the interest did not touch it.

`balances` is `assets = liabilities + equity + income − expense` checked
against the ledger's own equity and result accounts, not restated from
the two sums above.

### §6 — comparative, Q4 against Q3 2026

```
period:  quarter 2026-10-01 to 2026-12-31
against: quarter 2026-07-01 to 2026-09-30

                       was          now    difference    percent
income           3,000,000    9,000,000    +6,000,000    +200.0%
expenses           850,000    2,700,000    +1,850,000    +217.6%
net              2,150,000    6,300,000    +4,150,000    +193.0%
assets          24,150,000   30,050,000    +5,900,000     +24.4%
liabilities      8,000,000    7,600,000      -400,000      -5.0%
net worth       16,150,000   22,450,000    +6,300,000     +39.0%

expense sections
  everyday         600,000    1,800,000    +1,200,000    +200.0%
  home             250,000      750,000      +500,000    +200.0%
  other                  0      150,000      +150,000       null
```

**The last row is §6.** *Other* had nothing in Q3 and 150,000 in Q4, so
the percentage is `null` rather than 0%, 100% or infinity — and the
difference beside it is exact. The app shows *no comparison* there, with
a sentence at the foot of the screen saying why.

### §9 — a kept copy

```
POST /statements/saved/  {"kind":"income","period":"quarter","anchor":"2026-11-15"}

{ "id": 1, "kind": "income",
  "period_kind": "quarter",
  "period_start": "2026-10-01", "period_end": "2026-12-31",
  "figures": { "TZS": { "total_income_minor": 9000000,
                        "total_expenses_minor": 2700000,
                        "net_minor": 6300000 } },
  "generated_at": "2026-12-20T14:09:20+00:00" }

GET /statements/saved/1/

{ "saved": { …as above… },
  "now":   { "TZS": { "total_income_minor": 9000000,
                      "total_expenses_minor": 2700000,
                      "net_minor": 6300000 } },
  "differs": false }
```

The client sent **no figures**. The server read them from the ledger and
stored its own answer, which is what makes the copy evidence rather than
an assertion.

---

## 3. Export verification

§8's requirement is *ensure exported figures match the backend report
calculations*. It is satisfied two ways, and the second is the one that
matters.

**Structurally.** The export endpoint calls the same `services` function
the JSON endpoint does, with the same parameters, and
`backend/lifepilot_api/documents.py` contains no arithmetic on a
`*_minor` value anywhere. There is nothing in the renderer to get wrong.

**By reading a produced document.** A workbook rendered from the ledger
above, opened with `openpyxl` and printed cell by cell:

```
JSON                                WORKBOOK (column A, column B)
  total_income    9000000           LifePilot Finance            —
  total_expenses  1950000           Income Statement             —
  net             7050000           Amina                        —
                                    2026-10-01 – 2026-12-31 · TZS —
                                    Income                       —
                                        Earned income       9000000
                                            Salary          9000000
                                    Expenses                     —
                                        Everyday spending   1800000
                                            Food            1800000
                                        Other                150000
                                            Other            150000
                                    Total income            9000000
                                    Total expenses          1950000
                                    Net surplus             7050000
                                    Generated 2026-12-20         —
```

(The figures differ from §2's because this ledger has three months of
salary rather than four — it is a second, smaller example, kept because
it is the one the gate runs.)

Both PDF and XLSX were produced and checked:

```
pdf   200  application/pdf   2,199 bytes  b'%PDF-1.4'
           attachment; filename="lifepilot-income-2026-12-31.pdf"
xlsx  200  application/vnd.openxmlformats-…spreadsheetml.sheet  5,413 bytes
           attachment; filename="lifepilot-income-2026-12-31.xlsx"
```

### What reading the workbook found

**Every figure in it was text.** `_xlsx` wrote `row.amount` — the
formatted string the PDF shows — under a docstring that said the amounts
were numbers and explained why it mattered: *a figure they can sum, sort
and chart*, which is the whole reason somebody asks for a spreadsheet.

Nothing noticed, because the existing tests checked the status code, the
media type, the filename and the byte count, and all four were correct.
A spreadsheet of sentences about figures passes every one of those.

`Row` now carries `minor` beside `amount` — the integer and the string —
and `_xlsx` writes the integer with a `#,##0` display format derived from
the currency's own decimals, so the cell **reads** as the PDF does and
**calculates** as a spreadsheet must. `#,##0.00` over a shilling figure
would have invented two decimals TZS does not have, which is Rule 2's
point arriving in Excel.

`TestTheWorkbookIsASpreadsheet` is the gate, and it does what finding the
defect required: it opens a produced workbook and reads it. Four tests —
every amount is an integer, the integers are the JSON's, the display
format has no decimals for TZS, and a heading holds no figure at all
(`""` in the gaps would make Excel read the column as text, which is the
same defect through a different door).

---

## 4. PostgreSQL verification

§12 asks for both engines and §13 for *PostgreSQL verification where
required*. Phase I's and Phase J's reports both listed this as **not
done**, and it is done here.

PostgreSQL 17 locally, `postgresql://postgres:postgres@localhost:5432/lifepilot_test`,
with `LIFEPILOT_TEST_DATABASE_URL` set so `conftest` migrates a throwaway
schema per test rather than quietly falling back to SQLite — which is the
false-green run 17 went to the trouble of ruling out.

### It found a defect, and the defect is the argument for doing it

`tests/test_dialect.py::test_an_inner_commit_survives_an_outer_failure_on_both`
pinned the **pre-Phase-J** semantic: that `db.add_transaction`'s own
`with conn:` commits as soon as it returns, so an enclosing block that
then fails cannot take that write back.

Phase J's depth counter in `dialect.Connection` **deliberately reversed
that** — it is the fix for §4's *do not permit a transaction to update an
account balance without its corresponding accounting entries* — and
because the test takes the `postgres_conn` fixture, **it never ran during
that phase**. Phase J shipped with a test pinning the opposite of what it
had just decided, and every push was green.

It is now `test_an_outer_failure_takes_an_inner_write_with_it_on_both`,
with `test_a_single_block_still_commits_on_both` beside it holding that
the single-block case is unchanged. `add_goal_movement` is unaffected: it
uses `begin_immediate`, not `with conn:`.

```
tests/test_dialect.py on PostgreSQL:  45 passed in 26.81s
tests/test_dialect.py + test_api_statements.py + test_posting.py:
                                      150 passed, 1 failed  → fixed → all pass
```

### Every test SQLite skips has now been run on PostgreSQL

SQLite reports **23 skipped**, and each one is skipped for the same
reason — *PostgreSQL not configured*. Measured, by file:

```
tests/test_dialect.py      17 skipped on SQLite
tests/test_migrations.py    4
tests/test_harness.py       2
                           ──
                           23
```

All three files were then run with `LIFEPILOT_TEST_DATABASE_URL` set:

```
tests/test_dialect.py                                45 passed  (26.8s)
tests/test_harness.py + tests/test_migrations.py     67 passed  (40.6s)
tests/test_dialect.py + test_api_statements.py
                      + tests/test_posting.py       150 passed
```

So **no test in this suite is skipped on both engines** — the property
CLAUDE.md states, verified rather than assumed for this phase. The third
line is this phase's own coverage: `test_posting.py` is the ledger it
reads and `test_api_statements.py` is the phase itself.

### The whole suite on PostgreSQL did **not** complete

This has to be said plainly, because the block above is easy to read as
more than it is.

```
SQLite      3597 passed, 23 skipped  in 8m 11s   (2026-12-20)
PostgreSQL  started, ran about five hours, stopped before finishing
```

It was observed making progress throughout rather than hanging — a fresh
`CREATE SCHEMA`, its migrations, and a `DROP SCHEMA … CASCADE` per test,
checked against `pg_stat_activity` at intervals — and it left no orphaned
schemas behind. But it produced no summary line, so **this report has no
whole-suite PostgreSQL figure and does not claim one.**

What that leaves uncovered is specific rather than vague: the class of
defect where a test passes on SQLite and fails on PostgreSQL **without
being one of the 23**. That is the class §4's own finding belongs to, and
it is the reason the nightly exists.

On this machine the full run is far slower than CI's 19–29 minutes: every
test touching Django's tables migrates a fresh schema, and a local Windows
PostgreSQL does that at a fraction of a runner's speed. The 112 tests
above take 67 seconds between them, because almost none of them touch
Django's tables — which is also why they were worth running separately.
The right place for the whole suite is the scheduled job, which needs a
token this environment does not have; see limitation 8.

---

## 5. Screenshots

**Not captured.** An emulator run was started for this report and stopped
before the app reached a statement screen, so there is nothing here that
was photographed — and nothing below is a screenshot described from
memory.

This project's convention is that rendered screenshots are
a **local review artefact and not a gate** — font hinting differs between
machines, so a PNG rendered here fails on CI for reasons that have
nothing to do with the design, and the goldens are tagged `golden` and
excluded.

What a screenshot catches best — a row that does not fit — is checked
portably instead, and for this phase that check is
`mobile/test/statements/layout_test.dart`: **108 cases**, three widths
(393, 360 and 320 logical pixels) crossed with three text scales (1.0×,
1.3×, 2.0×), over all six screens, plus the sections expanded, plus
Kiswahili, plus an empty ledger, plus a failed read. It fails on the
layout exception rather than on a pixel.

Beside it, `test/core/screen_accessibility_test.dart` now opens all six
screens in **both themes** at 1.0× and 2.0× and runs Flutter's own
`androidTapTargetGuideline`, `labeledTapTargetGuideline` and
`textContrastGuideline` over the laid-out semantics tree — 24 cases.

Both pass. `flutter test --exclude-tags golden` reports **3933 passing**
overall, in 17m48s.

---

## 6. What the gates found

| Found by | Defect |
|---|---|
| a probe test | `?format=pdf` answered **404** before the view ran — DRF's `URL_FORMAT_OVERRIDE` claims that parameter |
| `test_api_refusals.py` | two refusal codes with no honest call site (`position.posted.locked`, `rate.unknown`) — deleted |
| a smoke test | ReportLab **500** on a statement with no rows |
| `test_api_statements.py` | a comparative **400** — *a position can only be read for a date that has happened* — from a still-running period's end date |
| `test/statements/layout_test.dart` | **`ErrorState` overflowed by 3 pixels** at 320px / 2.0× — `EmptyState` had been scrollable since Module C and its sibling never had, so **every** error state in the app had it |
| `test/l10n/translations_test.dart` | three translated keys nothing read |
| `test/transactions/architecture_test.dart` | Rule 1: two lines of amount arithmetic in the new mock |
| reading a produced workbook | **every figure in the spreadsheet was text** (§3 above) |
| the PostgreSQL run | a test pinning the opposite of Phase J's own decision (§4 above) |

Two of those are worth more than the fix. **`ErrorState`** was wrong for
every feature in the app and had been for two releases, in the one place
a layout defect is worst — the screen is already telling somebody
something went wrong — and three pixels is why nobody found it by eye.
And **the workbook** was wrong in a way that every existing test
confirmed as right.

---

## 7. Limitations, stated

1. **The app cannot export.** The documents exist, the figures in them
   are verified, and the app does not produce them: handing a binary file
   to the phone needs a plugin this app does not carry — the same note
   `document_file_screen.dart` carried about `url_launcher` before Phase
   2 Stage 21 met it. The statements hub says so in a sentence rather
   than offering a button that would refuse, and §9's *Save a copy* —
   which needs no plugin — is on every statement screen.

2. **The charts are section breakdowns, not trend lines.** §7 asks for
   charts and this ships the breakdown on both sides of the ledger, with
   the text equivalent every chart in this product carries. A line across
   several periods would need a multi-period endpoint, which nothing has
   asked for.

3. **A position section's lines carry no record names.** The server
   sends ids deliberately — a section's own name is what a reader of a
   statement needs, and a list of balances with no labels under *Land and
   property* would be worse than the subtotal alone — so the position
   screen shows subtotals and the records stay on the position screens,
   where they can be opened and corrected.

4. **The app carries a second copy of the section-label catalogue.** The
   server translates a section name, so this is duplication rather than a
   gap — and the mock forced it, because a build with no backend has no
   reader to translate for.
   `TestTheAppHasWordsForEverySection` is the gate that keeps the two in
   step, in both directions.

5. **The app has no reporting-currency picker.** The server takes
   `?currency=`, converts at the rate recorded for the date, and names
   any currency it could not convert; `StatementRequest.currency` carries
   it and `ApiStatementsRepository` sends it — so the contract is whole
   and nothing in the app sets it. The reason is reviewability: the mock
   holds one currency, so a picker would be a control nobody could
   exercise in the build this product is designed in, which this project
   treats as worse than an absence. A single-currency account reads the
   same either way, and an account holding two gets them side by side
   with §10's note about any that has no rate. (`reportIn` was written
   and then deleted for exactly this reason, along with
   `StatementPeriod.isInProgress`, which nothing read.)

6. **A currency with no rate has no combined total**, which is §8's own
   instruction rather than a shortfall: it is **disclosed** and left out
   rather than converted at a guess. The consequence worth stating is
   that such an account has no single-currency statement at all — only a
   per-currency one and a note saying why.

7. **No golden screenshots** (§5 above), by project convention.

8. **The whole suite has not been completed on PostgreSQL for this
   phase — on CI or locally.** On CI it is gated on
   `schedule || workflow_dispatch`, the nightly runs **hours late** on
   this repository, and dispatching it needs a token this environment
   does not have. Locally it was started and stopped after about five
   hours, still progressing. What *was* verified on PostgreSQL is
   **every test SQLite skips** — all 23, across `test_dialect.py`,
   `test_migrations.py` and `test_harness.py` — plus this phase's own two
   suites, including the defect §4 describes. Anybody reviewing this
   phase should dispatch `ci.yml` and read
   `pytest (PostgreSQL, everything)` before merging.

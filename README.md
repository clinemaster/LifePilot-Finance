# LifePilot Finance

A personal finance tracker with three faces over one database: a command-line tool, a
web dashboard, and an Android app. Import your bank CSV exports or record spending on
your phone, let rules categorize the transactions, and report on where the money went.

- **No runtime dependencies** for the CLI and the dashboard — standard library and
  SQLite only. The REST API is an optional extra (`pip install -e ".[api]"`).
- **Exact money** — integer minor units, never floats, from the database to the phone.
- **Local data** — one SQLite file. Nothing leaves your machine unless you run the API,
  and then only to your own phone.
- **Idempotent imports** — re-importing an overlapping export skips duplicates.
- **One financial engine** — every total comes from `reports.py`. The app formats
  figures; it never computes them.
- **Two languages, all four interfaces** — English and Kiswahili in the app,
  in every server refusal, in the CLI (`lifepilot -L sw report summary`) and in
  the web dashboard. A rule is enforced once and worded twice: the engine
  raises a code, the interface writes the sentence. Amounts are never
  converted, only ever relabelled ([LOCALIZATION.md](docs/LOCALIZATION.md)).

| Interface | Where | Status |
|---|---|---|
| CLI | `src/lifepilot/cli.py` | Working, in English and Kiswahili (`-L sw`, or `$LIFEPILOT_LANGUAGE`) |
| Web dashboard | `src/lifepilot/web.py` | Working, in English and Kiswahili (`?lang=sw`, or the browser's own) |
| REST API | `backend/` — Django REST Framework | Transactions, dashboard, reports, budgets, savings goals, voice, the assistant and notifications ([API_REFERENCE.md](docs/API_REFERENCE.md), [REPORTING.md](docs/REPORTING.md), [BUDGETS.md](docs/BUDGETS.md), [SAVINGS.md](docs/SAVINGS.md), [VOICE.md](docs/VOICE.md), [ASSISTANT.md](docs/ASSISTANT.md), [NOTIFICATIONS.md](docs/NOTIFICATIONS.md), [BACKEND_SETUP.md](docs/BACKEND_SETUP.md)) |
| Android app | `mobile/` — Flutter | Every feature is served, in English and Kiswahili: transactions, dashboard, reports, budgets, savings goals, **voice-first entry** for expenses, income and goals, the assistant and notifications ([mobile/README.md](mobile/README.md), [LOCALIZATION.md](docs/LOCALIZATION.md)) |

## Setup

```bash
python -m venv .venv
.venv\Scripts\activate        # Windows; use source .venv/bin/activate elsewhere
pip install -e ".[dev]"       # drop [dev] if you don't want pytest
lifepilot init
```

You can also run it without installing:

```bash
python -m lifepilot --help
```

## Quick start

```bash
lifepilot init                                        # create the DB + starter rules
lifepilot import sample_data/transactions.csv --account current
lifepilot report summary --month 2026-11
lifepilot report categories --month 2026-11
```

```
Summary - 2026-11-01 to 2026-11-30
  Income          3,650.00
  Expenses        1,712.75
  Net             1,937.25
  Saved             53.1%
  (17 transaction(s); transfers excluded)
```

## Commands

| Command | What it does |
| --- | --- |
| `init` | Create the database and seed starter rules (`--no-seed` to skip) |
| `add DESCRIPTION AMOUNT` | Record one transaction (`--date`, `--account`, `--category`, `--notes`) |
| `import PATH` | Import a CSV export (`--dry-run` to preview) |
| `list` | List transactions, filtered by date, category, account or text |
| `recategorize` | Re-run the rules (`--all` to revisit already-categorized rows) |
| `set-category ID CATEGORY` | Override one transaction's category |
| `delete ID` | Delete a transaction |
| `rules list\|add\|rm\|seed` | Manage categorization rules |
| `budget list\|set\|rm` | Manage monthly budgets per category |
| `report summary\|categories\|trend\|year\|budget` | Reports |
| `serve` | Browse the reports in a local web UI |

Every command accepts `--db PATH`. Date ranges accept either `--month YYYY-MM` or
`--from`/`--to`.

### Amounts

Expenses are negative, income positive:

```bash
lifepilot add "Blue Bottle Coffee" -5.40
lifepilot add "Side project invoice" 450.00 --date 2026-11-22
```

### Importing

Columns are detected from the header (`date`/`transaction date`/`posted date`,
`description`/`payee`/`memo`, `amount`, or separate `debit`/`credit` columns). When
detection guesses wrong, say so explicitly:

```bash
lifepilot import export.csv --date-column "Posting Date" --amount-column "Value"
lifepilot import export.csv --flip-signs        # export writes expenses as positive
lifepilot import export.csv --dry-run           # parse and print, write nothing
```

Unparseable rows are reported as warnings with their line number and skipped; the
rest of the file still imports. Duplicates are detected by a fingerprint of
date + description + amount + account, so overlapping statement exports are safe
to re-import.

### Categorization

A rule is a pattern plus a category. Substring patterns match case-insensitively;
`--regex` patterns are matched with `re.search`. The lowest `--priority` number
wins, so a specific rule can beat a general one:

```bash
lifepilot rules add "uber eats" dining --priority 10
lifepilot rules add "uber" transport              # priority 100 by default
lifepilot rules add "^SQ \*" shopping --regex
lifepilot recategorize
```

`recategorize` only touches uncategorized transactions, so manual corrections via
`set-category` survive; pass `--all` to let the rules overwrite them.

### Budgets

```bash
lifepilot budget set groceries 180
lifepilot report budget --month 2026-11
```

```
CATEGORY     BUDGET     SPENT    LEFT       USED
---------  --------  --------  ------  ---------
dining        80.00     93.90  -13.90  117% OVER
groceries    180.00    197.37  -17.37  110% OVER
housing    1,200.00  1,150.00   50.00        96%
```

## Web UI

```bash
lifepilot serve --open        # http://127.0.0.1:8765/
```

| Route | What it shows |
| --- | --- |
| `/` | Dashboard: net for the month, income/expenses/savings tiles, spending by category, a 12-month income-vs-expenses chart, budget meters, recent transactions |
| `/year` | Yearly trends: spending month by month with the year's average, this year against last year, spending by category, and every year side by side |
| `/transactions` | Full transaction list for a month, filterable by category and description |
| `/api/report?month=YYYY-MM` | The month's numbers as JSON, for scripting |
| `/api/year?year=YYYY` | The year's monthly series, prior year and totals as JSON |

`--host` (default `127.0.0.1`), `--port` (default `8765`) and `--db` all apply.

Notes on how it behaves:

- **Read-only.** The server renders reports and never writes to the database.
  Recording and editing stay in the CLI.
- **Loopback by default, and no authentication.** The pages show your finances,
  so binding anything other than localhost prints a warning - put it behind
  something that authenticates before you expose it.
- **No dependencies, nothing from the network.** It runs on `http.server`, the
  charts are server-rendered SVG and CSS, and a Content-Security-Policy of
  `default-src 'none'` blocks any outbound request. Descriptions imported from
  CSV are HTML-escaped and tooltips are built with `textContent`, so an odd
  merchant name can never become markup.
- **Usable without JavaScript.** The month picker is a plain GET form, and every
  chart has a "Table" toggle holding the same values as text - hover is never
  the only way to read a number.
- **Follows your system light/dark setting**, with a toggle that overrides it.

The month selector is the only filter and it scopes the whole page. Months come
from the data, so the picker only offers months you actually have transactions
in (plus whatever you ask for by URL).

### Yearly trends

```bash
lifepilot report year --year 2026     # the same thing in the terminal
```

The `/year` page answers "is this year costing more than last year, and when":

- **Spending by month** - one column per month, with the year's monthly average
  drawn as a labelled reference line.
- **Year over year** - this year's monthly spending against last year's.
- **Spending by category** for the whole year, and a row per year side by side.

A month with no transactions draws no column and breaks the line rather than
plotting 0.00 - an untouched month is not a month you spent nothing in, and
zero-filling would drag the line to the axis for every month still to come.

Two conventions hold across every chart: income is always blue and spending
always orange, so a color never changes meaning between charts; and last year is
drawn in a de-emphasis gray rather than a third color, because it is context for
the current year rather than a second thing of equal weight.

## Notes on the numbers

- **Transfers are excluded** from summaries, category breakdowns and trends. Money
  moved between your own accounts is neither income nor spending, and counting it
  skews every total. The seeded rules put anything matching `transfer` into the
  `transfers` category.
- **Expense figures are positive magnitudes** in reports (`Expenses 1,712.75`),
  while `Net` keeps its sign so a deficit reads as negative.
- **Budgets cover expenses only** and are compared per calendar month.

## Project layout

```
src/lifepilot/
  cli.py          argparse CLI; one cmd_* function per subcommand
  db.py           SQLite schema and queries
  models.py       Transaction / Rule / Budget, date parsing
  money.py        cents <-> text, no floats
  importers.py    CSV reading and column detection
  categorize.py   rule matching and the starter ruleset
  reports.py      summaries, category breakdowns, trends, budget vs actual
  web.py          read-only http.server app + JSON endpoint
  render.py       HTML/SVG rendering for the web UI
  static/         app.css, app.js (served by web.py)
  wording.py      two languages: the mechanism and the shared tables
  refusals.py     every sentence the engine says no with, in both
  phrases.py      the CLI's and the dashboard's own words, in both
tests/            pytest suite (966 tests)
sample_data/      an example CSV export
data/             your database lives here (gitignored)
```

## Tests

```bash
pytest                               # 966 tests
LIFEPILOT_LANGUAGE=sw pytest         # the same, with the CLI's default flipped
```

The suite pins `LIFEPILOT_LANGUAGE=en` per test, so the English
assertions do not depend on the locale of the machine running them —
and `tests/test_phrases.py` asks for Kiswahili explicitly where it
wants it.

## Data location

The database is `data/finance.db` by default. Override per-command with `--db`, or
globally with the `LIFEPILOT_DB` environment variable. `.gitignore` excludes
`data/*.db` and `data/*.csv` so real financial data is never committed.

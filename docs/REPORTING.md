# Reporting: how the figures are produced

Every number on the dashboard and the reports screen is computed in Python,
by `lifepilot.reports` and `lifepilot.services`, and sent to the app already
worked out. This document is the rules behind them — what counts, where the
edges of a period are, and when a figure is deliberately withheld.

`API_REFERENCE.md` is the wire format. This is the reasoning.

---

## 1. The figures

| Figure | How |
|---|---|
| **Income** | Sum of positive amounts in the window and currency. |
| **Expenses** | Sum of negative amounts, returned as a **positive magnitude** — "spent 420,000" reads better than "spent -420,000". |
| **Net movement** | Income − expenses. Keeps its sign, so a deficit shows as negative. |
| **Count** | Transactions in the window, both sides. |

**Net movement is not a balance.** LifePilot records what the user enters
and has no connection to any bank or wallet, so it cannot know what anyone
holds. Every screen that shows the figure says so next to it, and nothing in
the API is called `balance`.

### What is excluded

Transfers. `reports.summary` drops the `transfers` category by default,
because money moved between your own accounts is neither income nor
spending, and counting it skews every total. The app's category list has no
"transfers", so this only affects rows imported from a CSV by the CLI — but
it is the engine's long-standing rule and the API inherits it.

The one place it does **not** apply is the transactions list's own totals
(Phase 13): a strip that says "spent 40,000" above rows that visibly total
55,000 destroys trust in every other figure on the screen. A list totals
exactly what it lists.

---

## 2. Where periods begin and end

One place decides: `lifepilot.periods`. A client that worked out its own
month boundaries would eventually disagree with the server about what
October was.

| Period | From | To |
|---|---|---|
| Day | the date | the same date |
| Week | **Monday** | Sunday |
| Month | the 1st | the last day (28, 29, 30 or 31) |
| Year | 1 January | 31 December |
| Custom | the given start | the given end |

**Both ends are inclusive.** The storage layer compares `date >= start AND
date <= end`; a half-open range would silently drop the last day.

A request sends a **kind** and an **anchor** — any day inside the window —
rather than two dates. The 17th resolves to the whole of November. The
response echoes the window that was used.

### "Today", and timezones

Transactions carry a plain date, not an instant: a person records lunch on a
day, not at an offset. So nothing in the reporting layer converts between
timezones.

The one place a timezone matters is deciding what day it is now — which
decides whether a window is still running and which trend columns have
happened. The **client sends `today`**, because the phone is where the user
is: at 01:00 on 1 December in Dar es Salaam, a server in UTC is still in
November. Without it, the server's configured timezone decides, which is a
deployment setting rather than a guess about the user.

### The previous period

"Versus last month" means the same calendar unit one step back, not the
preceding thirty days: February against January is the comparison people
make, even though February is shorter. January goes back to December of the
previous year. A custom range, having no calendar unit, gets the same number
of days ending the day before it starts.

---

## 3. Currency

A report is about **one** currency. Shillings and dollars cannot be added
without an exchange rate, and LifePilot has none — so it never invents one.

- If the client names a currency, that one is used.
- Otherwise the currency with the most records in the window wins — the
  account's working currency, in every ordinary case.
- Anything else present is listed in `other_currencies` so the screen can
  say it is not showing them, rather than quietly leaving them out.

Amounts are integers in the currency's own minor units, and
`currency_digits` travels with every response so a client can format a
currency it has no table for. TZS has no subunit: `12500` is TSh 12,500.

---

## 4. Category breakdown

Expenses only, grouped by category, largest first, with a rank and a share
of total spending.

The share is divided on the server. A period with no spending produces an
**empty list** rather than a list of zeros, which is also why there is no
division by zero to guard against: there is nothing to divide.

A category's label comes from the catalogue in `lifepilot.categories`,
scoped to the side of the ledger the row is on — "other" exists on both.

---

## 5. Trend columns

| Period | Columns |
|---|---|
| Day | none — a single figure is not a shape |
| Week | 7, one per day |
| Year | 12, always, January to December |
| Month, Custom | up to 6 even buckets |

Up to six for a month because thirty-one labels do not fit across a phone.
The columns tile the window exactly once — no gaps, no overlaps — so the
chart and the total underneath it agree.

### Nulls are not zeros

A column with no records carries `null`, and so does a column that has not
happened yet. A Thursday that has not arrived is not a day on which nothing
was spent; drawing it as zero states something untrue and drags a trend line
to the axis for the rest of the year. The app renders null as a break.

This is also why an annual chart has twelve entries even in March: the
months that have not happened are present and null, so the chart has twelve
slots that line up with twelve names.

---

## 6. Comparisons

Both windows are read in the same currency. For each of income, expenses and
net the response carries the earlier figure, the later figure, the absolute
difference, and a relative change.

### When a percentage is withheld

`percent_change` is **null** when the baseline is zero. "Up 100% from
nothing" is not a fact, and printing it is how comparison screens mislead.

When the baseline is negative — a month that ended 40,000 down, followed by
one that ended 10,000 up — the ratio uses the magnitude of the baseline and
the sign comes from the movement. A percentage there is still a weak
statement, which is why the absolute difference is always present and is
what the screens lead with.

### When a comparison is marked untrustworthy

A window is `is_complete: false` if it is still running, or if it holds no
records at all. Measuring a finished year against eleven months of another
produces a confident number that means nothing, so the client is told and
says so rather than drawing it quietly.

### Direction

Income up is good news; spending up is not. The two must not wear the same
colour, so the client carries `higherIsBetter` per line — a presentation
decision made from the key the server sends.

---

## 7. Averages

| Metric | Divided by |
|---|---|
| Daily average (day, week, month, custom) | the number of days in the window |
| Monthly average (year) | the number of months **with records** |

Not twelve. A year with three months of data has an average of those three;
dividing by twelve would report a quarter of the truth and make every
part-year look frugal.

A year is summarised by its months rather than its days: "about 275,000 a
month" is a figure someone can act on, "about 9,000 a day" is not.

---

## 8. Queries and performance

The work is done in SQLite, not in Python loops and not on the phone.

- **Aggregates in SQL.** `SUM(CASE WHEN amount_cents > 0 ...)` returns
  income, expenses and count in one row. Nothing fetches transactions to
  add them up.
- **One query per chart, not one per column.** `reports.bucket_series`
  groups by date across the whole span and walks the ordered buckets once;
  a twelve-column annual chart is one query, not twelve.
- **Indexes.** `idx_tx_date` serves every window filter, `idx_tx_category`
  the breakdown, and `idx_tx_currency` (schema v2) the currency filter.
- **One request per screen.** The dashboard's figures, trend and recent
  list arrive together. Six parallel fetches would be six chances to fail
  and six spinners to coordinate.
- **Custom ranges are capped** at five years, so a request for the year 1
  to 9999 is refused rather than answered slowly.

A year report over a few thousand rows is a handful of indexed aggregate
queries; at the scale a person records by hand this is immeasurably fast,
and the shape is right if it ever is not.

---

## 9. What the app still computes

Nothing, on these screens. The app formats amounts, builds labels ("Mon",
"Nov", "1–5"), chooses which metrics to show and words their captions. It
does not add, divide or rank.

`mobile/test/transactions/architecture_test.dart` enforces this: it scans
`lib/` for arithmetic on `minorUnits` and fails the build outside a short
exemption list. The API repositories are not on that list.

The exception, still, is budgets and savings goals. Their figures come from
on-device repositories that do their own arithmetic, because those features
have no endpoints yet — and the two dashboard cards that show them say so.

---

## 10. Testing

| What | Where |
|---|---|
| Period boundaries, previous windows, bucket tiling | `tests/test_periods.py` (38) |
| Totals, categories, trends, comparisons, currencies, precision, auth | `tests/test_api_reports.py` (82) |
| The engine's own aggregates | `tests/test_reports.py` (28, pre-existing) |
| Wire format both ways | `mobile/test/api/api_report_repository_test.dart`, `api_dashboard_repository_test.dart` |
| The screens over a fake socket | `mobile/test/api/live_analytics_test.dart` |

The boundary cases are the ones that matter: February in a leap year,
January's previous month, Sunday belonging to the week that started on
Monday, a year that has not finished, a month with no records at all, and a
phone in a different day from the server.

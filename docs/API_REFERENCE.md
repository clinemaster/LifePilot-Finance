# LifePilot API — v1

The REST interface the Android app talks to. Django REST Framework over the
existing Python domain layer and the existing SQLite database; see
`BACKEND_SETUP.md` to run it and `PROPOSED_SYSTEM_ARCHITECTURE.md` for why it
is shaped this way.

Base path: `/api/v1/`. Everything is JSON in and JSON out.

---

## The three rules this contract encodes

**1. Money is an integer, in the currency's own minor units.** The field is
always `amount_minor`, never `amount`. JSON numbers are IEEE-754 doubles in
most parsers, so a decimal amount would arrive already rounded. TZS has no
subunit, so `12500` is TSh 12,500; USD has two, so `12500` is $125.00. The
currency is what makes the integer readable, which is why it is never
optional in a response and why `currency_digits` travels with it.

**2. The server computes, the client formats.** Totals come down the wire
already added up. A client that re-derives a figure is a second financial
engine, and the two drift.

**3. Currencies are never added together.** `totals` is a list, one entry per
currency in the filtered set. Combining them would need an exchange rate the
server does not have, and inventing one would make up a number.

---

## Authentication

Every endpoint except `/health/` requires:

```
Authorization: Bearer <token>
```

Two kinds of token are accepted:

| Token | For | Notes |
|---|---|---|
| A **Google ID token** | the app | Verified on every request against Google's keys: signature, expiry, issuer and **audience** (`GOOGLE_SERVER_CLIENT_ID`). The verified email must match `LIFEPILOT_OWNER_EMAIL` — see *One account per installation* below. |
| A **static token** | scripts on the home server | Only when `LIFEPILOT_API_TOKEN` is set, which it is not by default. Compared with a constant-time comparison. |

### Authentication and authorisation are two steps now

They used to be one. A verified token now resolves to an **account** — a row,
created on first sign-in — and every query the server runs is scoped to that
account. Which records a caller may see is not decided at the door; it is
decided by the engine, where every function that touches a stored record takes
its owner as a required argument.

The consequence a client notices: **another account's record is a 404, never a
403.** A 403 would confirm the record exists.

A missing, expired, malformed or unauthorised credential is **401** with
`{"detail": "..."}`. The message is deliberately the same for "bad token" and
"valid token, wrong account": telling a stranger which it was confirms whose
server they found.

### One account per installation

`LIFEPILOT_OWNER_EMAIL` still admits exactly one account, so in practice a
server serves one person. That is a **configuration**, not a limitation of the
schema or the queries — it is decision D50, taken deliberately once the
multi-user work was finished, because registration policy is a product
question. Removing that one check opens registration; an allow-list of several
addresses goes in the same place.

What this means for a client: nothing to send and nothing to handle. **No
request body carries a user id, and none may** — the account comes from the
credential, including on `/account/`, which has no id in its path for exactly
that reason. A client that invented a `user_id` field would be ignored, which
a test asserts.

---

## `GET /api/v1/health/`

Unauthenticated. For a client deciding whether the server is down or its
sign-in has expired — two problems with different answers for the user.

```json
{
  "status": "ok",
  "version": "v1",
  "google_sign_in": true,
  "owner_configured": true
}
```

Says nothing about the data, the account or the configuration beyond whether
the two required settings are present.

---

## `GET /api/v1/transactions/`

### Query parameters

| Parameter | Example | Meaning |
|---|---|---|
| `search` | `mamboz lunch` | Every word must appear in the description or the category. A second word narrows, which is what someone typing one expects. |
| `type` | `income` / `expense` | Which side of the ledger. |
| `category` | `food,transport` or repeated `?category=food&category=bills` | Any of these categories. |
| `currency` | `TZS` | One currency. |
| `from`, `to` | `2026-11-01` | Inclusive ISO date bounds. |
| `account` | `default` | The account column the CLI has always had. |
| `limit` | `50` | Page size. Default 50, capped at 200. |
| `offset` | `50` | Where the page starts. |
| `ordering` | `-date` | One of `date`, `-date`, `amount`, `-amount`, `created_at`, `-created_at`. Default `-date`. |

A value the server does not recognise is a **400**, not silence: a client
that asks for `type=expence` and gets everything has a bug that looks like a
data problem.

### Response

```json
{
  "count": 137,
  "total_count": 412,
  "limit": 50,
  "offset": 0,
  "next_offset": 50,
  "totals": [
    {
      "currency": "TZS",
      "currency_digits": 0,
      "income_minor": 2150000,
      "expense_minor": 637000,
      "net_minor": 1513000,
      "count": 137
    }
  ],
  "results": [ /* transactions, newest first */ ]
}
```

- `count` — rows matching the filter, across every page.
- `total_count` — rows with no filter at all. The two together are what let a
  client tell "you have recorded nothing yet" from "nothing matches that
  search", which need different words and different ways out.
- `next_offset` — where the next page starts, or `null` on the last one.
- `totals` — the **whole filtered set**, not the page. A figure that changed
  as the user scrolled would be worse than no figure. Expenses are a positive
  magnitude and `net_minor` keeps its sign, matching the reporting layer.

---

## The transaction object

```json
{
  "id": 41,
  "type": "expense",
  "amount_minor": -12000,
  "currency": "TZS",
  "currency_digits": 0,
  "category": "food",
  "category_label": "Food",
  "description": "Lunch at Mamboz",
  "notes": "",
  "account": "default",
  "date": "2026-11-20",
  "created_at": "2026-11-20T09:14:02+00:00",
  "updated_at": "2026-11-20T09:14:02+00:00",
  "status": "confirmed",
  "schedule_id": null,
  "merchant": "Mamboz",
  "payment_method": "cash",
  "payment_method_label": "Cash"
}
```

`status` is `confirmed` or `scheduled` (Release 2 Phase B). `confirmed`
means this records money that moved, and is what every figure in every
report is computed from. `scheduled` means a repeating schedule wrote it
and nobody has said the money arrived yet: it is in the ledger, it is
**not** in any total, and `POST /transactions/{id}/confirm/` is how it
becomes one. Every row written before Phase B, and every row a person
types, is `confirmed`.

`schedule_id` is the repeating schedule that wrote this, or `null` for a
row somebody entered by hand. It is what makes *identify recurring
transactions separately from manually entered transactions* an id rather
than a guess.

`amount_minor` is **signed** on the way out: negative is money out. A client
colours and prefixes from the sign and should not have to pair two fields to
know which way round a figure goes. `type` is derived from that sign rather
than stored, so the two cannot contradict each other.

`created_at` falls back to the transaction date for rows written before the
timestamp columns existed (schema v1), so a client can always sort and show
something true.

`merchant` is who the money went to or came from, in whatever words were
used — free text, because a product that only accepts names it has heard
of cannot record the shop on the corner. `payment_method` is one of
`cash`, `mobile`, `bank`, `card`, or **`null`** when nothing was said:
the column's sentinel for *nobody was asked* is the empty string, and a
client reading `""` would have to be told what it means, so it is sent
the way `schedule_id` is. `payment_method_label` is the server's English
word for it — a fallback, like `category_label`, for a method a newer
server knows and a client does not. All three arrived in Release 2 Phase
G, additively: a row written before it carries no merchant and no method,
which is the truth about it rather than a gap.

The *provider* — M-Pesa, NMB, a particular bank — is a **merchant**, not
a method. A method people can filter by has to be a closed list; the name
of the thing they paid through does not.

---

## `POST /api/v1/transactions/`

```json
{
  "type": "expense",
  "amount_minor": 12000,
  "currency": "TZS",
  "category": "food",
  "date": "2026-11-20",
  "description": "Lunch at Mamboz",
  "notes": "",
  "merchant": "Mamboz",
  "payment_method": "cash",
  "idempotency_key": "txn-local-8f21"
}
```

| Field | Required | Notes |
|---|---|---|
| `type` | yes | `income` or `expense`. Decides the sign. |
| `amount_minor` | yes | The **magnitude**. A signed value is read as its magnitude, so echoing a response back does the expected thing rather than flipping the sign. Must not be zero, must be a whole number. |
| `date` | yes | ISO. |
| `category` | yes | Must exist on `type`'s side of the ledger. `"other"` exists on both. |
| `currency` | no | Defaults to `TZS`. |
| `description`, `notes`, `account` | no | |
| `merchant` | no | Free text, up to 120 characters. |
| `payment_method` | no | One of `cash`, `mobile`, `bank`, `card`, or blank for *nobody was asked*. Anything else is a field-keyed **400** in the reader's language. |
| `idempotency_key` | no | See below. |

A `PATCH` that sends `merchant` or `payment_method` **blank clears it**,
which is what clearing means — and one that leaves them out keeps what
the row already carries. Neither joins the content fingerprint: a CSV
import knows neither, so folding them in would hash an imported row
differently from the same row re-imported after somebody filled in a
merchant by hand.

**201** with the stored transaction on success.

### Idempotency

A retried request carrying the same `idempotency_key` returns the record the
first attempt created, with **200** instead of 201 — the request succeeded,
but nothing was created this time. A phone whose connection dropped mid-save
gets the same body either way.

Without a key, two identical entries are two entries: a second identical
coffee on the same day is a real coffee. (The content fingerprint that makes
CSV imports skip rows they have already imported is not used on this path,
for exactly that reason.)

---

## `GET`, `PATCH`, `DELETE /api/v1/transactions/{id}/`

`PATCH` takes any subset of the create fields; anything omitted is left as it
is. **404** for a record that is not there, **204** for a successful delete.

Changing `type` moves the record to the other side of the ledger, where the
old category may not exist — that is a **400** naming `category`, rather than
silently filing income under "Groceries".

---

## `GET /api/v1/categories/`

```json
{"results": [
  {"id": "food", "label": "Food", "type": "expense",
   "group": "everyday", "retired": false, "custom": false},
  {"id": "custom:shule", "label": "Shule", "type": "expense",
   "group": "mine", "retired": false, "custom": true}
]}
```

The shipped list first, then **this account's own** (Release 2 Phase E2).
The shipped half is the same list the app has, served anyway because the
app is the thing that cannot be redeployed: a category added there appears
in a filter sheet without a store release.

`"other"` appears twice, once per side. The id alone does not identify a
category, so every lookup is scoped by the transaction's type.

`group` is the order a picker should show them in, and `mine` is last.
`retired` means *resolved but no longer offered* — keep rendering a row
filed under one, never put it in a picker. `custom` is derived from the
`custom:` prefix on the id, and is a convenience rather than a second
fact.

## `GET /api/v1/categories/custom/` · `POST /api/v1/categories/custom/`

```json
{"results": [
  {"id": 4, "category": "custom:shule", "label": "Shule", "type": "expense"}
]}
```

`POST {"type": "expense", "label": "Shule"}` answers `201` with one of
those rows.

**Two ids on one object.** `id` is the row, which is what the delete below
addresses; `category` is what lands in `transactions.category` and is what
every other endpoint speaks. The label is **not translated** — a user's
own word has no translation — and these categories have no icon of their
own, so a client falls back to the one it uses for an id it does not know.

Refusals, all keyed on `label`: `category.custom.unreadable` (a name with
no letters or digits in it — the id is derived from the name, so there has
to be one), `category.custom.too_long`, `category.custom.duplicate` (the
account, or the shipped list, already has that name on that side), and
`category.custom.limit`.

## `DELETE /api/v1/categories/custom/{id}/`

```json
{"deleted": "custom:shule", "label": "Shule",
 "moved": {"transactions": 3, "budget_plans": 1}, "moved_total": 4}
```

**Two requests when anything points at it.** The first answers `400` with
`category.custom.in_use`, whose sentence carries the count. The second
sends `{"refile_to": "education"}` — in the body or as `?refile_to=` — and
moves every row before deleting the category.

Refusing is not `RESTRICT` and not a silent reassignment to `other`:
either would be the product deciding what happens to somebody's records.
Four tables are counted and moved — transactions, budget plans, recurring
schedules and keyword rules — and the schedule is the one that matters
most, because an active one left pointing at a deleted category would go
on writing transactions into something no picker offers.

`404` when the account has no such category. A category nothing points at
needs no `refile_to`.

## `GET /api/v1/currencies/`

```json
{
  "default": "TZS",
  "results": [{"code": "TZS", "symbol": "TSh", "decimal_digits": 0}, ...]
}
```

---

## Reporting

Five endpoints, not nine. Daily, weekly, monthly and custom differ only in
where the window's edges fall, which is a parameter rather than a path —
`/reports/summary/?period=day|week|month|year|custom`. The ones with their
own path return genuinely different shapes.

`REPORTING.md` has the calculation rules, the date boundaries and the
comparison semantics. This is the wire format.

### The window

Every reporting endpoint takes the same window parameters:

| Parameter | Meaning |
|---|---|
| `period` | `day`, `week`, `month`, `year` or `custom`. Defaults to `month`. |
| `anchor` (or `date`) | Any day inside the window. The 17th resolves to the whole of that month; nobody has to send the 1st. |
| `from`, `to` | A `custom` range, inclusive at both ends. |
| `currency` | Which currency the report is about. Defaults to the one with the most records in the window. |
| `today` | The date on the device. See below. |

**`today` matters.** It decides what is still running, which trend columns
have happened, and what "this month" means when no anchor is given. The app
sends the date it is showing, because the phone is where the user is: at
01:00 on the 1st in Dar es Salaam, a server in UTC is still in last month.
Absent it, the server's configured timezone decides.

Every response echoes the window it actually used, so a screen labels what
was computed rather than what it thinks it asked for.

### `GET /api/v1/reports/summary/`

```json
{
  "period": {"kind": "month", "from": "2026-11-01", "to": "2026-11-30", "days": 30},
  "currency": "TZS",
  "currency_digits": 0,
  "other_currencies": ["USD"],
  "is_in_progress": true,
  "totals": {"currency": "TZS", "income_minor": 2150000, "expense_minor": 637000,
             "net_minor": 1513000, "count": 10},
  "previous": {"...totals for the window before this one..."},
  "previous_period": {"kind": "month", "from": "2026-10-01", "to": "2026-10-31", "days": 31},
  "categories": [
    {"category": "housing", "label": "Housing", "amount_minor": 450000,
     "share": 0.706, "count": 1, "rank": 1}
  ],
  "points": [
    {"from": "2026-11-01", "to": "2026-11-05", "month": null,
     "income_minor": 2150000, "expense_minor": 450000, "count": 2},
    {"from": "2026-11-16", "to": "2026-11-20", "month": null,
     "income_minor": null, "expense_minor": null, "count": null}
  ],
  "metrics": {
    "transaction_count": 10,
    "daily_average_expense_minor": 21233,
    "daily_average_income_minor": 71667,
    "largest_category": "housing",
    "largest_category_share": 0.706
  }
}
```

**`points` are nullable on purpose.** A column with no records, or one that
has not happened yet, carries `null` rather than `0`. A Thursday that has
not arrived is not a day on which nothing was spent, and a chart that draws
it as zero states something untrue. The app renders null as a break.

How many columns: a day has none (a single figure is not a shape), a week
has seven, a year has twelve, a month or custom range has up to six.

**`metrics` are figures, not sentences.** The averages are divided on the
server; the labels and captions are the client's, because they are
language.

### `GET /api/v1/reports/annual/?year=2026`

```json
{
  "year": 2026,
  "currency": "TZS",
  "totals": {"...the year..."},
  "previous": {"...the year before..."},
  "months": [null, {"...February..."}, "... twelve entries ..."],
  "categories": ["...as above..."],
  "is_in_progress": true,
  "metrics": {
    "months_with_records": 2,
    "monthly_average_expense_minor": 275000,
    "monthly_average_income_minor": 850000,
    "highest_expense_month": 7,
    "highest_expense_month_minor": 350000,
    "highest_income_month": 7,
    "highest_income_month_minor": 900000
  }
}
```

`months` always has twelve entries, January to December, so a chart has
twelve slots that line up with twelve names. A month with no records is
`null` — never missing.

The averages are over the months that **have** records, not over twelve. A
year with three months of data has an average of those three; dividing by
twelve would report a quarter of the truth.

### `GET /api/v1/reports/comparison/?earlier=2025&later=2026`

Years by default. `period=month&earlier=2026-10-01&later=2026-11-01`
compares months instead; same shape.

```json
{
  "currency": "TZS",
  "earlier": {"period": {...}, "totals": {...}, "is_complete": true},
  "later":   {"period": {...}, "totals": {...}, "is_complete": false},
  "lines": [
    {"key": "income",  "earlier_minor": 1000000, "later_minor": 1500000,
     "delta_minor": 500000, "percent_change": 0.5},
    {"key": "expense", "...": "..."},
    {"key": "net",     "...": "..."}
  ],
  "categories": [
    {"category": "housing", "label": "Housing", "earlier_minor": 400000,
     "later_minor": 0, "delta_minor": -400000, "percent_change": -1.0}
  ]
}
```

`percent_change` is **null** where a percentage would mislead: a zero
baseline has no "up 100% from nothing". Where the baseline is negative, the
ratio uses its magnitude and the sign comes from the movement.

`is_complete` is false for a window that is still running or has no records
in it. Measuring a finished year against eleven months of another produces
a confident number that means nothing, and the client says so rather than
drawing it.

### `GET /api/v1/reports/categories/`

The breakdown on its own, for a drill-down: the same `totals` and
`categories` as `/reports/summary/`, without the trend or the metrics.

### `GET /api/v1/reports/years/`

```json
{"results": [2026, 2025, 2023]}
```

Years that hold records, newest first, so a year picker cannot offer two
empty ones.

### `GET /api/v1/dashboard/summary/`

Everything `/reports/summary/` returns for the selected period, plus:

```json
{"recent": ["...the five most recent transactions..."]}
```

One request answers the whole screen. The recent list deliberately ignores
the period: "recent activity" means recent, and someone switching to the
year view is not asking to see January again.

The dashboard's budget and savings cards are **not** in this response.
Those features have no backend yet, and the app builds them from on-device
data and says so on the cards.

---

## Budgets

Seven endpoints. The model, the calculation rules and the status
thresholds are in `BUDGETS.md`; this is the wire format.

| Method | Path |
|---|---|
| GET, POST | `/api/v1/budgets/` |
| GET, PATCH, DELETE | `/api/v1/budgets/{id}/` |
| GET | `/api/v1/budgets/summary/` |
| GET | `/api/v1/finance/counts/` |
| GET | `/api/v1/budgets/months/` |

Query parameters on the list and the summary: `month=2026-11` (or `year=`
and `month=` separately), `currency`, `budget_type`, `category`, `status`,
and `today` — the device's date.

### The budget object

```json
{
  "id": 2,
  "budget_type": "category",
  "category": "food",
  "category_label": "Food",
  "name": "Food",
  "amount_minor": 250000,
  "spent_minor": 185000,
  "remaining_minor": 65000,
  "overspend_minor": 0,
  "utilization": 0.74,
  "utilization_percent": 74,
  "status": "on_track",
  "currency": "TZS",
  "currency_digits": 0,
  "period_type": "monthly",
  "month": "2026-11",
  "period_start": "2026-11-01",
  "period_end": "2026-11-30",
  "is_recurring": false,
  "transaction_count": 12,
  "note": "",
  "created_at": "2026-11-01T08:00:00+00:00",
  "updated_at": "2026-11-15T10:00:00+00:00"
}
```

Nothing stores a spent figure. Every measured field is computed on read
from the transactions, which is why recording an expense needs no budget
bookkeeping and why a budget card and a report of the same month cannot
disagree.

`remaining_minor` goes **negative** once the limit is passed, and
`utilization` is **not capped** — 1.5 means 150% spent. Rounding that to
1.0 would hide the overspend the feature exists to surface.

`status` is one of `on_track`, `approaching`, `near_limit`, `over`, and
is decided by the server. Exactly 100% is `near_limit`: spending the last
shilling of a budget is not overspending.

`is_recurring` is true for a standing budget — one written without a
month, applying to every month until changed. The CLI sets these.

### Creating one

```json
{"budget_type": "category", "category": "food",
 "amount_minor": 250000, "currency": "TZS", "month": "2026-11"}
```

`budget_type` and `amount_minor` are required; `category` is required for
a category budget and refused for an overall one. `month` may be omitted
for a standing budget. **201** with the stored budget.

A second budget for the same kind, category, month and currency is a
**400** naming the field, with a sentence a form can show:

```json
{"category": ["There is already a Food budget for 2026-11. Edit that one instead."]}
```

### `GET /api/v1/finance/counts/`

Two integers, for a screen that shows two integers.

```json
{"budgets": 6, "goals": 3}
```

Takes the same `month=` and `today=` as `/budgets/summary/`, and counts
the same things that endpoint's board would: budgets that **apply to the
month**, standing ones included, and goals still being saved toward.
A finished goal is not counted — *finished* is derived from what the goal
holds against its target, never stored, so this derives it too.

**It is not a cheaper summary, it is a different question.** The Finance
hub puts *"6 budgets this month"* under one row and *"3 goals"* under
another, and read both summaries to count what came back. Measured on
2026-12-29, a cold start and one visit to the hub fetched each of those
summaries **twice** — once by the dashboard for its preview cards, once by
the hub for its counts. Sequential, by two screens, so no amount of
request-sharing on the client collapses them.

Against the same ledger: the two summaries cost **8 engine queries and
1,242 bytes**; this costs **3 and 23**. The difference is not the payload
— it is that a board measures every budget against the month's spending,
so its cost grows with the ledger, and counting rows does not.

`tests/test_api_finance_counts.py` holds both answers equal to the boards
they replaced, because two readers of one truth is how they drift.

### `GET /api/v1/budgets/summary/`

```json
{
  "period": {"month": "2026-11", "from": "2026-11-01", "to": "2026-11-30"},
  "currency": "TZS",
  "currency_digits": 0,
  "overall": { "...one budget object, or null..." },
  "results": [ "...the category budgets, most pressing first..." ],
  "total_budgeted_minor": 690000,
  "total_spent_minor": 637000,
  "total_remaining_minor": 163000,
  "utilization": 0.796,
  "utilization_percent": 80,
  "unbudgeted_spending_minor": 167500,
  "budget_count": 4,
  "counts": {"on_track": 2, "approaching": 1, "near_limit": 1, "over": 0}
}
```

`total_budgeted_minor` covers the category budgets and is deliberately
not the overall limit: someone can budget 300,000 across three categories
while their overall limit is 800,000, and both are true.

### `GET /api/v1/budgets/months/`

```json
{"results": ["2026-11", "2026-09"]}
```

Months that have a budget written for them, newest first, for a history
view. Standing budgets are not listed — they apply to every month, so
naming them would mean naming all of them.

---

## Savings goals

Nine endpoints. The model, the accounting rules and the completion
logic are in `SAVINGS.md`; this is the wire format.

| Method | Path |
|---|---|
| GET, POST | `/api/v1/savings-goals/` |
| GET, PATCH, DELETE | `/api/v1/savings-goals/{id}/` |
| POST | `/api/v1/savings-goals/{id}/contributions/` |
| POST | `/api/v1/savings-goals/{id}/withdrawals/` |
| GET | `/api/v1/savings-goals/{id}/movements/` |
| GET | `/api/v1/savings-goals/summary/` |

Query parameters on the list and the summary: `status=active|completed`,
`currency`, `due_before=2027-01-31`, and `today` — the device's date.
The movement history takes `limit`, `offset` and `movement_type`.

**A contribution is not an expense and a withdrawal is not income.**
Nothing here touches the ledger: a movement cannot appear in the
reports, move the month's net, or fill a budget bar. Nor is a goal
balance a cash or bank balance — this service has no idea where the
money physically is.

### The goal object

```json
{
  "id": 1,
  "name": "Emergency fund",
  "description": "Three months of essentials",
  "icon": "savings",
  "target_minor": 2000000,
  "saved_minor": 850000,
  "remaining_minor": 1150000,
  "contributed_minor": 900000,
  "withdrawn_minor": 50000,
  "progress": 0.425,
  "progress_percent": 43,
  "status": "active",
  "is_complete": false,
  "currency": "TZS",
  "currency_digits": 0,
  "target_date": null,
  "completed_on": null,
  "movement_count": 5,
  "last_movement_on": "2026-11-25",
  "created_at": "2026-06-12T08:00:00+00:00",
  "updated_at": "2026-11-25T10:00:00+00:00"
}
```

Nothing stores a balance. `saved_minor` is contributions less
withdrawals, measured on every read, which is why the figure on a card
and the history behind it cannot disagree.

`remaining_minor` is floored at zero — "you need −120,000 more" is not a
sentence anyone should read — while `progress` is **not capped**: 1.3
means someone saved 30% past their own target, and that is worth
knowing.

`status` is `active` or `completed`, derived from the balance rather
than stored. A withdrawal that drops a finished goal below its target
returns it to active by itself.

`completed_on` is the day the balance last reached the target, derived
by walking the movements.

### Creating one

```json
{"name": "Trip to Zanzibar", "target_minor": 600000, "currency": "TZS",
 "icon": "travel", "target_date": "2027-06-30", "initial_minor": 100000}
```

`name` and `target_minor` are required; everything else is optional.
`initial_minor` is what is already set aside — recorded as a
contribution noted "Already saved", not stored on the goal. **201** with
the measured goal.

A second goal with the same name is a **400** naming the field:

```json
{"name": ["You already have a goal called \"Emergency fund\". Open that one, or pick another name."]}
```

### Moving money

```http
POST /api/v1/savings-goals/1/contributions/
{"amount_minor": 150000, "date": "2026-11-25", "note": "Payday"}
```

```json
{
  "movement": {
    "id": 12, "goal_id": 1, "movement_type": "contribution",
    "amount_minor": 150000, "currency": "TZS", "currency_digits": 0,
    "date": "2026-11-25", "note": "Payday",
    "created_at": "2026-11-25T09:00:00+00:00"
  },
  "goal": { "...the goal, re-measured..." }
}
```

`amount_minor` is always positive; `movement_type` carries the
direction. The goal comes back with the movement so a client never has
to ask again for the balance it just changed.

`/withdrawals/` is the same shape. More than the goal holds is a **400**:

```json
{"amount_minor": ["That is more than this goal holds."]}
```

The check and the insert are one transaction, so two withdrawals
arriving at once cannot both pass.

### `GET /api/v1/savings-goals/{id}/movements/`

```json
{"count": 5, "limit": 50, "offset": 0, "next_offset": null,
 "results": ["...newest first..."]}
```

Read-only. There is no endpoint to edit or delete a movement: a
contribution that happened, happened, and a mistake is corrected by a
movement the other way.

### `GET /api/v1/savings-goals/summary/`

```json
{
  "currency": "TZS",
  "currency_digits": 0,
  "active": ["...closest to done first..."],
  "completed": ["...most recently finished first..."],
  "results": ["...both, active first..."],
  "total_target_minor": 3500000,
  "total_saved_minor": 1150000,
  "total_remaining_minor": 2350000,
  "progress": 0.328,
  "progress_percent": 33,
  "active_count": 2,
  "completed_count": 1,
  "goal_count": 3,
  "other_currencies": [{"currency": "USD", "goal_count": 1}],
  "counts": {"active": 2, "completed": 1}
}
```

The totals cover the **active** goals only: rolling the finished ones in
makes the headline climb every time one completes, which reads as
progress on what is left when it is the opposite.

`other_currencies` names goals held in another currency and never adds
them in. Nothing is converted.

---

## Repeating income and expenses

Five endpoints, plus one on a transaction. The recurrence rules (which
dates a schedule owes, how a month-end is handled, what pausing means)
are in `src/lifepilot/recurrence.py` and
`docs/RELEASE_2_PHASE_A_AND_B.md`; this is the wire format.

## Financial statements

Release 2 Phase K. An income statement, a statement of financial
position, a comparison of two periods, the postings behind any line, two
export formats and a small filing cabinet.

The rules are in `src/lifepilot/statements.py`, the rendering in
`backend/lifepilot_api/documents.py`, and the design record is
`docs/RELEASE_2_PHASE_K.md`.

| Method | Path |
|---|---|
| GET | `/api/v1/statements/income/` |
| GET | `/api/v1/statements/position/` |
| GET | `/api/v1/statements/comparative/` |
| GET | `/api/v1/statements/lines/{ledger_account_id}/` |
| GET | `/api/v1/statements/formats/` |
| GET | `/api/v1/statements/{kind}/export/` |
| GET, POST | `/api/v1/statements/saved/` |
| GET, DELETE | `/api/v1/statements/saved/{id}/` |

**Every figure is derived from the ledger**, which is what makes the
three exclusions §3 asks for structural rather than a filter: a transfer
moves between two assets, a loan between an asset and a liability, and a
principal repayment reduces a liability — none of them touches an income
or expense account. Only the **interest** part of a repayment does.

That also means a statement is **not** `reports.py`. Those endpoints
count transaction rows and are the dashboard's; these count journal
lines and are the accountant's. The interest inside a repayment is
visible to the second and invisible to the first.

### Choosing a window

One parameter, `period`, taking any of:

| `period` | with | means |
|---|---|---|
| `month` | `anchor` | the whole of that month |
| `quarter` | `anchor` | the whole of that quarter |
| `half` | `anchor` | that half of the year |
| `year` | `anchor` | that calendar year |
| `months` | `from`, `to` | first of one month to last of another |
| `custom` | `from`, `to` | exactly those two dates |

`anchor` is any day inside the window, so the 17th resolves to the whole
of that month and nobody has to send the 1st. `months` is what §5 calls
a custom month-to-month period and covers its cross-year and
multiple-consecutive-year examples — *November 2025 to February 2026* is
one window, and so is *January 2024 to December 2026*.

`day` and `week` are refused with `statement.period.unsuitable`: an
income statement for a Tuesday is a thing the arithmetic allows and
nobody wants.

### `GET /statements/income/`

§3. Income and expenses over the period, grouped into the sections
`categories.py` already defines, with each category underneath its
section.

Each line carries a **`ledger_account_id`** and a **`count`**. The id is
what `/statements/lines/{id}/` takes, which is how §3's *expand a
category and inspect the underlying transactions* works; the count tells
a client whether expanding is worth a tap.

`net` is `total_income − total_expenses` and `is_surplus` says which word
to put on it, because *surplus* and *deficit* are two names for one
signed figure and a client should not have to rediscover which.

**A currency the account holds always produces a statement**, with zeros
if nothing moved. Nil activity is not missing information — the things
that are genuinely absent are in `disclosures`.

### `GET /statements/position/`

§4. What was held and owed on `as_of`, defaulting to the device's date.

Every figure is **cumulative** — the opening balance, every posting
since, every dated valuation — which is §4's own warning honoured: *do
not calculate asset and liability balances by simply summing
transactions inside the selected reporting period*.

`balances` is `assets = liabilities + equity + income − expense` checked
against the ledger's own equity and result accounts, not restated from
the two sums. It can come out false, which is the only reason to send it.

Records are sectioned the way §4 lists them: cash, bank and mobile
money, savings and investments, land and property, vehicles and
equipment, other — and loans, mortgages and vehicle finance, cards,
other debts.

### `GET /statements/comparative/`

§6. Two periods, and what the later has to say about the earlier.

The comparison window defaults to the same calendar unit one step back —
and for a `months` span, the same number of whole months immediately
before, so *Jan–Jun 2026* compares against *Jul–Dec 2025*.
`against_from` and `against_to` override it.

**A percentage is `null` where the baseline is zero.** §6 asks to avoid
misleading percentages, and all three available answers are worse than
silence: 0% says nothing changed, and 100% or infinity say something a
reader takes as measured. The absolute difference is always sent and
always true.

The position figures are read at each period's end date, **clamped to
today** where a period is still running: §5 lets somebody select July to
December in November, and a position on the 31st of December is a date
that has not happened. `now_position.as_of` says which date was used.

### `GET /statements/lines/{ledger_account_id}/`

§3's drill-through. The postings to one ledger account in a window, each
with the `reference` its entry carries — `transaction:42` — which is what
a client turns back into a transaction it can open. Somebody else's
ledger account is a **404**, not a 403: a 403 would confirm it exists.

### `GET /statements/{kind}/export/`

§8. `kind` is `income` or `position`; `format` is `pdf` or `xlsx`.

Both call the same `services` function the JSON endpoint does, with the
same parameters — so *exported figures match the backend report
calculations* is a property of the code path rather than something to be
checked by eye.

The document carries what §8 asks for: LifePilot branding, the reader's
display name, the statement title, the period or date, the currency, the
categories, the subtotals and totals, the net worth, and the notes from
`disclosures`. The PDF is A4 with print margins; the workbook holds the
same rows with the figures as **numbers** — integer minor units, with a
`#,##0` display format derived from the currency's own decimals, so the
cell reads as the PDF does and calculates as a spreadsheet must. That is
why somebody asks for a spreadsheet, and for one phase it was not true:
every cell held the formatted string, and the status code, media type,
filename and byte count were all correct over it.

`?format=` is **this endpoint's** parameter and not DRF's. DRF reads that
name for its own renderer selection and answers 404 for a value it does
not know, so these views override the content negotiation — see
`api/negotiation.py`, where the minutes export found the same thing a
phase earlier.

A format this server cannot write answers `statement.export.unavailable`
with a sentence saying the figures are fine and a package is missing.
`GET /statements/formats/` says in advance which are available, so a
client need not offer a button that will refuse.

### `GET`, `POST /statements/saved/` and `GET`, `DELETE /statements/saved/{id}/`

§9. A statement somebody issued, kept with the figures it said at the
time and the parameters that made it.

**There is no `PATCH`.** §9 exists to stop an issued report changing, and
an endpoint that edited one would be the hole in it. A client does not
send the figures either: the server re-reads them from the ledger and
stores its own answer, which is what makes a saved copy evidence rather
than an assertion.

`GET /statements/saved/{id}/` is the point of the whole section. It
returns the copy **as it was issued**, what the same parameters say
**now**, and `differs`. A correction posted after the fact is the
ordinary reason they would disagree — a reversal is dated at the
*original* entry's date, so putting a March mistake right in July
genuinely changes what a March statement says. Nothing is frozen and
nothing is hidden.

### What a reader is told (§10)

Every statement carries `disclosures`, each with a stable `kind`, a
`count` or `code`, and a `note` already worded in the reader's language.

| `kind` | means |
|---|---|
| `unposted_transactions` | confirmed transactions naming no account, so not in these figures |
| `stale_valuation` | assets last valued more than eighteen months ago |
| `unconverted_currency` | a currency with no rate, shown on its own |
| `out_of_balance` | the books do not balance for a currency |

`is_reliable` is false only for the last. The other three are things a
reader should know and can act on, and a statement carrying them is
still a true statement of what is recorded — §10 asks for missing
information to be *identified*, not for a statement to be withheld.

## A financial position

Release 2 Phase I. What somebody owns, what they owe, and the double entry
underneath. Fourteen endpoints.

The rules are in `src/lifepilot/positions.py` and the design record is
`docs/RELEASE_2_PHASE_I.md`; this is the wire format.

| Method | Path |
|---|---|
| GET | `/api/v1/position/` |
| GET | `/api/v1/position/history/` |
| GET | `/api/v1/position/kinds/` |
| POST | `/api/v1/position/opening-balance/` |
| GET, POST | `/api/v1/position/accounts/` |
| GET, PATCH | `/api/v1/position/accounts/{id}/` |
| GET, POST | `/api/v1/position/assets/` |
| GET, PATCH | `/api/v1/position/assets/{id}/` |
| POST | `/api/v1/position/assets/{id}/valuation/` |
| POST, DELETE | `/api/v1/position/assets/{id}/documents/` |
| GET, POST | `/api/v1/position/liabilities/` |
| GET, PATCH | `/api/v1/position/liabilities/{id}/` |
| POST | `/api/v1/position/liabilities/{id}/adjustment/` |
| POST | `/api/v1/position/entries/{id}/reversal/` |
| GET | `/api/v1/position/reconcile/` |
| GET, POST | `/api/v1/position/rates/` |
| POST | `/api/v1/position/rates/fetch/` |
| POST | `/api/v1/position/exchange/` |
| DELETE | `/api/v1/position/rates/{id}/` |

### Every amount is an integer in a currency's minor unit

Rule 2, and a balance carries its currency with it:

```json
{"amount_minor": 400000, "currency": "TZS", "currency_digits": 0}
```

`interest_rate_bp` is the one figure that is not money and is still an
integer: **basis points**, so 12.5% is `1250`. A rate stored as `0.125`
is the one field on a loan that would have reintroduced a float.

### There is no endpoint that sets a balance

A record gets an opening balance **once**, and after that every change is
a posting that leaves the previous figure standing:

- `POST /position/assets/{id}/valuation/` restates what an asset is
  worth, dated, posting only the difference;
- `POST /position/liabilities/{id}/adjustment/` restates what is left to
  pay;
- `POST /position/entries/{id}/reversal/` undoes an entry by posting its
  mirror image, and keeps both.

A second `POST /position/opening-balance/` for the same record is refused
with `position.opening.already_set`, which names the adjustment as the
thing to do instead. §7 of the directive asks that corrections be
auditable, and the way to make that true is to offer no unauditable
alternative.

There is also **no journal endpoint**. Every line this product writes
comes from a named operation on a named record.

### `GET /position/`

The review step: every record, the totals per currency, and whether the
books balance.

```json
{
  "totals": [
    {
      "currency": "TZS",
      "currency_digits": 0,
      "assets_minor": 25400000,
      "liabilities_minor": 12000000,
      "net_worth_minor": 13400000,
      "balances": true
    }
  ],
  "accounts": [],
  "assets": [],
  "liabilities": [],
  "possible_duplicates": [],
  "is_empty": false
}
```

**`totals` is a list and never a sum.** There are no exchange rates in
this product; two currencies are two positions reported side by side,
which is the same refusal `reports.py` already makes for its own totals.

**`balances`** is `assets = liabilities + net worth` for that currency,
computed rather than asserted — so a ledger that somehow went out of
balance says so on the screen that reads it rather than quietly reporting
a wrong net worth.

**`possible_duplicates`** names assets filed under *cash and equivalents*
or *savings and investments* while the account also holds financial
accounts. Reported, never refused: somebody may hold cash in a tin that
is in no account they have recorded.

### `GET /position/history/`

§8's audit history, newest effective date first, paged fifty at a time
with `offset`. Each entry carries its lines, each line the ledger account
it moved and which side.

`source` is one of `opening`, `valuation`, `adjustment` or `reversal`,
and `reverses_id` points at the entry a reversal undoes.

**`ledger_account_name` is written for the reader, and it is the one field
here that is.** Two kinds of account meet on an entry: a record's own,
called whatever the owner called it and sent back exactly as typed, and a
**system** account, whose stored name is its key -- `opening_balances` --
because the engine has no reader to word it for. So this field carries
*Opening balances* or *Salio za kuanzia* according to `Accept-Language`,
the way a refusal does. It is the same exception a notification is, in
reverse: a notice is stored as a shape and worded by the app, and this is
stored as a key and worded by the server, because the app cannot be
expected to have a word for a system account a newer server invents.

### Reading a position as it was — `?as_of=`

Release 2 Phase J, §5. `GET /position/?as_of=2026-03-31` answers with the
position as it stood on that date: only entries whose **effective date**
is on or before it are counted, so a transaction recorded in June for a
May date moves May and not April, and one recorded in June for June does
not move March at all.

Two fields come back with it:

- **`as_of`** echoes the date, and is `null` for a reading of today, so a
  client can tell a historical answer from a current one without keeping
  track of what it asked.
- **`opened_after`** names the accounts that did not exist yet. They are
  still in `accounts`, with a balance of nothing, rather than being left
  out — §6 asks for a limitation to be disclosed instead of invented, and
  a reader who sees an account at zero knows more than one who sees a
  shorter list.

A date in the future is refused with `position.as_of.in_future`. Send
`today` as the device's date, as every endpoint in this product takes it;
without it the server's own date decides, which is wrong for a client in
another time zone.

### Reading it in one currency — `?currency=`

§8. `GET /position/?currency=TZS` adds a converted view **beside** the
originals and never in place of them:

- `totals` is unchanged — *preserve the original amount and currency*;
- `converted` holds one row per source currency, each carrying
  `from_currency` and the `rate` used (`from_minor`, `to_minor`,
  `effective_on`) — *record the exchange rate and effective date*;
- `combined` is the sum of them, and is **null** when any currency could
  not be converted — *avoid combining different currencies without
  conversion*;
- `unconvertible` names the pairs with no rate on record — which is how a
  reader tells *nothing to convert* from *no rate for this*.

The rate used is the newest one **effective on or before the reading's
date**, so a historical position converts at the rate that was in force
then rather than the one in force now. A missing rate is reported and
never raised: one currency without a rate must not make a whole position
unreadable.

These keys are absent unless `currency` was asked for, rather than
present as nulls, so a client that did not ask has nothing to ignore.

### `GET /position/reconcile/`

§7. Checks the books against themselves and reports what does not agree.
It **writes nothing**, and there is deliberately no `POST` beside it and
no `fix` parameter: the directive asks for an imbalance to be
*investigated rather than silently adjusted*, the only legitimate reason
this ledger disagrees with itself is a defect, and a defect papered over
with a balancing entry is one nobody will ever find.

Five lists, each a different way for a ledger to be wrong:

| | |
|---|---|
| `unbalanced_entries` | debits and credits that do not match |
| `orphaned_lines` | a line pointing at no ledger account of this owner's |
| `unposted_transactions` | a confirmed transaction naming an account, with no standing entry |
| `doubled_transactions` | more than one standing entry under one transaction |
| `currencies_out_of_balance` | `assets = liabilities + equity + income - expense` failed |

`is_reconciled` answers the one question, so a client does not have to
decide which of five lists makes a ledger wrong. The first three should
never be non-empty — they are invariants this code enforces on the way in
— and the point of checking them is to be able to say so; the last two
are about the *relationship* between two tables, which nothing enforces.

**It reads the whole history**, which no other endpoint here does: *is
anything wrong anywhere* has no answer from the first fifty rows. It
belongs behind a button somebody presses.

### `GET`, `POST /position/rates/` and `DELETE /position/rates/{id}/`

§8's *documented exchange rates*. A rate is **two integers**, each in its
own currency's minor unit: *1 USD = 2,550 TZS* is `from_minor: 100`,
`to_minor: 2550`. Rule 2 applied to something that is not money — no
scale for a reader to agree on, and exactly what a bureau's board says.
`source_digits` and `target_digits` travel with it for the reason
`currency_digits` travels with every amount.

**Appended, never updated.** A rate is a fact about a date, so correcting
one means recording the right one for that date and both stay — the same
decision an asset's valuation history rests on. Two rates for one pair on
one day is allowed and the newer row wins.

A pair is answered by its **inverse** when the forward direction is not
recorded, so a table holding USD→TZS answers a TZS→USD question without
anybody storing the reciprocal — which would be a second figure to keep in
step, and one that cannot be exactly the reciprocal of the first in
integers.

`DELETE` is allowed, unlike on a journal entry, because a rate records
nothing that happened to anybody's money.

A rate now carries **`rate_source`**: the name of whatever said so, or
**null** where somebody typed it. §5's *exchange-rate source
identification*, and null rather than `""` for the usual reason — a
client reads null as *nobody else said this* and would read an empty
string as a provider whose name it cannot find.

### `POST /position/rates/fetch/`

§5's *live exchange-rate retrieval*. Takes a pair and an optional
`effective_on` (defaulting to the device's today) and **no figures** —
the point of asking is that the client does not know them.

It **records** the answer rather than returning a figure the ledger has
not seen: a rate that converted a report once and was never stored is a
report nobody can reproduce. So this is a `POST`, which is honest twice
over — the call has a side effect, and it costs money or a rate limit at
whoever is on the other end, both of which a cache or a retry would do
silently behind a `GET`.

**On every deployment of this product it refuses.** The only provider
shipped is `manual`, which fetches nothing and answers
`rate.fetch.unavailable` — a sentence with the way forward in it: *record
one yourself and it will be used*. That is §14's *do not introduce mock
exchange rates into production* kept structurally; there is nothing to
configure `LIFEPILOT_RATE_PROVIDER` to. See
`backend/lifepilot_api/rates.py`, the **seventh** provider seam, shaped
like the six before it.

A provider that answers for a different date than the one asked for is
believed. A Sunday has no fixing, and a rate stamped with the day it was
really quoted for is checkable where one stamped with the day it was
requested is not.

Caching is **the table**, not a cache. A fetched rate goes into
`exchange_rates` and every reader goes through *the newest rate for this
pair on or before this date*, so a second read on the same day costs no
network call and a rate fetched in March is still what a March statement
converts at. A separate cache would be a second place a rate lives, and
the first thing to go out of step is the one nobody watches.

### `POST /position/exchange/`

§10. Changing one of somebody's own currencies for another — *TZS
2,700,000 into USD 1,000* between two accounts they hold — recorded as
**one linked financial event with balanced accounting entries**.

#### It is two entries, and that is the only honest arrangement

Phase I's rule is that **an entry is single-currency**, enforced against
the chart: an entry debiting a shilling account and crediting a dollar one
would *balance* — the integers would match — and mean nothing, because the
two figures are not in the same unit.

An exchange is the one event that genuinely spans two currencies. So it
posts **two** entries bridged by the `fx_clearing` account, one per
currency, each balanced in its own:

```
TZS entry:  Cr CRDB current  2,700,000  /  Dr fx_clearing (TZS)  2,700,000
USD entry:  Dr Offshore          1,000  /  Cr fx_clearing (USD)      1,000
```

Both balance, neither mixes a unit, and both carry the same
**`exchange_of`** — the first entry's own id, which is self-describing and
needs no sequence table. The response names every entry written so a
client can show what happened.

#### Both amounts, never a rate

What somebody was actually given is the fact worth storing. The rate it
implies is readable from the two, where deriving one amount from the other
at the edge would make a stored figure depend on arithmetic nobody can
audit afterwards.

#### The principal is not income or an expense; the fee is

§10 asks for both, and both are structural. `fx_clearing` is **equity**,
so neither half can reach an income statement however it is read — the
same guarantee a transfer has, and for the same reason: moving your own
money between your own holdings earns nothing and spends nothing.

A **fee** is a third entry, an ordinary expense in the **source**
account's currency, linked by the same `exchange_of`. So a group is two
entries, or three where a fee was charged. Folding the fee into either
half would be an expense hiding inside equity.

What the clearing account is left holding is offsetting balances in two
currencies whose *values* differ by whatever the rate was. That is the
realised exchange difference, and leaving it in a named account is §7's
*exchange differences must be handled consistently and transparently*
rather than absorbing it into a balance where nobody would find it.

#### What it refuses

Two accounts in the **same** currency is `position.exchange.same_currency`
— that is a transfer, which this product already records and which needs
no rate and no clearing account. The same account twice, an amount of
zero, and an account that is not the caller's are each their own refusal.

All of it is written inside one transaction. A half-written exchange is
the worst shape an inconsistency can take, because each entry it managed
to write balances on its own and only the event is wrong.

### An opening balance is not income

The mandatory decision in §2 of the directive. Nothing posted by any of
these endpoints writes a `transactions` row, so none of it can appear in
a summary, fill a budget bar or move a savings rate. `transactions` and
`journal_entries` are separate tables on purpose.

### `POST /position/assets/{id}/documents/`

Links an asset to a scan Smart Wallet already holds, by id. The bytes stay
in the wallet (decision D67) and the id crosses between two migration
runners, so this is the one endpoint that checks a document belongs to the
same account before accepting it.

| Method | Path |
|---|---|
| GET, POST | `/api/v1/recurring/` |
| GET, PATCH, DELETE | `/api/v1/recurring/{id}/` |
| POST | `/api/v1/recurring/{id}/pause/` |
| POST | `/api/v1/recurring/{id}/resume/` |
| POST | `/api/v1/recurring/generate/` |
| POST | `/api/v1/transactions/{id}/confirm/` |

`today`, the device's date, is read from the **body** on every POST here
and from the query string on a GET. It matters more than anywhere else in
this API: a report drawn against the wrong day is a figure somebody can
re-read tomorrow, and a *generation* run against the wrong day writes a
transaction into the wrong month, which is the unit every budget is keyed
by.

### The schedule object

```json
{
  "id": 3,
  "type": "expense",
  "name": "House rent",
  "category": "housing",
  "category_label": "Housing",
  "amount_minor": 400000,
  "currency": "TZS",
  "currency_digits": 0,
  "frequency": "monthly",
  "interval_days": 0,
  "day_of_month": 0,
  "day_of_week": 0,
  "month_of_year": 0,
  "start_date": "2026-01-31",
  "end_date": null,
  "status": "active",
  "autoconfirm": false,
  "next_occurrence": "2026-04-30",
  "last_generated_date": "2026-03-31",
  "transaction_count": 3,
  "note": "",
  "created_at": "2026-01-02T08:00:00+00:00",
  "updated_at": "2026-01-02T08:00:00+00:00"
}
```

`frequency` is one of `daily`, `weekly`, `monthly`, `quarterly`,
`annually`, `custom`. `interval_days` belongs to `custom` and to nothing
else; `day_of_week` (1 is Monday) to `weekly`; `day_of_month` and
`month_of_year` to the month-stepped ones. Sending one where it does not
belong is refused by name rather than dropped, because a caller sending
*monthly, every 10 days* has misunderstood something and the schedule they
would get is not the one they meant. Zero means *take it from
`start_date`*.

`day_of_month: 31` is exactly **the last day of the month**: a date that
does not exist is clamped into its month and never spilled out of it, so
the 31st of February is the 28th and not the 3rd of March. There is no
separate "last day" flag and there does not need to be one.

`status` is `active`, `paused` or `cancelled`. `amount_minor` is an
unsigned magnitude here, unlike on a transaction, because `type` carries
the direction.

`autoconfirm` says whether this schedule's entries are already a record of
money that moved. A salary that lands on the 25th every month is not a
forecast, and asking somebody to confirm it monthly is a chore they would
switch off; variable rental income genuinely is a forecast. On means the
rows it writes are `confirmed` and count immediately; off means they are
`scheduled` and wait.

`next_occurrence` is **computed on every read**, never stored, because a
stored next date is wrong the moment the clock passes it. It is `null`
only when there can never be another one (cancelled, or past `end_date`),
and it is still a date while **paused**, because *paused, would next be
the 30th* is what somebody needs in order to decide whether to resume it.

`last_generated_date` is how far the schedule has been carried. It moves
only behind completed work and never backwards, and an edit cannot move
it: *I corrected the amount* must not be able to re-generate three months
of transactions.

### `POST /api/v1/recurring/`

Takes `type`, `name`, `category`, `amount_minor`, `frequency`,
`start_date`, and optionally `currency`, `interval_days`, `day_of_month`,
`day_of_week`, `month_of_year`, `end_date`, `autoconfirm`, `note`.
Returns `201` and the schedule.

**Creating one generates nothing.** A schedule is a plan; the first
transaction appears when a catch-up runs on or after the first occurrence.

### `DELETE /api/v1/recurring/{id}/`

Cancels it, and **deletes nothing**: the response is `200` with the
cancelled schedule rather than `204`. Transactions a schedule has already
written survive it being cancelled, and a row that was gone could not
explain where they came from. A cancelled schedule cannot be resumed;
starting again is a new schedule with a start date somebody chose on
purpose.

### `POST /api/v1/recurring/{id}/resume/`

Not a field write. It moves the schedule's cursor to the day before
`today`, so the occurrences that fell due while it was paused produce
nothing. Without that, resuming in June would deliver the rent nobody paid
in March, April and May, and pausing would have meant nothing at all.

### `POST /api/v1/recurring/generate/`

The catch-up, and the only thing in this product that writes a transaction
nobody typed. Call it when the app opens.

```json
{
  "results": [
    {
      "schedule_id": 3,
      "name": "House rent",
      "type": "expense",
      "created_count": 3,
      "transaction_ids": [71, 72, 73],
      "carried_to": "2026-03-31",
      "more": false
    }
  ],
  "created_count": 3,
  "more": false,
  "today": "2026-03-31"
}
```

**Idempotent.** Every occurrence is written under a key naming the
schedule and the date, so calling this on every launch writes nothing
twice, and the user may still edit what it wrote because the key records
*where a row came from* rather than what it says.

**Bounded.** At most 60 occurrences per schedule per call, so a schedule
configured with a start date three years back cannot write eleven hundred
transactions inside one request. `more: true` says a remainder is owed and
the next call will take it; a client that ignores `more` leaves the ledger
quietly incomplete.

`created_count` counts rows **newly written**. A second call over the same
window answers `0`, which is success rather than a problem.

### `POST /api/v1/transactions/{id}/confirm/`

Says that money actually moved. The body may carry `confirmed: false` to
put a transaction back: the directive asks that users be able to update
their status *accordingly*, which is two directions, and a confirmation
somebody made by mistake has to be undoable. Idempotent, and it returns
the transaction.

### Scheduling

There is **no timer in this project**. `POST /recurring/generate/` as the
app opens is the real trigger, `manage.py generate_recurring` is for a
timer if one is ever provisioned, and `Kind.RECURRENCE` runs a long
catch-up in the worker. Generation is deliberately **not** attached to the
read of a report: a GET that writes is a trap.

Recovery after downtime needs none of them. The cursor is in the database,
the walk is from the cursor to today, and every write is idempotent, so
whatever runs first recovers everything missed. What is lost without a
timer is **timeliness**: somebody who does not open the app for two months
has no generated transactions for those two months, and sees them all
arrive when they do.

---

## Voice

Three endpoints. The engine, the provider seam, the privacy rules and the
language handling are in `VOICE.md`; this is the wire format.

| Method | Path |
|---|---|
| POST | `/api/v1/voice/transactions/extract/` |
| POST | `/api/v1/voice/budgets/extract/` |
| POST | `/api/v1/voice/goals/extract/` |

**None of them can create anything.** Each reads a sentence and returns a
suggestion; the user reviews it and posts an ordinary transaction, budget
or goal themselves, which validates everything again from scratch.

All three take the same request — `transcription`, and optionally
`language`, `today` and `currency` — and answer with the same envelope:
`transcription`, `language`, the suggested record under its own key,
`uncertain`, `questions`, `confidence`, `requires_review`, `warnings`,
`engine` and `text_left_server`. What differs is the record.

### Reading a sentence

```json
{"transcription": "Nimetumia shilingi elfu tano kwa chakula leo",
 "language": "sw", "today": "2026-11-29"}
```

```json
{
  "transcription": "Nimetumia shilingi elfu tano kwa chakula leo",
  "language": "sw",
  "transaction": {
    "type": "expense",
    "amount_minor": 5000,
    "currency": "TZS",
    "currency_digits": 0,
    "category": "food",
    "category_label": "Food",
    "date": "2026-11-29",
    "description": "Chakula"
  },
  "uncertain": [],
  "questions": {},
  "confidence": {"overall": "high", "type": "high", "amount": "high",
                 "category": "high", "date": "high"},
  "requires_review": true,
  "warnings": [],
  "engine": "rules",
  "text_left_server": false
}
```

`language` is optional and accepts a locale such as `sw-TZ`; `today` is
the device's date, because "today" and "yesterday" have to mean the
user's day. `currency` may be sent to say what the account uses.

Amounts are integer minor units, as everywhere else here: `elfu tano` is
`5000`.

`uncertain` names the fields the reader could not place, and nothing in
it is guessed at — a sentence with no amount comes back with
`amount_minor: null`, not a zero. `questions` is what to show a person
about each one; `confidence` is the same judgement in three words.

**`requires_review` is always true.** There is no extraction good enough
to skip the user, so a client reading it must never find it false.

`engine` names which reader answered, and `text_left_server` says
whether the sentence went anywhere else — false for the default
in-process reader.

### Reading a budget

```json
{"transcription": "Bajeti ya chakula laki tatu kwa mwezi", "today": "2026-12-14"}
```

```json
{
  "transcription": "Bajeti ya chakula laki tatu kwa mwezi",
  "language": "sw",
  "budget": {
    "budget_type": "category",
    "amount_minor": 300000,
    "currency": "TZS",
    "currency_digits": 0,
    "category": "food",
    "category_label": "Food",
    "month": null
  },
  "uncertain": [],
  "questions": {},
  "confidence": {"overall": "high", "amount": "high", "category": "high",
                 "month": "high"},
  "requires_review": true,
  "warnings": [],
  "engine": "rules",
  "text_left_server": false
}
```

`budget_type` is `category` or `overall`, and it is **never null**: a
sentence that named no category is a category budget whose category has
still to be chosen, which is `uncertain: ["category"]` and a picker on
the form rather than a different kind of budget.

**`month: null` means a budget that stands every month**, which is what
`/budgets/` already treats as the default — not a field the reader failed
to fill in. *This month* and *next month* are read (`mwezi huu`, `mwezi
ujao`); a named month is not, because the form has a month picker.

A budget covers **expenses only**, so there is no `type` to ask about,
and a category from the income side is dropped exactly as an invented one
is. An account's own categories are never produced here — they have no
keywords, so they are chosen on the form by name.

### Reading a goal

```json
{"transcription": "Save two million for a car within 12 months",
 "today": "2026-12-14"}
```

```json
{
  "transcription": "Save two million for a car within 12 months",
  "language": "en",
  "goal": {
    "name": "a car",
    "target_minor": 2000000,
    "currency": "TZS",
    "currency_digits": 0,
    "target_date": "2027-12-14"
  },
  "uncertain": [],
  "questions": {},
  "confidence": {"overall": "medium", "name": "medium", "target": "high",
                 "deadline": "high"},
  "requires_review": true,
  "warnings": [],
  "engine": "rules",
  "text_left_server": false
}
```

**`overall` is never `high` for a goal**, and `name` is never better than
`medium` when there is one. A goal's name is a noun phrase pulled out of
free speech, which a rule reader cannot do the way it can read an amount,
so *placed* is the honest level — and a sentence that named nothing comes
back with `name: ""` and `uncertain: ["name"]`.

**`target_date: null` is not a gap.** A goal with no date is a goal all
the same, so silence about a deadline is not uncertainty; a deadline that
was *spoken* and could not be placed ("eventually", *baadaye*) is, and
comes back in `uncertain` as `deadline`. A duration is read in both word
orders — "within 12 months", *ndani ya miezi kumi na mbili*, *miaka
miwili* — and a span that says how often rather than by when ("every
month", *kila mwezi*) produces no date at all.

### Refusals

Every refusal with no field to blame — a 404, a 409, a provider that is
down — carries a **`code`** beside its sentence as of Phase 2 Stage 11:

```json
{"detail": "This recording is still being transcribed.",
 "code": "meetings.transcription.pending"}
```

The sentence is what to show. The code is for the handful of refusals a
client has to *act* on differently rather than word differently — a
transcript that is not ready means keep polling, one that never will means
stop and offer nothing. Reading prose to tell those apart means holding a
copy of the server's catalogue, which is what the code replaces.

A field-keyed 400 carries no code: it names the field instead.

```json
400 {"transcription": ["There is nothing here to read."]}
400 {"language": ["This reads English and Kiswahili. fr is not one of them."]}
429 {"detail": "Request was throttled."}
503 {"detail": "We couldn't read that just now. Please try again, or enter the transaction yourself."}
```

A 503 is never a stack trace and never a provider's own error text.

---

## Assistant

Five endpoints. The architecture, the tools, the grounding rules and the
provider seam are in `ASSISTANT.md`; this is the wire format.

| Method | Path |
|---|---|
| POST | `/api/v1/assistant/chat/` |
| GET | `/api/v1/assistant/usage/` |
| GET | `/api/v1/assistant/conversations/` |
| GET, DELETE | `/api/v1/assistant/conversations/{id}/` |

**Every figure comes from the ledger.** The tools behind an answer are
the same `services` functions the dashboard, the reports, the budgets
and the goals endpoints use, so the assistant cannot quote a total the
rest of the API disagrees with. A model provider, when one is
configured, words the result and is never asked to compute it — and
prose quoting a figure the tools did not produce is refused.

### Asking

```json
{"message": "How much did I spend this month?", "today": "2026-11-29"}
```

```json
{
  "conversation_id": 1,
  "message_id": 2,
  "response": "You have spent TSh 508,000 this month, across 5 transactions.",
  "created_at": "2026-11-29T10:30:00+00:00",
  "title": "How much did I spend this month?",
  "insights": [
    {"title": "Spent this month", "amount_minor": 508000, "currency": "TZS",
     "currency_digits": 0, "caption": "Income TSh 1,900,000 · Net TSh 1,392,000",
     "ratio": null, "tone": "neutral", "rows": []}
  ],
  "suggested_questions": ["What is my biggest spending category?"],
  "used_financial_data": true,
  "topic": "spending_total",
  "tools_used": ["financial_summary"],
  "engine": "rules",
  "data_left_server": false,
  "usage": {"used": 1, "daily_limit": 50, "remaining": 49,
            "resets_at": "2026-11-30T00:00:00+00:00"}
}
```

`today` is the device's date, because "this month" has to mean the
user's month. `conversation_id` continues a thread; omit it to start
one. `topic` and `tools_used` say which question was read and which
tools answered it, so a client can see the answer came from the ledger.

Amounts are integer minor units, as everywhere else here. The strings
inside an insight row are already formatted, because they are the exact
figures the answer is permitted to quote.

An account with nothing recorded gets `used_financial_data: false` and
a sentence saying so — never a total of zero, which would be a claim
about someone's life rather than about their ledger.

### Conversations

```json
GET /api/v1/assistant/conversations/
{"count": 2, "results": [
  {"id": 2, "title": "How much have I saved?", "message_count": 2,
   "created_at": "...", "updated_at": "..."}]}
```

Newest first. Opening one adds `messages`, each with `role`, `content`
and `created_at` — **the words only**. No figures are stored, because a
card redisplaying last week's totals as current would be exactly the
stale context this feature avoids.

### Usage

```json
GET /api/v1/assistant/usage/?language=sw
{"used": 1, "daily_limit": 50, "remaining": 49,
 "resets_at": "2026-11-30T00:00:00+00:00",
 "suggested_questions": ["Nimetumia kiasi gani mwezi huu?"],
 "engine": "rules", "data_left_server": false, "is_configured": true}
```

A cost ceiling, not a product tier. Nothing here bills.

### Refusals

```json
400 {"message": ["Ask me something about your money."]}
404 {"detail": "Not found."}
429 {"detail": "You have reached today's limit for questions. It resets tomorrow."}
503 {"detail": "I couldn't analyse your finances just now. Please try again in a moment."}
```

---

## Notifications

What the app has to tell you, written once. `NOTIFICATIONS.md` has the
model and the costs; this is the wire.

### `POST /api/v1/notifications/sync/`

The one that does the work: reads the ledger, writes whatever is newly
true, and answers with **only what it wrote**.

Since Phase 2 Stage 8 it also sweeps two things that are not figures: a
document inside its own expiry window (or past it) and a note whose
reminder has arrived. They are here rather than behind an endpoint of
their own because this is the request that always happens — the nightly
`manage.py sweep_reminders` is optional, and a notice only a cron line
could produce would be a feature most installations silently lack.

```json
{"today": "2026-11-30", "currency": "TZS"}
```

`today` is the device's date, so "this month" is the user's month and a
notice written just after midnight is filed on the right day.

```json
{
  "new": [ ... ],
  "new_count": 1,
  "unread_count": 4,
  "preferences": { ... }
}
```

`new` is not the inbox. The device raises a notification for each entry
and nothing else — a week away from the app must not arrive as a week of
buzzing.

With one exception, which a client has to implement: a `note_reminder`
has **already rung** on the phone as a local alarm, set when the
reminder was. Its notice is the record, not the ring. A client that
raises it again tells somebody the same thing twice.

### `GET /api/v1/notifications/`

The inbox, newest first. `?unread=true` narrows it; `limit` and `offset`
page it.

```json
{
  "count": 12,
  "unread_count": 4,
  "limit": 50,
  "offset": 0,
  "next_offset": null,
  "results": [ ... ]
}
```

### The notice object

```json
{
  "id": 7,
  "kind": "budget",
  "title": "Food budget nearly used",
  "body": "You have used 90% of your Food budget.",
  "quiet_title": "Budget update",
  "quiet_body": "Open LifePilot to see how your budgets are going.",
  "target": "budgets",
  "target_id": "3",
  "template": "budget_near",
  "params": {"category": "food", "percent": 90},
  "is_read": false,
  "created_at": "2026-11-30T09:00:00+00:00"
}
```

| Field | What it is |
|---|---|
| `kind` | `budget`, `savings_milestone`, `monthly_summary`, `budget_period`, `transaction_reminder`, `savings_reminder`, `document_expiry`, `note_reminder` |
| `title` / `body` | the sentence, in English — for a client with no translations of its own |
| `quiet_*` | the same message with every figure removed, for a lock screen |
| `target` / `target_id` | where tapping it should land, and which row |
| `template` / `params` | the *shape* of the sentence and its parts, so a client can write the words in the reader's own language. See `NOTIFICATIONS.md` §5 |

`params.category` and `params.top` are category **ids**, not labels, and
so is `params.kind` on a `document_expiry` notice. `params.days` on one
is a **magnitude** — whether it is before or after the date is in the
`template` (`document_expiring` / `document_expired`), so a client never
has to decide what a negative day count means. `params.title` on a
document or note notice is the user's own words and is carried as
written; an empty one on a note means the note has no title, and the
client supplies its own word for that.

### Marking and dismissing

```
PATCH  /api/v1/notifications/{id}/      {"is_read": true}
POST   /api/v1/notifications/read-all/  → {"marked": 4, "unread_count": 0}
DELETE /api/v1/notifications/{id}/      → 204
DELETE /api/v1/notifications/           → {"deleted": 12}
```

A dismissed notice is kept, not removed: deleting the row would free its
key and the next sync would write it again.

### `GET` / `PATCH /api/v1/notifications/preferences/`

```json
{
  "enabled": true,
  "channels": {
    "budget_alerts": true,
    "savings_milestones": true,
    "savings_reminders": false,
    "transaction_reminders": false,
    "monthly_summary": false,
    "document_expiry": true,
    "note_reminders": true
  },
  "quiet_content": true,
  "reminder_minute": 1200,
  "reminder_days": []
}
```

Those are the defaults a fresh account gets. `quiet_content` is on
among them on purpose: a figure reaches a lock screen only once someone
has asked for it to. `NOTIFICATIONS.md` §4 has the reasoning, and why
the stored value is migrated rather than respected.

The last two default **on**, unlike the two reminder channels. A
transaction reminder is the app asking the user for something; an
expiring passport is the user's own earlier request being answered —
they filed the date and chose the window. `NOTIFICATIONS.md` §11.

`PATCH` is partial: a client toggling one switch does not restate the
rest and so cannot silently reset something it never showed.

`reminder_minute` is minutes past midnight in the user's own time and
`reminder_days` is Monday = 0, empty meaning every day. Both are stored
here and acted on by the device, because a server cannot ring a phone.

### Refusals

```json
400 {"channels": ["That is not a notification channel."]}
400 {"reminder_minute": ["Give a time between 00:00 and 23:59."]}
```

---

## Languages

Every request may carry

```
Accept-Language: sw
```

and the app always does. `en` and `sw` are understood; anything else
falls back to English.

| What it changes | What it does not |
|---|---|
| Assistant answers | Amounts — never converted, never reformatted per language |
| Every refusal: validation, query parameters, 401s, 404s, 500s, throttles | Currency codes and symbols |
| What the voice review screen asks about | Field names — `{"category": [...]}` is `category` in both |
| — | Notification wording: the server sends a template, the app writes the words (`NOTIFICATIONS.md` §5) |

Two things read a language of their own rather than the header, and both
on purpose:

* **The assistant** reads the *question's* language, so a Kiswahili
  question gets a Kiswahili answer whatever the header says.
* **Voice extraction** words its review questions in the language the
  sentence was *spoken* in. Someone who said it in Kiswahili should be
  asked about it in Kiswahili.

### How a refusal gets its words

A rule is enforced where it lives — `savings.py` knows a target date in
the past cannot become a goal — and that code has no idea who is
reading. So it raises a **code and the parts of its reason**, and the
words are chosen at the edge from `lifepilot/refusals.py`:

```python
raise InvalidGoal("currency", "currency.unsupported", code="XYZ")
```

```json
400 {"currency": ["Sarafu hii haitumiki: XYZ."]}      # Accept-Language: sw
400 {"currency": ["Unsupported currency: XYZ."]}      # Accept-Language: en
```

The **field key never changes** — a form puts each message beside the
control that produced it, by name — and neither does the status code.
Only the sentence does.

The code itself is not sent. An app that worded these for itself would
have to know every rule the engine enforces, which is two copies of each
rule and one of them eventually wrong. The server knows the rule, so the
server writes the sentence.

---

## Errors

| Status | When | Body |
|---|---|---|
| 400 | Validation | `{"field": ["message"], ...}` — keyed by the field the client sent, so a form can put each message beside the control that produced it. |
| 401 | Missing, invalid, expired or wrong-account credential | `{"detail": "..."}` |
| 404 | No such record | `{"detail": "Not found."}` |
| 429 | Over a rate limit | `{"detail": "..."}`, with the wait in seconds |
| 500 | A bug | `{"detail": "Something went wrong on the server."}` — the detail goes to the server log, where it is useful and not public. |

Every one of these is written in the language the request asked for; the
bodies above are the English. See **Languages** for how.

Messages are written for the person holding the phone. Provider jargon,
client ids and stack traces stay in the log.

### A 429 can come from any endpoint

It used to come from two — `/voice/transactions/extract/` and
`/assistant/chat/`, both of which can cost money per request and both of which
keep their own lower ceilings. Every other endpoint now has a floor under it as
well: **180 requests per account per minute** by default, configurable per
deployment.

A client using the app normally will not meet it — a dashboard load is half a
dozen requests — so this changes nothing a user sees. What it changes for a
client author is that **every** call should be able to render a 429, not only
the two that could before. The body carries the wait in seconds, in the
reader's language, like any other refusal.

---

## `GET` `PATCH /api/v1/account/`

The signed-in account's own profile. There is no id in the path and none in
the body: the account comes from the credential, and there is nothing else it
could name.

```json
{
  "email": "amina.hassan@gmail.com",
  "display_name": "Amina",
  "phone": "+255700000001",
  "country": "TZ",
  "preferred_currency": "TZS",
  "preferred_language": "sw",
  "created_at": "2026-12-07T08:12:00+00:00",
  "last_seen_at": "2026-12-09T06:40:00+00:00",
  "deletion": null
}
```

`PATCH` accepts `display_name`, `phone`, `country`, `preferred_currency` and
`preferred_language`, any subset. **`email` is not writable** — the address is
the identifier and it comes from a verified token, so a client that could
change it could point the account at somebody else's address.

`country` and `preferred_currency` are normalised to upper case and
`preferred_language` to lower, so a client sending `ke` stores `KE`. An
unsupported currency is the engine's own `currency.unsupported`; a language
other than `en` or `sw` is `account.language.unsupported`. A body with nothing
in it returns the profile unchanged rather than a 400.

`storage` arrived with Smart Wallet, as promised, and is computed
server-side and authoritative:

```json
"storage": {
  "used_bytes": 2184310,
  "quota_bytes": 104857600,
  "remaining_bytes": 102673290,
  "portion_used": 0.0208,
  "document_count": 7,
  "file_count": 9,
  "recording_count": 3
}
```

The numbers travel as well as the fraction, so a client that wants to say
"2 MB of 100 MB" can and one that only wants a bar does not have to compute
anything.

`used_bytes` is the **account's** storage, not the wallet's: stored files on
documents that are not in the bin, **plus** stored audio on recordings that
are not in the bin. It did not include the audio until Phase 2 Stage 14,
which is risk R51 — the allowance was unenforced for recordings and the
figure here under-reported, so a client could show *98 MB free* beside a
list of meetings holding gigabytes.

An **exported copy** of the account is deliberately not counted: the server
produced it, the retention policy removes it within a day, and charging for
it would mean asking for a copy of your data reduced the space you have to
keep that data in.

**`entitlements` is still not here**, for the reason `storage` was not:
nothing in this product bills and no plan exists, so an `{"ocr": false}` would
be false because the feature is unbuilt rather than unpaid-for — a distinction
a client cannot see and would cache.

`deletion` is `null` unless this account has asked to be deleted, and
otherwise says when and until when:

```json
"deletion": {
  "requested_at": "2026-12-10T09:00:00+00:00",
  "purge_after": "2026-12-24T09:00:00+00:00",
  "can_cancel": true
}
```

On the profile rather than behind an endpoint of its own, because every
screen that shows the account has to be able to say *this is being deleted
on the 24th* — a banner nobody can draw is a grace window nobody can use.
`purge_after` is computed from the window in force rather than stored, so
lengthening the grace period helps the people already inside it.

---

## `DELETE /api/v1/account/`

Asks to be deleted. **Nothing is destroyed by this request** — strategy §7
promises deletion, not instant deletion.

```
DELETE /api/v1/account/

202 { "email": "...", "deletion": { "requested_at": "...",
                                    "purge_after": "...",
                                    "can_cancel": true }, ... }
```

**The account keeps working.** It can read, write, export and sign in on
another device for the whole grace window, because the person who asked has
to be able to change their mind and an account that cannot sign in cannot.
`sweep_retention` carries the deletion out once the window closes
(`LIFEPILOT_RETAIN_DELETION_DAYS`, fourteen days by default), and from the
moment the purge begins the credential stops working.

Idempotent: asking twice returns the same window rather than restarting it,
so a retried request cannot quietly extend the deadline. A **409**
(`account.deletion.in_progress`) once the purge has begun — by then there is
nothing left to change.

The purge is irreversible and reaches both of this service's databases: the
ORM's tables and the **engine's**, which have no foreign key to the account
row and so would otherwise be left behind owned by an id that resolves to
nobody. `docs/RETENTION.md` describes the order it works in.

---

## `POST /api/v1/account/restore/`

Takes the deletion back.

```
POST /api/v1/account/restore/

200 { "email": "...", "deletion": null, ... }
```

Idempotent, and deliberately **not** a refusal when there is nothing to
cancel: *do not delete my account* is a sentence whose answer should be the
account, however many times it is said. A **409** once the purge has begun.

---

## `POST` `GET /api/v1/account/export/`

A copy of everything the account holds, as one JSON document. Strategy §7's
other half.

`POST` queues the work and answers at once, because building the document
reads every table the account owns:

```
POST /api/v1/account/export/

202 { "job": { "id": 41, "kind": "export", "state": "queued", ... } }
```

The client watches `GET /jobs/{id}/` as it does for OCR, transcription and
minutes. **One copy a day**: the idempotency key is `export:<date>`, so
asking twice returns the same job rather than a second pass over everything.

`GET` reports where it got to, and hands back the link when there is one:

| | |
|---|---|
| **200** | the artefact, with a signed expiring `url` |
| **409** + `Retry-After: 5` | `account.export.pending` — still being built |
| **409** | the job failed, carrying **its own** failure code |
| **404** | `account.export.none` — never asked for |

```json
{
  "created_at": "2026-12-10T09:05:00+00:00",
  "byte_size": 184310,
  "checksum_sha256": "…",
  "content_type": "application/json",
  "url": "/api/v1/account/export/<signed>/",
  "expires_in_seconds": 300
}
```

`byte_size` and `checksum_sha256` describe **the document the link hands
over**, which is what somebody can check against the file they saved. The
object in the store is sealed and about a third larger; see the download
endpoint below.

`account.export.unprotected` is the failure code to expect from a server
with no field keys configured: it will not write a copy it cannot protect.
Asking again on the same server produces the same answer, so the sentence
tells the reader to talk to whoever runs it.

## `GET /api/v1/account/export/{token}/`

The document itself. **Takes no credential** — the signature in the path is
the capability, honoured for the same five minutes as every other link
here — so it can be opened in a browser and saved as a file.

```
GET /api/v1/account/export/eyJ…/

200  application/json
     Content-Disposition: attachment; filename="lifepilot-export-2026-12-10.json"
     Cache-Control: private, no-store
```

| | |
|---|---|
| **200** | the document, decrypted for this request |
| **409** | `account.export.unreadable` — the key that sealed it is gone; ask for a new copy |
| **404** | a link that expired, was tampered with, or names anything that is not this account's export |

This is the only endpoint in the product that decrypts an object on the way
out, and the two things that make that safe are worth stating: the owner is
taken from **inside** the signed key, and the row is then looked up by that
owner and that key together. A perfectly valid signature over a document's
scan is a **404** here rather than a decryption.

### What the document contains

Every row the account owns: the ledger's transactions, rules, budget plans,
goals and movements, conversations and messages, notices and preferences;
the wallet's documents, files and OCR text; the notepad's folders, notes and
tags, **with whole bodies** rather than the excerpts a list sends; the
recorder's recordings, transcripts, segments and minutes; and the job table
and the audit trail.

**No derived figures.** No report, no budget board, no savings rate — every
one of them is computed from the rows that are in the file (rule 1), and a
figure written into a document goes stale.

**No bytes.** Scans and audio are named, measured, checksummed and given the
path that serves them; a hundred megabytes of base64 inside a JSON document
is a file nothing can open.

**It holds document numbers and transcripts in the clear**, which is the
point of portability and also makes it the most sensitive single object this
service produces. It says so in its own header in both languages, the link
is signed and short-lived, and the retention policy removes the artefact
after a day (`LIFEPILOT_RETAIN_EXPORT_HOURS`).

---

## `GET /api/v1/account/activity/`

What has happened to this account. The read side of an audit trail that has
been written to since Phase 1B and never been readable — *"who opened my
shared passport?"* is the question it exists for.

```json
{
  "count": 3,
  "limit": 50,
  "results": [
    {
      "event": "signed_in",
      "label": "Signed in",
      "target_kind": "",
      "target_id": "",
      "source_address": null,
      "at": "2026-12-09T06:40:00+00:00"
    }
  ]
}
```

Newest first. `limit` defaults to 50 and caps at 200.

- `event` is the stable machine value and `label` is the English. **The app
  writes the words from `event`**, exactly as it does for a notification's
  template, because an entry is written once and read later — possibly after
  the reader has switched language.
- `target_kind` and `target_id` are a kind and a row id, never a name. A title
  is content, and there is deliberately no column for content in this table.
- `source_address` is present only for the events where it is the point —
  a share link being opened, and (since Phase 2 Stage 30) a sign-in being
  refused. An address is personal data, and collecting it for every sign-in
  to no purpose is not done.

---

## `GET /api/v1/jobs/` · `GET /api/v1/jobs/{id}/` · `POST /api/v1/jobs/{id}/retry/`

Whether a long-running piece of work is done, and what happened if not. One
surface for every kind of it — reading a scan, transcribing a recording,
drafting minutes, building an export — because *"is it done yet?"* should mean
the same thing whatever is running.

```json
{
  "id": 41,
  "kind": "ocr",
  "state": "queued",
  "target_kind": "document_file",
  "target_id": 88,
  "attempts": 1,
  "max_attempts": 3,
  "is_settled": false,
  "may_be_retried": false,
  "failure": "",
  "provider": "",
  "cost_units": 0,
  "requested_at": "2026-12-09T06:41:00+00:00",
  "started_at": null,
  "finished_at": null
}
```

`state` is one of `queued`, `running`, `succeeded`, `failed`, `cancelled`.
While a job is unsettled the response carries **`Retry-After`** in seconds, so
a polling client does not have to pick an interval by guessing.

**`queued` means something is still going to happen.** A job that fails for a
reason the server can name — no field key configured, a recording past the
ninety-minute ceiling, a transcript that is not there — is `failed` at once,
with `attempts` below `max_attempts` and `may_be_retried` true. Only an
*unexplained* failure goes back to `queued` to be tried again, because only an
unknown cause might come out differently.

So a client can trust the state: `queued` is worth waiting on, `failed` is
worth showing, and `failure` carries the sentence that says which. Before
Phase 2 Stage 18 a permanent refusal sat at `queued` with two attempts
remaining and read as *working on it*.

`failure` is a **sentence in the reader's language**, or empty. The code behind
it is not sent, for the reason no refusal code is sent: an app that worded
these itself would have to know every rule the server enforces.

`GET /jobs/` filters on `state`, `kind`, `target_kind` and `target_id`, and
pages with `limit` and `offset`. An unrecognised `state` or `kind` is a 400.

`POST /jobs/{id}/retry/` puts a **failed** job back in the queue and returns
it. Anything else is a **409**: a succeeded job has nothing to do and a running
one is already doing it, and a client that cannot tell "already done" from
"started again" will show the wrong thing. A retry does not reset `attempts` —
a job that failed three times failed three times — it raises `max_attempts` by
one so the retry has somewhere to go.

Another account's job is a **404**.

### A job can also be stopped by the worker

`jobs.job.stalled` (Phase 2 Stage 52, risk R87) means the job was still
running, and still reporting that it was running, past the longest its kind
may legitimately take — six hours for a transcription, twenty minutes for
everything else. A heartbeat says the **process** is alive, not that the
work is moving, so without this a handler blocked for ever left a client
reading *still working on it* permanently, with `may_be_retried` false.

It is **not** re-queued, and that is deliberate: the process is
demonstrably still there, so a second run would sit beside a live one. The
job stops at `failed`, `may_be_retried` is true, and `POST /jobs/{id}/retry/`
starts a fresh one when the person decides to.

### Asking for work twice is free

Every job carries an idempotency key derived from the work itself, so two
requests to read the same scan are one job and not two bills. A second request
returns the first job rather than creating another. Keys are unique **per
account**, so two people's document 7 are two jobs.

**Nothing expensive starts on its own.** Confirming an upload does not begin
OCR; asking for OCR does. That is the whole of how expensive work is kept
under the user's control, and it is an absence rather than a setting.

---

A copy that would be larger than one object can hold fails the job with
`account.export.too_large` (Phase 2 Stage 48), worded about the account's
records rather than about a file — the person did not choose a file and
cannot make one smaller. It is a **final** failure: asking again will not
change the size, so the attempts are not spent on it, and a human retry
is still allowed for when the limit is raised. The ceiling is 256 MB of
document since Stage 49, about 467,000 transactions;
`docs/STORAGE.md` has the measurement.

**The download streams** (Stage 49). The artefact is sealed in frames, so
`GET /account/export/{token}/` opens one at a time and the response is
chunked — with `Content-Length` still declared, because the row knows the
plaintext's size, so a client can tell a whole download from a truncated
one. Nothing about the bytes a caller receives changed: it is the same
JSON document, with the same checksum the row carries, and the same
`export_downloaded` entry on the owner's trail.

The first frame is opened **before** the response begins, which is what
keeps `409 account.export.unreadable` possible: a status code cannot be
changed once bytes are on the wire.

---

## `PUT /api/v1/files/upload/{token}/` · `GET /api/v1/files/{token}/`

Bytes. **Neither takes a credential** — the signed token in the path *is* the
authorisation, the same way an S3 presigned URL is, so the client's upload path
is identical whether the store is a directory on the server or an object store
that has never heard of a LifePilot session.

A token names one storage key, is signed with the server's key so a client
cannot produce one, and stops being honoured after five minutes. Both
endpoints carry their own throttle, stricter than the default — and since
Phase 2 Stage 12 they carry **different** ones: `LIFEPILOT_UPLOAD_RATE`
(20/min) for the PUT and `LIFEPILOT_FILES_RATE` (60/min) for the GET. One
rate covered both while the largest upload was a 10 MB scan; ninety
minutes of audio is 150 MB, and the same number then permits fifteen times
the bandwidth.

```
PUT /api/v1/files/upload/{token}/
Content-Type: image/jpeg
<bytes>

201 { "key": "4/9f2c…", "byte_size": 1844310,
      "content_type": "image/jpeg", "checksum_sha256": "…" }
```

The bytes are counted as they land, not trusted from the ticket, and the
**first bytes are sniffed against the declared `Content-Type`** — a request
that says `image/jpeg` and sends something else is a 400. A refused upload
leaves nothing behind.

The download answers `application/octet-stream` with
`Content-Disposition: attachment` and `nosniff`, always. This endpoint knows a
key and not what the bytes mean; guessing a type from a sniff on an
unauthenticated response is how a stored file becomes a stored script. The
feature that owns the row knows the type and will say so on its own download
endpoint.

The download serves **a feature's files and nothing else** (Phase 2 Stage
42): a key belonging to an artefact — today only the account export — is
a 404 here, because that object has an endpoint of its own which opens
its envelope and records the download. Stage 17 drew the other half of
that line; this is the half that was missing.

A dead token — expired, forged, naming a file that is not there, or
naming something this endpoint does not serve — is a **404**. Expired and forged keep different sentences, because one of them means
*open it again*.

A **spent** one is a `409 storage.upload.closed` (Phase 2 Stage 41). The PUT may
be repeated as often as a bad connection requires, but once the confirm step has
run — measuring, checksumming and counting the bytes — the token is finished, and
a late PUT would replace the object while the row went on describing the file
that was there before. 409 rather than 400 because nothing about the request is
malformed: a client that read 400 as *fix it and retry* would retry for ever.

### Where a ticket comes from

Nowhere yet, for a client. The ticket is issued by whichever feature owns the
file, and the first of those is Smart Wallet. These two endpoints exist ahead
of it so that the flow they complete is built and tested once.

---

## `GET /api/v1/document-kinds/`

The closed set of document kinds, with the label already in the reader's
language. The same arrangement as `/categories/`: the **id** is the stable
machine value a client switches on, the **label** is for showing.

```json
{
  "results": [
    {"id": "nida", "label": "National ID (NIDA)"},
    {"id": "nssf", "label": "NSSF card"},
    {"id": "passport", "label": "Passport"},
    {"id": "driving_licence", "label": "Driving licence"},
    {"id": "staff_id", "label": "Staff ID"},
    {"id": "academic_certificate", "label": "Academic certificate"},
    {"id": "professional_certificate", "label": "Professional certificate"},
    {"id": "insurance", "label": "Insurance document"},
    {"id": "other", "label": "Other document"}
  ]
}
```

Not a table and not configurable: it ships with the application and has to be
the same on both sides. A kind is never removed.

---

## `GET /api/v1/documents/`

### Query parameters

| Parameter | Example | Meaning |
|---|---|---|
| `kind` | `driving_licence` | One kind. An id the server does not know is a **400**. |
| `search` | `licence 2027` | Every word must appear in the title, the issuing authority or the notes. A second word narrows. **The number is not searched** — it is encrypted, and a server that could search it could read every one of them to answer a query. |
| `expiring_within_days` | `30` | What needs renewing. **Includes what has already expired**: somebody asking about the next month wants the licence that expired last week more than the one expiring next month. |
| `include_deleted` | `true` | Soft-deleted documents too, for a recovery screen. |
| `today` | `2026-11-29` | The device's date, so "expires today" means the user's day. |
| `limit`, `offset` | `50` | Default 50, capped at 200. |
| `ordering` | `expires_on` | One of `created_at`, `-created_at`, `title`, `-title`, `expires_on`, `-expires_on`. Default `-created_at`. |

### Response

The same envelope as every other list: `count` is the filtered total,
`total_count` the unfiltered one, and the two together are what let a client
tell *"you have added nothing yet"* from *"nothing matches"*.

---

## The document object

```json
{
  "id": 12,
  "kind": "driving_licence",
  "kind_label": "Driving licence",
  "title": "Driving licence",
  "document_number": "••••7781",
  "has_number": true,
  "number_revealed": false,
  "issuing_authority": "TRA",
  "issued_on": "2022-04-11",
  "expires_on": "2027-04-10",
  "remind_days_before": 30,
  "days_until_expiry": 497,
  "expiry_state": "valid",
  "file_count": 2,
  "asks_for_sides": true,
  "missing_sides": ["back"],
  "byte_size": 2184310,
  "notes": "",
  "created_at": "2026-12-09T09:14:00+00:00",
  "updated_at": "2026-12-09T09:14:00+00:00",
  "deleted_at": null
}
```

- `days_until_expiry` and `expiry_state` are **computed server-side**. The app
  must not subtract dates to decide a badge colour — that is the same defect
  as adding two `*Cents` values. `expiry_state` is one of `unknown` (no expiry
  date), `valid`, `expiring_soon`, `expired`. `days_until_expiry` is `null`
  when there is no date and **negative** once it has passed.
- `document_number` is **masked in every response by default**, and masked in
  a list payload *always* — `?reveal=true` is a detail-endpoint parameter and
  a list ignores it.
- `has_number` says whether there is one to reveal, so a client does not have
  to parse bullets, and so a server with no key can say *there is a number
  here and this server cannot show it*.
- `file_count` and `byte_size` count **stored** files only. A ticket is a
  promise, not a file.

---

## `POST /api/v1/documents/`

```json
{
  "kind": "driving_licence",
  "title": "Driving licence",
  "document_number": "0000007781",
  "issuing_authority": "TRA",
  "issued_on": "2022-04-11",
  "expires_on": "2027-04-10",
  "remind_days_before": 30,
  "notes": ""
}
```

Only `title` is required. `kind` defaults to `other` — somebody photographing
a letter should not have to classify it before the scan is safe, and a kind is
one tap to correct.

| Refusal | When |
|---|---|
| `title` | Blank or whitespace |
| `kind` | Not one of `/document-kinds/` |
| `expires_on` | Earlier than `issued_on`. Equal is allowed: a one-day permit is a real thing |
| `remind_days_before` | More than 730 days |
| **503** `{"detail": …}` | A number was sent and this server has no encryption key. **The document is not saved at all** — saving it without the number would mean the client believed it had stored one |

`PATCH` takes the same fields, any subset. Sending `"document_number": ""`
**clears** it, which is how somebody removes a number they would rather not
have stored.

`DELETE` is **soft** and answers **204**. The document leaves every list but
is still readable by id, so a recovery screen can show what it is about to
bring back, and `?include_deleted=true` finds it.

---

## `GET /api/v1/documents/{id}/?reveal=true`

The full number, decrypted, and **an audit entry recording that it was
shown**. The entry is written only when a number was actually produced.

A **503** means this server cannot read the number — no key, or a key that no
longer opens this row. That is distinct from `has_number: false`, which means
there is nothing to show.

---

## `GET /api/v1/documents/{id}/activity/`

This document's own history: `document_created`, `document_updated`,
`document_revealed`, `document_downloaded`, `document_deleted`. Newest first,
`limit` up to 200.

```json
{
  "count": 2,
  "limit": 50,
  "results": [
    {
      "event": "document_revealed",
      "label": "Document number revealed",
      "source_address": null,
      "at": "2026-12-09T09:20:00+00:00"
    }
  ]
}
```

`event` is the machine value and `label` is the English; the app writes the
Kiswahili from the first, the way it does for a notification. There is **no
free-text field** — no title, no number, nothing about the document itself —
because an audit trail that accumulates the data it is auditing is a second
copy of the thing that needed protecting.

---

## Files on a document

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/documents/{id}/files/` | The files on it. Orphans are not listed |
| `POST` | `/documents/{id}/files/` | Begin an upload — returns a ticket |
| `POST` | `/documents/{id}/files/{file_id}/confirm/` | Finish it |
| `GET` | `/documents/{id}/files/{file_id}/download/` | A signed, expiring URL |
| `DELETE` | `/documents/{id}/files/{file_id}/` | **204**. Bytes first |
| `POST` | `/documents/{id}/files/{file_id}/ocr/` | Ask for the text to be read |
| `GET` | `/documents/{id}/files/{file_id}/ocr/` | The text, once there is some |

`asks_for_sides` and `missing_sides` are Release 2 Phase R, and both are
derived rather than stored. The first says whether *front or back?* is a
question with an answer for this **kind** — a card has two faces, a
certificate has pages — and the second names the faces no stored scan claims,
in picker order. `missing_sides` is empty both for a document nobody asks
about and for one that has both faces, which is the same answer to a client:
there is nothing left to ask for. A client that must tell those apart reads
the first field.

A scan whose `side` is blank counts for neither face, which is why three
unlabelled photographs of an ID still report `["front", "back"]`.

### The ticket

```
POST /documents/12/files/
{ "content_type": "image/jpeg", "byte_size": 1844310, "checksum_sha256": "…",
  "side": "front" }

201 {
  "id": 88,
  "upload_url": "/api/v1/files/upload/…",
  "method": "PUT",
  "max_bytes": 10485760,
  "expires_at": "2026-12-09T09:19:00+00:00",
  "upload_state": "ticketed",
  "side": "front",
  ...
}
```

`side` is `"front"`, `"back"`, or absent. **Absent and `""` mean the same
thing — nobody said** — which is the truth about every scan uploaded before
this field existed and about every scan of something that has no faces. It is
not a default: nothing here ever guesses which face a photograph is, because
showing somebody the back of their ID labelled as the front is the one
outcome this field exists to prevent. Anything else is refused with
`wallet.scan.side.unknown` rather than filed as blank, so a client learns.

It is sent on the **ticket** and not on the confirm, because the ticket is
where the row is written; confirm only replaces what the client claimed with
what the store measured.

Then `PUT` the bytes to `upload_url` — **with no credential**, because the
signed token is the capability — and `POST .../confirm/`.

`checksum_sha256` is optional and is compared against the bytes that actually
land, which is how a client learns its upload arrived whole.

### What confirm does

Measures the stored file and writes **its** figures to the row, rather than
believing the ticket: the ticket's size came from the client, and the quota is
charged from this. A client could otherwise declare one megabyte, upload nine,
and be billed for one.

| Status | When |
|---|---|
| 200 | Confirmed. Also what a second confirm returns — a retry is not an error |
| 409 | The bytes have not arrived. The row stays `ticketed` for the sweep |
| 400 | `checksum_sha256` does not match what landed |

### Ceilings

| Limit | Value | Refusal |
|---|---|---|
| Per-file size and type | See `docs/STORAGE.md` | `storage.file.*`, as a `{"detail": …}` 400 |
| Files per document | 10 | `wallet.document.files.too_many` |
| Account storage | `LIFEPILOT_STORAGE_QUOTA_BYTES` | `storage.quota.exceeded`, which names the megabytes left. Spent by scans **and** by recordings since Stage 14 — the default holds about five ninety-minute meetings |

All three are checked **when the ticket is issued**, so a client learns before
spending a minute of somebody's mobile data.

### Downloading

```json
{
  "url": "/api/v1/files/…",
  "content_type": "image/jpeg",
  "byte_size": 1844310,
  "expires_in_seconds": 300
}
```

A link rather than the bytes: streaming a scan through a WSGI worker occupies
it for the length of a mobile transfer. The link expires, and fetching it is
recorded as `document_downloaded`, whose label reads *Scan link issued* since Stage 36: the entry marks the **issuing** of the link, and with an object store the fetch itself never reaches this server.

**409** for a file whose bytes never arrived.

---

## Reading a document's text

### `POST /api/v1/documents/{id}/files/{file_id}/ocr/`

**This is the only thing that ever starts a reading.** Confirming an upload
does not, and that absence is how expensive work stays under the owner's
control — a trigger that has to be pulled rather than a setting that can be
forgotten.

**202**, with the job, because the answer is not ready:

```json
{
  "job": {
    "id": 41, "kind": "ocr", "state": "queued",
    "target_kind": "document_file", "target_id": 88,
    "attempts": 0, "is_settled": false, "failure": "", ...
  },
  "file": { "id": 88, "ocr_state": "queued", ... }
}
```

Poll `GET /jobs/{id}/`, which carries `Retry-After` while a job is unsettled,
or `GET .../ocr/` below.

**Asking twice is one reading.** The idempotency key is derived from the work,
so a second request submits the job that already exists rather than reading
the same file twice — one job, one reading, one bill. Asking again after a
**failure** re-queues it, which is what a user tapping "try again" means.

| Status | When |
|---|---|
| 202 | A reading was started, re-queued or re-submitted |
| 200 | A reading is already in flight, or the text is already there — in which case the body is the text payload below |
| 409 | The file's bytes have not arrived |
| 429 | Over `LIFEPILOT_OCR_DAILY_LIMIT` for today |
| 404 | No such document or file, **or not yours** |

### `GET /api/v1/documents/{id}/files/{file_id}/ocr/`

```json
{
  "file_id": 88,
  "text": "JAMHURI YA MUUNGANO WA TANZANIA …",
  "character_count": 812,
  "language": "",
  "confidence": null,
  "provider": "local",
  "read_at": "2026-12-09T09:31:00+00:00"
}
```

`language` is what the text was read **as**, which is not the interface
language: a Kiswahili speaker may photograph an English certificate, and a
client must not assume the two agree.

The text is **encrypted at rest**, like a document number, and decrypted to
answer this request — so a server with no field key can neither store a
reading nor return one.

It is **what was read and nothing parsed out of it**. Turning it into
fields — a document number, an expiry date — is a separate feature that does
not exist, and when it does it will suggest rather than write.

| Status | When |
|---|---|
| 200 | There is text |
| 409 + `Retry-After` | `queued` or `running`. Ask again shortly |
| 409 | `unsupported` — it was opened and holds nothing readable. Asking again will not change that |
| 409 | `failed` — something went wrong, or this server cannot read that kind. `POST` again to retry |
| 503 | There **is** text and this server cannot read it — no field key, or one rotated away. Distinct from "there is no text" |
| 404 | Nobody has asked for this file to be read |

### `ocr_state`, on a file and on a document

| State | Means |
|---|---|
| `none` | Nobody has asked |
| `queued` · `running` | In the queue, or being read |
| `done` | There is text |
| `unsupported` | Opened, and nothing readable in it. **Retrying will not help** |
| `failed` | Something went wrong. **Retrying may help** |

A **document**'s `ocr_state` is one state for all its files, by precedence:
`running` → `queued` → `done` → `failed` → `unsupported` → `none`. Anything in
flight wins so a client can show a spinner; `done` beats `failed` because if
one file was read there *is* text.

A failed or unsupported reading **never loses the file**. It is still stored,
still downloadable, and can still be read again.

---

## Sharing a document

The one part of this API that **gives access away**. One endpoint of the four
takes no credential at all, because the person opening a share link is a
landlord or a clerk rather than a LifePilot user.

| Method | Path | Auth | Purpose |
|---|---|---|---|
| `POST` | `/documents/{id}/shares/` | Owner | Create a link. The token comes back **once** |
| `GET` | `/documents/{id}/shares/` | Owner | The links on this document, with their state |
| `DELETE` | `/documents/{id}/shares/{share_id}/` | Owner | Revoke. **204** |
| `GET` | `/shares/{token}/` | **None** | Open a link |

### `POST /documents/{id}/shares/`

```json
{ "expires_in_hours": 24, "max_views": 3 }
```

`expires_in_hours` is **required** — there is no permanent share — and must be
between **1 and 168** (a week). A value outside that is a **400** rather than
a clamp: a share's lifetime is a decision somebody is making about another
person's access to their identity document, and quietly giving them a week
when they asked for a year answers a question they did not ask.

`max_views` is optional; omitted means "as often as you like until it
expires", which is the ordinary case. Zero is a **400**.

```json
201 {
  "id": 3,
  "token": "0p9c…",
  "path": "/api/v1/shares/0p9c…/",
  "state": "active",
  "expires_at": "2026-12-10T09:00:00+00:00",
  "max_views": 3,
  "view_count": 0,
  "views_left": 3,
  "revoked_at": null,
  "created_at": "2026-12-09T09:00:00+00:00"
}
```

**`token` appears here and nowhere else, ever.** Only its hash is stored, so
this server cannot produce it again and the listing below never carries it.
Show it, or put it in a QR code, and do not expect to retrieve it.

### `GET /documents/{id}/shares/`

The same objects **without `token`**, each naming its `state`: `active`,
`expired`, `revoked` or `exhausted`. The owner is told which of their links is
which, because they are entitled to know.

### `GET /shares/{token}/` — no credential

```json
{
  "kind": "driving_licence",
  "kind_label": "Driving licence",
  "title": "Driving licence",
  "issuing_authority": "TRA",
  "issued_on": "2022-04-11",
  "expires_on": "2027-04-10",
  "files": [
    {
      "content_type": "image/jpeg",
      "byte_size": 1844310,
      "page_count": null,
      "url": "/api/v1/files/…",
      "expires_in_seconds": 300
    }
  ],
  "share": { "expires_at": "2026-12-10T09:00:00+00:00", "views_left": 2 }
}
```

`kind_label` is in the language the *request* asked for, so a link opened in
Kiswahili reads in Kiswahili.

**What this payload deliberately does not contain**, in every case because
including it would undo the point of the feature:

- `document_number`, in **any** form — not the value, and not the `••••7781`
  mask either. There is no such field to forget.
- The **OCR text**, which contains that same number.
- The owner's `notes`, which are an annotation to themselves.
- Anything about the account: no email, no id, and nothing about its other
  documents.

The files are **short-lived links rather than bytes**, and they expire in
minutes — shorter than the share, so a URL kept from a page loaded today is
useless tomorrow.

### Every dead link is a 404 with the same sentence

Expired, revoked, view-exhausted, belonging to a deleted document, and never
having existed are **one answer**. Different responses would let somebody
learn which tokens were once real.

Each opening counts against `max_views` **atomically**, so two people opening
a one-view link at the same moment get one success and one 404.

Each opening is also recorded in the owner's activity trail as
`share_resolved`, **with the caller's address** — *"somebody opened your
shared document"* is not an answer without one.

### A note for whoever deploys this

**This endpoint's URL contains the secret.** The application keeps refused
tokens out of its own log, but a reverse proxy's access log records every
path, including the ones that succeed. Keep `/api/v1/shares/` out of that
log, or log it without the path.

---

## Notepad

`backend/notes/` and `backend/api/notes_views.py`. Phase 2 Stage 6.
`docs/NOTES.md` is why it is shaped this way; this is what it serves.

**It is a notepad and not a diary.** There is no entry date, no "one note per
day", and no endpoint that means "today's note". That absence is the feature.

| Method | Path | What |
|---|---|---|
| `GET` | `/folders/` | The whole tree, flat, with depth and breadcrumbs |
| `POST` | `/folders/` | Create one |
| `GET` | `/folders/{id}/` | One, deleted ones included |
| `PATCH` | `/folders/{id}/` | Rename or move |
| `DELETE` | `/folders/{id}/` | **204**. Soft, and its contents move up |
| `GET` | `/notes/` | A page of notes, with every filter below |
| `POST` | `/notes/` | Create one |
| `GET` | `/notes/{id}/` | One, with its body, its draft and its attachments |
| `PATCH` | `/notes/{id}/` | Change it. Clears the draft |
| `DELETE` | `/notes/{id}/` | **204**. Soft |
| `POST` | `/notes/{id}/restore/` | Undelete. Idempotent |
| `PUT` | `/notes/{id}/draft/` | Autosave |
| `DELETE` | `/notes/{id}/draft/` | Throw the draft away, keep the note. **204** |
| `GET` | `/notes/{id}/activity/` | This note's own history |
| `GET` | `/notes/{id}/documents/` | The wallet documents attached to it |
| `POST` | `/notes/{id}/documents/` | Attach one |
| `DELETE` | `/notes/{id}/documents/{document_id}/` | Detach. **204** |
| `GET` | `/note-tags/` | The account's tags, with counts |

Another account's note or folder is a **404**, never a 403.

---

## `GET /api/v1/notes/`

```
?folder=3            in that folder
?folder=none         not filed at all — a question people ask on purpose
?tag=work            matched case-insensitively
?search=two words    every word must appear, in the title or the body
?has_reminder=true   only notes that ask to be looked at again
?source=minutes      only notes written from a meeting
?include_deleted=true
?ordering=-updated_at   | updated_at | -created_at | created_at
                        | title | -title | remind_at
?limit=50&offset=0
```

```json
{
  "results": [
    {
      "id": 7,
      "title": "Bridge meeting",
      "excerpt": "Tulikubaliana kwamba bajeti ya daraja…",
      "character_count": 812,
      "folder": 3,
      "folder_name": "Work",
      "source": "written",
      "tags": ["work", "bridge"],
      "document_count": 1,
      "remind_at": "2026-12-15T08:00:00+00:00",
      "reminder_state": "scheduled",
      "days_until_reminder": 5,
      "has_draft": false,
      "created_at": "2026-12-09T11:30:00+00:00",
      "updated_at": "2026-12-09T11:41:00+00:00",
      "deleted_at": null
    }
  ],
  "count": 1,
  "total_count": 1,
  "limit": 50,
  "offset": 0,
  "next_offset": null
}
```

**A list carries `excerpt` and not `body`.** Fifty notes with full bodies is
a payload measured in hundreds of kilobytes, most of it never shown. The
excerpt is the first 200 characters cut at a word, with no ellipsis added —
whether to draw one is the client's business, and `character_count` is how it
knows there is more.

**`?search=` narrows.** Every term must appear, in the title or the body, so
a second word gives *fewer* results. A `%` or a `_` is a character and not a
pattern. At most six terms are used.

`?ordering=remind_at` puts the soonest first and the notes with no reminder
**last**, on both engines.

An unknown `ordering` or a `folder` that is not yours is a **400**. An
unknown `tag` is an empty list, not a refusal: a client holding a tag that
was just deleted asked a reasonable question.

---

## `POST /api/v1/notes/`

```json
{
  "title": "Bridge meeting",
  "body": "Tulikubaliana kwamba bajeti ya daraja itaongezwa.",
  "folder": 3,
  "tags": ["work", "Bridge"],
  "remind_at": "2026-12-15T08:00:00Z"
}
```

Everything is optional **except that a note cannot be empty**: it needs a
title or something written in it. A note with no title is ordinary —
somebody jotting a phone number down should not have to name it first.

| Refusal | When |
|---|---|
| `body` → `notes.note.empty` | Nothing in the title and nothing in the body, after stripping |
| `body` → `notes.note.too_long` | Past 50,000 characters |
| `folder` | Not a folder of yours |
| `tags` → `notes.tag.too_many` | A **new** tag past 200 for the account. Reusing an existing one is always allowed |
| `remind_at` → `notes.reminder.past` | A moment that has gone, with two minutes of grace |
| `remind_at` → `notes.reminder.too_far` | More than 730 days ahead |

`tags` is **replaced**, not added to: sending `[]` clears them. A list of
more than ten is truncated rather than refused — a client that sends eleven
has a UI problem and the person typing has a note to save. `Work` and `work`
are one tag, and the spelling first stored is the one shown.

The body is stored **exactly as typed**, trailing whitespace included: two
trailing spaces are a line break in Markdown. A title is trimmed.

`PATCH` takes the same fields, any subset, and **clears the draft** —
saving is what the draft was a draft of.

`DELETE` is soft and answers **204**. The note leaves every list, is still
readable by id, and `?include_deleted=true` finds it.
`POST /notes/{id}/restore/` brings it back and is idempotent.

---

## `PUT /api/v1/notes/{id}/draft/`

```json
{"title": "Bridge meeting", "body": "Half a sentence"}
```

```json
{
  "title": "Bridge meeting",
  "body": "Half a sentence",
  "saved_at": "2026-12-09T11:42:03+00:00"
}
```

The cheap half of autosave (decision **D74**). The client keeps a local
draft, which is what survives a dead battery; this is what survives a new
device.

Four things a client can rely on:

- **It does not change the note.** `body` is what was saved and the draft is
  what is being typed, which is what makes recovery possible.
- **It does not touch `updated_at`**, so a list ordered by what was touched
  last does not reshuffle itself while somebody types.
- **It is not in the activity trail.** A draft save is a keystroke batch.
- **An empty draft is still a draft** — `has_draft` is true after
  `{"body": ""}`, because somebody who deleted everything has made a change
  worth recovering.

`DELETE` on the same path discards it and is idempotent. The detail payload
carries `draft` as `{title, body, saved_at}` or `null`.

Its own throttle: `LIFEPILOT_DRAFT_RATE`, 120/min, separate from the default
floor so autosaving cannot exhaust the allowance the rest of the app needs.

---

## `GET /api/v1/folders/`

```json
{
  "results": [
    {
      "id": 3,
      "name": "Work",
      "parent": null,
      "path": ["Work"],
      "depth": 1,
      "note_count": 4,
      "child_count": 1,
      "created_at": "2026-12-01T09:00:00+00:00",
      "updated_at": "2026-12-01T09:00:00+00:00",
      "deleted_at": null
    }
  ],
  "count": 1,
  "max_depth": 8
}
```

Flat, in name order, with `depth` and `path` already worked out — a client
indents rather than sorts, and the breadcrumb is one bounded walk on the
server rather than a request per level. `max_depth` travels so a client can
grey out "new subfolder" without holding a copy of the rule.

`?include_deleted=true` lists the bin. Counts are of **live** notes and live
child folders.

### `PATCH /api/v1/folders/{id}/` — rename or move

| Refusal | When |
|---|---|
| `name` → `notes.folder.name.required` | Blank or only spaces |
| `parent` → `notes.folder.unknown` | Not a folder of yours |
| `parent` → `notes.folder.cycle` | Inside itself, or inside one of its own descendants |
| `parent` → `notes.folder.too_deep` | The **subtree** would end up past eight levels |

The depth question is about the subtree, not the folder: moving a folder
moves everything under it, so a three-level branch cannot go under a
six-level parent.

### `DELETE /api/v1/folders/{id}/` — and its contents move up

**204.** Soft, and before the folder is marked gone its child folders and
its notes move to its own parent — or to the top, if it had none. A folder
is a container, and tidying a container should not take what was in it.

---

## `POST /api/v1/notes/{id}/documents/`

```json
{"document_id": 12}
```

```json
{
  "id": 12,
  "kind": "driving_licence",
  "kind_label": "Leseni ya udereva",
  "title": "Driving licence",
  "expires_on": "2027-04-10",
  "expiry_state": "valid",
  "days_until_expiry": 487
}
```

Attachments are **wallet documents and nothing else** (decision **D73**):
one upload path, one OCR path, one quota.

**201** the first time, **200** when it was already attached — the same
state either way, and a client retrying a request it is not sure arrived
should not have to care which time it was.

The payload carries **no `document_number`, not even the mask**. A note
showing an attachment needs a name, a kind and whether the thing has
expired.

A document that is not yours is a **400** on `document_id` with the
wallet's own `wallet.document.unknown` — it is the wallet's record that is
missing. Past ten attachments is `notes.document.too_many`.

Detaching answers **204** whether or not there was anything to detach, and
does nothing to the document: a note is a place a document is mentioned, not
a place it lives. A document that is deleted drops out of the list without
the link being touched.

---

## `GET /api/v1/notes/{id}/activity/`

The same shape a document's history has, and the same closed vocabulary:
`note_created`, `note_updated`, `note_deleted`, `note_restored`,
`note_document_attached`, `note_document_detached`. Folder events —
`folder_created`, `folder_updated`, `folder_deleted` — are on
`/account/activity/`, because a folder that has been deleted has no
endpoint of its own worth keeping.

**No draft saves, and no content.** There is no free-text column on an audit
row, so nothing anybody wrote can be in it.

---

## `GET /api/v1/note-tags/`

```json
{
  "results": [{"id": 4, "name": "NSSF", "note_count": 2}],
  "count": 1
}
```

Per account, in folded order, counting **live** notes. A tag whose only note
is in the bin reads as a tag with nothing in it, which is what it is.

---

## Recordings and transcripts

Module C's backend, Phase 2 Stage 9. `MEETINGS.md` has the model, the
rules and the costs. Minutes, export and approval are Stage 10 and do not
exist.

### `POST /api/v1/recordings/`

**Registers** a recording the device has already made or is making. There
is no endpoint that *starts* one, and there must never be: capture begins
from a tap on a phone and from nowhere else.

```json
{
  "title": "Board meeting",
  "consent_acknowledged": true,
  "source": "device",
  "started_at": "2026-12-09T14:30:00Z",
  "duration_ms": 2730000,
  "measured_duration_ms": 2730000,
  "language_hint": "mixed"
}
```

`measured_duration_ms` is `null` until the audio is confirmed, and after
that it is `null` only for a container that does not declare its own
length — see the confirm endpoint below.

`consent_acknowledged` is **required in effect**: without it the answer is
a **400** keyed on that field with `meetings.consent.required`, and no row
is written. It is a flag and not a timestamp — the server stamps the time,
because evidence written by the party being evidenced is not evidence, and
there is no way for a client to supply or later change it.

Only `true` and the string `"true"` mean yes. Not `1`, not `"yes"`, not
`"maybe"` — see `MEETINGS.md` section 1 on why that list is explicit.

`language_hint` is one of `en`, `sw`, `mixed`, `unknown` and defaults to
**`unknown`**. Anything else is a 400. `mixed` and `unknown` tell the
provider nothing, which is what makes a multilingual model detect rather
than force one language's vocabulary.

A recording with no `title` gets `Meeting <date> <time>` — an identifier,
the same in both languages, because a localised name would be a word
written by the server. Draw a friendlier one from `started_at`.

### The recording object

```json
{
  "id": 7,
  "title": "Board meeting",
  "source": "device",
  "started_at": "2026-12-09T14:30:00+00:00",
  "duration_ms": 2730000,
  "language_hint": "mixed",
  "consent_acknowledged_at": "2026-12-09T14:29:58+00:00",
  "has_audio": true,
  "upload_state": "stored",
  "content_type": "audio/mp4",
  "byte_size": 18204416,
  "checksum_sha256": "...",
  "transcription_state": "done",
  "transcript": { "id": 3, "segment_count": 412 },
  "created_at": "...", "updated_at": "...", "deleted_at": null
}
```

`transcript` is a **summary and never the segments**: a list of recordings
must not carry a thousand segments per row. No `storage_key` is ever sent.

| `transcription_state` | What it means |
|---|---|
| `none` | Nobody has asked. The ordinary state |
| `queued` / `running` | In flight. Poll |
| `done` | There is a transcript |
| `failed` | Retrying may work |
| `unsupported` | Nothing to transcribe. Retrying will not help |

### Asking the assistant about a meeting

Release 2 Phase Q, §8. **No new endpoint.** `POST /api/v1/assistant/chat/`
answers meeting questions as well as financial ones, in the same
conversation, out of the same daily allowance, through the same provider
seam — which is §8's *do not introduce a completely separate AI assistant
unnecessarily*.

A question is a meeting question when it names a meeting **and** asks one
of §8's seven: main issues discussed, decisions made, tasks assigned to
me, what a speaker said, what remains unresolved, what to follow up on, or
summarise the meeting. Anything else reaches the ledger exactly as before.

```json
{"message": "What decisions were made in the meeting?", "recording_id": 7}
```

`recording_id` is optional and narrows to one meeting, which is what a
question typed on a meeting's screen means. A value that is not a number
is treated as absent rather than refused: the worst it costs is a broader
answer.

The reply is the assistant's ordinary payload, with:

- **`topic`** one of `meeting_topics`, `meeting_decisions`,
  `meeting_actions`, `meeting_speaker`, `meeting_open`,
  `meeting_follow_up`, `meeting_summary`;
- **`tools_used`** `["meetings"]`;
- **`used_financial_data`** `false` — a meeting answer is never a
  financial one;
- **`insights[0].rows`** the evidence, one row per citation, with
  `label` a `m:ss` timestamp and `value` what was said. §8's *link answers
  to transcript segments and timestamps* and §11's *link decisions and
  tasks to supporting transcript evidence* are the same requirement from
  two directions, and this is where both are met.

**The sentence above the card carries only counts.** Every claim is in the
rows, and every row is something somebody said — with no model configured
there is nothing here that composes prose about what a meeting *meant*,
which is §11's *avoid generating unsupported facts* honoured by having no
code path that could.

An empty answer names **why** rather than saying *no results*: draft the
minutes, name the voices on the transcript, or accept that nothing was
settled. Those need three different things from the reader.

A **rejected** item is never an answer, and the question's own language
wins over the app's setting — somebody reading in English who types in
Kiswahili is asking in Kiswahili.

---

### `GET /api/v1/recordings/search/`

Release 2 Phase Q, §10. Searches meeting titles, transcript content,
speaker names, summaries, topics, decisions and action items.

```
GET /api/v1/recordings/search/?q=Asha%20budget
```

```json
{
  "query": "asha budget",
  "results": [
    {
      "recording": { "id": 7, "title": "Board meeting", "...": "..." },
      "where": ["transcript", "decisions"],
      "excerpt": "We agreed to cut the budget."
    }
  ],
  "count": 1,
  "considered": 12,
  "complete": true
}
```

**Every term must appear somewhere in the meeting**, not all in one
field: *"Asha budget"* finds the meeting where Asha talked about the
budget. A second word narrows, which is the only behaviour a person
expects from typing one.

`where` names which parts matched so a result can say why it came back,
and `excerpt` is the first matching line — one line, because a result
quoting every match would be the transcript again.

**`considered` and `complete` are not decoration.** Everything searched
except the title is encrypted at rest, so none of it can be a `WHERE`
clause: the words are decrypted and matched in Python, which makes this
the most expensive read in the product. It reads at most **50** meetings,
newest first, and **200** segments within each. `complete` is false when
either ceiling was reached, because a search that silently stopped looking
would answer *not found* about a meeting that is there — the one answer a
search must never give wrongly.

Narrowing with `status`, `language_hint`, `started_after` or
`started_before` makes it both cheaper and **more complete**: fewer
meetings considered means fewer of them cut off.

A **rejected** item is never searched. Somebody read it and said it was
wrong, and returning a meeting because of it would be the product arguing
with them.

The ordinary list also gains **`?open_actions=1`** for §10's *outstanding
action items* — a `WHERE` clause over a state, which is in the clear,
which is what makes that one of §10's filters the database can answer.

---

### `GET /api/v1/recordings/summary/`

Release 2 Phase P. What the account's meetings add up to.

```json
{
  "total": 12,
  "total_duration_ms": 4321000,
  "awaiting_transcription": 3,
  "completed": 7,
  "by_status": {
    "draft": 0, "recording": 0, "uploading": 1, "processing": 1,
    "failed": 0, "completed": 9, "archived": 1, "deleted": 0
  }
}
```

**It takes no parameters, deliberately.** A total that moved when somebody
typed in a search box would not be a total; the list endpoint already says
how many matched, in `count` beside `total_count`.

`by_status` is keyed on the **derived** status each row carries, so a
breakdown and the rows in a filtered list cannot disagree — the counting
reads `meetings.status.of` rather than a second set of `WHERE` clauses.
Every key is present even at zero, so a client need not tell *none in this
state* from *this server does not know that state*.

`awaiting_transcription` means **nothing has listened to this yet and
something still could**: audio is there, there is no transcript, and
transcription has not been refused outright. One being transcribed right
now is not counted (the work is happening); one whose language no provider
handles is not counted (nothing is ever going to); one that **failed** is
counted, because `failed` and `unsupported` differ by exactly *trying
again may work*.

---

### `GET` / `PATCH` / `DELETE /api/v1/recordings/{id}/`

`PATCH` takes `title` and `language_hint` only. It cannot re-ask for
consent and cannot rewrite the stamp. `DELETE` is a soft delete, **204**.

The list takes `limit`, `offset`, `ordering` (`-started_at` by default, so
a meeting uploaded today that happened last week sits below today's),
`language_hint`, `transcription_state`, `search` and `include_deleted`.
`search` matches **titles only** — see `MEETINGS.md` section 8 on why a
transcript is not searched. An unrecognised value for any of them is a
400, not silence.

### `GET /api/v1/recordings/` — narrowing the list

Release 2 Phase P adds three query parameters to the list, all additive.

| | |
|---|---|
| `status=` | the **derived** status a row shows — one of `draft`, `recording`, `uploading`, `processing`, `failed`, `completed`, `archived`, `deleted` |
| `started_after=` | `YYYY-MM-DD`, inclusive, against `started_at` |
| `started_before=` | `YYYY-MM-DD`, inclusive of that whole day |

`transcription_state=` is unchanged and is a **narrower** question — *has
anything listened to this* rather than *what state is this meeting in*. A
client from before this phase asks that one.

`status=deleted` implies `include_deleted=1`: the two would otherwise
contradict each other and answer an empty list for a filter the client was
offered.

Both dates are whole days against **`started_at`**, which is when the
meeting happened. `created_at` is when its row was written, and that is an
audit fact nobody filters a list by. An unparseable date is a field-keyed
**400** with `query.date.format` — the transactions list's own parser and
its own refusal, rather than a second spelling of *that is not a date*. An
unknown status is a **400** with `meetings.status.unknown`, which names the
ones there are.

---

### `POST /api/v1/recordings/{id}/audio/`

The ticket. `duration_ms` is **required**, unlike a document file's
figures, because **ninety minutes is checked here** — before 150 MB
crosses a mobile connection, which is the only moment refusing is cheap.

```json
{"content_type": "audio/mp4", "byte_size": 18204416, "duration_ms": 2730000}
```

`audio/mp4` and `audio/wav` only (decision D72); 150 MB; 90 minutes.
Anything else is a 400 — `meetings.audio.type.unsupported` for a type that
is not audio at all. **201** with the ticket's `upload_url`, then `PUT`
the bytes to it as with every other file in this API.

A second audio file on a recording that already has one is a **409**: one
recording, one audio file, or the second would be a second meeting wearing
the first one's consent stamp.

### `POST /api/v1/recordings/{id}/audio/confirm/`

The size and checksum become the **store's** figures. Confirming twice is
a 200, not an error — it is what a retrying client does. Bytes that never
arrived are a **409** and the row stays `ticketed` for the orphan sweep.

**Confirming does not start transcription.**

**The duration is measured here** as of Phase 2 Stage 16, and the
ninety-minute ceiling is enforced against the measurement rather than
against what the client declared (risk R50). An ISO-BMFF container says how
long it is in `moov/mvhd` and a WAV says it in `fmt `/`data`, so no decoder
is involved — see `backend/meetings/audio.py`.

| | |
|---|---|
| The file says, and it fits | `duration_ms` becomes the measurement, and `measured_duration_ms` repeats it |
| The file says, and it does not fit | **400** `storage.file.duration.too_long`, the bytes are deleted, and the row goes back to `orphaned` |
| The file does not say | `duration_ms` keeps the declared figure and `measured_duration_ms` is `null` |

A client cannot tell the first case from the third by looking at
`duration_ms`, which is exactly why `measured_duration_ms` travels beside
it: one is a figure and the other is a claim.

### `GET /api/v1/recordings/{id}/audio/download/`

A signed expiring URL, not the bytes. Audited.

```json
{"url": "...", "content_type": "audio/mp4", "byte_size": 18204416,
 "duration_ms": 2730000, "expires_in_seconds": 300}
```

### `POST /api/v1/recordings/{id}/transcribe/`

The **only** thing that starts a transcription. **202** with a job
reference; poll `GET /jobs/{id}/`.

```json
{"job": {"id": 12, "state": "queued"}, "recording": {"id": 7}}
```

Asking twice is one job, so a second request answers **200** with the job
that already exists rather than paying for the same audio twice. A **429**
(`meetings.transcription.limit`) once the day's allowance is spent — ten
by default, because a transcription is minutes of billing where an OCR
reading is seconds of CPU.

The job's `cost_units` is **minutes of audio**, rounded up.

### `GET /api/v1/recordings/{id}/transcript/`

```json
{
  "recording_id": 7,
  "transcript": {
    "id": 3, "language": "sw", "provider": "local",
    "has_speaker_labels": false, "was_truncated": false,
    "segment_count": 412, "character_count": 38104,
    "confidence": null, "was_edited": true,
    "created_at": "...", "edited_at": "..."
  },
  "count": 412, "limit": 500, "offset": 0, "next_offset": null,
  "results": [
    {"index": 0, "start_ms": 0, "end_ms": 2500, "duration_ms": 2500,
     "speaker_label": "", "text": "Habari za asubuhi.", "is_edited": false}
  ]
}
```

Release 2 Phase P adds **`?search=`**, and `total_count` beside `count`.

A transcript's segments are encrypted at rest, so this cannot be a `WHERE`
clause: the words are matched after they are decrypted, on the server,
over the **whole** transcript rather than the page the reader is on. A hit
keeps its own `index`, so a line found by searching is corrected exactly
where it was found. Matching is case-insensitive.

`count` is how many matched and `total_count` is how many lines the
transcript has, which is what tells *no line matches your search* apart
from *this transcript is empty*.

`index` is contiguous from zero and is how a segment is addressed back.
`speaker_label` is an identifier (`S1`) or blank, **never a person** — see
`MEETINGS.md` section 10.

`transcript.language` is what the provider **found** and may differ from
the recording's `language_hint`. That is information, not an error.

Four different answers when there is no transcript, and a client has to
tell them apart:

| | |
|---|---|
| **409** + `Retry-After: 15` | still running — wait |
| **409**, no `Retry-After` | `meetings.transcription.nothing` — nothing was said, do not wait |
| **409** | `meetings.transcription.failed` — asking again may work |
| **404** | never asked for |

### `PATCH /api/v1/transcripts/{id}/segments/{index}/`

```json
{"text": "Habari za asubuhi wote."}
```

Text only: the times are the audio's, and a client that could move a
timestamp could make Stage 10's citation point at the wrong sentence. The
segment comes back with `is_edited: true` and the transcript records
`edited_at`.

Empty is a 400 (`meetings.transcript.segment.empty`) — hollowing a segment
out would leave a citation target with no evidence in it. Over 2,000
characters is a 400 rather than a silent split, because splitting what
somebody typed would renumber everything after it.

A transcript belonging to another account is a **404**: `Transcript` has no
owner column, so the join through its recording *is* the authorization.

---

### `GET /api/v1/transcripts/{id}/segments/{index}/revisions/`

Release 2 Phase M. What this sentence has said, oldest first.

```json
{
  "transcript_id": 12,
  "index": 0,
  "current": "Tuanze kikao cha bodi.",
  "is_edited": true,
  "count": 2,
  "results": [
    {"index": 0, "source": "machine", "text": "Tuanze kikao cha boda.",
     "created_at": "2026-12-21T10:04:00"},
    {"index": 1, "source": "person", "text": "Tuanze kikao cha bodi.",
     "created_at": "2026-12-21T10:06:12"}
  ]
}
```

**Revision zero is always the machine's.** Before this phase an edit
overwrote the segment and set `is_edited` — so the product could say *a
person changed this* and could not say what it used to be, which is the
half that matters when the question is whether the correction was right.

`results` is **empty** for a segment nobody has corrected, and a reader
should take that as *one version, the one in `current`* rather than as no
words. Revisions are written lazily, on the first edit, because a
ninety-minute meeting is over a thousand segments and almost none of them
are ever touched.

The fifty-first correction to one sentence is a 400
(`meetings.transcript.segment.history_full`). It is refused rather than
rotated, because the row that would be dropped to make room is revision
zero — the original, which is the thing this endpoint exists for.

---

### `POST /api/v1/recordings/{id}/live/`

Release 2 Phase M, §5. Mints a **short-lived key** and answers with it
once. The audio then goes from the device straight to the provider; it
does not pass through this server.

```json
{
  "session": {
    "id": 7, "recording_id": 12, "state": "requested",
    "provider": "soniox", "client_reference_id": "lp-9f2c…",
    "expires_at": "2026-12-21T10:14:00",
    "requested_at": "2026-12-21T10:04:00",
    "started_at": null, "finished_at": null,
    "claimed_audio_ms": 0, "segment_count": 0,
    "failure_code": null, "is_open": true
  },
  "stream": {
    "session_id": 7,
    "websocket_url": "wss://stt-rt.soniox.com/transcribe-websocket",
    "api_key": "snx_temp_…",
    "expires_at": "2026-12-21T10:14:00",
    "authorization": {
      "header": "Authorization: Bearer <api_key>",
      "protocols": ["soniox-api-key", "<api_key>"],
      "in_start_message": false
    },
    "config": {
      "model": "stt-rt-v6", "audio_format": "auto",
      "enable_speaker_diarization": true,
      "enable_language_identification": true,
      "language_hints": ["sw"]
    },
    "max_session_duration_seconds": 5400
  }
}
```

**`stream.api_key` is the only credential this API ever returns, and it is
returned exactly once.** It is temporary, single-use and session-capped,
and **nothing writes it down** — `LiveSession` has no column for it. The
server's own key never leaves the server, which is what makes this safe to
give a phone.

`authorization` says *how* to send it, because the provider deprecates the
`api_key` field of the start message on **15 January 2027** and a client
that sends it there is refused from that date. Use the header or the
protocols list, never both, and never the start message.

`config` is built by the server rather than by the app: what this product
asks a transcription engine for is a decision about the product. Send it
as the first message on the socket, unchanged.

A server with no `LIFEPILOT_SONIOX_API_KEY` answers **503**
(`meetings.live.unavailable`), and the sentence says the owner can still
record and transcribe afterwards — which is true, and is what somebody
needs to hear before a meeting starts. The eleventh session in a day is a
400 (`meetings.live.limit`); the burst ceiling is `LIFEPILOT_LIVE_RATE`.

Audited as `live_transcription_started`. It is its own event rather than a
second `transcription_requested`, because this is the moment audio leaves
the account and there is no job, no stored file and no provider call to
infer it from.

---

### `GET /api/v1/recordings/{id}/live/`

Every live session this recording has had, newest first — §5's *track
transcription requests and their statuses*. Same `session` shape as above
and **never a key**.

`claimed_audio_ms` is named for what it is. The audio never passed through
this server, so that figure is what the client said; the provider's own
usage log, keyed on `client_reference_id`, is what a bill is checked
against.

---

### `GET` / `PATCH /api/v1/live/{id}/`

`PATCH` takes `state`, and only `streaming` or `failed`:

```json
{"state": "streaming"}
```

A client may **not** set `finished` — that is what `finalise` below means,
and a client that could set it directly could mark a session finished with
no transcript behind it. A session that has already finished is a 400
(`meetings.live.closed`).

---

### `POST /api/v1/live/{id}/finalise/`

Stores what the client streamed as the recording's transcript.

```json
{"tokens": [{"text": "Habari", "start_ms": 600, "end_ms": 760,
             "is_final": true, "speaker": "1"}],
 "claimed_audio_ms": 61000}
```

`tokens` is the provider's own token list, passed through untouched.
Anything `is_final: false` is **dropped** — a provisional guess must not be
stored as settled — and the same normaliser, ceilings and splits apply as
to an uploaded transcript. One transcript per recording, so finalising
replaces whatever stood.

Tokens that hold no words are a 400 (`meetings.live.nothing`): a microphone
in a bag streams perfectly and says nothing, which is a real outcome rather
than a failure.

**An expired key can still be finalised**, deliberately — the stream ran
and the words are on the device, and refusing them because a clock passed
would throw away a meeting somebody recorded. Finalising twice is refused.

This is the one transcript in the product the server did not fetch itself,
which is inherent in a direct stream; see `docs/MEETINGS.md` for what that
does and does not guarantee.

---

### `GET /api/v1/recordings/{id}/speakers/`

Every voice the transcript tells apart, and what the owner calls each one.

```json
{"recording_id": 12, "max_speakers": 15,
 "results": [{"label": "1", "name": "Asha Mwinamira"},
             {"label": "2", "name": ""}]}
```

`label` is the provider's own identifier. `name` is **the owner telling us**
who that voice was — a fact they already had. Nothing in this product works
out who `1` is: a voice is biometric data, and matching one to a person is a
different product with a different assessment behind it.

Labels are read from the segments, so a transcript with no diarization
answers an empty list. `max_speakers` is the provider's own ceiling.

---

### `PUT` / `DELETE /api/v1/recordings/{id}/speakers/{label}/`

```json
{"name": "Asha Mwinamira"}
```

An **empty name removes** the alias rather than storing a blank one, which
is what clearing a field means. A label that is not in the transcript is a
400 (`meetings.speaker.unknown`) — an alias for a voice that is not in the
meeting is a row that could never be shown.

The name is **encrypted at rest**, like `responsible_name` on a minutes
item and for the same reason: it is a person's name, and often a person who
has never used this product. It is scoped to **one recording** — `1` in two
meetings is two unrelated voices, and carrying a name across would be the
matching this product refuses to do.

Audited as `speaker_named`. The entry holds the recording and not the name:
there is no free-text column on the audit trail, which is the oldest rule
that table has.

---

### `POST /api/v1/recordings/{id}/minutes/`

Drafts the minutes. Transcribing does not do this; **asking does** — the
third time this API has made that choice, and the strongest case for it:
drafting is the one operation that hands a whole meeting's words to
whatever is configured to read them.

**202** with a job reference; poll `GET /jobs/{id}/`. Asking twice is one
job, so a second request answers **200** with the minutes that already
exist rather than paying for the same transcript twice — and an
**approved** set is never re-drafted.

A **409** (`meetings.minutes.no_transcript`) before the recording has been
transcribed: minutes come from the transcript, and the sentence says so.
A **429** once the day's allowance is spent (ten by default).

The job's `cost_units` is **segments of transcript**, not minutes of
audio: a drafting provider reads the transcript, so its length is what it
is billed for.

### `POST /api/v1/recordings/{id}/notes/`

Release 2 Phase Q, §7. Files a meeting into the Notepad.

```json
{"keep": "summary"}
{"keep": "items"}
{"keep": "excerpt", "source_index": 14}
```

Answers **201** with `{"note_id": 9, "keep": "summary", "already_saved":
false}`, or **200** with `already_saved: true` when the same thing had
been saved before.

**It writes an ordinary `Note`** — the same row the notepad screen lists,
with the same folders, tags, attachments and search — carrying
`source=minutes` so a reader knows it was generated from a recording
rather than typed. What is added is a link row, so the Notepad need not
know what a meeting is.

**Retrying does not leave two copies**, which §7 asks for in those words.
A unique constraint on `(recording, keep, source_segment)` is the answer
rather than an idempotency key, because that triple *is* the same thing
saved twice: saving the summary again rewrites one note, and saving two
different lines makes two. The rewrite is deliberate — a summary somebody
has since edited is what they want in the Notepad, not the old one.

An **excerpt** carries the chosen line, the one before it and the four
after: a single sentence is rarely what *relevant transcript excerpt*
means, and a page of it is the transcript again, which is one tap away.

**`minutes` is not one of the three.** Approving a set of minutes already
writes a note (`Minutes.note`), and a second path would be two answers to
*where did these minutes go*.

Refusals: `meetings.note.kind.unknown` for a `keep` that is not one of the
three, `meetings.note.nothing` where there is nothing yet to save — a
refusal rather than an empty note, because an empty note is something
somebody goes looking into — and `meetings.segment.unknown` for a line
that is not in the transcript.

---

### `POST /api/v1/recordings/{id}/minutes/regenerate/`

Release 2 Phase Q, for §2's *regenerate*. **202** with a job and a count:

```json
{"job": {"id": 31, "state": "queued", "kind": "minutes"}, "keeping": 4}
```

`keeping` is how many items of the current draft will survive, so a client
can say *"four of your items will be kept"* before anybody taps rather
than afterwards.

**What survives is every item a person has touched** — edited, confirmed
or rejected — and whichever of the two summaries they have written. §2
asks for regeneration and §11 asks that user edits be preserved, and this
is the only reading of the two that does not break one of them. An
untouched item is a model's unverified output, and replacing it with a
newer model's costs nobody anything.

`POST minutes/` is unchanged and still **returns** an existing draft
rather than redrafting it: the handler cannot tell the two requests apart,
because a job row holds no parameters, so the distinction lives at the
edge where it is visible.

Refused with **409** `meetings.minutes.already_approved` once the minutes
are signed off, **404** `meetings.minutes.none` when there is no draft to
regenerate, and **400** `meetings.minutes.limit` past the daily
allowance — which a redraft counts against, because drafting is the
operation that hands a whole meeting's words to whatever is configured to
read them.

---

### `GET /api/v1/recordings/{id}/minutes/`

The minutes, or why there are none — four answers a client has to tell
apart:

| | |
|---|---|
| **200** | the minutes |
| **409** + `Retry-After: 5` | `meetings.minutes.pending` — being drafted, or **interrupted** with retries left (see the jobs section: an unexplained failure is retried, a coded one is final) |
| **409** | `meetings.minutes.nothing` — the job ran and nothing in the recording reads as a decision or an action. Retrying will not help |
| **409** | the job is out of attempts, carrying **its own** failure code |
| **404** | `meetings.minutes.none` — never asked for |

The last two rows are **two codes and not one** because a client acts on
them differently: *never asked for* is an offer to make and *the job
looked and found nothing* is not. `meetings.minutes.nothing` answered both
until Stage 11, which left a client unable to tell whether to draw the
button.

### The minutes object

```json
{
  "id": 3,
  "recording_id": 7,
  "state": "draft",
  "body": "",
  "provider": "local",
  "model": "extractive",
  "language": "sw",
  "generated_at": "2026-12-09T15:02:00+00:00",
  "approved_at": null,
  "note_id": null,
  "counts": {"decision": 1, "action": 1, "risk": 1, "total": 3, "open_actions": 1},
  "items": [
    {
      "id": 11,
      "kind": "action",
      "text": "Action for Juma to send the quotation.",
      "responsible_name": "Juma",
      "due_on": null,
      "state": "open",
      "is_edited": false,
      "source": {
        "segment_index": 2,
        "start_ms": 9000,
        "end_ms": 14000,
        "speaker_label": "",
        "text": "Action for Juma to send the quotation."
      }
    }
  ],
  "updated_at": "2026-12-09T15:02:00+00:00"
}
```

**Every item has a `source`, and it carries the segment's text.** That is
the rule the whole feature rests on — *a provider may summarise segments
it was given, and every extracted item points at one* — and the text
travels so a reviewer can check the claim without a second request per
item. An item whose citation a provider invented is **dropped before it
is stored**, so a client never sees one without a `source`.

`kind` is `decision`, `action` or `risk`. `state` is `open`, `done` or
`dropped` — dropped is a state, not a deletion, because an action somebody
decided not to do is part of the record.

`responsible_name` is a name **as spoken in the meeting**, never an
account. `counts` is computed by the server, because a client folding over
items to count them is the defect Rule 1 exists to name.

`body` is Markdown and starts **empty**: the local drafter can find what
was said, and only somebody who was there can say what the meeting was
about.

### `PATCH /api/v1/minutes/{id}/`

```json
{
  "body": "## What happened\n\nWe chose the Ubungo supplier.",
  "items": [
    {"id": 11, "text": "Juma to send the quotation.", "responsible_name": "Juma Said",
     "due_on": "2026-12-18", "state": "done", "kind": "action"}
  ]
}
```

`body` is kept **exactly**, including its whitespace. Each entry in
`items` must name one by `id`; everything else is optional.

**There is no way to create an item.** An item with no citation would be
the one row a reader cannot check and cannot tell apart from the ones they
can — write it in the `body` instead, which is obviously a person's own
words. An entry with no `id` is a 400.

An item's **citation cannot be changed**: a client that could move one
could make it point at a sentence that says something else.

An **approved** set of minutes is read-only: **409**
`meetings.minutes.already_approved`.

### `POST /api/v1/minutes/{id}/approve/`

Signs the minutes off and **writes a note**.

```json
{"minutes": { }, "note_id": 14, "already_approved": false}
```

**201** the first time, **200** with `already_approved: true` and the
**same** `note_id` after that. A client retrying a request whose answer it
never received must not leave somebody with two copies of their minutes in
the Notepad.

The note has `source: "minutes"` so a reader can tell it came from a
recording rather than being typed, and its body is the Markdown export —
the same renderer the file download uses, so the two cannot drift.

Deleting the note does not undo the approval; `approved_at` stands and
`note_id` becomes null.

### `GET /api/v1/recordings/{id}/export/`

The record as a file.

```
?format=md     Markdown (the default)
?format=txt    plain text
?transcript=true   include the verbatim transcript (off by default)
```

`Content-Disposition: attachment` with a date-first, sanitised filename.
Anything other than `md` or `txt` is a **400** — decision D78: a PDF needs
a rendering dependency and waits until somebody wants it. An **empty**
`?format=` takes the default, because that is an absent value rather than
an unrecognised one.

The transcript is off by default because an export is the document
somebody forwards, and ninety minutes of verbatim speech attached to a
one-page summary is how other people's words end up in an email thread
nobody meant to send them to.

Headings are in the reader's language (`Accept-Language`); what was
written and said is never translated. A recording with no minutes still
exports — the meeting happened.

---

## Reading a spoken sentence

Phase 3, §2's Stage B. Three endpoints have read a sentence since Release 2
Phase F — as a transaction, a budget or a goal — and in each the **screen**
chose which, because the user chose by tapping *Add expense* or *Create
goal*. This one asks the sentence itself.

### `POST /api/v1/voice/interpret/`

```json
{"transcription": "Remind me to call John tomorrow at ten in the morning",
 "today": "2026-12-16",
 "currency": "TZS",
 "language": "en"}
```

`currency` is the **account's** currency and is optional. A currency named
in the sentence wins over it — somebody spending abroad says so — and
sending it is what stops every spoken amount being read as shillings. An
unsupported code is a 400 (`currency.unsupported`).

Answers with an `intent` and the reading for it. **Creates nothing**, like
the three endpoints it dispatches to.

| `intent` | What comes back |
|---|---|
| `transaction` | the same body as `/voice/transactions/extract/`, plus `intent` |
| `budget` | the same body as `/voice/budgets/extract/`, plus `intent` |
| `goal` | the same body as `/voice/goals/extract/`, plus `intent` |
| `note`, `reminder` | a `note` object, below |
| `question` | the transcription, **unanswered** |
| `null` | the transcription, and nothing read from it |

**The money shapes are the existing ones on purpose.** A client that already
handles those three endpoints handles this too, so the review screens are
reused rather than rewritten — which is the whole reason this dispatches
instead of being a fourth reader.

```json
{"intent": "reminder",
 "transcription": "Remind me to call John tomorrow at ten in the morning",
 "language": "en",
 "note": {"title": "Call John",
          "body": "Remind me to call John tomorrow at ten in the morning",
          "remind_on": "2026-12-17",
          "remind_at": "10:00"},
 "unclear": [],
 "uncertain": [],
 "is_reminder": true}
```

**The body is every word that was said**, and the title is a shortening of
it. Nothing is deleted to make a title, so a user who disagrees with the
shortening still has what they said.

**`unclear` is what to ask about**, not what went wrong: `meridiem` means an
hour was named without saying morning or evening, and `next_week` means a
weekday was named with no week and the next one was assumed. §5 asks for an
ambiguous date or time to be put to the user, and the reader deliberately
did not resolve it.

**A `question` is routed, not answered.** The assistant answers questions,
through `POST /assistant/chat/`, with its own permissions and its own daily
allowance — §11 asks that speech-recognition cost and AI interpretation cost
stay distinguishable, and two endpoints is how. Nothing is read out of a
question either: *"how much did I spend"* carries `spend`, and a reader
would find an amount in it.

**`intent: null` is the honest answer** to a sentence with no cue, rather
than the commonest intent. The app offers the choice in a tap, which is
cheaper than a form somebody has to cancel.

Throttled on the `voice` scope with the three readers, and it creates
nothing, so it spends no allowance of its own.

---

## Speech recognition

Phase 1 of the shared speech engine. A **reusable** capability rather than a
feature: a session, the events it produced, and the finalised text. Two
things will use it — global voice input and the meeting recorder — and in
this version one of them does. `docs/SPEECH_ENGINE.md` is the feature view
and `docs/SPEECH_PHASE_1_ASSESSMENT.md` is why it is its own app.

**This is not `/voice/`.** Those three endpoints read a sentence somebody
has already produced and suggest a transaction, a budget or a goal from it.
These produce the sentence. A client that confused them would be posting
audio to an extractor.

**Nothing here creates anything.** The engine returns text; the caller
reviews it and posts it to `/transactions/`, `/budgets/` or `/goals/`
itself, which validates everything again. That separation is the whole
safety property of voice input — a path that could write to the ledger is
one mis-hearing away from filing money nobody meant to file.

---

### `POST /api/v1/speech/sessions/`

```json
{"session_type": "voice_input", "language": "sw"}
```

`session_type` is `voice_input` or `meeting_recording` and defaults to the
first. The two are deliberately not mixed: they have different ceilings
(120 seconds against ninety minutes), different daily allowances, and ask
the engine for different things.

`language` is one of `en`, `sw`, `mixed`, `unknown`, defaulting to
`unknown` — which means *work it out*, and is the default so that the
common Kiswahili case is not the one needing configuration. Anything else
is a 400.

Answers **201** with the session object below and **no credential**. A
server with no engine configured answers **503** (`speech.unavailable`)
*before* writing a row: a session nobody can start is worse than none.
Past the daily allowance is a 400 (`speech.session.limit`).

### The session object

```json
{
  "id": 7, "session_type": "voice_input",
  "state": "created", "transcription_state": "pending",
  "provider": "soniox",
  "language_hint": "sw", "detected_language": null,
  "client_reference_id": "lp-9f2c…",
  "expires_at": null,
  "created_at": "2026-12-26T10:04:00",
  "started_at": null, "ended_at": null,
  "claimed_audio_ms": 0, "duration_ms": 0,
  "credential_count": 0, "interruption_count": 0,
  "event_count": 0, "final_event_count": 0,
  "failure_code": null, "is_open": true
}
```

`state` is one of **eight**: `created`, `connecting`, `active`,
`interrupted`, `reconnecting`, `completed`, `failed`, `cancelled`.
`transcription_state` answers a different question — `pending`, `partial`,
`settled`, `empty`, `failed` — because a session can be `active` with
nothing said into it and `completed` having produced one word.

`claimed_audio_ms` is what the client **said** it streamed; `duration_ms` is
what this server measured between two timestamps it wrote itself. When they
disagree the second is the fact, and the figure a bill is checked against is
the provider's own usage log keyed on `client_reference_id`.

**There is no key field, in any state.** There is no column for one.

---

### `POST /api/v1/speech/sessions/{id}/start/`

Mints a credential and answers with it **once**.

```json
{
  "session": { "...": "state is now connecting" },
  "stream": {
    "session_id": 7, "provider": "soniox",
    "sends_audio_offsite": true,
    "websocket_url": "wss://stt-rt.soniox.com/transcribe-websocket",
    "api_key": "snx_temp_…",
    "expires_at": "2026-12-26T10:14:00",
    "authorization": {
      "header": "Authorization: Bearer <api_key>",
      "protocols": ["soniox-api-key", "<api_key>"],
      "in_start_message": false
    },
    "config": {
      "model": "stt-rt-v6", "audio_format": "auto",
      "enable_speaker_diarization": false,
      "enable_language_identification": true,
      "enable_endpoint_detection": true,
      "language_hints": ["sw"]
    },
    "max_session_duration_seconds": 120
  }
}
```

The same rules as `recordings/{id}/live/` above, because it is the same
provider and the same discipline: the credential is temporary, single-use
and session-capped, the server's own key never leaves the server, and
`authorization` says how to send it because the start message's `api_key`
field is refused from **15 January 2027**.

`config` is built by the server. For a `voice_input` session diarization is
**off** and endpoint detection is **on** — one person dictating is not two
people, and finalising when speech stops is what settles a four-second
sentence. For `meeting_recording` it is the other way round.

`sends_audio_offsite` reaches the client because somebody is entitled to
know their voice leaves this deployment before they speak.

**Starting an `interrupted` session again is how you recover one** (§4's
*recover from interruption*). There is no resume endpoint: a provider
cannot reattach to a socket that has gone, so the honest operation is this
one — the session moves to `reconnecting`, `credential_count` goes up, and
every settled word is still there. A `failed`, `completed` or `cancelled`
session is a 400 (`speech.session.closed`).

A provider that refuses answers **503** and leaves the session `failed`
with `failure_code`, deliberately: a request that cost an allowance slot
and produced no credential is a thing the owner is entitled to see.

Audited as `live_transcription_started`.

---

### `GET /api/v1/speech/sessions/`

This account's sessions, newest first. `?session_type=voice_input` or
`meeting_recording` narrows; anything else is a 400.

**Bounded rather than paginated**, at the hundred most recent, and the bound
is honest rather than arbitrary: a finished session is kept seven days and
the daily allowance is fifty, so one account's table cannot hold much more
than four hundred rows however heavily it is used. `count` is the whole
figure, so a client can tell a truncated list from a complete one.

---

### `GET` / `PATCH /api/v1/speech/sessions/{id}/`

`PATCH` takes `state`, and only `active`, `interrupted`, `failed` or
`cancelled`:

```json
{"state": "interrupted"}
```

A client may **not** say `completed` — that is what `finish/` means, and a
client that could set it directly could mark a session finished with
nothing stored. An illegal move is a 400
(`speech.session.state.refused`).

`cancelled` is not `failed`: somebody thinking better of a dictation is the
ordinary case, and the expiry sweep writes `cancelled` for the same reason.

---

### `POST /api/v1/speech/sessions/{id}/events/`

A frame of the engine's own output, passed through untouched.

```json
{"tokens": [{"text": "Habari", "start_ms": 0, "end_ms": 500,
             "is_final": true, "speaker": "1"},
            {"text": " yak", "start_ms": 500, "end_ms": 800,
             "is_final": false}],
 "claimed_audio_ms": 800}
```

Answers **201** with the session and a reconciliation summary — counts, and
why anything was dropped. **Never the words**: the client already has them.

```json
{"session": {"...": "..."},
 "reconciled": {"stored": 2, "settled": 1, "provisional": 1, "retired": 0,
                "dropped": {"already_final": 0, "before_watermark": 0,
                            "duplicate": 0, "empty": 0},
                "event_count": 2, "final_event_count": 1}}
```

Three properties, and a client can rely on all three:

- **A settled event is never rewritten.** Sending the same frame twice
  stores one copy (`dropped.already_final`), and a frame that contradicts
  settled words loses to them (`dropped.before_watermark`).
- **Provisional events are the tail and are replaced whole.** A guess that
  settles takes the same sequence number its guess had.
- **Sequence numbers are the server's**, contiguous from zero, and are what
  a consumer reconciles against. A client does not send them.

A server with no field keys answers **503**
(`speech.transcript.unstorable`) rather than storing what was said in the
clear.

A frame that lost a race for a sequence number to another frame answers
**409** (`speech.events.raced`) — **not** a 400, because the request was not
wrong and the right response is to send it again: the next reconciliation
reads the row the other frame wrote and either drops the duplicate or
continues past it.

---

### `GET /api/v1/speech/sessions/{id}/events/`

```json
{"session_id": 7, "transcription_state": "partial", "count": 2,
 "results": [{"sequence": 0, "start_ms": 0, "end_ms": 500,
              "text": "Habari", "speaker": "1", "is_final": true,
              "language": "sw", "confidence": 0.97}],
 "text": "Habari"}
```

`text` is the **settled** text only. `?finals_only=true` narrows `results`
to match it; by default the provisional tail is included, so a client
reconnecting mid-sentence can be told what the server has.

---

### `POST /api/v1/speech/sessions/{id}/finish/`

Ends the session and answers with the finalised text. Takes an optional
last frame, because a client's final frame and the end of the session are
one event — two requests would let them be sent apart, which is how a
session ends up `completed` with its last sentence missing.

```json
{"session": {"...": "state is now completed"},
 "text": "Nimelipia umeme elfu ishirini",
 "nothing_spoken": false}
```

A session that heard nothing still **completes**: a microphone in a bag
streams perfectly and says nothing, which is a real outcome rather than a
failure. `nothing_spoken` says so rather than leaving a client to infer it
from an empty string.

---

### `GET /api/v1/speech/usage/`

What a screen asks *before* opening a microphone.

```json
{"available": true, "provider": "soniox",
 "sends_audio_offsite": true, "detects_language": true,
 "languages": ["en", "sw", "mixed", "unknown"],
 "sessions": {
   "voice_input": {"started_today": 2, "daily_limit": 50,
                   "remaining": 48, "ceiling_seconds": 120},
   "meeting_recording": {"started_today": 0, "daily_limit": 10,
                         "remaining": 10, "ceiling_seconds": 5400}
 }}
```

**200 even when nothing is configured** (`available: false`). A 503 here
would make a screen that only wanted to know whether to offer the button
look broken.

---

### Post-recording transcription

Already exists and is not duplicated: `POST /api/v1/recordings/{id}/transcribe/`,
above, which queues `jobs.Kind.TRANSCRIPTION` and uses the same provider.

---

## What this version does not have

No CSV upload, no incremental sync endpoint, and no exchange rates.
Amounts are never converted between currencies — see rule 3 above.

**No account registration.** One address signs in, the configured owner's
(decision D50). Everything underneath is multi-user and tested as such; what
is absent is a policy for who may create an account, which is a product
question rather than a technical one.

~~No export and no account deletion.~~ Both arrived in Phase 2 Stage 13, which
is also when there was finally something to export and every table a purge
has to know about. See `DELETE /account/` and `POST /account/export/` above.

**No storage usage and no entitlements** on the account payload, for the same
reason: nothing to compute them from until documents exist. Both arrive
additively.

**No structured extraction.** OCR produces the text; reading a document
number or an expiry date *out of* that text is a separate feature that does
not exist. When it does, it will suggest and never write — for the same
reason voice extraction only ever suggests.

**No PDF export.** Markdown and plain text only — decision D78.

**No way to add a minutes item by hand.** Deliberate: every item cites the
segment it came from, and one that did not would be the only row a reader
could not check.

**No transcript search.** `?search=` on recordings matches titles only.
Searching a transcript means deciding how a hit is shown, which means
quoting somebody else's words in a list — see `MEETINGS.md` section 8.

**No shareable note.** A document can be shown to somebody with no account;
a note cannot, and nothing prepares for it. Sharing somebody's private
writing is a different product decision from sharing a licence they were
asked to show.

**No note reminders being delivered.** `remind_at` is stored and its state
is served; the notice that goes out is Stage 8's, through the existing
notification pipeline.

These are deliberate. A contract that described endpoints the server does not
serve would be worse than one that is short.

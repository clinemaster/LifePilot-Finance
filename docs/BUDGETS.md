# Budgets: the plan, and how it is going

A budget is a limit someone set. What they spent against it is a property
of their transactions. Everything below follows from keeping those two
things apart.

`API_REFERENCE.md` has the wire format. This is the model and the rules.

---

## 1. Nothing stores a `spent` figure

Not in the table, not in a cache, nowhere. Spending is measured on every
read, by the same engine the reports use.

The alternative — a `spent` column kept up to date as transactions change
— needs a hook on every create, edit, recategorisation, date change and
delete, and is wrong between any two of them. This way, recording an
expense requires no budget bookkeeping at all: the next read tells the
truth because it asks the question again.

It also means a budget card and a report of the same month cannot
disagree. They are the same query.

---

## 2. The model

One table, `budget_plans`, added additively as schema v3. The old
`budgets` table is left untouched and unread — a migration that deletes
the only copy of something is one nobody can undo.

| Column | Meaning |
|---|---|
| `id` | |
| `kind` | `overall` or `category` |
| `category` | null for an overall budget |
| `amount_minor` | the limit, in the currency's minor units, always > 0 |
| `currency` | ISO 4217 |
| `period` | `monthly` — the only period there is |
| `month` | `"2026-11"`, or **null** for a standing budget |
| `note` | optional, from the user |
| `is_active` | kept for deactivation without deletion |
| `created_at`, `updated_at` | ISO-8601 UTC |

There is a `user_id` column, and every query here is scoped to it.

That was not true until Phase 1B: the table had no owner, because the product
had one account and `api/authentication.py` was the whole of authorisation.
It is now a required argument rather than a filter — `db` and `services` will
not run a read or a write without being told whose it is — so a caller that
forgets raises rather than returning somebody else's records. The rule is
Rule 5 in `CLAUDE.md`; `tests/test_isolation.py` holds it per endpoint.

A server still admits one account (`LIFEPILOT_OWNER_EMAIL`), which is a
configuration rather than a property of this table. `docs/API_REFERENCE.md`
§Authentication is the contract.

### Standing budgets, and why `month` is nullable

The app sets a budget for a named month: "November, food, 250,000". The
CLI has always set a standing one: "food, 250,000", applying to whatever
month you ask about. Both are real, so both are storable, and resolving a
month takes the specific plan where there is one and the standing plan
otherwise.

The practical effect: a CLI user's budgets appear in the app, an app
user's November budget does not silently become December's, and
`db.set_budget` / `list_budgets` / `delete_budget` keep working exactly as
they did.

### Indexes

```sql
CREATE UNIQUE INDEX idx_budget_plan_unique
    ON budget_plans (kind, COALESCE(category, ''), COALESCE(month, ''), currency)
    WHERE is_active = 1;
CREATE INDEX idx_budget_plan_month ON budget_plans(month);
```

A partial unique index, so a deactivated plan does not block a new one,
with `COALESCE` so that the nulls — an overall budget has no category, a
standing one has no month — take part in the uniqueness instead of
defeating it. Both forms mean the same thing in PostgreSQL.

---

## 3. What counts as spending

| Rule | Why |
|---|---|
| Expenses only | Income is not spending. A salary does not fill a budget back up. |
| Inside the month | A budget is a plan for a period. |
| Matching category, for a category budget | |
| Matching currency | Shillings and dollars cannot be added. |
| Transfers excluded | Money moved between your own accounts is not spending — the engine's long-standing rule, shared with the reports. |
| Savings contributions excluded | They are not transactions. Moving money to a goal is not spending it (and if someone records it as an expense, that record counts, because they said so). |

An overall budget counts every eligible expense in the month. A category
budget counts the ones in its category.

Nothing is counted twice: spending comes from one `GROUP BY category`
query and one month total, and a transaction belongs to exactly one
category.

---

## 4. The derived figures

| Figure | Definition |
|---|---|
| `spent_minor` | eligible expenses, as a positive magnitude |
| `remaining_minor` | amount − spent. **Negative once the limit is passed** |
| `overspend_minor` | how far past, as a positive magnitude. Zero within |
| `utilization` | spent ÷ amount, as a ratio. **Not capped** |
| `utilization_percent` | the same, rounded to a whole percent |
| `transaction_count` | how many transactions make up `spent` |

A budget of 100,000 with 150,000 against it reports `1.5` and `150`.
Capping it at 100% would hide the overspend this feature exists to
surface.

`remaining_minor` is sent signed rather than as a magnitude plus a flag,
because the sign is the information and a client that recomputes it is a
client that can get it wrong.

---

## 5. Status

| Status | Utilization |
|---|---|
| `on_track` | below 75% |
| `approaching` | 75% up to 90% |
| `near_limit` | 90% up to and including 100% |
| `over` | above 100% |

Boundaries belong to the higher band, and **exactly 100% is near the
limit, not over**: spending the last shilling of a budget is not
overspending.

Four levels rather than two, because "fine" and "over" leaves nothing to
say at 85% — which is exactly when someone can still act on it.

The thresholds live in `lifepilot/budgets.py` and nowhere else. The app
renders the status it is given; it does not re-derive one. A rule
implemented twice is a rule that will become two rules, and the shape
that bug takes is an amber bar beside a label reading "On track".

The app's own `BudgetThresholds` carries the same numbers for the mock
build, and a test reads the Dart source to check the two agree.

---

## 6. Currency

A board is about one currency. Which one:

1. the one asked for, if any;
2. otherwise the currency most of that month's **budgets** are in;
3. otherwise the currency most of that month's transactions are in;
4. otherwise the account default.

The budgets decide before the transactions do. Someone whose budgets are
in shillings and who happened to record one dollar expense is still
budgeting in shillings, and resolving by transaction volume would hand
them an empty board.

Nothing is ever converted. There are no exchange rates in LifePilot.

---

## 7. Validation

| Rule | Message shape |
|---|---|
| Amount required, whole, greater than zero | `amount_minor` |
| Currency supported | `currency` |
| A category budget names a real **expense** category | `category` |
| An overall budget names none | `category` |
| Month is `YYYY-MM` or absent | `month` |
| Type is `overall` or `category` | `budget_type` |
| No second budget for the same kind, category, month and currency | `category` (or `budget_type` for an overall one) |

Duplicates are refused **by name**: *"There is already a Food budget for
2026-11. Edit that one instead."* A form can put that next to the
category picker. `UNIQUE constraint failed: budget_plans...` cannot go
anywhere a user should see.

Editing is validated as a whole, because the fields interact: turning a
category budget into an overall one has to drop the category, and moving
one onto a month that already has its own budget for that category is the
duplicate case again.

---

## 8. Endpoints

| Method | Path | Returns |
|---|---|---|
| GET | `/api/v1/budgets/` | the month's budgets, measured, filterable |
| POST | `/api/v1/budgets/` | the created budget, **201** |
| GET | `/api/v1/budgets/{id}/` | one budget with its spending |
| PATCH | `/api/v1/budgets/{id}/` | the updated budget |
| DELETE | `/api/v1/budgets/{id}/` | **204** |
| GET | `/api/v1/budgets/summary/` | the board plus counts by status |
| GET | `/api/v1/budgets/months/` | months that have a budget written for them |

Query parameters on the list and the summary: `month=2026-11` (or `year=`
and `month=` separately), `currency`, `budget_type`, `category`,
`status`, and `today` — the device's date, for deciding which month is
still running.

History is the same endpoints with an earlier `month`. Nothing expires;
a budget from last March answers exactly as it did in March.

---

## 9. Examples

Create a category budget:

```http
POST /api/v1/budgets/
{"budget_type": "category", "category": "food",
 "amount_minor": 250000, "currency": "TZS", "month": "2026-11"}
```

```json
{
  "id": 2, "budget_type": "category", "category": "food",
  "category_label": "Food", "name": "Food",
  "amount_minor": 250000, "spent_minor": 0, "remaining_minor": 250000,
  "overspend_minor": 0, "utilization": 0.0, "utilization_percent": 0,
  "status": "on_track", "currency": "TZS", "currency_digits": 0,
  "period_type": "monthly", "month": "2026-11",
  "period_start": "2026-11-01", "period_end": "2026-11-30",
  "is_recurring": false, "transaction_count": 0, "note": "",
  "created_at": "2026-11-01T08:00:00+00:00",
  "updated_at": "2026-11-01T08:00:00+00:00"
}
```

The month's board:

```http
GET /api/v1/budgets/summary/?month=2026-11&today=2026-11-29
```

```json
{
  "period": {"month": "2026-11", "from": "2026-11-01", "to": "2026-11-30"},
  "currency": "TZS", "currency_digits": 0,
  "overall": { "...one budget, as above..." },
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

`total_remaining_minor` and `utilization` are measured against the
overall limit where there is one and against the category budgets
otherwise — those are the two things "how much of my budget is left" can
mean, and which one applies is decided on the server rather than by each
client.

`unbudgeted_spending_minor` is spending in categories with no budget.
Without it, a list of category budgets that adds up to less than the
month's spending looks broken — and unbudgeted spending is the thing
people most often did not realise was happening.

A refusal:

```json
{"category": ["There is already a Food budget for 2026-11. Edit that one instead."]}
```

---

## 10. Amounts are integers

`amount_minor`, not `"250000.00"`. The reasoning is in
`API_REFERENCE.md`: a JSON number is a double in most parsers, and a
decimal string makes every client parse money by hand. Integer minor
units cross every boundary in this system, and nothing anywhere does
floating-point arithmetic on money.

`utilization` is a float, because a ratio is not money.

---

## 11. Ordering

Category budgets come back with the most pressing first — highest
utilization, then largest limit. A list ordered by category name would
bury the budget that is at 140%.

The app renders that order as given. Re-sorting on the client would be a
second opinion about what "pressing" means.

---

## 12. Performance

Two queries measure a whole board, however many budgets it holds: one
`GROUP BY category` for the month's spending and one for the month total.
Measuring each budget with its own query would be one round trip per
card.

`idx_tx_date` serves the period filter, `idx_tx_category` the grouping,
`idx_tx_currency` the currency filter, and `idx_budget_plan_month` the
plan lookup. No caching: there is nothing to invalidate, because nothing
is stored.

---

## 13. Known limitations

- **Monthly only.** `period` exists in the table and takes one value. The
  approved UI offers months, so weekly and annual budgets are not built.
- **The detail endpoint returns a measured budget, not the transactions
  behind it.** The count is there; the list is a drill-down the UI does
  not currently have, and shipping an unconsumed payload is how an API
  grows fields nobody maintains.
- **A standing budget edited in the app changes every month**, which is
  what a standing budget is, but the app does not currently say so on the
  form.
- **CLI budgets are stamped with the legacy currency** (`USD` by default,
  `LIFEPILOT_LEGACY_CURRENCY` to change it), because the CLI's amounts
  are two-decimal cents. An account mixing CLI and app budgets will see
  one currency's budgets at a time.
- **No notifications.** Thresholds are computed and returned; nothing is
  sent anywhere. That is the notifications phase.

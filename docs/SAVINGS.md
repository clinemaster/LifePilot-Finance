# Savings goals: the target, and the history behind the balance

A goal is something someone is saving toward. What they have put aside
is the sum of its movements. Everything below follows from keeping those
two things apart — and from one rule that matters more than all of them:
**setting money aside is not spending it.**

`API_REFERENCE.md` has the wire format. This is the model and the rules.

---

## 1. Nothing stores a balance

Not on the goal, not in a cache, nowhere. The balance is measured on
every read, from the `goal_movements` rows.

The alternative — a `saved` column kept up to date — needs a hook on
every contribution, every withdrawal and every correction, and is wrong
between any two of them. It is also wrong after a half-failed write,
which is the case nobody tests. This way, the figure on a card and the
history on the screen it opens cannot disagree: they are the same rows.

This is the same decision budgets make, for the same reason. See
`BUDGETS.md`.

---

## 2. Savings are not transactions

The rule this feature lives or dies by.

| | |
|---|---|
| A contribution | is **not** an expense |
| A withdrawal | is **not** income |
| A goal balance | is **not** a cash or bank balance |

Money set aside was already the user's. Moving it toward a goal does not
spend it, and moving it back does not earn it. So a movement is written
to `goal_movements` and nowhere else: it never becomes a transaction,
never reaches the reports, never moves the month's net, and never fills
a budget bar.

Counting contributions as expenses would overstate spending for every
user who saves — which is every user the feature is for.

Nothing is deduplicated either. If someone separately records an expense
for the same money, that transaction is real, because they said so. The
goal movement is still not one.

And nothing here knows where the money physically is. "Saved" means what
the user says they have put aside toward this. No field in the API is
named `balance`, `cash` or `account_balance`, and a test checks that
none appears.

---

## 3. The model

Two tables, added additively as schema v4.

### `savings_goals` — the plan

| Column | Meaning |
|---|---|
| `id` | |
| `name` | required, up to 40 characters, unique case-insensitively |
| `target_minor` | what they are saving toward, in minor units, always > 0 |
| `currency` | ISO 4217 |
| `icon` | one of eight keys the app resolves to a picture |
| `description` | optional, up to 120 characters |
| `target_date` | `"2027-03-31"`, or **null** |
| `created_at`, `updated_at` | ISO-8601 UTC |

### `goal_movements` — the history

| Column | Meaning |
|---|---|
| `id` | |
| `goal_id` | `REFERENCES savings_goals(id) ON DELETE CASCADE` |
| `kind` | `contribution` or `withdrawal` |
| `amount_minor` | always **positive**; `kind` carries the direction |
| `currency` | always the goal's |
| `date` | the day the user says it happened |
| `note` | optional |
| `created_at` | when the server recorded it — breaks ties within a day |

Two tables rather than one because a goal and its movements have
different lifetimes: the goal is edited, the movements are not.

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

A movement carries no owner of its own. It is reached through the goal it
belongs to, so a query for movements joins `savings_goals` — one place to get
ownership wrong instead of two.

### Why a goal with no date is a goal

"When I can" is how most emergency funds are actually saved. A required
date would make people invent one.

---

## 4. The ledger is immutable

There is no endpoint to edit or delete a movement. A contribution that
happened, happened; a history that can be quietly rewritten is not a
record of anything.

A mistake is corrected by a movement the other way, which leaves both
facts visible — which is what a correction should look like.

Deleting the **goal** does remove its movements, by cascade. That is the
one destructive act, the app asks before it, and the confirmation says
how many records will go.

---

## 5. The derived figures

| Figure | Definition |
|---|---|
| `contributed_minor` | everything ever put in |
| `withdrawn_minor` | everything ever taken back out |
| `saved_minor` | contributed − withdrawn, **floored at zero** |
| `remaining_minor` | target − saved, **floored at zero** |
| `progress` | saved ÷ target, as a ratio. **Not capped** |
| `progress_percent` | the same, rounded to a whole percent |
| `movement_count` | how many records make up the balance |
| `last_movement_on` | the most recent movement's date |
| `completed_on` | the day the balance last reached the target |

Two different floors, deliberately:

- **`remaining` is floored** because "you need −120,000 more" is not a
  sentence anyone should read.
- **`progress` is not**, because someone who saved past their own target
  has done better than planned, and 1.3 is the honest figure. The bar in
  the app stops at full; the number beside it does not.

`completed_on` is derived by walking the movements in date order and
taking the last crossing, not stored. A stored date would have to be
maintained on every movement and unset on every withdrawal that dropped
the goal back under — two more chances to be wrong about something the
history already knows.

---

## 6. Status, and why there are only two

`active` and `completed`. Both derived from the balance, never stored.

A goal is complete when `saved >= target` and the target is above zero.

Deriving it means a withdrawal that drops a finished goal below its
target returns it to active **by itself**, with no state transition to
get wrong — and a goal can complete, be drawn down, and complete again,
each time honestly. A goal is never locked when it completes.

`paused` and `archived` are not implemented. The approved UI offers
neither, and a status nobody can set is a column that only ever
confuses.

---

## 7. Contributing and withdrawing

| Rule | Where |
|---|---|
| Amount > 0 | form and server |
| Amount is whole minor units | server |
| Currency matches the goal's | server — a movement is never given another |
| Date is today or earlier | form and server |
| A withdrawal cannot exceed the balance | form and server |

The amount is a positive magnitude in both directions. A savings goal
has no ledger sign: putting 50,000 aside and taking 50,000 back are the
same quantity moving opposite ways, and the screen reads the kind to
decide the arrow and the colour.

### Concurrency

`db.add_goal_movement` opens an **IMMEDIATE** transaction, so the write
lock is taken *before* the balance is read, then checks and inserts
inside it. Two withdrawals arriving at once therefore cannot both see
the same balance and both pass: the second waits, reads again, and is
refused if the first emptied the goal.

In PostgreSQL the equivalent is `SELECT ... FOR UPDATE` on the goal row.
The shape of the function does not change.

The server-side check is a backstop, not the only guard — the form
already refuses it with the same sentence. But a client that forgot must
not be able to produce a negative balance on this side of the line.

### An opening amount

A goal can be created with what is already set aside. It is recorded as
a contribution noted "Already saved", not stored on the goal, so a goal
that starts at 200,000 has exactly the same shape as one that got there
by saving: one history, one way to read it.

It is capped at the target, because a goal created already finished is a
completion the app never saw happen.

---

## 8. Currency

A board is about one currency:

1. the one asked for, if any;
2. otherwise the currency most goals are held in;
3. otherwise the account default.

Goals in other currencies are **named but never added in** —
`other_currencies` says how many there are. Nothing is converted. There
are no exchange rates in LifePilot, and a total that mixed shillings
with dollars would be a number about nothing.

A movement always takes its goal's currency. Accepting another would
mean converting.

---

## 9. Validation

| Rule | Field |
|---|---|
| Name required, ≤ 40 characters | `name` |
| No second goal with the same name, ignoring case | `name` |
| Target required, whole, > 0, ≤ 10,000,000,000 | `target_minor` |
| Currency supported | `currency` |
| Icon from the eight on offer | `icon` |
| Description ≤ 120 characters | `description` |
| A newly chosen target date is today or later | `target_date` |
| A movement amount is whole and > 0 | `amount_minor` |
| A movement date is today or earlier | `date` |
| A withdrawal fits the balance | `amount_minor` |

Duplicates are refused **by name**: *"You already have a goal called
"Emergency fund". Open that one, or pick another name."*

A target date that has already passed is **kept** on an unrelated edit.
It was true when it was set, and erasing it would lose what the user
planned. Only a newly chosen date has to be in the future.

These are the same limits the app's `SavingsValidator` applies, so the
form and the server refuse the same things and a user never meets a rule
the screen did not warn them about.

---

## 10. Endpoints

| Method | Path | Returns |
|---|---|---|
| GET | `/api/v1/savings-goals/` | every goal, measured, filterable |
| POST | `/api/v1/savings-goals/` | the created goal, **201** |
| GET | `/api/v1/savings-goals/{id}/` | one goal with its progress |
| PATCH | `/api/v1/savings-goals/{id}/` | the updated goal |
| DELETE | `/api/v1/savings-goals/{id}/` | **204**, movements included |
| POST | `/api/v1/savings-goals/{id}/contributions/` | the movement **and** the goal, **201** |
| POST | `/api/v1/savings-goals/{id}/withdrawals/` | the same, **201** |
| GET | `/api/v1/savings-goals/{id}/movements/` | the history, newest first, paged |
| GET | `/api/v1/savings-goals/summary/` | the board plus counts |

Two endpoints for movements rather than one with a direction in the
body: "add money" and "take money out" are different actions to the
person doing them, and a mistyped field should not be able to turn one
into the other.

Both return the goal alongside the movement, so a client gets the new
balance from the same response rather than asking again and risking a
figure from between the two calls.

---

## 11. Ordering

Active goals come back **closest to done first**, then by largest
target. The goal someone is one contribution away from finishing is the
one worth seeing, and the one most likely to get the next contribution;
sorting by amount would bury it under whichever happens to be biggest.

Completed goals come back most recently finished first.

The app renders both orders as given. Re-sorting on the client would be
a second opinion about which goal matters most.

---

## 12. Totals cover the active goals only

`total_saved_minor` and `total_target_minor` leave the finished goals
out. Rolling them in makes the headline climb every time a goal
completes, which reads as progress on what is left when it is the
opposite.

Completed goals are still returned, and still listed. They are the
evidence that saving works, which is most of what makes someone start
the next one.

---

## 13. Performance

A board is **two queries**: the goals, and their movements. The
aggregates — contributed, withdrawn, the count, the last date, the
completion date — all come from the same rows, so computing them
separately would be four chances for them to disagree.

`idx_goal_movement_goal` serves the per-goal history,
`idx_goal_movement_date` the ordering, `idx_savings_goal_currency` the
currency filter. No caching: there is nothing to invalidate, because
nothing is stored.

---

## 14. Known limitations

- **A board reads every movement for the goals in its currency.** For
  one person's savings history that is a small number of rows, and it
  buys one code path shared by the board and the detail view. If it ever
  stops being small, the aggregate belongs in SQL — a `GROUP BY` would
  cover everything except `completed_on`.
- **No scheduled or automatic contributions.** Every movement is one the
  user recorded.
- **No notifications.** A goal reaching its target is reported on read;
  nothing is sent anywhere. That is the notifications phase.
- **No link between a goal movement and a transaction.** By design (§2),
  but it means someone who wants both has to record both. A future
  phase could offer to create the matching transaction, explicitly, with
  the user choosing.
- **Goals in a second currency are listed only as a count.** The board
  can be asked for that currency instead; it cannot show both at once,
  because showing both means a total, and a total means a rate.

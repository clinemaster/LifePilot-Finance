# Proposed: recurring money, spoken plans, and a bigger set of categories

**Status: proposal. Nothing in this document has been implemented.**

Requested 2026-12-13: enhanced budgeting and financial goals with audio
entry, expanded income and expense categories, and automated recurring
income and expenses. The directive's §7 asks for an impact assessment and
a plan before any code, so this is that, and the code is not started.

Read `docs/DECISIONS_FOR_THE_OWNER.md` beside it. **Q4 is still
unanswered**, and it reaches into §7 of this request in a way that changes
one of the answers below.

---

## 0. What I read before writing this

The directive says to inspect the existing architecture rather than
assume it. The figures in this document are counted, not estimated, and
where I am estimating I say so.

| Subsystem | Where it is | What I found |
|---|---|---|
| Categories | `src/lifepilot/categories.py` (105 lines) | a frozen tuple: **9 expense, 6 income** |
| Category labels, app | `mobile/lib/l10n/app_{en,sw}.arb` | **16 keys in each** language |
| Category icons | `tokens/app_icons.dart` | a `byCategory` map with `?? other` |
| Keyword matching | `src/lifepilot/categorize.py` | **114** seeded rules, order-sensitive |
| Transactions | `db.py` SCHEMA, v1 | content `fingerprint TEXT NOT NULL UNIQUE` |
| Reads over transactions | engine | **19** `FROM transactions` statements (10 reports, 8 db, 1 categorize) |
| Budgets | `budget_plans`, v3 | kind/category/period/month, partial unique index |
| Goals | `savings_goals` + `goal_movements`, v4 | target, currency, `target_date` |
| Voice | `src/lifepilot/voice.py` (983 lines) | rule reader, two languages, transactions only |
| Speech capture | `features/voice/`, `speech_to_text` plugin | **on-device**; audio never leaves the phone |
| Extraction seam | `backend/api/extraction.py` | `LIFEPILOT_EXTRACTION_PROVIDER`, output re-validated |
| Notifications | `notifications` table + `notifications.py` | `UNIQUE(key)` + `INSERT OR IGNORE`, 13 templates |
| Jobs | `backend/jobs/` | 5 kinds, heartbeats, per-kind stale windows |
| Audit | `backend/audit/` | **34 events, not one of them financial** |
| Scheduling | — | **nothing. No beat, no cron, no timer.** |
| Date windows | `src/lifepilot/periods.py` | day/week/month/year/custom — **no quarterly** |

Two of those rows are the whole story of this proposal, and both are
surprises in opposite directions. One piece of machinery I expected to
have to build already exists and is better than I would have made it.
One piece I assumed existed does not exist at all.

---

## 1. Impact assessment

### Verdict in one paragraph

Three of the five requirements extend what is here cleanly and need no
new concepts. **§2 (categories) cannot be delivered exactly as worded** —
the list given is not a superset of the list in use, and
"configurable without application code changes" contradicts a
code-defined list that carries two translations and an icon per entry.
**§3/§4 (recurrence) rest on a scheduler that does not exist**, and
cannot be made to exist until Q4 is answered. Both are solvable, neither
is solvable silently, and §5 contains a contradiction that has to be
settled by you before the first migration is written, because the
decision is baked into a column's meaning.

### §1 — Audio and text entry for budgets and goals

**Extends cleanly.** More of this is built than the request assumes.

Already here, and reusable without modification:

- **On-device speech to text.** `DeviceSpeechService` wraps the
  `speech_to_text` plugin and asks the phone what it can actually hear,
  per language — `SpeechAvailability` exists because "Kiswahili is
  present on some Android builds and absent on others". The audio never
  reaches the server; the app posts **text**. That is already the
  strongest possible answer to §7's "secure processing of audio
  recordings": there is no recording to secure.
- **A nine-stage session.** `VoiceSession` / `VoiceStage` already models
  idle → preparing → recording → processing → transcribed → review →
  saving, plus `blocked` and `error` as separate states "because the
  user's way out is different". A budget flow needs the same nine states
  and not one more.
- **Review before save, enforced.** `voice.py`'s own docstring: *"Nothing
  here saves anything."* The extraction carries an `uncertain` set and
  `questions_for` produces the questions to put to the user. §1's
  prohibition on creating records without confirmation is already the
  module's governing rule rather than something to add.
- **The route is already namespaced.** `voice/transactions/extract/` —
  whoever wrote that left room for `voice/budgets/extract/`.
- **The affordance exists.** `transaction_form_screen.dart:307` already
  offers "speak instead" from a typed form. Budget and goal forms need
  the same button pointing at their own route.

What is genuinely missing: the reader understands a *transaction* — side,
amount, currency, category, date. A budget sentence adds a **period**
("my monthly food budget"), and a goal sentence adds a **deadline
expressed as a duration** ("within 12 months", *kwa miezi 12*) and a
**name** ("for buying a car").

**The name is the weak part, and I will not pretend otherwise.** Amounts
and periods are what a rule reader is good at — `voice.py` already turns
*elfu arobaini na tano* into 45,000 and handles both word orders. Pulling
a noun phrase out of free speech is not rule-reader work. I propose it
prefills a best effort, marks `name` as uncertain, and the user edits it;
the alternative is leaving it blank, which is also honest. That is **Q10**.

Cost: no schema change, no new table, no new seam. Two engine functions
in the module that already has the number words, two endpoints, two
screens that reuse `VoiceSession` wholesale. **Estimate: 2 stages.**

### §2 — Expanded categories

**This is the requirement with a real conflict in it**, and it has two
parts that need separating.

The list as given is **20 expense + 13 income = 33**, against **9 + 6 =
15** in use. The arithmetic suggests "add 18". The arithmetic is wrong,
for two reasons.

**(a) The new list is not a superset of the old one.** A category id is
stored data — `transactions.category` and `budget_plans.category` both
hold it — so adding an id is additive and *renaming or splitting one is a
data migration*. Checked against the two lists:

| Existing id | In the new list? | Consequence |
|---|---|---|
| food, transport, housing, health, education, entertainment, other | yes, under longer labels | **free** — a label is a translation, not data |
| salary, business, freelance, investment, gift | yes, under longer labels | **free** |
| `shopping` | **no** | nearest is "Clothing and personal care", which is narrower |
| `bills` | **no** — splits three ways | electricity/water, internet/communication, subscriptions |

Relabelling costs nothing: labels live in two ARB files and a Python
tuple, and no row stores one. **Splitting `bills` costs information** —
nothing in a historical row says whether a "bills" expense was the
electricity token or the internet, and no automatic migration can know.
A split would also orphan any budget plan whose `category = 'bills'`,
and `label_for` would quietly title-case the dead id rather than fail,
so the damage would be invisible. That is **R95** and **Q8**.

**(b) "Configurable without application code changes for every new
category" contradicts a code-defined list** — and `categories.py` has
already thought about this. Its docstring states the design and the
deferral, including the cost:

> User-defined categories are a real feature and deliberately not this
> one. They bring a table, a uniqueness rule, a merge story for when
> someone deletes a category that transactions point at, and a sync
> problem […] When the need is demonstrated rather than assumed, the
> additive path is a `categories` table that this list seeds.

The need is now demonstrated, so that path opens. But a category needs
four things, and a configuration file can supply only one of them to the
app: an **id** (code, both sides), a **label in two languages** (ARB +
Python catalogue), and an **icon**. A system category added by
configuration alone would appear in the app as an untranslated string
with a fallback icon.

So I propose a **hybrid**, which is **Q7**:

- **System categories stay in code** and are extended additively — ids
  preserved, labels free to change. Both sides agree, both languages are
  real, icons exist, and `tests/test_api_categories.py` keeps the Python
  and Dart lists equal, which it already does.
- **Custom categories go in a new engine table**, with a user-supplied
  label that is deliberately **not translated** — a user's own word has
  no translation, and inventing one would be the kind of fiction this
  project avoids. The icon falls back through the `?? other` arm that is
  already there.

Measured cost of the additive half: roughly **19 new system ids**, each
needing a Python tuple entry, a Dart entry and two ARB keys — about
**80 coordinated edits**, which the existing gates will police rather
than trust. Plus keyword rules: the 114 seeded patterns map onto the
*old* taxonomy, so every new category starts with no keywords and a CSV
import lands in `uncategorized` for it (**R99**).

The custom half is the expensive one, and the expense is the merge story,
not the table. **Estimate: 2–3 stages.**

### §3 and §4 — Recurring income and expenses

**Extends, and one piece of this is already solved more carefully than I
would have solved it.**

§3 and §4 contain two requirements that fight each other, and most
implementations pick one and lose the other:

> Avoid duplicate transactions for the same scheduled occurrence.
>
> Allow users to review and correct automatically generated transactions.

Under a content hash these are incompatible: identify an occurrence by
its content, let the user edit the content, and the next generation run
no longer recognises the occurrence it already created — so it creates it
again. This project already has the answer, in two places that were
written for other reasons:

```python
# services.create_transaction
idempotency_key: str | None = None,
#   "makes a retried request return the record the first attempt created
#    instead of creating a second one. Without it, two identical entries
#    are two entries — a second identical coffee on the same day is a
#    real coffee, not a duplicate."

# db.update_transaction
#   "The fingerprint is deliberately not recomputed. It identifies where
#    a row came from — an imported CSV line, or one client write — and
#    that does not change because someone corrected a typo."
```

An occurrence stored with `idempotency_key = recurring:{schedule}:{date}`
is therefore idempotent **and survives the user editing the generated
row**, because the key records *where the row came from* and the edit
changes only what it says. Both halves of the requirement, with no new
mechanism. The invariant that makes it work is already documented and
already tested.

Two more pieces are reusable as patterns rather than as code:

- **Notification idempotency.** A notice's key names the situation
  exactly — `budget:food:2026-11:approaching` — with `UNIQUE(key)` and
  `INSERT OR IGNORE`, so the same read on the next sync is a no-op. §3's
  "notify users when recurring income is generated" is a new template,
  not new machinery.
- **`lifepilot_api/sweeps.py`** is the precedent for a thing that runs
  from a management command and from a background job, is idempotent
  three different ways, and **decides nothing**.

What is missing: the schedule table, a recurrence stepper, and the status
distinction. On the stepper — `periods.py` resolves *report windows* and
does not step occurrences, and its `KINDS` has no `quarterly`. I would
**not** extend `periods.py`: "which month did they mean" and "when is
this due next" are different questions, and folding them together is how
a module stops being readable. A new framework-free `recurrence.py`,
tested as a table the way `wallet/expiry.py` is.

**Estimate: 3–4 stages**, the largest piece of this request. The hard
part is not the recurrence. It is §5.

### §5 — Integration with budgets, goals and reports

**This is the decision I need from you before anything else, because it
is irreversible in a migration.**

§4 says, correctly and importantly:

> Automatically generated recurring expenses and income are initially
> system-recorded entries, **not proof that money has actually been
> received or paid**.

§5 says:

> Automatically generated income should contribute to the relevant income
> summaries and reports. […] Recurring expenses should be reflected in
> budget consumption.

Both at once means **every figure in the product changes meaning**. A
scheduled rent of TZS 400,000 that was never actually paid would appear
in `reports.summary`, in the budget bar, on the dashboard, in the annual
report, in the CSV export, and in the assistant's answers — as money
spent. The measured surface is **19 SQL statements** over `transactions`
and every payload downstream of them.

The engine already has a precedent for *a transaction that exists and
does not count*: **transfers are excluded from summaries, breakdowns and
trends**. So the mechanism is familiar. What is not settled is the
policy, and there are three coherent answers:

| | What it does | Cost | Risk |
|---|---|---|---|
| **A. Count, and flag** | one `status` column, reports untouched, a marker on every generated row | lowest | "my expenses this month" includes money nobody spent |
| **B. Forecast until confirmed** | reports exclude `scheduled` as they exclude transfers; an "expected" figure offered where it helps | highest — a new dimension through 19 statements and every report payload | two numbers on every screen, against §6's "avoid overcrowded dashboards" |
| **C. Per-schedule, by trust** | the user says per schedule whether it confirms itself; scheduled rows do not count, confirmed ones do | middle | one more field on a form |

**I recommend C**, built on B's exclusion rule. A salary that lands on the
25th every month is not a forecast — the user knows it arrives, and
making them confirm it monthly is a chore that would get switched off.
Variable rental income genuinely is a forecast. C lets the same mechanism
serve both, and the default per schedule can be "confirm automatically"
for income the user describes as fixed. Most people then get A's
simplicity; the careful ones get B's honesty; and the column means one
thing throughout.

This is **Q6**, and it blocks the first migration. I will not guess it.

### §6 — User experience

The Finance hub has four sections (Activity, Budgets, Goals, Reports) and
room for a fifth. A hub row is not a tab — D69's constraint about five
tabs and thumb-sized targets does not apply here.

Next occurrence, and active/paused/cancelled, are a list row and a
`StatusIndicator`, both in the design system already. New strings:
**roughly 40 keys in each ARB**, which `translations_test.dart` will hold
to both languages, non-blank, non-copied, and non-dead.

One UX risk worth naming now: §4 wants generated records distinguishable,
and a badge on every row of a list that is *mostly* recurring is noise
rather than information. I propose the marker appears only on
**unconfirmed** rows — once a row is confirmed, how it got there is
history, not a warning. That is a design call I would rather you saw
stated than discover on a screen.

### §7 — Implementation and data integrity

Most of this is already enforced by rules older than the request —
ownership as a required keyword argument (Rule 5), integer minor units
(Rule 2), additive migrations (Rule 4), idempotency as shown above. Three
gaps are real:

**1. There is no scheduler.** Not "there is one that needs
configuring" — there is nothing. No `beat_schedule`, no crontab, no
timer. `sweep_reminders` and `sweep_retention` are commands documented as
*"meant for a nightly timer"*, and that timer has never existed;
`LIFEPILOT_JOB_RUNNER=celery` waits on **Q4**, and the celery runner is
still on the unverified list because it has never run against a real
broker. So §7's "reliable background scheduling, including recovery after
application downtime" **cannot be delivered by scheduling**, and a design
that assumed a scheduler would ship broken. It can be delivered by
**idempotent catch-up** — see §6 of this document. That is **R97**.

**2. No financial record is auditable today.** 34 audit events and not
one about a transaction, a budget or a goal — because the trail is a
Django table and financial rows are the engine's (Rule 3 keeps the engine
unable to import Django). §7 asks for generated and modified
transactions to be auditable. The cheapest honest answer is that the
**API layer** records `recurring_generated`, `recurring_confirmed` and
`recurring_schedule_updated` with `target_kind='recurring_schedule'`,
which fits the existing closed vocabulary and its no-free-text rule. The
limit has to be stated rather than papered over: **a CLI write is not
audited**, because the CLI never touches Django, and that is true of
every financial write today.

**3. The engine has no time zone.** Dates are ISO text; `utc_now()`
stamps rows. "The 25th of every month" is the 25th *where?* For one
market (UTC+3, no DST) the error is at most a few hours, but at a month
boundary it is a real off-by-one: a schedule due on the 1st, generated by
a server at 23:30 UTC on the 31st, files into the wrong month — and a
month is the unit every budget in this product is keyed by. Recommend one
account-level setting consulted **only by the generator**, defaulting to
`Africa/Dar_es_Salaam`. Not a new dimension threaded through the engine.
That is **R98** and **Q9**.

Month-end and leap years are the generator's own arithmetic and are
ordinary once stated: the 31st in a 30-day month files on the **last day
of that month** and does **not** drift to the 1st of the next (which
would move it into the wrong budget period), and the 29th of February
files on the 28th in a common year. Both belong in a table of cases, not
in prose.

---

## 2. Proposed architecture

### The governing choice: recurrence is engine, not Django

CLAUDE.md states the rule this hangs on:

> There is no ORM model for a transaction, a budget or a goal, and there
> must never be one.

A recurring schedule **is a financial record that produces transactions**.
It holds no bytes, needs no custody, and computes figures. So unlike
`wallet`, `notes` and `meetings` — which are Django apps because D67's
test is byte custody — recurrence goes in the **engine**, behind the
engine's own migration runner, with no ORM model and no Django import.
Three things fall out of that for free: the CLI gets recurring schedules
without a line of extra work, `tests/test_isolation.py` covers the new
functions by walking the engine with `inspect`, and Rule 3 is not
strained.

### New and changed modules

| Layer | Module | Status | What it holds |
|---|---|---|---|
| engine | `recurrence.py` | **new**, framework-free | frequencies, the stepper, month-end and leap-year rules, the occurrence key |
| engine | `categories.py` | extended | 19 new system ids; reads custom ones through one function |
| engine | `voice.py` | extended | `extract_budget`, `extract_goal`, duration parsing — **the same module**, because a second copy of *elfu kumi* is the thing to avoid |
| engine | `services.py` | extended | `create_schedule`, `update_schedule`, `generate_due`, `confirm_transaction` |
| engine | `notifications.py` | extended | two templates, both languages |
| engine | `db.py` | migration v12 | three tables and two columns, all additive |
| engine | `refusals.py` | extended | nine codes, worded twice |
| backend | `api/recurring.py` | **new** | HTTP only, through `serializers.validated` |
| backend | `api/voice.py` | extended | two views |
| backend | `jobs` | `Kind.RECURRENCE` | registered by `jobs.apps` — it belongs to no feature, like SWEEP and EXPORT |
| backend | `management/commands/generate_recurring.py` | **new** | the timer's hook, if a timer ever exists |
| app | `features/recurring/` | **new** | domain / data / presentation, **two** repositories, mock scenarios, `readsFail` |

Nothing goes in `lifepilot_api/`. That package is for a read that needs
two Django features and belongs to neither; recurrence needs none.

---

## 3. Data model changes

**Engine, `SCHEMA_VERSION` 11 → 12.** Additive only: no `DROP`, no type
change, no rename, every new column with a `DEFAULT` (Rule 4).

```sql
CREATE TABLE recurring_schedules (
    id                  INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id             INTEGER NOT NULL DEFAULT 0,
    kind                TEXT    NOT NULL,              -- income | expense
    name                TEXT    NOT NULL,
    category            TEXT    NOT NULL,
    amount_minor        INTEGER NOT NULL,
    currency            TEXT    NOT NULL,
    frequency           TEXT    NOT NULL,              -- daily..annually | custom
    interval_days       INTEGER NOT NULL DEFAULT 0,    -- custom only
    day_of_month        INTEGER NOT NULL DEFAULT 0,    -- monthly/quarterly/annually
    day_of_week         INTEGER NOT NULL DEFAULT 0,    -- weekly
    month_of_year       INTEGER NOT NULL DEFAULT 0,    -- annually
    start_date          TEXT    NOT NULL,
    end_date            TEXT,                          -- null = open-ended
    status              TEXT    NOT NULL DEFAULT 'active',
    autoconfirm         INTEGER NOT NULL DEFAULT 0,    -- Q6, answer C
    last_generated_date TEXT,                          -- the cursor
    note                TEXT    NOT NULL DEFAULT '',
    created_at          TEXT    NOT NULL DEFAULT '',
    updated_at          TEXT    NOT NULL DEFAULT ''
);

CREATE TABLE custom_categories (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id    INTEGER NOT NULL DEFAULT 0,
    kind       TEXT    NOT NULL,
    label      TEXT    NOT NULL,
    icon       TEXT    NOT NULL DEFAULT '',
    created_at TEXT    NOT NULL DEFAULT ''
);
-- scoped by owner and side of the ledger, case-insensitively: "Shule"
-- and "shule" are one category, and two accounts may each have one.
CREATE UNIQUE INDEX idx_custom_category_unique
    ON custom_categories (user_id, kind, lower(label));

ALTER TABLE transactions ADD COLUMN status      TEXT    NOT NULL DEFAULT 'confirmed';
ALTER TABLE transactions ADD COLUMN schedule_id INTEGER NOT NULL DEFAULT 0;
```

Four things about that are deliberate:

**`status` defaults to `'confirmed'`.** Every row that exists today keeps
exactly the meaning it has today. A migration that is additive in schema
but changes what existing rows *mean* is not additive, and defaulting to
`'scheduled'` would retroactively turn a year of somebody's recorded
spending into a forecast.

**`schedule_id` is a column, not a join through the key.** §5 asks that
users "identify recurring transactions separately from manually entered
transactions" — that should be an indexed predicate, not a `LIKE` over a
hash. `0` means manual, which is the shape `UNASSIGNED_OWNER` already
uses: no schedule has id 0, so a manual row matches no schedule.

**`last_generated_date` is a cursor, not a derivation.** Computing the
due set from `start_date` on every run is O(every occurrence since the
start), so a schedule from 2019 would be re-derived forever; the cursor
makes it O(missed). It is also what a paused schedule resumes from, and
what makes downtime recovery a walk rather than a reconciliation.

**`fingerprint` is untouched.** The occurrence key arrives through the
existing `idempotency_key` override. There is no second uniqueness
mechanism and no change to a column that 19 statements and every import
depend on.

### Two gates that will fail until I finish the work, by design

`OWNED_TABLES` gains both new tables, and `db.forget_owner` must delete
from both — `tests/test_ownership.py` walks the schema and fails the build
on a `user_id` table missing from the purge. `tests/test_migrations.py`
will upgrade a **v11 database built by the current code**, not a fresh
one. Neither needs writing; both already exist and will catch me.

### No Django table, no ORM model

Nothing in this proposal adds either.

---

## 4. API changes

Additive. No existing endpoint changes shape except two new fields on
transaction payloads, which `tests/test_app_contract.py` reports rather
than fails — additive is allowed.

**New**

| Method | Path | Purpose |
|---|---|---|
| GET POST | `/api/v1/recurring/` | list, create |
| GET PATCH DELETE | `/api/v1/recurring/{id}/` | read, edit, cancel |
| POST | `/api/v1/recurring/{id}/pause/` `…/resume/` | the status changes, as verbs |
| POST | `/api/v1/recurring/generate/` | the catch-up — idempotent, called on app open |
| POST | `/api/v1/transactions/{id}/confirm/` | scheduled → confirmed |
| POST | `/api/v1/voice/budgets/extract/` `…/goals/extract/` | beside `voice/transactions/extract/` |
| GET POST | `/api/v1/categories/custom/` | list, create |
| DELETE | `/api/v1/categories/custom/{id}/` | with the merge story, below |

**Changed, additively**

- `GET /categories/` returns the new system categories and the account's
  custom ones. `tests/test_api_categories.py` already holds this against
  the Dart list.
- Transaction payloads gain `status` and `schedule_id`. The app's
  **34 `wire…` fixtures** need the two fields wherever they describe a
  transaction, or the app reads `null` for something a screen shows —
  which is exactly the failure Stage 24 built that suite to catch.

**Deleting a custom category is the one endpoint with a real decision in
it.** Rows point at it. Refusing while it is in use is the `RESTRICT`
answer and leaves the user stuck; reassigning to `other` is a silent edit
of their records. I propose it refuses with a count and offers to re-file,
which is a second request the user makes deliberately.

**Nine refusal codes**, raised by the engine and worded at the edge in
both languages (`recurring.frequency.invalid`, `recurring.day.invalid`,
`recurring.window.invalid`, `recurring.schedule.cancelled`,
`recurring.amount.invalid`, `category.custom.duplicate`,
`category.custom.limit`, `category.custom.in_use`, `voice.plan.unreadable`).
Every write endpoint goes through `api.serializers.validated` — not a
choice, since `tests/test_api_language.py` sweeps every write endpoint in
both languages and `ast`-walks for `Response(…errors)`.

---

## 5. User-interface changes

**New screens** (4): recurring list, schedule form, schedule detail, and
a spoken-plan review screen shared by budgets and goals.

**Changed screens** (5): the Finance hub gains a fifth row; the budget
and goal forms gain "speak instead", matching
`transaction_form_screen.dart:307`; the transaction list and detail gain
an unconfirmed marker and a Confirm action.

**Routes**: `/recurring`, `/recurring/new`, `/recurring/:id`,
`/add/voice/budget`, `/add/voice/goal`. Per the router's two rules, the
list is a **branch root** (it keeps the bottom bar) and the form, detail
and both voice flows go **over the shell** (they want the whole screen
and a keyboard).

**Gates that will fail until the work is done, which is the point:**

- `test/core/sweep_coverage_test.dart` fails on a destination no layout
  sweep opens.
- `test/core/form_defaults_test.dart` — written yesterday — fails on a
  `*New` route not swept, so the schedule form must prove it files what
  it shows or files nothing before it can ship.
- `test/core/mock_coverage_test.dart` fails if `features/recurring/data/`
  holds an `ApiClient` with no mock beside it.
- `test/core/broken_reads_test.dart` fails unless the mock takes and asks
  the `readsFail` switch.
- `test/core/seam_coverage_test.dart` — the voice screens boot the app,
  so they take the device-seam fakes.
- `screen_accessibility_test.dart` opens all four new screens in both
  themes at 2.0×. **Expect one or two overflows on the first run**: every
  stage that has added a screen has had them, and the shape is always a
  `Row` with one `Expanded` child and one intrinsic child.

**~40 new ARB keys in each language**, including ICU plurals ("3
occurrences") in both.

---

## 6. Scheduling approach

**Idempotent catch-up from a cursor, with four ways in and no scheduler
required for correctness.**

| Trigger | Fires | Covers |
|---|---|---|
| `POST /recurring/generate/` as the app opens | every session | the normal case — this is the real one |
| `manage.py generate_recurring` | a timer, if one is ever provisioned | the person who has not opened the app |
| `Kind.RECURRENCE` job | queued by the command | a long catch-up, off the request |
| On read of a report | **rejected** | a GET that writes is a trap |

This is the `/notifications/sync/` precedent, which CLAUDE.md describes
exactly: the sync "does the same work every time the app opens, which is
enough for somebody who opens it", and the command "is for the person who
has not". It is the only design that does not depend on **Q4**.

**Why downtime recovery needs no new machinery.** The cursor is in the
database, the walk is from the cursor to today, and every write is
idempotent on `recurring:{schedule}:{date}`. A process killed mid-walk
re-walks the unfinished part on the next trigger and re-creating an
occurrence it already created is a no-op. There is nothing to reclaim and
no stranded state — which is a better position than the job queue is in,
and the reason is that the cursor advances only behind completed work.

**The limit, stated plainly rather than discovered later.** Without a
timer, a user who does not open the app for two months has no generated
transactions for those two months, and sees all of them appear at once
when they do. The notice says how many and over what period. This is the
honest consequence of Q4 being open, and it is **R97**.

**The catch-up is bounded.** A schedule configured with a start date three
years back would otherwise create about 1,100 daily transactions in one
request and move every figure in the product. I propose a cap per
schedule per run — **60 occurrences** — with the remainder left for the
next run and a notice when a remainder exists. A remainder that is never
collected is a silently incomplete ledger, which is **R100**, and the
notice is what stops it being silent. The cap is **Q11**.

---

## 7. Phased implementation plan

Each phase is a stage under the directive's §6 discipline: scope stated,
files and tables identified, decisions presented, tests both sides,
static analysis, completion report, risks documented. Every gate verified
by breaking it.

### Phase A — foundations, no behaviour change — 1 stage

`recurrence.py` (framework-free), migration v12, `OWNED_TABLES` and
`forget_owner`, the isolation and ownership gates. No endpoint, no
screen, nothing generates. The deliverable is the **table of date cases**
— month-end, leap year, quarterly from an anchor, a custom interval
across a month boundary — tested the way `wallet/expiry.py` is.

Gate to break: a schedule that generates twice for one occurrence; a
schedule due on the 31st that drifts into the next month.

### Phase B — what `status` means — 1 stage — **blocked on Q6**

The `status` column, the §5 policy implemented, all **19** `FROM
transactions` statements audited against the transfers precedent.
Nothing generates yet, so the entire phase is provable on hand-written
rows — which is the right order: the column's meaning is settled before
anything depends on it.

Gate to break: a `scheduled` row appearing in a figure the decision says
it must not.

### Phase C — generation — 1–2 stages

C1 `services.generate_due`, the occurrence key through `idempotency_key`,
the bounded catch-up, the two notification templates.
C2 the API, the management command, `Kind.RECURRENCE`, the audit events.

Gate to break: edit a generated transaction, run generation again, and
see whether a second copy appears. That is the test this whole design
exists to pass.

### Phase D — the app — 1–2 stages

D1 `features/recurring/`, both repositories, the mock scenarios, the hub
row, the list and the form.
D2 the unconfirmed marker, the Confirm action, and the five coverage
gates above.

### Phase E — categories — 1–2 stages

E1 the 19 additive system ids (~80 edits), the relabels, new keyword
rules, the contract gate.
E2 custom categories: table, endpoints, the picker merging two sources,
and the deletion refusal.

### Phase F — spoken budgets and goals — 1–2 stages

F1 `voice.extract_budget` / `extract_goal`, duration parsing in both
languages, the two endpoints.
F2 the two screens, reusing `VoiceSession` unchanged.

### Why that order

B before C: you cannot generate a row whose status has no agreed meaning.
C before D: a mock that disagrees with the server is worse than no mock.
E before F: a budget sentence names a category, and the category list is
changing underneath it. A and B are independent of E and F entirely.

**Total estimate: 10–14 stages.** **I recommend starting with A and B** —
two stages, no user-visible change, and B is where the irreversible
decision lives.

---

## 8. Decisions I need from you

Q4 is still open and still blocks five things; these are new.

| | Question | My recommendation |
|---|---|---|
| **Q6** | §5's contradiction: do scheduled entries count in reports? (A / B / C in §1) | **C** — per schedule, by trust. **Blocks Phase B, which blocks C and D.** |
| **Q7** | Categories: additive hybrid, or all-in-a-table, or relabel-and-split? | **Additive hybrid.** System in code, custom in a table, custom labels untranslated. |
| **Q8** | `shopping` and `bills` have no home in the new list. Split them? | **No.** Keep both ids readable and retire them from the *picker* only. A split cannot know what a historical "bills" row was. |
| **Q9** | Time zone for "the 25th"? | One account setting, default `Africa/Dar_es_Salaam`, read only by the generator. |
| **Q10** | A goal's **name** from speech: prefill a guess, or leave blank? | **Prefill and mark uncertain.** A rule reader cannot do noun phrases; the user edits one field. |
| **Q11** | Catch-up cap per schedule per run? | **60**, remainder next run, with a notice. |
| **Q12** | Has Q4 moved? If a deployment target is known, a real timer changes §6's answer from catch-up-only to catch-up-plus-timer. | — |

---

## 9. What I am deliberately not proposing

- **No ORM model** for a schedule, a transaction, a budget or a goal.
- **No parallel transaction system** (§7). Generated rows are rows in
  `transactions`, with the same columns, the same reports and the same
  ownership.
- **No second voice pipeline.** One `voice.py`, one `VoiceSession`, one
  extraction seam.
- **No audio leaving the device.** Speech to text stays on the phone, as
  it is today. The transcription seam in `meetings` is for recording a
  room and is not the right tool for one sentence about a budget.
- **No automatic creation from audio without confirmation** (§1).
- **No rewrite of `periods.py`.** Report windows and recurrence steps are
  different questions; `quarterly` belongs in `recurrence.py`.
- **No change to `transactions.fingerprint`**, and no second uniqueness
  mechanism beside it.
- **No scheduler assumed.** If Q4 lands, a timer becomes an improvement
  rather than a dependency.

---

## 10. Risk register — proposed additions

All provisional: a risk about a dependency's behaviour has to be **run**
before it is written down, which is the lesson of R90 and R83 from the
last release, so each of these says whether it is measured or reasoned.

| | Risk | Basis |
|---|---|---|
| **R95** | The new category list is not a superset of the one in use: splitting `bills` orphans historical rows and any budget on it, and `label_for` would title-case the dead id rather than fail — so the damage is invisible. | **measured** (read both lists and `label_for`) |
| **R96** | A scheduled transaction that counts in a report is money nobody spent. 19 statements, every report payload, the assistant's answers. | **measured** (counted the statements) |
| **R97** | No scheduler exists. Timeliness depends on the user opening the app; correctness does not. | **measured** (no beat, no cron anywhere in `backend/`) |
| **R98** | The engine has no time zone, so "the 25th" is ambiguous at a day boundary — and at a *month* boundary it files into the wrong budget period. | **measured** (no tz in the engine; `utc_now` stamps rows) |
| **R99** | 114 seeded keyword rules map onto the old taxonomy. Every new category starts with no keywords, so imports land in `uncategorized` for it. | **measured** (counted the rules, read the mapping) |
| **R100** | A bounded catch-up leaves a remainder, and a remainder never collected is a silently incomplete ledger. | reasoned — the cap does not exist yet |
| **R101** | A rule reader cannot reliably extract a goal's name from free speech. | reasoned — **I would measure this in Phase F before writing the feature**, on real sentences in both languages |

---

## 11. Decision log additions — proposed

None yet. A decision gets a number when it is taken, and the seven
questions in §8 are yours to answer first. On approval, Phase A's record
opens at **D358**.

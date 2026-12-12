# Release 2, Phases A and B — the rhythm, and what counts

**Status: complete.** Nothing generates a transaction yet, no endpoint
changed, no screen changed, and no existing figure changed meaning. Those
four absences are the point of doing this as two phases rather than one.

Proposal: `docs/PROPOSED_RELEASE_2_FINANCE_EXPANSION.md`.

---

## 1. The decision I proceeded on

Phase B was marked **blocked on Q6** — whether a generated transaction
counts in reports — and the instruction was *"proceed with phase A and
B"*. I read that as approving the recommendation I had put beside the
question (**C**, per-schedule trust) rather than as asking me to guess,
and there is a reason that reading is the safe one:

> **C's schema is a superset of A's and B's.**

Answer **A** (everything counts, flagged) is C with the report filter
removed — one clause, ten sites, a day's work. Answer **B** (nothing
counts until confirmed) is C with `autoconfirm` ignored. So building C
leaves both other answers one small change away, and neither needs a
migration. Had I built A instead, moving to B or C would have meant
re-deciding what a year of rows meant.

If C is wrong, say so and it is cheap to change. That is why it was safe
to proceed; it would not have been safe the other way round.

---

## 2. Phase A — when a repeating payment falls due

`src/lifepilot/recurrence.py`, migration **v12**, one table.

### Where it lives, and why not in Django

`CLAUDE.md` states the rule this hangs on: *"There is no ORM model for a
transaction, a budget or a goal, and there must never be one."* A
recurring schedule **is a financial record that produces transactions** —
it holds no bytes, needs no custody, and computes figures. So unlike
`wallet`, `notes` and `meetings`, which are Django apps because D67's test
is byte custody, this goes in the engine behind the engine's own migration
runner.

Three things fall out of that for nothing: the CLI gets recurring
schedules without a line of extra work, `tests/test_isolation.py` covers
the new functions by walking the engine with `inspect`, and Rule 3 is not
strained.

### The two rules that make it correct

Both are properties rather than cases, and both are about calendars rather
than about money.

**An occurrence is derived from the anchor, never from the one before it.**
Step from the previous date and a monthly schedule on the 31st goes 31 Jan
→ 28 Feb → 28 Mar, and the error is **permanent**: the schedule has
silently become a 28th-of-the-month schedule. Occurrence *k* is computed
from the anchor's unclamped day every time, so a year later it is still
the 31st. `_Rhythm.day` holds that unclamped day and is the reason the
module is arranged the way it is.

**A date that does not exist is clamped into its month, never spilled out
of it.** The 31st of February is the 28th, not the 3rd of March. This is
the dangerous one because it is **silent** — nothing raises, the
transaction is simply filed against the *next month's* budget, and a month
is the unit every budget in this product is keyed by. Clamping also makes
`day_of_month = 31` exactly "the last day of the month", which is how
somebody whose rent is due on the last day says so, with no second flag.

### Duplicate prevention needed no new mechanism

This was the surprise of the inspection, and it is worth restating because
it is the requirement that fights itself:

> Avoid duplicate transactions for the same scheduled occurrence.
>
> Allow users to review and correct automatically generated transactions.

Under a content hash these are incompatible. Two things that were already
true make them compatible:

```python
# services.create_transaction
idempotency_key: str | None = None,

# db.update_transaction
#   "The fingerprint is deliberately not recomputed. It identifies where
#    a row came from — an imported CSV line, or one client write — and
#    that does not change because someone corrected a typo."
```

`recurrence.occurrence_key` produces
`recurring:{owner}:{schedule}:{date}`, which goes in through the existing
override. An occurrence cannot be generated twice **and** the user may
edit what was generated. Neither function needed changing, and
`tests/test_transaction_status.py` holds both halves.

The key carries the **owner** even though the schedule id already implies
one — see the risk register, R102.

### Pausing has to mean something

If resuming generated everything that fell due while a schedule was
paused, pausing would be indistinguishable from leaving it running: the
rent nobody paid in January would arrive in April. `resumed` moves the
cursor to the day **before** `today`, so the paused window produces
nothing and an occurrence falling *on* the day of the resume still does.
`due` returns nothing at all for a schedule that is not active, so the two
halves cannot disagree.

### "The 25th in whose day?" was already answered

The proposal raised this as **R98** and recommended a new account-level
timezone setting. That was wrong, and the answer was already in the
codebase. `periods.py`:

> The one place a timezone matters is deciding what "today" is, and that
> is resolved by the caller: the app sends the anchor date it is showing,
> which it worked out on the device where the user actually is.

`wallet/expiry.py` follows the same discipline — *"Every function here
takes `today` rather than reading a clock"* — and `api/analytics._today`
is the HTTP half of it. So `recurrence` takes `today` as an argument and
reads no clock, and **no new setting exists**. One less thing to
configure, and a convention kept rather than a second one invented.

---

## 3. Phase B — what `status` means

Migration **v13**, two columns on `transactions`, and one rule.

### The contradiction, and the answer

Section 4 of the directive says a generated entry is *"not proof that
money has actually been received or paid"*. Section 5 says generated
entries *"should contribute to the relevant income summaries and
reports"*. Both at once puts money nobody spent into every figure in the
product — measured surface: **ten** statements in `reports.py`, eight in
`db.py`, one in `categorize.py`.

So the engine answers the two questions separately, and the split is the
whole of Phase B:

| Question | Who answers | What it counts |
|---|---|---|
| **what happened** | `reports.py` | `confirmed` only |
| **what is in my ledger** | `db.py`'s readers | everything |

A scheduled row the owner cannot see is one they can never confirm or
correct, which is exactly what section 4 asks them to be able to do. And
there was already a precedent for a transaction that exists and does not
count: **transfers** have been excluded from every summary since Phase 1.
This is the same mechanism with a different reason.

`autoconfirm` on a schedule decides which kind it writes. A salary that
lands on the 25th is not a forecast and making somebody confirm it monthly
is a chore they would switch off; variable rental income genuinely is a
forecast. One flag serves both.

### `status` defaults to `confirmed`, and that is the migration

The difference between a migration that is additive in **schema** and one
that is additive in **meaning**. Defaulting to `scheduled` would have
retroactively turned a year of somebody's recorded spending into a
forecast, and every figure in the product would have moved the moment the
migration ran. Defaulting to `confirmed` means every row that exists today
keeps exactly the meaning it has today.

It is also why this is the rare migration with **no follow-up command**:
v9 needed `backfill_ownership` because `DEFAULT 0` was a sentinel nobody
could resolve from inside the engine, and here the default is the truth.

### One clause, ten sites, one definition

`reports._COUNTED` is spelled at every statement rather than folded into
`_range_clause`, for the same reason `{clause}` is visible at each site: a
reader of one query should be able to see what it counts without going
looking.

It is a **literal** rather than a `?` parameter — a deliberate exception
to this module's habit. The value is a module constant from a closed
vocabulary of two and can never be caller input, and making it a parameter
would have meant inserting a value at the right position in ten argument
lists built four different ways, which is a positional mistake waiting to
happen in exchange for nothing. Two gates hold it: one asserts the
fragment equals `f" AND status = '{models.CONFIRMED}'"` so the two cannot
drift, and one reads the source and fails when the number of
`FROM transactions` reads and the number of clauses disagree.

---

## 4. The gates

**Thirty, each verified by breaking it** — fourteen in Phase A, sixteen in
Phase B. Three of them taught something, which is the part worth reading.

### A loop that cannot run makes the line it guards untestable

Breaking *"what is owed excludes the cursor itself"* **did not fail**.
`_first_index_after` estimated an index and then corrected it in both
directions, and the upward correction could never execute — so the `<=`
that break inverted was in dead code.

Measured rather than argued: instrumented across **96 schedule shapes and
20,256 calls**, the downward loop took **5,412** steps and the upward one
took **none**. The estimate is provably an upper bound in every case (the
proof is in the docstring). The dead half is now an invariant that
**raises** instead of silently repairing a violation of it, and the gate
that replaces it holds the shortcut against a walk from zero — the
obviously-correct version, far too slow to ship.

> **A loop that cannot run is worse than no loop.** It makes the line it
> guards untestable, and it reads as a safety net to the next person.

### The most important decision was the only thing not being tested

Breaking *"the migration defaults existing rows to confirmed"* **did not
fail** either, and this one was worse. My test used the migrated fixture
and re-ran `db.migrate`, which is a no-op on a database already at v13 —
so every row was written *through* the new column with an explicit value
and the `DEFAULT` never applied to anything. The single most consequential
line in Phase B passed its test with the default inverted.

`a_v12_ledger` now builds a database at v12 the long way, inserts a row
with raw SQL (because the engine's own writer names a column that database
does not have, which is what an old database *is*), and migrates it. The
re-aimed break fails with *"an existing row stopped counting"*. A second
test runs the step twice, which fails with *"duplicate column name:
status"* — the trap v11 fell into.

### A guard at one layer can hide a guard at another

Breaking the `user_id` clause in `db.set_transaction_status` **did not
fail**, because `services.set_transaction_status` reads the row with the
owner first and returns early. The service was genuinely safe; the
statement underneath it was untested. Rule 5 is **per layer** — every
statement carries the owner — so the statement now has a test that reaches
it directly.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2892 passed**, 22 skipped (2869 before: 128 new) |
| `flutter analyze` / `flutter test` | not run — **no Dart changed** |
| Migrations | **v12** and **v13**, both additive, both with no backfill |
| Migration retry | held by a test, both steps |
| Both languages | **22** new refusal codes, English and Kiswahili, none a copy |
| API surface | **unchanged** — no endpoint, no payload, no contract fixture |
| Line endings | LF, no doubled CR |

A correction to the record: the Phase A commit first claimed *2874
passed*, a figure I had not run — the full suite after the export fix was
only re-run at the end of Phase B. The true figure was **2869**, and the
commit message was corrected before anything was pushed.

---

## 6. Architectural decisions

**D358** — A recurring schedule is a financial record, so it lives in the
engine behind the engine's migration runner, with no ORM model.

**D359** — An occurrence is derived from the anchor, never from the
occurrence before it. Stepping accumulates a permanent error.

**D360** — A date that does not exist is clamped into its month, never
spilled out of it. A spill moves a record into the wrong budget period and
raises nothing.

**D361** — An occurrence key carries its owner, even though the schedule
id implies one. See R102.

**D362** — Resuming a paused schedule moves its cursor to the day before
today. Otherwise pausing means nothing.

**D363** — A catch-up is capped per schedule per run, and a remainder is
reported rather than left unmentioned.

**D364** — **Q6, answer C.** Reports count `confirmed`; the ledger's
readers count everything; a schedule says which kind it writes.

**D365** — `status` defaults to `confirmed`, which is what makes v13
additive in meaning as well as in schema.

**D366** — Confirming is its own verb and not a field on an edit. An edit
is somebody correcting what a record says; confirming is somebody
asserting that it happened.

**D367** — The counted clause is a literal spelled at every site, with a
source gate counting the sites and a drift gate holding the spelling.

---

## 7. Risk register

### Closed

**R96** — *a scheduled transaction that counts in a report is money nobody
spent.* Closed by Phase B: ten statements, one clause, two gates, and a
property test that photographs every report.

**R98** — *the engine has no time zone, so "the 25th" is ambiguous.*
Closed by **correcting the risk**, not by building anything. The
convention already existed (`periods.py`, `expiry.py`,
`api.analytics._today`): the caller supplies `today`. The proposal's
recommendation of a new account-level setting is withdrawn.

### Added

**R102** (new, measured, **not fixed**). `services._fingerprint_for`
hashes `"client:{key}"` **without the owner**, and
`transactions.fingerprint` is globally unique — so the client idempotency
key namespace is shared between accounts, and `POST /transactions/`
accepts a client-supplied key. Two accounts using the same key collide:
the second insert is ignored, the owner-scoped lookup finds nothing, and
the writer raises `transaction.store_failed` — a refusal with nothing to
do with the caller's own data.

This is **D40's shape, half-applied**. D40 folded the owner into the
*content* fingerprint for exactly this reason (*"Not a leak; data loss,
which is why no isolation test caught it"*) and left the *client key* path
unfolded. Not reachable while `permitted_to_sign_in` admits one address,
which is why it is a risk and not a defect.

Deliberately out of scope here: fixing it changes the hash of existing
rows, so it needs D40's own remedy — look for **both shapes** before
inserting — and that is a change to the oldest write path in the engine,
not something to attach to a phase about recurrence. Recurrence keys carry
the owner so they are collision-free on their own terms (**D361**) rather
than resting on how ids happen to be allocated.

### Unchanged

**R95** (the category list is not a superset — Phase E), **R97** (no
scheduler exists — Phase C), **R99** (new categories start with no keyword
rules — Phase E), **R100** (a catch-up remainder — the cap exists now, the
notice is Phase C), **R101** (a rule reader and a goal's name — Phase F,
to be measured before it is built).

And from Release 1: R65, R67, R71, R76 (the notify half), R81, R92, R93.

---

## 8. Findings

### The requirement that fought itself was already solved

Two docstrings written for unrelated reasons — one about retried requests,
one about correcting a typo — turned out to be exactly the pair needed for
idempotent generation of editable records. Neither author was thinking
about recurrence. The lesson is about inspection order: **read for what is
already true before designing what to add**, because the directive's
hardest constraint had been satisfied for a year.

### Three gates I would not have written

The purge walk, the backfill coverage check and the **data export** each
failed the moment a new owned table existed. The third is the one worth
naming: without it, somebody's copy of their own data would have silently
omitted every schedule they had, handing them a ledger full of generated
rows that nothing explained. That is **R82's shape** — a key does not only
write columns — caught this time by a test rather than three stages later.

### Breaking a gate is how a weak test is found

Two of the three lessons in §4 came from breaks that **passed**. Neither
was a bad break: in both cases the gate was genuinely weaker than it
looked, and in one case the weakest gate in the phase was guarding its
most consequential line. A break that does not fail is not a wasted break
— it is the only signal that distinguishes a test from a decoration.

---

## 9. What Phase C needs

Nothing in Phases A and B generates a transaction. Phase C is
`services.generate_due`, the API, the management command, the
`Kind.RECURRENCE` job and the audit events — and the gate to break there
is already written down: **edit a generated transaction, run generation
again, and see whether a second copy appears.**

Still open and still the owner's: **Q7** (categories), **Q8**
(`shopping` and `bills`), **Q10** (a goal's name from speech), **Q11**
(the catch-up cap — 60 is implemented as a default, and it is one
constant to change), **Q12** / **Q4** (where this deploys, which decides
whether §7's scheduling answer stays catch-up-only).

**Q9 no longer needs an answer** — see R98.

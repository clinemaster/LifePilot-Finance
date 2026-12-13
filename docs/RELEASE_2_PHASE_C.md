# Release 2, Phase C — generation

**Status: complete.** The product now writes transactions nobody typed,
which makes this the most consequential endpoint added since the account
export. Everything that makes it safe was built in Phases A and B; this is
the part that pulls the trigger.

Proposal: `docs/PROPOSED_RELEASE_2_FINANCE_EXPANSION.md`.
Phases A and B: `docs/RELEASE_2_PHASE_A_AND_B.md`.

---

## 1. What this phase delivers

| Piece | Where |
|---|---|
| `generate_due`, and the five schedule verbs | `src/lifepilot/services.py` |
| Six endpoints | `backend/api/recurring.py` |
| Two serializers | `backend/api/serializers.py` |
| `Kind.RECURRENCE` and its handler | `backend/jobs/models.py`, `backend/lifepilot_api/recurrence_job.py` |
| `manage.py generate_recurring` | `backend/jobs/management/commands/` |
| Six audit events, worded in both languages | `backend/audit/models.py`, `mobile/lib/core/l10n/` |
| The contract | `docs/API_REFERENCE.md` |

**Not** in this phase, and deliberately: the **notice** when a schedule
generates something. Three existing gates proved it cannot be done one
side at a time — `tests/test_api_notifications.py` holds
`notifications.TEMPLATES`, `ALL_CHANNELS`, `TARGETS` and
`DEFAULT_CHANNELS` against the app's own files — and a new notice needs a
new **preference switch**, which is a settings screen with a layout sweep
and an accessibility sweep behind it. That is Phase D's territory, and the
gates were right to say so.

Also not here: §5's *"expected income projections"*. That reads schedules
forward rather than transactions back, and belongs beside the screen that
would show it.

---

## 2. The shape of generation

```python
for schedule in active schedules of this account:
    owed = recurrence.due(schedule, today=today, limit=60)
    for when in owed:
        create_transaction(..., idempotency_key=occurrence_key(schedule, when, owner))
    carry_recurring_schedule(schedule, to=owed[-1])
```

Four decisions in nine lines, and each one is a failure that does not
happen.

**The cursor moves behind completed work, never in front of it.** Every
occurrence is written first and the cursor is carried **once**, at the
end. There is no transaction around the batch — `add_transaction` commits
per row — so a process killed half way leaves the cursor where it was and
the next run re-offers the whole window, where the rows already written
are no-ops. Carrying as it went would mean fewer wasted writes and a worse
failure: the cursor ahead of an occurrence that was never stored, and
nothing ever going back for it.

**`autoconfirm` decides the status, and only here.** The owner's decision
Q6 answer C has exactly one site that acts on it. A schedule the owner
called reliable writes `confirmed` rows that count immediately; every
other one writes `scheduled` rows that wait.

**The cap bounds one schedule in one run.** 60 occurrences, so a schedule
with a start date three years back cannot write eleven hundred
transactions inside one request and move every figure in the product at
once. `more` says a remainder is owed.

**Failures are not caught.** A refusal from `create_transaction` means a
stored schedule cannot produce a transaction, which is a statement about
the data rather than a transient fault — so it becomes `JobFailed` with
its attempts unspent (Stage 18's rule) and a human retry after fixing the
schedule is still allowed. Catching it per schedule would turn a broken
schedule into one that silently never fires, which is the failure nobody
notices.

---

## 3. Scheduling, with no scheduler

There is no timer in this project — no beat, no crontab, nothing in CI or
`BACKEND_SETUP.md` — and `LIFEPILOT_JOB_RUNNER=celery` still waits on
**Q4**. So §7's *"reliable background scheduling, including recovery after
application downtime"* is delivered by **idempotent catch-up from a
cursor** instead:

| Trigger | Fires | Covers |
|---|---|---|
| `POST /recurring/generate/` as the app opens | every session | the normal case — this is the real one |
| `manage.py generate_recurring` | a timer, if one is provisioned | the person who has not opened the app |
| `Kind.RECURRENCE` | queued by the command | a long catch-up, off the request |
| on the read of a report | **never** | a GET that writes is a trap |

Recovery needs no new machinery: the cursor is in the database, the walk
is from the cursor to today, and every write is idempotent. A process
killed mid-walk re-walks the unfinished part and re-creating an occurrence
is a no-op. **There is nothing to reclaim** — which is a better position
than the job queue is in, and the reason is that the cursor advances only
behind completed work.

The honest limit, stated rather than discovered later: **without a timer,
somebody who does not open the app for two months has no generated
transactions for those two months**, and sees them all arrive when they
do. That is **R97**, and it is what Q4 being open actually costs.

### The flag that lied, and was removed

`manage.py generate_recurring` had a `--today`. It reported *three
occurrences owed* and then queued a job that wrote **eleven** — because
the handler has no request to take an anchor date from and reads
`timezone.localdate()` itself, so the flag could never reach the work it
scheduled. A dry run that measures a different day from the one the real
run uses is worse than no flag at all, so it is gone.

Nothing is lost. Generation is a catch-up, so running it today writes
everything owed up to today, which is what any backfill would have wanted.

---

## 4. The gates

**Sixteen, each verified by breaking it.** Four breaks passed on the first
attempt, and all four were real holes rather than bad aim.

### The test I thought proved idempotency was proving the cursor

Removing the occurrence key entirely — the single most important line in
this phase — **failed nothing**.

Because the **cursor** stops the second run before the key is ever
consulted. `test_generating_twice_writes_nothing_the_second_time` and
`test_editing_a_generated_row_then_generating_again_writes_nothing` both
pass with no key at all, because `due` offers nothing on the second run.
The key is the *second* line of defence, and the only one that survives a
crash.

So `crashed_before_carrying` now puts a schedule back where a process
killed between the last write and the carry would have left it — rows in
the ledger and a schedule that still believes it owes them — with raw
SQL, because `carry_recurring_schedule` is monotonic by design and the
cursor cannot be rewound through it. Three tests came out of it, including
one that states the division of labour explicitly:

> The key and the cursor stop the same duplicate by different routes, and
> a test that cannot tell which one is working is a test that will pass
> when one of them is deleted.

### Two guards, each hiding the other

*A paused schedule generates nothing* is defended twice: `generate_due`
reads only `status=active` from the database, and `recurrence.due` returns
nothing for a schedule that is not active. Breaking **either** changed
nothing observable; breaking **both** generated four months of rent for a
paused schedule.

Both are justified — `due` is called from `list_schedules` and
`next_after` too, and the SQL filter is the efficiency — so the redundancy
stays. What changed is the knowledge: **where two mechanisms defend one
property, a break has to remove both, or it proves nothing about either.**
This is the third instance of that shape in Release 2, after Phase B's
service hiding its storage layer.

### A source-reading gate sees only what is literal

`tests/test_audit.py` reads the source for the event each site records,
and `trail.record(A if confirmed else B, ...)` is an `ast.IfExp` it cannot
read — so `transaction_unconfirmed` read as *declared and never written*.
Two explicit calls now, which is the rule `phrases.py` already states
about refusal codes: *spell it out literally at the call site, because a
value assembled at runtime is invisible to the test that reads the
source.*

### And a break that failed for the wrong reason

The double-guard break looked like it had failed on `paused.status_code ==
200` — a cascade, not the gate. It had not: the real failure was
`assert 4 == 0`, and my own extraction script had grabbed the first
`assert` line in the file instead of the failing one. Worth recording
because the lesson cuts both ways: a break that fails for the wrong reason
proves nothing, and **so does a reading of a break that is wrong about why
it failed.**

---

## 5. Three existing gates caught real gaps

None of these were in the plan, and every one of them was right.

**`tests/test_isolation.py::test_every_endpoint_is_classified`.** Six new
endpoints, each of which had to be put in one of three buckets: swept by
the cross-account list test, checked by a per-record 404 test, or exempt
with a stated reason. `recurring/generate/` is the interesting one — it
*writes*, so its exemption carries the argument and a named test that
drives it as two accounts.

**`tests/test_api_reference.py`.** An endpoint the contract does not
mention fails the build, which is what `docs/API_REFERENCE.md`'s new
section is.

**`api.errors.FIELD_ERRORS` had no gate at all** — and that is this
phase's one genuine defect, found by a test failing rather than by
reading. That tuple names each engine refusal **by hand**, and
`InvalidSchedule` was missing: so `POST /recurring/` answered **500** to a
bad interval, after twenty-one codes had been written, catalogued in both
languages, raised from twenty-one places and checked by every existing
refusal test.

The failure mode is worse than R42's. An English sentence to a Kiswahili
client is a translation gap; a **500** is a bug report, a logged
traceback, and a client that cannot tell *your input was wrong* from *the
server is broken*. `tests/test_api_refusals.py::TestEveryRefusalReaches
TheEdge` now walks `Refused.__subclasses__()` and fails the build on one
the handler does not name.

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2939 passed**, 22 skipped (2936 before: 47 new in this phase) |
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **3036 passed** |
| Migrations | two Django `AlterField`s on `choices`; **no data change**, no engine migration |
| Both languages | 1 new refusal code, 6 new audit labels, English and Kiswahili |
| API surface | 6 new endpoints; 2 **additive** fields on the transaction payload |
| Line endings | LF, no doubled CR |

The two additive payload fields (`status`, `schedule_id`) are reported and
not failed by `tests/test_app_contract.py`, which is the rule: a field the
server **adds** is allowed. The app's 34 `wire…` fixtures gain them in
Phase D, when something reads them.

---

## 7. Architectural decisions

**D368** — Generation is its own job kind, not more work inside
`Kind.SWEEP`. `sweep_job.py` argues against adding kinds because it costs
a migration; it is worth the migration here because a sweep writes
**notices** and this writes **money rows**. Separating them means a
failure to generate does not also stop somebody being told their licence
is expiring, and the owner can retry one without the other.

**D369** — The cursor is carried once, at the end of a batch, so it never
stands ahead of an occurrence that was not written.

**D370** — `DELETE /recurring/{id}/` cancels and returns 200 with the
schedule. Nothing is deleted: a cancelled schedule is the only record of
where its transactions came from.

**D371** — Resuming is an endpoint, not a status field on an edit, because
it moves the cursor. An edit that could set the status would be an edit
that could silently deliver three months of rent.

**D372** — `today` is read from the body on a POST and the query string on
a GET, through one helper. Generation against the wrong day writes a
transaction into the wrong month.

**D373** — A command flag that cannot reach the work it schedules is
removed rather than documented.

**D374** — `api.errors.FIELD_ERRORS` is held to `Refused.__subclasses__()`
by a test. A refusal the handler does not know about answers 500.

---

## 8. Risk register

### Closed

Nothing. **R97** (no scheduler) is *implemented around* rather than
closed: catch-up makes it a timeliness limit instead of a correctness one,
and only a timer — Q4 — closes it.

### Unchanged

**R95** (the category list is not a superset — Phase E), **R97**, **R99**
(new categories start with no keyword rules — Phase E), **R100** (a
catch-up remainder; the cap and `more` exist now, the notice is Phase D),
**R101** (a rule reader and a goal's name — Phase F), **R102** (the client
idempotency-key namespace is not owner-scoped — D40 half-applied, out of
scope).

And from Release 1: R65, R67, R71, R76 (the notify half), R81, R92, R93.

---

## 9. Findings

### The cursor and the key are not the same safeguard

They stop the same duplicate, and only one of them survives a crash. For
most of this phase the suite could not tell them apart, which meant the
key — the thing the whole design was arranged around — was defended by
nothing. **Two mechanisms for one property need a test that isolates
each**, or the first one deleted will be the one nobody notices.

### Four breaks that passed were worth more than eleven that failed

The eleven confirmed what was already believed. The four found: a key
nothing tested, a guard pair neither half of which was observable, an
audit event invisible to a source-reading gate, and a 500 where a 400
belonged. A break that passes is the only signal that separates a test
from a decoration.

### The gates knew where the phase ended

I had planned the notification notice for Phase C. Three gates said no —
not by failing, but by existing: a template, a channel, a target and a
default all have to match the app's own files, and a channel needs a
settings switch. The phase boundary was already written down in the test
suite; I just had to read it.

---

## 10. What Phase D needs

The app. `features/recurring/` with both repositories and the mock
scenarios, the Finance hub's fifth row, the list and the form, the
unconfirmed marker and the Confirm action — and the notice, with its
template, its channel, its switch and its words in both languages.

Five coverage gates will fail until it is done, by design:
`sweep_coverage_test`, `form_defaults_test`, `mock_coverage_test`,
`broken_reads_test`, `seam_coverage_test`. Expect one or two overflows
from `screen_accessibility_test` on the first run; every stage that has
added a screen has had them.

Still the owner's: **Q7** (categories), **Q8** (`shopping` and `bills`),
**Q10** (a goal's name from speech), **Q11** (the cap — 60 is implemented
and is one constant), **Q12** / **Q4** (where this deploys).

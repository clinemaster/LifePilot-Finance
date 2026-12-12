# Release 1, Phase 2 — Stage 52: a beat says the process is alive, not that the work is moving

**Status: complete.** Risk **R87** closed — raised by Stage 44 against
itself, eight stages ago. A job could be `running` for ever, and the owner
could neither be told nor ask again.

---

## 1. Scope

R87, in Stage 44's own words:

> *"A heartbeat proves the process is alive, not that the handler is
> progressing. A handler wedged on a call with no timeout now beats for
> ever instead of being reclaimed. Bounding handler runtime is the fix and
> belongs to the handlers."*

The last sentence is half right. Stage 45 bounded the transcription
provider, and OCR's subprocess has a timeout — but the remaining
unbounded calls in every handler are **database calls**, which no handler
can time out from Python, and the queue still had no answer for *alive but
not getting anywhere*.

| | |
|---|---|
| `backend/jobs/queue.py` | `STALLED`, `OWN_FAILURES`, `end_unending()`, two comments this stage made false |
| `backend/jobs/management/commands/run_jobs.py` | calls it beside the reclaim |
| `src/lifepilot/refusals.py` | the sentence, in both languages |
| `tests/test_jobs.py` | `wedged()`, nine tests, `OWN_CODES` and its gate |

No migration. No Dart change.

---

## 2. The defect, measured

```
RECLAIMED 0
STATE running after running for seven days
MAY_BE_RETRIED False
STALE_AFTER 21600s  SILENT_AFTER 120s
```

`reclaim_stale` has two clauses, and a beating job matches neither at any
age: the silence clause wants a beat older than two minutes, and the
elapsed-time clause wants `heartbeat_at__isnull=True`. So a beat is
**immortality**.

And `may_be_retried` is false while a job is `running`, by a rule that is
right on its own terms — *a running job is already doing it, and a client
that cannot tell "already done" from "started again" will show the wrong
thing*. Put together with the above, the owner is told *still working on
it* for ever and the **ask again** button stays disabled.

That is Stage 18's defect — *the export answered "your copy is still being
prepared" for ever* — arriving through a door Stage 44 opened while
closing another.

### Is it reachable?

Yes, and not only through our own bugs. A handler blocked on a database
lock on PostgreSQL beats happily: the watchdog is a **separate thread**
with its own connection, and it reports the process, not the work. The
same is true of the first cloud provider written for the transcription or
drafting seam, where a request with no timeout is the default mistake.

---

## 3. The fix, and the decision inside it

`queue.end_unending()` fails a job that is **beating and past the longest
its kind may legitimately run**.

The decision worth stating is why it *fails* rather than re-queueing:

- `reclaim_stale`'s assumption is **the process is gone**. That is what
  makes running the work again safe.
- Here the process is demonstrably **not** gone — it is beating. A
  re-queue would put a second run beside a live one, which is Stage 43's
  defect in full: the provider billed twice, the second run writing the
  transcript, the first failing on a uniqueness constraint, and a failure
  reported for work that succeeded.

So the job stops at `failed` with `jobs.job.stalled`, `may_be_retried`
becomes true, and starting again is a person's decision — after whatever
was wedged has been dealt with.

The two sweeps' conditions are **disjoint** (beating-and-overdue against
silent-or-unreported-and-overdue), so they run in either order and no row
is ever taken by both. `run_jobs` calls both.

### A late result still wins

If the wedged handler eventually finishes, `_succeeded` writes its row
unconditionally and the job reads as succeeded. That was already true and
is now deliberate and tested, because the alternative is somebody's
transcript existing while the job that produced it says it failed — the
exact shape Stage 43 called the worst outcome. It is the opposite of
`touch`, which **is** conditional, because a late *beat* must not make a
settled job look like work in progress.

### The ceiling is the window

`stale_after(kind)` already means *the longest this kind may legitimately
run* — six hours for transcription against a 4.5-hour worst case (Stage
45's `timeout_for(MAX_DURATION_MS)`), twenty minutes for everything else.
Stage 44 demoted it to a fallback for rows with no beat; this makes it a
ceiling again for every row. What the beat buys is unchanged: **earlier**
reclaim of a dead worker, from six hours to two minutes.

Before relying on twenty minutes for the rest, I measured the one I was
unsure of — the export, which reads every row an account owns:

| | |
|---|---|
| measured | **0.28 s/MB** |
| a full 256 MB copy (`ARTEFACT_PLAINTEXT_BYTES`) | **~1.2 minutes** |
| the window it runs in | 20 minutes |

So no kind needed a new number, which is a better outcome than inventing
one.

---

## 4. The gates

Ten, each verified by reverting the fix it holds.

| Gate | Broken by | What it said |
|---|---|---|
| **a job that beats for ever is stopped** | `end_unending` matching nothing | *assert 0 == 1* |
| **…** | the window set to ten years | *assert 0 == 1* |
| **a stalled job is not queued again** | it re-queues instead of failing | *the work was started a second time* |
| **a silent overdue job is still reclaimed** | the beating clause dropped | the row was failed instead of re-queued |
| **each kind is judged by its own window** | one window for all kinds | *assert 0 == 1* |
| **a job inside its window is left alone** | `stale_after` returning 1 | the running job was stopped |
| **a late success still wins** | `_succeeded` made conditional | *assert 'failed' == 'succeeded'* |
| **a late beat changes nothing** | `touch` made unconditional | the stopped job came back to `running` |
| **the code is classified and worded** | `STALLED` dropped from the registry | the stale-entry half fired |
| **…** | the Kiswahili sentence emptied | *jobs.job.stalled has no sentence in sw* |

Plus the owner's side end to end: the payload reads `failed`,
`may_be_retried` true, a sentence in the language asked for, and
`POST /jobs/{id}/retry/` answers rather than refusing.

### Two existing gates objected, and they were right

I first put the queue's two codes into `CLASSIFIED`, and broke
`test_every_job_failure_is_classified` (*"CLASSIFIED names a raise that is
no longer there"*) and `test_the_retryable_half_is_the_small_one` (which
holds every retryable entry to naming the `except Exception` it came
from). Both are true of a handler's raise site and none of it is true of a
code written by a bulk `UPDATE`.

So the queue's codes got a table of their own, `OWN_CODES`, two inches
away, with `queue.OWN_FAILURES` as the registry that says it is complete —
in both directions, including the stale half the handlers' gate taught.

> **A table means one question.** Putting a second question in it is how
> the first one stops being answerable, and the gates that already read it
> are what notice.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2715 passed, 22 skipped** (2706 before: 9 new) |
| `flutter` | not run — no Dart changed |
| Migrations | none |
| Both languages | one new refusal, no placeholder (like its neighbours) |
| Line endings | LF, no doubled CR |

---

## 6. Architectural decisions

### D347 — A heartbeat buys earlier detection, not unlimited time

The window stays a ceiling for every row. A beat moves the *lower* bound
(two minutes instead of six hours for a dead worker) and must not move the
upper one.

### D348 — A live worker's job is failed, never re-queued

Re-queueing is only safe under the assumption that nothing else is running
the work. A beat is evidence against that assumption.

### D349 — A late result is kept

`_succeeded` is unconditional on purpose. Between *the work is recorded* and
*the row is tidy*, the work wins.

---

## 7. Findings

### Closing a risk can open one, and the register is where that shows

Stage 44 closed R86 by making a beat override the window — and raised R87
against itself in the same report, correctly, including the mechanism. It
then sat for eight stages while five other things were fixed. The entry
did its job: it was accurate, it named the cause, and it was there to be
picked up.

Worth contrasting with the last two stages, where the entries were
**wrong** (R90's `debugPrint` claim, R83's boundary). The difference is
what Stage 44 did and those did not: it described a mechanism it had just
built and measured, rather than one it had reasoned about.

### "Belongs to the handlers" was a way of not deciding

R87's own text said the fix *"belongs to the handlers"*, and each handler
duly bounded what it could. What no handler can bound is a database call,
and what no handler can see is that it has stopped progressing. The queue
is the only thing that knows how long a kind may take, so the ceiling
belonged here all along.

---

## 8. Outstanding

- A job stopped this way leaves the wedged worker **still wedged**. The
  row is honest and the owner can act, but the thread or process is not
  recovered — on the `thread` runner that is a thread lost until restart.
  Bounding a handler's own runtime from outside the process needs the
  deployment decision (Q4) and a runner that can kill work.
- `statement_timeout` is not set on the PostgreSQL connection, which is
  the cheapest real bound on the longest unbounded call in every handler.
  It belongs with the deployment settings rather than in a stage about the
  queue, and it is the first thing to reach for when Q4 is answered.
- R65, R67, R71, R76 (the notify half), R81, R92, R93 unchanged.

---

## 9. Decision log additions

D347 — a heartbeat buys earlier detection, not unlimited time.
D348 — a live worker's job is failed, never re-queued.
D349 — a late result is kept.

---

## 10. Risk register

### Closed

**R87** — a job whose handler is alive and getting nowhere is now stopped
at its kind's window, told to the owner in their language, and retryable
by hand. The beat still does what Stage 44 built it for.

### Added

Nothing. The two items in §8 are the existing deployment question (Q4).

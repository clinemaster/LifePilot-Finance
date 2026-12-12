# Release 1, Phase 2 — Stage 44: a running job says so

**Status: complete.** Risk **R86** closed — the half Stage 43 named and
deliberately did not attempt.

---

## 1. Scope

Stage 43 found that `reclaim_stale` inferred *"the process running this
is gone"* from elapsed time, measured what a wrong inference costs — a
second concurrent run, a transcription provider billed twice, and a
failure recorded for work that succeeded — and fixed it by making the
window generous enough per kind that the inference is safe.

It also said plainly what that cost: **a dead transcription now looks
alive for six hours**, and that the only thing which ends the guessing
is a heartbeat. This is the heartbeat.

---

## 2. What it is

One nullable column, `ProcessingJob.heartbeat_at`, and three pieces
around it:

| | |
|---|---|
| `queue.touch(job_id)` | says a job is still being worked on, **conditional** on the row still being `running` |
| `queue.beating(job_id)` | a context manager running a watchdog thread; `execute` wraps the handler call in it |
| `queue.reclaim_stale` | reads **silence first, elapsed time second** |

**Both halves of Stage 43's trade got better at once**, which is the
whole point of knowing rather than guessing:

| | Stage 43 | now |
|---|---|---|
| a transcription that is still running | safe only because the window is six hours | safe however long it runs |
| a transcription whose worker died | looks alive for six hours | reclaimed after two minutes of silence |

---

## 3. Why a thread, and what it is careful about

A handler is one long synchronous call — a `whisper` subprocess, an HTTP
request to a drafting provider — with no natural place to report
progress from. **That is the difficulty itself: the work that most needs
to say *"still here"* is the work least able to say it.** So something
else has to, and inside one process the only something else is a thread.

Three details carry the weight:

- **The first beat is one interval in.** A job that finishes in
  milliseconds — which is every job in this suite — writes nothing at
  all, so the watchdog costs a thread start and stop and no database
  traffic. `test_a_handler_that_finishes_quickly_beats_not_at_all` holds
  that, because a watchdog that wrote on entry would put a row update in
  front of 2,669 tests for no benefit.
- **The thread closes its own connection.** Django connections are
  per-thread; one left open leaks a connection per job and on SQLite
  holds the file.
- **`touch` is conditional on `running`.** A watchdog's last beat can
  land after the handler returned and the row settled. The same shape as
  `claim`, and for the same reason: it writes nothing rather than
  leaving a finished job looking like one in progress.

A failed beat is logged and does not stop the job. The handler is doing
the useful work, and a watchdog that killed it over a transient write
error would be worse than no watchdog.

---

## 4. Null means three things, and the fallback is Stage 43

`heartbeat_at` is null when the job is not running, **or** when it was
claimed by a worker from before this column existed, **or** when its
runner has no spare thread to beat from. A reader must not guess between
them, so `reclaim_stale` treats all three the same way: fall back to
`started_at` and the per-kind window.

That is why **the migration needs no backfill** and why a server running
it with jobs in flight behaves exactly as it did before, and better as
soon as those jobs settle. `HEARTBEAT_SECONDS = 0` turns the watchdog
off, and that is a return to Stage 43 rather than to the defect.

`claim` records the first beat, so a worker that dies *before* its
watchdog has beaten once is still recognisably silent in two minutes
rather than falling back to the long window.

---

## 5. A test that changed meaning

Four existing tests simulated a stranded job by backdating
`started_at`. Since `claim` now records a beat, that describes a job
that **started a while ago and is still being worked on** — so those
tests were asserting that a slow job gets taken away.

They use a `stranded(job, ago=…)` helper that backdates **both**
columns, which is what a dead worker actually leaves. The helper's
docstring says why, because the distinction is the column's whole
purpose: *when the work began* and *when the process last said it was
still doing it* are now different questions.

This is the second time in three stages that adding a fact made an
existing test's premise wrong rather than its assertion. Worth noticing:
a test that encodes *how* a state is reached will outlive the accuracy
of that route.

---

## 6. The gates

| Gate | Broken by | What it said |
|---|---|---|
| **`execute` is the one that beats** | the watchdog unplugged from `execute` | *execute did not beat while the handler worked* |
| **a job gone quiet is stale in minutes** | `reclaim_stale` ignoring silence | *assert 0 == 1*, with three other reclaim tests |
| **a beating job is never stale** | — | a day old, beating a second ago, left alone |
| **a row with no beat falls back to the window** | — | Stage 43's rule, kept as the floor |
| **the watchdog actually beats** | — | the real thread, a 0.02s interval, a 0.3s handler |
| **a quick handler beats not at all** | — | what makes it free for 2,669 tests |
| **a beat cannot resurrect a settled job** | — | `touch` returns False and writes nothing |
| **silence is several missed beats, not one** | — | the relation, not the number |

The first is the only one that would notice the watchdog being unplugged
from the one place it belongs. Everything else drives `beating` or
`heartbeat_at` directly, and would pass over a correct mechanism that
nobody calls — which is the shape Stage 40 got wrong and this file was
written to avoid repeating.

---

## 7. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2678 passed, 22 skipped** (2669 before: 9 new) |
| `flutter` | not run — no Dart file changed |
| Migrations | one, `jobs/0002_heartbeat`: one nullable column, no default, no backfill. `makemigrations --check` clean |
| Both languages | no new refusal |
| Line endings | LF, no doubled CR |

---

## 8. Architectural decisions

### D321 — A running job reports; a reclaim does not infer

Elapsed time is evidence about the work. Silence is evidence about the
worker, and only one of those is the question `reclaim_stale` asks.

### D322 — The first beat is one interval in

A job shorter than the interval is a job nobody would have mistaken for
dead, and making the common case free is what keeps the watchdog
uncontroversial.

### D323 — Null falls back to the previous rule, not to nothing

Three situations produce null and none of them can be told apart. The
per-kind window is the floor, which is also why no backfill is needed.

### D324 — A beat is conditional on the row still running

The same rule as `claim`: a write that could contradict a settled state
must be refused by the database rather than avoided by timing.

---

## 9. Findings

### Knowing is cheaper than guessing well

Stage 43 spent its effort choosing a number, and the honest answer was
that no number is right: six hours was safe against double-billing and
bad for recovery, twenty minutes the reverse. One nullable column and
thirty lines made the choice unnecessary. The lesson is not *heartbeats
are good* but:

> **When a safety margin is being tuned, the thing to add is usually a
> fact, not a better margin.**

### A mechanism and its wiring are two different tests

Seven of the eight gates here pass over a watchdog that nothing calls.
That is exactly how Stage 40 shipped a gate which was green while three
harnesses were broken, so this file has the wiring test and says in its
docstring that it is the only one that matters for that question.

---

## 10. Outstanding

- **A beat is per process, not per handler.** A watchdog cannot tell
  whether the handler is making progress or wedged on a socket with no
  timeout — it reports that the *process* is alive. A hung handler now
  looks healthy for ever, where before it was reclaimed at the window.
  That is a strictly new failure mode and a deliberate trade: a wedged
  handler is a bug to fix, and double-billing is a cost to avoid.
  Bounding a handler's own runtime is the next thing to want, and it
  belongs to the handlers rather than to the queue.
- The `inline` runner beats from a thread while the request is held, so
  a job long enough to beat is a request long enough to time out
  somewhere else first. That is Stage 1's own observation about `inline`
  and not new.
- R65, R67, R71, R76 (the notify half), R81, R83's second half
  unchanged.

---

## 11. Decision log additions

D321 — a running job reports; a reclaim does not infer.
D322 — the first beat is one interval in.
D323 — null falls back to the previous rule, not to nothing.
D324 — a beat is conditional on the row still running.

---

## 12. Risk register

### Closed

**R86** — a reclaim acts on a fact reported by the worker. The per-kind
windows from Stage 43 remain as the fallback for a row with no beat, so
nothing regressed for a queue that predates the column.

### Added

**R87** — a heartbeat proves the process is alive, not that the handler
is progressing. A handler wedged on a call with no timeout now beats for
ever instead of being reclaimed. Bounding handler runtime is the fix and
belongs to the handlers.

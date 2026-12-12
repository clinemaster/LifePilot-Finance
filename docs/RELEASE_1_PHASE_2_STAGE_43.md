# Release 1, Phase 2 — Stage 43: a reclaim window is a guess, and it was set for the wrong work

**Status: complete.** Risk **R86** raised and half closed. The product
paid a provider twice and then told the user it had failed.

---

## 1. How it was found

Stage 42's outstanding list named a candidate I had written down wrongly,
and checking it is what led here.

### First, a correction

I wrote that *"`files/{token}/` serves any feature file of the owner's,
so a token minted for a scan will fetch a recording's audio."* **That is
false.** A token is a signature over **one key**; it names one object and
cannot be pointed at another. What is generic is the *endpoint*, not the
capability.

The premise underneath was worth checking, though, because
`FileDownload` derives the owner **from the key** and then checks the key
against that owner — which is circular and always passes, leaving the
signature as the only authority. So: does anything sign a key a caller
chose? **No.** `ticket()` takes no key at all (it calls
`new_key(request.user.pk)` itself), and `url()` checks the key against
the **row's** owner. Three call sites, all signing something the server
generated or a row the caller already owns.

Two clean answers, one of them a correction to my own note. Then I went
looking somewhere costlier: the queue.

---

## 2. What was wrong

`queue.reclaim_stale` returns a long-`running` job to the queue on the
assumption that the process running it is gone. The window was one
number for every kind:

```python
#: Twenty minutes is longer than any handler should take …
STALE_AFTER_SECONDS = 20 * 60
```

**D72 permits a ninety-minute recording**, and a transcription provider —
a `whisper`-compatible CLI on a CPU — is routinely slower than realtime.
So for the longest input this product accepts, the comment's claim was
false, and a reclaim did not recover a dead worker. It started a
**second, concurrent run beside a live one.**

### Measured, not reasoned

A provider stub that re-enters the queue while the first worker is still
inside the call:

```
IN FLIGHT        state=running   transcripts=0     ← worker 1 inside the provider
RECLAIMED 1                                        ← the row goes back to queued
SECOND RUN       calls=2   transcripts=1           ← worker 2 runs it again, and writes
PROVIDER CALLS   2
IntegrityError: UNIQUE constraint failed: meetings_transcript.recording_id
JOB              state=queued  attempts=2  code='jobs.job.failed'
```

Four things, in order of how much they matter:

1. **The provider was called twice.** `transcribe_a_recording`'s own
   docstring says *"this matters more here than anywhere: a repeated
   transcription is a repeated bill"* — which is the directive's
   *"make expensive AI operations explicit and controllable by the
   user"*, and this was neither.
2. The first worker's write then hit `Transcript.recording`'s uniqueness
   constraint, so the job recorded `jobs.job.failed` — the *unexplained*
   code, for a bug rather than a refusal.
3. **The user is told their transcription failed while a perfectly good
   transcript exists**, because the second run wrote one.
4. The job is re-queued, so a third attempt follows. That one is
   harmless — the handler's guard sees the transcript and returns — so
   the system self-heals, having paid twice and lied once.

### Why the idempotency guards do not help

Every handler in this product claims idempotence and means it. The
transcription handler's guard is:

```python
if Transcript.objects.filter(recording=recording).exists():
    _set_state(recording, TranscriptionState.DONE)
    return
```

That is **check-then-act**, and its own docstring says what it is for:
*"A worker restarted mid-job leaves the row `running` and another worker
re-claims it."* **Sequential.** It protects a re-run that begins after
the first one ended, and says nothing about two that overlap — which is
precisely what a premature reclaim manufactures.

So the defect was not a missing guard. It was a window that created the
one situation the guards were never written for.

---

## 3. The fix, and the trade it chooses

`STALE_AFTER` gives each kind its own window, because the assumption is
only as good as the window: a kind handed ninety minutes of somebody's
audio cannot be judged by a clock set for OCR of one page.

| kind | window | why |
|---|---|---|
| transcription | 6 hours | ninety minutes of audio, at a provider allowed to be several times slower than realtime |
| minutes | 2 hours | reads the whole transcript |
| everything else | 20 minutes | OCR of one scan, a sweep, an export — work whose length this server controls |

**The two ways of being wrong are not equal, and that is the whole
argument.** Too long and a genuinely dead job looks alive until its
window passes, which a person can wait out and a retry fixes. Too short
and the product pays twice for the same minutes of audio and then
reports a failure for work that succeeded. One of those is recoverable.

`reclaim_stale(older_than=…)` still takes one number for every kind, for
an operator who has just restarted the workers and therefore **knows**
the answer rather than guessing it. That is what `--reclaim-only` is.

---

## 4. The gate

The two numbers lived in different modules and nothing related them,
which is how twenty minutes survived D72 by twenty-seven stages. So the
gate is the relation, not the value:

```python
assert queue.stale_after(Kind.TRANSCRIPTION) >= 3 * (storage.MAX_DURATION_MS / 1000)
```

Broken by restoring the single window, it says:

> *a transcription may be handed 90 minutes of audio and is given only
> 20 minutes to do it*

which is the sentence that was true for twenty-seven stages and that
nothing was in a position to say.

---

## 5. The gates

| Gate | Broken by | What it said |
|---|---|---|
| **a window exceeds the longest input that kind is handed** | one window for every kind | *…handed 90 minutes of audio and is given only 20 minutes* |
| **a reclaim does not start a second run beside a live one** | the same | *a transcription is not stale at 21 minutes* |
| **a transcription that really is gone is reclaimed** | — | the window is generous, not absent |
| **an operator can override every window** | — | `--reclaim-only` after a restart |
| **every classified window names a kind that exists** | — | the half that rots |

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2669 passed, 22 skipped** (2664 before: 5 new) |
| `flutter` | not run — no Dart file changed |
| Migrations | none — no column was added, which is also why R86 stays open |
| Both languages | no new refusal |
| Line endings | LF, no doubled CR |

---

## 7. Architectural decisions

### D318 — A reclaim window belongs to the kind, not to the queue

The question *"is anything still running this?"* has a different answer
for OCR of one page and for ninety minutes of audio.

### D319 — Where a window must be a guess, err toward paying once

A late job is a person waiting. A double run is a bill that cannot be
unpaid and a failure reported for work that succeeded.

### D320 — A constant that depends on a product rule is tied to it by a test

`STALE_AFTER` and `MAX_DURATION_MS` live in different modules and must
move together. The test is the only thing that can say so.

---

## 8. Findings

### Idempotent means two different things

Every handler here says *idempotent* and every one of them is — against
a **sequential** re-run. None is safe against two runs that overlap,
because each checks for its output before producing it, and between the
check and the write there is a provider call that takes minutes.

> **Check-then-act is idempotence against a restart, not against
> concurrency.**

That distinction is now written into the queue's own docstring, because
the handlers' docstrings all claim the weaker property in words that
sound like the stronger one. Nothing else in the product currently
creates the concurrent case — the conditional UPDATE in `claim` is
correct, and `reclaim_stale` was the only thing manufacturing it.

### A comment asserting a bound is a claim nothing checks

*"Twenty minutes is longer than any handler should take"* was written in
Stage 1, when the longest handler was OCR of one page and D72 did not
exist yet. Stage 1's own risk register even listed the window as R28 —
*"a user who asked for OCR waits up to 20 minutes for a retry"* — which
is the **other** direction of the same number, and nobody revisited it
when the recorder arrived with a ninety-minute ceiling six stages later.

This is the fifth stage running to find a rule that was true when
written and false later, and the shape is always the same: the rule and
the thing it depends on are in different files, and prose cannot hold a
relation between two numbers.

---

## 9. Outstanding

- **R86 stays open.** Six hours is a better guess, not an answer. What
  ends the guessing is a **heartbeat**: a running handler says so
  periodically, and a reclaim acts on silence rather than on elapsed
  time. That needs a column, a watchdog that can touch it while a
  handler is inside one long provider call, and a decision about the
  `inline` runner — which runs the handler synchronously and has no
  second thread to beat from. It is a stage of its own.
- A dead transcription now looks alive for up to six hours. A person
  cannot retry it by hand in that window, because `may_be_retried` is
  false for a `running` job. An operator can, with
  `run_jobs --reclaim-only`.
- The minutes handler has the same check-then-act shape and the same
  exposure, reduced by the same change. If a drafting provider is ever
  slower than two hours on one transcript, this returns.
- R65, R67, R71, R76 (the notify half), R81, R83's second half
  unchanged.

---

## 10. Decision log additions

D318 — a reclaim window belongs to the kind, not to the queue.
D319 — where a window must be a guess, err toward paying once.
D320 — a constant that depends on a product rule is tied to it by a test.

---

## 11. Risk register

### Closed

Nothing closed outright. The **defect** R86 describes is fixed: a
reclaim no longer starts a second run beside a live one for any input
the product permits.

### Added

**R86** — a reclaim window is an inference from elapsed time, not a
fact. Without a heartbeat, every value is a trade between paying twice
and waiting too long; this stage chose the second and wrote down why.

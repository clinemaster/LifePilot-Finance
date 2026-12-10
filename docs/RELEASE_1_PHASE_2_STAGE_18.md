# Release 1, Phase 2 — Stage 18: a job that cannot succeed says so

**Status: complete.** The queue was hoping on behalf of four features.

> A job that failed for a reason the server could name went back to
> `queued`, because it had attempts left. Every client reads `queued` as
> **still working on it**.

That is risk **R69**, raised by Stage 17's own report, and the export is
where it reads worst:

- `GET /account/export/` answers **409 `account.export.pending`** —
  *your copy is still being prepared* — for a job that failed because the
  server has no field keys;
- the app disables its "ask again" button while the copy is being
  prepared, which is correct behaviour for a copy that is being prepared;
- so the one control that would have cleared the state was unreachable
  **because** of the state.

A permanent spinner, and nothing in the product was lying on purpose.

---

## 1. The rule

> **A failure is retried only when its cause is unknown.**

`JobFailed` is now **final**. A coded refusal is a statement about the
*work* — no field key, a recording past the ninety-minute ceiling, a
transcript that is not there — and running the same handler again a minute
later changes none of them.

`JobInterrupted` is the retryable half, and it is deliberately the small
one: across all four handlers there are **three** of them, and all three
are the `except Exception` around a provider call, where nothing knows
what went wrong. The queue's own `except Exception` — a handler's bug —
keeps retrying for the same reason.

**A human retry is still allowed, and is the point.** `may_be_retried` is
true for a failed job, so somebody installs Tesseract, configures a key,
and asks again. What stopped is the machine pretending on its own.

`attempts` below `max_attempts` on a failed job is not a contradiction:
`attempts` says how many times it ran and `max_attempts` how many times it
*may*, and a job that has learnt it cannot succeed does not need to spend
the rest.

---

## 2. Every failure site, classified

Fourteen raise sites across four handlers, and the split came out of
reading them rather than being imposed:

| Cause | Sites | Retried? |
|---|---|---|
| No provider installed — Tesseract, a Whisper CLI, a drafter | 3 | **No.** Installing it and retrying *by hand* works; retrying in a minute does not |
| No field key, so the result cannot be kept (OCR text, a transcript, the export) | 3 | **No.** A plaintext fallback is the one thing D112, Stage 15 and Stage 17 forbid |
| A storage cap, measured once something opened the file | 2 | **No.** The file will be the same size next time |
| The subject is gone — audio never stored, no transcript, no segments | 3 | **No.** The endpoints refuse to queue these unless it was there, so it has been removed |
| `except Exception` around a provider call | **3** | **Yes.** Nobody knows what happened |

`tests/test_jobs.py::CLASSIFIED` is that table in the suite, with a
sentence per site, and `test_every_job_failure_is_classified` reads the
handlers and fails on:

- a raise site the table does not name;
- a site whose **class changed** without its reason being revisited;
- a table entry naming a raise that no longer exists.

Verified by drifting one site's class and by adding an unclassified one —
each fails exactly the gate that should catch it.

---

## 3. Files

| File | What |
|---|---|
| `backend/jobs/registry.py` | `JobFailed` is final and says why; `JobInterrupted` is new |
| `backend/jobs/queue.py` | `_failed(..., retry=)`; `execute` takes the answer from the exception's class, not from a judgement of its own |
| `backend/wallet/ocr.py`, `backend/meetings/{transcribe,draft}.py` | the three unexplained failures say so |
| `tests/test_jobs.py` | the classification gate, the table, and the policy tests rewritten around the pair |
| `tests/test_api_minutes.py` | a server that cannot draft says so at the first attempt — **this test used to assert the opposite** |
| `tests/test_export_privacy.py` | R69 where somebody meets it, and asking again once the server is fixed |
| `CLAUDE.md`, `docs/API_REFERENCE.md` | the rule, and what `queued` promises a client |

**No migration and no app change.** The queue's `state` column already had
`failed` in it; what changed is when a job earns it.

---

## 4. Architectural decisions

### D228 — A coded refusal is final; an unknown cause is retried

The alternative was a flag at each raise site (`JobFailed(code,
retry=False)`), which puts the decision in the hand of whoever is typing
and lets it be forgotten. Two classes make the question
**unavoidable at the raise**: you pick an exception, and the one you pick
is the answer.

Making `JobFailed` itself final — rather than adding `JobImpossible`
alongside it — was the sharper choice by one test: 11 of the 14 sites are
final, so the default now matches the common case, and a handler written
next year that raises `JobFailed` without thinking gets the **safe**
behaviour rather than the hopeful one.

### D229 — The queue does not classify; it asks

`execute` reads `failure.retry` and passes it on. It has no table of codes
and no idea what a missing Tesseract means, which is the same division the
refusal catalogue has always had: the handler states the shape, something
else decides what to do about it.

A code list in `jobs/` would have been a second copy of knowledge that
already lives at the raise site, and it would have drifted the first time
a feature added a refusal.

### D230 — `failed` with attempts to spare

The honest alternative was to set `attempts = max_attempts` so the numbers
agreed with the state. It was rejected because it **lies about history**:
`attempts` is a count of what happened, a client shows it, and a job that
ran once should say so. The state answers *will anything else happen*, and
those are two different questions.

### D231 — The three retryable failures keep their codes

An unexplained failure still carries `wallet.ocr.unreadable`,
`meetings.transcription.failed` or `meetings.minutes.failed`, because a
client has to be told something while the retries happen. The first of
those is badly named for what it now means — see R70.

---

## 5. Findings

### A test was asserting the defect, in its own words

`test_a_failure_with_attempts_left_still_reads_as_pending` said:

> *"Because it is. A job that failed and has retries left goes back to
> `queued` — there is no separate 'retrying' state — so the honest answer
> to 'are my minutes ready?' is still wait."*

It was right about the queue and wrong about the answer, and its docstring
even records the earlier correction that got it there: *"the first version
of the one below assumed a single failure was terminal, which is the
queue's behaviour misremembered."* Somebody checked the behaviour, found
the code did something else, and wrote the code's behaviour down as the
requirement.

**A test that explains why the current behaviour is correct is the hardest
kind of defect to find**, because the usual signal — a surprising
assertion — reads as a well-documented one. It is now two tests: a server
that cannot draft says so at once, and a drafter that broke for no known
reason still reads as pending. The property the old test was protecting
was real; it was attached to the wrong cause.

### The split fell out of the code, and that is the argument for it

I expected to be making a judgement call per site and found instead that
every retryable case was already marked in the source by its own shape:
`except Exception`. Eleven sites name a cause and three admit they cannot.
The rule — *retry only what you cannot explain* — is a description of what
the handlers were already doing, which is why it needed no site-by-site
negotiation.

### `wallet.ocr.unreadable` is a verdict on the file for a failure of the server

The `except Exception` around the reader raises
`wallet.ocr.unreadable` — *we could not read that scan* — for a cause
nobody has identified. The reader is told their document is the problem
when the truth is that something unknown went wrong, and now that the job
is retried they are told it twice.

Left alone deliberately: changing it means a new code and a new sentence
in two languages, and it is the kind of thing that should go in with the
next piece of wallet work rather than inside a stage about the queue
(**R70**).

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2605 passed, 22 skipped** — green after two failures, one of them a test that was asserting the defect |
| `flutter analyze` / `flutter test` | **not run and not needed** — no Dart changed, and no payload field changed shape |
| Migrations | none |
| Both languages | no new codes |
| Gates verified by breaking them | two, each failing exactly the assertion that should catch it |

---

## 7. Outstanding

- **A retryable failure still needs a worker.** It waits at `queued`, and
  on the `inline` runner nothing picks it up until the next request for
  that work re-submits it. That is the documented shape of `inline` and
  the reason `queue.submit` is public; a deployment that wants automatic
  retries runs `run_jobs --forever`, which Q4 is still blocking.
- **`wallet.ocr.unreadable` blames the file** for an unexplained failure
  (**R70**).
- Nothing was done about **how long** a retry waits. There is no backoff:
  a worker that picks a job straight back up tries it again immediately.
  Harmless with three attempts and a human-triggered queue, and it is the
  next thing to look at if a provider is ever flaky in production.

---

## 8. Decision log additions

D228 — a coded refusal is final; an unknown cause is retried.
D229 — the queue does not classify a failure, it asks the exception.
D230 — `failed` with attempts to spare: the state and the count answer
different questions.
D231 — the three retryable failures keep their codes.

---

## 9. Risk register

### Closed

**R69** — a job that cannot succeed ends `failed` at the first attempt, so
`queued` means something is still going to happen and a client can trust
it. The export's permanent *still being prepared* is gone, and the "ask
again" button is reachable the moment the server admits it failed.

### Added

| | What | Why it is not fixed here |
|---|---|---|
| **R70** | `wallet.ocr.unreadable` is raised for an unexplained failure, so a reader is told their scan is unreadable when nothing established that | A new code and a sentence in two languages, which belongs with the next piece of wallet work rather than inside a stage about the queue. Now visible rather than buried: it is named in `CLASSIFIED`, beside the raise it describes |

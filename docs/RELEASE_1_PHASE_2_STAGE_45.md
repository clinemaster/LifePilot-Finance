# Release 1, Phase 2 — Stage 45: the longest recording could not be transcribed by anything

**Status: complete.** Risk **R88**, and the loose end Stage 43 left in
its own fix.

---

## 1. How it was found

Stage 44 raised **R87**: a heartbeat proves the process is alive, not
that the handler is progressing, so a handler wedged on a call with no
timeout now beats for ever. The fix for that belongs to the handlers, so
I went to check whether any provider call lacked a timeout.

**Both subprocess call sites already had one** — `wallet/ocr.py` and
`meetings/transcribe.py` each pass `timeout=TIMEOUT_SECONDS`, and OCR's
sixty seconds is for one image of at most fifty megapixels, since a PDF
takes the text-extraction path and never reaches Tesseract. R87 has no
instance today.

Then I applied Stage 43's own lesson one layer down — *is the number big
enough for what the product permits?* — and the transcription timeout's
comment answered before I had to measure anything.

---

## 2. What was wrong

```python
#: Whisper on CPU runs slower than real time — a few times the audio's own
#: length is ordinary — so this is generous where OCR's sixty seconds is
#: not. Twenty minutes of wall clock for up to ninety minutes of audio
#: assumes a machine with some acceleration; …
TIMEOUT_SECONDS = 20 * 60
```

Two sentences that cannot both be lived with. The first says CPU
transcription takes *a few times the audio's length*; the second gives
ninety minutes of audio twenty minutes of wall clock and resolves the
contradiction by **assuming a GPU** — on a product whose hosting
question (Q4) is still open and whose documented default is a home
server.

The arithmetic settles it without benchmarking anything:

```
longest permitted audio:   5400 s   (D72)
budget the provider got:   1200 s
                           0.22 x realtime
```

**A transcriber has to read the audio at least once, so 1.0× is the
floor for any implementation there could be.** The longest recording this
product accepts could not be transcribed by anything, on any machine,
and the person who waited got `meetings.transcription.timeout` — a
refusal that reads like a machine problem and was a product one.

### What I could not measure, and said so

Stages 41 and 43 measured their defects. This one I cannot: there is no
`whisper` binary here, and benchmarking a model is hours of work that
would tell me what the ratio already does. So the evidence is the
arithmetic and the comment's own admission, and the test is written as a
**ratio** rather than a duration for exactly that reason.

---

## 3. The fix

A constant was always the wrong shape. The work is proportional to the
input, and the input ranges from a ten-second voice note to ninety
minutes, so:

```python
timeout_for(duration_ms) = max(TIMEOUT_FLOOR_SECONDS, duration × REALTIME_FACTOR)
```

| | |
|---|---|
| `REALTIME_FACTOR = 3` | what a CPU actually needs, by the file's own comment |
| `TIMEOUT_FLOOR_SECONDS = 5 × 60` | the model loading and the container being demuxed, before any audio is looked at — so a short recording is not killed during startup |
| a 90-minute meeting | **4h30m** |
| a 10-second note | **5 minutes**, which is the point: a short recording still fails fast |

**The provider measures the file it is holding.** Not the row, not the
client: `meetings/audio.py`'s reader, on the temporary file `listen` has
just written for the subprocess. That is Stage 16's rule applied where it
had not been — the provider needs nobody's word about bytes it is
holding — and it meant no change to the seam's Protocol and no test fake
to update.

**An unmeasurable container gets the ceiling's budget, not the floor's.**
A file that does not say how long it is may still be ninety minutes; the
byte cap does not bound it, which is Stage 16's whole finding. Being
generous to a file nobody can measure costs a worker that is already
reclaimable. Being stingy kills work that was going to succeed.

---

## 4. Three numbers, three modules, one ordering

The real finding is not the constant. It is that whether a recording
this product accepts can actually be processed depends on three numbers
that live in three places and had nothing relating them:

```
storage.MAX_DURATION_MS      90 min    what the product accepts
transcribe.timeout_for()     4h30m     how long the work may take
queue.stale_after(kind)      6h        when the queue assumes death
```

They must be **ordered**, and both adjacent pairs have now been found
inconsistent in consecutive stages — Stage 43 the second and third,
Stage 45 the first and second. The ordering is held as a test:

> *a transcription may take 16200s and the queue reclaims it after
> 21600s*

If that inverted, a transcription still inside its own budget would be
reclaimed and run a second time, which is Stage 43's defect arriving
from the other direction.

---

## 5. The gates

| Gate | Broken by | What it said |
|---|---|---|
| **the longest recording can be transcribed** | the constant restored | *5400s of audio is given 1200s, which is 0.22x realtime — below the floor for any transcriber, since one has to read the audio once* |
| **a short recording still fails fast** | the same | *assert 1200 == 300* |
| **the provider measures the file it is given** | — | the wiring: `timeout_for` can be right and called by nobody |
| **an unmeasurable file gets the ceiling's budget** | — | null is the ceiling, not the floor |
| **a handler gives up before the queue gives up on it** | — | the ordering, across three modules |

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2683 passed, 22 skipped** (2678 before: 5 new) |
| `flutter` | not run — no Dart file changed |
| Migrations | none |
| Both languages | no new refusal — `meetings.transcription.timeout` already existed and is now reachable only when something is genuinely wrong |
| Line endings | LF, no doubled CR |

---

## 7. Architectural decisions

### D325 — A provider's budget is proportional to its input

A constant has to be wrong at one end or the other for work whose size
the user chooses.

### D326 — The provider measures what it is holding

Stage 16's rule, applied to the budget rather than to the ceiling. The
provider has the file; it needs nobody's word.

### D327 — An unmeasurable input gets the ceiling's budget

The two ways of being wrong are not equal: generosity costs a
reclaimable worker, stinginess kills work that would have succeeded.

### D328 — A handler gives up before the queue gives up on it

Otherwise the queue starts a second run while the first is still inside
its own timeout.

---

## 8. Findings

### The comment had already made the argument against itself

*"A few times the audio's own length is ordinary"* and *"twenty minutes
for up to ninety minutes assumes acceleration"* are four lines apart in
the same docstring. Nothing was hidden; the contradiction was written
down, carefully, by somebody who had thought about it — and then the
number was chosen anyway and nothing could reconcile them.

> **A docstring that states its own assumption is a defect waiting for
> somebody to check the assumption.**

This is the sixth stage running to find a rule that was true when
written or never true, and the shape is identical every time: two facts
in different files, prose holding the relation, and prose cannot fail.

### A risk can have no instances and still be worth raising

R87 said *a handler with no timeout beats for ever*. Checking it found
every call site already guarded — and the check is what put the timeout
values in front of me. The register earned its keep by sending me
somewhere I would not otherwise have looked, which is a different kind
of value from naming a defect.

---

## 9. Outstanding

- **R87 remains open with no instance.** Every provider today is a
  subprocess with a timeout or in-process. The first HTTP provider —
  which is R5/R13, the oldest open question in this product — will need
  one, and a gate asserting that no network call runs without a timeout
  is worth writing *with* that provider rather than against an empty
  set.
- `REALTIME_FACTOR = 3` is a judgement about hardware nobody has chosen
  yet. If Q4 lands on a machine without acceleration, a ninety-minute
  meeting will take four hours of wall clock and the person is told only
  that it is *still working*. Reporting progress mid-transcription is
  not possible through a subprocess that prints at the end.
- The minutes drafter has no timeout because it is in-process and
  extractive. A drafting provider that is an HTTP call inherits R87.
- R65, R67, R71, R76 (the notify half), R81, R83's second half
  unchanged.

---

## 10. Decision log additions

D325 — a provider's budget is proportional to its input.
D326 — the provider measures what it is holding.
D327 — an unmeasurable input gets the ceiling's budget.
D328 — a handler gives up before the queue gives up on it.

---

## 11. Risk register

### Closed

**R88** — the budget a transcription provider is given scales with the
audio, so every recording D72 permits has time to be transcribed, and
the ordering against the queue's reclaim window is held by a test.

### Added

None.

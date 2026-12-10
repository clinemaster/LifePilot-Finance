# Release 1, Phase 2 — Stage 22: three things the product got wrong about itself

**Status: complete.** The register's small change, and one of them was
not small.

Twenty-one stages in, the open register holds mostly product decisions
and accepted costs. What was left that the product could fix itself were
three places where it **said the wrong thing, or nothing at all**:

| | |
|---|---|
| **R70** | A failed reading told the owner their scan could not be read, whatever had actually gone wrong |
| **R57** | A capture shorter than a second was thrown away in silence |
| **R46** | The wallet's error state could not be reached in a build with no backend |

---

## 1. R70 was four defects wearing one sentence

`OcrState.FAILED` has **four** causes:

| Cause | The job's code | What the owner was told |
|---|---|---|
| No Tesseract installed | `wallet.ocr.unavailable` | *"This document could not be read."* |
| The file is past a storage cap | the storage code | *"This document could not be read."* |
| No field key, so text cannot be kept | `wallet.ocr.unstorable` | *"This document could not be read."* |
| Something unexplained | `wallet.ocr.unreadable` | *"This document could not be read."* |

Three of those are the **server's** problem and one of them is an
operator's to fix within the hour. The job recorded which; the endpoint
threw that away and substituted a verdict on somebody's scan.

The fix is the shape this codebase already uses twice —
`GET /recordings/{id}/transcript/` and `GET /account/export/` both answer
*"the job failed, carrying its own failure code"*. Now so does
`GET /documents/{id}/files/{id}/ocr/`.

And the fallback sentence stopped blaming the file:

> *"We could not finish reading that scan. You can ask again."*

It keeps the invitation, because an unknown cause is exactly the one
Stage 18 decided to retry.

---

## 2. R57: a tap that read as not registering

Record and stop inside the same second: no row, no file, no error — and
**no word**. The clock showed 0:00 and the screen went back to its
starting state, which on a screen whose whole job is capturing something
reads as a tap that did not register.

`CaptureProgress.capturedNothing` is a flag, not a sentence: a domain
object holding English would be a second copy of the catalogue, so the
screen words it. It is deliberately **not** `error` — nothing failed, and
`hasFailed` must stay false so the screen does not offer a retry for a
decision somebody made.

---

## 3. R46, and what it turned out to be

The wallet gained `MockWalletScenario.loadingFails`, so the one list in
the product that nobody could see fail — in the module holding somebody's
NIDA number, their scans and their share links — now fails on demand from
Review controls.

Then counting the others:

> **Two of twelve mock repositories can fail a read.** Notes (Stage 7) and
> now the wallet. Ten cannot: meetings, the account, the assistant, voice,
> notifications, transactions, budgets, savings, reports and the dashboard.

`CLAUDE.md` said *"`MockNotesScenario.loadingFails` is that, and the
wallet still lacks it (R46)"*, which reads as one module behind. It was
ten. The sentence is corrected and the real size is registered as
**R72** rather than quietly fixed in a stage nobody scoped for it.

---

## 4. The acceptance gate

| Gate | Where it is held |
|---|---|
| **A failed reading says which of four things happened** | `test_api_ocr.py`: no provider → `wallet.ocr.unavailable`; no key → `wallet.ocr.unstorable`; unknown → `wallet.ocr.unreadable` with *ask again* |
| **And specifically not the scan's fault** | the same test asserts the word *scan* is absent from the server-side sentences |
| **A discarded capture says so** | `recorder_test.dart`, both ways: empty sets the flag, and a real capture does **not** |
| **The wallet's error state is reachable** | `wallet_screens_test.dart` pumps the scenario and finds the error title *and* its retry |

---

## 5. Files

| File | What |
|---|---|
| `backend/api/documents.py` | `_why_reading_failed` — the job's code, not a verdict |
| `src/lifepilot/refusals.py` | the fallback sentence stops calling the scan unreadable |
| `tests/test_api_ocr.py` | three causes, three answers; **one test rewritten** |
| `mobile/.../providers/recorder.dart` | `capturedNothing` |
| `mobile/.../screens/recorder_screen.dart` | the sentence, on the listener that already existed |
| `mobile/.../mock_wallet_repository.dart` | `loadingFails`, on the two reads |
| `mobile/.../settings_screen.dart` | the Review-controls label |
| `l10n/app_{en,sw}.arb` | two strings, both languages |
| `mobile/test/{meetings/recorder_test,wallet/wallet_screens_test}.dart` | the three cases |
| `CLAUDE.md` | the corrected claim about error states |

---

## 6. Architectural decisions

### D243 — A state with four causes reports the cause, not the state

`OcrState.FAILED` is a column and `failure_code` is the reason. An
endpoint that reads the first and invents a sentence for it is throwing
away the only part a reader can act on.

Generalisable, and worth checking the next time a feature has a `failed`
state: *does anything downstream know why?*

### D244 — A discarded capture is a notice, not an error

`error` means a request failed and `hasFailed` offers a retry. A capture
that held nothing is neither: there is nothing to retry and nothing went
wrong. A third thing needed a third field.

### D245 — A read-failure scenario belongs on the reads only

`loadingFails` breaks `documents()` and `byId` and nothing else. A mock
that refused *everything* would be a demo nobody can use, where the point
is a demo in which one screen can be looked at properly.

---

## 7. Findings

### R70 was registered as a wording problem and was a routing problem

Stage 18 wrote it down as *"`wallet.ocr.unreadable` is raised for an
unexplained failure, so a reader is told their scan is unreadable when
nothing established that"* — true, and about one raise site. Reading the
endpoint showed the same sentence being served for **three other causes**
that each had an honest code sitting on the job row.

A risk written from the raise site missed what the read site was doing
with it. Worth remembering: *follow a code to where somebody reads it*,
not only to where it is raised.

### R46 was one twelfth of itself

Fixing the wallet took twenty minutes. Counting the other mocks took two,
and found that ten of them cannot fail a read — so the rule
`CLAUDE.md` states as settled practice is honoured by two modules out of
twelve.

The honest move was to register the size (**R72**) rather than either fix
ten modules inside a stage scoped for one, or leave the file claiming the
gap was closed.

### A sentence in the project's own guide was wrong

Not the first time this has happened (Stage 16 corrected five places about
an allowance figure, Stage 17 corrected what the export actually holds),
and the pattern is the same each time: a sentence that was true when
written and became a claim about the present. Both earlier cases were
caught by writing a test that read the thing being described.

---

## 8. Acceptance checks

| Check | Result |
|---|---|
| `pytest` | **2609 passed, 22 skipped** |
| `flutter analyze` | **0 issues** |
| `flutter test --exclude-tags golden` | **2370 passed** (2368 before) |
| Both languages | two new strings, no dead keys, `l10n_missing.json` empty |
| Migrations | none |

---

## 9. Outstanding

- **R72**: ten mock repositories cannot fail a read, so ten error states
  are unreachable in a build without a backend.
- **R64** is still open and still wants a design decision: a storage meter
  on the recorder screen needs somewhere to go that does not crowd it.
- **R63** is untouched: `usage()` sits on the wallet's repository though
  the figure is the account's. Placement, not behaviour — and moving it
  touches an interface and two implementations for no change a user can
  see, which is a tidying stage rather than this one.

---

## 10. Decision log additions

D243 — a state with four causes reports the cause, not the state.
D244 — a discarded capture is a notice, not an error.
D245 — a read-failure scenario belongs on the reads only.

---

## 11. Risk register

### Closed

**R70** — a failed reading reports the job's own code, and the fallback
sentence no longer calls somebody's scan unreadable.
**R57** — a capture too short to keep says so.
**R46** — the wallet's list failure is reachable from Review controls.

### Verified rather than closed

**R38** — *the dashboard overflows at 2.0× text in two shared widgets.*
Stage 13 fixed two dashboard rows for R54 and added the sweep that should
have found them; the dashboard sweep has passed at 1.0×, 1.3× and 2.0×
across three phone sizes in every run since. R38 and R54 were the same
defect described twice, and it is closed.

**R65** — *a full Flutter run can lose a test file to a dying isolate.*
Not reproducible: tried deliberately in Stage 19 and in every full run
since, all green at default concurrency. Left open rather than closed,
because one green run does not disprove a flake and six do not either.

### Added

| | What | Why it is not fixed here |
|---|---|---|
| **R72** | Ten of twelve mock repositories cannot fail a read, so ten screens' error states cannot be reached in a build with no backend — the rule `CLAUDE.md` states as practice is honoured by two | Ten modules, each wanting a scenario, a label in two languages and a test. That is its own stage, and it should be scoped as one rather than smuggled into a stage about three unrelated defects |

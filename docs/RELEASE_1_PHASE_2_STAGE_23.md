# Release 1, Phase 2 — Stage 23: one switch, nine error states

**Status: complete.** The rule the project states as practice, made true.

> `CLAUDE.md`: *a mock needs a scenario for every state a screen can show,
> including the ones a working server never produces.*

Every list in this app has an error state — a title, a sentence and a
*try again*. In a build with no backend, **three of twelve** mock
repositories could produce one: notes (Stage 7), meetings, and the wallet
(Stage 22).

Nine could not. Nine screens shipped an error state nobody had looked at.

That is risk **R72**, which this stage closes — and which Stage 22 got
wrong in a way worth recording.

---

## 1. Stage 22 said ten, and it was nine

Stage 22 counted by grepping each mock for `ApiUnreachable`, found it in
two files, and wrote *"ten cannot"* — in the report, in the risk entry and
in `CLAUDE.md`, with meetings named first among the ten.

Meetings **could** fail a read. `MockMeetingsScenario.loadingFails` has
existed since Stage 9; it throws `MeetingsUnavailable`, not
`ApiUnreachable`, so the probe missed it.

The right numbers are **three could, nine could not**. The probe measured
*which exception a mock throws* when the question was *can a read fail at
all* — and a wrong probe is worse than no probe, because it produces a
number somebody writes into three documents.

Both the sentence in `CLAUDE.md` and the figure here are corrected. The
general lesson is the one Stage 20 learned about following a code to where
it is *read*: **measure the property you mean, not the one that is easy to
grep.**

---

## 2. One switch, not nine scenarios

Nine per-module scenario members would have been nine copies of one idea,
eighteen translated labels, and nine chances to forget the tenth module.

*The read failed* is the **same** state everywhere, with the same cause —
no connection. So it is one row in Review controls, **Break every read**,
and every mock takes a `readsFail` callback:

```dart
if (readsFail()) throw const ApiUnreachable();
```

**A callback, not a watched provider.** The mocks hold their seeded data
in memory, and `ref.watch` in a repository provider would rebuild one on
every flip — throwing away the meeting somebody was looking at. The same
reason `MockMeetingsScenarioController.select` hands its scenario to the
instance. The honest cost: a screen already on display keeps what it
loaded, and fails on the next load. Which is also what a flaky connection
does.

### Two scenarios were removed, one was kept

| | |
|---|---|
| `MockNotesScenario.loadingFails` | **removed** — it threw `ApiUnreachable`, exactly what the switch throws |
| `MockWalletScenario.loadingFails` | **removed** — added one stage ago, for the same state, from one more place |
| `MockMeetingsScenario.loadingFails` | **kept** — it throws `MeetingsUnavailable` with the server's own sentence, which is a *different* state: a refusal, not an absence |

Removing the wallet's one stage after adding it is the right outcome of
this one: Stage 22 fixed the instance, and this stage replaced the
mechanism. Keeping it would have left two ways to produce one state in two
of twelve modules, which is the duplication Stage 20 spent a whole stage
removing from the API.

---

## 3. The acceptance gate

`test/core/broken_reads_test.dart`, three assertions, all three of them
gates:

| | |
|---|---|
| **Every mock takes the switch, or says why not** | A thirteenth mock added without it fails the build. Three are exempt — sign-in, the assistant, dictation — each one operation whose failure is already a reachable state of its own screen, each with its reason in the table |
| **Every mock that takes it actually asks it** | Taking the parameter and never calling it would satisfy the first assertion and reach nothing. This is the one that caught a real mistake: a `git checkout --` meant to undo an experiment reverted the whole stage's change to the dashboard mock, and this assertion is what noticed |
| **The exemptions still exist** | An exemption naming a renamed file is an exemption nobody reads |

And one behaviour case, because a gate over source proves the plumbing and
not the screen: `transactions_screen_test.dart` flips the switch and finds
the error state and its retry — on a screen that has had that state since
Phase 05 and could never show it.

---

## 4. Files

| | |
|---|---|
| `core/review/broken_reads.dart` | **new** — the switch, the provider, and `readsWork` |
| eight mocks: transactions, budgets, savings, reports, dashboard, account, meetings, notes, wallet | `readsFail`, guarding the reads |
| seven repository providers | hand the switch over with `ref.read` in a closure |
| `settings_screen.dart` | one row, and two labels removed with their scenarios |
| `l10n/app_{en,sw}.arb` | two strings added, two removed, both languages |
| `test/core/broken_reads_test.dart` | **new**, the gate |
| four harnesses and three tests | the switch instead of the removed scenarios |
| `CLAUDE.md` | the corrected count, and the mechanism |

---

## 5. Architectural decisions

### D246 — One switch for a state every module shares

Per-module scenarios stay for what is per-module. A state produced by the
same cause everywhere gets one control, named once, translated once.

### D247 — The mock asks at the moment of the read

A callback rather than a field or a watched provider, so the answer can
change without the repository being rebuilt. `now` has worked this way
since Phase 03 for the same reason.

### D248 — The gate checks that the switch is asked, not only accepted

Two assertions rather than one, because "takes the parameter" is the easy
half and "actually throws" is the half that makes a screen reachable.

---

## 6. Findings

### A wrong probe produced a number three documents repeated

Covered in §1. The correction cost nothing; the number had already been
written into a report, a risk entry and `CLAUDE.md`.

### The gate caught me reverting my own work

Proving the gate bites meant removing one mock's guard, running the test,
and restoring the file with `git checkout --`. That file was *uncommitted
work from this stage*, so the checkout reverted all of it — the field, the
parameter and the import — and left the switch silently absent from the
dashboard.

The gate failed on the next run and said which mock and why. Worth noting
as a working habit rather than a defect: **`git checkout --` on
uncommitted work is a destructive command**, and the reason it cost two
minutes instead of a stage is that something was watching.

### The dead-key gate caught a step that silently did not happen

The script that added the Review-controls row aborted part way — on an
unrelated JSON error, after writing the strings and before editing the
screen — and I did not notice, because everything it was supposed to do
*looked* done: the strings were in both ARBs, the analyzer was clean, and
the whole module's tests passed.

What noticed was `test/l10n/translations_test.dart`: two keys nothing
reads. The switch had no row in Review controls at all, which is to say
the stage's one user-facing control was missing from a stage that was
otherwise finished.

Second time in three stages that the dead-key rule has earned its keep,
and the first time it caught *an absence of work* rather than a leftover.

### Mechanically editing twelve files needs the analyzer between each step

Four of the eight mocks have constructor shapes the first script did not
expect — initializer lists, a factory with a private constructor,
multi-line parameter lists — and it inserted a field into the middle of an
initializer list and a guard into the middle of a parameter list. All of
it was caught by `flutter analyze` within seconds, and none of it would
have been caught by reading the script.

---

## 7. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **0 issues** |
| `flutter test --exclude-tags golden` | **2374 passed** (2370 before) |
| `pytest` | **not run and not needed** — nothing under `backend/`, `src/` or `tests/` changed |
| Both languages | two strings added, two removed, no dead keys, `l10n_missing.json` empty |
| The gate | verified by removing one mock's guard |

---

## 8. Outstanding

- **The switch takes effect on the next load.** A screen already showing
  data keeps it. Documented in `broken_reads.dart`, and it is what a real
  connection does.
- **Nine error states are now reachable and have not all been looked at.**
  That is the point of the switch rather than a gap in it: somebody can
  now walk the app with it on, which nobody could do before this stage.
- **R63** and **R64** remain, both small and both unchanged.

---

## 9. Decision log additions

D246 — one switch for a state every module shares.
D247 — the mock asks at the moment of the read.
D248 — the gate checks that the switch is asked, not only accepted.

---

## 10. Risk register

### Closed

**R72** — every mock can be made to fail a read from one switch in Review
controls, and a gate fails the build on a mock that cannot.

### Corrected

**R72's figure.** Stage 22 recorded *ten of twelve*; it was nine, because
meetings had a read-failure scenario the probe did not see. Corrected in
`CLAUDE.md` and here.

### Added

None.

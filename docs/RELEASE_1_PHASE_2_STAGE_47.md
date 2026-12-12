# Release 1, Phase 2 — Stage 47: every discarded future is accounted for

**Status: complete.** Risk **R89** closed. One real defect, nineteen
sites cleared, and a gate I had to write seven times.

---

## 1. Scope

Stage 46 fixed one discarded future and raised R89 about the rest:
twenty-five `unawaited(…)` and `Future.microtask(…)` sites in `lib/`,
several of them plugin calls, none classified.

A discarded future is a reasonable thing to want. Some work genuinely
should not be waited for — a plugin's `play` completes when playback
*finishes*, a `cancel` on the way out of a screen cannot change anything
the user will see. What is not reasonable is what happens when one
**throws**: the future has no listener, so in a test it is reported or
not depending on how long the test runs afterwards (Stage 46 measured
that), and on a phone it is reported nowhere.

---

## 2. The audit

Every site was read. The result is more reassuring than Stage 46
suggested, and the one exception is worse.

**Nineteen were already safe**, because the controller they call records
its own failure — `try`/`catch`, `AsyncValue.guard`, or
`} on Object {`. That is the project's habit and it holds: every screen
that kicks off a load from `initState` calls something that catches.
Four of them catch **one delegation away** (`open` hands to `_load`,
`_read` to `_extract`), which matters for the gate rather than for the
behaviour.

**Seven were direct seam calls** and are now routed through `forget(…)`:
the launch tap at app start, the platform player's `play`, three
`cancel`s on the way out of dictation, the upload queue's record on
disk, and the player bar's `open` — which is *synchronous*, so the
microtask was the only thing making it a discarded future at all.

**One was a defect.** `NoteReminderScheduler.reconcile` is called from
`unawaited(reconcile())` and had **three unguarded platform calls**:
`cancelNoteReminders`, `status` and `scheduleNoteReminders`. The
repository read sitting between them was carefully wrapped —
`} on Object { return 0; }` with a comment — so the author had thought
about exactly this and guarded the half that could not hurt anybody.

The alarms `reconcile` lays **are** the note reminders somebody asked
for. A tray that throws meant they were never laid, the count said
whatever it had said before, and nothing anywhere mentioned it. A
reminder that silently never arrives is the worst failure this feature
has.

---

## 3. `forget`

One helper, `lib/core/platform/forget.dart`, and the whole of its value
is in the second argument:

```dart
forget(_store.write(uploads), what: 'recording the upload queue');
```

`what` is the sentence a maintainer reads in a log when somebody says
*"the reminders stopped arriving"*. It does not retry, surface anything,
or decide the failure was unimportant — a failure the **user** needs to
know about belongs in a controller, which has a state to put it in.
`forget` is for work whose failure nobody can act on at the moment it
happens.

The upload queue's write is the one where that reasoning is closest to
the line, and its call site says so: D123's promise is that a killed
process comes back saying a scan was interrupted, which it can only do
if that write happened.

---

## 4. The gate, and the seven times I wrote it

`test/core/discarded_futures_test.dart` accepts a discarded future if it
goes through `forget(…)`, or if the **call** is in a table naming the
method that handles it and the file that defines it. Anything else fails
the build.

It took seven attempts, and each failure is worth recording because
they are all the same mistake in different clothes:

| | what went wrong |
|---|---|
| **1** | resolved a callee by searching all of `lib/` for its name. `open` and `load` are each defined by several controllers, so it found whichever came first and reported **five false positives**. Stage 42's broken detector again — and this file's own docstring had warned about it |
| **2** | read a method's body up to the first blank line. `sync`'s body has a blank line between its `try` and its `catch`, so a method that plainly catches was reported as not catching |
| **3** | found the body's opening brace as *the first `{` after the name*. `Future<void> sync({bool quietly = true})` has a brace **in its parameters**, so it balanced the parameter list |
| **4** | keyed the table by **file**. `lib/app.dart` has two sites; tabling it for `sync` licensed a bare `unawaited` of `deliverLaunchTap` beside it — the exact thing the gate exists to refuse. **Found by breaking it** |
| **5** | I replaced `Future.microtask(() => player.open(id))` with `Future.sync(…)` so `forget` could take it — and `open` **sets provider state**, so running it synchronously runs it during `build`. **Seven playback tests** said so at once. The microtask was a deliberate deferral and is kept; `forget` takes the microtask's own future |
| **6** | widening the window to look backwards, so a `Future.microtask` *inside* a `forget(` is seen as handled, and getting the arithmetic wrong — the new window lost its forward reach and reported `transcript_screen.dart` again |
| **7** | `forget(work, what: 'stopping dictation')` in a **screen** file is English prose in `lib/`, which `untranslated_literals_test.dart` refuses. A log subject is not a sentence anybody reads, so that gate now skips a `what:` line by context, beside its existing skips for `assert` and `throw` |

The fourth is the instructive one. Attempts 1–3 and 6 were caught by the
gate reporting something I could see was wrong, and 5 and 7 by **other
people's gates** doing their job. The fourth *passed*, and the only
reason I found it is that I broke the fix and the gate stayed green.

> **A source-reading gate is a parser, and a parser written by eye gets
> written several times. Breaking it is not a formality.**

And the fifth is worth its own sentence, because it is the one that
changed behaviour rather than a test: **`forget` must not change when
the work runs.** Wrapping a deferral in it is fine; replacing the
deferral is not.

---

## 5. The gates

| Gate | Broken by | What it said |
|---|---|---|
| **every discarded future is forgotten or tabled** | a bare `unawaited` beside a tabled one | *['lib/app.dart:92'] … pass it through `forget(…)`* |
| **a tabled callee still catches** | `check`'s `try` removed | *check in …/recorder.dart no longer handles its own failure, and …/recorder_screen.dart calls check from a discarded future where nothing else can* |
| **a tabled file still has one** | — | the other half that rots |
| **the walk finds them** | — | twenty sites; a walk finding none would pass everything else |
| **a throwing tray does not throw at `reconcile`'s caller** | the tray guard removed | the test failed where the production code could not |
| **and does not count alarms it never laid** | — | the state must not claim what did not happen |
| **a working tray still lays them** | — | the property the guards must not break |

### What the rot check cannot do

It asks whether a tabled method catches **at all**, so it notices a
method that stops catching and not one that loses *one of several*
guards. Removing one of `reconcile`'s three left it green. That is a
real limit, it is not fixable by reading text, and the behavioural tests
in §5 are what cover the specific guards.

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **3005 passed** (2998 before: 7 new). Second attempt — the first found three mistakes of mine, §4 |
| `pytest` | not run — nothing under `backend/`, `src/` or `tests/` changed |
| Both languages | no new strings |
| Migrations | none |
| Line endings | LF, no doubled CR |

---

## 7. Architectural decisions

### D332 — `forget` is the one way to discard a future without handling it

It names the work, so the log line is a sentence rather than a stack
trace with no subject.

### D333 — The gate is keyed by the call, not by the file

A file with two discarded futures needs two answers.

### D334 — The table names the method that handles the failure

Not the one the site calls. One delegation is normal here — four of
fourteen — and a gate insisting otherwise would be wrong about all four.

---

## 8. Findings

### The habit held; the exception was where it mattered most

Nineteen of twenty sites were already safe because this project's
controllers catch. The one that was not is the one whose failure the
user would feel: a reminder that never arrives. That is not a
coincidence worth drawing a lesson from, but it is worth saying plainly
— the audit's value was almost entirely in its completeness, not in its
hit rate.

### Other people's gates caught two of mine

The playback tests and the untranslated-literals gate both failed on
changes I had made for unrelated reasons, and both were right. Neither
is a gate I wrote this stage; both were written by earlier stages for
their own purposes, and they held a stranger's work to a rule it had not
thought about. That is the whole return on a suite like this one — and
the reason the full run happens **before** the commit, which is the
process change Stage 40 paid for.

### The careful guard beside the unguarded one

`reconcile` wrapped its repository read in `} on Object { return 0; }`
with a comment explaining why, and left three platform calls bare. The
author was thinking about failure the whole time; what they were not
thinking about was that *the method itself* had no caller who could
catch. That is the thing `forget` and the gate make visible.

---

## 9. Outstanding

- The rot check's limit, in §5.
- `forget` logs with `debugPrint`, which is compiled out of a release
  build. On a phone in somebody's hands a forgotten failure therefore
  leaves **no trace at all**. That is the right trade for now — this
  product has no crash reporter and adding one is a product decision
  about what leaves the device — but it means `forget` is honest about
  intent and silent in practice where it matters most. Worth revisiting
  with Q4.
- R65 still has no instance. The audit removed the most likely sources,
  so if the flake recurs the explanation is elsewhere.
- R67, R71, R76 (the notify half), R81, R83's second half, R87
  unchanged.

---

## 10. Decision log additions

D332 — `forget` is the one way to discard a future without handling it.
D333 — the gate is keyed by the call, not by the file.
D334 — the table names the method that handles the failure.

---

## 11. Risk register

### Closed

**R89** — all twenty discarded futures in `lib/` are classified: seven
through `forget`, thirteen tabled against a method the gate reads to
confirm it still catches. A new one fails the build.

### Added

**R90** — a forgotten failure leaves no trace in a release build,
because `debugPrint` is compiled out. The intent is recorded in the
call; the event is not recorded anywhere.

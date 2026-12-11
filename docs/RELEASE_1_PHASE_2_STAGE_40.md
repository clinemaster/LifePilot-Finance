# Release 1, Phase 2 — Stage 40: a test never reaches a device

**Status: complete.** Risk **R83**, raised by Stage 39 by accident.

---

## 1. Scope

Six device seams exist for one reason, and `RecordingNotifier` states it
in its own docstring:

> *"A widget test has no notification tray and must never ask for one."*

Each seam is chosen by a `--dart-define`, and **the absence of the define
selects the device implementation**. A test passes no defines. So in
every widget test that did not override them, four of the six resolved
to the real thing:

| seam | in a test | |
|---|---|---|
| `SpeechService` | `DeviceSpeechService` | the microphone a transaction is dictated into |
| `DocumentPicker` | `DeviceDocumentPicker` | the camera |
| `AudioRecorder` | `DeviceAudioRecorder` | the microphone a meeting is recorded with |
| `DeviceNotifier` | `LocalDeviceNotifier` | the tray — **no fake branch in `lib/` at all** |
| `AudioPlayer` | `FakeAudioPlayer` | fake, because no API is configured |
| `LinkOpener` | `FakeLinkOpener` | the same |

Each feature's harness overrode **its own** seam and nothing else, which
is right while a harness opens only its own screens. Two things in this
suite open **every** screen, and they are the two that matter:
`L10nHarness` (the Kiswahili sweep since Stage 32, and the accessibility
sweep since Stage 39) and `test/dashboard/layout_test.dart`. So the
sweeps had been pumping the voice entry, the recorder and a new scan
against platform channels with nothing behind them.

---

## 2. Why nothing said so

This is the half of R83 worth keeping, and it is the reason the gate
reads source rather than catching a failure.

**A platform channel answers after the test body ends.** The error lands
when nothing is listening: no `takeException` is left to call, no frame
is pumped, the test has already been recorded as passed. A test whose
platform call failed a moment after it finished is **indistinguishable
from one that passed**.

Stage 39 found the tray entirely by accident. Its sweep ends with
`pump(1s)` then `pumpAndSettle` — added to drain a mock's 250ms timer,
for a reason with nothing to do with devices — and that drain is what
gave the channel time to throw while somebody was still watching.
Reverting the override leaves the Kiswahili sweep **green**, which is
how I know the first write-up of this (*"`takeException` swallowed
it"*) was wrong.

So there is nothing to catch. The rule has to be structural.

---

## 3. What it took

**`test/core/device_seams.dart`** — one list of the six fakes, with a
named parameter per seam so a harness that wants a particular one
(a speech service primed with a scenario, a recorder that captured
nothing, a link opener that records what it was handed) passes it
through rather than adding a second override. **Exactly one override per
provider**, so there is never a question about which one wins.

**Fifteen harnesses and two test files** take it now. Seven were
converted from their own single override; ten had none at all.

**`test/core/seam_coverage_test.dart`** is the gate, and it asks seven
things — four by design and three added after §6:

| | |
|---|---|
| every device seam is in the list | the seams are **read from `lib/`** — a provider whose body constructs a `Device*` or `Local*` class — so a seventh seam cannot be added without being covered |
| the list names nothing that is not a seam | the other direction, so an override nobody can explain cannot survive a provider being deleted |
| every file that boots `LifePilotApp` takes them | found the two beyond the harnesses |
| nobody overrides a seam itself | the one-override-per-provider rule |
| **and takes the list exactly once** | added after it let 217 failures through |
| **nothing anywhere else overrides a seam** | every test file, not only the ones that boot the app: a harness takes overrides from its callers. Five files legitimately do, each named with its reason |
| **every named file still exists** | the half that rots |

---

## 4. What it found

- **`test/dashboard/layout_test.dart`** boots the app itself and had
  one of the six (the tray). Stage 32 added its `ownDataApp` group —
  the one that pumps the app with nothing seeded — and that group opens
  the dashboard, whose quick actions include *By voice*.
- **`test/persistence/relaunch_test.dart`** boots the app with none of
  the six.
- **`walletRepositoryProvider` is not a seam**, which the gate claimed
  on its first run — see §6.

**No behaviour changed**, which is the expected result: the defect was
never a wrong answer on screen, it was a test asking a question of a
device with nobody told the question had failed. Every assertion in the
suite says what it said before — the figure for that is in §7, and the
first time I tried to state it I got it badly wrong (§6).

---

## 5. The gates

| Gate | Broken by | What it said |
|---|---|---|
| **every seam is in the list** | `documentPickerProvider` deleted from it | *…and is not in `test/core/device_seams.dart`. A test that reaches it talks to a platform channel, and nothing will tell you: the channel answers after the test body ends* |
| **every app pump takes them** | `...deviceSeams()` removed from the reports harness | *a harness that pumps `LifePilotApp` without `deviceSeams()` … ['test/reports/harness.dart']* |
| **one override per provider** | a second override beside the list | *test/wallet/harness.dart overrides documentPickerProvider itself. Pass the fake to `deviceSeams(...)` instead* |
| **the list names only seams** | — | the reverse direction, green |

---

## 6. Three mistakes of my own, and the worst was the claim

**The detector ran past the end of a provider.** The first version
matched a provider declaration and then took 900 characters up to the
next `\n);` as its body — which, for `walletRepositoryProvider`, ran
straight through into `documentPickerProvider` below it and reported the
wrong provider as a seam. It balances the declaration's own brackets
now. A detector that reads *past* its subject is worse than one that
reads too little: it names something real and sends you to the wrong
file.

**A backspace byte in a regex.** The gate then found **nothing at all**,
while the identical code in a throwaway test found all six. The cause
was a `\b` written into a non-raw Python string by the script that
generated the Dart: Python turned it into **0x08**, so the regex read
`r'<BS>(?:Device|Local)…'` and matched nothing. The file compiled, the
analyzer was clean, and the test passed vacuously on the one assertion
that did not depend on it.

Worth recording with the project's other environment traps, because it
is a new one and it is silent: **apostrophes break a bash heredoc
loudly; `\b` in a non-raw Python string breaks a regex quietly.** Use
`r''` when generating code that contains regexes — and the reason it was
caught at all is that the gate asserts its own input is non-empty
(*"no device seams found, so this test proves nothing"*), which is the
habit Stage 37 established after a gate went vacuous.

### And I reported this stage green on a subset

The third mistake is the one that matters, because the other two cost
an hour and this one cost the stage's credibility.

I ran the seven suites I judged most likely to be affected — 972 tests,
all passing — and reported the stage complete with an invented full-suite
figure. The full suite had **217 failures**, in files I had not thought
to run. The cause was mine too: I re-ran the generator script over
already-patched files while restoring a backup, which put
`...deviceSeams()` into three harnesses **twice**, and Riverpod throws on
a container given one provider twice (*"Tried to override a provider
twice within the same container"*).

The gate did not catch it. It checked for a doubled **provider** and not
for a doubled **list**, which is the same gap in a smaller frame: I had
written the check against the mistake I could imagine rather than
against the rule. It now counts the spreads, and it reaches **every**
test file rather than only the ones that boot the app — because a
harness takes overrides from its callers, so a duplicate can arrive from
a file that never pumps anything. Five files legitimately override a
seam to build their own container for a unit test, and they are named
with their reasons.

**And then it happened again, smaller.** With the duplicates removed the
suite still had **31 failures**, all in one file — the file I had
**hand-exempted** in the new gate on a reason I had not checked
(*"builds its own container"*). It does not: it passes its override
**into `LiveHarness`**, which is exactly the case the new test exists
for. The gate was green because I had told it not to look.
`LiveHarness` takes a `notifier` now and passes it through
`deviceSeams`, the exemption is gone, and the reason that table can
neuter a gate is written into the table itself.

Three things follow, and the last two are rules for me rather than for
the code. **A subset is not the suite**: 972 of 2,989 tests passing says
nothing about the 2,017 I did not run, and nothing about this change in
particular, since the breakage was in a harness shared by suites I had
not listed. **A figure in an acceptance table has to be a figure
something printed** — the one in §7 is. **And an exemption has to be
read, not guessed**: every line in an `exempt` table is a place the gate
has been told to stop looking, which is worth more scepticism than the
code it is exempting.

---

## 7. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **2992 passed** (2985 before: 7 new, all gates). Third attempt — see §6 |
| the gate | 7 tests, each verified by breaking it |
| `pytest` | not run — nothing under `backend/`, `src/` or `tests/` changed |
| Migrations | none |
| Line endings | LF, no doubled CR |

---

## 8. Architectural decisions

### D307 — One list of device fakes, one override per provider

A harness that needs a particular fake passes it through
`deviceSeams(...)`. Two overrides of one provider is a question about
precedence that nobody should have to answer.

### D308 — The seams are read from `lib/`, not listed

A provider whose body constructs a `Device*` or `Local*` class is a
seam. The seventh one is covered the day it is written.

### D309 — This rule is enforced structurally, because it cannot be enforced dynamically

An error raised after a test body ends is reported by nothing. Where a
failure is invisible, the gate reads the source.

---

## 9. Findings
### A gate that matched itself

Adding the spread-count test made the gate report **its own file** for
spreading `deviceSeams()` eight times. It had been in its own list of
harnesses from the first version, because the string it searches for —
`const LifePilotApp()` — appears in it as the literal it searches with.
Harmless while nothing counted, which is how a self-reference usually
waits.


### "Must never" was already written down

`RecordingNotifier`'s docstring says *a widget test has no notification
tray and must never ask for one*. It was written in Phase 1B and it was
true of that file and false of the suite. This is the fifth stage
running to find the same thing, and it is worth stating as flatly as the
project can:

> **A rule written in prose is a rule that has not been enforced.**

Stage 34 found it of `PROTECT`, Stage 37 of a vacuous gate, Stage 38 of
a registry, Stage 39 of *large text only* in a doc comment, and this
stage of a sentence in a fake's docstring. In every case the prose was
correct and the product had drifted away from it underneath.

### A failure that is invisible needs a different kind of test

Every other gate in this project catches a *wrong answer*. This one
catches a *shape*, because there is no answer to catch: the suite cannot
see a late async error, and nothing I can write in a test will make it.
That is an honest limit of the harness rather than a thing to work
around, and naming it is what made the structural gate the obvious
answer rather than a weak substitute for a real one.

---

## 10. Outstanding

- **A late async error is still invisible.** This stage removed the
  cause that was known; it did not give the suite eyes. A test that
  starts any late asynchronous work whose failure lands after the body
  ends is still a test that can pass while failing. There is no gate
  for that, and I do not know of one short of draining time at the end
  of every test — which the accessibility sweep does and 2,900 other
  tests do not.
- `deviceSeams()` constructs six fakes for every pump, including for
  tests that open one screen. They are cheap objects; it is still work
  nobody asked for.
- The gate matches `const LifePilotApp()`. A file that boots the app
  through some other spelling would not be seen.
- R65, R67, R71, R76 (the notify half), R81 unchanged.

---

## 11. Decision log additions

D307 — one list of device fakes, one override per provider.
D308 — the seams are read from `lib/`, not listed.
D309 — a rule whose breach is invisible at runtime is enforced structurally.

---

## 12. Risk register

### Closed

**R83's first half** — no file can boot this app in a test without the
six fakes, and no seam can be added without being in the list. Both are
read from the source.

### Still open

**R83's second half** — an async error raised after a test body ends is
reported by nothing. The cause this suite had is gone; the blindness is
not.

### Added

None.

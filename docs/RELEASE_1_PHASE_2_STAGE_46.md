# Release 1, Phase 2 — Stage 46: a screen that said "nothing is wrong" when it could not ask

**Status: complete.** Two defects, and the second one I caused.

---

## 1. Scope

Stage 40 gave every harness the device seams as fakes; **every one of
those fakes succeeds**. *Break every read* (Stage 23) made every
repository read fail on demand, so every list's error state became
reachable — and nothing does that for a seam. A screen that asks the
tray, the microphone or the player has only ever been drawn with an
answer.

Three screens ask a seam from `initState`, through a `Future.microtask`
whose future is **discarded**. So a throw there is an error with no
listener, and the caller cannot catch it even in principle. The
controller has to.

---

## 2. The first defect: `none` means *nothing is wrong*

```dart
Future<void> refreshBlocker() async {
  final status = await _device.status();          // throws → nobody listens
  state = state.copyWith(blocker: status.blocker);
}
```

So the state kept its default, and `NotifierBlocker.none`'s own doc
comment reads **"Nothing is wrong."** A tray the app could not reach
read as a tray that was happy: the screen showed no note, and
`_setChannel` decided whether to ask for permission on the strength of a
blocker it had never learned.

`NotifierBlocker.unknown` did not exist — though **`RecorderBlocker.unknown`
has since Stage 11**, and `meeting_widgets.dart` has drawn it ever since.
One module had learned the lesson halfway.

| | |
|---|---|
| the value | `NotifierBlocker.unknown`, with the difference from `unsupported` written down: *this phone will not show notifications* and *we could not find out* are not the same sentence |
| the controllers | `refreshBlocker` and `RecorderController.check` catch and record it |
| the screen | a note, offering **Allow** — asking is what would teach us the answer |
| both languages | `noticeBlockedUnknown` |

`DeviceAudioRecorder.status()` already answers `blocked(unknown)` rather
than throwing, which is why `check()` was never a defect in the shipped
path. It catches anyway: a seam is a seam, and a controller should not
depend on one implementation's good manners.

---

## 3. Why no test noticed, measured

Whether a late async error is reported **depends on how long the test
runs after it lands.**

- The Kiswahili sweep pumps, asserts, and ends. The error arrives after
  the body and nothing reports it. **Green.**
- My probe did a little more work after the pump. The framework caught
  it and failed the test.

Same code, same error, opposite outcomes. That is worse than never
reporting, because it is **flaky by construction** — and it is a
candidate explanation for **R65**, the Flutter flake nobody has
reproduced.

I also established what *cannot* be done: a `test/flutter_test_config.dart`
wrapping `testMain` in `runZonedGuarded` sees **nothing**, because
`testWidgets` runs each body in its own zone. So R83's second half is not
a thing I can fix by watching; the gate here reads the source instead.

---

## 4. The second defect, which I caused

I added the new string by parsing the ARB with `json.loads` and writing
the dict back. That **deleted a line** — because the ARBs contain a
duplicated key, and JSON is last-wins.

`meetPause` was defined **twice in each file**:

| | English | Kiswahili |
|---|---|---|
| beside the recorder's words | "Pause" | **"Sitisha"** |
| beside the player's | "Pause" | **"Simamisha"** |

English said the same thing both times, so nothing looked wrong. The
generator takes the last, so the **recorder's pause button read
"Simamisha"** — this app's word for *stop*, directly beside
*"Simamisha na hifadhi"* (**Stop and save**). Both call sites mean
pause, so one key stands and the value is "Sitisha", which also matches
`meetPaused: "Imesitishwa"` on the line above it.

**And `translations_test.dart` could never have caught it.** That file
fails on a key in one language and not the other, a placeholder
mismatch, a blank, a Kiswahili copy of the English, and a dead key — and
it reads the ARBs with `jsonDecode`. The suite was blind to duplicates
**by exactly the mechanism my script was**, which is why the gate had
never existed.

The new gate reads lines. Two-space indent is the top level in these
files; anything deeper is a placeholder's name inside an `@` block and is
legitimately repeated.

---

## 5. The gates

| Gate | Broken by | What it said |
|---|---|---|
| **the screen survives a tray that throws** | the `catch` removed | *Found 0 widgets with text "We could not check whether this phone will…"* |
| **and does not claim nothing is wrong** | the same | the same, from the other direction |
| **a working tray still says nothing** | — | the property the fix must not break |
| **a controller asked from a discarded future catches** | — | structural, because the dynamic version is what §3 says cannot be relied on |
| **no key is defined twice** | the duplicate restored | *['meetPause (2x)']* |

---

## 6. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --exclude-tags golden` | **2998 passed** (2992 before: 6 new) |
| `pytest` | not run — nothing under `backend/`, `src/` or `tests/` changed |
| Both languages | one new string; one duplicated key removed, which corrects a Kiswahili button |
| Migrations | none |
| Line endings | LF, no doubled CR |

---

## 7. Architectural decisions

### D329 — A vocabulary needs a value for *we could not ask*

`none` cannot carry it: the two states are different things to the
person reading the screen, and the default must not be the reassuring
one.

### D330 — A method called from a discarded future catches its own failure

Nobody else can. The caller has no future to attach to, and whether the
framework notices depends on timing.

### D331 — An ARB is read as text when the question is about duplicates

`jsonDecode` answers a different question and answers it last-wins.

---

## 8. Findings

### The reassuring default

`NotifierBlocker.none` is a perfectly good name for *nothing is wrong*
and a terrible default for *we have not asked yet*. The enum had no way
to say the second, so the state said the first — and every screen that
read it believed the reassurance.

> **A default that means "fine" is a claim the code has not earned.**

### A test can be blind by the shape of its own reading

This is the third kind of blindness this project has found in its own
gates. Stage 38: a registry gate asking about the wrong column. Stage
39: a suite rigorous about components and silent about screens. Here:
a test that loads its subject through a parser which discards the thing
it should be checking. All three were careful work, and all three could
not have failed.

### I found it by breaking it

The duplicate surfaced because my own script did the same lossy thing
the suite does, and the damage showed in `git diff`. Worth recording
plainly: the mistake was mine, the diff caught it, and the finding is
better than the one I set out for.

---

## 9. Outstanding

- **The other discarded futures are unaudited.** There are about
  twenty-six `unawaited(…)` and `Future.microtask(…)` sites in `lib/`,
  and several are **plugin calls**: `deliverLaunchTap` at app start,
  `_player.play()`, three `_speech.cancel()`s, a key-value write. Each
  is the same shape as this stage's defect and none has been classified.
  `NoteReminderScheduler.reconcile` is the one I have already read:
  three unguarded platform calls in a method called from
  `unawaited(…)`, so a throwing tray means **the user's note reminders
  are silently never laid**. That is the next stage.
- The seam fakes still cannot be *asked* to fail. This stage wrote one
  throwing notifier by hand; a `fails` flag on each fake, in the shape
  of Stage 23's switch, would make the whole class reachable.
- R65 now has a candidate explanation and no instance. Finding the
  instance means auditing the sites above.
- R67, R71, R76 (the notify half), R81, R83's second half (now
  characterised precisely), R87 unchanged.

---

## 10. Decision log additions

D329 — a vocabulary needs a value for *we could not ask*.
D330 — a method called from a discarded future catches its own failure.
D331 — an ARB is read as text when the question is about duplicates.

---

## 11. Risk register

### Closed

None outright. **R83's second half is characterised rather than closed**:
a late error's visibility depends on test duration, a global test config
cannot see it, and the answer is structural gates plus controllers that
cannot leak.

### Added

**R89** — about twenty-six discarded futures in `lib/`, several of them
plugin calls, none classified. `reconcile` is a known instance.

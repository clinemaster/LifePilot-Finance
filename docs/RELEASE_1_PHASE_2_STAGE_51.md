# Release 1, Phase 2 — Stage 51: the test framework was not missing a mechanism, it was missing time

**Status: complete.** The second half of risk **R83** closed — open since
Stage 39 — and the sentence it was written in corrected. The fix is three
lines, and the measurement is the stage.

---

## 1. Scope

R83's second half has sat in the register for eleven stages:

> *"An async error raised after a test body ends is reported by nothing.
> The cause this suite had is gone; the blindness is not."*

It is the most leveraged thing left open, because it is a statement about
**every** gate in this project: if a failure can arrive unnoticed, then
any of 3016 tests could be passing over one. Stage 39 found exactly that
— the Kiswahili sweep had been opening a screen against a failed platform
call for thirty-one stages — and caught it only by accident.

| | |
|---|---|
| `mobile/test/flutter_test_config.dart` | new, and the whole fix |
| `mobile/test/core/late_errors_test.dart` | new, the gate |
| `mobile/test/core/late_error_probe.dart` | new, a file that fails on purpose |

No `lib/` change. No migration.

---

## 2. What is actually blind

Stage 39 wrote this, and it is careful, specific and wrong in every
clause:

> *"A platform channel answers after the test body ends. The error lands
> when nothing is listening: no `takeException` is left to call, no frame
> is pumped, the test has already been recorded as passed."*

Three probes, in a file with three tests — a mock channel throwing 50ms
late, a timer, and a microtask:

```
00:29 +0 -3: Some tests failed.
```

All three failed the run. `package:test` gives each test its own error
zone, **the zone outlives the body**, and a late error is attributed to
the test that started it — printing *"This test failed after it had
already completed"* and re-marking a test the reporter had already shown
as passed. One of the probes was reported as `+1` and then as `-3`: passed,
then retroactively failed.

So where is the blindness? **At the end of the file.** One test, fifty
milliseconds:

```dart
void main() {
  test('the only test here', () {
    Future<void>.delayed(const Duration(milliseconds: 50))
        .then((_) => throw StateError('fifty milliseconds late'));
    expect(1, 1);
  });
}
```

```
00:07 +1: All tests passed!
```

When the test that starts the work is the last one, nothing afterwards
keeps the isolate busy. The run finishes and the error arrives into a
process that has stopped caring — at any delay, not only a long one.

That is the end of each of **120 files**, and it is where a sweep tends to
live, because sweeps are long and get written last. Stage 39's tray was
exactly that, and the reason that stage caught it was a `pump(1s)` added
to drain an unrelated mock timer.

> **The framework was never missing a mechanism. It was missing time.**

---

## 3. The fix

`flutter_test_config.dart` is the one hook Flutter gives a package: it
wraps `main()` for every test file. Registered before `testMain()`, so it
runs after any `tearDownAll` a file registers for itself:

```dart
tearDownAll(() async {
  await pumpEventQueue(times: 20);
  await Future<void>.delayed(_settle);   // 150ms
});
```

That is all of it. The framework's own attribution does the rest, and the
failure comes out named, pointing at the test that started the work.

### What was deleted, and why that matters

The first version of this file was forty lines: a `runZonedGuarded` around
the whole run, an `orphaned` list, and a `fail()` reporting what landed in
it. The probe proved the list can **never fill** — a test's own zone is a
child of that zone and claims the error first, which is why the failure
message in the probe run was `package:test`'s wording and not mine.

So the trap was deleted and the wait kept.

> **A trap that cannot fire is worse than no trap**, because the next
> reader believes it is the thing making this work.

### And the first version did not work

Worth recording, because it is the same mistake in a smaller place: the
first `tearDownAll` drained with `pumpEventQueue` alone, and the probe
still passed. `pumpEventQueue` turns microtasks **without advancing the
clock**, so a reply fifty milliseconds out is still in the future when it
returns. The wait on the real clock is the load-bearing line, and I only
know that because the gate failed to fire on the thing it was written for.

---

## 4. The gates

| Gate | Broken by | What it said |
|---|---|---|
| **a late failure fails the file it belongs to** | the wait removed (microtasks only) | *Expected: not <0>* |
| **…** | the whole `tearDownAll` removed | *Expected: not <0>* |
| **…** | `_settle` set to one microsecond | *Expected: not <0>* |
| **it is attributed to the test that started it** | — | asserts the probe's test name and its error text in the output |
| **the probe is not in the suite that runs it** | — | the name is the mechanism, so the name is checked |

### The one test in this suite that runs a subprocess

The property is *a file whose last test fails late does not report
success*, and a test demonstrating that from inside the suite **would be**
that failure. `package:test` has no way to say *this file is expected to
fail*. So `late_error_probe.dart` is a file that passes and then fails on
purpose — named without `_test`, so the suite never runs it — and
`late_errors_test.dart` runs it with `Process.run` and reads the verdict.

Twenty-six seconds, and it is the only thing that could have caught the
first version: what was wrong there was in the **wiring**, not the logic,
and a unit test of the logic passed over it.

---

## 5. Acceptance checks

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues |
| `flutter test --exclude-tags golden` | **3018 passed** (3016 before: 2 new), in 11m19s |
| Added runtime | ~18s by arithmetic (150ms × 120 files) plus ~26s for the subprocess gate. The previous run was not timed, so this is computed and not a measured difference — said that way rather than quoting a delta I did not take |
| `pytest` | not run — no Python changed |
| Migrations | none |
| Line endings | LF, no doubled CR |

**No existing test began failing.** That is the result I was least sure
of: the settle gives every file's end 150ms in which a previously
invisible failure can land, so the suite was the experiment. Nothing was
hiding there today — which is a fact about this suite, and is worth
exactly as much as the fact that nothing can hide there tomorrow.

---

## 6. Architectural decisions

### D344 — The end of a test file waits for work still in flight

A bounded wait, once per file, because a test's failure must not depend on
whether another test happened to run after it.

### D345 — No error handler where the framework already has one

The config installs none. Two handlers for one error is how a project
ends up with a message that tells the reader the wrong thing about which
machinery caught it.

### D346 — A property about the suite is checked by running the suite

The subprocess is not a convenience; it is the only vantage point from
which *a file that fails late must not report success* can be observed.

---

## 7. Findings

### Two risks in a row whose statements did not survive measurement

Stage 50 corrected R90 (*"`debugPrint` is compiled out of a release
build"* — it is not). This one corrects R83's second half (*"an error
after the test body is reported by nothing"* — it is reported, and
correctly). Both were written by me, from careful reasoning, without
reading the thing being described.

Worth the general form, because the two cases differ only in subject:

> **A risk about how a dependency behaves is a risk about something that
> can be run.** Run it before writing the entry, and quote the result in
> it.

The cost of not doing that is not a wasted stage — it is a register that
reads as authoritative while carrying a wrong claim forward in every
*"unchanged"* line, which is what happened to R90 for three stages and to
R83's second half for eleven.

### The accident is the specification

Stage 39 caught the tray because of a `pump(1s)` written for an unrelated
reason. This stage is that accident made deliberate, and that is a pattern
worth noticing in a review: when a defect was found by luck, ask what the
luck consisted of, because it is often one line away from being a
guarantee.

---

## 8. Outstanding

- **A failure behind a timer longer than 150ms still passes**, at the end
  of a file. Written into the config rather than left to be discovered.
  Three seconds a file would cost six minutes a run.
- **The subprocess gate is unverified on CI** from this machine (`gh` is
  not authenticated here). It shells out to `flutter`, which CI
  necessarily has, but a runner that restricts subprocesses would fail
  that one test. It is the single most likely thing in this stage to
  behave differently there.
- R65 — the unreproduced flake — is adjacent and **not** explained by
  this: the framework's retroactive attribution names the originating
  test, so a late error does not show up as an unrelated test failing.
  One candidate explanation fewer.
- R67, R71, R76 (the notify half), R81, R87, R92, R93 unchanged.

---

## 9. Decision log additions

D344 — the end of a test file waits for work still in flight.
D345 — no error handler where the framework already has one.
D346 — a property about the suite is checked by running the suite.

---

## 10. Risk register

### Closed

**R83** — fully closed, both halves. The first (Stage 40) made the six
device seams unavoidable in a test. This one gives the end of every file a
moment in which a failure still in flight can be reported, and holds it
with a run that must fail.

### Added

Nothing.

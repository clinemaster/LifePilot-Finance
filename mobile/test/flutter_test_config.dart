import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Gives the end of every test file a moment for a failure still in
/// flight.
///
/// Phase 2 Stage 51, closing the second half of risk **R83**.
///
/// ## The boundary is not where Stage 39 put it
///
/// Stage 39 found, by accident, that the Kiswahili sweep had been opening
/// the notification settings screen against a **failed platform call**
/// since Stage 8 — thirty-one stages — and explained it this way:
///
/// > *"A platform channel answers after the test body ends. The error
/// > lands when nothing is listening: no `takeException` is left to call,
/// > no frame is pumped, the test has already been recorded as passed."*
///
/// Measured, each clause of that is wrong. `package:test` gives every test
/// its own error zone, that zone **outlives the body**, and an error
/// arriving late is attributed to the test that started it — printing
/// *"This test failed after it had already completed"* and re-marking a
/// test the reporter had already shown as passed. A three-test file was
/// probed with a mock channel throwing 50ms late, a timer and a
/// microtask, and every one failed the run.
///
/// What is blind is the **end of the file**. When the test that starts the
/// work is the last one, nothing afterwards keeps the isolate busy: the
/// run finishes, and the error arrives into a process that has stopped
/// caring. A one-test file with a fifty-millisecond failure said *All
/// tests passed*.
///
/// So the framework was never missing a mechanism. It was missing
/// **time** — and that is the end of each of 120 files, which is where a
/// sweep tends to live, because sweeps are long and get written last.
/// Stage 39's tray was exactly that, and the reason that stage caught it
/// at all was a `pump(1s)` added for an unrelated reason, which is the
/// same accident as this fix made deliberate.
///
/// ## So the fix is time, and nothing else
///
/// `flutter_test_config.dart` is the one hook Flutter gives a package: it
/// wraps `main()` for **every** test file. The last `tearDownAll` in the
/// file waits [_settle], and the framework's own attribution does the
/// rest.
///
/// It is registered **before** `testMain()`, so it runs **after** any
/// `tearDownAll` a test file registers for itself: those callbacks run in
/// reverse order of registration.
///
/// **This file deliberately installs no error handler of its own.** The
/// first version wrapped the run in `runZonedGuarded` and collected what
/// landed there, and the probe proved that list is always empty: a test's
/// own zone is a child of it and claims the error first. A trap that
/// cannot fire is worse than no trap, because the next reader believes it
/// is what makes this work.
///
/// ## What it still cannot see
///
/// A failure behind a timer longer than [_settle]. Waiting three seconds
/// per file would cost six minutes a run to catch a shape nothing in this
/// app has: a platform answer is milliseconds, and a deliberate long timer
/// in a test is the test's own business.
///
/// The honest claim is: **a failed platform call can no longer pass as a
/// green test**, and a failure parked behind a long clock still can. The
/// second half is written here rather than left for somebody to find.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // Registered first so that it runs last.
  tearDownAll(() async {
    // Turns of the event loop, and then a wait on the actual clock. Both,
    // and the second is what the first version was missing:
    // `pumpEventQueue` turns microtasks without advancing time, so a
    // reply fifty milliseconds out is still in the future when it
    // returns. Measured, by watching the probe pass.
    await pumpEventQueue(times: 20);
    await Future<void>.delayed(_settle);
  });

  await testMain();
}

/// How long the end of a file waits for an error that is on its way.
///
/// A platform channel's reply is milliseconds; this is an order of
/// magnitude more. Paid once per **file** rather than per test — 120
/// files, so about eighteen seconds of arithmetic on a whole run, which
/// Stage 51 measured at 11m19s with this in place. The baseline was not
/// timed, so eighteen seconds is the cost computed rather than the
/// difference observed, and it is written that way on purpose.
const Duration _settle = Duration(milliseconds: 150);

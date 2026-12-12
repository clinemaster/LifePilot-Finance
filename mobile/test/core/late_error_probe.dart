import 'package:flutter_test/flutter_test.dart';

/// A file that passes everything and then fails, on purpose.
///
/// Phase 2 Stage 51. Not named `*_test.dart`, so the suite does not run
/// it: `late_errors_test.dart` runs it in a subprocess and asserts that
/// the run **fails**. That is the only way to check the trap in
/// `test/flutter_test_config.dart`, because what was wrong with the trap's
/// first version was in its wiring and not in its logic — it waited on
/// microtasks, where the error it was written for is fifty milliseconds
/// away on the clock.
///
/// The shape is Stage 39's: work started and not awaited, by the **last**
/// test in a file, which fails once there is no test left to blame.
void main() {
  test('this one passes', () {
    Future<void>.delayed(
      const Duration(milliseconds: 50),
    ).then((_) => throw StateError('the seam this test never faked'));

    expect(1, 1);
  });
}

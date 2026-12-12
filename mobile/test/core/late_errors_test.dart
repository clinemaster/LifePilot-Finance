import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// That a late failure cannot pass as a green test.
///
/// Phase 2 Stage 51, risk **R83**.
///
/// ## Why this one runs a subprocess
///
/// Everything else in this suite is checked inside the suite. This cannot
/// be: the property is *"a file whose last test fails late does not
/// report success"*, and a test that demonstrated it from inside would
/// **be** that failure. `package:test` has no way to say *this file is
/// expected to fail*.
///
/// So `late_error_probe.dart` is a file that passes and then fails on
/// purpose — named without `_test` so the suite never runs it — and this
/// runs it and reads the verdict.
///
/// It is worth the twenty seconds. What was wrong with the first version
/// of `flutter_test_config.dart` was in its **wiring**, not its logic: it
/// drained microtasks, where the error it existed for is fifty
/// milliseconds away on the clock. A unit test of the logic would have
/// passed over that, and did — the trap it tested could not fire at all.
void main() {
  group('a failure that arrives late', () {
    test(
      'fails the file it belongs to, even as the last test in it',
      () async {
        final run = await Process.run('flutter', [
          'test',
          'test/core/late_error_probe.dart',
        ], runInShell: true, workingDirectory: Directory.current.path);

        final said = '${run.stdout}${run.stderr}';

        expect(
          run.exitCode,
          isNot(0),
          reason:
              'a file whose last test fails fifty milliseconds after it '
              'finished reported success, which is R83 back: $said',
        );

        // And it is attributed to the test that started the work, rather
        // than to the file or to nothing. That attribution is the
        // framework's and not ours — the fix is only the time in which it
        // can happen — so this is the assertion that says which part is
        // load-bearing.
        expect(said, contains('this one passes'));
        expect(said, contains('the seam this test never faked'));
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test('and the probe is not in the suite that runs it', () {
      // Otherwise this gate would fail the build it is part of. The name
      // is the mechanism, so the name is what is checked.
      final probe = File('test/core/late_error_probe.dart');

      expect(probe.existsSync(), isTrue, reason: 'the probe is gone');
      expect(probe.path.endsWith('_test.dart'), isFalse);
    });
  });
}

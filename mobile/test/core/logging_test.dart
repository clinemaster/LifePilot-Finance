import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/platform/diagnostics.dart';
import 'package:lifepilot_finance/core/platform/forget.dart';

/// What this app says about its own failures, and to whom.
///
/// Phase 2 Stage 50, risk **R90**.
///
/// R90 said *a forgotten failure leaves no trace in a release build,
/// because `debugPrint` is compiled out*. That is false, and the first
/// test here is the measurement: Flutter's `debugPrint` is a top-level
/// variable holding `debugPrintThrottled`, which calls `print`, in every
/// build mode. Flutter's own docstring says so and adds the convention
/// this project was breaking in nine places — *"calls to `debugPrint`
/// should be within a debug mode check or an assert"*.
///
/// So the defect is not a missing trace. It is that eight of those nine
/// lines interpolated an **error object this app did not write** — a
/// `PlatformException` from the Google plugin, a keystore failure — on
/// paths that handle an ID token, into a log that reaches a real device.
/// The directive asks this product to protect sensitive information in
/// logs.
///
/// Two of these are gates rather than cases:
///
/// - **`test_nothing_else_in_lib_prints`** keeps the decision in one
///   place. Nine sites each deciding what is safe to print is how one of
///   them came to print a stack trace.
/// - **`test_every_label_is_written_not_assembled`** is the structural
///   half. A release line is the label plus the error's **type**, so the
///   label is the only part a future call site could use to smuggle data
///   in — and a label that cannot be interpolated cannot carry any.
void main() {
  final lib = Directory('lib');

  setUp(failures.clear);

  group('the claim R90 was raised on', () {
    test('debugPrint is not compiled out of anything', () {
      // Measured rather than argued: the symbol is a mutable top-level
      // variable with a function in it. Nothing about that can be
      // stripped by a build mode, and a test cannot ask the release
      // compiler anything — but it can ask whether the thing the claim
      // described as absent is present.
      expect(debugPrint, isNotNull);
      expect(debugPrint, same(debugPrintThrottled));

      // And the file that used to make the claim no longer makes it.
      final forgetSource = File(
        'lib/core/platform/forget.dart',
      ).readAsStringSync();
      expect(
        forgetSource.contains('compiled out of a release build,'),
        isFalse,
        reason: 'the claim is still being made somewhere',
      );
    });
  });

  group('what a release build says', () {
    test('is the label and the type, and never the message', () {
      final said = failureLine(
        'reading a stored credential',
        _ErrorThatTalks(),
        verbose: false,
      );

      expect(said, contains('reading a stored credential'));
      expect(said, contains('_ErrorThatTalks'));
      expect(
        said,
        isNot(contains(_ErrorThatTalks.secret)),
        reason: 'the error wrote part of the log line',
      );
    });

    test('and a debug build says all of it, because that is the point', () {
      final said = failureLine('signing in', _ErrorThatTalks(), verbose: true);

      expect(said, contains(_ErrorThatTalks.secret));
    });
  });

  group('the record', () {
    test('holds exactly what the release line holds', () {
      noteFailure('playing a recording', _ErrorThatTalks());

      final noted = failures.value.single;
      expect(noted.what, 'playing a recording');
      expect(noted.type, '_ErrorThatTalks');
      expect(noted.line, isNot(contains(_ErrorThatTalks.secret)));
    });

    test('is newest first', () {
      noteFailure('first', _ErrorThatTalks());
      noteFailure('second', _ErrorThatTalks());

      expect(failures.value.map((noted) => noted.what), ['second', 'first']);
    });

    test('is bounded, so a loop of failures cannot be the next failure', () {
      final log = FailureLog(keep: 3);

      for (var index = 0; index < 50; index++) {
        log.add(
          NotedFailure(when: DateTime.now(), what: '$index', type: 'Object'),
        );
      }

      expect(log.value, hasLength(3));
      expect(log.value.first.what, '49');
    });

    test('is what a discarded future reports to', () async {
      forget(Future<void>.error(_ErrorThatTalks()), what: 'laying a reminder');

      // The handler runs on a microtask, like any `catchError`.
      await Future<void>.delayed(Duration.zero);

      expect(failures.value.single.what, 'laying a reminder');
    });
  });

  group('one place decides', () {
    test('nothing else in lib prints', () {
      final offenders = <String>[];

      for (final file in lib.listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart')) continue;
        if (file.path.endsWith('diagnostics.dart')) continue;
        // The generator's output is reviewed as the ARBs, not as Dart.
        if (file.path.contains('generated')) continue;

        for (final line in file.readAsLinesSync()) {
          final code = line.trim();
          // A line of prose about printing is not a line that prints.
          if (code.startsWith('//') || code.startsWith('///')) continue;
          if (code.contains('debugPrint(') || code.contains(' print(')) {
            offenders.add('${file.path}: $code');
          }
        }
      }

      expect(
        offenders,
        isEmpty,
        reason:
            'these decide for themselves what is safe to put in a log, '
            'which is what Stage 50 found nine of: $offenders',
      );
    });

    test('every label is written, not assembled', () {
      // The release line is `label (Type)`. The type comes from Dart, so
      // the label is the only half a call site controls — and an
      // interpolated label is how an error message, a path or a token
      // would get back into a release log past every check above.
      final assembled = <String>[];
      final unreadable = <String>[];

      for (final file in lib.listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart')) continue;
        // The definitions themselves, where `what` is a parameter.
        if (file.path.endsWith('diagnostics.dart')) continue;
        if (file.path.endsWith('forget.dart')) continue;

        for (final line in file.readAsLinesSync()) {
          final code = line.trim();
          if (code.startsWith('//') || code.startsWith('///')) continue;

          for (final call in ['noteFailure(', 'what:']) {
            final at = code.indexOf(call);
            if (at < 0) continue;

            // `trimLeft` rather than a marker with a space in it: the
            // label can be a line of its own, and a marker that needed
            // the space matched nothing at all there — which is how this
            // gate's own hole was found, by breaking it.
            final rest = code.substring(at + call.length).trimLeft();
            final literal = _firstLiteral(rest);
            if (literal == null) {
              // Reported rather than skipped. A label this gate cannot
              // read is the shape that would let the next one through,
              // and the fix is to write it on the line of the call.
              unreadable.add('${file.path}: $code');
            } else if (literal.contains(r'$')) {
              assembled.add('${file.path}: $code');
            }
          }
        }
      }

      expect(
        assembled,
        isEmpty,
        reason: 'a label that is interpolated can carry data: $assembled',
      );
      expect(
        unreadable,
        isEmpty,
        reason:
            'this gate could not read these labels, so it is not holding '
            'them; write the label as a literal on the line of the call: '
            '$unreadable',
      );
    });
  });
}

/// The text between the first pair of quotes in [source], or null.
///
/// Deliberately not a parse — see `discarded_futures_test.dart` on why a
/// source gate in this project stays a substring. A label is written on
/// one line as one literal, and anything else is reported rather than
/// interpreted.
String? _firstLiteral(String source) {
  for (final quote in ["'", '"']) {
    if (!source.startsWith(quote)) continue;
    final ends = source.indexOf(quote, 1);
    if (ends > 0) return source.substring(1, ends);
  }

  // `noteFailure(` followed by something that is not a literal at all —
  // a variable, a constant, a function call. Reported by the caller as
  // nothing rather than passed, because the label gate below only claims
  // to catch interpolation.
  return null;
}

class _ErrorThatTalks implements Exception {
  static const secret = 'eyJhbGciOiJSUzI1NiIsImtpZCI6ImtleSJ9.the-id-token';

  @override
  String toString() => 'PlatformException(write_failed, $secret, null)';
}

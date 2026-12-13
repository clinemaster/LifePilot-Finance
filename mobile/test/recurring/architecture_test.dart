import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Where a schedule's dates are allowed to be worked out.
///
/// Architecture Rule 1 keeps financial reasoning out of the app, and
/// `src/lifepilot/recurrence.py` is where a schedule's dates are decided —
/// month-end clamping, leap years, the anchor rule, all of it. The app's
/// job is to render `next_occurrence` as it arrives.
///
/// The exception is the mock, which **plays the server** while the data is
/// mocked, exactly as `MockBudgetRepository` measures budgets and
/// `MockReportRepository` totals months. `test/transactions/
/// architecture_test.dart` holds the same rule for money arithmetic with
/// the same kind of exemption table.
///
/// The failure this prevents is specific and would be silent: a screen
/// that worked out the next occurrence itself would get the easy cases
/// right and February wrong, and the figure beside it — which comes from
/// the server — would quietly disagree with it.
void main() {
  /// Files allowed to do the server's date arithmetic, and why.
  const exempt = <String, String>{
    'mock_recurring_repository.dart':
        'plays the server while the data is mocked: it decides the '
        'occurrences and the next date, the way the engine does',
  };

  /// The shapes that mean somebody is deriving a date rather than
  /// rendering one.
  ///
  /// `DateTime(y, m + 1, 0)` is the month-length trick, and adding or
  /// subtracting a `Duration` in days is how a next occurrence gets
  /// stepped. Formatting a date — which every screen does — matches
  /// neither.
  final deriving = [
    RegExp(r'DateTime\([^)]*month\s*[-+]'),
    RegExp(r'Duration\(days:'),
    RegExp(r'\.add\(\s*Duration'),
    RegExp(r'monthrange|lastDayOf'),
  ];

  test('no date arithmetic outside the mock that plays the server', () {
    final offenders = <String>[];

    for (final entity in Directory(
      'lib/features/recurring',
    ).listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;

      final name = entity.uri.pathSegments.last;
      if (exempt.containsKey(name)) continue;

      final source = entity.readAsStringSync();
      for (final pattern in deriving) {
        if (pattern.hasMatch(source)) {
          offenders.add('$name matches ${pattern.pattern}');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'A schedule\'s dates are the server\'s to decide — '
          '`recurrence.py` does month-end clamping and the anchor rule, '
          'and a second copy here would be right about January and wrong '
          'about February.\n\n'
          'If a file genuinely has to play the server, add it to the '
          '`exempt` table above with the reason.\n\n'
          'Found: ${offenders.join(', ')}',
    );
  });

  test('the exemption list does not rot', () {
    // An exemption naming a file that no longer exists is a licence
    // nobody is using and the next person cannot evaluate.
    final names = {
      for (final entity in Directory(
        'lib/features/recurring',
      ).listSync(recursive: true))
        if (entity is File) entity.uri.pathSegments.last,
    };

    for (final exemption in exempt.keys) {
      expect(
        names,
        contains(exemption),
        reason: '$exemption is exempt but no longer exists',
      );
    }
  });

  test('nothing in this feature writes a schedule to the device', () {
    // A schedule is not a secret, but it is also not something the app
    // decides: the server holds it, and a local copy would be a second
    // source of truth for when somebody's rent is recorded.
    for (final entity in Directory(
      'lib/features/recurring',
    ).listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;

      final source = entity.readAsStringSync();
      expect(
        source.contains('KeyValueStore'),
        isFalse,
        reason: '${entity.uri.pathSegments.last} stores a schedule locally',
      );
      expect(
        source.contains('CredentialStore'),
        isFalse,
        reason: '${entity.uri.pathSegments.last} touches the keystore',
      );
    }
  });
}

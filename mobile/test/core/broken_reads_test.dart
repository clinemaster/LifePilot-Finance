import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every mock can be made to fail a read.
///
/// Phase 2 Stage 23, closing risk **R72**. `CLAUDE.md` states the rule as
/// settled practice — *a mock needs a scenario for every state a screen
/// can show, including the ones a working server never produces* — and
/// before this stage **three of twelve** mock repositories could produce
/// the one state every list has: notes (Stage 7), the wallet (Stage 22)
/// and meetings.
///
/// Nine could not, so nine screens shipped an error state nobody had
/// looked at.
///
/// This is the gate rather than the fix. One switch is easy to add and
/// easy to forget on the thirteenth mock, and a reviewer cannot tell by
/// looking at a screen whether the switch reaches it — only that nothing
/// happened when they flipped it.
///
/// ## What it cannot see
///
/// It walks the mocks that **exist**, so *three of twelve* counted the
/// twelve there were. The notifications feature had none — it had an API
/// repository and a provider that answered null without a server — and no
/// gate here could have noticed, because a missing mock is a missing row
/// rather than a wrong one. `test/core/mock_coverage_test.dart` asks that
/// question from the other side, and Stage 28 is when it got asked.
void main() {
  /// Mocks that deliberately do not take `readsFail`, and why.
  ///
  /// Each of these has **no list and no error state of the kind this
  /// switch exists for**: what they do is a single operation whose
  /// failure is already a reachable state of its own screen. Adding the
  /// switch to them would be a control that changes nothing visible.
  const exempt = <String, String>{
    'mock_auth_repository.dart':
        'signing in is one operation, and MockAuthScenario already '
        'reaches cancelled, refused and failed',
    'mock_assistant_repository.dart':
        'asking a question is one operation, and Review controls has its '
        'own switch for making it fail',
    'mock_voice_repository.dart':
        'dictation is one operation per sentence — three readings since '
        'Release 2 Phase F, each a single call whose failure is already a '
        'reachable state of its own screen — and the fake speech service '
        'reaches every way it can fail',
    'mock_finance_repository.dart':
        'it owns no data: it counts the budget and savings boards through '
        'their own repositories, which take the switch, so flipping it '
        'already breaks this read — taking it here too would be a second '
        'answer to the same question',
  };

  late final List<File> mocks;

  setUpAll(() {
    mocks = [
      for (final entity in Directory('lib/features').listSync(recursive: true))
        if (entity is File &&
            entity.uri.pathSegments.last.startsWith('mock_') &&
            entity.path.endsWith('_repository.dart'))
          entity,
    ];
  });

  test('every mock repository takes the switch, or says why not', () {
    final missing = <String>[];

    for (final file in mocks) {
      final name = file.uri.pathSegments.last;
      if (exempt.containsKey(name)) continue;
      if (!file.readAsStringSync().contains('readsFail')) missing.add(name);
    }

    expect(
      missing,
      isEmpty,
      reason:
          'a mock that cannot fail a read is a screen whose error state '
          'nobody can look at — take `readsFail` and guard the reads, or '
          'add it to `exempt` with a reason',
    );
  });

  test('and the exemptions all still exist', () {
    // The other half, and the one that rots: an exemption naming a file
    // that has been renamed is an exemption nobody is reading.
    final present = {for (final file in mocks) file.uri.pathSegments.last};

    for (final name in exempt.keys) {
      expect(present, contains(name), reason: '$name no longer exists');
    }
  });

  test('every mock that takes it actually throws on a read', () {
    // Taking the parameter and never asking it would pass the first test
    // and reach nothing — the shape of a gate that looks satisfied.
    final silent = <String>[];

    for (final file in mocks) {
      final name = file.uri.pathSegments.last;
      if (exempt.containsKey(name)) continue;
      final source = file.readAsStringSync();
      if (!source.contains('readsFail()')) silent.add(name);
    }

    expect(silent, isEmpty, reason: 'took `readsFail` and never asks it');
  });
}

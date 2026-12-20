import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The rules this feature keeps by **absence**, enforced rather than
/// remembered.
///
/// `test/transactions/architecture_test.dart` does this for money and
/// `test/wallet/architecture_test.dart` for dates and bytes. The failure
/// available here is the quietest of the three, because every figure on
/// these screens is derived: a Dart file that worked out a net worth, or
/// a repository method that set a balance, would produce a screen that
/// looks exactly right and a ledger nobody can audit.
///
/// Three absences are the design, and each of them is a sentence in the
/// directive rather than a preference:
///
/// - **No arithmetic over minor units** above the repository (Rule 1).
/// - **No way to set a balance**, so §7's auditable correction has no
///   unauditable alternative to lose to.
/// - **Nothing in this feature is income or an expense** (§2), and
///   nothing in it writes a transaction (§13).
void main() {
  const root = 'lib/features/position';

  List<File> dartFiles() => [
    for (final entity in Directory(root).listSync(recursive: true))
      if (entity is File && entity.path.endsWith('.dart')) entity,
  ];

  String nameOf(File file) => file.uri.pathSegments.last;

  group('no arithmetic over money', () {
    /// Adding, subtracting or folding minor-unit values.
    final moneyArithmetic = RegExp(
      r'minorUnits\s*[-+*/]|'
      r'[-+*/]\s*[\w.]*\.minorUnits|'
      r'\.(fold|reduce)\s*[(<][^;]*minorUnits',
    );

    /// Files allowed to do it, and why.
    const exempt = <String, String>{
      // Plays the server while there is no server, double entry included:
      // it keeps a real ledger so every screen in a mock build is
      // reviewed against the arithmetic that ships. Held to the server's
      // answers by `mock_position_repository_test.dart`.
      'mock_position_repository.dart': 'plays the server, ledger and all',
    };

    test('above the repository, every figure arrives computed', () {
      final offenders = <String>[];

      for (final file in dartFiles()) {
        final name = nameOf(file);
        if (exempt.containsKey(name)) continue;

        final source = file.readAsStringSync();
        for (final match in moneyArithmetic.allMatches(source)) {
          offenders.add('$name: ${match.group(0)}');
        }
      }

      expect(
        offenders,
        isEmpty,
        reason:
            'a net worth, a total or a balance is the engine\'s answer — '
            'if a screen needs one the API does not send, the endpoint '
            'is where to add it',
      );
    });

    test('and every exemption still names a file', () {
      final names = {for (final file in dartFiles()) nameOf(file)};

      for (final name in exempt.keys) {
        expect(names, contains(name), reason: '$name no longer exists');
      }
    });
  });

  group('no way to set a balance', () {
    test('the repository offers none, which is the contract', () {
      final source = File('$root/domain/position_repository.dart')
          .readAsStringSync();

      // The methods, not the prose: the interface's own docstring says
      // there is no `setBalance` and no `postEntry`, and this is what
      // makes that true. A method is a declaration followed by `(`.
      for (final forbidden in ['setBalance', 'postEntry', 'setValue']) {
        expect(
          RegExp('$forbidden\\s*\\(').hasMatch(source),
          isFalse,
          reason:
              '$forbidden would be the shortcut §7 exists to refuse: a '
              'figure changed with nothing left behind that says what it '
              'used to be',
        );
      }
    });

    test('and nothing in the feature calls one', () {
      final offenders = <String>[];

      for (final file in dartFiles()) {
        final source = file.readAsStringSync();
        for (final forbidden in ['setBalance(', 'postEntry(', 'setValue(']) {
          if (source.contains(forbidden)) {
            offenders.add('${nameOf(file)}: $forbidden');
          }
        }
      }

      expect(offenders, isEmpty);
    });

    test('an edit form offers no amount field at all', () {
      final source = File(
        '$root/presentation/screens/position_form_screen.dart',
      ).readAsStringSync();

      // The absence a screen test can only check one route at a time.
      // `_showsAmount` is the whole rule and it is one expression, so it
      // is worth reading here: an edit that showed a field would
      // overwrite the figure and the evidence with it.
      expect(
        source,
        contains('bool get _showsAmount => !widget.isEditing;'),
        reason:
            'the amount field disappears on an edit; restating goes '
            'through a posting that keeps the figure before it',
      );
    });
  });

  group('nothing here is income, an expense, or a transaction', () {
    test('no classification in this feature is either', () {
      final offenders = <String>[];

      // Quoted literals only. `finance.expenseText` is a **colour** — a
      // debt is shown in red because what is owed is not what is held —
      // and that is not a classification.
      final literal = RegExp(r"'(income|expense)'");

      for (final file in dartFiles()) {
        for (final match in literal.allMatches(file.readAsStringSync())) {
          offenders.add('${nameOf(file)}: ${match.group(0)}');
        }
      }

      expect(
        offenders,
        isEmpty,
        reason:
            'the mandatory decision in §2: an opening balance posts '
            'against equity and must never be treated as income or an '
            'expense. Fifteen years of savings is not fifteen years of '
            'earnings.',
      );
    });

    test('and nothing in it writes a transaction', () {
      final offenders = <String>[];

      // §13: automatic posting of ordinary income and expenses is Phase 2
      // and is deliberately not here. A call into the transactions
      // feature from this one is how that line gets crossed quietly.
      final writes = RegExp(
        r'createTransaction\s*\(|'
        r'features/transactions/|'
        r'TransactionRepository',
      );

      for (final file in dartFiles()) {
        for (final match in writes.allMatches(file.readAsStringSync())) {
          offenders.add('${nameOf(file)}: ${match.group(0)}');
        }
      }

      expect(offenders, isEmpty);
    });
  });

  group('the feature is wired the way every feature is', () {
    test('two repositories, and a provider that chooses between them', () {
      final names = {for (final file in dartFiles()) nameOf(file)};

      // `mock_coverage_test.dart` enforces this across the app; it is
      // repeated here because this feature's mock is doing more than the
      // others' and is the one most likely to be dropped as "too much to
      // keep in step".
      expect(names, contains('api_position_repository.dart'));
      expect(names, contains('mock_position_repository.dart'));

      final providers = File(
        '$root/presentation/providers/position_providers.dart',
      ).readAsStringSync();
      expect(providers, contains('MockPositionRepository'));
      expect(providers, contains('ApiPositionRepository'));
    });
  });
}

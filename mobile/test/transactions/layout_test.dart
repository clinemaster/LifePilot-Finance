import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/transactions/data/mock_category_repository.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// The two transaction forms, at every size and text size a phone has.
///
/// Phase 2 Stage 33, closing part of risk **R80**. The list and the blank
/// *new transaction* form were swept in Kiswahili at one text size; the
/// edit form and the form opened for a particular type — the one the
/// dashboard's quick actions use — were swept at none.
///
/// Stage 32 found the list's own filter chips overflowing at 1.3×, so a
/// form built from the same chips and labels was not a safe assumption.
void main() {
  const sizes = <String, Size>{
    'a phone': Size(393, 851),
    'a small phone': Size(320, 568),
    'a narrow tall phone': Size(360, 780),
  };

  const scales = <double>[1.0, 1.3, 2.0];

  /// The first row of the mock's generated history.
  const transaction = 'gen-1';

  final routes = <String, String>{
    'the edit form': Routes.transactionEdit(transaction),
    'a new expense': Routes.transactionNewOfType('expense'),
    'a new income': Routes.transactionNewOfType('income'),
    // Release 2 Phase E2. Swept with two of the account's own seeded, so
    // the rows, the side headings and the delete control are all on
    // screen -- an empty-state sweep would pass without drawing any of
    // the things that can overflow.
    'my categories': Routes.categories,
  };

  for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
    for (final scale in scales) {
      group('$name at ${scale}x text', () {
        for (final entry in routes.entries) {
          testWidgets(entry.key, (tester) async {
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );

            await TransactionsHarness.pump(
              tester,
              route: entry.value,
              size: size,
              categories: CategoryScenario.seeded,
            );

            expect(tester.takeException(), isNull, reason: entry.key);
          });
        }
      });
    }
  }

  group('in Kiswahili, which runs longer', () {
    for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
      testWidgets('all three fit $name at 2.0x text', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        for (final entry in routes.entries) {
          await TransactionsHarness.pump(
            tester,
            route: entry.value,
            size: size,
            locale: const Locale('sw'),
            categories: CategoryScenario.seeded,
          );

          expect(
            tester.takeException(),
            isNull,
            reason: '${entry.key} in Kiswahili',
          );
        }
      });
    }
  });
}

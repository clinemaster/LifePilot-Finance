import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// A budget's two forms, at every size and text size a phone has.
///
/// Phase 2 Stage 33, closing part of risk **R80**. The budgets list and
/// the *new budget* form were swept in Kiswahili at one text size; the
/// edit form and the form opened for a particular kind were swept at
/// none. Stage 32 found two overflows on the list's own rows and one in
/// the new form's period field, so the forms were not a safe assumption.
void main() {
  const sizes = <String, Size>{
    'a phone': Size(393, 851),
    'a small phone': Size(320, 568),
    'a narrow tall phone': Size(360, 780),
  };

  const scales = <double>[1.0, 1.3, 2.0];

  /// The mock's own first seeded budget.
  const budget = 'seed-budget-1';

  final routes = <String, String>{
    'the edit form': Routes.budgetEdit(budget),
    'a new budget for one category': Routes.budgetNewOfKind('category'),
    'a new overall budget': Routes.budgetNewOfKind('overall'),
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

            await BudgetsHarness.pump(tester, route: entry.value, size: size);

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
          await BudgetsHarness.pump(
            tester,
            route: entry.value,
            size: size,
            locale: const Locale('sw'),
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

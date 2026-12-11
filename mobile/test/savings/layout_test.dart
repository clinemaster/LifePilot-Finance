import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// A goal, and the three forms that move money in and out of it.
///
/// Phase 2 Stage 33, closing part of risk **R80**. The goals *list* was
/// swept in Kiswahili at one text size and the four screens behind it at
/// none — and one of them, the progress row, overflowed at 2.0× until
/// Stage 32 found it from the list side.
///
/// These are the screens where a figure, a date and a status share a row,
/// which is the shape that overflows.
void main() {
  const sizes = <String, Size>{
    'a phone': Size(393, 851),
    'a small phone': Size(320, 568),
    'a narrow tall phone': Size(360, 780),
  };

  const scales = <double>[1.0, 1.3, 2.0];

  /// The mock's own seeded goals, one of which is complete and one of
  /// which has a deadline — the two states that put a chip on a row.
  const goal = 'goal-emergency';

  const routes = <String, String>{
    'the goal': goal,
    'the edit form': goal,
    'adding to it': goal,
    'taking from it': goal,
  };

  String routeFor(String label) => switch (label) {
    'the goal' => Routes.goalDetail(goal),
    'the edit form' => Routes.goalEdit(goal),
    'adding to it' => Routes.goalContribute(goal),
    _ => Routes.goalWithdraw(goal),
  };

  for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
    for (final scale in scales) {
      group('$name at ${scale}x text', () {
        for (final label in routes.keys) {
          testWidgets(label, (tester) async {
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );

            await SavingsHarness.pump(
              tester,
              route: routeFor(label),
              size: size,
            );

            expect(tester.takeException(), isNull, reason: label);
          });
        }
      });
    }
  }

  group('in Kiswahili, which runs longer', () {
    for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
      testWidgets('all four fit $name at 2.0x text', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        for (final label in routes.keys) {
          await SavingsHarness.pump(
            tester,
            route: routeFor(label),
            size: size,
            locale: const Locale('sw'),
          );

          expect(tester.takeException(), isNull, reason: '$label in Kiswahili');
        }
      });
    }
  });
}

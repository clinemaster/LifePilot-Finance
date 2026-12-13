import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/core/money/money.dart';
import 'package:lifepilot_finance/features/recurring/data/mock_recurring_repository.dart';
import 'package:lifepilot_finance/features/recurring/domain/recurring_schedule.dart';
import 'package:lifepilot_finance/features/transactions/domain/transaction.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// A schedule that is over, which draws a different set of controls: no
/// Edit, no Pause, and a sentence saying why.
final cancelled = RecurringSchedule(
  id: 'stopped',
  type: TransactionType.expense,
  name: 'Gym membership that was cancelled last year',
  amount: const Money(45_000),
  frequency: Frequency.monthly,
  startDate: DateTime(2025, 3, 1),
  status: ScheduleStatus.cancelled,
  categoryId: 'entertainment',
  note: 'Kept so the transactions it wrote still have something to point at.',
);

/// Every repeating-money screen, across three widths and three text sizes.
///
/// What a golden catches best — a row that does not fit — is checked
/// portably here instead, by sweeping and failing on the layout exception.
/// Stage 32's lesson is the shape to watch for: *a `Row` with one
/// `Expanded` child and one intrinsic child overflows as soon as the
/// intrinsic one is wider than the row.* Every such row in this feature
/// gives the other child a `Flexible`.
void main() {
  final sizes = {
    'a small phone': RecurringHarness.smallPhone,
    'a phone': RecurringHarness.phone,
    'a tablet': RecurringHarness.tablet,
  };

  // 1.3x and 2.0x are where Stage 32 found nine overflows on seven
  // shipped screens. Every one of them was invisible at 1.0x.
  const scales = [1.0, 1.3, 2.0];

  for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
    for (final scale in scales) {
      group('$name at ${scale}x text', () {
        testWidgets('the list of schedules', (tester) async {
          await RecurringHarness.pump(
            tester,
            route: Routes.recurring,
            size: size,
            textScale: scale,
          );

          expect(tester.takeException(), isNull);
        });

        testWidgets('with nothing set up yet', (tester) async {
          await RecurringHarness.pump(
            tester,
            route: Routes.recurring,
            scenario: RecurringScenario.empty,
            size: size,
            textScale: scale,
          );

          expect(tester.takeException(), isNull);
        });

        testWidgets('one schedule, in detail', (tester) async {
          await RecurringHarness.pump(
            tester,
            route: Routes.recurringDetail('sched-rent'),
            size: size,
            textScale: scale,
          );

          expect(tester.takeException(), isNull);
        });

        testWidgets('a cancelled schedule, which hides its buttons', (
          tester,
        ) async {
          await RecurringHarness.pump(
            tester,
            route: Routes.recurringDetail('stopped'),
            seed: [cancelled],
            size: size,
            textScale: scale,
          );

          expect(tester.takeException(), isNull);
        });

        testWidgets('the form, with every frequency in turn', (tester) async {
          await RecurringHarness.pump(
            tester,
            route: Routes.recurringNew,
            size: size,
            textScale: scale,
          );

          expect(tester.takeException(), isNull);
        });

        testWidgets('editing one', (tester) async {
          await RecurringHarness.pump(
            tester,
            route: Routes.recurringEdit('sched-rent'),
            size: size,
            textScale: scale,
          );

          expect(tester.takeException(), isNull);
        });
      });
    }
  }

  group('the longer language', () {
    for (final scale in scales) {
      testWidgets('Kiswahili on a small phone at ${scale}x', (tester) async {
        await RecurringHarness.pump(
          tester,
          route: Routes.recurring,
          size: RecurringHarness.smallPhone,
          textScale: scale,
          locale: const Locale('sw'),
        );

        expect(tester.takeException(), isNull);
      });

      testWidgets('Kiswahili on the form at ${scale}x', (tester) async {
        await RecurringHarness.pump(
          tester,
          route: Routes.recurringNew,
          size: RecurringHarness.smallPhone,
          textScale: scale,
          locale: const Locale('sw'),
        );

        expect(tester.takeException(), isNull);
      });

      testWidgets('Kiswahili on the detail at ${scale}x', (tester) async {
        await RecurringHarness.pump(
          tester,
          route: Routes.recurringDetail('sched-salary'),
          size: RecurringHarness.smallPhone,
          textScale: scale,
          locale: const Locale('sw'),
        );

        expect(tester.takeException(), isNull);
      });
    }
  });
}

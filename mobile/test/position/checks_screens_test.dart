import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/money/money.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/position/domain/position.dart';
import 'package:lifepilot_finance/features/position/presentation/providers/position_providers.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

final AppStrings en = lookupAppStrings(const Locale('en'));

/// The three screens Phase J added or changed: the hub's date and currency
/// controls, checking the books, and the rates.
void main() {
  group('reading the position as it was', () {
    testWidgets('the hub starts on today and says so', (tester) async {
      await PositionHarness.pump(tester);

      expect(find.text(en.positionAsOfToday), findsOneWidget);
      expect(find.text(en.positionAsOfPick), findsOneWidget);
      // No note while the reading is current: a sentence on every view
      // would teach somebody to stop reading it on the one that matters.
      expect(find.text(en.positionAsOfNote), findsNothing);
    });

    testWidgets('choosing a date says what is being shown', (tester) async {
      final harness = await PositionHarness.pump(tester);

      harness.container
          .read(positionAsOfProvider.notifier)
          .read(DateTime(2026, 6, 1));
      await tester.pumpAndSettle();

      expect(find.text(en.positionAsOfNote), findsOneWidget);
    });

    testWidgets('and the figures are the ones that were true then', (
      tester,
    ) async {
      // The seeded openings are dated 300, 60 and 1,800 days before the
      // harness's pinned today, so a reading from before the newest two
      // leaves the plot and the car out.
      final harness = await PositionHarness.pump(tester);
      expect(find.text('TSh 27,025,000'), findsOneWidget);

      harness.container
          .read(positionAsOfProvider.notifier)
          .read(PositionHarness.now.subtract(const Duration(days: 120)));
      await tester.pumpAndSettle();

      // Without the two assets valued 60 days ago: 1,240,000 + 85,000
      // against 11,800,000 owed.
      expect(find.text('TSh 27,025,000'), findsNothing);
      expect(find.text('-TSh 10,475,000'), findsOneWidget);
    });

    testWidgets('a record opened later is named rather than hidden', (
      tester,
    ) async {
      final harness = await PositionHarness.pump(
        tester,
        seed: [
          record(id: '1', kind: RecordKinds.account),
          record(
            id: '2',
            kind: RecordKinds.account,
            name: 'Opened in June',
            effectiveOn: DateTime(2026, 6, 1),
          ),
        ],
      );

      harness.container
          .read(positionAsOfProvider.notifier)
          .read(DateTime(2026, 3, 1));
      await tester.pumpAndSettle();

      // §6: a limitation disclosed rather than invented.
      expect(find.text(en.positionOpenedAfter(1)), findsOneWidget);
    });

    testWidgets('going back to today clears the note', (tester) async {
      final harness = await PositionHarness.pump(tester);
      harness.container
          .read(positionAsOfProvider.notifier)
          .read(DateTime(2026, 6, 1));
      await tester.pumpAndSettle();

      await tester.tap(find.text(en.positionAsOfToday));
      await tester.pumpAndSettle();

      expect(find.text(en.positionAsOfNote), findsNothing);
      expect(find.text('TSh 27,025,000'), findsOneWidget);
    });
  });

  group('reading it in one currency', () {
    testWidgets('is not offered when there is only one', (tester) async {
      // A control that changed nothing would teach somebody to ignore it.
      await PositionHarness.pump(tester);

      expect(find.text(en.positionReportIn), findsNothing);
    });

    testWidgets('is offered when there are two', (tester) async {
      await PositionHarness.pump(
        tester,
        seed: [
          record(id: '1', kind: RecordKinds.account),
          record(
            id: '2',
            kind: RecordKinds.account,
            name: 'Dollars',
            currency: Currency.usd,
          ),
        ],
      );
      // A seeded record with no balance has no ledger account yet, so the
      // second currency only exists once something is posted in it.
      await tester.pumpAndSettle();

      expect(find.text(en.positionReportIn), findsOneWidget);
    });

    testWidgets('a currency with no rate withholds the total and says why', (
      tester,
    ) async {
      final harness = await PositionHarness.pump(
        tester,
        seed: [
          record(id: '1', kind: RecordKinds.account),
          record(
            id: '2',
            kind: RecordKinds.account,
            name: 'Dollars',
            currency: Currency.usd,
          ),
        ],
      );
      await harness.position.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '2',
        amountMinor: 120000,
        effectiveOn: DateTime(2026, 1, 15),
      );

      harness.container
          .read(reportingCurrencyProvider.notifier)
          .report('TZS');
      harness.container.invalidate(financialPositionProvider);
      await tester.pumpAndSettle();

      expect(find.text(en.positionUnconvertible('USD')), findsOneWidget);
    });

    testWidgets('and with a rate it shows the combined figure', (tester) async {
      final harness = await PositionHarness.pump(
        tester,
        seed: [
          record(id: '1', kind: RecordKinds.account),
          record(
            id: '2',
            kind: RecordKinds.account,
            name: 'Dollars',
            currency: Currency.usd,
          ),
        ],
      );
      await harness.position.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '1',
        amountMinor: 5000000,
        effectiveOn: DateTime(2026, 1, 15),
      );
      await harness.position.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '2',
        amountMinor: 120000,
        effectiveOn: DateTime(2026, 1, 15),
      );
      await harness.position.recordRate(
        RateDraft(
          source: 'USD',
          target: 'TZS',
          fromMinor: 100,
          toMinor: 2550,
          effectiveOn: DateTime(2026, 1, 1),
        ),
      );

      harness.container
          .read(reportingCurrencyProvider.notifier)
          .report('TZS');
      harness.container.invalidate(financialPositionProvider);
      await tester.pumpAndSettle();

      expect(find.text(en.positionCombined), findsOneWidget);
      // 5,000,000 shillings and 1,200 dollars at 2,550.
      expect(find.text('TSh 8,060,000'), findsOneWidget);
      expect(find.text(en.positionConvertedNote), findsOneWidget);
    });
  });

  group('checking the books', () {
    testWidgets('a healthy ledger says everything agrees', (tester) async {
      await PositionHarness.pump(tester, route: Routes.positionReconcile);

      expect(find.text(en.positionReconciled), findsOneWidget);
      expect(find.text(en.positionReconciledBody), findsOneWidget);
    });

    testWidgets('it says how much it looked at', (tester) async {
      await PositionHarness.pump(tester, route: Routes.positionReconcile);

      // Five seeded openings over four record accounts and one equity
      // account. The figure is here so a reader knows the check was not
      // vacuous.
      expect(find.text(en.positionReconcileChecked(5, 6)), findsOneWidget);
    });

    testWidgets('and never offers to fix anything', (tester) async {
      // §7's absence, asserted. The screen explains itself only when
      // something is wrong, so the healthy path shows the reassurance and
      // the unhealthy one shows why nothing was changed.
      await PositionHarness.pump(tester, route: Routes.positionReconcile);

      expect(find.text(en.positionReconcileIntro), findsOneWidget);
      expect(find.textContaining('Fix'), findsNothing);
    });

    testWidgets('a failed read says so and offers another go', (tester) async {
      await PositionHarness.pump(
        tester,
        route: Routes.positionReconcile,
        brokenReads: true,
      );

      expect(find.text(en.positionLoadFailed), findsOneWidget);
    });
  });

  group('exchange rates', () {
    testWidgets('an empty list invites the first one', (tester) async {
      await PositionHarness.pump(tester, route: Routes.positionRates);

      expect(find.text(en.positionRatesEmptyTitle), findsOneWidget);
      expect(find.text(en.positionRateAdd), findsWidgets);
    });

    testWidgets('a recorded rate reads as a pair of figures', (tester) async {
      final harness = await PositionHarness.pump(tester);
      await harness.position.recordRate(
        RateDraft(
          source: 'USD',
          target: 'TZS',
          fromMinor: 100,
          toMinor: 2550,
          effectiveOn: DateTime(2026, 1, 1),
          note: 'NMB bureau',
        ),
      );

      harness.container.read(routerProvider).go(Routes.positionRates);
      await tester.pumpAndSettle();

      // *US$ 1.00 = TSh 2,550* — what a bureau's board says, which is
      // what makes a converted figure checkable.
      expect(find.textContaining('2,550'), findsWidgets);
      expect(find.text('NMB bureau'), findsOneWidget);
    });

    testWidgets('and says that a rate is never changed', (tester) async {
      final harness = await PositionHarness.pump(tester);
      await harness.position.recordRate(
        RateDraft(
          source: 'USD',
          target: 'TZS',
          fromMinor: 100,
          toMinor: 2550,
          effectiveOn: DateTime(2026, 1, 1),
        ),
      );

      harness.container.read(routerProvider).go(Routes.positionRates);
      await tester.pumpAndSettle();

      expect(find.text(en.positionRatesHistory), findsOneWidget);
    });

    testWidgets('removing one takes it out of the list', (tester) async {
      final harness = await PositionHarness.pump(tester);
      await harness.position.recordRate(
        RateDraft(
          source: 'USD',
          target: 'TZS',
          fromMinor: 100,
          toMinor: 2550,
          effectiveOn: DateTime(2026, 1, 1),
        ),
      );

      harness.container.read(routerProvider).go(Routes.positionRates);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(en.positionRateRemove));
      await tester.pumpAndSettle();

      expect(await harness.position.rates(), isEmpty);
    });
  });

  group('in Kiswahili', () {
    testWidgets('checking the books is translated', (tester) async {
      final sw = lookupAppStrings(const Locale('sw'));

      await PositionHarness.pump(
        tester,
        route: Routes.positionReconcile,
        locale: const Locale('sw'),
      );

      expect(find.text(sw.positionReconcileTitle), findsOneWidget);
      expect(find.text(sw.positionReconciled), findsOneWidget);
    });
  });
}

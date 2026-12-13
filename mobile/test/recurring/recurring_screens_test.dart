import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/money/money.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/recurring/data/mock_recurring_repository.dart';
import 'package:lifepilot_finance/features/recurring/domain/recurring_schedule.dart';
import 'package:lifepilot_finance/features/transactions/domain/transaction.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// The repeating-money screens.
///
/// What is worth testing here is not that a list renders — the layout
/// sweep covers that — but the three things this feature promises and
/// could plausibly get wrong:
///
/// - **generating writes into the ledger**, so Activity and the reports
///   see the rows rather than a parallel set of figures;
/// - **pausing means something**, so resuming does not deliver the months
///   that were skipped;
/// - **a scheduled transaction is visible and not counted**, which is the
///   whole of the owner's decision Q6 as a user experiences it.
void main() {
  final en = lookupAppStrings(const Locale('en'));

  RecurringSchedule aRent({
    String id = 'rent',
    ScheduleStatus status = ScheduleStatus.active,
    bool autoconfirm = false,
    DateTime? lastGenerated,
  }) => RecurringSchedule(
    id: id,
    type: TransactionType.expense,
    name: 'House rent',
    amount: const Money(400_000),
    frequency: Frequency.monthly,
    // Three months before the pinned "now" of 20 November 2026, on the
    // 1st — so three occurrences are owed and the next is in December.
    startDate: DateTime(2026, 9, 1),
    status: status,
    categoryId: 'housing',
    dayOfMonth: 1,
    autoconfirm: autoconfirm,
    lastGeneratedDate: lastGenerated,
  );

  group('the list', () {
    testWidgets('shows a schedule with when it is next due', (tester) async {
      await RecurringHarness.pump(tester, seed: [aRent()]);

      expect(find.text('House rent'), findsWidgets);
      expect(find.text(en.recurringStatusActive), findsWidgets);
      // 1 December 2026, computed by the mock playing the server.
      expect(find.textContaining('Dec'), findsWidgets);
    });

    testWidgets('says so when nothing is set up', (tester) async {
      await RecurringHarness.pump(
        tester,
        scenario: RecurringScenario.empty,
      );

      expect(find.text(en.recurringEmptyTitle), findsOneWidget);
    });

    testWidgets('a cancelled schedule stays on the list', (tester) async {
      await RecurringHarness.pump(
        tester,
        seed: [aRent(status: ScheduleStatus.cancelled)],
      );

      expect(find.text('House rent'), findsWidgets);
      expect(find.text(en.recurringStatusCancelled), findsWidgets);
      expect(
        find.text(en.recurringNoNextOccurrence),
        findsWidgets,
        reason: 'it is over, so there is no next date to show',
      );
    });
  });

  group('generating', () {
    testWidgets('writes the transactions into the ledger', (tester) async {
      final harness = await RecurringHarness.pump(tester, seed: [aRent()]);

      await RecurringHarness.scrollTo(
        tester,
        find.text(en.recurringGenerateNow),
      );
      await tester.tap(find.text(en.recurringGenerateNow));
      await tester.pumpAndSettle();

      // September, October and November, on the 1st of each.
      expect(harness.generated, hasLength(3));
      expect(
        harness.generated.every((one) => one.description == 'House rent'),
        isTrue,
      );
      expect(
        harness.generated.map((one) => one.date.day).toSet(),
        {1},
        reason: 'the 1st of each month, as the schedule says',
      );
    });

    testWidgets('and says what it did', (tester) async {
      await RecurringHarness.pump(tester, seed: [aRent()]);

      await RecurringHarness.scrollTo(
        tester,
        find.text(en.recurringGenerateNow),
      );
      await tester.tap(find.text(en.recurringGenerateNow));
      await tester.pumpAndSettle();

      expect(find.textContaining('3'), findsWidgets);
    });

    testWidgets('a second time writes nothing more', (tester) async {
      final harness = await RecurringHarness.pump(tester, seed: [aRent()]);

      for (var attempt = 0; attempt < 2; attempt++) {
        await RecurringHarness.scrollTo(
          tester,
          find.text(en.recurringGenerateNow),
        );
        await tester.tap(find.text(en.recurringGenerateNow));
        await tester.pumpAndSettle();
      }

      expect(harness.generated, hasLength(3));
    });

    testWidgets('a paused schedule is skipped', (tester) async {
      final harness = await RecurringHarness.pump(
        tester,
        seed: [aRent(status: ScheduleStatus.paused)],
      );

      await RecurringHarness.scrollTo(
        tester,
        find.text(en.recurringGenerateNow),
      );
      await tester.tap(find.text(en.recurringGenerateNow));
      await tester.pumpAndSettle();

      expect(harness.generated, isEmpty);
      expect(find.text(en.recurringNothingOwed), findsWidgets);
    });

    testWidgets('a long catch-up says a remainder is still owed', (
      tester,
    ) async {
      await RecurringHarness.pump(
        tester,
        scenario: RecurringScenario.remainderOwed,
      );

      await RecurringHarness.scrollTo(
        tester,
        find.text(en.recurringGenerateNow),
      );
      await tester.tap(find.text(en.recurringGenerateNow));
      await tester.pumpAndSettle();

      // A remainder nobody is told about is a ledger that is quietly
      // incomplete, which is risk R100.
      expect(find.textContaining(en.recurringMoreOwed), findsWidgets);
    });
  });

  group('what counts', () {
    testWidgets('an ordinary schedule writes entries that wait', (
      tester,
    ) async {
      final harness = await RecurringHarness.pump(tester, seed: [aRent()]);

      await RecurringHarness.scrollTo(
        tester,
        find.text(en.recurringGenerateNow),
      );
      await tester.tap(find.text(en.recurringGenerateNow));
      await tester.pumpAndSettle();

      expect(harness.generated, hasLength(3));
      expect(
        harness.generated.every((one) => one.isUnconfirmed),
        isTrue,
        reason: 'nobody has said the money moved yet',
      );
    });

    testWidgets('one the owner called reliable writes entries that count', (
      tester,
    ) async {
      final harness = await RecurringHarness.pump(
        tester,
        seed: [aRent(autoconfirm: true)],
      );

      await RecurringHarness.scrollTo(
        tester,
        find.text(en.recurringGenerateNow),
      );
      await tester.tap(find.text(en.recurringGenerateNow));
      await tester.pumpAndSettle();

      expect(harness.generated, hasLength(3));
      expect(
        harness.generated.any((one) => one.isUnconfirmed),
        isFalse,
        reason: 'the owner said this one is reliable, so they count at once',
      );
      expect(
        harness.generated.every((one) => one.isRecurring),
        isTrue,
        reason: 'confirmed and recurring are different questions',
      );
    });
  });

  group('pausing', () {
    testWidgets('holds a schedule', (tester) async {
      final harness = await RecurringHarness.pump(
        tester,
        route: Routes.recurringDetail('rent'),
        seed: [aRent()],
      );

      await RecurringHarness.scrollTo(tester, find.text(en.recurringPause));
      await tester.tap(find.text(en.recurringPause));
      await tester.pumpAndSettle();

      expect(harness.schedules.stored.single.status, ScheduleStatus.paused);
    });

    testWidgets('and resuming does not deliver the months it was paused for', (
      tester,
    ) async {
      // Carried to the end of September, then paused. Resuming in
      // November must not write October and November's rent — the rent
      // nobody paid — or pausing would have meant nothing at all.
      final harness = await RecurringHarness.pump(
        tester,
        route: Routes.recurringDetail('rent'),
        seed: [
          aRent(
            status: ScheduleStatus.paused,
            lastGenerated: DateTime(2026, 9, 1),
          ),
        ],
      );

      await RecurringHarness.scrollTo(tester, find.text(en.recurringResume));
      await tester.tap(find.text(en.recurringResume));
      await tester.pumpAndSettle();

      expect(harness.schedules.stored.single.status, ScheduleStatus.active);

      // `runAsync`, and this is the one thing in this file worth knowing.
      // `testWidgets` fakes the clock, and every mock in this project
      // delays by `Duration.zero` so its loading state is real -- which
      // means a `Future.delayed` only fires when the binding pumps. An
      // `await` straight onto a repository therefore never completes: it
      // sits there until the test's own ten-minute timeout and reports
      // "did not complete", which looks like a hang rather than a
      // mistake. `runAsync` runs the body outside the fake clock.
      await tester.runAsync(() => harness.schedules.generate());
      expect(
        harness.generated,
        isEmpty,
        reason: 'the paused window produces nothing',
      );
    });
  });

  group('cancelling', () {
    testWidgets('keeps the transactions it already wrote', (tester) async {
      final harness = await RecurringHarness.pump(
        tester,
        route: Routes.recurring,
        seed: [aRent()],
      );

      await RecurringHarness.scrollTo(
        tester,
        find.text(en.recurringGenerateNow),
      );
      await tester.tap(find.text(en.recurringGenerateNow));
      await tester.pumpAndSettle();
      expect(harness.generated, hasLength(3));

      await tester.runAsync(() => harness.schedules.cancel('rent'));

      expect(
        harness.generated,
        hasLength(3),
        reason: 'a cancelled schedule is the only record of where they came '
            'from, so neither it nor they are deleted',
      );
      expect(harness.schedules.stored.single.status, ScheduleStatus.cancelled);
    });

    testWidgets('a cancelled schedule offers no buttons, and says why', (
      tester,
    ) async {
      await RecurringHarness.pump(
        tester,
        route: Routes.recurringDetail('rent'),
        seed: [aRent(status: ScheduleStatus.cancelled)],
      );

      expect(find.text(en.recurringCancelledWhy), findsOneWidget);
      expect(find.text(en.recurringPause), findsNothing);
      expect(find.text(en.recurringResume), findsNothing);
      expect(find.text(en.recurringCancel), findsNothing);
    });
  });

  group('the form', () {
    testWidgets('refuses rather than inventing an amount or a category', (
      tester,
    ) async {
      final harness = await RecurringHarness.pump(
        tester,
        route: Routes.recurringNew,
        seed: const [],
      );

      await RecurringHarness.scrollTo(tester, find.text(en.recurringCreate));
      await tester.tap(find.text(en.recurringCreate));
      await tester.pumpAndSettle();

      expect(
        harness.schedules.stored,
        isEmpty,
        reason: 'a schedule nobody configured would write money rows every '
            'month',
      );

      // Back up the form: the save button is at the bottom and the error
      // it produced is at the top, so a test that scrolled down to press
      // it cannot see the answer without scrolling back.
      await RecurringHarness.scrollTo(
        tester,
        find.text(en.recurringNameRequired),
        delta: -240,
      );
      expect(find.text(en.recurringNameRequired), findsWidgets);
    });

    testWidgets('an edit stores what was changed', (tester) async {
      // Driven through the **edit** path rather than the create path,
      // because a new schedule needs a category chosen from a dropdown and
      // the first version of this test spent ten minutes hunting for an
      // option that was never on screen. Editing starts with every field
      // already valid, which is what makes the save path testable without
      // fighting a picker — and the create path's own property, that it
      // refuses rather than inventing, is the test above.
      final harness = await RecurringHarness.pump(
        tester,
        route: Routes.recurringEdit('rent'),
        seed: [aRent()],
      );

      await tester.enterText(find.byType(TextField).first, 'Rent, flat 2');
      await tester.pumpAndSettle();

      await RecurringHarness.scrollTo(tester, find.text(en.actionSave));
      await tester.tap(find.text(en.actionSave));
      await tester.pumpAndSettle();

      expect(harness.schedules.stored.single.name, 'Rent, flat 2');
      expect(
        harness.schedules.stored.single.categoryId,
        'housing',
        reason: 'the fields nobody touched are unchanged',
      );
    });

    testWidgets('an edit cannot move the cursor', (tester) async {
      // "I corrected the amount" must not re-generate three months, which
      // is why `update` carries the stored cursor rather than the incoming
      // one.
      final harness = await RecurringHarness.pump(
        tester,
        route: Routes.recurringEdit('rent'),
        seed: [aRent(lastGenerated: DateTime(2026, 11, 1))],
      );

      await RecurringHarness.scrollTo(tester, find.text(en.actionSave));
      await tester.tap(find.text(en.actionSave));
      await tester.pumpAndSettle();

      expect(
        harness.schedules.stored.single.lastGeneratedDate,
        DateTime(2026, 11, 1),
      );
    });
  });
}

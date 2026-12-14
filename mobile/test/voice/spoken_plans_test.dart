import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/budgets/domain/budget.dart';
import 'package:lifepilot_finance/features/voice/data/fake_speech_service.dart';

import 'harness.dart';

/// Saying a budget and saying a goal, through the real screens.
///
/// Release 2 Phase F2b. What is checked here is what is **different**
/// from the transaction flow — the eight shared stages are
/// `voice_flow_test.dart`'s, and running them again for each kind would
/// be testing `SpokenEntryScaffold` three times.
///
/// Three of these are decisions somebody could reasonably have made the
/// other way, and each has a test rather than a comment:
///
/// - **A placed name does not block the save.** D402 says a goal's name
///   is a guess every time; blocking on it would make `isReadyToSave`
///   false for every goal there could be.
/// - **A standing budget becomes a budget for one month, and says so.**
///   The app's `Budget` has no standing idea at all, so narrowing is
///   forced — narrowing *silently* is not.
/// - **A sentence that named nothing goes to the form**, not to a save
///   that would be refused.

/// The record the save added, found by what was not there before.
///
/// Matching on an amount is not enough: the savings mock seeds a demo
/// goal whose target is also 2,000,000, so `firstWhere` on the figure
/// found the seed and the test passed while asserting nothing.
T added<T>(List<T> before, List<T> after, String Function(T) idOf) {
  final known = before.map(idOf).toSet();
  return after.firstWhere((row) => !known.contains(idOf(row)));
}

void main() {
  group('saying a budget', () {
    testWidgets('reads the limit, the category and the month', (tester) async {
      await VoiceHarness.pump(
        tester,
        route: Routes.addVoiceBudget,
        scenario: VoiceScenario.clearBudget,
      );
      await VoiceHarness.speakAndContinue(tester);

      expect(find.text('Confirm & save'), findsOneWidget);
      expect(find.textContaining('300,000'), findsWidgets);
      expect(find.text('Food'), findsWidgets);
    });

    testWidgets('confirming it saves a budget for that month', (tester) async {
      final harness = await VoiceHarness.pump(
        tester,
        route: Routes.addVoiceBudget,
        scenario: VoiceScenario.clearBudget,
      );
      await VoiceHarness.speakAndContinue(tester);

      // The mock seeds a demo month, so what is checked is the change.
      final before = [...harness.budgets.all];
      await tester.tap(find.text('Confirm & save'));
      await tester.pumpAndSettle();

      expect(harness.budgets.all, hasLength(before.length + 1));
      final saved = added(before, harness.budgets.all, (b) => b.id);
      expect(saved.amount.minorUnits, 300000);
      expect(saved.kind, BudgetKind.category);
      expect(saved.categoryId, 'food');
      // The month the sentence named, which is the harness's own month.
      expect(saved.year, VoiceHarness.now.year);
      expect(saved.month, VoiceHarness.now.month);
    });

    testWidgets('an overall budget carries no category', (tester) async {
      final harness = await VoiceHarness.pump(
        tester,
        route: Routes.addVoiceBudget,
        scenario: VoiceScenario.overallBudget,
      );
      await VoiceHarness.speakAndContinue(tester);

      final before = [...harness.budgets.all];
      await tester.tap(find.text('Confirm & save'));
      await tester.pumpAndSettle();

      final saved = added(before, harness.budgets.all, (b) => b.id);
      expect(saved.amount.minorUnits, 2000000);
      expect(saved.kind, BudgetKind.overall);
      expect(saved.categoryId, isNull);
    });

    testWidgets('and a standing one says what happened to it', (tester) async {
      // "kwa mwezi" is every month. This app keeps one budget per month,
      // so the review says which month it is about to use rather than
      // showing "every month" and filing something else.
      await VoiceHarness.pump(
        tester,
        route: Routes.addVoiceBudget,
        scenario: VoiceScenario.overallBudget,
      );
      await VoiceHarness.speakAndContinue(tester);

      expect(find.textContaining('one budget per month'), findsOneWidget);
      expect(find.text('Every month'), findsNothing);
    });

    testWidgets('and files it under the month the app is showing', (
      tester,
    ) async {
      // R111's actual behaviour, and the one `_filedUnder`'s fallback
      // decides. Added because breaking that fallback changed nothing:
      // every other budget test speaks "mwezi huu", so the sentence names
      // a month and the fallback never runs.
      final harness = await VoiceHarness.pump(
        tester,
        route: Routes.addVoiceBudget,
        scenario: VoiceScenario.overallBudget,
      );
      await VoiceHarness.speakAndContinue(tester);

      final before = [...harness.budgets.all];
      await tester.tap(find.text('Confirm & save'));
      await tester.pumpAndSettle();

      final saved = added(before, harness.budgets.all, (b) => b.id);
      // The month the budget screens are on, which is what the form
      // itself falls back to — so the review and the save agree.
      expect(saved.year, VoiceHarness.now.year);
      expect(saved.month, VoiceHarness.now.month);
    });

    testWidgets('a sentence with no amount goes to the form', (tester) async {
      final harness = await VoiceHarness.pump(
        tester,
        route: Routes.addVoiceBudget,
        // "Nimelipia umeme leo" — a category and no figure. Measured:
        // the reader places `utilities` and leaves the limit null.
        scenario: VoiceScenario.missingAmount,
      );
      final before = harness.budgets.all.length;
      await VoiceHarness.speakAndContinue(tester);

      expect(find.text('Confirm & save'), findsNothing);
      expect(find.text('Add the missing details'), findsOneWidget);
      expect(harness.budgets.all, hasLength(before));
    });

    testWidgets('filling it in opens the form with what was understood', (
      tester,
    ) async {
      await VoiceHarness.pump(
        tester,
        route: Routes.addVoiceBudget,
        scenario: VoiceScenario.missingAmount,
      );
      await VoiceHarness.speakAndContinue(tester);

      await tester.tap(find.text('Add the missing details'));
      await tester.pumpAndSettle();

      expect(find.text('New budget'), findsOneWidget);
      // The category it did hear is already chosen.
      expect(find.text('Power and water'), findsWidgets);
    });
  });

  group('saying a goal', () {
    testWidgets('reads the name, the target and the deadline', (tester) async {
      await VoiceHarness.pump(
        tester,
        route: Routes.addVoiceGoal,
        scenario: VoiceScenario.clearGoal,
      );
      await VoiceHarness.speakAndContinue(tester);

      expect(find.text('Confirm & save'), findsOneWidget);
      expect(find.textContaining('2,000,000'), findsWidgets);
      expect(find.textContaining('gari'), findsWidgets);
    });

    testWidgets('confirming it saves a goal', (tester) async {
      final harness = await VoiceHarness.pump(
        tester,
        route: Routes.addVoiceGoal,
        scenario: VoiceScenario.clearGoal,
      );
      await VoiceHarness.speakAndContinue(tester);

      final before = [...harness.savings.allGoals];
      await tester.tap(find.text('Confirm & save'));
      await tester.pumpAndSettle();

      expect(harness.savings.allGoals, hasLength(before.length + 1));
      final saved = added(before, harness.savings.allGoals, (g) => g.id);
      expect(saved.target.minorUnits, 2000000);
      expect(saved.name.toLowerCase(), contains('gari'));
      expect(saved.targetDate, isNotNull);
    });

    testWidgets('a placed name is flagged and still saveable', (tester) async {
      // D402. The name is a phrase lifted out of free speech every time,
      // so the screen says so — and does not block the button, because
      // blocking would make every goal unsaveable from here.
      final harness = await VoiceHarness.pump(
        tester,
        route: Routes.addVoiceGoal,
        scenario: VoiceScenario.clearGoal,
      );
      await VoiceHarness.speakAndContinue(tester);

      expect(find.textContaining('took this name'), findsOneWidget);
      expect(find.text('Confirm & save'), findsOneWidget);

      final before = harness.savings.allGoals.length;
      await tester.tap(find.text('Confirm & save'));
      await tester.pumpAndSettle();

      expect(harness.savings.allGoals, hasLength(before + 1));
    });

    testWidgets('no deadline is an answer, not a missing field', (
      tester,
    ) async {
      final harness = await VoiceHarness.pump(
        tester,
        route: Routes.addVoiceGoal,
        scenario: VoiceScenario.goalWithoutDeadline,
      );
      await VoiceHarness.speakAndContinue(tester);

      // Not "Not heard": a goal with no date is a goal all the same.
      expect(find.text('No date — when you can'), findsOneWidget);
      expect(find.text('Not heard'), findsNothing);

      // And it saves, because the deadline was never required.
      final before = [...harness.savings.allGoals];
      await tester.tap(find.text('Confirm & save'));
      await tester.pumpAndSettle();

      final saved = added(before, harness.savings.allGoals, (g) => g.id);
      expect(saved.target.minorUnits, 500000);
      expect(saved.targetDate, isNull);
    });

    testWidgets('a sentence that named nothing goes to the form', (
      tester,
    ) async {
      final harness = await VoiceHarness.pump(
        tester,
        route: Routes.addVoiceGoal,
        // "Nimelipia umeme leo" has no figure in it at all. Measured:
        // the reader leaves the target null, which is the one field a
        // goal cannot be saved without.
        scenario: VoiceScenario.missingAmount,
      );
      final before = harness.savings.allGoals.length;
      await VoiceHarness.speakAndContinue(tester);

      expect(find.text('Add the missing details'), findsOneWidget);
      expect(find.text('Confirm & save'), findsNothing);
      expect(harness.savings.allGoals, hasLength(before));
    });
  });

  group('neither of them saves on its own', () {
    for (final (label, route, scenario) in [
      ('a budget', Routes.addVoiceBudget, VoiceScenario.clearBudget),
      ('a goal', Routes.addVoiceGoal, VoiceScenario.clearGoal),
    ]) {
      testWidgets('$label: reaching the review writes nothing', (tester) async {
        final harness = await VoiceHarness.pump(
          tester,
          route: route,
          scenario: scenario,
        );
        final budgets = harness.budgets.all.length;
        final goals = harness.savings.allGoals.length;
        await VoiceHarness.speakAndContinue(tester);

        expect(harness.budgets.all, hasLength(budgets));
        expect(harness.savings.allGoals, hasLength(goals));
        expect(harness.transactions.all, isEmpty);
      });

      testWidgets('$label: and cancelling leaves nothing behind', (
        tester,
      ) async {
        final harness = await VoiceHarness.pump(
          tester,
          route: route,
          scenario: scenario,
        );
        final budgets = harness.budgets.all.length;
        final goals = harness.savings.allGoals.length;
        await VoiceHarness.speakAndContinue(tester);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(harness.budgets.all, hasLength(budgets));
        expect(harness.savings.allGoals, hasLength(goals));
      });
    }
  });

  group('the opening screen offers its own examples', () {
    testWidgets('a budget screen shows budget sentences', (tester) async {
      await VoiceHarness.pump(
        tester,
        route: Routes.addVoiceBudget,
        scenario: VoiceScenario.clearBudget,
      );

      expect(find.textContaining('Bajeti'), findsWidgets);
      // And not the transaction set, which would teach the wrong shape.
      expect(find.textContaining('Nimetumia'), findsNothing);
    });

    testWidgets('a goal screen shows goal sentences', (tester) async {
      await VoiceHarness.pump(
        tester,
        route: Routes.addVoiceGoal,
        scenario: VoiceScenario.clearGoal,
      );

      expect(find.textContaining('akiba'), findsWidgets);
      expect(find.textContaining('Nimetumia'), findsNothing);
    });
  });

  group('the way in is the form each is an alternative to', () {
    testWidgets('the budget form offers saying it instead', (tester) async {
      await VoiceHarness.pump(tester, route: Routes.budgetNew);

      await VoiceHarness.dragTo(tester, find.text('Say it instead'));
      await tester.tap(find.text('Say it instead'));
      await tester.pumpAndSettle();

      expect(find.text('Say a budget'), findsOneWidget);
    });

    testWidgets('the goal form offers saying it instead', (tester) async {
      await VoiceHarness.pump(tester, route: Routes.goalNew);

      await VoiceHarness.dragTo(tester, find.text('Say it instead'));
      await tester.tap(find.text('Say it instead'));
      await tester.pumpAndSettle();

      expect(find.text('Say a goal'), findsOneWidget);
    });
  });
}

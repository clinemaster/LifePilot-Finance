import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/features/budgets/data/budget_store.dart';
import 'package:lifepilot_finance/features/budgets/data/mock_budget_repository.dart';
import 'package:lifepilot_finance/features/budgets/presentation/providers/budget_providers.dart';
import 'package:lifepilot_finance/features/dashboard/data/mock_dashboard_repository.dart';
import 'package:lifepilot_finance/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:lifepilot_finance/features/onboarding/data/mock_auth_repository.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/auth_providers.dart';
import 'package:lifepilot_finance/features/reports/data/mock_report_repository.dart';
import 'package:lifepilot_finance/features/reports/presentation/providers/report_providers.dart';
import 'package:lifepilot_finance/features/savings/data/mock_savings_repository.dart';
import 'package:lifepilot_finance/features/savings/data/savings_store.dart';
import 'package:lifepilot_finance/features/savings/domain/goal_movement.dart';
import 'package:lifepilot_finance/features/savings/presentation/providers/savings_providers.dart';
import 'package:lifepilot_finance/features/transactions/data/mock_transaction_repository.dart';
import 'package:lifepilot_finance/features/transactions/data/transaction_store.dart';
import 'package:lifepilot_finance/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../core/device_seams.dart';
import '../notifications/quiet_inbox.dart';

final DateTime now = DateTime(2026, 11, 26, 9, 30);

/// Starts the app over [store], the way `main()` does.
///
/// Called twice over the same store, this is a relaunch: the widget tree
/// and every provider are rebuilt from nothing, and only what reached
/// disk comes back.
Future<ProviderContainer> start(
  WidgetTester tester,
  KeyValueStore store,
) async {
  tester.view
    ..physicalSize = const Size(393, 851)
    ..devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final transactions = MockTransactionRepository(
    now: () => now,
    store: TransactionStore(store),
    delay: Duration.zero,
  );
  final reports = MockReportRepository(
    transactions: transactions,
    now: () => now,
    delay: Duration.zero,
  );

  final budgets = MockBudgetRepository(
    reports: reports,
    now: () => now,
    store: BudgetStore(store),
    delay: Duration.zero,
  );

  final savings = MockSavingsRepository(
    now: () => now,
    store: SavingsStore(store),
    delay: Duration.zero,
  );

  final container = ProviderContainer(
    overrides: [
      // A test never reaches a device (Stage 40, R83).
      ...deviceSeams(),
      notificationRepositoryProvider.overrideWithValue(quietInbox()),
      keyValueStoreProvider.overrideWithValue(store),
      budgetRepositoryProvider.overrideWithValue(budgets),
      savingsRepositoryProvider.overrideWithValue(savings),
      clockProvider.overrideWithValue(() => now),
      authRepositoryProvider.overrideWithValue(
        MockAuthRepository(delay: Duration.zero),
      ),
      transactionRepositoryProvider.overrideWithValue(transactions),
      reportRepositoryProvider.overrideWithValue(reports),
      dashboardRepositoryProvider.overrideWithValue(
        MockDashboardRepository(
          reports: reports,
          transactions: transactions,
          budgets: budgets,
          savings: savings,
          now: () => now,
          delay: Duration.zero,
        ),
      ),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const LifePilotApp(),
    ),
  );
  await tester.pumpAndSettle();

  return container;
}

/// Walks the whole setup flow, as a first-time user would.
Future<void> completeOnboarding(WidgetTester tester) async {
  await tester.tap(find.text('Continue with Google'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Start using LifePilot'));
  await tester.pumpAndSettle();
}

/// Scrolling helper for the budgets list, which is longer than a phone.
abstract final class BudgetsOnScreen {
  static Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      240,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('a first launch starts at the welcome screen', (tester) async {
    await start(tester, InMemoryKeyValueStore());

    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('a relaunch after setup goes straight to the dashboard', (
    tester,
  ) async {
    // The behaviour all of this exists for.
    final store = InMemoryKeyValueStore();

    await start(tester, store);
    await completeOnboarding(tester);
    expect(find.textContaining('Amina'), findsWidgets);

    await start(tester, store);

    expect(
      find.text('Continue with Google'),
      findsNothing,
      reason: 'a returning user should not meet the front door again',
    );
    expect(find.textContaining('Amina'), findsWidgets);
    expect(find.text('Net this month'), findsOneWidget);
  });

  testWidgets('no welcome screen flashes on the way', (tester) async {
    // Restoring synchronously inside build() is what avoids this. An
    // async bootstrap would paint welcome for a frame first.
    final store = InMemoryKeyValueStore();
    await start(tester, store);
    await completeOnboarding(tester);

    await start(tester, store);
    // The very first frame, before anything settles.
    await tester.pump();

    expect(find.text('Continue with Google'), findsNothing);
  });

  /// The transaction form's description field.
  ///
  /// Found by the hint only it has, rather than by position.
  /// `find.byType(TextField).last` was the old way and stopped being
  /// right in Release 2 Phase G: the form grew a merchant and a note
  /// **below** the description, so "last" became the note — and this test
  /// would have written a description nobody could see and then asserted
  /// that it was on the dashboard.
  Finder descriptionField() => find.byWidgetPredicate(
    (widget) =>
        widget is TextField &&
        widget.decoration?.hintText == 'Lunch, bus fare, airtime',
  );

  /// Opens the form from the dashboard.
  ///
  /// Two taps since Release 2 Phase G, because *Add expense* opens the
  /// microphone: this is the route somebody takes when they would rather
  /// type, and it is the one these tests want — they are about what
  /// reaches storage, not about speaking.
  ///
  /// **And an `ensureVisible` first**, here and at every other dashboard
  /// quick-action tap in the suite. The hero is a ring since the home
  /// screen took the dial layout, which costs about 208 points, so the
  /// actions sit near or past the fold. `tester.tap` aims at a widget's
  /// centre and does not care whether that point is on screen: a tap
  /// below the viewport hits nothing, raises nothing, and leaves the
  /// test failing several lines later on something unrelated. That cost
  /// eight tests across three files, and none of their messages
  /// mentioned a coordinate.
  Future<void> openTheForm(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Add expense'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add expense'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enter transaction manually'));
    await tester.pumpAndSettle();
  }

  testWidgets('a transaction recorded before a relaunch is still there', (
    tester,
  ) async {
    final store = InMemoryKeyValueStore();

    await start(tester, store);
    await completeOnboarding(tester);

    await openTheForm(tester);
    await tester.enterText(find.byType(TextField).first, '34500');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Food'));
    await tester.pumpAndSettle();

    // Scrolled to, because Release 2 Phase L put a currency selector on
    // this form (§3) and the description now starts below the fold — and
    // a field past the viewport of a `ListView` is **absent from the
    // widget tree**, not merely off screen. D391's lesson, arriving from
    // a new direction.
    await tester.scrollUntilVisible(
      descriptionField(),
      160,
      // The form's own list. `scrollUntilVisible` wants exactly one
      // `Scrollable` and this screen has several, which is the idiom the
      // rest of this file already uses.
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.enterText(descriptionField(), 'Nyama choma');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save transaction'));
    await tester.pumpAndSettle();

    // It reached disk, which is the part persistence is responsible for.
    expect(
      TransactionStore(store).read().map((t) => t.description),
      contains('Nyama choma'),
    );

    // And it comes back on the next launch, on screen rather than only
    // in storage.
    //
    // Asserted by what is rendered, not by awaiting a provider's future:
    // on a container that has not been pumped yet, `read(p.future)`
    // creates a timer the fake clock never advances, and the await
    // deadlocks.
    await start(tester, store);
    await tester.scrollUntilVisible(
      find.text('Recent activity'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Nyama choma'), findsOneWidget);
    expect(find.text('-TSh 34,500'), findsOneWidget);
  });

  testWidgets('the dashboard updates when a transaction is recorded', (
    tester,
  ) async {
    // The dashboard derives its figures from transactions now, so it has
    // to notice when they change — otherwise a user records an expense
    // from the dashboard's own quick action, lands back on it, and finds
    // the totals unmoved.
    final store = InMemoryKeyValueStore();
    final container = await start(tester, store);
    await completeOnboarding(tester);

    final before = container.read(dashboardProvider).value!.expenses;

    await openTheForm(tester);
    await tester.enterText(find.byType(TextField).first, '50000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Food'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save transaction'));
    await tester.pumpAndSettle();

    final after = container.read(dashboardProvider).value!.expenses;

    expect(
      after.minorUnits,
      before.minorUnits + 50000,
      reason: 'the dashboard should have picked up the new expense',
    );
  });

  testWidgets('signing out returns to the welcome screen and stays there', (
    tester,
  ) async {
    final store = InMemoryKeyValueStore();

    await start(tester, store);
    await completeOnboarding(tester);

    await tester.tap(find.bySemanticsLabel('Profile and settings'));
    await tester.pumpAndSettle();
    // Sign out is a row in the Account section now, not a button at the
    // end of the screen.
    await tester.scrollUntilVisible(
      find.text('Sign out'),
      240,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppButton, 'Sign out').last);
    await tester.pumpAndSettle();

    expect(find.text('Continue with Google'), findsOneWidget);

    await start(tester, store);
    expect(
      find.text('Continue with Google'),
      findsOneWidget,
      reason: 'signing out must survive a relaunch too',
    );
  });

  testWidgets('a budget set before a relaunch is still there', (tester) async {
    final store = InMemoryKeyValueStore();

    await start(tester, store);
    await completeOnboarding(tester);

    await openFinanceSection(tester, 'Budgets');
    await tester.tap(find.byTooltip('Create budget'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '75000');
    await tester.pumpAndSettle();
    // `Health` is not in the first group, so it is behind *More*
    // (Release 2 Phase E). Keeping it rather than picking something on
    // the form keeps this test's own choice -- no seeded budget uses it
    // -- and puts the sheet on a persistence path.
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Health'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create budget'));
    await tester.pumpAndSettle();

    // It reached disk, which is the part persistence is responsible for.
    expect(
      BudgetStore(store).read().map((b) => b.categoryId),
      contains('health'),
    );

    // And it comes back on the next launch, on screen rather than only
    // in storage.
    await start(tester, store);
    await openFinanceSection(tester, 'Budgets');
    await BudgetsOnScreen.scrollTo(tester, find.text('Health'));

    expect(find.text('Health'), findsOneWidget);
    expect(find.textContaining('of TSh 75,000'), findsOneWidget);
  });

  testWidgets('deleting every budget does not hand back the seeded set', (
    tester,
  ) async {
    // The store records "written, even if empty", so a user who clears
    // their plans meets their own empty screen on the next launch rather
    // than six budgets they never set.
    final store = InMemoryKeyValueStore();

    final container = await start(tester, store);
    await completeOnboarding(tester);

    final repository =
        container.read(budgetRepositoryProvider) as MockBudgetRepository;

    // Driven through runAsync, not awaited directly: inside testWidgets
    // the clock is fake, and the repository's own `Future.delayed` —
    // zero or not — creates a timer nothing advances, so a bare await
    // deadlocks the test.
    await tester.runAsync(() async {
      for (final budget in repository.all.toList()) {
        await repository.delete(budget.id);
      }
    });

    expect(BudgetStore(store).read(), isEmpty);

    await start(tester, store);
    await openFinanceSection(tester, 'Budgets');

    expect(find.text('Start planning your spending.'), findsOneWidget);
  });

  testWidgets('a budget edited before a relaunch keeps its new limit', (
    tester,
  ) async {
    final store = InMemoryKeyValueStore();

    final container = await start(tester, store);
    await completeOnboarding(tester);

    final repository =
        container.read(budgetRepositoryProvider) as MockBudgetRepository;
    final food = repository.all.firstWhere((b) => b.categoryId == 'food');
    await tester.runAsync(
      () => repository.update(food.copyWith(amount: const Money(321000))),
    );

    await start(tester, store);
    await openFinanceSection(tester, 'Budgets');
    await BudgetsOnScreen.scrollTo(tester, find.text('Food'));

    expect(find.textContaining('of TSh 321,000'), findsOneWidget);
  });

  testWidgets('a goal created before a relaunch is still there', (
    tester,
  ) async {
    final store = InMemoryKeyValueStore();

    await start(tester, store);
    await completeOnboarding(tester);

    await openFinanceSection(tester, 'Goals');
    await tester.tap(find.byTooltip('Create goal'));
    await tester.pumpAndSettle();
    // The keyboard route out of the spoken-goal screen (Release 2 Phase
    // G), which is what this test is about: whether a goal reaches disk.
    await tester.tap(find.text('Enter goal manually'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Boda boda');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), '2500000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create goal'));
    await tester.pumpAndSettle();

    // It reached disk, which is the part persistence is responsible for.
    expect(
      SavingsStore(store).readGoals().map((g) => g.name),
      contains('Boda boda'),
    );

    // And it comes back on the next launch, on screen rather than only
    // in storage.
    await start(tester, store);
    await openFinanceSection(tester, 'Goals');
    await tester.dragUntilVisible(
      find.text('Boda boda'),
      find.byType(ListView).last,
      const Offset(0, -220),
    );
    await tester.pumpAndSettle();

    expect(find.text('Boda boda'), findsOneWidget);
    expect(find.text('TSh 0 of TSh 2,500,000'), findsOneWidget);
  });

  testWidgets('a contribution survives a relaunch, with its history', (
    tester,
  ) async {
    final store = InMemoryKeyValueStore();

    final container = await start(tester, store);
    await completeOnboarding(tester);

    final repository =
        container.read(savingsRepositoryProvider) as MockSavingsRepository;
    final goal = repository.allGoals.first;

    // Driven through runAsync, not awaited directly: inside testWidgets
    // the clock is fake, and the repository's own `Future.delayed` —
    // zero or not — creates a timer nothing advances, so a bare await
    // deadlocks the test.
    await tester.runAsync(
      () => repository.addMovement(
        GoalMovement(
          id: 'relaunch-movement',
          goalId: goal.id,
          kind: MovementKind.contribution,
          amount: const Money(125000),
          date: now,
          recordedAt: now,
          description: 'Before the relaunch',
        ),
      ),
    );

    expect(
      SavingsStore(store).readMovements().map((m) => m.description),
      contains('Before the relaunch'),
    );

    await start(tester, store);
    await openFinanceSection(tester, 'Goals');
    await tester.tap(find.text(goal.name));
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.text('Before the relaunch'),
      find.byType(ListView).last,
      const Offset(0, -220),
    );
    await tester.pumpAndSettle();

    expect(find.text('Before the relaunch'), findsOneWidget);
    expect(find.text('+TSh 125,000'), findsOneWidget);
  });

  testWidgets('deleting every goal does not hand back the seeded set', (
    tester,
  ) async {
    // The store records "written, even if empty", so a user who clears
    // their goals meets their own empty screen on the next launch rather
    // than four goals they never set.
    final store = InMemoryKeyValueStore();

    final container = await start(tester, store);
    await completeOnboarding(tester);

    final repository =
        container.read(savingsRepositoryProvider) as MockSavingsRepository;
    await tester.runAsync(() async {
      for (final goal in repository.allGoals.toList()) {
        await repository.delete(goal.id);
      }
    });

    expect(SavingsStore(store).readGoals(), isEmpty);
    expect(SavingsStore(store).readMovements(), isEmpty);

    await start(tester, store);
    await openFinanceSection(tester, 'Goals');

    expect(find.text('No savings goals yet.'), findsOneWidget);
  });

  testWidgets('the theme choice survives a relaunch', (tester) async {
    final store = InMemoryKeyValueStore();

    final first = await start(tester, store);
    await completeOnboarding(tester);
    first.read(themeModeProvider.notifier).set(ThemeMode.dark);
    await tester.pumpAndSettle();

    final second = await start(tester, store);
    expect(second.read(themeModeProvider), ThemeMode.dark);
  });
}

/// Opens one section of the Finance hub.
///
/// Activity, Budgets and Goals had a tab each until Stage 12; decision
/// D69 made them sections of Finance, so reaching one is two taps. The
/// first tap is on the **bar**, found by its ancestor rather than by its
/// label, because the hub's own title says "Finance" too and tapping a
/// title does nothing at all.
Future<void> openFinanceSection(WidgetTester tester, String section) async {
  await tester.tap(
    find.descendant(
      of: find.byType(AppBottomNav),
      matching: find.text('Finance'),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(section).last);
  await tester.pumpAndSettle();
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/budgets/data/mock_budget_repository.dart';
import 'package:lifepilot_finance/features/budgets/presentation/providers/budget_providers.dart';
import 'package:lifepilot_finance/features/dashboard/data/mock_dashboard_repository.dart';
import 'package:lifepilot_finance/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:lifepilot_finance/features/onboarding/data/mock_auth_repository.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/auth_providers.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';
import 'package:lifepilot_finance/features/recurring/data/mock_recurring_repository.dart';
import 'package:lifepilot_finance/features/recurring/domain/recurring_schedule.dart';
import 'package:lifepilot_finance/features/recurring/presentation/providers/recurring_providers.dart';
import 'package:lifepilot_finance/features/reports/data/mock_report_repository.dart';
import 'package:lifepilot_finance/features/reports/presentation/providers/report_providers.dart';
import 'package:lifepilot_finance/features/savings/data/mock_savings_repository.dart';
import 'package:lifepilot_finance/features/savings/presentation/providers/savings_providers.dart';
import 'package:lifepilot_finance/features/transactions/data/mock_transaction_repository.dart';
import 'package:lifepilot_finance/features/transactions/domain/transaction.dart';
import 'package:lifepilot_finance/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../core/device_seams.dart';
import '../notifications/quiet_inbox.dart';

/// Boots the real app on the repeating-money screens.
///
/// ## One transaction repository, shared
///
/// The recurring mock **generates into** the transaction mock, and the
/// harness hands the same instance to both — because the point of that
/// arrangement is that a schedule's rows appear in Activity and in the
/// reports. A second instance per provider would make the two screens
/// disagree, which is the bug `BudgetsHarness` has a paragraph about.
class RecurringHarness {
  RecurringHarness._(this.container, this.schedules, this.transactions);

  final ProviderContainer container;

  /// The live mocks, so a test can assert on stored state rather than only
  /// on what happens to be painted.
  final MockRecurringRepository schedules;
  final MockTransactionRepository transactions;

  /// A phone, not the 800x600 default — which is wider and shorter than
  /// any Android device and hides the overflow worth finding.
  static const Size phone = Size(393, 851);
  static const Size smallPhone = Size(320, 568);
  static const Size tablet = Size(600, 900);

  /// Pinned "now". The 20th, so a schedule on the 25th has something
  /// ahead of it and one on the 1st has something behind it.
  static final DateTime now = DateTime(2026, 11, 20, 10, 0);

  static Future<RecurringHarness> pump(
    WidgetTester tester, {
    String route = Routes.recurring,
    RecurringScenario scenario = RecurringScenario.seeded,
    List<RecurringSchedule>? seed,
    /// The ledger to start with. **Empty by default**, unlike the other
    /// harnesses: `MockTransactionRepository` generates a demo history of
    /// several hundred rows when it is given no seed, and a test about
    /// what a schedule wrote should not have to subtract that first. Pass
    /// a list to seed one deliberately.
    List<Transaction> ledger = const [],
    Size size = phone,
    double textScale = 1.0,
    Locale? locale,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    if (textScale != 1.0) {
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }

    final transactions = MockTransactionRepository(
      now: () => now,
      seed: ledger,
      delay: Duration.zero,
    );

    final reports = MockReportRepository(
      transactions: transactions,
      now: () => now,
      delay: Duration.zero,
    );

    final schedules = MockRecurringRepository(
      transactions: transactions,
      now: () => now,
      scenario: scenario,
      seed: seed,
      delay: Duration.zero,
    );

    final savings = MockSavingsRepository(now: () => now, delay: Duration.zero);

    // The dashboard needs budgets too, and this feature does not — but a
    // harness that boots the real app boots the real router, and the Home
    // tab is built before anything navigates away from it.
    final budgets = MockBudgetRepository(
      reports: reports,
      now: () => now,
      delay: Duration.zero,
    );

    final container = ProviderContainer(
      overrides: [
        // A test never reaches a device (R83).
        ...deviceSeams(),
        if (locale != null)
          appLanguageProvider.overrideWithValue(
            AppLanguage.forLocale(locale) ?? AppLanguage.initial,
          ),
        notificationRepositoryProvider.overrideWithValue(quietInbox()),
        clockProvider.overrideWithValue(() => now),
        authRepositoryProvider.overrideWithValue(
          MockAuthRepository(delay: Duration.zero),
        ),
        authControllerProvider.overrideWith(_SignedInAuthController.new),
        transactionRepositoryProvider.overrideWithValue(transactions),
        reportRepositoryProvider.overrideWithValue(reports),
        recurringRepositoryProvider.overrideWithValue(schedules),
        budgetRepositoryProvider.overrideWithValue(budgets),
        savingsRepositoryProvider.overrideWithValue(savings),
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

    container.read(onboardingControllerProvider.notifier).complete();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const LifePilotApp(),
      ),
    );
    await tester.pumpAndSettle();

    if (route != Routes.home) {
      container.read(routerProvider).go(route);
      await tester.pumpAndSettle();
    }

    return RecurringHarness._(container, schedules, transactions);
  }

  /// Calls a repository verb and actually waits for it.
  ///
  /// `testWidgets` fakes the clock and every mock here delays by
  /// `Duration.zero` so its loading state is real, so a `Future.delayed`
  /// fires only when the binding pumps — and `await repository.thing()`
  /// in a widget test hangs until the ten-minute timeout, reporting *did
  /// not complete*. It reads like a deadlock and is a missing pump.
  ///
  /// Anything driven through the **UI** is fine: a tap is followed by a
  /// pump. This is for the handful of assertions that are cheaper to set
  /// up by calling the repository directly.
  static Future<T> directly<T>(WidgetTester tester, Future<T> Function() work) async {
    late T result;
    await tester.runAsync(() async => result = await work());
    return result;
  }

  /// The transactions a schedule wrote, which is what this feature is
  /// responsible for.
  ///
  /// Asserted on in preference to the whole ledger: *identify recurring
  /// transactions separately from manually entered transactions* is
  /// section 5's requirement, so a test that reads them through
  /// `isRecurring` is exercising the promise rather than working around
  /// the mock's demo history.
  List<Transaction> get generated =>
      transactions.all.where((one) => one.isRecurring).toList();

  /// Scrolls the list far enough to bring [finder] into view.
  ///
  /// `.first` on a descendant finder, which is more particular than it
  /// looks. `find.byType(Scrollable).last` matched a text field's own
  /// internal scroller in Stage 53; narrowing to descendants of the
  /// `ListView` is not enough either, because a form's fields sit *inside*
  /// that list and bring their own — which fails with
  /// `Bad state: Too many elements`. Tree order puts the list's own
  /// scroller first, so `.first` names it unambiguously.
  static Future<void> scrollTo(
    WidgetTester tester,
    Finder finder, {
    /// Negative scrolls back up, for an error message a save has put
    /// above the button that caused it.
    double delta = 240,
  }) async {
    await tester.scrollUntilVisible(
      finder,
      delta,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
  }
}

class _SignedInAuthController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated(MockAuthRepository.demoUser);
}

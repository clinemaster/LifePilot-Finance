import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/budgets/data/mock_budget_repository.dart';
import 'package:lifepilot_finance/features/budgets/presentation/providers/budget_providers.dart';
import 'package:lifepilot_finance/features/dashboard/data/mock_dashboard_repository.dart';
import 'package:lifepilot_finance/features/savings/data/mock_savings_repository.dart';
import 'package:lifepilot_finance/features/savings/presentation/providers/savings_providers.dart';
import 'package:lifepilot_finance/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:lifepilot_finance/features/onboarding/data/mock_auth_repository.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/auth_providers.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';
import 'package:lifepilot_finance/features/reports/data/mock_report_repository.dart';
import 'package:lifepilot_finance/features/reports/presentation/providers/report_providers.dart';
import 'package:lifepilot_finance/features/transactions/data/mock_category_repository.dart';
import 'package:lifepilot_finance/features/transactions/data/mock_transaction_repository.dart';
import 'package:lifepilot_finance/features/transactions/domain/transaction.dart';
import 'package:lifepilot_finance/features/transactions/presentation/providers/category_providers.dart';
import 'package:lifepilot_finance/features/position/presentation/providers/position_providers.dart';
import 'package:lifepilot_finance/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../notifications/quiet_inbox.dart';
import 'package:lifepilot_finance/features/position/data/mock_position_repository.dart';

import '../position/fast_ledger.dart';
import '../core/device_seams.dart';

/// Boots the real app on the Transactions tab.
///
/// Sign-in and onboarding are seeded through their controllers rather than
/// walked through the UI: these tests are about transactions, and replaying
/// four onboarding screens before each one would make them slow and fail
/// them for unrelated reasons. The onboarding suite already covers that
/// path end to end.
///
/// The clock is pinned so "Today" and "Yesterday" are deterministic, and
/// the repositories are zero-delay so nothing waits on a simulated network.
class TransactionsHarness {
  TransactionsHarness._(this.container, this.repository);

  final ProviderContainer container;

  /// The live mock, for asserting on stored state rather than only on
  /// what happens to be painted.
  final MockTransactionRepository repository;

  /// A phone, not the 800x600 default — which is wider and shorter than
  /// any Android device and hides the overflow worth finding.
  static const Size phone = Size(393, 851);
  static const Size smallPhone = Size(320, 568);

  /// Pinned "now". A Thursday, mid-afternoon, so nothing lands on a
  /// month or year boundary by accident.
  static final DateTime now = DateTime(2026, 11, 26, 15, 30);

  static Future<TransactionsHarness> pump(
    WidgetTester tester, {
    List<Transaction>? seed,
    Size size = phone,
    bool brokenReads = false,
    // Stage 33: a route and a language, so the sweep can open the edit
    // form and the typed form in Kiswahili.
    String route = Routes.transactions,
    Locale? locale,
    /// Release 2 Phase E2. `none` by default, which is what a new account
    /// has: every picker is already full from the shipped list, and a
    /// harness that seeded a category of its own would make every
    /// existing assertion about a picker wrong for a reason that has
    /// nothing to do with the test.
    CategoryScenario categories = CategoryScenario.none,

    /// Release 2 Phase J. The accounts the form's picker offers. Null is
    /// an empty ledger, where the picker does not appear at all — which
    /// is what a person who has never set one up should see.
    MockPositionRepository? ledger,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final books = ledger ?? fastLedger(now: now);

    final repository = MockTransactionRepository(
      now: () => now,
      seed: seed,
      delay: Duration.zero,
      // Review controls' switch (Stage 23): what makes this screen's
      // error state reachable at all.
      readsFail: () => brokenReads,
      // Release 2 Phase J. Wired here rather than left to the provider,
      // because this harness builds the repository itself -- and a
      // harness whose transactions never reached the books would let a
      // test assert that recording an expense moves a balance when
      // nothing had connected the two.
      ledger: books,
    );

    // One chain, shared, as production wires it: reports read
    // transactions, budgets read reports, the dashboard reads both. A
    // fresh instance per provider is how two screens end up reporting
    // different figures for the same month.
    final reports = MockReportRepository(
      transactions: repository,
      now: () => now,
      delay: Duration.zero,
    );
    final budgets = MockBudgetRepository(
      reports: reports,
      now: () => now,
      delay: Duration.zero,
    );

    final savings = MockSavingsRepository(
      now: () => now,
      delay: Duration.zero,
    );

    final ownCategories = MockCategoryRepository(
      scenario: categories,
      readsFail: () => brokenReads,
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
        transactionRepositoryProvider.overrideWithValue(repository),
        // Release 2 Phase J. The form reads the account list, and the
        // mock's 250ms delay would be a pending timer at the end of
        // every test in this directory. A test that wants a seeded
        // ledger passes `ledger`.
        positionRepositoryProvider.overrideWithValue(books),
        categoryRepositoryProvider.overrideWithValue(ownCategories),
        reportRepositoryProvider.overrideWithValue(reports),
        budgetRepositoryProvider.overrideWithValue(budgets),
        savingsRepositoryProvider.overrideWithValue(savings),
        dashboardRepositoryProvider.overrideWithValue(
          MockDashboardRepository(
            reports: reports,
            transactions: repository,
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

    // Straight to the tab under test.
    container.read(routerProvider).go(route);
    await tester.pumpAndSettle();

    return TransactionsHarness._(container, repository);
  }

  /// An account with nothing in it.
  static Future<TransactionsHarness> pumpEmpty(WidgetTester tester) =>
      pump(tester, seed: const []);

  /// Types into the search box and lets the list settle.
  static Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField).first, query);
    await tester.pumpAndSettle();
  }

  static Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      240,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
  }
}

/// An [AuthController] that is already authenticated when built.
///
/// Calling signInWithGoogle() before the first pump would hang: inside
/// testWidgets the clock is fake, and a `Future.delayed` has nothing to
/// advance it.
class _SignedInAuthController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated(MockAuthRepository.demoUser);
}

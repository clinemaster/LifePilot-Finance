import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/core/config/auth_config.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/features/account/data/mock_account_repository.dart';
import 'package:lifepilot_finance/features/account/domain/activity.dart';
import 'package:lifepilot_finance/features/account/presentation/providers/account_providers.dart';
import 'package:lifepilot_finance/features/budgets/data/mock_budget_repository.dart';
import 'package:lifepilot_finance/features/budgets/presentation/providers/budget_providers.dart';
import 'package:lifepilot_finance/features/dashboard/data/mock_dashboard_repository.dart';
import 'package:lifepilot_finance/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:lifepilot_finance/features/onboarding/data/mock_auth_repository.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/auth_providers.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';
import 'package:lifepilot_finance/features/reports/data/mock_report_repository.dart';
import 'package:lifepilot_finance/features/reports/presentation/providers/report_providers.dart';
import 'package:lifepilot_finance/features/savings/data/mock_savings_repository.dart';
import 'package:lifepilot_finance/features/savings/presentation/providers/savings_providers.dart';
import 'package:lifepilot_finance/features/transactions/data/mock_transaction_repository.dart';
import 'package:lifepilot_finance/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:lifepilot_finance/core/platform/link_opener.dart';
import 'package:material_ui/material_ui.dart';

import '../notifications/quiet_inbox.dart';
import '../core/device_seams.dart';

/// Boots the real app on a settings screen.
///
/// The profile the screens read comes from the onboarding controller, as
/// it does in the app: these tests exercise the settings over a
/// completed setup rather than over a stub.
class SettingsHarness {
  SettingsHarness._(this.container, this.store, this.opener, this.account);

  final ProviderContainer container;

  /// The account's own rights, played locally — Stage 13. Held so a test
  /// can assert that a request *happened* rather than only that a screen
  /// changed, which for *delete my account* is the difference that
  /// matters.
  final MockAccountRepository account;

  /// The storage behind the preferences, for relaunch tests.
  final KeyValueStore store;

  /// The fake link opener, and the record of what it was handed.
  ///
  /// Stage 21. The export's whole point is that somebody can
  /// collect it, so *which link was opened* is the assertion that
  /// matters — a button that opened the wrong one would hand over
  /// the wrong file.
  final FakeLinkOpener opener;

  /// A configuration with a Google client id in it, for the screens whose
  /// copy differs on a configured build. The repository stays the mock, so
  /// nothing here touches a platform channel.
  static const AuthConfig googleConfigured = AuthConfig(
    serverClientId: '000-test.apps.googleusercontent.com',
  );

  static const Size phone = Size(393, 851);
  static const Size smallPhone = Size(320, 568);

  static final DateTime now = DateTime(2026, 11, 26, 15, 30);

  static Future<SettingsHarness> pump(
    WidgetTester tester, {
    String route = Routes.settings,
    KeyValueStore? store,
    Size size = phone,
    AuthConfig config = const AuthConfig(),
    MockAccountScenario accountScenario = MockAccountScenario.normal,
    FakeLinkOpener? opener,
    // Stage 31: the account's own history, for the activity screen. Null
    // takes the mock's seeded history, which is what a reviewer sees.
    List<AccountEvent>? history,
    bool readsFail = false,
    // Stage 31: for the screens whose words are the app's rather than the
    // server's, which is every screen that reads an audit event.
    Locale? locale,
    // Pinning a controller to one state, for a screen with states a
    // working mock never reaches — a download that ran out of room, say.
    // Applied **last**, so a test's own override wins over the harness's.
    List<Override> extra = const [],
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final keyValue = store ?? InMemoryKeyValueStore();
    final links = opener ?? FakeLinkOpener();

    final transactions = MockTransactionRepository(
      now: () => now,
      seed: const [],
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
      delay: Duration.zero,
    );
    final savings = MockSavingsRepository(now: () => now, delay: Duration.zero);

    final account = MockAccountRepository(
      now: () => now,
      strings: lookupAppStrings(const Locale('en')),
      delay: Duration.zero,
      scenario: accountScenario,
      history: history,
      readsFail: () => readsFail,
    );

    final container = ProviderContainer(
      overrides: [
        notificationRepositoryProvider.overrideWithValue(quietInbox()),
        if (locale != null)
          appLanguageProvider.overrideWithValue(
            AppLanguage.forLocale(locale) ?? AppLanguage.initial,
          ),
        clockProvider.overrideWithValue(() => now),
        accountRepositoryProvider.overrideWithValue(account),
        keyValueStoreProvider.overrideWithValue(keyValue),
        ...deviceSeams(opener: links),
        authConfigProvider.overrideWithValue(config),
        authRepositoryProvider.overrideWithValue(
          MockAuthRepository(delay: Duration.zero),
        ),
        authControllerProvider.overrideWith(_SignedInAuthController.new),
        transactionRepositoryProvider.overrideWithValue(transactions),
        reportRepositoryProvider.overrideWithValue(reports),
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
        ...extra,
      ],
    );
    addTearDown(container.dispose);

    // A completed setup, so the profile the settings read is a real one.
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

    return SettingsHarness._(container, keyValue, links, account);
  }

  /// Scrolls the screen until [finder] is visible, if it is not already.
  static Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isNotEmpty) return;
    await tester.dragUntilVisible(
      finder,
      find.byType(ListView).last,
      const Offset(0, -220),
    );
    await tester.pumpAndSettle();
  }

  /// Opens one of the hub's rows.
  static Future<void> open(WidgetTester tester, String row) async {
    await scrollTo(tester, find.text(row));
    await tester.tap(find.text(row));
    await tester.pumpAndSettle();
  }
}

class _SignedInAuthController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated(MockAuthRepository.demoUser);
}

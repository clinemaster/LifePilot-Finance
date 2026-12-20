import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/onboarding/data/mock_auth_repository.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/auth_providers.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';
import 'package:lifepilot_finance/features/position/presentation/providers/position_providers.dart';
import 'package:lifepilot_finance/features/statements/data/mock_statements_repository.dart';
import 'package:lifepilot_finance/features/statements/presentation/providers/statement_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../core/device_seams.dart';
import '../notifications/quiet_inbox.dart';
import '../position/fast_ledger.dart';

/// Boots the real app with a year of statements behind it.
///
/// Everything is wired as production wires it — the real router, the real
/// screens, the real providers — and `MockStatementsRepository` plays the
/// server by **summing dated postings**. That is what makes these tests
/// worth anything: every figure on these screens is a derived one, and a
/// mock holding finished statements would let a screen be reviewed
/// against arithmetic that does not ship.
class StatementsHarness {
  StatementsHarness._(this.container, this.statements, this.store);

  final ProviderContainer container;

  /// The live mock, so a test can assert on what was actually kept in the
  /// filing cabinet rather than only on what is painted.
  final MockStatementsRepository statements;

  final InMemoryKeyValueStore store;

  static const Size phone = Size(393, 851);
  static const Size smallPhone = Size(320, 568);
  static const Size narrowTall = Size(360, 800);

  /// Pinned "now". Mid-December, so the seeded year has twelve months of
  /// records behind it and the current month is not the first — which is
  /// what makes the comparative screen's default comparison non-empty.
  static final DateTime now = DateTime(2026, 12, 20, 11, 30);

  static Future<StatementsHarness> pump(
    WidgetTester tester, {
    String route = Routes.statements,
    List<MockPosting>? seed,
    bool brokenReads = false,
    Size size = phone,
    double textScale = 1.0,
    Locale? locale,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final statements = MockStatementsRepository(
      now: () => now,
      delay: Duration.zero,
      seed: seed,
      readsFail: () => brokenReads,
    );
    final store = InMemoryKeyValueStore();

    final container = ProviderContainer(
      overrides: [
        notificationRepositoryProvider.overrideWithValue(quietInbox()),
        clockProvider.overrideWithValue(() => now),
        if (locale != null)
          appLanguageProvider.overrideWithValue(
            AppLanguage.forLocale(locale) ?? AppLanguage.initial,
          ),
        keyValueStoreProvider.overrideWithValue(store),
        authRepositoryProvider.overrideWithValue(
          MockAuthRepository(delay: Duration.zero),
        ),
        authControllerProvider.overrideWith(_SignedIn.new),
        statementsRepositoryProvider.overrideWithValue(statements),
        // The dashboard boots first and reads a position; without this it
        // leaves a 250ms timer pending and every test here fails on a
        // timer it has nothing to do with. The arrangement
        // `test/position/fast_ledger.dart` exists for.
        positionRepositoryProvider.overrideWithValue(fastLedger(now: now)),
        ...deviceSeams(),
      ],
    );
    addTearDown(container.dispose);

    container.read(onboardingControllerProvider.notifier).complete();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: const LifePilotApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Whatever the dashboard threw while booting, taken so a statement
    // test asserts on its own screen.
    tester.takeException();

    if (route != Routes.home) {
      container.read(routerProvider).go(route);
      await tester.pumpAndSettle();
    }

    return StatementsHarness._(container, statements, store);
  }

  /// Scrolls the screen's own list far enough to bring [finder] into view.
  static Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    final list = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );

    await tester.scrollUntilVisible(
      finder,
      240,
      scrollable: list.evaluate().isEmpty ? null : list.first,
    );
    await tester.pumpAndSettle();
  }
}

class _SignedIn extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated(MockAuthRepository.demoUser);
}

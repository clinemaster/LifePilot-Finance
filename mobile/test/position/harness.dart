import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/onboarding/data/mock_auth_repository.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/auth_providers.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';
import 'package:lifepilot_finance/features/position/data/mock_position_repository.dart';
import 'package:lifepilot_finance/features/position/presentation/providers/position_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../core/device_seams.dart';
import '../notifications/quiet_inbox.dart';

/// Boots the real app with a financial position in front of it.
///
/// Everything is wired as production wires it — the real router, the real
/// screens, the real providers — and `MockPositionRepository` plays the
/// server, **double entry included**. That last part is why these tests
/// are worth anything: the figures on these screens are derived ones, and
/// a mock that stored a balance instead of posting entries would let a
/// screen be reviewed against arithmetic that does not ship.
class PositionHarness {
  PositionHarness._(this.container, this.position, this.store);

  final ProviderContainer container;

  /// The live mock, so a test can assert on what was actually posted
  /// rather than only on what is painted.
  final MockPositionRepository position;

  final InMemoryKeyValueStore store;

  /// A phone, not the 800x600 default, which is wider and shorter than
  /// any Android device and hides the overflow worth finding.
  static const Size phone = Size(393, 851);
  static const Size smallPhone = Size(320, 568);
  static const Size narrowTall = Size(360, 800);

  /// Pinned "now". Every effective date in these tests is relative to it,
  /// which is what makes "not in the future" exact.
  static final DateTime now = DateTime(2026, 12, 20, 11, 30);

  static Future<PositionHarness> pump(
    WidgetTester tester, {
    String route = Routes.position,
    List<HeldRecord>? seed,
    bool brokenReads = false,
    Size size = phone,
    double textScale = 1.0,
    Locale? locale,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final position = MockPositionRepository(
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
        positionRepositoryProvider.overrideWithValue(position),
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

    // Whatever the dashboard threw while booting, taken so a position
    // test asserts on its own screen — the arrangement `WalletHarness`
    // settled, and for the same reason.
    tester.takeException();

    if (route != Routes.home) {
      container.read(routerProvider).go(route);
      await tester.pumpAndSettle();
    }

    return PositionHarness._(container, position, store);
  }

  /// The fields that turn typing into money, in the order they appear.
  ///
  /// Found through the widget that owns them rather than by position in
  /// the tree: `find.byType(TextField).last` is the **description** on
  /// every form in this feature, and a test that types an amount into a
  /// note field and then asserts the balance is a test that fails for a
  /// reason nowhere near the change. Release 2 Phase G's lesson, which
  /// `test/transactions/transaction_crud_test.dart` records.
  static Finder amounts() => find.descendant(
    of: find.byType(AmountField),
    matching: find.byType(TextField),
  );

  /// Scrolls the screen's own list far enough to bring [finder] into view.
  static Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    final list = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );

    await tester.scrollUntilVisible(
      finder,
      240,
      scrollable: list.evaluate().isEmpty
          ? find.byType(Scrollable).first
          : list.first,
    );
    await tester.pumpAndSettle();
  }
}

/// One record, with only the parts a test cares about spelled out.
///
/// It carries **no balance**, which is the whole arrangement: a balance
/// lives in the entries, so a seeded record starts at zero and a test that
/// wants a figure posts for it through the repository the way a screen
/// does.
HeldRecord record({
  required String id,
  required String kind,
  String name = 'CRDB current',
  String category = 'bank',
  String counterparty = '',
  int rateBasisPoints = 0,
  int originalMinor = 0,
  Currency currency = Currency.tzs,
  DateTime? effectiveOn,
  DateTime? acquiredOn,
}) => HeldRecord(
  id: id,
  kind: kind,
  name: name,
  category: category,
  counterparty: counterparty,
  rateBasisPoints: rateBasisPoints,
  originalMinor: originalMinor,
  currency: currency,
  effectiveOn: effectiveOn ?? DateTime(2026, 1, 15),
  acquiredOn: acquiredOn,
);

class _SignedIn extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated(MockAuthRepository.demoUser);
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/notifications/presentation/providers/notification_providers.dart';
import 'package:lifepilot_finance/features/onboarding/data/mock_auth_repository.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/auth_providers.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../api/recording_notifier.dart';
import '../notifications/quiet_inbox.dart';

/// Boots the whole app in one language, on one screen, at one size.
///
/// ## Why a harness of its own
///
/// Every feature already has one, and each knows how to seed its own
/// data. What none of them does is open *every* screen in Kiswahili and
/// check it still fits — and that is the test these screens actually
/// need, because Kiswahili sentences are routinely a third longer than
/// their English originals. "Mark all read" became "Weka zote kama
/// zimesomwa" and overflowed the inbox's own app bar by 41 pixels, and
/// nothing in the English suite could have caught it.
class L10nHarness {
  L10nHarness._(this.container);

  final ProviderContainer container;

  /// A phone, and the narrowest one still in common use in the launch
  /// market. Both, because the overflow that matters is the one on the
  /// smaller screen.
  static const Size phone = Size(393, 851);
  static const Size smallPhone = Size(320, 568);

  static final DateTime now = DateTime(2026, 11, 26, 9, 30);

  static Future<L10nHarness> pump(
    WidgetTester tester, {
    required AppLanguage language,
    String route = Routes.home,
    Size size = phone,
    ThemeMode theme = ThemeMode.light,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    DateTime clock() => now;

    // Seeded in the store rather than set afterwards, because
    // `ThemeModeController.build` reads it once — and because the
    // contrast of a screen is a property of its first frame, not of
    // one after a rebuild.
    final store = InMemoryKeyValueStore();
    await store.setString('settings.themeMode', theme.name);

    // Deliberately few overrides: the clock, the storage, a session,
    // and the two device seams a screen reaches for on its own (the
    // tray, and the inbox a quiet one needs). Everything else is the
    // app's own wiring, which is the
    // point — the repositories build themselves from
    // `dateLabelsProvider`, so a language change rebuilds them and the
    // group headings they produce ("Leo", "Jana") come back in the new
    // language. A harness that handed them repositories of its own
    // would quietly test English labels on a Kiswahili screen.
    final container = ProviderContainer(
      overrides: [
        notificationRepositoryProvider.overrideWithValue(quietInbox()),
        // The notification settings screen asks the tray for its
        // permission in `initState`, and the real one is a platform
        // channel with nothing behind it in a test. Overridden here
        // rather than per sweep because the device seams exist exactly
        // so a test does not have to reach a device.
        //
        // Stage 39, and the reason this had gone unnoticed for seven
        // stages: the channel answers **after the test body ends**, so
        // the Kiswahili sweep never saw it — its
        // `expect(tester.takeException(), isNull)` had already run and
        // passed. A sweep that drains time before finishing (the
        // accessibility one does) is what surfaced it.
        deviceNotifierProvider.overrideWithValue(RecordingNotifier()),
        clockProvider.overrideWithValue(clock),
        keyValueStoreProvider.overrideWithValue(store),
        authRepositoryProvider.overrideWithValue(
          MockAuthRepository(delay: Duration.zero),
        ),
        // A session, so the profile the language is read from exists.
        // Walking four onboarding screens before every one of these
        // would make the suite slow and fail it for reasons that have
        // nothing to do with language.
        authControllerProvider.overrideWith(_SignedInAuthController.new),
      ],
    );
    addTearDown(container.dispose);

    final onboarding = container.read(onboardingControllerProvider.notifier);
    onboarding.complete();
    onboarding.updateLanguage(language);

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

    return L10nHarness._(container);
  }

  /// Drags every scrollable on screen to its end.
  ///
  /// An overflow below the fold is still an overflow, and a screen that
  /// only fits because its bottom half was never laid out is not a
  /// screen that fits.
  static Future<void> scrollThrough(WidgetTester tester) async {
    final scrollables = find.byType(Scrollable);
    if (scrollables.evaluate().isEmpty) return;

    await tester.drag(scrollables.last, const Offset(0, -3000));
    await tester.pumpAndSettle();
  }
}

/// A session, without walking onboarding before every test.
class _SignedInAuthController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated(MockAuthRepository.demoUser);
}

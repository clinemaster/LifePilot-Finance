import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/notifications/data/mock_notification_repository.dart';
import 'package:lifepilot_finance/features/notifications/presentation/providers/notification_providers.dart';
import 'package:lifepilot_finance/features/onboarding/data/mock_auth_repository.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/auth_providers.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../api/recording_notifier.dart';
import '../core/device_seams.dart';

/// Boots the real app on the inbox, or on the notification settings.
///
/// Phase 2 Stage 28, risk **R48**. Both screens needed a server until
/// this stage — `notificationRepositoryProvider` answered null without
/// one — so neither could be looked at in the build this project is
/// reviewed in, and neither had a widget test that used the app's own
/// mock. This harness is the mock build, with the phone replaced by
/// something that records what it was asked to do.
class NotificationHarness {
  NotificationHarness._(this.container, this.repository, this.phone);

  final ProviderContainer container;

  /// The inbox, played locally. Held so a test can assert what was
  /// actually asked of it rather than only what the screen shows.
  final MockNotificationRepository repository;

  /// The handset, which records instead of ringing.
  final RecordingNotifier phone;

  static const Size phoneSize = Size(393, 851);

  static final DateTime now = DateTime(2026, 12, 10, 9, 30);

  static Future<NotificationHarness> pump(
    WidgetTester tester, {
    String route = Routes.notifications,
    MockNotificationScenario scenario = MockNotificationScenario.normal,
    Locale locale = const Locale('en'),
    bool readsFail = false,
    Size size = phoneSize,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final notifier = RecordingNotifier();
    final repository = MockNotificationRepository(
      now: () => now,
      strings: lookupAppStrings(locale),
      scenario: scenario,
      delay: Duration.zero,
      readsFail: () => readsFail,
    );

    final container = ProviderContainer(
      overrides: [
        clockProvider.overrideWithValue(() => now),
        keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
        appLanguageProvider.overrideWithValue(
          AppLanguage.forLocale(locale) ?? AppLanguage.initial,
        ),
        notificationRepositoryProvider.overrideWithValue(repository),
        ...deviceSeams(notifier: notifier),
        authRepositoryProvider.overrideWithValue(
          MockAuthRepository(delay: Duration.zero),
        ),
        authControllerProvider.overrideWith(_SignedInAuthController.new),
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

    container.read(routerProvider).go(route);
    await tester.pumpAndSettle();

    return NotificationHarness._(container, repository, notifier);
  }
}

class _SignedInAuthController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated(MockAuthRepository.demoUser);
}

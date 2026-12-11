import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/core/config/auth_config.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/features/onboarding/data/mock_auth_repository.dart';
import 'package:lifepilot_finance/features/onboarding/domain/auth_repository.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/auth_providers.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';

import '../notifications/quiet_inbox.dart';
import '../core/device_seams.dart';

/// Boots the real app — real router, real providers — with only the auth
/// repository swapped.
///
/// Testing through [LifePilotApp] rather than mounting screens directly is
/// what makes these tests worth having: the redirect guard, the provider
/// wiring and the screens are exercised together, which is where this
/// feature's actual behaviour lives. A test that pumps `ProfileSetupScreen`
/// on its own would pass even if the router never routed to it.
class OnboardingHarness {
  OnboardingHarness._(this.container);

  final ProviderContainer container;

  /// How long the fake provider sheet takes.
  ///
  /// Zero for tests that only care about the outcome. A real duration for
  /// the loading-state test, which needs a window in which the spinner is
  /// on screen.
  /// A configuration with a Google client id in it, for the tests that
  /// check what a real build says. Nothing in a test reaches the plugin:
  /// [repository] stays the mock, so this only drives the copy that differs
  /// between a demo build and a configured one.
  static const AuthConfig googleConfigured = AuthConfig(
    serverClientId: '000-test.apps.googleusercontent.com',
  );

  static Future<OnboardingHarness> pump(
    WidgetTester tester, {
    // Stage 33: for the layout sweep. These four screens are the first
    // anybody sees, and nothing had ever drawn them at 2.0x text.
    Size? size,
    MockAuthScenario scenario = MockAuthScenario.success,
    Duration authDelay = Duration.zero,
    AuthConfig config = const AuthConfig(),
    AuthRepository? repository,
    // Stage 39: for the accessibility sweep. These four screens are the
    // first anybody sees and nothing had ever measured their contrast,
    // in either theme.
    ThemeMode theme = ThemeMode.light,
  }) async {
    if (size != null) {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
    }

    // Seeded before the pump, because `ThemeModeController.build` reads
    // it once — and the contrast of a screen is a property of its first
    // frame.
    final store = InMemoryKeyValueStore();
    await store.setString('settings.themeMode', theme.name);

    final container = ProviderContainer(
      overrides: [
        // A test never reaches a device (R83).
        ...deviceSeams(),
        keyValueStoreProvider.overrideWithValue(store),
        notificationRepositoryProvider.overrideWithValue(quietInbox()),
        authConfigProvider.overrideWithValue(config),
        authRepositoryProvider.overrideWithValue(
          repository ??
              MockAuthRepository(scenario: scenario, delay: authDelay),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(mockAuthScenarioProvider.notifier).select(scenario);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const LifePilotApp(),
      ),
    );
    await tester.pumpAndSettle();

    return OnboardingHarness._(container);
  }

  AuthState get authState => container.read(authControllerProvider);

  OnboardingState get onboarding =>
      container.read(onboardingControllerProvider);

  /// Taps "Continue with Google" and lets the flow settle.
  Future<void> signIn(WidgetTester tester) async {
    // Scrolled into view first (Stage 33): at 2.0x text the welcome
    // screen's only button sits 268 logical pixels below the fold, so a
    // tap at its centre lands outside the render tree. The screen
    // scrolls — the sweep proves it raises no overflow — but a test has
    // to scroll with it.
    final button = find.text('Continue with Google');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  /// Signs in and walks to the preferences step.
  Future<void> reachPreferences(WidgetTester tester) async {
    await signIn(tester);
    await next(tester);
  }

  /// Taps *Continue*, scrolling to it first for the reason `signIn` does.
  Future<void> next(WidgetTester tester) async {
    final button = find.text('Continue').first;
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  /// Signs in and walks to the review step.
  Future<void> reachCompletion(WidgetTester tester) async {
    await reachPreferences(tester);
    await next(tester);
  }
}

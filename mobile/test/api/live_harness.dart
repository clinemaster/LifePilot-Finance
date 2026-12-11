import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/core/api/api_client.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/notifications/domain/device_notifier.dart';
import 'package:lifepilot_finance/features/notifications/presentation/providers/notification_providers.dart';
import 'package:lifepilot_finance/features/onboarding/data/mock_auth_repository.dart';
import 'package:lifepilot_finance/features/onboarding/domain/auth_user.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/auth_providers.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_backend.dart';
import '../core/device_seams.dart';

/// Boots the real app against a fake server.
///
/// Only `apiClientProvider` is overridden. Everything else is production
/// wiring: the transaction repository chooses the API path because a
/// client exists, and the report, budget and dashboard repositories read
/// that same repository, so this exercises the real decision rather than a
/// test-shaped one.
class LiveHarness {
  LiveHarness._(this.container, this.backend);

  final ProviderContainer container;
  final FakeBackend backend;

  static const Size phone = Size(393, 851);
  static const Size smallPhone = Size(320, 568);

  static final DateTime now = DateTime(2026, 11, 26, 15, 30);

  static Future<LiveHarness> pump(
    WidgetTester tester, {
    required FakeBackend backend,
    String route = Routes.transactions,
    Size size = phone,
    List<Override> overrides = const [],
    bool withNotifications = false,
    // Passed through `deviceSeams` rather than added beside it: a
    // container given one provider twice throws, and this harness takes
    // overrides from its callers (Stage 40, R83).
    DeviceNotifier? notifier,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [
        // A test never reaches a device (R83).
        ...deviceSeams(notifier: notifier),
        clockProvider.overrideWithValue(() => now),
        authRepositoryProvider.overrideWithValue(
          MockAuthRepository(delay: Duration.zero),
        ),
        authControllerProvider.overrideWith(_SignedInAuthController.new),
        apiClientProvider.overrideWithValue(backend.apiClient()),
        // The app syncs notifications when it launches and whenever it
        // resumes. That is real behaviour and has its own tests; here
        // it would be background traffic landing in the middle of
        // whichever request a test is actually asking about.
        if (!withNotifications)
          notificationRepositoryProvider.overrideWithValue(null),
        ...overrides,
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

    return LiveHarness._(container, backend);
  }

  /// Scrolls the list to the bottom, which is what asks for another page.
  static Future<void> scrollToEnd(WidgetTester tester) async {
    await tester.drag(find.byType(ListView).last, const Offset(0, -4000));
    await tester.pumpAndSettle();
  }
}

/// A session, without walking four onboarding screens before every test.
class _SignedInAuthController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated(
    AuthUser(
      id: 'google-uid-1',
      displayName: 'Amina Hassan',
      email: 'amina.hassan@gmail.com',
    ),
  );
}

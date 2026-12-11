import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/dashboard/data/mock_dashboard_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/onboarding/data/mock_auth_repository.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/auth_providers.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';

import '../core/device_seams.dart';
import '../notifications/quiet_inbox.dart';
import 'harness.dart';

/// The first screen of the app, at three sizes and three text scales.
///
/// ## Why this did not exist until Stage 13
///
/// Every module added in Phase 2 brought a sweep of its own — the
/// wallet's, the notepad's, Module C's — and the screens that predate
/// them never got one. So the dashboard, which is where everybody lands,
/// was the only part of the app whose layout nothing checked.
///
/// Module C's sweep found that from the outside: its harness boots the
/// real app, the app opens on the dashboard, and twenty-one of its cases
/// were failing on exceptions **the dashboard** had thrown. That was
/// recorded as **R54** in Stage 11, left alone in Stage 12 as somebody
/// else's defect, and is fixed here with the sweep that should have
/// caught it.
///
/// ## What it holds
///
/// An overflow is an exception, and a screen that threw one is a screen
/// with content nobody can see. Checked portably rather than with a
/// screenshot, for the reason `CLAUDE.md` gives: font hinting differs
/// between machines, so a golden fails on CI for reasons that have
/// nothing to do with the design.
void main() {
  const sizes = <String, Size>{
    'a small phone': Size(320, 568),
    'a phone': Size(393, 851),
    'a narrow tall phone': Size(360, 780),
  };

  /// Android's font-size setting reaches 1.3 in Display size and 2.0 with
  /// accessibility sizes on.
  const scales = <double>[1.0, 1.3, 2.0];

  for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
    for (final scale in scales) {
      group('$name at ${scale}x text', () {
        Future<void> open(
          WidgetTester tester, {
          MockDataMode data = MockDataMode.populated,
        }) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          await DashboardHarness.pump(tester, size: size, data: data);
        }

        void fits(WidgetTester tester, String what) {
          expect(tester.takeException(), isNull, reason: what);
        }

        testWidgets('the dashboard, as far as it scrolls', (tester) async {
          await open(tester);
          fits(tester, 'the top of the dashboard');

          // Every section, not only the ones above the fold: the budget
          // card and the trend legend — the two that overflowed — are
          // both further down.
          await DashboardHarness.scrollTo(tester, find.text('Recent activity'));
          fits(tester, 'the whole dashboard');
        });

        testWidgets('and an empty one', (tester) async {
          await open(tester, data: MockDataMode.empty);
          fits(tester, 'the empty dashboard');
        });
      });
    }
  }
  group("the app's own data, which no harness was sweeping", () {
    /// **Why this group exists** (Stage 32).
    ///
    /// Every sweep in this project overrides the repositories it sweeps,
    /// each with its own seed and its own pinned clock — which means no
    /// sweep had ever drawn the state **a build with no backend actually
    /// starts in**. The budget card above passed at 2.0x text for nine
    /// stages, and the same card overflowed by up to 141 pixels the
    /// moment a different clock put the month over its limit: *Close to
    /// limit* is a wider label than *On track*, and an inflexible child
    /// asks for its intrinsic width.
    ///
    /// Stage 31's notification harness found it by accident, because it
    /// is the only one that overrides nothing financial. This is that
    /// accident, written down as a test: the app, its own mocks, nothing
    /// seeded.
    // Two months, because the mock generates a month's activity from the
    // clock and the budget status it produces is what decides how wide
    // the longest label on the screen is. November was the only month any
    // sweep had ever drawn; December is the one that overflowed.
    final months = <DateTime>[
      DateTime(2026, 11, 26, 9, 30),
      DateTime(2026, 12, 10, 9, 30),
    ];

    for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
      for (final locale in const [Locale('en'), Locale('sw')]) {
        for (final month in months) {
          testWidgets(
            '$name at 2.0x text in ${locale.languageCode}, '
            'in ${month.month}/${month.year}',
            (tester) async {
              tester.platformDispatcher.textScaleFactorTestValue = 2.0;
              addTearDown(
                tester.platformDispatcher.clearTextScaleFactorTestValue,
              );

              await ownDataApp(
                tester,
                size: size,
                locale: locale,
                now: month,
              );

              expect(tester.takeException(), isNull, reason: '$name / $locale');
            },
          );
        }
      }
    }
  });
}

/// The app with **nothing seeded**: the clock, a signed-in session, a
/// quiet inbox and a handset that records. Every figure on screen is the
/// app's own mock deciding what a demo build holds.
Future<void> ownDataApp(
  WidgetTester tester, {
  required Size size,
  required Locale locale,
  required DateTime now,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(() => now),
      appLanguageProvider.overrideWithValue(
        AppLanguage.forLocale(locale) ?? AppLanguage.initial,
      ),
      keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
      notificationRepositoryProvider.overrideWithValue(quietInbox()),
      // Every seam, not just the tray (Stage 40, R83). This file
      // boots the app itself rather than through a harness, so it
      // had the same hole and only one of the six plugged.
      ...deviceSeams(),
      authRepositoryProvider.overrideWithValue(
        MockAuthRepository(delay: Duration.zero),
      ),
      authControllerProvider.overrideWith(_SignedIn.new),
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
}

class _SignedIn extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated(MockAuthRepository.demoUser);
}

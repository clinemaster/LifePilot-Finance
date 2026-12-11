import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/notifications/data/mock_notification_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// The inbox and the notification settings, at every size and text size a
/// phone actually has.
///
/// ## Why these two were the likeliest to fail
///
/// Nothing swept them before — Stage 28 gave them their first mock, and
/// the sweeps that exist were written per feature by the stages that
/// built those features. These two screens draw:
///
/// - **thirteen notice shapes**, each a title and a body with figures in
///   them, written by `NoticeWording` at whatever length the reader's
///   language makes them;
/// - **a switch beside a sentence**, eight times, where the sentence is
///   an *example* of a notification — *"You have used 90% of your Food
///   budget"* — which is the longest subtitle in the product;
/// - a time and a day picker that appear only when a reminder channel is
///   on, which is a row that exists in one state and not the other.
///
/// Phase 2 Stage 32.
void main() {
  const sizes = <String, Size>{
    'a phone': Size(393, 851),
    'a small phone': Size(320, 568),
    'a narrow tall phone': Size(360, 780),
  };

  const scales = <double>[1.0, 1.3, 2.0];

  for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
    for (final scale in scales) {
      group('$name at ${scale}x text', () {
        Future<void> check(
          WidgetTester tester,
          String route, {
          Locale locale = const Locale('en'),
        }) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          await NotificationHarness.pump(
            tester,
            route: route,
            size: size,
            locale: locale,
          );

          expect(tester.takeException(), isNull, reason: '$route at $scale');
        }

        testWidgets(
          'the inbox, with one of every notice',
          (tester) => check(tester, Routes.notifications),
        );

        testWidgets(
          'and in Kiswahili',
          (tester) => check(
            tester,
            Routes.notifications,
            locale: const Locale('sw'),
          ),
        );

        testWidgets(
          'the settings, with every switch',
          (tester) => check(tester, Routes.settingsNotifications),
        );

        testWidgets(
          'and in Kiswahili',
          (tester) => check(
            tester,
            Routes.settingsNotifications,
            locale: const Locale('sw'),
          ),
        );
      });
    }
  }

  group('the empty inbox', () {
    // The state a build with no backend showed for twenty stages, and the
    // one with the most vertical text on the least content.
    for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
      testWidgets('fits $name at 2.0x text', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        await NotificationHarness.pump(
          tester,
          size: size,
          locale: const Locale('sw'),
          scenario: MockNotificationScenario.emptyInbox,
        );

        expect(tester.takeException(), isNull);
      });
    }
  });
}

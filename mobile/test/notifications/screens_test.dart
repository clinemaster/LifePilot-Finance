import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/notifications/data/mock_notification_repository.dart';
import 'package:lifepilot_finance/features/notifications/domain/notification_settings.dart';
import 'package:lifepilot_finance/features/settings/presentation/widgets/settings_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// The two screens that needed a server until Stage 28.
///
/// Risk **R48**. Neither had a widget test over the app's own mock,
/// because there was no mock: the inbox was permanently empty and the
/// settings screen called a controller that returned at once, so every
/// switch snapped back with no error and no explanation.
void main() {
  group('the inbox', () {
    testWidgets('shows what the account has been told', (tester) async {
      await NotificationHarness.pump(tester);

      // The *written* sentence, not the one the server stored: the mock
      // sends `document_expiring` with a title and a day count, and
      // `NoticeWording` writes the words. The stored English title is
      // "National ID expires in 21 days", so this text can only come
      // from the template being read.
      expect(find.text('National ID expires soon'), findsOneWidget);
      expect(find.text('Food budget reached'), findsOneWidget);
    });

    testWidgets('in Kiswahili, in the reader\'s language and not the server\'s',
        (tester) async {
      await NotificationHarness.pump(tester, locale: const Locale('sw'));

      // The same row, in the language in force *now* — which is the
      // whole argument for sending a template rather than a sentence
      // (`NoticeWording`), and could not be looked at without a backend
      // until this stage.
      expect(find.text('National ID inaisha karibuni'), findsOneWidget);
    });

    testWidgets('a quiet account says there is nothing to read',
        (tester) async {
      await NotificationHarness.pump(
        tester,
        scenario: MockNotificationScenario.emptyInbox,
      );

      expect(find.text('Nothing to read'), findsOneWidget);
    });

    testWidgets('and a read that fails says so', (tester) async {
      // The state every list has. Before Stage 23 nine mocks could not
      // produce it; this was the thirteenth, which could not produce
      // anything at all.
      await NotificationHarness.pump(tester, readsFail: true);

      expect(
        find.text('We could not load your notifications'),
        findsOneWidget,
      );
    });

    testWidgets('marking all read clears the unread count', (tester) async {
      final harness = await NotificationHarness.pump(tester);

      await tester.tap(find.text('Mark all read'));
      await tester.pumpAndSettle();

      expect((await harness.repository.inbox()).unreadCount, 0);
    });
  });

  group('the settings, which did nothing', () {
    testWidgets('a switch moves, and the change reaches the repository',
        (tester) async {
      final harness = await NotificationHarness.pump(
        tester,
        route: Routes.settingsNotifications,
      );

      expect((await harness.repository.settings()).quietContent, isTrue);

      await _tapSwitchBeside(tester, 'Hide amounts');

      // The defect this closes: the controller returned at once while
      // the repository was null, so the switch sprang back and nothing
      // said why.
      expect((await harness.repository.settings()).quietContent, isFalse);
      expect(_switchBeside(tester, 'Hide amounts').value, isFalse);
    });

    testWidgets('a channel can be turned on', (tester) async {
      final harness = await NotificationHarness.pump(
        tester,
        route: Routes.settingsNotifications,
      );

      await _tapSwitchBeside(tester, 'Monthly summary');

      final settings = await harness.repository.settings();
      expect(settings.channels[NoticeChannel.monthlySummary], isTrue);
      // And the rest are untouched, because the change was partial.
      expect(settings.quietContent, isTrue);
    });

    testWidgets('a save that fails says so and puts the switch back',
        (tester) async {
      final harness = await NotificationHarness.pump(
        tester,
        route: Routes.settingsNotifications,
        scenario: MockNotificationScenario.savingFails,
      );

      await _tapSwitchBeside(tester, 'Hide amounts');

      expect(
        find.text('We could not save that. Please try again.'),
        findsOneWidget,
      );
      expect(_switchBeside(tester, 'Hide amounts').value, isTrue);
      expect((await harness.repository.settings()).quietContent, isTrue);
    });
  });
}

/// The switch in the row that carries [title].
AppSwitch _switchBeside(WidgetTester tester, String title) {
  final row = find.ancestor(
    of: find.text(title),
    matching: find.byType(SettingsRow),
  );
  return tester.widget<AppSwitch>(
    find.descendant(of: row, matching: find.byType(AppSwitch)),
  );
}

Future<void> _tapSwitchBeside(WidgetTester tester, String title) async {
  await tester.dragUntilVisible(
    find.text(title),
    find.byType(ListView).last,
    const Offset(0, -220),
  );
  await tester.pumpAndSettle();

  final row = find.ancestor(
    of: find.text(title),
    matching: find.byType(SettingsRow),
  );
  await tester.tap(find.descendant(of: row, matching: find.byType(AppSwitch)));
  await tester.pumpAndSettle();
}

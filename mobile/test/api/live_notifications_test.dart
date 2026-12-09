import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/notifications/data/local_device_notifier.dart';
import 'package:lifepilot_finance/features/notifications/domain/app_notification.dart';
import 'package:lifepilot_finance/features/notifications/domain/notice_destination.dart';
import 'package:lifepilot_finance/features/notifications/domain/device_notifier.dart';
import 'package:lifepilot_finance/features/notifications/presentation/providers/notification_providers.dart';
import 'package:lifepilot_finance/features/settings/presentation/widgets/settings_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_backend.dart';
import 'recording_notifier.dart';
import 'live_harness.dart';


void main() {
  late RecordingNotifier phone;

  setUp(() => phone = RecordingNotifier());

  /// A server that answers every notification path.
  ///
  /// All of them are described even when a test cares about one: the app
  /// opens by syncing and then reading, so a path left undescribed fails
  /// as a 500 in the middle of whatever the test is actually about.
  FakeBackend backendWith({
    Map<String, Object?>? inbox,
    Map<String, Object?>? syncResult,
    Map<String, Object?>? preferences,
  }) => FakeBackend()
    ..endpoint('notifications/preferences', preferences ?? wireNoticeSettings())
    ..endpoint('notifications/read-all', {'marked': 1, 'unread_count': 0})
    ..endpoint(
      'notifications/sync',
      syncResult ?? wireSyncResult(preferences: preferences),
    )
    ..endpoint('notifications', inbox ?? wireInbox())
    ..page(wirePage(results: const []));

  Future<LiveHarness> open(
    WidgetTester tester,
    FakeBackend backend, {
    String route = Routes.notifications,
  }) async {
    final harness = await LiveHarness.pump(
      tester,
      backend: backend,
      route: route,
      overrides: [deviceNotifierProvider.overrideWithValue(phone)],
      withNotifications: true,
    );
    await tester.pumpAndSettle();
    return harness;
  }

  group('the inbox', () {
    testWidgets('lists what the server holds', (tester) async {
      await open(
        tester,
        backendWith(
          inbox: wireInbox(
            results: [
              wireNotice(id: 1),
              wireNotice(
                id: 2,
                kind: 'savings_milestone',
                target: 'savings',
                template: 'savings_progress',
                params: const {'goal': 'Emergency fund', 'percent': 50},
              ),
            ],
            unread: 2,
          ),
        ),
      );

      // Written by the app from the template, not read off the row:
      // the sentence a Kiswahili reader sees is Kiswahili even though
      // the row was written in English.
      expect(find.text('Food budget nearly used'), findsOneWidget);
      expect(find.text('Emergency fund is 50% there'), findsOneWidget);
    });

    testWidgets('an empty inbox says so without inventing alerts', (
      tester,
    ) async {
      await open(tester, backendWith());

      expect(find.byType(EmptyState), findsOneWidget);
      expect(find.text('Nothing to read'), findsOneWidget);
    });

    testWidgets('an unreachable server offers a retry', (tester) async {
      await open(tester, FakeBackend.unreachable());

      expect(find.byType(ErrorState), findsOneWidget);
    });

    testWidgets('opening one marks it read and goes to what it is about', (
      tester,
    ) async {
      // A notice nobody can act on is a notice that should not have
      // been sent, so tapping one has to land somewhere.
      final backend = backendWith(
        inbox: wireInbox(results: [wireNotice(id: 7)], unread: 1),
      );

      final harness = await open(tester, backend);
      await tester.tap(find.text('Food budget nearly used'));
      await tester.pumpAndSettle();

      final patch = backend.requests.lastWhere((r) => r.method == 'PATCH');
      expect(patch.url.path, '/api/v1/notifications/7/');
      expect(jsonBody(patch)['is_read'], true);
      expect(
        harness.container.read(routerProvider).state.uri.path,
        Routes.budgets,
      );
    });

    testWidgets('all can be marked read at once', (tester) async {
      final backend = backendWith(
        inbox: wireInbox(results: [wireNotice()], unread: 1),
      );

      await open(tester, backend);
      await tester.tap(find.text('Mark all read'));
      await tester.pumpAndSettle();

      expect(
        backend.requests.any(
          (r) => r.url.path.endsWith('/notifications/read-all/'),
        ),
        isTrue,
      );
    });

    testWidgets('one can be dismissed', (tester) async {
      final backend = backendWith(
        inbox: wireInbox(results: [wireNotice(id: 9)], unread: 1),
      );

      await open(tester, backend);
      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();

      final deletes = backend.requests.where((r) => r.method == 'DELETE');
      expect(deletes.last.url.path, '/api/v1/notifications/9/');
    });

    testWidgets('reads in Kiswahili, including rows written in English', (
      tester,
    ) async {
      // The point of sending a template rather than a sentence. The row
      // on the server is English — it is what the CLI shows — and the
      // inbox still reads in the language the user is in now.
      final harness = await open(
        tester,
        backendWith(
          inbox: wireInbox(results: [wireNotice(id: 1)], unread: 1),
        ),
      );

      expect(find.text('Food budget nearly used'), findsOneWidget);

      harness.container
          .read(onboardingControllerProvider.notifier)
          .updateLanguage(AppLanguage.swahili);
      await tester.pumpAndSettle();

      expect(find.text('Bajeti ya Chakula imekaribia kuisha'), findsOneWidget);
      expect(find.text('Food budget nearly used'), findsNothing);
    });

    testWidgets('a template this build has never seen keeps the sentence', (
      tester,
    ) async {
      // A newer backend growing a tenth notice shape should show its
      // words rather than show nothing.
      await open(
        tester,
        backendWith(
          inbox: wireInbox(
            results: [
              wireNotice(
                id: 1,
                template: 'something_invented_later',
                title: 'A new kind of notice',
                body: 'With wording this build cannot compose.',
              ),
            ],
            unread: 1,
          ),
        ),
      );

      expect(find.text('A new kind of notice'), findsOneWidget);
      expect(
        find.text('With wording this build cannot compose.'),
        findsOneWidget,
      );
    });

    testWidgets('mark-all is absent when nothing is unread', (tester) async {
      await open(
        tester,
        backendWith(
          inbox: wireInbox(results: [wireNotice(isRead: true)], unread: 0),
        ),
      );

      expect(find.text('Mark all read'), findsNothing);
    });
  });

  group('opening the app', () {
    testWidgets('raises only what the server newly wrote', (tester) async {
      await open(
        tester,
        backendWith(
          syncResult: wireSyncResult(fresh: [wireNotice(id: 1)], unread: 5),
          inbox: wireInbox(
            results: [
              wireNotice(id: 1),
              wireNotice(
                id: 2,
                kind: 'savings_milestone',
                template: 'savings_progress',
                params: const {'goal': 'School fees', 'percent': 25},
              ),
            ],
            unread: 5,
          ),
        ),
      );

      // Not the whole inbox: a week away from the app must not arrive
      // as a week of buzzing.
      expect(phone.shown.map((notice) => notice.title), [
        'Food budget nearly used',
      ]);
    });

    testWidgets('nothing new means nothing is raised', (tester) async {
      await open(tester, backendWith(syncResult: wireSyncResult(unread: 3)));

      expect(phone.shown, isEmpty);
    });

    testWidgets('the quiet wording is used when the user asked for it', (
      tester,
    ) async {
      await open(
        tester,
        backendWith(
          syncResult: wireSyncResult(
            fresh: [wireNotice(id: 1)],
            preferences: wireNoticeSettings(quietContent: true),
          ),
        ),
      );

      expect(phone.shownQuietly, [true]);
    });

    testWidgets('a phone that cannot notify is not asked to', (tester) async {
      phone = RecordingNotifier(
        result: const NotifierStatus.blocked(NotifierBlocker.permissionDenied),
      );

      await open(
        tester,
        backendWith(syncResult: wireSyncResult(fresh: [wireNotice(id: 1)])),
      );

      expect(phone.shown, isEmpty);
    });

    testWidgets('the master switch off means nothing is raised', (
      tester,
    ) async {
      await open(
        tester,
        backendWith(
          syncResult: wireSyncResult(
            fresh: [wireNotice(id: 1)],
            preferences: wireNoticeSettings(enabled: false),
          ),
        ),
      );

      expect(phone.shown, isEmpty);
    });

    testWidgets('an expiring document is raised like anything else', (
      tester,
    ) async {
      await open(
        tester,
        backendWith(
          syncResult: wireSyncResult(fresh: [wireExpiryNotice()]),
        ),
      );

      expect(phone.shown.map((notice) => notice.kind), [
        NoticeKind.documentExpiry,
      ]);
    });

    testWidgets('a note reminder is recorded and not rung again', (
      tester,
    ) async {
      // Risk R45. The phone has already rung for this: a note's reminder
      // is a local alarm, set the moment the reminder was (decision
      // D138), because a server cannot ring a phone about a moment
      // somebody chose and nothing triggered. The server's notice is the
      // record — the inbox row, and the copy that reaches somebody whose
      // phone was off — and raising it again is the same reminder twice.
      await open(
        tester,
        backendWith(
          syncResult: wireSyncResult(
            fresh: [wireExpiryNotice(), wireNoteReminderNotice()],
          ),
        ),
      );

      expect(phone.shown.map((notice) => notice.kind), [
        NoticeKind.documentExpiry,
      ]);
    });

    testWidgets('and a sync of only note reminders asks the phone nothing', (
      tester,
    ) async {
      // Not merely "shows nothing": it must not even ask whether it
      // could, because that is the call that can raise a permission
      // dialogue on some Android versions.
      await open(
        tester,
        backendWith(
          syncResult: wireSyncResult(fresh: [wireNoteReminderNotice()]),
        ),
      );

      expect(phone.shown, isEmpty);
      expect(phone.statusCalls, 0);
    });

    testWidgets('permission is never asked for at launch', (tester) async {
      // A prompt before anyone has asked for the feature is how people
      // learn to tap Deny by reflex.
      await open(
        tester,
        backendWith(syncResult: wireSyncResult(fresh: [wireNotice(id: 1)])),
      );

      expect(phone.prepareCalls, 0);
    });

    testWidgets('a server that cannot be reached says nothing about it', (
      tester,
    ) async {
      // The sync is background work. An error banner for it would land
      // on a screen the user opened to look at their money.
      await open(
        tester,
        FakeBackend.unreachable(),
        route: Routes.settingsNotifications,
      );

      expect(find.byType(ErrorState), findsNothing);
    });
  });

  group('settings', () {
    Future<void> openSettings(WidgetTester tester, FakeBackend backend) =>
        open(tester, backend, route: Routes.settingsNotifications);

    /// Brings a row into view.
    ///
    /// The screen is longer than a phone, so a row further down has not
    /// been built yet and `find.text` would report it missing. Scrolling
    /// is what a user would do.
    Future<void> scrollTo(WidgetTester tester, Finder target) async {
      await tester.scrollUntilVisible(
        target,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('show what each notice is for, not when it fires', (
      tester,
    ) async {
      await openSettings(tester, backendWith());

      expect(find.text('Budget alerts'), findsOneWidget);
      expect(find.text('Savings milestones'), findsOneWidget);

      // Further down the list, so it has to be scrolled to.
      await scrollTo(tester, find.text('Monthly summary'));
      expect(find.text('Monthly summary'), findsOneWidget);

      await scrollTo(tester, find.text('Hide amounts'));
      expect(find.text('Hide amounts'), findsOneWidget);
    });

    testWidgets('the wallet and the notepad have switches too', (
      tester,
    ) async {
      await openSettings(tester, backendWith());

      await scrollTo(tester, find.text('Document expiry'));
      expect(find.text('Document expiry'), findsOneWidget);
      expect(find.text('Note reminders'), findsOneWidget);
    });

    testWidgets('and both are on before anybody chooses', (tester) async {
      // On, unlike the two reminder channels, because both answer a
      // request the user already made rather than asking for one. A
      // default of off would mean the feature does nothing until a
      // settings screen is found.
      await openSettings(tester, backendWith());
      await scrollTo(tester, find.text('Document expiry'));

      for (final label in ['Document expiry', 'Note reminders']) {
        final row = find.ancestor(
          of: find.text(label),
          matching: find.byType(SettingsRow),
        );
        final toggle = tester.widget<Switch>(
          find.descendant(of: row, matching: find.byType(Switch)),
        );
        expect(toggle.value, isTrue, reason: label);
      }
    });

    testWidgets('turning note reminders off takes the alarms away', (
      tester,
    ) async {
      // One switch, one meaning. A switch that silenced the inbox record
      // while the phone kept ringing would be a switch that lies.
      final backend = backendWith();
      await openSettings(tester, backend);
      await scrollTo(tester, find.text('Note reminders'));

      final row = find.ancestor(
        of: find.text('Note reminders'),
        matching: find.byType(SettingsRow),
      );
      await tester.tap(find.descendant(of: row, matching: find.byType(Switch)));
      await tester.pumpAndSettle();

      final patch = backend.requests.lastWhere((r) => r.method == 'PATCH');
      expect(jsonBody(patch)['channels'], {'note_reminders': false});
    });

    testWidgets('a switch is sent to the server', (tester) async {
      final backend = backendWith();

      await openSettings(tester, backend);
      await tester.tap(find.byType(Switch).at(1));
      await tester.pumpAndSettle();

      final patch = backend.requests.lastWhere((r) => r.method == 'PATCH');
      expect(patch.url.path, '/api/v1/notifications/preferences/');
      expect(jsonBody(patch)['channels'], {'budget_alerts': false});
    });

    testWidgets('and re-lays the alarms to match', (tester) async {
      // Both halves, always: a channel switched off whose alarm
      // survived is a notification the user explicitly declined.
      await openSettings(tester, backendWith());
      expect(phone.scheduled, isEmpty);

      await tester.tap(find.byType(Switch).at(1));
      await tester.pumpAndSettle();

      expect(phone.scheduled, hasLength(1));
    });

    testWidgets('permission is asked when the user turns them on', (
      tester,
    ) async {
      await openSettings(
        tester,
        backendWith(preferences: wireNoticeSettings(enabled: false)),
      );

      // Nothing asked for merely by opening the screen.
      expect(phone.prepareCalls, 0);

      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();

      expect(phone.prepareCalls, 1);
    });

    testWidgets('a channel cannot be changed while everything is off', (
      tester,
    ) async {
      await openSettings(
        tester,
        backendWith(preferences: wireNoticeSettings(enabled: false)),
      );

      final channel = tester.widget<Switch>(find.byType(Switch).at(1));
      expect(
        channel.onChanged,
        isNull,
        reason: 'greyed rather than hidden, so the choice is still visible',
      );
    });

    testWidgets('a blocked phone says so and offers Settings', (tester) async {
      phone = RecordingNotifier(
        result: const NotifierStatus.blocked(
          NotifierBlocker.permissionPermanentlyDenied,
        ),
      );

      await openSettings(tester, backendWith());

      expect(find.textContaining('Android is set to block'), findsOneWidget);
      expect(find.text('Open Settings'), findsOneWidget);
    });

    testWidgets('a working phone says nothing about permission', (
      tester,
    ) async {
      await openSettings(tester, backendWith());

      expect(find.textContaining('Android is set to block'), findsNothing);
      expect(find.text('Allow notifications'), findsNothing);
    });

    testWidgets('the schedule is hidden when no reminder is wanted', (
      tester,
    ) async {
      await openSettings(tester, backendWith());

      expect(find.text('Time'), findsNothing);
      expect(find.text('Days'), findsNothing);
    });

    testWidgets('and shown once one is', (tester) async {
      await openSettings(
        tester,
        backendWith(
          preferences: wireNoticeSettings(
            channels: {'transaction_reminders': true},
          ),
        ),
      );

      await scrollTo(tester, find.text('Time'));

      expect(find.text('Time'), findsOneWidget);
      expect(find.text('Days'), findsOneWidget);
    });
  });
  group('tapping one in the tray', () {
    // The payload was written into every notification from the start and
    // the callback that consumes it was never supplied, so a tap opened
    // the app and nothing else. These are the assertions that were
    // missing, plus the mapping both ways in now share.

    test('a budget notice leads to budgets', () {
      expect(
        NoticeDestination.of('budgets', '3'),
        Routes.budgets,
      );
    });

    test('a savings notice leads to the goal it is about', () {
      expect(
        NoticeDestination.of('savings', '7'),
        Routes.goalDetail('7'),
      );
    });

    test('and to the list when it names no goal', () {
      expect(NoticeDestination.of('savings', ''), Routes.goals);
    });

    test('a summary leads to reports', () {
      expect(NoticeDestination.of('reports', ''), Routes.reports);
    });

    test('an expiry notice leads to the document it is about', () {
      expect(
        NoticeDestination.of('documents', '7'),
        Routes.documentDetail('7'),
      );
    });

    test('a note reminder leads to the note, open for reading', () {
      expect(NoticeDestination.of('notes', '3'), Routes.noteEditor('3'));
    });

    test('a reminder leads to transactions', () {
      expect(NoticeDestination.of('transactions', ''), Routes.transactions);
    });

    test('and an unknown target leads nowhere rather than somewhere', () {
      // Null, not the dashboard: landing somewhere unrelated is worse
      // than not moving, because the user cannot tell the tap worked.
      expect(NoticeDestination.of('horoscope', ''), isNull);
    });

    test('a tap is held until something can open it', () {
      // A tap can be what launched the app, arriving before there is a
      // router to navigate with.
      final pending = PendingNotice();

      pending.opened('budgets', '3');

      expect(pending.value, Routes.budgets);
      expect(pending.take(), Routes.budgets);
      expect(pending.take(), isNull, reason: 'opened twice');
    });

    test('and a tap with nowhere to go is not held at all', () {
      final pending = PendingNotice();

      pending.opened('horoscope', '');

      expect(pending.take(), isNull);
    });

    test('the notifier is given somewhere to send one', () {
      // The regression this group exists for: a notifier built without
      // `onOpened` writes a payload nobody reads.
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(deviceNotifierProvider);

      expect(notifier, isA<LocalDeviceNotifier>());
      expect((notifier as LocalDeviceNotifier).onOpened, isNotNull);
    });
  });
}

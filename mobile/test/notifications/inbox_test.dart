import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/notifications/data/mock_notification_repository.dart';
import 'package:lifepilot_finance/features/notifications/domain/app_notification.dart';
import 'package:lifepilot_finance/features/notifications/domain/notification_repository.dart';
import 'package:lifepilot_finance/features/notifications/domain/notification_settings.dart';
import 'package:lifepilot_finance/features/notifications/presentation/providers/notification_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../api/recording_notifier.dart';

/// The inbox, without a server.
///
/// Phase 2 Stage 28, closing risk **R48** — open since Stage 8, when the
/// two notices that are not about money were built and the register said
/// a mock build would show neither. It showed none of the others either:
/// `notificationRepositoryProvider` answered null, so the inbox was
/// permanently empty and the notification settings screen was inert.
void main() {
  final strings = lookupAppStrings(const Locale('en'));
  final now = DateTime(2026, 12, 10, 9, 30);

  MockNotificationRepository repository({
    MockNotificationScenario scenario = MockNotificationScenario.normal,
    bool readsFail = false,
  }) => MockNotificationRepository(
    now: () => now,
    strings: strings,
    scenario: scenario,
    delay: Duration.zero,
    readsFail: () => readsFail,
  );

  group('what it holds', () {
    test('every sentence the inbox can write has a row to write it', () async {
      // **The gate for the seeds.** `NoticeWording` knows twelve
      // templates; a thirteenth added to the server and to that file
      // would otherwise reach a reviewer for the first time on a real
      // account, which is exactly the hole this stage closed.
      final source = File(
        'lib/features/notifications/domain/notice_wording.dart',
      ).readAsStringSync();

      // Quoted snake_case words in that file are its template ids —
      // every param key it reads is one word (`percent`, `days`, `top`).
      final known = {
        for (final match in RegExp(r"'([a-z]+(?:_[a-z]+)+)'").allMatches(source))
          match.group(1)!,
      };
      expect(known, hasLength(12), reason: 'the templates changed');

      final seeded = {
        for (final notice in MockNotificationRepository.seededNotices(now))
          if (notice.template.isNotEmpty) notice.template,
      };

      expect(
        known.difference(seeded),
        isEmpty,
        reason:
            'a sentence the app can write that no mock notice shows is a '
            'sentence nobody can look at without a backend',
      );
    });

    test('and one row with no template at all', () {
      // The fallback to the server's own words, which a build older than
      // its server reaches and nothing else could show.
      final untemplated = [
        for (final notice in MockNotificationRepository.seededNotices(now))
          if (notice.template.isEmpty) notice,
      ];

      expect(untemplated, hasLength(1));
      expect(untemplated.single.title, isNotEmpty);
    });

    test('the seeds point at things the other mocks actually hold', () {
      final seeds = MockNotificationRepository.seededNotices(now);

      final document = seeds.firstWhere(
        (notice) => notice.template == 'document_expiring',
      );
      // `MockWalletRepository`'s National ID, twenty-one days out.
      expect(document.targetId, '1');
      expect(document.params['days'], 21);

      final note = seeds.firstWhere(
        (notice) => notice.template == 'note_reminder_due',
      );
      // The notepad's *Renew the licence*.
      expect(note.targetId, '2');
    });

    test('the inbox counts what has not been read', () async {
      final inbox = await repository().inbox();

      expect(inbox.notices, hasLength(13));
      expect(inbox.unreadCount, 3);
      expect(inbox.hasUnread, isTrue);
    });

    test('and can be asked for only those', () async {
      final inbox = await repository().inbox(unreadOnly: true);

      expect(inbox.notices, hasLength(3));
      expect(inbox.notices.every((notice) => !notice.isRead), isTrue);
    });
  });

  group('what can be done to it', () {
    test('one row can be read, and read again changes nothing', () async {
      final mock = repository();

      await mock.markRead('1');
      expect((await mock.inbox()).unreadCount, 2);

      await mock.markRead('1');
      expect((await mock.inbox()).unreadCount, 2);
    });

    test('all of them at once, and it says how many', () async {
      final mock = repository();

      expect(await mock.markAllRead(), 3);
      expect((await mock.inbox()).unreadCount, 0);
      // Already read, so nothing left to mark.
      expect(await mock.markAllRead(), 0);
    });

    test('one can be dismissed, and the rest stay', () async {
      final mock = repository();

      await mock.dismiss('4');
      final inbox = await mock.inbox();

      expect(inbox.notices, hasLength(12));
      expect(inbox.notices.any((notice) => notice.id == '4'), isFalse);
      expect(inbox.unreadCount, 2);
    });

    test('or the lot', () async {
      final mock = repository();

      await mock.dismissAll();

      expect((await mock.inbox()).isEmpty, isTrue);
    });
  });

  group('the settings, which were inert', () {
    test('a switch is saved and read back', () async {
      final mock = repository();

      final saved = await mock.updateSettings(
        const NotificationChanges(
          channels: {NoticeChannel.monthlySummary: true},
        ),
      );

      expect(saved.isOn(NoticeChannel.monthlySummary), isTrue);
      expect((await mock.settings()).isOn(NoticeChannel.monthlySummary), isTrue);
    });

    test('and one change does not reset the others', () async {
      // The server merges rather than replaces, because a client that
      // toggles one switch does not restate the rest. A mock that
      // replaced would make the screen look like it forgets.
      final mock = repository();

      await mock.updateSettings(
        const NotificationChanges(
          channels: {NoticeChannel.monthlySummary: true},
        ),
      );
      await mock.updateSettings(const NotificationChanges(quietContent: false));

      final settings = await mock.settings();
      expect(settings.isOn(NoticeChannel.monthlySummary), isTrue);
      expect(settings.quietContent, isFalse);
      // Untouched, and still on by default (Stage 8, decision D148).
      expect(settings.isOn(NoticeChannel.documentExpiry), isTrue);
    });

    test('the reminder time and days are kept', () async {
      final mock = repository();

      final saved = await mock.updateSettings(
        const NotificationChanges(reminderMinute: 7 * 60, reminderDays: [0, 3]),
      );

      expect(saved.reminderHour, 7);
      expect(saved.reminderDays, [0, 3]);
    });

    test('a save that fails leaves them alone', () async {
      final mock = repository(scenario: MockNotificationScenario.savingFails);

      await expectLater(
        mock.updateSettings(const NotificationChanges(enabled: false)),
        throwsA(isA<NotificationsUnavailable>()),
      );

      expect((await mock.settings()).enabled, isTrue);
    });
  });

  group('the two states a reviewer could not reach', () {
    test('a quiet account shows nothing and finds nothing', () async {
      final mock = repository(scenario: MockNotificationScenario.emptyInbox);

      expect((await mock.inbox()).isEmpty, isTrue);
      expect((await mock.sync()).fresh, isEmpty);
    });

    test('and a read that fails says why, in the right words', () async {
      final mock = repository(readsFail: true);

      // The sentence the API repository writes for an unreachable
      // server, because that is the state being played.
      await expectLater(
        mock.inbox(),
        throwsA(
          isA<NotificationsUnavailable>().having(
            (failure) => failure.message,
            'message',
            strings.noticeOfflineCatchUp,
          ),
        ),
      );
      await expectLater(
        mock.settings(),
        throwsA(isA<NotificationsUnavailable>()),
      );
      await expectLater(mock.sync(), throwsA(isA<NotificationsUnavailable>()));
    });
  });

  group('a sync, and the notice it deliberately does not raise', () {
    ProviderContainer wired(MockNotificationRepository mock, RecordingNotifier phone) {
      final container = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(() => now),
          appStringsProvider.overrideWithValue(strings),
          notificationRepositoryProvider.overrideWithValue(mock),
          deviceNotifierProvider.overrideWithValue(phone),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('each pull finds something, and it reaches the inbox', () async {
      final mock = repository();
      final phone = RecordingNotifier();
      final container = wired(mock, phone);
      final controller = container.read(notificationsProvider.notifier);

      await controller.sync();

      expect(container.read(notificationsProvider).inbox.notices, hasLength(14));
    });

    test('three pulls, three rows, two notifications', () async {
      // **Risk R45 made reviewable.** A note reminder has already rung
      // on this phone as a local alarm, so its notice is the record and
      // raising it again would be the same reminder twice. The rule has
      // been in `NoticeKind.alreadyRang` since Stage 8; until this stage
      // nothing in a build without a backend could produce the sync that
      // exercises it.
      final mock = repository();
      final phone = RecordingNotifier();
      final container = wired(mock, phone);
      final controller = container.read(notificationsProvider.notifier);

      await controller.sync();
      await controller.sync();
      await controller.sync();

      expect(container.read(notificationsProvider).inbox.notices, hasLength(16));
      expect(phone.shown, hasLength(2));
      expect(
        phone.shown.map((notice) => notice.kind),
        isNot(contains(NoticeKind.noteReminder)),
      );
    });

    test('and nothing is raised while notifications are switched off', () async {
      final mock = repository();
      final phone = RecordingNotifier();
      final container = wired(mock, phone);
      final controller = container.read(notificationsProvider.notifier);

      await controller.update(const NotificationChanges(enabled: false));
      await controller.sync();

      expect(phone.shown, isEmpty);
    });
  });
}

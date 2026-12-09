import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/date_labels.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/features/notifications/domain/app_notification.dart';
import 'package:lifepilot_finance/features/notifications/domain/notice_wording.dart';
import 'package:lifepilot_finance/features/notifications/domain/notification_settings.dart';

/// The words the app writes for a notice the server only described.
///
/// Phase 2 Stage 8 adds three templates — an expiring document, an
/// expired one, and a note reminder — and the reason they are worded
/// here rather than sent as sentences is the same reason as the other
/// nine: a notice is **written once and read later**, possibly after the
/// reader has switched language. An inbox of English history is what
/// sending sentences buys.
///
/// Everything in this file is a function of its arguments. No pump, no
/// container, no server.

final AppStrings en = lookupAppStrings(const Locale('en'));
final AppStrings sw = lookupAppStrings(const Locale('sw'));

NoticeWording wording(AppStrings strings) =>
    NoticeWording(strings, DateLabels(strings));

AppNotification expiring({
  int days = 14,
  String title = 'Passport',
  String kind = 'passport',
  bool expired = false,
}) => AppNotification(
  id: '1',
  kind: NoticeKind.documentExpiry,
  // The server's own English, which the app replaces. Deliberately not
  // what any assertion below expects: a test that passed because the
  // fallback matched would be testing nothing.
  title: 'SERVER TITLE',
  body: 'SERVER BODY',
  quietTitle: 'SERVER QUIET TITLE',
  quietBody: 'SERVER QUIET BODY',
  target: 'documents',
  targetId: '7',
  template: expired ? 'document_expired' : 'document_expiring',
  params: {'title': title, 'kind': kind, 'days': days},
  createdAt: DateTime(2026, 11, 29),
);

AppNotification noteReminder({String title = 'Call the clinic'}) =>
    AppNotification(
      id: '2',
      kind: NoticeKind.noteReminder,
      title: 'SERVER TITLE',
      body: 'SERVER BODY',
      quietTitle: 'SERVER QUIET TITLE',
      quietBody: 'SERVER QUIET BODY',
      target: 'notes',
      targetId: '3',
      template: 'note_reminder_due',
      params: {'title': title},
      createdAt: DateTime(2026, 11, 29),
    );

void main() {
  group('an expiring document', () {
    test('says which document and how long is left', () {
      final words = wording(en);
      final notice = expiring(days: 14);

      expect(words.title(notice), 'Passport expires soon');
      expect(words.body(notice), 'Your Passport expires in 14 days.');
    });

    test('says tomorrow rather than in 1 days', () {
      expect(
        wording(en).body(expiring(days: 1)),
        'Your Passport expires tomorrow.',
      );
    });

    test('and today rather than in 0 days', () {
      final words = wording(en);
      final notice = expiring(days: 0);

      expect(words.title(notice), 'Passport expires today');
      expect(words.body(notice), 'Your Passport expires today.');
    });

    test('an expired one speaks in the past', () {
      final words = wording(en);
      final notice = expiring(days: 3, expired: true);

      expect(words.title(notice), 'Passport has expired');
      expect(words.body(notice), 'Your Passport expired 3 days ago.');
    });

    test('and yesterday rather than 1 days ago', () {
      expect(
        wording(en).body(expiring(days: 1, expired: true)),
        'Your Passport expired yesterday.',
      );
    });

    test('in Kiswahili, from the same notice', () {
      // The point of the whole mechanism: the stored row did not change.
      final notice = expiring(days: 14);

      expect(wording(sw).title(notice), contains('karibuni'));
      expect(wording(sw).body(notice), contains('siku 14'));
    });

    test('a document with no title falls back to the kind, translated', () {
      // Defensive rather than ordinary — a document cannot be filed
      // without a title — but a sentence with a hole in it is worse than
      // a sentence naming the kind.
      final notice = expiring(title: '', kind: 'driving_licence');

      expect(wording(en).title(notice), startsWith('Driving licence'));
      expect(wording(sw).title(notice), isNot(startsWith('Driving licence')));
    });
  });

  group('a note reminder', () {
    test('is headed by the note itself', () {
      final words = wording(en);
      final notice = noteReminder();

      expect(words.title(notice), 'Call the clinic');
      expect(words.body(notice), 'You asked to be reminded about this note.');
    });

    test('and the note keeps its own words in either language', () {
      // A note's title is the user's writing. Translating it would be
      // rewriting what somebody wrote.
      expect(wording(sw).title(noteReminder()), 'Call the clinic');
      expect(wording(sw).body(noteReminder()), isNot(contains('reminded')));
    });

    test('an untitled one is called a note, in the right language', () {
      final notice = noteReminder(title: '');

      expect(wording(en).title(notice), en.noteUntitled);
      expect(wording(sw).title(notice), sw.noteUntitled);
      expect(wording(en).title(notice), isNot(wording(sw).title(notice)));
    });
  });

  group('the lock screen', () {
    test('never names the document', () {
      final notice = expiring(title: "Amina's passport");
      final words = wording(en);

      expect(words.title(notice), contains('Amina'));
      expect(words.quietTitle(notice), isNot(contains('Amina')));
      expect(words.quietBody(notice), isNot(contains('Amina')));
    });

    test('never names the note', () {
      final notice = noteReminder(title: 'Clinic results');
      final words = wording(en);

      expect(words.title(notice), contains('Clinic'));
      expect(words.quietTitle(notice), isNot(contains('Clinic')));
    });

    test('and the quiet wording is the app the server sent', () {
      // The server sends a quiet pair too, for the CLI and the
      // dashboard. The app's own is used because it is in the reader's
      // language — which is the whole argument of `NOTIFICATIONS.md` §5
      // applied to the quiet half as well.
      final notice = expiring();

      expect(wording(en).quietTitle(notice), isNot('SERVER QUIET TITLE'));
      expect(
        wording(sw).quietTitle(notice),
        isNot(wording(en).quietTitle(notice)),
      );
    });
  });

  group('the kinds and channels', () {
    test('the server names the two new kinds and the app knows them', () {
      expect(NoticeKind.fromName('document_expiry'), NoticeKind.documentExpiry);
      expect(NoticeKind.fromName('note_reminder'), NoticeKind.noteReminder);
    });

    test('exactly one kind has already rung on the phone', () {
      // Risk R45. A note reminder is a local alarm first and a record
      // second; everything else is the other way round.
      expect(
        NoticeKind.values.where((kind) => kind.alreadyRang),
        [NoticeKind.noteReminder],
      );
    });

    test('both new channels have a group on the settings screen', () {
      final grouped = {
        for (final group in NoticeGroup.values) ...group.channels,
      };

      expect(grouped, containsAll(NoticeChannel.values));
    });

    test('and neither is scheduled at the daily reminder time', () {
      // A note's reminder is an alarm, but a per-note one. Treating it
      // as device-scheduled would make the time picker appear for it.
      expect(NoticeChannel.documentExpiry.isDeviceScheduled, isFalse);
      expect(NoticeChannel.noteReminders.isDeviceScheduled, isFalse);
    });

    test('both are on before anybody chooses', () {
      const initial = NotificationSettings.initial;

      expect(initial.isOn(NoticeChannel.documentExpiry), isTrue);
      expect(initial.isOn(NoticeChannel.noteReminders), isTrue);
    });

    test('a template this build has never heard of falls back', () {
      // A newer server growing a tenth shape should show its English
      // rather than show nothing.
      final notice = AppNotification(
        id: '9',
        kind: NoticeKind.documentExpiry,
        title: 'Something new',
        body: 'From a newer server.',
        template: 'document_renewed',
        createdAt: DateTime(2026, 11, 29),
      );

      expect(wording(en).title(notice), 'Something new');
      expect(wording(en).body(notice), 'From a newer server.');
    });
  });
}

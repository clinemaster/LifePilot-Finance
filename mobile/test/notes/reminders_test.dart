import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/notes/data/mock_notes_repository.dart';
import 'package:lifepilot_finance/features/notes/presentation/providers/note_reminders.dart';
import 'package:lifepilot_finance/features/notes/presentation/providers/notes_providers.dart';
import 'package:lifepilot_finance/features/notifications/domain/device_notifier.dart';
import 'package:lifepilot_finance/features/notifications/presentation/providers/notification_providers.dart';

import '../api/recording_notifier.dart';

final AppStrings en = lookupAppStrings(const Locale('en'));
final DateTime now = DateTime(2026, 12, 9, 11, 30);

/// The scheduler over a mock server and a phone that records.
({
  ProviderContainer container,
  RecordingNotifier phone,
  MockNotesRepository notes,
  _Reads reads,
})
harness({List<HeldNote>? notes, NotifierStatus? status, bool wanted = true}) {
  // One mutable flag, so a test can make reads start failing **part way
  // through** — which is this file's own case: the server stops
  // answering while the scheduler is running.
  final reads = _Reads();
  final repository = MockNotesRepository(
    now: () => now,
    strings: en,
    delay: Duration.zero,
    notes: notes ?? [],
    folders: [],
    readsFail: () => reads.broken,
  );

  final phone = RecordingNotifier(
    result: status ?? const NotifierStatus(canNotify: true),
  );

  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(() => now),
      keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
      notesRepositoryProvider.overrideWithValue(repository),
      deviceNotifierProvider.overrideWithValue(phone),
      // The user's answer to "do you want note reminders at all?" —
      // Stage 8's channel. Overridden rather than reached through the
      // notification controller, which would need a server.
      noteRemindersWantedProvider.overrideWithValue(wanted),
    ],
  );
  addTearDown(container.dispose);

  return (reads: reads, container: container, phone: phone, notes: repository);
}

HeldNote withAReminder({
  String id = '1',
  String title = 'Renew the licence',
  DateTime? at,
  DateTime? remindedAt,
}) => HeldNote(
  id: id,
  title: title,
  body: 'Ubungo office opens at eight.',
  remindAt: at ?? now.add(const Duration(days: 2)),
  remindedAt: remindedAt,
  updatedAt: now,
);

void main() {
  group('a reminder reaches the phone', () {
    test('a note with one is scheduled, for the moment it names', () async {
      // The acceptance gate: a reminder fires. A widget test has no
      // notification tray, so what is checked is the decision — that the
      // alarm was asked for, and for the right moment.
      final h = harness(notes: [withAReminder()]);

      final scheduled = await h.container
          .read(noteReminderSchedulerProvider.notifier)
          .reconcile();

      expect(scheduled, 1);
      final alarm = h.phone.pendingNoteReminders.single;
      expect(alarm.noteId, '1');
      expect(alarm.at, now.add(const Duration(days: 2)));
    });

    test('and it is worded, because an alarm cannot be re-worded later', () async {
      final h = harness(notes: [withAReminder(title: 'Renew the licence')]);

      await h.container.read(noteReminderSchedulerProvider.notifier).reconcile();

      final alarm = h.phone.pendingNoteReminders.single;
      expect(alarm.title, 'Renew the licence');
      expect(alarm.body, isNotEmpty);
    });

    test('a note with no title is still recognisable', () async {
      final h = harness(
        notes: [
          HeldNote(
            id: '1',
            title: '',
            body: '0754 123 456 — the plumber',
            remindAt: now.add(const Duration(days: 1)),
            updatedAt: now,
          ),
        ],
      );

      await h.container.read(noteReminderSchedulerProvider.notifier).reconcile();

      // The excerpt stands in for a title, which is what the person would
      // recognise it by.
      expect(h.phone.pendingNoteReminders.single.title, contains('0754'));
    });

    test('a note with no reminder is not scheduled', () async {
      final h = harness(
        notes: [HeldNote(id: '1', title: 'Plain', body: 'x', updatedAt: now)],
      );

      expect(
        await h.container
            .read(noteReminderSchedulerProvider.notifier)
            .reconcile(),
        0,
      );
      expect(h.phone.pendingNoteReminders, isEmpty);
    });

    test('one that has already been sent is not scheduled again', () async {
      // `sent` wins over `due`, so nothing nags twice.
      final h = harness(
        notes: [
          withAReminder(
            at: now.subtract(const Duration(days: 1)),
            remindedAt: now.subtract(const Duration(days: 1)),
          ),
        ],
      );

      expect(
        await h.container
            .read(noteReminderSchedulerProvider.notifier)
            .reconcile(),
        0,
      );
    });

    test('one whose moment has passed but was never sent still is', () async {
      // A phone that was off should hear about it once.
      final h = harness(
        notes: [withAReminder(at: now.subtract(const Duration(hours: 2)))],
      );

      expect(
        await h.container
            .read(noteReminderSchedulerProvider.notifier)
            .reconcile(),
        1,
      );
    });
  });

  group('reconciling replaces rather than adds', () {
    test('a reminder that was cleared stops ringing', () async {
      final h = harness(notes: [withAReminder()]);
      final scheduler = h.container.read(noteReminderSchedulerProvider.notifier);

      await scheduler.reconcile();
      expect(h.phone.pendingNoteReminders, hasLength(1));

      h.notes.allNotes.single.remindAt = null;
      await scheduler.reconcile();

      // The last call is what is pending, which is the contract: each
      // call hands over the whole set.
      expect(h.phone.pendingNoteReminders, isEmpty);
      expect(h.phone.noteReminders, hasLength(2));
    });

    test('a reminder that was moved is scheduled for the new moment', () async {
      final h = harness(notes: [withAReminder()]);
      final scheduler = h.container.read(noteReminderSchedulerProvider.notifier);
      await scheduler.reconcile();

      final moved = now.add(const Duration(days: 5));
      h.notes.allNotes.single.remindAt = moved;
      await scheduler.reconcile();

      expect(h.phone.pendingNoteReminders.single.at, moved);
    });

    test('several notes are handed over together', () async {
      final h = harness(
        notes: [
          withAReminder(id: '1', title: 'One'),
          withAReminder(id: '2', title: 'Two', at: now.add(const Duration(days: 4))),
        ],
      );

      await h.container.read(noteReminderSchedulerProvider.notifier).reconcile();

      expect(
        h.phone.pendingNoteReminders.map((r) => r.noteId).toSet(),
        {'1', '2'},
      );
    });
  });

  group('what it does not do', () {
    test('nothing is asked of a phone that cannot notify', () async {
      // And nothing is *cancelled* either: a reconcile that wiped the
      // alarms because the permission was off would be worse than one
      // that did nothing.
      final h = harness(
        notes: [withAReminder()],
        status: const NotifierStatus.blocked(NotifierBlocker.permissionDenied),
      );

      expect(
        await h.container
            .read(noteReminderSchedulerProvider.notifier)
            .reconcile(),
        0,
      );
      expect(h.phone.noteReminders, isEmpty);
    });

    test('it does not ask for permission, because nobody pressed anything', () async {
      final h = harness(notes: [withAReminder()]);

      await h.container.read(noteReminderSchedulerProvider.notifier).reconcile();

      // `status` asks without prompting. A dialogue raised by a
      // background reconcile is a dialogue nobody asked for — the sheet
      // where somebody chooses a reminder is where `prepare` belongs.
      expect(h.phone.prepareCalls, 0);
    });

    test('the channel off takes the alarms away', () async {
      // Phase 2 Stage 8 gave note reminders a switch on the settings
      // screen, and it governs both halves: the server stops writing the
      // inbox record, and the phone stops ringing. A switch that only did
      // the first would be a switch that lies.
      final h = harness(notes: [withAReminder()], wanted: false);

      final scheduled = await h.container
          .read(noteReminderSchedulerProvider.notifier)
          .reconcile();

      expect(scheduled, 0);
      expect(h.phone.noteRemindersCancelled, 1);
      expect(h.phone.pendingNoteReminders, isEmpty);
    });

    test('and the server is not even asked what has one', () async {
      // Cheaper, and the point: a channel somebody switched off is not a
      // reason to go and read their notes.
      final h = harness(notes: [withAReminder()], wanted: false);

      await h.container.read(noteReminderSchedulerProvider.notifier).reconcile();

      expect(h.phone.statusCalls, 0);
    });

    test('a failure leaves the alarms alone', () async {
      final h = harness(notes: [withAReminder()]);
      final scheduler = h.container.read(noteReminderSchedulerProvider.notifier);
      await scheduler.reconcile();
      expect(h.phone.pendingNoteReminders, hasLength(1));

      // The server stops answering reads.
      h.reads.broken = true;
      final before = h.phone.noteReminders.length;
      await scheduler.reconcile();

      // Nothing new was asked for, and nothing was cancelled: a phone
      // that forgot its reminders because a request timed out would be
      // worse than one briefly out of date.
      expect(h.phone.noteReminders.length, before);
    });
  });

  brokenTrayTests();
}

/// One mutable bool behind the mock's `readsFail` callback.
class _Reads {
  bool broken = false;
}

// --- a tray that throws (Stage 47, R89) ----------------------------------
//
// `reconcile` is called from `unawaited(reconcile())`, so a throw inside
// it is an error with no listener: the caller has no future to attach to
// and Stage 46 measured that nothing reliably reports one. Three
// platform calls were unguarded, and the alarms they lay are the
// reminders somebody asked for — so a throwing tray meant the reminders
// silently never arrived.

/// A phone whose tray answers by throwing.
class _BrokenTray extends RecordingNotifier {
  _BrokenTray({this.onStatus = true, this.onSchedule = false});

  final bool onStatus;
  final bool onSchedule;

  @override
  Future<NotifierStatus> status() async {
    if (onStatus) throw StateError('no tray');
    return const NotifierStatus(canNotify: true);
  }

  @override
  Future<void> scheduleNoteReminders(List<NoteReminder> reminders) async {
    if (onSchedule) throw StateError('the alarm could not be set');
    return super.scheduleNoteReminders(reminders);
  }
}

({ProviderContainer container, _BrokenTray phone}) brokenHarness({
  required List<HeldNote> notes,
  bool onStatus = true,
  bool onSchedule = false,
}) {
  final repository = MockNotesRepository(
    now: () => now,
    strings: en,
    delay: Duration.zero,
    notes: notes,
    folders: [],
  );
  final phone = _BrokenTray(onStatus: onStatus, onSchedule: onSchedule);

  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(() => now),
      keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
      notesRepositoryProvider.overrideWithValue(repository),
      deviceNotifierProvider.overrideWithValue(phone),
      noteRemindersWantedProvider.overrideWithValue(true),
    ],
  );
  addTearDown(container.dispose);

  return (container: container, phone: phone);
}

void brokenTrayTests() {
  group('a tray that throws', () {
    test('asking it does not throw at a caller that cannot catch', () async {
      final h = brokenHarness(notes: [withAReminder(id: '1')]);
      final scheduler = h.container.read(noteReminderSchedulerProvider.notifier);

      // The assertion is that this returns at all.
      final laid = await scheduler.reconcile();

      expect(laid, 0, reason: 'nothing was laid, and it says so');
      expect(h.phone.noteReminders, isEmpty);
    });

    test('and a scheduler that throws does not count alarms it never laid', () async {
      final h = brokenHarness(
        notes: [withAReminder(id: '1')],
        onStatus: false,
        onSchedule: true,
      );
      final scheduler = h.container.read(noteReminderSchedulerProvider.notifier);

      final laid = await scheduler.reconcile();

      expect(laid, 0, reason: 'the count must not claim what did not happen');
      expect(
        h.container.read(noteReminderSchedulerProvider),
        0,
        reason: 'and neither must the state',
      );
    });

    test('a working tray still lays them', () async {
      // The property the guards must not break.
      final h = brokenHarness(notes: [withAReminder(id: '1')], onStatus: false);
      final scheduler = h.container.read(noteReminderSchedulerProvider.notifier);

      expect(await scheduler.reconcile(), 1);
      expect(h.phone.noteReminders, isNotEmpty);
    });
  });
}

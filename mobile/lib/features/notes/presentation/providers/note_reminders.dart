import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/locale_providers.dart';
import '../../../notifications/domain/device_notifier.dart';
import '../../../notifications/presentation/providers/notification_providers.dart';
import '../../domain/note.dart';
import '../../domain/notes_repository.dart';
import 'notes_providers.dart';

/// Keeps the phone's alarms in step with the notes that asked for them.
///
/// ## Why the phone and not the server
///
/// A reminder is a moment somebody chose and **nothing has happened** to
/// trigger. A server cannot ring a phone about something that has not
/// happened, which is why `DeviceNotifier.scheduleReminders` already
/// exists for the weekly nudges and why a note's reminder goes the same
/// way.
///
/// Decision D68 also routes note reminders through the notification
/// pipeline as new templates (Stage 8). Those two are not the same thing
/// and both are wanted: the alarm is what rings at the moment, and the
/// pipeline is what leaves a record in the inbox and what reaches somebody
/// whose phone was off. **Stage 8 has to make sure they do not both say
/// the same thing twice** — its own gate says *"a notice appears once and
/// not twice"* — and this is the half that exists first.
///
/// ## Replaces rather than adds
///
/// Every reconcile hands over the whole list, so a reminder that was
/// moved, cleared or deleted stops ringing without anybody having to
/// remember to cancel it. That is also why this watches the note list: a
/// reminder changed on another device arrives as a list change.
class NoteReminderScheduler extends Notifier<int> {
  /// How many notes are worth asking about.
  ///
  /// The list endpoint pages at fifty and a phone has a few hundred
  /// pending alarms at most, so one page is the right question: somebody
  /// with more than fifty live reminders is not somebody a sixty-first
  /// alarm helps.
  static const int limit = 50;

  Timer? _settle;

  @override
  int build() {
    ref.onDispose(() => _settle?.cancel());

    // Watched rather than read: the point of this provider is to notice
    // when the notes with reminders change.
    final notes = ref.watch(noteListProvider);

    // And when the user's answer to "do you want these at all?" changes.
    // Stage 8 gave note reminders a channel on the settings screen, and a
    // switch that silenced the server's record while the phone kept
    // ringing would be a switch that lies.
    ref.watch(noteRemindersWantedProvider);

    // Only when there is something real to work from. A failure or a
    // first load must not cancel the alarms that are already scheduled —
    // a phone that forgot its reminders because a request timed out would
    // be worse than one that is briefly out of date.
    if (notes case AsyncData()) {
      _settle?.cancel();
      // Settled rather than immediate: a save invalidates the list, and
      // rescheduling on every keystroke-triggered rebuild would be a
      // platform call per save.
      _settle = Timer(const Duration(milliseconds: 400), () {
        unawaited(reconcile());
      });
    }

    return 0;
  }

  /// Asks the server what has a reminder, and tells the phone.
  ///
  /// Returns how many alarms were asked for, which is what a test asserts
  /// on and what makes this worth being a `Notifier<int>`.
  Future<int> reconcile() async {
    final notifier = ref.read(deviceNotifierProvider);

    // The channel first, because a switched-off channel means the alarms
    // that exist have to *go*, which is work rather than the absence of
    // it. Phase 2 Stage 8: one switch, one meaning — it governs both the
    // phone's alarm and the server's notice.
    if (!ref.read(noteRemindersWantedProvider)) {
      try {
        await notifier.cancelNoteReminders();
      } on Object {
        // Nothing to do and nobody to tell: this runs in the
        // background, from `unawaited(reconcile())`. Leaving the alarms
        // as they are is the safe half of the trade.
        return state;
      }
      state = 0;
      return 0;
    }

    // Nothing is asked of the platform unless it can actually notify.
    // `status` asks without prompting — a permission dialogue raised by a
    // background reconcile would be a dialogue nobody asked for.
    final NotifierStatus status;
    try {
      status = await notifier.status();
    } on Object {
      // The tray could not be asked. Stage 47: this method is called
      // from `unawaited(reconcile())`, so a throw here had no listener
      // at all — and the alarms it was about to lay are the reminders
      // somebody asked for, which would then never arrive and never be
      // mentioned.
      return state;
    }
    if (!status.canNotify) return 0;

    final List<Note> wanting;
    try {
      final page = await ref
          .read(notesRepositoryProvider)
          .notes(const NoteQuery(withReminderOnly: true));
      wanting = page.notes;
    } on Object {
      // Leave the alarms alone. See `build`.
      return 0;
    }

    final strings = ref.read(appStringsProvider);
    final dates = ref.read(dateLabelsProvider);

    final reminders = [
      for (final note in wanting.take(limit))
        if (note.remindAt != null && note.reminderState.wantsAnAlarm)
          NoteReminder(
            noteId: note.id,
            at: note.remindAt!,
            // Worded now, because an alarm has already left by the time it
            // fires and the phone cannot re-word it. That is the one place
            // a note reminder differs from an inbox notice, which the
            // server stores as a shape and the app words on reading.
            title: note.heading(strings),
            body: strings.noteReminderAt(
              dates.timeLabel(note.remindAt!, note.remindAt!),
            ),
          ),
    ];

    try {
      await notifier.scheduleNoteReminders(reminders);
    } on Object {
      // The alarms were not laid, so the count must not say they were.
      return state;
    }

    state = reminders.length;
    return reminders.length;
  }
}

final noteReminderSchedulerProvider =
    NotifierProvider<NoteReminderScheduler, int>(NoteReminderScheduler.new);

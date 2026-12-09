import '../../../core/l10n/strings.dart';

/// Where a note's reminder is, as the server sees it.
///
/// Parsed, never computed. A client comparing a timestamp against its own
/// clock is a client that disagrees with the server about whether a
/// reminder has arrived — the same defect as a Dart file subtracting two
/// dates to colour an expiry badge.
///
/// A word this build has never heard of becomes [none] rather than
/// crashing an older app against a newer server.
enum ReminderState {
  /// No reminder on this note, which is most notes.
  none,

  /// Set, and still to come.
  scheduled,

  /// The moment has arrived and nothing has gone out yet.
  due,

  /// A notice has been sent. **Wins over [due]**, so nothing nags twice.
  sent;

  static ReminderState parse(String? value) => switch (value) {
    'scheduled' => ReminderState.scheduled,
    'due' => ReminderState.due,
    'sent' => ReminderState.sent,
    _ => ReminderState.none,
  };

  bool get isSet => this != ReminderState.none;

  /// Whether this is a reminder the phone should still ring for.
  ///
  /// `sent` is excluded because something already said it, and `due` is
  /// included because nothing has: a note whose moment passed while the
  /// phone was off should still be mentioned once.
  bool get wantsAnAlarm =>
      this == ReminderState.scheduled || this == ReminderState.due;

  String label(AppStrings strings) => switch (this) {
    ReminderState.none => strings.noteReminderNone,
    ReminderState.scheduled => strings.noteReminderScheduled,
    ReminderState.due => strings.noteReminderDue,
    ReminderState.sent => strings.noteReminderSent,
  };

  /// How long until it, in words, from the server's own day count.
  ///
  /// [days] is negative once the moment has passed, which is the same
  /// convention the wallet's expiry uses — one less field for a client to
  /// get the sign of.
  String sentence(AppStrings strings, int? days) {
    if (days == null) return strings.noteReminderNone;
    if (days < 0) return strings.noteReminderWasDue(days.abs());
    if (days == 0) return strings.noteReminderToday;
    return strings.noteReminderInDays(days);
  }
}

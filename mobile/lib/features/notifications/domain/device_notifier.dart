import 'app_notification.dart';
import 'notification_settings.dart';

/// Why the phone will not show a notification, when it will not.
enum NotifierBlocker {
  /// Nothing is wrong.
  none,

  /// Asked, and the user said no. Asking again is allowed.
  permissionDenied,

  /// Said no and asked not to be asked again. Only Settings can undo
  /// it, so the screen offers that rather than a button that does
  /// nothing.
  permissionPermanentlyDenied,

  /// The platform cannot show them at all.
  unsupported,

  /// **The tray could not be asked.** A platform channel that failed, an
  /// OS that answered with something unexpected, a plugin that is not
  /// there.
  ///
  /// Phase 2 Stage 46. Different from [unsupported], which is a definite
  /// answer, and the difference matters to the person reading the
  /// screen: *this phone will not show notifications* and *we could not
  /// find out* are not the same sentence.
  ///
  /// It exists because [none] means **"nothing is wrong"** and was the
  /// value the screen kept when the question failed — so a tray that
  /// could not be reached read as a tray that was happy.
  /// `RecorderBlocker.unknown` has been this value's twin since Stage
  /// 11; the notifier simply never got one.
  unknown,
}

/// What the device can do about notifications.
class NotifierStatus {
  const NotifierStatus({
    required this.canNotify,
    this.blocker = NotifierBlocker.none,
  });

  const NotifierStatus.blocked(this.blocker) : canNotify = false;

  final bool canNotify;
  final NotifierBlocker blocker;
}

/// Showing and scheduling notifications on this phone.
///
/// ## Two different jobs
///
/// [show] raises something the server has already decided is worth
/// saying — a budget crossed a threshold, a goal hit a milestone. The
/// sync found it; this puts it in front of the user.
///
/// [scheduleReminders] is the other half: an alarm the user asked for,
/// which nothing has happened to trigger. A server cannot ring a phone
/// that has not asked it anything, so reminders are the device's job
/// and are rescheduled whenever the settings change.
abstract interface class DeviceNotifier {
  /// Prepares the platform and asks for permission if it has not been
  /// asked. Called when the user turns notifications on, never at
  /// launch.
  Future<NotifierStatus> prepare();

  /// What the platform says right now, without asking for anything.
  Future<NotifierStatus> status();

  /// Shows one notice.
  ///
  /// [quiet] picks the figureless wording, which is what a lock screen
  /// gets when the user has asked for that.
  Future<void> show(AppNotification notice, {required bool quiet});

  /// Replaces every scheduled reminder with the ones [settings] asks
  /// for. Cancels them all when it asks for none.
  Future<void> scheduleReminders(NotificationSettings settings);

  /// Replaces every **note** reminder with exactly [reminders].
  ///
  /// Phase 2 Stage 7. A note's reminder is a moment the user chose and
  /// nothing has happened to trigger, which is the same thing
  /// [scheduleReminders] is for and the reason it is the device's job: a
  /// server cannot ring a phone about something that has not happened.
  ///
  /// **Replaces** rather than adds, so calling it with the current list is
  /// always safe and is how a reminder that was moved or removed stops
  /// ringing. The one-off alarms live in their own id range, so this
  /// cannot disturb the weekly ones.
  Future<void> scheduleNoteReminders(List<NoteReminder> reminders);

  /// Removes every scheduled reminder.
  Future<void> cancelReminders();

  /// Removes every note reminder, leaving the weekly ones alone.
  Future<void> cancelNoteReminders();

  /// Delivers the tap that *launched* the app, if one did.
  ///
  /// Separate from the ordinary tap callback because the platform
  /// treats them separately. `flutter_local_notifications` says so
  /// plainly: its tap callback fires "when the user selects a
  /// notification ... application was running. To handle when a
  /// notification launched an application, use
  /// getNotificationAppLaunchDetails."
  ///
  /// Which is the common case, not the rare one — somebody taps a
  /// notification *because* the app is not open. Without this, every
  /// such tap opened whatever screen the app starts on.
  Future<void> deliverLaunchTap();

  /// Opens the system settings page, for the one case the app cannot
  /// fix.
  Future<void> openSystemSettings();
}

/// One note asking to be looked at again, at a moment.
///
/// Carries the words rather than the note, because what reaches the phone
/// is a title and a line — and because a notifier that held a `Note`
/// would be a notifier that depends on the notepad.
class NoteReminder {
  const NoteReminder({
    required this.noteId,
    required this.at,
    required this.title,
    required this.body,
  });

  final String noteId;
  final DateTime at;

  /// What the notification says. Already in the reader's language: a
  /// reminder is scheduled now and read later, and the phone has no way
  /// to re-word it when it fires.
  ///
  /// That is the one place a note reminder differs from a notice in the
  /// inbox, which the server stores as a shape and the app words on
  /// reading (`docs/NOTIFICATIONS.md` §5). An alarm has already left.
  final String title;
  final String body;
}

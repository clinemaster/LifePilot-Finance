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

  /// Removes every scheduled reminder.
  Future<void> cancelReminders();

  /// Opens the system settings page, for the one case the app cannot
  /// fix.
  Future<void> openSystemSettings();
}

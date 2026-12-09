import 'package:lifepilot_finance/features/notifications/domain/app_notification.dart';
import 'package:lifepilot_finance/features/notifications/domain/device_notifier.dart';
import 'package:lifepilot_finance/features/notifications/domain/notification_settings.dart';

/// A phone that records what it was asked to do instead of doing it.
///
/// A widget test has no notification tray and must never ask for one.
/// What is worth testing is the decision — which notices get raised,
/// when permission is asked, whether the alarms are re-laid — and all of
/// that is observable from here.
class RecordingNotifier implements DeviceNotifier {
  RecordingNotifier({this.result = const NotifierStatus(canNotify: true)});

  /// What the platform claims it can do.
  final NotifierStatus result;

  final List<AppNotification> shown = [];
  final List<bool> shownQuietly = [];
  final List<NotificationSettings> scheduled = [];

  int prepareCalls = 0;

  /// How many times the app asked whether a notification launched it.
  int launchTapCalls = 0;

  @override
  Future<void> deliverLaunchTap() async {
    launchTapCalls++;
  }

  @override
  Future<NotifierStatus> prepare() async {
    prepareCalls++;
    return result;
  }

  /// How many times the app asked whether the phone *could* notify.
  ///
  /// Worth counting and not only the notifications themselves: on some
  /// Android versions asking is itself what can raise a dialogue, so
  /// "shows nothing" and "asks nothing" are two different claims.
  int statusCalls = 0;

  @override
  Future<NotifierStatus> status() async {
    statusCalls++;
    return result;
  }

  @override
  Future<void> show(AppNotification notice, {required bool quiet}) async {
    shown.add(notice);
    shownQuietly.add(quiet);
  }

  @override
  Future<void> scheduleReminders(NotificationSettings settings) async {
    scheduled.add(settings);
  }

  /// Every note reminder the app has asked the phone for, newest call
  /// last. A list of lists, because the contract is that each call
  /// **replaces** the set rather than adding to it — and a test that
  /// flattened them could not tell the difference.
  final List<List<NoteReminder>> noteReminders = [];

  int noteRemindersCancelled = 0;

  /// What is scheduled now: the last call, or nothing.
  List<NoteReminder> get pendingNoteReminders =>
      noteReminders.isEmpty ? const [] : noteReminders.last;

  @override
  Future<void> scheduleNoteReminders(List<NoteReminder> reminders) async {
    noteReminders.add(List.unmodifiable(reminders));
  }

  @override
  Future<void> cancelNoteReminders() async {
    noteRemindersCancelled++;
    noteReminders.add(const []);
  }

  @override
  Future<void> cancelReminders() async {}

  @override
  Future<void> openSystemSettings() async {}
}

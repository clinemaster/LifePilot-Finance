import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../../core/l10n/date_labels.dart';
import '../../../core/l10n/strings.dart';
import '../domain/app_notification.dart';
import '../domain/notice_wording.dart';
import '../domain/device_notifier.dart';
import '../domain/notification_settings.dart';

/// Notifications on this phone, with no cloud service behind them.
///
/// ## Why local, and what it costs
///
/// Push would mean a Firebase project, a `google-services.json` inside
/// the APK and a service-account credential on the home server. For a
/// single-user product that buys one thing: a notice arriving while the
/// app has been closed for days. Everything else — the alert itself,
/// the tap, the destination — works exactly the same from here, with no
/// Google dependency and nothing secret shipped.
///
/// That one thing is a real cost, and `docs/NOTIFICATIONS.md` says so
/// rather than implying the app is watching while it is closed.
///
/// ## Reminders are alarms, and alarms belong to the phone
///
/// Nothing has happened when a reminder fires; the user asked to be
/// prompted. A server cannot ring a phone that has not asked it
/// anything, so these are scheduled here and rescheduled in full
/// whenever the settings change — cancel everything, then lay down what
/// the settings now ask for. Partial updates are how a reminder
/// survives being switched off.
class LocalDeviceNotifier implements DeviceNotifier {
  LocalDeviceNotifier({
    FlutterLocalNotificationsPlugin? plugin,
    this.onOpened,
    AppStrings? strings,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       strings = strings ?? DateLabels.fallback.strings;

  final FlutterLocalNotificationsPlugin _plugin;

  /// The words the channel names and the reminders are written in.
  ///
  /// Android shows the channel name in its own notification settings, so
  /// a user who reads the app in Kiswahili should find Kiswahili there
  /// too. Optional so a test can build this without localisation; the
  /// provider passes the user's own language.
  final AppStrings strings;

  /// Called with a notice's target when the user taps one.
  final void Function(String target, String targetId)? onOpened;

  /// Separated so Android can show them under their own headings and
  /// the user can silence one without silencing the other.
  ///
  /// The ids are fixed and never translated — Android keys a channel on
  /// its id, and a changed id would silently create a second channel
  /// with the user's choices reset. Only the names change with the
  /// locale.
  AndroidNotificationDetails get _alertChannel => AndroidNotificationDetails(
    'lifepilot_alerts',
    strings.noticeAndroidChannelAlerts,
    channelDescription: strings.noticeAndroidChannelAlertsWhy,
    importance: Importance.defaultImportance,
    priority: Priority.defaultPriority,
  );

  AndroidNotificationDetails get _reminderChannel =>
      AndroidNotificationDetails(
        'lifepilot_reminders',
        strings.noticeAndroidChannelReminders,
        channelDescription: strings.noticeAndroidChannelRemindersWhy,
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
      );

  /// Reminder ids, fixed so rescheduling replaces rather than stacks.
  static const int _transactionReminderBase = 1000;
  static const int _savingsReminderBase = 2000;

  /// Where a note's one-off reminders live.
  ///
  /// Its own range, so replacing the note reminders cannot cancel the
  /// weekly ones and a weekly reschedule cannot cancel a note's. An id is
  /// derived from the note id and kept inside the range, which is what
  /// makes rescheduling the same note replace rather than stack.
  static const int _noteReminderBase = 3000;
  static const int _noteReminderRange = 100000;

  /// The alarm id for a note. Stable for a given id, and inside the range.
  ///
  /// A collision between two notes is possible and its consequence is
  /// small: the second reminder replaces the first, so somebody is
  /// reminded about one note rather than two. The alternative — keeping a
  /// map of note ids to alarm ids on disk — is a second thing to keep in
  /// step for a failure nobody would notice.
  static int noteAlarmId(String noteId) =>
      _noteReminderBase + (noteId.hashCode.abs() % _noteReminderRange);

  bool _ready = false;

  @override
  Future<NotifierStatus> prepare() async {
    if (!await _initialise()) {
      return const NotifierStatus.blocked(NotifierBlocker.unsupported);
    }

    var granted = await Permission.notification.status;

    if (granted.isPermanentlyDenied) {
      return const NotifierStatus.blocked(
        NotifierBlocker.permissionPermanentlyDenied,
      );
    }

    if (!granted.isGranted) {
      granted = await Permission.notification.request();
    }

    if (granted.isGranted) return const NotifierStatus(canNotify: true);
    if (granted.isPermanentlyDenied) {
      return const NotifierStatus.blocked(
        NotifierBlocker.permissionPermanentlyDenied,
      );
    }
    return const NotifierStatus.blocked(NotifierBlocker.permissionDenied);
  }

  @override
  Future<NotifierStatus> status() async {
    final granted = await Permission.notification.status;

    if (granted.isGranted) return const NotifierStatus(canNotify: true);
    if (granted.isPermanentlyDenied) {
      return const NotifierStatus.blocked(
        NotifierBlocker.permissionPermanentlyDenied,
      );
    }
    return const NotifierStatus.blocked(NotifierBlocker.permissionDenied);
  }

  @override
  Future<void> show(AppNotification notice, {required bool quiet}) async {
    if (!await _initialise()) return;

    // The figureless wording when the user asked for it. The inbox
    // still shows the real one — the phone is unlocked and in their
    // hand by then.
    // Written here rather than taken from the row: a notice is shown in
    // the language the user reads today, and the stored sentence is the
    // English one the server keeps for clients with no translations.
    final wording = NoticeWording(strings, DateLabels(strings));
    final title = quiet ? wording.quietTitle(notice) : wording.title(notice);
    final body = quiet ? wording.quietBody(notice) : wording.body(notice);

    await _plugin.show(
      id: notice.id.hashCode & 0x7fffffff,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(android: _alertChannel),
      payload: '${notice.target}:${notice.targetId}',
    );
  }

  @override
  Future<void> scheduleReminders(NotificationSettings settings) async {
    // Everything is cancelled first, always. A reminder that was
    // switched off but survived because the new schedule happened not
    // to overwrite its slot is the bug this avoids.
    await cancelReminders();

    if (!settings.enabled || !settings.wantsReminders) return;
    if (!await _initialise()) return;

    final days = settings.reminderDays.isEmpty
        ? const [1, 2, 3, 4, 5, 6, 7]
        // Monday = 0 here, and DateTime.monday = 1 there.
        : [for (final day in settings.reminderDays) day + 1];

    if (settings.isOn(NoticeChannel.transactionReminders)) {
      await _scheduleWeekly(
        base: _transactionReminderBase,
        days: days,
        settings: settings,
        title: strings.reminderTransactionTitle,
        body: strings.reminderTransactionBody,
        payload: 'transactions:',
      );
    }

    if (settings.isOn(NoticeChannel.savingsReminders)) {
      await _scheduleWeekly(
        base: _savingsReminderBase,
        days: days,
        settings: settings,
        title: strings.reminderSavingsTitle,
        // Never "you should": the user set a goal, they did not sign a
        // contract with their phone.
        body: strings.reminderSavingsBody,
        payload: 'savings:',
      );
    }
  }

  @override
  Future<void> scheduleNoteReminders(List<NoteReminder> reminders) async {
    if (!await _initialise()) return;

    // Replace rather than add: every pending alarm in the note range goes,
    // and then the wanted ones are scheduled. That is what makes calling
    // this with the current list the way to stop a reminder that was
    // moved or removed.
    await cancelNoteReminders();

    final now = tz.TZDateTime.now(tz.local);

    for (final reminder in reminders) {
      final when = tz.TZDateTime.from(reminder.at, tz.local);

      // A moment that has already passed cannot be scheduled, and must
      // not be silently dropped either: `zonedSchedule` with a past date
      // throws on some platforms and fires immediately on others. A
      // reminder whose day arrived while the phone was off is the
      // server's to mention, through the inbox.
      if (!when.isAfter(now)) continue;

      await _plugin.zonedSchedule(
        id: noteAlarmId(reminder.noteId),
        title: reminder.title,
        body: reminder.body,
        scheduledDate: when,
        notificationDetails: NotificationDetails(android: _reminderChannel),
        // Inexact, like the weekly ones: an exact alarm needs a permission
        // Android grants grudgingly, and a reminder does not need the
        // second it lands on.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'notes:${reminder.noteId}',
      );
    }
  }

  @override
  Future<void> cancelNoteReminders() async {
    if (!await _initialise()) return;

    // Asked rather than remembered: the platform knows what is pending
    // and the alternative is a list on disk that drifts from it.
    try {
      final pending = await _plugin.pendingNotificationRequests();
      for (final request in pending) {
        if (request.id >= _noteReminderBase &&
            request.id < _noteReminderBase + _noteReminderRange) {
          await _plugin.cancel(id: request.id);
        }
      }
    } on Object {
      // A platform that cannot list them cannot have scheduled any.
    }
  }

  @override
  Future<void> cancelReminders() async {
    if (!await _initialise()) return;

    for (var day = 1; day <= 7; day++) {
      await _plugin.cancel(id: _transactionReminderBase + day);
      await _plugin.cancel(id: _savingsReminderBase + day);
    }
  }

  @override
  Future<void> deliverLaunchTap() async {
    // `initialize` has to have run before the platform will answer, and
    // on a cold start nothing else has called it yet: `prepare` happens
    // when the user turns notifications on and `show` when there is
    // something to show.
    try {
      if (!await _initialise()) return;

      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch == null || !launch.didNotificationLaunchApp) return;

      final response = launch.notificationResponse;
      if (response == null) return;

      // `initialize` above replays the launching tap to the callback on
      // some platforms and not others, so this would otherwise deliver
      // it a second time and the app would navigate twice. Checked by
      // payload rather than suppressed by a flag, because the replay —
      // when it happens at all — happens inside `initialize`, which is
      // awaited before this line.
      if (response.payload == _lastDelivered) return;
      _opened(response);
    } on Object {
      // Asked at launch, so a platform that cannot answer — a test
      // binding, a desktop build, an OS that has no notifications —
      // must not stop the app starting. There is nothing to deliver
      // on a platform that cannot have been launched by a tap.
    }
  }

  @override
  Future<void> openSystemSettings() => openAppSettings();

  // ------------------------------------------------------------- platform

  Future<void> _scheduleWeekly({
    required int base,
    required List<int> days,
    required NotificationSettings settings,
    required String title,
    required String body,
    required String payload,
  }) async {
    for (final weekday in days) {
      await _plugin.zonedSchedule(
        id: base + weekday,
        title: title,
        body: body,
        scheduledDate: _nextOccurrence(
          weekday: weekday,
          hour: settings.reminderHour,
          minute: settings.reminderMinuteOfHour,
        ),
        notificationDetails: NotificationDetails(
          android: _reminderChannel,
        ),
        // Inexact: an exact alarm needs a permission Android grants
        // grudgingly and a reminder does not need the second it lands
        // on.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        payload: payload,
      );
    }
  }

  /// The next time this weekday and time comes round, in the user's own
  /// zone — which is the only zone a reminder makes sense in.
  tz.TZDateTime _nextOccurrence({
    required int weekday,
    required int hour,
    required int minute,
  }) {
    final now = tz.TZDateTime.now(tz.local);
    var when = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );

    while (when.weekday != weekday || !when.isAfter(now)) {
      when = when.add(const Duration(days: 1));
    }
    return when;
  }

  Future<bool> _initialise() async {
    if (_ready) return true;

    try {
      tzdata.initializeTimeZones();
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } on Object {
      // A phone whose zone cannot be read still gets reminders, just in
      // UTC. Silence would be worse than an hour's drift.
    }

    _ready = await _plugin.initialize(
          settings: const InitializationSettings(
            android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          ),
          onDidReceiveNotificationResponse: _opened,
        ) ??
        false;

    return _ready;
  }

  /// The last payload handed to [onOpened], so the launching tap is not
  /// delivered twice. See [deliverLaunchTap].
  String? _lastDelivered;

  void _opened(NotificationResponse response) {
    final payload = response.payload ?? '';
    final split = payload.indexOf(':');
    if (split < 0) return;

    _lastDelivered = payload;
    onOpened?.call(payload.substring(0, split), payload.substring(split + 1));
  }
}

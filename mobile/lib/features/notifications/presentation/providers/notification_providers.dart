import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/latest.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/time/clock.dart';
import '../../../../core/review/broken_reads.dart';
import '../../data/api_notification_repository.dart';
import '../../data/mock_notification_repository.dart';
import '../../data/local_device_notifier.dart';
import '../../domain/app_notification.dart';
import '../../domain/device_notifier.dart';
import '../../domain/notice_destination.dart';
import '../../domain/notification_repository.dart';
import '../../domain/notification_settings.dart';

/// One tapped notification, waiting for a router to open it.
///
/// Outside Riverpod on purpose — see `PendingNotice`. Kept alive for the
/// process because a tap that launches the app arrives before anything
/// has been built.
final pendingNotice = PendingNotice();

/// The phone's own notification machinery.
final deviceNotifierProvider = Provider<DeviceNotifier>(
  (ref) => LocalDeviceNotifier(
    strings: ref.watch(appStringsProvider),
    // Without this, every notification this app has ever shown opened
    // the dashboard: the payload was written and the callback was never
    // supplied.
    onOpened: pendingNotice.opened,
  ),
);

/// Which awkward state a mock build is playing.
class MockNotificationScenarioController
    extends Notifier<MockNotificationScenario> {
  @override
  MockNotificationScenario build() => MockNotificationScenario.normal;

  void select(MockNotificationScenario scenario) {
    state = scenario;

    // Handed to the live instance rather than rebuilding it, for the
    // reason every other scenario controller does: switching to "saving
    // fails" must not empty the inbox being looked at.
    final repository = ref.read(notificationRepositoryProvider);
    if (repository is MockNotificationRepository) {
      repository.scenario = scenario;
    }
  }
}

final mockNotificationScenarioProvider =
    NotifierProvider<
      MockNotificationScenarioController,
      MockNotificationScenario
    >(MockNotificationScenarioController.new);

/// Where notices come from.
///
/// The server when there is one, and the mock when there is not — which
/// is Stage 28, closing risk **R48**. For twenty stages this answered
/// **null** without a backend, on the argument that *the inbox is a
/// server feature, so a demo build shows the empty state rather than a
/// list of invented alerts*. Half of that was right: the events are the
/// server's to find. The other half made every notice, the tap that
/// opens one, and **the whole notification settings screen** impossible
/// to look at in the build this project is reviewed in — see
/// `MockNotificationRepository`.
///
/// Still nullable, and the null is now only ever an override: `test/api/
/// live_harness.dart` turns the inbox off so a test about something else
/// is not also a test about notifications. The controller's guards stay
/// where they are for that case.
final notificationRepositoryProvider = Provider<NotificationRepository?>((ref) {
  final client = ref.watch(apiClientProvider);
  if (client != null) {
    return ApiNotificationRepository(
      client: client,
      now: ref.watch(clockProvider),
      strings: ref.watch(appStringsProvider),
    );
  }

  return MockNotificationRepository(
    now: ref.watch(clockProvider),
    // Read rather than watched, the way every other mock's strings are:
    // a language change must not rebuild the repository, because
    // rebuilding it would reseed the inbox — and the notices are the
    // server's English anyway, written into words by `NoticeWording` at
    // the moment they are shown.
    strings: ref.read(appStringsProvider),
    scenario: ref.watch(mockNotificationScenarioProvider),
    // Review controls' one switch (Stage 23, risk R72), asked at the
    // moment of a read.
    readsFail: () => ref.read(brokenReadsProvider),
  );
});

/// The inbox, and what is happening to it.
class NotificationState {
  const NotificationState({
    this.inbox = NotificationInbox.empty,
    this.settings = NotificationSettings.initial,
    this.blocker = NotifierBlocker.none,
    this.isLoading = false,
    this.error,
  });

  final NotificationInbox inbox;
  final NotificationSettings settings;

  /// Why the phone will not show a notification, when it will not. The
  /// inbox still works: a blocked phone is a phone that cannot
  /// interrupt, not one that cannot be read.
  final NotifierBlocker blocker;

  final bool isLoading;
  final String? error;

  bool get isAvailable => error == null;

  NotificationState copyWith({
    NotificationInbox? inbox,
    NotificationSettings? settings,
    NotifierBlocker? blocker,
    bool? isLoading,
    String? error,
    bool clearError = false,
  }) => NotificationState(
    inbox: inbox ?? this.inbox,
    settings: settings ?? this.settings,
    blocker: blocker ?? this.blocker,
    isLoading: isLoading ?? this.isLoading,
    error: clearError ? null : (error ?? this.error),
  );
}

/// The inbox, the settings, and the one place that fires a notification.
///
/// ## Why the sync decides what the phone shows
///
/// The server returns only what it newly wrote. Everything else is
/// already in the inbox and has already been seen. Firing a
/// notification for each returned notice — and nothing else — is what
/// stops a week away from the app arriving as a week of buzzing.
class NotificationController extends Notifier<NotificationState> {
  /// Orders the two reads that both write the inbox.
  ///
  /// [load] runs from the inbox screen's `initState` and the settings
  /// screen's; [sync] runs from pull-to-refresh. Open the inbox and pull
  /// before the first read lands and the older answer replaced the newer
  /// one, putting the pre-sync inbox back under a spinner that had just
  /// finished. See `core/providers/latest.dart`.
  final Latest _latest = Latest();

  @override
  NotificationState build() => const NotificationState();

  NotificationRepository? get _repository =>
      ref.read(notificationRepositoryProvider);

  DeviceNotifier get _device => ref.read(deviceNotifierProvider);

  AppStrings get _strings => ref.read(appStringsProvider);

  /// Loads the inbox without asking the server to look for new events.
  Future<void> load() async {
    final repository = _repository;
    if (repository == null) return;

    final ticket = _latest.take();
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final inbox = await repository.inbox();
      final settings = await repository.settings();
      if (!_latest.holds(ticket)) return;
      state = state.copyWith(
        inbox: inbox,
        settings: settings,
        isLoading: false,
      );
    } on NotificationsUnavailable catch (failure) {
      if (!_latest.holds(ticket)) return;
      state = state.copyWith(isLoading: false, error: failure.message);
    } on Object {
      if (!_latest.holds(ticket)) return;
      state = state.copyWith(
        isLoading: false,
        error: _strings.noticeLoadFailed,
      );
    }
  }

  /// Asks the server what is newly true, and shows it.
  ///
  /// Called when the app opens and when the user pulls to refresh.
  /// Silent about its own failures: a notification sync that cannot
  /// reach the server is not worth an error on a screen the user opened
  /// for something else.
  Future<void> sync({bool quietly = true}) async {
    final repository = _repository;
    if (repository == null) return;

    final ticket = _latest.take();

    try {
      final result = await repository.sync();

      // A `load` started after this one must win: it read the inbox more
      // recently than this sync did.
      if (!_latest.holds(ticket)) return;

      state = state.copyWith(
        settings: result.settings,
        inbox: NotificationInbox(
          notices: state.inbox.notices,
          unreadCount: result.unreadCount,
        ),
        clearError: true,
      );

      // Phase 2 Stage 8 adds the one exception: a note reminder has
      // already rung on this phone as a local alarm (decision D138),
      // because a server cannot ring a phone about a moment somebody
      // chose and nothing triggered. Its notice is the *record* — the
      // inbox row, and the copy that reaches somebody whose phone was
      // off — and showing it again would be the same reminder twice.
      // Risk R45, closed here, because the alarm is the app's.
      final toShow = [
        for (final notice in result.fresh)
          if (!notice.kind.alreadyRang) notice,
      ];

      if (toShow.isNotEmpty && result.settings.enabled) {
        final status = await _device.status();
        if (status.canNotify) {
          for (final notice in toShow) {
            await _device.show(
              notice,
              quiet: result.settings.quietContent,
            );
          }
        }
      }

      // The list itself, so a screen already open shows what arrived.
      await load();
    } on Object {
      if (!quietly) {
        state = state.copyWith(
          error: _strings.noticeSyncFailed,
        );
      }
    }
  }

  Future<void> markRead(String id) async {
    final repository = _repository;
    if (repository == null) return;

    _applyLocally(id, isRead: true);
    try {
      await repository.markRead(id);
    } on Object {
      // The row is read on screen either way; the next load settles it.
    }
  }

  Future<void> markAllRead() async {
    final repository = _repository;
    if (repository == null) return;

    state = state.copyWith(
      inbox: NotificationInbox(
        notices: [
          for (final notice in state.inbox.notices)
            notice.copyWith(isRead: true),
        ],
        unreadCount: 0,
      ),
    );

    try {
      await repository.markAllRead();
    } on Object {
      await load();
    }
  }

  Future<void> dismiss(String id) async {
    final repository = _repository;
    if (repository == null) return;

    final remaining = <AppNotification>[];
    var unread = state.inbox.unreadCount;

    for (final notice in state.inbox.notices) {
      if (notice.id == id) {
        if (!notice.isRead) unread -= 1;
      } else {
        remaining.add(notice);
      }
    }

    state = state.copyWith(
      inbox: NotificationInbox(
        notices: remaining,
        unreadCount: unread < 0 ? 0 : unread,
      ),
    );

    try {
      await repository.dismiss(id);
    } on Object {
      // Gone from the screen either way — the user asked. The next
      // load settles what the server thinks.
      await load();
    }
  }

  Future<void> dismissAll() async {
    final repository = _repository;
    if (repository == null) return;

    state = state.copyWith(inbox: NotificationInbox.empty);

    try {
      await repository.dismissAll();
    } on Object {
      await load();
    }
  }

  /// Changes a setting, and re-lays the device's alarms to match.
  ///
  /// Both halves, always: a channel switched off whose alarm survived
  /// is a notification the user explicitly declined.
  Future<void> update(NotificationChanges changes) async {
    final repository = _repository;
    if (repository == null) return;

    try {
      final settings = await repository.updateSettings(changes);
      state = state.copyWith(settings: settings, clearError: true);
      await _device.scheduleReminders(settings);
    } on Object {
      state = state.copyWith(
        error: _strings.noticeSaveFailed,
      );
    }
  }

  /// Asks the phone for permission, at the moment the user turns
  /// notifications on — never at launch.
  Future<NotifierStatus> askForPermission() async {
    final status = await _device.prepare();
    state = state.copyWith(blocker: status.blocker);

    if (status.canNotify) {
      await _device.scheduleReminders(state.settings);
    }
    return status;
  }

  Future<void> refreshBlocker() async {
    // Caught, because the caller cannot catch it: every screen that asks
    // this does so from a `Future.microtask` in `initState` whose future
    // is discarded, so a throw here is an error with no listener. In a
    // test that is reported or not depending on how long the test runs
    // afterwards; in somebody's hands it is a screen that quietly keeps
    // saying `none`, which means *nothing is wrong* (Phase 2 Stage 46).
    try {
      final status = await _device.status();
      state = state.copyWith(blocker: status.blocker);
    } catch (_) {
      // Not `none`. We did not learn that nothing is wrong; we learned
      // nothing. The screen says so and offers the two things that
      // might help.
      state = state.copyWith(blocker: NotifierBlocker.unknown);
    }
  }

  void _applyLocally(String id, {required bool isRead}) {
    var unread = state.inbox.unreadCount;

    final updated = [
      for (final notice in state.inbox.notices)
        if (notice.id == id)
          () {
            if (notice.isRead != isRead) {
              unread = isRead ? unread - 1 : unread + 1;
            }
            return notice.copyWith(isRead: isRead);
          }()
        else
          notice,
    ];

    state = state.copyWith(
      inbox: NotificationInbox(
        notices: updated,
        unreadCount: unread.clamp(0, 1 << 30),
      ),
    );
  }
}

final notificationsProvider =
    NotifierProvider<NotificationController, NotificationState>(
      NotificationController.new,
    );

/// Just the unread count, for the badge on the bell.
final unreadNoticeCountProvider = Provider<int>(
  (ref) => ref.watch(notificationsProvider).inbox.unreadCount,
);

/// Whether note reminders are wanted at all.
///
/// A narrow provider rather than the whole state, because the thing that
/// watches it — `NoteReminderScheduler` — makes platform calls, and
/// waking it for every change to an inbox it does not read would be a
/// platform call per notice.
///
/// It defaults to on before the settings have been fetched
/// (`NotificationSettings.initial`), which is the safe direction: a
/// scheduler that cancelled somebody's alarms while waiting for a
/// request would lose reminders over a slow connection.
final noteRemindersWantedProvider = Provider<bool>(
  (ref) => ref
      .watch(notificationsProvider)
      .settings
      .isOn(NoticeChannel.noteReminders),
);

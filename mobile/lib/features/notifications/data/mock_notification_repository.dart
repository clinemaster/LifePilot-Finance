import '../../../core/mock/mock_delay.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/review/broken_reads.dart';
import '../domain/app_notification.dart';
import '../domain/notification_repository.dart';
import '../domain/notification_settings.dart';

/// Which awkward state a reviewer wants to look at.
///
/// Three, chosen the way the notepad's three were: each is a screen
/// somebody had to design and none can be reached by using the app
/// normally. The fourth state every list has — a read that fails — is the
/// global switch's, not a scenario.
enum MockNotificationScenario {
  /// Everything works, and the inbox has something in it.
  normal,

  /// A quiet account: nothing has happened and a sync finds nothing.
  ///
  /// This was the *only* thing a build without a backend could show
  /// before Stage 28, and it is worth keeping reachable — an inbox with
  /// nothing in it is a real state and its empty screen is a real design.
  emptyInbox,

  /// Saving a setting fails. The switch has to go back and say so.
  savingFails,
}

/// The inbox, without a server.
///
/// ## Why this exists at all
///
/// It is the thirteenth mock and it arrived twenty stages late (risk
/// **R48**, raised in Stage 8, closed in Stage 28). Every other feature
/// has had two repositories since the stage it was built in; the inbox
/// had one, and `notificationRepositoryProvider` answered **null**
/// without a server — which made three things unreviewable in a build
/// with no backend:
///
/// 1. the inbox itself — every sentence it can show, in either language;
/// 2. the **settings screen**, whose switches call a controller that
///    returned at once while the repository was null, so each one snapped
///    back with no error and no explanation. Stage 8's own register entry
///    claimed *"the settings switches are reviewable"*, and they were not;
/// 3. where a notice leads when it is tapped, and the phone notification
///    a sync raises — including the one it deliberately does not raise.
///
/// ## It sends what the server sends, not what the screen shows
///
/// A notice carries a [AppNotification.template] and its
/// [AppNotification.params]; `NoticeWording` writes the sentence from
/// them in whichever language the reader is in today. So the seeded rows
/// below hold **template ids, figures and the server's English**, exactly
/// as `src/lifepilot/notifications.py` does — and the inbox is therefore
/// reviewable in Kiswahili without one translated string living here. One
/// row deliberately carries no template, which is how the fallback to the
/// server's own sentence gets looked at.
///
/// The seeds also agree with the other mocks: the expiring document is
/// `MockWalletRepository`'s National ID, twenty-one days out because that
/// is what that document says, and the note reminder is the notepad's
/// *Renew the licence*. A notice whose tap landed on something that was
/// not there would be worse than no notice.
class MockNotificationRepository implements NotificationRepository {
  MockNotificationRepository({
    required this.now,
    required this.strings,
    this.scenario = MockNotificationScenario.normal,
    this.delay = MockDelay.read,
    List<AppNotification>? notices,
    this.readsFail = readsWork,
  }) : _notices = [...notices ?? seededNotices(now())];

  final DateTime Function() now;

  /// The words its failure sentences are written in — the only strings
  /// this class needs, because the notices themselves are the server's.
  final AppStrings strings;

  /// Mutable so Review controls can change it without rebuilding, which
  /// would throw away the inbox somebody is looking at.
  MockNotificationScenario scenario;

  final Duration delay;

  /// Whether a read should fail, asked **at the moment of the read**.
  ///
  /// Review controls' one switch (Stage 23, risk R72). The sentence it
  /// produces is the one the API repository writes for an unreachable
  /// server, because that is the state being played.
  final bool Function() readsFail;

  final List<AppNotification> _notices;

  NotificationSettings _settings = NotificationSettings.initial;

  /// How many syncs have been asked for, so each one finds something
  /// different.
  int _syncs = 0;

  bool get _isQuietAccount => scenario == MockNotificationScenario.emptyInbox;

  @override
  Future<NotificationInbox> inbox({bool unreadOnly = false}) async {
    await _wait();
    _refuseIfOffline();

    if (_isQuietAccount) return NotificationInbox.empty;

    final rows = [
      for (final notice in _notices)
        if (!unreadOnly || !notice.isRead) notice,
    ];

    return NotificationInbox(notices: rows, unreadCount: _unread);
  }

  /// What a sync finds, which is the point of pulling to refresh.
  ///
  /// Each one writes a different kind, and the third is a **note
  /// reminder** — the one notice the app records without raising, because
  /// the phone already rang for it as a local alarm
  /// (`NoticeKind.alreadyRang`, risk R45). Three pulls therefore produce
  /// three inbox rows and two notifications, which is the behaviour that
  /// rule exists for and could not be looked at before this stage.
  @override
  Future<SyncResult> sync() async {
    await _wait();
    _refuseIfOffline();

    if (_isQuietAccount) {
      return SyncResult(fresh: const [], unreadCount: 0, settings: _settings);
    }

    final fresh = _nextFinding();
    _notices.insert(0, fresh);
    _syncs += 1;

    return SyncResult(
      fresh: [fresh],
      unreadCount: _unread,
      settings: _settings,
    );
  }

  @override
  Future<void> markRead(String id, {bool isRead = true}) async {
    await _wait();
    _replace(id, (notice) => notice.copyWith(isRead: isRead));
  }

  @override
  Future<int> markAllRead() async {
    await _wait();

    var marked = 0;
    for (var index = 0; index < _notices.length; index++) {
      if (_notices[index].isRead) continue;
      _notices[index] = _notices[index].copyWith(isRead: true);
      marked += 1;
    }
    return marked;
  }

  @override
  Future<void> dismiss(String id) async {
    await _wait();
    _notices.removeWhere((notice) => notice.id == id);
  }

  @override
  Future<void> dismissAll() async {
    await _wait();
    _notices.clear();
  }

  @override
  Future<NotificationSettings> settings() async {
    await _wait();
    _refuseIfOffline();
    return _settings;
  }

  /// Applies one change the way the server does: partially.
  ///
  /// A client that toggles one switch does not restate the rest, so
  /// merging rather than replacing is the behaviour being played — and
  /// `savingFails` is the other half, because a switch that cannot be
  /// saved has to go back to where it was.
  @override
  Future<NotificationSettings> updateSettings(
    NotificationChanges changes,
  ) async {
    await _wait();

    if (scenario == MockNotificationScenario.savingFails) {
      throw NotificationsUnavailable(strings.noticeSaveFailed);
    }

    _settings = _settings.copyWith(
      channels: changes.channels == null
          ? null
          : {..._settings.channels, ...changes.channels!},
      enabled: changes.enabled,
      quietContent: changes.quietContent,
      reminderMinute: changes.reminderMinute,
      reminderDays: changes.reminderDays,
    );

    return _settings;
  }

  // --------------------------------------------------------------- plumbing

  int get _unread => _notices.where((notice) => !notice.isRead).length;

  void _replace(String id, AppNotification Function(AppNotification) change) {
    for (var index = 0; index < _notices.length; index++) {
      if (_notices[index].id == id) {
        _notices[index] = change(_notices[index]);
        return;
      }
    }
  }

  void _refuseIfOffline() {
    if (!readsFail()) return;
    // The sentence the API repository writes for an unreachable server,
    // which is the state the switch is playing.
    throw NotificationsUnavailable(strings.noticeOfflineCatchUp);
  }

  Future<void> _wait() async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
  }

  AppNotification _nextFinding() {
    final at = now();
    final id = 'sync-${_syncs + 1}';

    return switch (_syncs % 3) {
      0 => AppNotification(
        id: id,
        kind: NoticeKind.budget,
        title: 'You are close to your Bills budget',
        body: 'You have used 80% of your Bills budget this month.',
        target: 'budgets',
        targetId: '3',
        template: 'budget_approaching',
        params: const {'category': 'bills', 'percent': 80},
        createdAt: at,
      ),
      1 => AppNotification(
        id: id,
        kind: NoticeKind.savingsMilestone,
        title: 'Halfway to New laptop',
        body: 'You have saved 50% of New laptop.',
        target: 'savings',
        targetId: 'goal-laptop',
        template: 'savings_progress',
        params: const {'goal': 'New laptop', 'percent': 50},
        createdAt: at,
      ),
      // The one that is recorded and not raised.
      _ => AppNotification(
        id: id,
        kind: NoticeKind.noteReminder,
        title: 'Renew the licence',
        body: 'You asked to be reminded about this note.',
        target: 'notes',
        targetId: '2',
        template: 'note_reminder_due',
        params: const {'title': 'Renew the licence'},
        createdAt: at,
      ),
    };
  }

  /// One row for every sentence an inbox can show.
  ///
  /// Twelve templates and one row without a template, which is the
  /// thirteenth sentence: a server that grows a shape this build has
  /// never heard of, falling back to the words it sent.
  static List<AppNotification> seededNotices(DateTime today) {
    DateTime ago({int days = 0, int hours = 0}) =>
        today.subtract(Duration(days: days, hours: hours));

    return [
      // ------------------------------------------------ the wallet's two
      AppNotification(
        id: '1',
        kind: NoticeKind.documentExpiry,
        title: 'National ID expires in 21 days',
        body: 'Your National ID expires in 21 days.',
        target: 'documents',
        targetId: '1',
        template: 'document_expiring',
        params: const {'title': 'National ID', 'kind': 'nida', 'days': 21},
        createdAt: ago(hours: 2),
      ),
      AppNotification(
        id: '2',
        kind: NoticeKind.documentExpiry,
        title: 'Driving licence has expired',
        body: 'Your Driving licence expired 47 days ago.',
        target: 'documents',
        targetId: '2',
        template: 'document_expired',
        params: const {
          'title': 'Driving licence',
          'kind': 'driving_licence',
          'days': 47,
        },
        createdAt: ago(days: 1),
      ),
      // ----------------------------------------------- the notepad's one
      AppNotification(
        id: '3',
        kind: NoticeKind.noteReminder,
        title: 'Renew the licence',
        body: 'You asked to be reminded about this note.',
        target: 'notes',
        targetId: '2',
        template: 'note_reminder_due',
        params: const {'title': 'Renew the licence'},
        isRead: true,
        createdAt: ago(days: 2),
      ),
      // ------------------------------------------------ the four budgets
      AppNotification(
        id: '4',
        kind: NoticeKind.budget,
        title: 'You are over your Food budget',
        body: 'You have gone past your Food budget for this month.',
        target: 'budgets',
        targetId: '1',
        template: 'budget_over',
        params: const {'category': 'food', 'percent': 112},
        createdAt: ago(days: 2, hours: 6),
      ),
      AppNotification(
        id: '5',
        kind: NoticeKind.budget,
        title: 'You are close to your Transport budget',
        body: 'You have used 92% of your Transport budget this month.',
        target: 'budgets',
        targetId: '2',
        template: 'budget_near',
        params: const {'category': 'transport', 'percent': 92},
        isRead: true,
        createdAt: ago(days: 3),
      ),
      AppNotification(
        id: '6',
        kind: NoticeKind.budget,
        // No category: the budget for the whole month rather than one
        // category, which is the empty-string case `NoticeWording` words
        // as *your monthly budget*.
        title: 'You are close to your monthly budget',
        body: 'You have used 85% of your monthly budget this month.',
        target: 'budgets',
        template: 'budget_approaching',
        params: const {'category': '', 'percent': 85},
        isRead: true,
        createdAt: ago(days: 4),
      ),
      AppNotification(
        id: '7',
        kind: NoticeKind.budget,
        title: 'You went over your Shopping budget',
        body: 'You went past your Shopping budget last month.',
        target: 'budgets',
        targetId: '4',
        template: 'budget_past',
        params: const {'category': 'shopping', 'percent': 104},
        isRead: true,
        createdAt: ago(days: 8),
      ),
      // ------------------------------------------------ the savings' two
      AppNotification(
        id: '8',
        kind: NoticeKind.savingsMilestone,
        title: 'Emergency fund is complete',
        body: 'You have reached your Emergency fund goal.',
        target: 'savings',
        targetId: 'goal-emergency',
        template: 'savings_complete',
        params: const {'goal': 'Emergency fund', 'percent': 100},
        isRead: true,
        createdAt: ago(days: 11),
      ),
      AppNotification(
        id: '9',
        kind: NoticeKind.savingsMilestone,
        title: 'Three quarters of the way to Zanzibar trip',
        body: 'You have saved 75% of Zanzibar trip.',
        target: 'savings',
        targetId: 'goal-zanzibar',
        template: 'savings_progress',
        params: const {'goal': 'Zanzibar trip', 'percent': 75},
        isRead: true,
        createdAt: ago(days: 14),
      ),
      // ---------------------------------------- the month, said two ways
      AppNotification(
        id: '10',
        kind: NoticeKind.monthlySummary,
        title: 'Your November summary is ready',
        body:
            'You received TSh 2,450,000 and spent TSh 1,780,000. Most of it '
            'went on food.',
        target: 'reports',
        template: 'summary_with_top',
        params: const {
          'month': '2026-11',
          'income': 'TSh 2,450,000',
          'expense': 'TSh 1,780,000',
          'top': 'food',
        },
        isRead: true,
        createdAt: ago(days: 16),
      ),
      AppNotification(
        id: '11',
        kind: NoticeKind.monthlySummary,
        title: 'Your October summary is ready',
        body: 'You received TSh 2,300,000 and spent TSh 1,120,000.',
        target: 'reports',
        template: 'summary_plain',
        params: const {
          'month': '2026-10',
          'income': 'TSh 2,300,000',
          'expense': 'TSh 1,120,000',
        },
        isRead: true,
        createdAt: ago(days: 46),
      ),
      AppNotification(
        id: '12',
        kind: NoticeKind.budgetPeriod,
        title: 'Your December budgets have started',
        body: 'Three budgets carried over into the new month.',
        target: 'budgets',
        template: 'period_budgets',
        params: const {'month': '2026-12', 'count': 3},
        isRead: true,
        createdAt: ago(days: 9),
      ),
      // -------------------------------------- a shape with no template
      //
      // A savings reminder is an alarm the phone lays, so the server
      // writes no template for it — and a newer server growing a
      // fourteenth shape would look exactly like this. Both fall back to
      // the sentence the server sent, which is English because the CLI
      // and the dashboard read the same row.
      AppNotification(
        id: '13',
        kind: NoticeKind.savingsReminder,
        title: 'Time to set something aside',
        body: 'You asked to be reminded about your savings each week.',
        target: 'savings',
        isRead: true,
        createdAt: ago(days: 6),
      ),
      // ----------------------------------------- repeating money (D2)
      //
      // Both shapes, because the difference between them is whether the
      // reader has to do anything — and a seeded inbox that showed only
      // one of them would make the other reviewable nowhere.
      AppNotification(
        id: 'r1',
        kind: NoticeKind.recurringGenerated,
        title: 'House rent',
        body: '1 entry recorded. Confirm it once the money has actually '
            'moved.',
        target: 'transactions',
        // The schedule seeded by `MockRecurringRepository`, so a tapped
        // notice lands on something that exists.
        targetId: 'sched-rent',
        template: 'recurring_to_confirm',
        params: const {'name': 'House rent', 'count': 1},
        // Oldest, and both already **read**. These two exist because
        // `inbox_test.dart` fails the build on a template the app can word
        // that no seeded notice shows — not because the inbox needs to
        // open on them or because somebody's unread badge should carry
        // them. Dating them last and marking them read leaves every
        // ordering and unread assertion in the suite untouched, so the
        // only consequence is the two the totals have to allow for.
        isRead: true,
        createdAt: ago(days: 9),
      ),
      AppNotification(
        id: 'r2',
        kind: NoticeKind.recurringGenerated,
        title: 'Salary',
        body: '1 entry was recorded for you.',
        target: 'transactions',
        targetId: 'sched-salary',
        template: 'recurring_recorded',
        params: const {'name': 'Salary', 'count': 1},
        isRead: true,
        createdAt: ago(days: 9, hours: 4),
      ),
    ];
  }
}

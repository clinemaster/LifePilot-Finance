/// What a notice is about, and therefore where tapping it should land.
enum NoticeKind {
  budget,
  savingsMilestone,
  monthlySummary,
  budgetPeriod,
  transactionReminder,
  savingsReminder,
  // Phase 2 Stage 8. The first two notices that are not about money.
  documentExpiry,
  noteReminder,

  /// A schedule recorded something. Release 2 Phase D2, and the only kind
  /// in this list about a row the **product** wrote rather than one the
  /// user made.
  recurringGenerated;

  /// Whether the phone has already rung for this before the server said
  /// anything.
  ///
  /// True for exactly one kind. A note's reminder is scheduled as a local
  /// alarm the moment it is set (decision D138), because a server cannot
  /// ring a phone about a moment somebody chose and nothing triggered.
  /// The server's notice for it is the *record* — so that it sits in the
  /// inbox beside everything else, and so that somebody whose phone was
  /// off still finds it — and raising it again on arrival would be the
  /// same reminder twice.
  ///
  /// Risk R45, closed here: the alarm is the app's, so the reconciling is
  /// the app's too.
  bool get alreadyRang => this == NoticeKind.noteReminder;

  /// Read from the server's own name for it.
  ///
  /// An unknown kind reads as a budget-less, goal-less general notice
  /// rather than throwing: a server that grows a ninth kind should not
  /// blank an inbox on an older build, and the words are still worth
  /// reading.
  static NoticeKind fromName(String? value) => switch (value) {
    'budget' => NoticeKind.budget,
    'savings_milestone' => NoticeKind.savingsMilestone,
    'monthly_summary' => NoticeKind.monthlySummary,
    'budget_period' => NoticeKind.budgetPeriod,
    'transaction_reminder' => NoticeKind.transactionReminder,
    'savings_reminder' => NoticeKind.savingsReminder,
    'document_expiry' => NoticeKind.documentExpiry,
    'note_reminder' => NoticeKind.noteReminder,
    'recurring_generated' => NoticeKind.recurringGenerated,
    _ => NoticeKind.monthlySummary,
  };
}

/// One thing the app has to tell you.
///
/// ## Two wordings, one notice
///
/// [title] and [body] say what happened, with the figures in them.
/// [quietTitle] and [quietBody] say the same thing with every figure
/// removed. The inbox always shows the first pair — the phone is
/// already unlocked and in the user's hand. The second pair is what
/// goes to a lock screen when the user has asked for that, because
/// "You have used 90% of your Food budget" is nobody else's business.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
    this.quietTitle = '',
    this.quietBody = '',
    this.target = '',
    this.targetId = '',
    this.template = '',
    this.params = const {},
    this.isRead = false,
  });

  final String id;
  final NoticeKind kind;

  final String title;
  final String body;

  final String quietTitle;
  final String quietBody;

  /// Which screen this belongs to, and which row on it.
  final String target;
  final String targetId;

  /// Which sentence this is, and what it is about.
  ///
  /// The server sends both alongside [title] and [body], and
  /// `NoticeWording` writes the words from them in whichever language
  /// the reader is in today. Empty for a row from a server that does
  /// not send them, which falls back to the stored sentence.
  final String template;
  final Map<String, Object?> params;

  final bool isRead;
  final DateTime createdAt;

  AppNotification copyWith({bool? isRead}) => AppNotification(
    id: id,
    kind: kind,
    title: title,
    body: body,
    createdAt: createdAt,
    quietTitle: quietTitle,
    quietBody: quietBody,
    target: target,
    targetId: targetId,
    template: template,
    params: params,
    isRead: isRead ?? this.isRead,
  );

  @override
  bool operator ==(Object other) => other is AppNotification && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// The inbox as a whole.
class NotificationInbox {
  const NotificationInbox({
    required this.notices,
    required this.unreadCount,
  });

  static const NotificationInbox empty = NotificationInbox(
    notices: [],
    unreadCount: 0,
  );

  final List<AppNotification> notices;

  /// Counted by the server rather than from [notices], which may be one
  /// page of several — a badge that only counted what had been fetched
  /// would under-report the moment the list got long.
  final int unreadCount;

  bool get isEmpty => notices.isEmpty;

  bool get hasUnread => unreadCount > 0;

  /// What the badge shows. Capped, because a bell with "127" on it is
  /// not a number anyone acts on.
  String get badge => unreadCount > 9 ? '9+' : '$unreadCount';
}

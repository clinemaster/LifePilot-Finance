/// The kinds of thing the app will tell you about.
///
/// Named by what they are for, not by when they fire: "budget alerts"
/// is a thing a user wants or does not want; "daily job at 09:00" is an
/// implementation detail they should never have to reason about.
enum NoticeChannel {
  budgetAlerts('budget_alerts'),
  savingsMilestones('savings_milestones'),
  savingsReminders('savings_reminders'),
  transactionReminders('transaction_reminders'),
  monthlySummary('monthly_summary'),
  // Phase 2 Stage 8. The two that are not about money.
  documentExpiry('document_expiry'),
  noteReminders('note_reminders'),
  // Release 2 Phase D2. The one that is about money and is not a
  // reminder: a transaction appeared that the user did not type.
  recurringGenerated('recurring_generated');

  const NoticeChannel(this.key);

  /// The server's name for it.
  final String key;

  static NoticeChannel? fromKey(String key) {
    for (final channel in NoticeChannel.values) {
      if (channel.key == key) return channel;
    }
    return null;
  }

  /// Whether this one is scheduled on the device rather than written by
  /// the server.
  ///
  /// A reminder is an alarm: nothing has happened, the user simply
  /// asked to be prompted. The phone owns those, because a server
  /// cannot ring a phone that has not asked it anything.
  /// Note reminders are **not** here, even though a note's reminder is
  /// also an alarm the phone owns. What this flag selects is the two
  /// channels that fire at [NotificationSettings.reminderMinute] on
  /// [NotificationSettings.reminderDays] — a weekly nudge whose time the
  /// user picks once. A note's reminder is a moment chosen per note, so
  /// it has no business making a time picker appear.
  bool get isDeviceScheduled =>
      this == NoticeChannel.transactionReminders ||
      this == NoticeChannel.savingsReminders;
}

/// Which group the setting sits in on screen.
enum NoticeGroup {
  yourMoney,
  reminders,
  summaries,
  /// Phase 2 Stage 8: the wallet and the notepad.
  yourThings;

  List<NoticeChannel> get channels => switch (this) {
    NoticeGroup.yourMoney => const [
      NoticeChannel.budgetAlerts,
      NoticeChannel.savingsMilestones,
    ],
    NoticeGroup.reminders => const [
      NoticeChannel.transactionReminders,
      NoticeChannel.savingsReminders,
    ],
    NoticeGroup.summaries => const [NoticeChannel.monthlySummary],
    NoticeGroup.yourThings => const [
      NoticeChannel.documentExpiry,
      NoticeChannel.noteReminders,
      NoticeChannel.recurringGenerated,
    ],
  };
}

/// What the user wants to hear about, and how.
///
/// Held by the server so the choice follows the account to a second
/// device. The one thing a server cannot do is ring a phone at eight in
/// the evening, so [reminderMinute] and [reminderDays] are stored there
/// but acted on here.
class NotificationSettings {
  const NotificationSettings({
    required this.channels,
    this.enabled = true,
    this.quietContent = true,
    this.reminderMinute = 20 * 60,
    this.reminderDays = const [],
  });

  static const NotificationSettings initial = NotificationSettings(
    channels: {
      NoticeChannel.budgetAlerts: true,
      NoticeChannel.savingsMilestones: true,
      NoticeChannel.savingsReminders: false,
      NoticeChannel.transactionReminders: false,
      NoticeChannel.monthlySummary: false,
      // On, unlike the two reminder channels above, and the difference is
      // who is asking whom. A transaction reminder is the app asking the
      // user to come and do some bookkeeping. An expiring passport is the
      // user's own earlier request being answered: somebody who filed a
      // document with an expiry date and a reminder window has already
      // said they want to hear about it. Defaulting these off would mean
      // the feature does nothing until a settings screen is found.
      //
      // Mirrors `notifications.DEFAULT_CHANNELS`, and is held to it by
      // `tests/test_api_notifications.py`.
      NoticeChannel.documentExpiry: true,
      NoticeChannel.noteReminders: true,
      // Release 2 Phase D. On, and the strongest case of the three: a
      // transaction appeared in somebody's ledger that they did not type.
      NoticeChannel.recurringGenerated: true,
    },
  );

  final Map<NoticeChannel, bool> channels;

  /// Off means nothing is written and nothing is scheduled, whatever
  /// the individual switches say.
  final bool enabled;

  /// Hides every figure from what a notification shows outside the app.
  final bool quietContent;

  /// Minutes past midnight, in the user's own time.
  final int reminderMinute;

  /// Which days a reminder fires, Monday = 0. Empty means every day.
  final List<int> reminderDays;

  bool isOn(NoticeChannel channel) =>
      enabled && (channels[channel] ?? false);

  int get onCount => enabled
      ? channels.values.where((on) => on).length
      : 0;

  bool get allOff => onCount == 0;

  /// Whether any device-scheduled reminder is wanted at all.
  bool get wantsReminders => NoticeChannel.values
      .where((channel) => channel.isDeviceScheduled)
      .any(isOn);

  /// mm as a pair, for a time picker.
  int get reminderHour => reminderMinute ~/ 60;

  int get reminderMinuteOfHour => reminderMinute % 60;

  NotificationSettings copyWith({
    Map<NoticeChannel, bool>? channels,
    bool? enabled,
    bool? quietContent,
    int? reminderMinute,
    List<int>? reminderDays,
  }) => NotificationSettings(
    channels: channels ?? this.channels,
    enabled: enabled ?? this.enabled,
    quietContent: quietContent ?? this.quietContent,
    reminderMinute: reminderMinute ?? this.reminderMinute,
    reminderDays: reminderDays ?? this.reminderDays,
  );
}

/// One change to the settings.
///
/// Partial on purpose: a client toggling one switch does not restate
/// the rest and so cannot silently reset something it never showed.
class NotificationChanges {
  const NotificationChanges({
    this.channels,
    this.enabled,
    this.quietContent,
    this.reminderMinute,
    this.reminderDays,
  });

  final Map<NoticeChannel, bool>? channels;
  final bool? enabled;
  final bool? quietContent;
  final int? reminderMinute;
  final List<int>? reminderDays;

  Map<String, Object?> toJson() => {
    if (channels != null)
      'channels': {
        for (final entry in channels!.entries) entry.key.key: entry.value,
      },
    if (enabled != null) 'enabled': enabled,
    if (quietContent != null) 'quiet_content': quietContent,
    if (reminderMinute != null) 'reminder_minute': reminderMinute,
    if (reminderDays != null) 'reminder_days': reminderDays,
  };
}

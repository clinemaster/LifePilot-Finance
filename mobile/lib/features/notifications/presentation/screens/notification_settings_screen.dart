import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/router/routes.dart';
import '../../domain/device_notifier.dart';
import '../../domain/notification_settings.dart';
import '../../../settings/presentation/widgets/settings_widgets.dart';
import '../providers/notification_providers.dart';

/// What the app will tell you about, and when.
///
/// ## Grouped by what the message is for
///
/// A user deciding whether to hear about budgets is making a decision
/// about their money, not about a delivery channel. "Budget alerts" is
/// a thing to want or not want; "daily job at 09:00" is an
/// implementation detail they should never have to reason about.
///
/// ## Permission is asked here, not at launch
///
/// Turning a switch on is the moment someone has said they want this.
/// A prompt before anyone has asked for the feature is how people learn
/// to tap Deny by reflex.
class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  ConsumerState<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends ConsumerState<NotificationSettingsScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      final controller = ref.read(notificationsProvider.notifier);
      await controller.load();
      await controller.refreshBlocker();
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final state = ref.watch(notificationsProvider);
    final settings = state.settings;
    final controller = ref.read(notificationsProvider.notifier);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.navNotifications,
        showBack: true,
        onBack: () => _leave(context),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.lg,
            AppSpacing.screenH,
            AppSpacing.xxl,
          ),
          children: [
            if (state.blocker != NotifierBlocker.none && settings.enabled)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sectionGap),
                child: _BlockedNote(
                  blocker: state.blocker,
                  onAllow: () => controller.askForPermission(),
                  onOpenSettings: () =>
                      ref.read(deviceNotifierProvider).openSystemSettings(),
                ),
              ),

            SettingsSection(
              title: strings.noticeAllTitle,
              subtitle: strings.noticeAllSubtitle,
              rows: [
                SettingsRow(
                  title: strings.navNotifications,
                  subtitle: settings.enabled
                      ? strings.noticeOnCount(
                          settings.onCount,
                          NoticeChannel.values.length,
                        )
                      : strings.noticeAllOff,
                  trailing: Switch.adaptive(
                    value: settings.enabled,
                    onChanged: (enabled) => _setEnabled(enabled: enabled),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            _group(
              title: strings.noticeGroupMoney,
              subtitle: strings.noticeGroupMoneySubtitle,
              group: NoticeGroup.yourMoney,
              settings: settings,
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            _group(
              title: strings.noticeGroupReminders,
              subtitle: strings.noticeGroupRemindersSubtitle,
              group: NoticeGroup.reminders,
              settings: settings,
            ),

            if (settings.wantsReminders && settings.enabled) ...[
              const SizedBox(height: AppSpacing.md),
              SettingsSection(
                title: strings.noticeWhen,
                rows: [
                  SettingsRow(
                    title: strings.noticeTime,
                    subtitle: _timeLabel(settings),
                    onTap: () => _pickTime(settings),
                  ),
                  SettingsRow(
                    title: strings.noticeDays,
                    subtitle: _daysLabel(settings),
                    onTap: () => _pickDays(settings),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.sectionGap),

            _group(
              title: strings.noticeGroupSummaries,
              subtitle: strings.noticeGroupSummariesSubtitle,
              group: NoticeGroup.summaries,
              settings: settings,
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            // Phase 2 Stage 8. Below the money, because that is what this
            // app is for, and above privacy, because both of these have
            // more to hide on a lock screen than a budget does.
            _group(
              title: strings.noticeGroupThings,
              subtitle: strings.noticeGroupThingsSubtitle,
              group: NoticeGroup.yourThings,
              settings: settings,
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            SettingsSection(
              title: strings.noticePrivacy,
              subtitle: strings.noticePrivacySubtitle,
              rows: [
                SettingsRow(
                  title: strings.noticeHideAmounts,
                  subtitle: settings.quietContent
                      ? strings.noticeHideAmountsOn
                      : strings.noticeHideAmountsOff,
                  trailing: Switch.adaptive(
                    value: settings.quietContent,
                    onChanged: (quiet) => controller.update(
                      NotificationChanges(quietContent: quiet),
                    ),
                  ),
                ),
              ],
            ),

            if (state.error != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                state.error!,
                style: AppTypography.caption.copyWith(
                  color: context.finance.expenseText,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _group({
    required String title,
    required String subtitle,
    required NoticeGroup group,
    required NotificationSettings settings,
  }) {
    return SettingsSection(
      title: title,
      subtitle: subtitle,
      rows: [
        for (final channel in group.channels)
          SettingsRow(
            title: _title(context.strings, channel),
            subtitle: _description(context.strings, channel),
            trailing: Switch.adaptive(
              value: settings.channels[channel] ?? false,
              // Greyed rather than hidden when the master switch is off:
              // the user can still see what they have chosen.
              onChanged: settings.enabled
                  ? (isOn) => _setChannel(channel, isOn: isOn)
                  : null,
            ),
          ),
      ],
    );
  }

  Future<void> _setEnabled({required bool enabled}) async {
    final controller = ref.read(notificationsProvider.notifier);

    if (enabled) {
      // Asked at the moment the user says yes, and only then.
      await controller.askForPermission();
    }
    await controller.update(NotificationChanges(enabled: enabled));
  }

  Future<void> _setChannel(NoticeChannel channel, {required bool isOn}) async {
    final controller = ref.read(notificationsProvider.notifier);

    if (isOn && ref.read(notificationsProvider).blocker !=
            NotifierBlocker.none) {
      await controller.askForPermission();
    }
    await controller.update(
      NotificationChanges(channels: {channel: isOn}),
    );
  }

  Future<void> _pickTime(NotificationSettings settings) async {
    final chosen = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: settings.reminderHour,
        minute: settings.reminderMinuteOfHour,
      ),
    );
    if (chosen == null) return;

    await ref.read(notificationsProvider.notifier).update(
      NotificationChanges(reminderMinute: chosen.hour * 60 + chosen.minute),
    );
  }

  Future<void> _pickDays(NotificationSettings settings) async {
    final selected = {...settings.reminderDays};
    final dayNames = DateLabels.of(context).shortWeekdays;

    final result = await showModalBottomSheet<List<int>>(
      context: context,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              0,
              AppSpacing.screenH,
              AppSpacing.lg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.strings.noticeWhichDays,
                  style: AppTypography.titleCard.copyWith(
                    color: context.finance.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  context.strings.noticeWhichDaysHint,
                  style: AppTypography.bodySmall.copyWith(
                    color: context.finance.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (var day = 0; day < 7; day++)
                      FilterChip(
                        label: Text(dayNames[day]),
                        selected: selected.contains(day),
                        onSelected: (on) => setSheetState(() {
                          if (on) {
                            selected.add(day);
                          } else {
                            selected.remove(day);
                          }
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                AppButton.primary(
                  label: context.strings.actionDone,
                  onPressed: () =>
                      Navigator.of(context).pop(selected.toList()..sort()),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (result == null) return;
    await ref
        .read(notificationsProvider.notifier)
        .update(NotificationChanges(reminderDays: result));
  }

  String _timeLabel(NotificationSettings settings) =>
      DateLabels.of(context).timeOfDay(settings.reminderMinute);

  String _daysLabel(NotificationSettings settings) {
    if (settings.reminderDays.isEmpty) return context.strings.noticeEveryDay;
    final names = DateLabels.of(context).shortWeekdays;
    return [for (final day in settings.reminderDays) names[day]].join(', ');
  }

  void _leave(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.settings);
    }
  }

  static String _title(AppStrings strings, NoticeChannel channel) =>
      switch (channel) {
        NoticeChannel.budgetAlerts => strings.noticeChannelBudgetAlerts,
        NoticeChannel.savingsMilestones =>
          strings.noticeChannelSavingsMilestones,
        NoticeChannel.savingsReminders =>
          strings.noticeChannelSavingsReminders,
        NoticeChannel.transactionReminders =>
          strings.noticeChannelTransactionReminders,
        NoticeChannel.monthlySummary => strings.noticeChannelMonthlySummary,
        NoticeChannel.documentExpiry => strings.noticeChannelDocumentExpiry,
        NoticeChannel.recurringGenerated =>
          strings.noticeChannelRecurringGenerated,
        NoticeChannel.noteReminders => strings.noticeChannelNoteReminders,
      };

  static String _description(AppStrings strings, NoticeChannel channel) =>
      switch (channel) {
        NoticeChannel.budgetAlerts => strings.noticeChannelBudgetAlertsWhy,
        NoticeChannel.savingsMilestones =>
          strings.noticeChannelSavingsMilestonesWhy,
        NoticeChannel.savingsReminders =>
          strings.noticeChannelSavingsRemindersWhy,
        NoticeChannel.transactionReminders =>
          strings.noticeChannelTransactionRemindersWhy,
        NoticeChannel.monthlySummary =>
          strings.noticeChannelMonthlySummaryWhy,
        NoticeChannel.documentExpiry =>
          strings.noticeChannelDocumentExpiryWhy,
        NoticeChannel.noteReminders =>
          strings.noticeChannelNoteRemindersWhy,
        NoticeChannel.recurringGenerated =>
          strings.noticeChannelRecurringGeneratedWhy,
      };
}

/// What to say when the phone will not show notifications.
class _BlockedNote extends StatelessWidget {
  const _BlockedNote({
    required this.blocker,
    required this.onAllow,
    required this.onOpenSettings,
  });

  final NotifierBlocker blocker;
  final VoidCallback onAllow;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    final (message, action, onPressed) = switch (blocker) {
      NotifierBlocker.permissionDenied => (
        strings.noticeBlockedDenied,
        strings.noticeAllowAction,
        onAllow,
      ),
      NotifierBlocker.permissionPermanentlyDenied => (
        strings.noticeBlockedPermanently,
        strings.voiceOpenSettings,
        onOpenSettings,
      ),
      NotifierBlocker.unsupported => (
        strings.noticeUnsupported,
        null,
        null,
      ),
      // Both actions are offered, because either might work and we do
      // not know which: asking is what would teach us the answer, and
      // Settings is what fixes it if the answer is no.
      NotifierBlocker.unknown => (
        strings.noticeBlockedUnknown,
        strings.noticeAllowAction,
        onAllow,
      ),
      NotifierBlocker.none => ('', null, null),
    };

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                AppIcons.warning,
                size: AppIconSize.sm,
                color: finance.warningText,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  style: AppTypography.caption.copyWith(
                    color: finance.warningText,
                  ),
                ),
              ),
            ],
          ),
          if (action != null) ...[
            const SizedBox(height: AppSpacing.md),
            AppButton.secondary(
              label: action,
              isFullWidth: true,
              onPressed: onPressed,
            ),
          ],
        ],
      ),
    );
  }
}

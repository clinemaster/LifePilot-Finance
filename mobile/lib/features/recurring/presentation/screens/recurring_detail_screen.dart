import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../domain/recurring_schedule.dart';
import '../providers/recurring_providers.dart';
import '../widgets/recurring_widgets.dart';

/// One schedule: what it is, when it next fires, and the three things
/// somebody can do to it.
///
/// ## Pause, resume, cancel — and no delete
///
/// Cancelling is terminal and keeps the row, because the transactions a
/// schedule wrote survive it and a row that was gone could not explain
/// where they came from. So there is no Delete anywhere in this feature,
/// and the confirmation says what cancelling actually does rather than
/// asking *are you sure*.
class RecurringDetailScreen extends ConsumerWidget {
  const RecurringDetailScreen({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final schedule = ref.watch(recurringScheduleProvider(id));

    return Scaffold(
      appBar: AppTopBar(title: strings.recurringDetailTitle),
      body: switch (schedule) {
        AsyncData(:final value) when value != null => _Detail(schedule: value),
        AsyncData() => EmptyState(
          icon: AppIcons.repeating,
          title: strings.recurringGoneTitle,
          message: strings.recurringGoneBody,
        ),
        AsyncError() => ErrorState(
          title: strings.recurringErrorTitle,
          message: strings.recurringErrorBody,
          onRetry: () => ref.invalidate(recurringScheduleProvider(id)),
        ),
        _ => const SkeletonList(itemCount: 3),
      },
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail({required this.schedule});

  final RecurringSchedule schedule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final dates = DateLabels.of(context);
    final doing = ref.watch(recurringControllerProvider);
    final busy = doing != ScheduleAction.idle;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(schedule.name, style: context.text.titleMedium),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: ScheduleStatusChip(status: schedule.status),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              MoneyText(schedule.amount, showSign: false),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SectionHeader(title: strings.recurringAboutSection),
        AppCard(
          child: Column(
            children: [
              _Row(
                label: strings.recurringFrequencyLabel,
                value: schedule.frequency.label(strings),
              ),
              _Row(
                label: strings.txnCategory,
                value: schedule.categoryName(strings),
              ),
              _Row(
                label: strings.recurringStartLabel,
                value: dates.full(schedule.startDate),
              ),
              _Row(
                label: strings.recurringEndLabel,
                value: schedule.endDate == null
                    ? strings.recurringOpenEnded
                    : dates.full(schedule.endDate!),
              ),
              _Row(
                label: strings.recurringNextLabel,
                value: schedule.nextOccurrence == null
                    ? strings.recurringNoNextOccurrence
                    : dates.full(schedule.nextOccurrence!),
              ),
              _Row(
                label: strings.recurringWrittenLabel,
                // Counted by the server, like everything else here.
                value: strings.recurringWrittenCount(
                  schedule.transactionCount,
                ),
              ),
              _Row(
                label: strings.recurringAutoconfirmLabel,
                value: schedule.autoconfirm
                    ? strings.recurringAutoconfirmOn
                    : strings.recurringAutoconfirmOff,
              ),
            ],
          ),
        ),
        if (schedule.note.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          SectionHeader(title: strings.recurringNoteLabel),
          AppCard(child: Text(schedule.note, style: context.text.bodyMedium)),
        ],
        const SizedBox(height: AppSpacing.lg),
        if (!schedule.status.isCancelled) ...[
          AppButton(
            label: strings.actionEdit,
            onPressed: busy
                ? null
                : () => context.push(Routes.recurringEdit(schedule.id)),
            variant: AppButtonVariant.outlined,
            icon: AppIcons.edit,
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton(
            label: schedule.status.isActive
                ? strings.recurringPause
                : strings.recurringResume,
            onPressed: busy ? null : () => _hold(context, ref),
            variant: AppButtonVariant.secondary,
            icon: schedule.status.isActive ? AppIcons.pause : AppIcons.play,
            isLoading: doing == ScheduleAction.pausing ||
                doing == ScheduleAction.resuming,
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton(
            label: strings.recurringCancel,
            onPressed: busy ? null : () => _cancel(context, ref),
            variant: AppButtonVariant.destructive,
            isLoading: doing == ScheduleAction.cancelling,
          ),
        ] else
          AppCard(
            child: Text(
              strings.recurringCancelledWhy,
              style: context.text.bodySmall?.copyWith(
                color: context.finance.textSecondary,
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _hold(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;
    final controller = ref.read(recurringControllerProvider.notifier);
    final paused = schedule.status.isActive;

    final changed = paused
        ? await controller.pause(schedule.id)
        : await controller.resume(schedule.id);

    if (!context.mounted) return;
    if (changed == null) {
      AppSnackbar.error(context, strings.recurringSaveFailed);
      return;
    }
    AppSnackbar.success(
      context,
      // Resuming says what it did *not* do, because that is the part
      // somebody would otherwise worry about: the months it was paused
      // for do not arrive.
      paused ? strings.recurringPaused : strings.recurringResumed,
    );
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;
    final agreed = await AppDialog.confirm(
      context,
      title: strings.recurringCancelTitle,
      // Says what happens rather than asking "are you sure": the
      // transactions it already wrote stay, and that is the thing
      // somebody needs to know before pressing it.
      message: strings.recurringCancelWhy,
      confirmLabel: strings.recurringCancel,
      isDestructive: true,
    );
    if (agreed != true || !context.mounted) return;

    final stopped = await ref
        .read(recurringControllerProvider.notifier)
        .cancel(schedule.id);

    if (!context.mounted) return;
    if (stopped == null) {
      AppSnackbar.error(context, strings.recurringSaveFailed);
      return;
    }
    AppSnackbar.success(context, strings.recurringCancelled);
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: context.text.bodySmall?.copyWith(
              color: context.finance.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Text(
            value,
            style: context.text.bodyMedium,
            textAlign: TextAlign.end,
          ),
        ),
      ],
    ),
  );
}

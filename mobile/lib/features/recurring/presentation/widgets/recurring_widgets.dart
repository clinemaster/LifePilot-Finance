import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../domain/recurring_schedule.dart';

/// What a schedule's state looks like, in words and a colour and an icon.
///
/// `StatusIndicator` carries all three on purpose — colour alone cannot
/// say a state — so this only has to decide which tone a status is.
class ScheduleStatusChip extends StatelessWidget {
  const ScheduleStatusChip({required this.status, super.key});

  final ScheduleStatus status;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    return StatusIndicator(
      label: status.label(strings),
      tone: switch (status) {
        // Not `success`. An active schedule is the ordinary case, and a
        // green tick on every row would make the one or two that need
        // attention invisible among them.
        ScheduleStatus.active => StatusTone.info,
        ScheduleStatus.paused => StatusTone.pending,
        ScheduleStatus.cancelled => StatusTone.error,
      },
      compact: true,
    );
  }
}

/// One repeating income or expense, as a row in the list.
///
/// ## The next date is the point
///
/// A list of repeating payments is read to answer one question — *what is
/// coming, and when* — so the date gets its own line rather than being
/// buried in a subtitle. It arrives computed from the server
/// (`next_occurrence`); nothing here works it out.
class ScheduleCard extends StatelessWidget {
  const ScheduleCard({
    required this.schedule,
    required this.onTap,
    super.key,
  });

  final RecurringSchedule schedule;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final text = context.text;
    final finance = context.finance;
    final next = schedule.nextOccurrence;

    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CategoryIcon(category: schedule.categoryId, size: 36),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      schedule.name,
                      style: text.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${schedule.categoryName(strings)} · '
                      '${schedule.frequency.label(strings)}',
                      style: text.bodySmall?.copyWith(
                        color: finance.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              // `Flexible` rather than a fixed width: at 2.0x text an
              // amount is wider than the row has to spare, and the shape
              // that overflows is a Row with one Expanded child and one
              // intrinsic one. `MoneyText` already shrinks inside what it
              // is given.
              Flexible(child: MoneyText(schedule.amount, showSign: false)),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  next == null
                      ? strings.recurringNoNextOccurrence
                      : strings.recurringNextOn(
                          DateLabels.of(context).full(next),
                        ),
                  style: text.bodySmall?.copyWith(color: finance.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Flexible(child: ScheduleStatusChip(status: schedule.status)),
            ],
          ),
        ],
      ),
    );
  }
}

/// What a catch-up just did, said once.
///
/// Shown after generation rather than silently refreshing a list, because
/// transactions appearing that the user did not type is exactly the thing
/// to tell somebody about. A remainder gets its own clause: one nobody is
/// told about is a ledger that is quietly incomplete.
abstract final class GenerationWording {
  static String of(AppStrings strings, Generation produced) {
    if (!produced.wroteSomething) return strings.recurringNothingOwed;

    final written = strings.recurringGeneratedCount(produced.createdCount);
    return produced.more ? '$written ${strings.recurringMoreOwed}' : written;
  }
}

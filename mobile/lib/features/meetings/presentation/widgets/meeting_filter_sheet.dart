import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/time/clock.dart';
import '../../domain/recording.dart';
import '../providers/meetings_providers.dart';

/// Narrowing the meetings list: what state it is in, and when it happened.
///
/// Release 2 Phase P, §3. A sheet rather than controls on the screen, for
/// `TransactionFilterSheet`'s reason — filtering is occasional and the
/// list is what the screen is for — and built on the same pieces, so
/// somebody who has filtered their transactions recognises this.
///
/// ## Six states, not eight
///
/// `MeetingStatus` has eight values and two of them are not offered.
/// **`deleted`** is the bin, which this product does not show anywhere
/// else; the server will filter by it, and offering it here would be the
/// only way into a screen nothing else admits exists. **`recording`** is a
/// meeting being talked into right now: there is at most one, the
/// indicator at the top of the screen is already showing it, and a filter
/// that usually returns nothing teaches people not to use the filter.
class MeetingFilterSheet extends ConsumerWidget {
  const MeetingFilterSheet({super.key});

  /// The statuses worth filtering by. See the class docstring for the two
  /// that are missing.
  static const List<MeetingStatus> offered = [
    MeetingStatus.completed,
    MeetingStatus.processing,
    MeetingStatus.uploading,
    MeetingStatus.failed,
    MeetingStatus.draft,
    MeetingStatus.archived,
  ];

  static Future<void> show(BuildContext context) => AppBottomSheet.show<void>(
    context,
    title: context.strings.meetFilterTitle,
    child: const MeetingFilterSheet(),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final list = ref.read(recordingListProvider.notifier);

    // Read from the controller rather than held in the sheet: the list
    // behind it filters as each chip is tapped, which is the transactions
    // sheet's decision and the reason there is no *Apply*.
    final filter = list.filter;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Label(strings.meetFilterStatus),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    AppChoiceChip(
                      label: strings.meetFilterAnyStatus,
                      isSelected: filter.status == null,
                      onTap: () => list.narrow(
                        filter.copyWith(clearStatus: true),
                      ),
                    ),
                    for (final status in offered)
                      AppChoiceChip(
                        label: status.label(strings),
                        isSelected: filter.status == status,
                        onTap: () =>
                            list.narrow(filter.copyWith(status: status)),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xl),

                Row(
                  children: [
                    Expanded(child: _Label(strings.meetFilterWhen)),
                    if (filter.after != null || filter.before != null)
                      AppButton.text(
                        label: strings.actionClear,
                        size: AppButtonSize.small,
                        onPressed: () =>
                            list.narrow(filter.copyWith(clearDates: true)),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                AppButton.outlined(
                  label: filter.after == null && filter.before == null
                      ? strings.meetFilterAnyDate
                      : DateLabels.of(
                          context,
                        ).range(filter.after, filter.before),
                  icon: AppIcons.calendar,
                  onPressed: () => _pickRange(context, ref),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),

        Row(
          children: [
            Expanded(
              child: AppButton.text(
                label: strings.meetFilterClear,
                onPressed: filter.isOn
                    ? () {
                        list.narrow(MeetingFilter.none);
                        Navigator.of(context).pop();
                      }
                    : null,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: AppButton.primary(
                label: strings.actionDone,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
        SizedBox(height: MediaQuery.viewInsetsOf(context).bottom),
        const SizedBox(height: AppSpacing.sm),
        Text(
          strings.meetFilterWhenNote,
          style: AppTypography.caption.copyWith(color: finance.textTertiary),
        ),
      ],
    );
  }

  Future<void> _pickRange(BuildContext context, WidgetRef ref) async {
    final list = ref.read(recordingListProvider.notifier);
    final filter = list.filter;
    final now = ref.read(clockProvider)();

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
      initialDateRange: filter.after != null && filter.before != null
          ? DateTimeRange(start: filter.after!, end: filter.before!)
          : null,
      helpText: context.strings.meetFilterWhen,
    );
    if (picked == null) return;

    await list.narrow(
      filter.copyWith(after: picked.start, before: picked.end),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: AppTypography.label.copyWith(color: context.finance.textPrimary),
  );
}

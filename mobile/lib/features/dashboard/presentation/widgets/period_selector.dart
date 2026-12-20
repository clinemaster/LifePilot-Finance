import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../domain/dashboard_period.dart';
import '../providers/dashboard_providers.dart';

/// Which window the figures below describe.
///
/// Three visible options rather than a dropdown: the choice changes every
/// number on the screen, so it should be visible without a tap, and a user
/// should be able to see what the alternatives are before committing.
///
/// "Custom" opens the platform range picker rather than inventing a second
/// calendar — the system one already handles locale, month boundaries and
/// accessibility.
class PeriodSelector extends ConsumerWidget {
  const PeriodSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedPeriodProvider);
    final strings = context.strings;

    return Semantics(
      label: strings.dashSummaryPeriod,
      child: Row(
        children: [
          Expanded(
            child: AppChoiceChip(
              label: strings.periodThisMonth,
              isSelected: selected.kind == PeriodKind.thisMonth,
              onTap: () => ref
                  .read(selectedPeriodProvider.notifier)
                  .select(const DashboardPeriod.thisMonth()),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: AppChoiceChip(
              label: strings.periodThisYear,
              isSelected: selected.kind == PeriodKind.thisYear,
              onTap: () => ref
                  .read(selectedPeriodProvider.notifier)
                  .select(const DashboardPeriod.thisYear()),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: AppChoiceChip(
              // Once a range is chosen the chip shows it, so the dashboard
              // never leaves "Custom" standing for dates the user cannot
              // see without reopening the picker.
              label: selected.kind == PeriodKind.custom
                  ? selected.describe(DateLabels.of(context))
                  : strings.periodCustom,
              isSelected: selected.kind == PeriodKind.custom,
              icon: AppIcons.calendar,
              onTap: () => _pickRange(context, ref, selected),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickRange(
    BuildContext context,
    WidgetRef ref,
    DashboardPeriod current,
  ) async {
    final now = ref.read(clockProvider)();

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: now,
      initialDateRange: current.kind == PeriodKind.custom
          ? DateTimeRange(start: current.start!, end: current.end!)
          : null,
      helpText: context.strings.dashPickPeriod,
    );

    if (picked == null) return;

    ref
        .read(selectedPeriodProvider.notifier)
        .select(DashboardPeriod.custom(start: picked.start, end: picked.end));
  }
}

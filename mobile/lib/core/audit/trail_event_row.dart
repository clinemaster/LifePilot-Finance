import 'package:material_ui/material_ui.dart';

import '../design_system/design_system.dart';
import '../l10n/date_labels.dart';
import '../l10n/event_labels.dart';
import '../l10n/strings.dart';
import 'trail_event.dart';

/// One row of an audit trail, wherever it is shown.
///
/// Phase 2 Stage 36. The account's history (Stage 31) and a note's (this
/// stage) draw the same thing: an icon for the kind, the sentence in the
/// reader's language, the time, and the address when the server recorded
/// one. Two screens, one row.
///
/// The wallet's document history keeps its own layout, which puts the
/// address *beside* the time rather than under the sentence — it fits a
/// narrower card that way, and changing it would be a design change in a
/// screen this stage is not otherwise touching.
class TrailEventRow extends StatelessWidget {
  const TrailEventRow({required this.event, required this.today, super.key});

  final TrailEvent event;

  /// For the relative date — *today*, *yesterday*, a date.
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final dates = DateLabels.of(context);

    // The two kinds somebody is meant to notice: a stranger turned away,
    // and their own number shown on screen.
    final tone = event.isRefusal || event.isReveal
        ? finance.warningText
        : finance.textTertiary;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            switch (event) {
              TrailEvent(isRefusal: true) => AppIcons.warning,
              TrailEvent(isShare: true) => AppIcons.link,
              TrailEvent(isReveal: true) => AppIcons.visible,
              _ => AppIcons.history,
            },
            size: AppIconSize.sm,
            color: tone,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  // The reader's language, written from the event rather
                  // than taken from the server's English label (R78).
                  EventLabels.of(strings, event.event, fallback: event.label),
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
                if (event.sourceAddress.isNotEmpty)
                  Text(
                    strings.activityFrom(event.sourceAddress),
                    style: AppTypography.caption.copyWith(color: tone),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Text(
            dates.rowLabel(event.at, today),
            textAlign: TextAlign.end,
            style: AppTypography.caption.copyWith(color: finance.textTertiary),
          ),
        ],
      ),
    );
  }
}

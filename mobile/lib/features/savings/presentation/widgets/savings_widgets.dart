import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../domain/goal_movement.dart';
import '../../domain/goal_progress.dart';
import '../../domain/goal_timing.dart';
import '../../domain/savings_goal.dart';

/// Everything set aside, across the goals still being saved toward.
class SavingsTotalCard extends StatelessWidget {
  const SavingsTotalCard({
    required this.board,
    required this.onCreate,
    super.key,
  });

  final SavingsBoard board;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.dashSetAside,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ),
              AppBadge(
                label: strings.dashGoalCount(board.activeCount),
                icon: AppIcons.goals,
                tone: BadgeTone.savings,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          // Neutral ink, not sign colouring: savings are a quantity, and
          // the default would paint them income-green as if they had just
          // been earned.
          MoneyText(
            board.totalSaved,
            size: MoneySize.hero,
            colorBySign: false,
            color: finance.textPrimary,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            strings.goalsOfTargetAcross(board.totalTarget.format()),
            style: AppTypography.bodySmall.copyWith(
              color: finance.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppProgressBar(
            value: board.barValue,
            color: finance.income,
            semanticLabel: strings.a11ySavedOf(
              board.totalSaved.semanticLabel,
              board.totalTarget.semanticLabel,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.goalsPercentToward('${board.percent}'),
                  style: AppTypography.caption.copyWith(
                    color: finance.textTertiary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton.primary(
            label: strings.goalCreate,
            icon: AppIcons.add,
            onPressed: onCreate,
          ),
        ],
      ),
    );
  }
}

/// One savings goal, as the list shows it.
class GoalCard extends StatelessWidget {
  const GoalCard({
    required this.progress,
    required this.today,
    required this.onTap,
    super.key,
  });

  final GoalProgress progress;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final goal = progress.goal;
    final timing = GoalTiming(
      DateLabels.of(context),
    ).remaining(goal.targetDate, today);
    final accent = progress.isComplete ? finance.success : finance.income;

    return AppCard(
      onTap: onTap,
      child: Semantics(
        button: true,
        label: strings.a11yGoalRow(
          goal.name,
          progress.saved.semanticLabel,
          goal.target.semanticLabel,
          progress.isComplete
              ? strings.goalComplete
              : strings.a11yPercent('${progress.cappedPercent}'),
        ),
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // Stays at `xl`. Shrinking it further was tried and
                // reverted: `CategoryIcon.size` is the **circle**, not the
                // glyph — the default is 40 and the glyph is half of it —
                // so `lg` would have drawn a 24pt circle around a 12pt
                // icon, and bought four points for an icon nobody can
                // read. The row's height is set by its two lines of text,
                // which is where the gaps below went instead.
                CategoryIcon(category: goal.iconKey, size: AppIconSize.xl),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        goal.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.titleCard.copyWith(
                          color: finance.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        strings.dashSavedOf(
                          progress.saved.format(),
                          goal.target.format(),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodySmall.copyWith(
                          color: finance.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  '${progress.cappedPercent}%',
                  style: AppTypography.label.copyWith(color: accent),
                ),
              ],
            ),
            // `sm` above the bar and `xs` below it. The bar and the line
            // under it are two halves of one statement — how far along,
            // and how much is left — so the tighter gap is the one that
            // says they belong together.
            const SizedBox(height: AppSpacing.sm),
            AppProgressBar(
              value: progress.barValue,
              color: accent,
              semanticLabel: goal.name,
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                Expanded(
                  child: Text(
                    progress.isComplete
                        ? strings.goalTargetReached
                        : strings.goalAmountToGo(
                            progress.remaining.format(),
                          ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption.copyWith(
                      color: progress.isComplete
                          ? finance.successText
                          : finance.textTertiary,
                    ),
                  ),
                ),
                // Both flexible since Stage 32: either one as a fixed
                // child overflowed this row at 2.0x text.
                if (progress.isComplete)
                  Flexible(
                    child: StatusIndicator(
                      label: strings.goalComplete,
                      tone: StatusTone.success,
                      compact: true,
                    ),
                  )
                else if (timing != null)
                  Flexible(
                    child: Text(
                      timing,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption.copyWith(
                        color: finance.textTertiary,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One contribution or withdrawal in a goal's history.
class MovementRow extends StatelessWidget {
  const MovementRow({required this.movement, required this.today, super.key});

  final GoalMovement movement;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final isIn = movement.isContribution;

    // Direction is carried by the icon, the words and the sign — not by
    // colour alone, which roughly one man in twelve cannot separate.
    final accent = isIn ? finance.income : finance.expense;

    return Semantics(
      label:
          '${movement.kind.label(strings)}, '
          '${movement.amount.semanticLabel}, '
          '${DateLabels.of(context).full(movement.date)}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Row(
          children: [
            // The semantic tones, so the mark still matches the figure
            // beside it -- money into a goal is the same green here as
            // everywhere else.
            AppIconBadge(
              icon: isIn ? AppIcons.income : AppIcons.expense,
              tone: isIn ? AppIconTone.income : AppIconTone.expense,
              size: AppIconBadgeSize.sm,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    movement.title(strings),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.label.copyWith(
                      color: finance.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    // The kind is only repeated here when the title is
                    // the user's own note. Without a note the title is
                    // already "Contribution", and "Contribution ·
                    // Contribution · Today" is what the naive version
                    // reads as.
                    movement.description.trim().isEmpty
                        ? DateLabels.of(context).rowLabel(movement.date, today)
                        : '${movement.kind.label(strings)} · '
                              '${DateLabels.of(context).rowLabel(movement.date, today)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption.copyWith(
                      color: finance.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              '${isIn ? '+' : '−'}${movement.amount.format()}',
              style: AppTypography.amountSmall.copyWith(color: accent),
            ),
          ],
        ),
      ),
    );
  }
}

/// The short list of pictures a goal can wear.
class GoalIconPicker extends StatelessWidget {
  const GoalIconPicker({
    required this.selectedKey,
    required this.onSelected,
    super.key,
  });

  final String selectedKey;
  final ValueChanged<GoalIcon> onSelected;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.strings.goalPicture,
          style: AppTypography.label.copyWith(color: finance.textPrimary),
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final icon in GoalIcon.all)
              _IconChip(
                icon: icon,
                isSelected: icon.key == selectedKey,
                onTap: () => onSelected(icon),
              ),
          ],
        ),
      ],
    );
  }
}

class _IconChip extends StatelessWidget {
  const _IconChip({
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final GoalIcon icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final foreground = isSelected
        ? context.colors.onPrimary
        : finance.textSecondary;

    return Semantics(
      button: true,
      selected: isSelected,
      label: icon.label(context.strings),
      excludeSemantics: true,
      child: Material(
        color: isSelected ? context.colors.primary : finance.surfaceMuted,
        borderRadius: const BorderRadius.all(Radius.circular(AppRadius.pill)),
        child: InkWell(
          onTap: onTap,
          borderRadius: const BorderRadius.all(Radius.circular(AppRadius.pill)),
          child: Container(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            // Center with widthFactor, not alignment: a Wrap hands each
            // child unbounded width, and a Container with an alignment
            // takes all of it — one full-width chip per row.
            child: Center(
              widthFactor: 1,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    AppIcons.forCategory(icon.key),
                    size: AppIconSize.sm,
                    color: foreground,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    icon.label(context.strings),
                    style: AppTypography.labelSmall.copyWith(color: foreground),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

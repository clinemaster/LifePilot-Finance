import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/router/routes.dart';
import '../../domain/dashboard_data.dart';

/// How the month's spending sits against the budget.
///
/// One rolled-up figure, not six category bars: the dashboard's job is to
/// say whether things are fine, and the breakdown is a tap away in Budgets.
/// A user who needs the detail knows where it is; one who does not should
/// not have to scroll past it.
class BudgetOverviewSection extends StatelessWidget {
  const BudgetOverviewSection({required this.budget, super.key});

  /// Null when no budget is set — the section renders an invitation rather
  /// than a zeroed progress bar, which would read as "you have spent
  /// nothing" instead of "you have not set one".
  final BudgetOverview? budget;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final current = budget;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: strings.dashBudgetTitle,
          icon: AppIcons.budgets,
          actionLabel: strings.dashViewAll,
          onAction: () => context.go(Routes.budgets),
          padding: EdgeInsets.zero,
        ),
        const SizedBox(height: AppSpacing.md),
        if (current == null)
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.dashNoBudgetTitle,
                  style: AppTypography.titleCard.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  strings.dashNoBudgetBody,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ],
            ),
          )
        else
          AppCard(
            onTap: () => context.go(Routes.budgets),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        strings.dashMonthlyBudget,
                        style: AppTypography.titleCard.copyWith(
                          color: finance.textPrimary,
                        ),
                      ),
                    ),
                    // **Flexible, not fixed** (Stage 32). `StatusIndicator`
                    // already ellipsizes inside the width it is given, and
                    // as an inflexible child it asked for its intrinsic
                    // width: *Close to limit* at 2.0x text overflowed this
                    // row by up to 141px on a 320pt phone. Two flexible
                    // children share what there is instead.
                    Flexible(
                      child: StatusIndicator(
                        label: current.status.label(strings),
                        tone: switch (current.status) {
                          BudgetStatus.comfortable => StatusTone.success,
                          BudgetStatus.closeToLimit => StatusTone.warning,
                          BudgetStatus.overBudget => StatusTone.error,
                        },
                        compact: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                // Stacked, not side by side. Two seven-digit shilling
                // amounts on one line overflow a phone by about 200px, and
                // at a large text scale they would overflow any phone.
                // Neutral ink, not sign colouring. `spent` is a positive
                // magnitude, so the default would paint it income-green —
                // telling the user they earned their budget rather than
                // spent it. Spending against a limit is a quantity, not a
                // direction.
                MoneyText(
                  current.spent,
                  size: MoneySize.large,
                  colorBySign: false,
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  strings.dashOfAmount(current.limit.format()),
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                // Coloured from the card's own status rather than the
                // component's default thresholds.
                //
                // AppProgressBar turns amber at 80% of its own accord,
                // while this card calls 77% "Close to limit" — the
                // budgets feature's earlier warning, folded into three
                // levels here. Left to the default, the chip and the bar
                // disagreed between 75% and 80%.
                AppProgressBar(
                  value: current.ratio,
                  color: switch (current.status) {
                    BudgetStatus.overBudget => finance.expense,
                    BudgetStatus.closeToLimit => finance.warning,
                    BudgetStatus.comfortable => context.colors.primary,
                  },
                  semanticLabel: strings.a11ySpentOf(
                    current.spent.semanticLabel,
                    current.limit.semanticLabel,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                // **Wraps**, rather than sharing one line at any cost.
                //
                // *TSh 45,000 left* beside *across 6 categories* does not
                // fit a 320-wide card at 1.3x text, and the second `Text`
                // had no flex — so the row overflowed, and R54 was the
                // dashboard showing a user yellow-and-black stripes on
                // the first screen of the app. Module C's layout sweep
                // found it three stages later, from the outside.
                //
                // Not an ellipsis: both halves are figures, and half a
                // figure is worse than a second line.
                Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      current.remaining.isNegative
                          ? strings.dashAmountOver(
                              current.remaining.format(),
                            )
                          : strings.dashAmountLeft(
                              current.remaining.format(),
                            ),
                      style: AppTypography.bodySmall.copyWith(
                        color: current.remaining.isNegative
                            ? finance.expenseText
                            : finance.textSecondary,
                      ),
                    ),
                    Text(
                      strings.dashAcrossCategories(current.categoryCount),
                      style: AppTypography.caption.copyWith(
                        color: finance.textTertiary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

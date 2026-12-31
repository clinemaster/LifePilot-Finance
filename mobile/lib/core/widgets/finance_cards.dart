import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import '../l10n/category_labels.dart';
import '../design_system/theme/context_ext.dart';
import '../design_system/tokens/app_icon_tone.dart';
import '../design_system/tokens/app_icons.dart';
import '../design_system/tokens/app_shape.dart';
import '../design_system/tokens/app_spacing.dart';
import '../design_system/tokens/app_typography.dart';
import '../money/money.dart';
import 'app_card.dart';
import 'app_display.dart';

/// The hero card at the top of the home screen.
///
/// One figure, large, with its label above and supporting detail below. The
/// balance is the single thing a user opens the app to see, so it gets the
/// hero type style and nothing competes with it.
///
/// Rendered on the brand fill rather than white: it is the one surface in the
/// app that should feel like a statement, and it anchors the colour identity
/// on an otherwise restrained screen. The fill is whichever accent is in
/// force, and every one of the six clears 4.5:1 against white ink — that is
/// the bar `accent_contrast_test.dart` holds them all to, and the reason the
/// green, orange and teal swatches sit a step darker than a picker's usually
/// would. (It read "white ink on `#2563EB` measures 5.17:1" while blue was
/// the only default; the measurement was right and the constant stopped
/// being the one on screen.)
///
/// **No longer the home screen's hero** — that is [CircularBalanceWidget]
/// since the ring landed. This is still a design-system component and in the
/// showcase; a screen wanting one figure on a brand fill should use it.
class BalanceCard extends StatelessWidget {
  const BalanceCard({
    required this.label,
    required this.balance,
    super.key,
    this.caption,
    this.trailing,
    this.onTap,
  });

  final String label;
  final Money balance;
  final String? caption;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return AppCard(
      onTap: onTap,
      background: colors.primary,
      borderColor: colors.primary,
      // `cardPadding`, like every other card. This was `xl` — the
      // most generous padding in the app — and it survived the
      // density pass only because nothing on the dashboard draws
      // this widget any more. A component still in the showcase and
      // still offered to screens is not exempt from the rules the
      // rest of the system follows.
      padding: const EdgeInsets.all(AppSpacing.cardPadding),
      semanticLabel:
          '$label: ${balance.semanticLabel}'
          '${caption == null ? '' : '. $caption'}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: AppTypography.label.copyWith(
                    // 85% white still clears 3:1 on every accent — 4.10:1 on
                    // the green, the narrowest of the six — and the label is
                    // deliberately quieter than the figure.
                    color: colors.onPrimary.withValues(alpha: 0.85),
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          // colorBySign is off: on a blue fill, green or red ink would fail
          // contrast. Direction is carried by the caption instead.
          MoneyText(
            balance,
            size: MoneySize.hero,
            colorBySign: false,
            color: colors.onPrimary,
          ),
          if (caption != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              caption!,
              style: AppTypography.bodySmall.copyWith(
                color: colors.onPrimary.withValues(alpha: 0.85),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Which semantic a summary card represents.
enum FinanceKind { income, expense, savings, neutral }

/// A compact figure card: income, expenses or savings for a period.
///
/// Designed to sit two-across in a row on a phone, so the label wraps to two
/// lines rather than being truncated — a card reading "Total expens…" is not
/// acceptable on a screen about money.
class FinanceSummaryCard extends StatelessWidget {
  const FinanceSummaryCard({
    required this.label,
    required this.amount,
    required this.kind,
    super.key,
    this.caption,
    this.onTap,
  });

  const FinanceSummaryCard.income({
    required this.label,
    required this.amount,
    super.key,
    this.caption,
    this.onTap,
  }) : kind = FinanceKind.income;

  const FinanceSummaryCard.expense({
    required this.label,
    required this.amount,
    super.key,
    this.caption,
    this.onTap,
  }) : kind = FinanceKind.expense;

  const FinanceSummaryCard.savings({
    required this.label,
    required this.amount,
    super.key,
    this.caption,
    this.onTap,
  }) : kind = FinanceKind.savings;

  final String label;
  final Money amount;
  final FinanceKind kind;
  final String? caption;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    final (AppIconTone badge, IconData icon) = switch (kind) {
      FinanceKind.income => (AppIconTone.income, AppIcons.income),
      FinanceKind.expense => (AppIconTone.expense, AppIcons.expense),
      FinanceKind.savings => (AppIconTone.saving, AppIcons.savings),
      FinanceKind.neutral => (AppIconTone.neutral, AppIcons.balance),
    };

    // The amount takes the chip's own ink, so the figure and the mark
    // beside it cannot drift apart -- they were two lookups into the same
    // palette before, which is two chances to disagree.
    final ink = badge.inkOn(Theme.of(context).brightness);

    return AppCard(
      onTap: onTap,
      // The dashboard's money-in / money-out pair. Curvier and tighter
      // than a list card because the two sit side by side under the
      // balance ring and read as one group with it.
      borderRadius: AppRadius.cardFeatureAll,
      padding: const EdgeInsets.all(AppSpacing.sm),
      semanticLabel:
          '$label: ${amount.semanticLabel}'
          '${caption == null ? '' : '. $caption'}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Was a hand-rolled 32px circle with `width: 32` spelled as
              // a literal rather than as `AppIconSize.xl` -- the drift the
              // design system exists to absorb. The tone carries the same
              // semantic colours it carried before, so the icon still
              // matches the figure beside it, and the arrow direction
              // still repeats the meaning so colour is not the only cue.
              AppIconBadge(icon: icon, tone: badge, size: AppIconBadgeSize.sm),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  label,
                  style: AppTypography.caption.copyWith(
                    color: finance.textSecondary,
                  ),
                  maxLines: 2,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          MoneyText(
            amount,
            size: MoneySize.large,
            colorBySign: false,
            color: kind == FinanceKind.neutral ? finance.textPrimary : ink,
          ),
          if (caption != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              caption!,
              style: AppTypography.caption.copyWith(
                color: finance.textTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Budget vs actual for one category.
///
/// Shows spent, limit, a progress bar and a status line. The status is words
/// plus an icon plus colour — never colour alone — and the remaining amount is
/// spelled out rather than left for the user to subtract.
///
/// [spent], [limit] and [ratio] all arrive from the caller. This card does no
/// arithmetic on money: Rule 1 of the architecture keeps every financial
/// figure on the backend, and a client-side `spent / limit` is exactly the
/// kind of drift that rule exists to prevent.
class BudgetCard extends StatelessWidget {
  const BudgetCard({
    required this.category,
    required this.spent,
    required this.limit,
    required this.ratio,
    required this.remaining,
    super.key,
    this.onTap,
  });

  final String category;
  final Money spent;
  final Money limit;

  /// Share of the limit used, supplied by the backend.
  final double ratio;

  /// What is left, or what it is over by when [ratio] exceeds 1.
  final Money remaining;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final over = ratio > 1.0;
    final close = !over && ratio >= 0.8;

    final strings = context.strings;

    final (StatusTone tone, String statusLabel) = over
        ? (StatusTone.error, strings.budgetStatusOverBudget)
        : close
        ? (StatusTone.warning, strings.budgetStatusCloseToLimit)
        : (StatusTone.success, strings.budgetStatusOnTrack);

    return AppCard(
      onTap: onTap,
      semanticLabel:
          '${strings.a11yBudgetCard(
            category,
            spent.semanticLabel,
            limit.semanticLabel,
            (ratio * 100).round(),
            statusLabel,
          )} '
          '${over ? strings.a11yAmountOver(remaining.semanticLabel) : strings.a11yAmountRemaining(remaining.semanticLabel)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CategoryIcon(category: category, size: 36),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category,
                      style: AppTypography.titleCard.copyWith(
                        color: finance.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    StatusIndicator(
                      label: statusLabel,
                      tone: tone,
                      compact: true,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              // Flexible, not a bare Column: a Row lays its non-flex children
              // out first with unbounded width, so an unflexed amount column
              // takes everything it wants and leaves Expanded in deficit —
              // which overflowed by 58px on a 390dp screen. With a flex the
              // amounts share the row and ellipsise instead.
              Flexible(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MoneyText(
                      spent,
                      size: MoneySize.medium,
                      colorBySign: false,
                      alignment: Alignment.centerRight,
                    ),
                    Text(
                      strings.dashOfAmount(limit.format()),
                      style: AppTypography.caption.copyWith(
                        color: finance.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          AppProgressBar(
            value: ratio,
            semanticLabel: strings.a11yBudgetUsed(category),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  strings.budgetPercentUsed('${(ratio * 100).round()}'),
                  style: AppTypography.caption.copyWith(
                    color: finance.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  over
                      ? strings.dashAmountOver(remaining.format())
                      : strings.dashAmountLeft(remaining.format()),
                  style: AppTypography.caption.copyWith(
                    color: over ? finance.expenseText : finance.textSecondary,
                    fontWeight: AppTypography.medium,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One transaction in a list.
///
/// A list row rather than a card: a feed of fifty bordered cards is heavy to
/// scroll and wastes horizontal space on a phone. Rows sit on a shared card
/// with dividers between them.
///
/// The layout is deliberately conventional — icon, description, meta, amount
/// right-aligned — because this is the screen a first-time user meets first
/// and it should look like every statement they have ever seen.
class TransactionTile extends StatelessWidget {
  const TransactionTile({
    required this.description,
    required this.category,
    required this.amount,
    super.key,
    this.categoryLabel,
    this.date,
    this.onTap,
    this.trailing,
  });

  final String description;

  /// The category's lowercase key — "food", not "Food".
  ///
  /// A key rather than a label because the row needs it twice: once to
  /// pick the icon, and once to write the name. Taking the key means the
  /// two cannot disagree, and the name is written in the reader's own
  /// language rather than whichever one the caller happened to hold.
  final String category;

  /// What the server called the category, for a key this build has never
  /// seen. Normally null.
  final String? categoryLabel;

  final Money amount;

  /// Pre-formatted by the caller: date formatting is a localisation concern,
  /// not a component one.
  final String? date;

  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    final name = CategoryLabels.from(
      context,
      category,
      fallback: categoryLabel,
    );
    final meta = [name, ?date].join(' · ');

    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.cardAll,
      child: Semantics(
        label:
            '$description, $name'
            '${date == null ? '' : ', $date'}, ${amount.semanticLabel}',
        button: onTap != null,
        excludeSemantics: true,
          // Vertical padding is `sm`, not `md`. The row is still well
          // clear of the 48pt target — the two lines of text alone are
          // about 42, so this lands near 58 — and eight points a row is
          // forty on a five-row card, which is the difference between
          // the dashboard's recent activity showing four entries and
          // showing five.
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
            children: [
              CategoryIcon(category: category),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      description,
                      style: AppTypography.bodyLarge.copyWith(
                        color: finance.textPrimary,
                        fontWeight: AppTypography.medium,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      meta,
                      style: AppTypography.bodySmall.copyWith(
                        color: finance.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              // Capped rather than flexed, so the amount can shrink without
              // taxing the description.
              //
              // MoneyText promises a figure scales down rather than
              // truncating, but its FittedBox only scales under bounded
              // constraints, and a plain Row child is unbounded along the
              // main axis — so the promise silently failed and a long
              // amount overflowed the row instead.
              //
              // Flexible would bound it, but Expanded above is *tight*:
              // whatever flex the amount is given is taken from the
              // description permanently, even when the amount does not
              // need it, and descriptions start truncating at half width
              // for no reason. A hard cap bounds the amount only at the
              // extreme, and leaves every ordinary row exactly as it was.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth / 2,
                ),
                child: MoneyText(
                  amount,
                  size: MoneySize.medium,
                  // Sign is shown as well as colour, so direction survives
                  // for a colour-blind reader and in a grayscale
                  // screenshot.
                  showSign: true,
                  alignment: Alignment.centerRight,
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: AppSpacing.sm),
                trailing!,
              ],
            ],
            ),
          ),
        ),
      ),
    );
  }
}

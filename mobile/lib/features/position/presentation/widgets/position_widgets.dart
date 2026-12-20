import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../domain/position.dart';

/// The pieces every position screen is built from.
///
/// Nothing here computes a figure. A `Money` arrives formatted by the
/// shared type and signed by the server, and the only decision these
/// widgets make is which ink to paint it in — which is a tone, not
/// arithmetic.

/// What somebody is worth, in one currency.
///
/// One card per currency and never a sum: there are no exchange rates in
/// this product, so two currencies are two cards side by side. That is
/// the same refusal the reports make for their own totals.
class NetWorthCard extends StatelessWidget {
  const NetWorthCard({required this.totals, super.key});

  final PositionTotals totals;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    // The *sign* decides the ink, and the server decided the sign.
    final negative = totals.netWorth.isNegative;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.positionNetWorth,
                  style: AppTypography.label.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ),
              Text(
                totals.currency,
                style: AppTypography.caption.copyWith(
                  color: finance.textTertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          // `colorBySign` off and the ink chosen here: a net worth is a
          // **total**, not money moving, so green-for-in and red-for-out
          // would be the wrong mapping. Negative net worth is still worth
          // saying in red, which is the one case where the sign matters.
          MoneyText(
            totals.netWorth,
            size: MoneySize.hero,
            colorBySign: false,
            color: negative ? finance.expenseText : finance.textPrimary,
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _Side(
                  label: strings.positionAssets,
                  amount: totals.assets,
                  tone: finance.incomeText,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: _Side(
                  label: strings.positionLiabilities,
                  amount: totals.liabilities,
                  tone: finance.expenseText,
                ),
              ),
            ],
          ),

          // **Shown rather than hidden.** `balances` is computed on the
          // server from the three sums, so a ledger that somehow went out
          // of balance says so here instead of quietly reporting a wrong
          // net worth. It is never true in normal use, which is exactly
          // why it has to be visible when it is not.
          if (!totals.balances) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Icon(
                  AppIcons.warning,
                  size: AppIconSize.sm,
                  color: finance.warningText,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    strings.positionOutOfBalance,
                    style: AppTypography.caption.copyWith(
                      color: finance.warningText,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Side extends StatelessWidget {
  const _Side({required this.label, required this.amount, required this.tone});

  final String label;
  final Money amount;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.caption.copyWith(
            color: context.finance.textSecondary,
          ),
        ),
        const SizedBox(height: AppSpacing.xxs),
        MoneyText(
          amount,
          size: MoneySize.small,
          colorBySign: false,
          color: tone,
        ),
      ],
    );
  }
}

/// One record in a list, whichever of the three it is.
///
/// One widget rather than three, because the three differ in the words
/// and the ink and not in the shape: an icon for the kind, a name, what
/// it is called underneath, and a figure on the right. Three copies would
/// be three places to keep the compact layout in step.
class PositionRow extends StatelessWidget {
  const PositionRow({
    required this.icon,
    required this.name,
    required this.kind,
    required this.amount,
    required this.onTap,
    super.key,
    this.subtitle = '',
    this.tone,
    this.needsBalance = false,
    this.warns = false,
  });

  final IconData icon;
  final String name;
  final String kind;
  final Money amount;
  final VoidCallback onTap;

  /// An institution, a lender, a date — whatever the row's second line
  /// adds beyond its kind.
  final String subtitle;

  final Color? tone;

  /// Whether this was set up and left without a balance, which the setup
  /// flow counts and the list says in words rather than showing a zero
  /// that looks like a real figure.
  final bool needsBalance;

  /// Whether this probably duplicates money already in an account.
  final bool warns;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final second = [kind, if (subtitle.isNotEmpty) subtitle].join(' · ');

    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          AppIconBadge(
            icon: icon,
            tone: warns ? AppIconTone.critical : AppIconTone.brand,
            size: AppIconBadgeSize.md,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleCard.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  second,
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

          // A record with no balance says so in words. A zero here would
          // be a figure, and a figure nobody entered is the thing risk
          // R94 settled for a scan's size: a reader must be able to tell
          // a measurement from an absence.
          Flexible(
            child: needsBalance
                ? Text(
                    strings.positionNoBalanceYet,
                    textAlign: TextAlign.end,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption.copyWith(
                      color: finance.textTertiary,
                    ),
                  )
                : MoneyText(
                    amount,
                    size: MoneySize.small,
                    colorBySign: false,
                    color: tone ?? finance.textPrimary,
                    alignment: Alignment.centerRight,
                  ),
          ),
        ],
      ),
    );
  }
}

/// One posting in the audit history.
///
/// It shows the **effective date**, not the day it was typed: an opening
/// balance recorded today for how things stood in January is a fact about
/// January, and a history ordered by the wrong one would read as nonsense.
class PositionEntryRow extends StatelessWidget {
  const PositionEntryRow({
    required this.entry,
    required this.today,
    super.key,
    this.onReverse,
  });

  final PositionEntry entry;
  final DateTime today;
  final VoidCallback? onReverse;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final dates = DateLabels.of(context);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  PositionLabels.source(strings, entry.source),
                  style: AppTypography.titleCard.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  dates.rowLabel(entry.entryDate, today),
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption.copyWith(
                    color: finance.textTertiary,
                  ),
                ),
              ),
            ],
          ),
          if (entry.memo.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              entry.memo,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
          ],

          const SizedBox(height: AppSpacing.sm),
          for (final line in entry.lines)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      line.ledgerAccountName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption.copyWith(
                        color: finance.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  // `Flexible` on both, which is Stage 32's remedy: a Row
                  // with one `Expanded` child and intrinsic ones beside
                  // it overflows the moment the intrinsic ones are wider
                  // than the row — and at 2.0x text *Out* beside
                  // *TSh 11,800,000* is exactly that. Caught by this
                  // feature's own sweep on its first run.
                  Flexible(
                    child: Text(
                      line.isDebit
                          ? strings.positionBalanceDebit
                          : strings.positionBalanceCredit,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption.copyWith(
                        color: finance.textTertiary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: MoneyText(
                      line.amount,
                      size: MoneySize.small,
                      colorBySign: false,
                      color: finance.textPrimary,
                      alignment: Alignment.centerRight,
                    ),
                  ),
                ],
              ),
            ),

          if (entry.isReversal) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              strings.positionReversesEntry,
              style: AppTypography.caption.copyWith(color: finance.textTertiary),
            ),
          ] else if (onReverse != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppButton.text(
                label: strings.positionReverse,
                icon: AppIcons.refresh,
                onPressed: onReverse,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The sentence that says an opening balance is not income.
///
/// On every form that takes one, because it is the mandatory decision in
/// §2 of the directive and the thing somebody is most likely to doubt:
/// recording fifteen years of savings should not look like fifteen years
/// of earnings, and saying so once at the top is cheaper than explaining
/// a wrong report later.
class NotIncomeNote extends StatelessWidget {
  const NotIncomeNote({super.key});

  @override
  Widget build(BuildContext context) =>
      InlineNote(text: context.strings.positionNotIncome);
}

/// One sentence, under the control it is about.
///
/// Release 2 Phase J pulled this out of [NotIncomeNote], which had been
/// the only thing shaped like it. The transaction form needs the same
/// shape for a different sentence — *borrowed money is not income* — and
/// two copies of an icon, a gap and a caption is how the two drift into
/// looking slightly different.
///
/// `Expanded` on the text and not on the icon, which is Stage 32's
/// remedy: a `Row` with one intrinsic child overflows the moment the
/// intrinsic child is wider than the row, and an icon never is.
class InlineNote extends StatelessWidget {
  const InlineNote({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(AppIcons.info, size: AppIconSize.sm, color: finance.infoText),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            text,
            style: AppTypography.caption.copyWith(color: finance.textSecondary),
          ),
        ),
      ],
    );
  }
}

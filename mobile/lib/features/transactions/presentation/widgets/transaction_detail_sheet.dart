import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/l10n/category_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../domain/transaction.dart';
import '../providers/transaction_providers.dart';

/// Everything recorded about one transaction, plus the two things you can
/// do to it.
///
/// A sheet rather than a screen: it is a glance, usually to check an
/// amount or fix a typo, and a sheet keeps the list visible behind it so
/// the user does not lose their place in a long history.
class TransactionDetailSheet extends ConsumerWidget {
  const TransactionDetailSheet({required this.transaction, super.key});

  final Transaction transaction;

  static Future<void> show(BuildContext context, Transaction transaction) =>
      AppBottomSheet.show<void>(
        context,
        title: context.strings.txnOne,
        child: TransactionDetailSheet(transaction: transaction),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final isIncome = transaction.type.isIncome;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CategoryIcon(
              category: transaction.categoryId,
              size: AppIconSize.huge,
              tint: isIncome ? finance.incomeSurface : finance.expenseSurface,
              iconColor: isIncome ? finance.incomeText : finance.expenseText,
            ),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The sign already says the direction, but the word
                  // removes any doubt on the one screen where the user is
                  // deciding whether a record is correct.
                  AppBadge(
                    label: transaction.type.label(context.strings),
                    tone: isIncome ? BadgeTone.income : BadgeTone.expense,
                    icon: isIncome ? AppIcons.income : AppIcons.expense,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  MoneyText(transaction.amount, size: MoneySize.large),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xl),

        _Row(
          label: strings.txnCategory,
          value: CategoryLabels.of(
            strings,
            transaction.categoryId,
            fallback: transaction.categoryLabel,
          ),
        ),
        const AppDivider(),
        _Row(
          label: strings.txnDescription,
          value: transaction.description.trim().isEmpty
              ? strings.txnNone
              : transaction.description,
          isMuted: transaction.description.trim().isEmpty,
        ),
        const AppDivider(),
        _Row(
          label: strings.txnDate,
          value: DateLabels.of(context).full(transaction.date),
        ),
        const AppDivider(),
        _Row(
          label: strings.currencyLabel,
          value: '${transaction.currency.code} · '
              '${transaction.currency.symbol}',
        ),
        const AppDivider(),
        _Row(
          label: strings.txnReference,
          value: transaction.id,
          isMonospaced: true,
        ),
        const SizedBox(height: AppSpacing.xl),

        // Release 2. Offered only where it would do something: a row the
        // owner typed is already a record of money that moved, and a
        // Confirm button on it would be asking a question with one answer.
        if (transaction.isUnconfirmed) ...[
          AppCard(
            child: Text(
              strings.txnUnconfirmedWhy,
              style: context.text.bodySmall?.copyWith(
                color: context.finance.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: strings.txnConfirmAction,
            icon: AppIcons.check,
            onPressed: () => _setConfirmed(context, ref, confirmed: true),
          ),
          const SizedBox(height: AppSpacing.md),
        ] else if (transaction.isRecurring) ...[
          // The other direction, and only for a row a schedule wrote: a
          // confirmation made by mistake has to be undoable, and a
          // hand-entered row was never a forecast to begin with.
          AppButton.outlined(
            label: strings.txnUnconfirmAction,
            onPressed: () => _setConfirmed(context, ref, confirmed: false),
          ),
          const SizedBox(height: AppSpacing.md),
        ],

        Row(
          children: [
            Expanded(
              child: AppButton.outlined(
                label: strings.actionEdit,
                icon: AppIcons.edit,
                onPressed: () {
                  Navigator.of(context).pop();
                  context.push(Routes.transactionEdit(transaction.id));
                },
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: AppButton.destructive(
                label: strings.actionDelete,
                icon: AppIcons.delete,
                onPressed: () => _confirmDelete(context, ref),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _setConfirmed(
    BuildContext context,
    WidgetRef ref, {
    required bool confirmed,
  }) async {
    final strings = context.strings;
    Navigator.of(context).pop();

    try {
      await ref
          .read(transactionActionsProvider)
          .confirm(transaction.id, confirmed: confirmed);
      if (!context.mounted) return;
      AppSnackbar.success(
        context,
        confirmed ? strings.txnConfirmed : strings.txnUnconfirmed,
      );
    } catch (error) {
      if (!context.mounted) return;
      AppSnackbar.error(context, apiMessageIn(context, error));
    }
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;

    final confirmed = await AppDialog.confirm(
      context,
      title: strings.txnDeleteTitle,
      message: strings.txnDeleteBodyNamed(
        '${transaction.title(strings)} · ${transaction.amount.format()}',
      ),
      confirmLabel: strings.actionDelete,
      isDestructive: true,
      icon: AppIcons.delete,
    );
    if (confirmed != true) return;

    await ref.read(transactionActionsProvider).delete(transaction.id);

    if (!context.mounted) return;
    Navigator.of(context).pop();
    AppSnackbar.success(context, strings.txnDeleted);
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.label,
    required this.value,
    this.isMuted = false,
    this.isMonospaced = false,
  });

  final String label;
  final String value;
  final bool isMuted;
  final bool isMonospaced;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style:
                  (isMonospaced
                          ? AppTypography.amountSmall
                          : AppTypography.bodyMedium)
                      .copyWith(
                        color: isMuted
                            ? finance.textTertiary
                            : finance.textPrimary,
                        fontStyle: isMuted
                            ? FontStyle.italic
                            : FontStyle.normal,
                      ),
            ),
          ),
        ],
      ),
    );
  }
}

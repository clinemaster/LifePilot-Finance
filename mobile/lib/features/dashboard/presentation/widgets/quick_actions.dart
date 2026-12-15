import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/router/routes.dart';
import '../../../transactions/domain/transaction.dart';

/// The three things a user opens this app to do.
///
/// Placed high, directly under the summary, because recording a purchase is
/// the habit the whole product depends on — and a habit does not survive
/// being four taps deep. Not a floating button: one would cover the bottom
/// bar or the last transaction row, and three actions do not fit behind one
/// anyway without a second tap to expand.
///
/// ## Two of the three open a microphone (Release 2 Phase G)
///
/// *Add expense* and *Add income* used to open the form, with speaking
/// offered as a third action beside them and again as a text button part
/// way down the form. That is a product where typing is the default and
/// voice is the alternative, and the directive asks for the reverse:
/// *"make voice input the primary and default method"*.
///
/// So the two actions that name a side of the ledger now land on the voice
/// screen with that side carried through, and the third is **Type it** —
/// the keyboard, named plainly, one tap away and never hidden. Nothing was
/// removed: the form is still a destination, the voice screen still offers
/// *Enter transaction manually* from every state including its first, and
/// the paths did not change.
///
/// The microphone is still not opened until somebody taps the button on
/// that screen. A tile that started listening would be a permission
/// prompt nobody asked for, which `docs/VOICE.md` §8 settled.
///
/// ## On a card, like everything else here
///
/// These were three bare circles floating between two carded sections —
/// the only uncontained interactive thing on a screen otherwise made
/// entirely of cards. The tap target was always right (the whole
/// column, label included, is inside the ink), but nothing said so:
/// there was no edge to aim at and no surface to press. The card is the
/// affordance the actions already deserved.
class QuickActions extends StatelessWidget {
  const QuickActions({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    return AppCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _QuickAction(
              icon: AppIcons.expense,
              label: strings.dashAddExpense,
              tone: _ActionTone.expense,
              onTap: () => context.push(
                Routes.addVoiceOfType(TransactionType.expense.name),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.cardGap),
          Expanded(
            child: _QuickAction(
              icon: AppIcons.income,
              label: strings.dashAddIncome,
              tone: _ActionTone.income,
              onTap: () => context.push(
                Routes.addVoiceOfType(TransactionType.income.name),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.cardGap),
          Expanded(
            child: _QuickAction(
              icon: AppIcons.edit,
              label: strings.dashTypeIt,
              tone: _ActionTone.neutral,
              onTap: () => context.push(Routes.transactionNew),
            ),
          ),
        ],
      ),
    );
  }
}

enum _ActionTone { income, expense, neutral }

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.tone,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final _ActionTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    // The semantic tones, not the accent ones: the amount these actions
    // record is coloured from its sign, so an income action has to be
    // the same green the figure will be.
    final badge = switch (tone) {
      _ActionTone.income => AppIconTone.income,
      _ActionTone.expense => AppIconTone.expense,
      _ActionTone.neutral => AppIconTone.neutral,
    };

    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.cardAll,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Column(
              children: [
                // `lg` is the minimum touch target, which is what this
                // circle already was -- so the target is unchanged and
                // only the shape and the gradient are new.
                AppIconBadge(
                  icon: icon,
                  tone: badge,
                  size: AppIconBadgeSize.lg,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/router/routes.dart';
import '../../../transactions/domain/transaction.dart';

/// What a brand-new account sees.
///
/// ## Why not a dashboard full of zeroes
///
/// Rendering the normal layout with TSh 0 in every card states six
/// financial facts the app has no basis for, and it looks broken rather
/// than new. Worse, a zeroed budget bar reads as "you have spent nothing of
/// your budget" when the truth is "you have no budget".
///
/// So the empty state replaces the dashboard rather than filling it in, and
/// offers the one action that turns it into a real one.
class DashboardEmpty extends StatelessWidget {
  const DashboardEmpty({super.key});

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.xxl),
        Center(
          child: Container(
            width: AppIconSize.huge * 1.6,
            height: AppIconSize.huge * 1.6,
            decoration: BoxDecoration(
              color: finance.infoSurface,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(
              AppIcons.insights,
              size: AppIconSize.huge,
              color: finance.infoText,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xxl),
        Text(
          strings.dashEmptyTitle,
          textAlign: TextAlign.center,
          style: AppTypography.titleSection.copyWith(
            color: finance.textPrimary,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          strings.dashEmptyBody,
          textAlign: TextAlign.center,
          style: AppTypography.bodyMedium.copyWith(
            color: finance.textSecondary,
          ),
        ),
        const SizedBox(height: AppSpacing.xxxl),
        // Both open the microphone since Release 2 Phase G, like the
        // quick actions above them: this is the first thing somebody
        // ever does in this app, so it is the one place the default way
        // in matters most.
        AppButton.primary(
          label: strings.dashEmptyPrimary,
          icon: AppIcons.voice,
          onPressed: () => context.push(
            Routes.addVoiceOfType(TransactionType.expense.name),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton.text(
          label: strings.dashEmptySecondary,
          isFullWidth: true,
          onPressed: () => context.push(
            Routes.addVoiceOfType(TransactionType.income.name),
          ),
        ),
      ],
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../domain/subscription.dart';
import '../providers/settings_providers.dart';
import '../widgets/settings_widgets.dart';

/// The plan, and what the other one would add.
///
/// ## No price, and no payment
///
/// There is no store, no receipt and no entitlement check anywhere in
/// the app. This screen exists so the shape of the offer — what is free,
/// what is paid, and how that reads — can be argued about before anyone
/// builds billing against it. The upgrade button switches a local flag
/// and says so.
class SubscriptionScreen extends ConsumerWidget {
  const SubscriptionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final subscription = ref.watch(subscriptionProvider);
    final controller = ref.read(subscriptionProvider.notifier);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.subPlanTitle,
        showBack: true,
        onBack: () => leaveSettings(context),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.lg,
            AppSpacing.screenH,
            AppSpacing.xxl,
          ),
          children: [
            PlanCard(subscription: subscription),
            const SizedBox(height: AppSpacing.md),

            PlaceholderNote(message: strings.subNoBillingNote),
            const SizedBox(height: AppSpacing.sectionGap),

            if (subscription.isPremium && subscription.renewsOn != null) ...[
              SettingsSection(
                title: strings.subYourSubscription,
                rows: [
                  SettingsRow(
                    title: strings.subWouldRenew,
                    value: DateLabels.of(context).full(subscription.renewsOn!),
                    icon: AppIcons.calendar,
                  ),
                  SettingsRow(
                    title: strings.subManage,
                    subtitle: strings.subManageSubtitle,
                    icon: AppIcons.settings,
                    onTap: () => _notYet(
                      context,
                      strings.subManageTitle,
                      strings.subManageBody,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sectionGap),
            ],

            FeatureComparison(
              title: strings.subWhatPremiumAdds,
              features: PlanFeature.upgrades(strings),
            ),
            const SizedBox(height: AppSpacing.md),
            FeatureComparison(
              title: strings.subOnEveryPlan,
              features: PlanFeature.shared(strings),
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            if (subscription.isPremium)
              AppButton.outlined(
                label: strings.subSwitchBackToFree,
                onPressed: () => _downgrade(context, ref),
              )
            else
              AppButton.primary(
                label: strings.subTryPremium,
                icon: AppIcons.success,
                onPressed: () => _upgrade(context, controller),
              ),
            const SizedBox(height: AppSpacing.sm),

            AppButton.text(
              label: strings.subRestore,
              isFullWidth: true,
              onPressed: () => _notYet(
                context,
                strings.subRestoreTitle,
                strings.subRestoreBody,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),

            Text(
              strings.subProposalNote,
              textAlign: TextAlign.center,
              style: AppTypography.caption.copyWith(
                color: finance.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _upgrade(
    BuildContext context,
    SubscriptionController controller,
  ) async {
    final strings = context.strings;

    final confirmed = await AppDialog.confirm(
      context,
      title: strings.subSwitchQuestion,
      message: strings.subSwitchBody,
      confirmLabel: strings.subSwitch,
      icon: AppIcons.success,
    );
    if (confirmed != true) return;

    controller.upgrade();

    if (!context.mounted) return;
    AppSnackbar.success(context, strings.subSwitchedOn);
  }

  Future<void> _downgrade(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;

    final confirmed = await AppDialog.confirm(
      context,
      title: strings.subSwitchBackQuestion,
      message: strings.subSwitchBackBody,
      confirmLabel: strings.subSwitchBack,
    );
    if (confirmed != true) return;

    ref.read(subscriptionProvider.notifier).cancel();

    if (!context.mounted) return;
    AppSnackbar.info(context, strings.subBackOnFree);
  }

  Future<void> _notYet(
    BuildContext context,
    String title,
    String explanation,
  ) => AppBottomSheet.show<void>(
    context,
    title: title,
    child: Builder(
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            explanation,
            style: AppTypography.bodyMedium.copyWith(
              color: context.finance.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton.primary(
            label: context.strings.actionClose,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    ),
  );
}

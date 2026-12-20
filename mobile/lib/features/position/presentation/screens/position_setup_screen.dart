import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/time/clock.dart';
import '../../domain/position.dart';
import '../leaving.dart';
import '../providers/position_providers.dart';
import '../widgets/position_widgets.dart';

/// Setting up where somebody stands today.
///
/// §7 of the directive, in four steps: the accounts, what is owned, what
/// is owed, and what that leaves.
///
/// ## Every step can be skipped, and that is the requirement
///
/// *"Users must be able to skip optional categories and complete setup
/// later."* So no step blocks the next one, **Skip for now** is always
/// offered, and the hub counts what is still waiting so the flow can be
/// re-entered rather than restarted. A record created and skipped is a
/// real record with no balance — which is a useful thing to have — and
/// `positionOpeningBalance` is how the figure arrives afterwards.
///
/// ## Nothing here is a wizard that holds state
///
/// Each step writes immediately, through the same forms the lists use. A
/// wizard that collected four screens of input and saved at the end would
/// lose all of it to a backgrounded app, and would need a second code path
/// for the same records — which is how the two end up disagreeing.
///
/// What the flow adds over the lists is **order and a review**: it asks
/// for the three in the order that makes the fourth meaningful.
class PositionSetupScreen extends ConsumerStatefulWidget {
  const PositionSetupScreen({super.key});

  @override
  ConsumerState<PositionSetupScreen> createState() =>
      _PositionSetupScreenState();
}

class _PositionSetupScreenState extends ConsumerState<PositionSetupScreen> {
  int _step = 0;

  static const int _steps = 4;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final found = ref.watch(financialPositionProvider);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.positionSetupTitle,
        subtitle: strings.positionSetupStep(_step + 1, _steps),
        showBack: true,
      ),
      body: SafeArea(
        child: switch (found) {
          AsyncError(:final error) => ErrorState(
            title: strings.positionLoadFailed,
            message: apiMessage(strings, error),
            onRetry: () => ref.invalidate(financialPositionProvider),
          ),
          AsyncData(:final value) => _Step(
            position: value,
            step: _step,
            onNext: () => setState(() => _step = (_step + 1).clamp(0, _steps - 1)),
            onDone: () => leave(context),
          ),
          _ => const LoadingState(),
        },
      ),
    );
  }
}

class _Step extends ConsumerWidget {
  const _Step({
    required this.position,
    required this.step,
    required this.onNext,
    required this.onDone,
  });

  final FinancialPosition position;
  final int step;
  final VoidCallback onNext;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;

    return switch (step) {
      0 => _Collect(
        title: strings.positionSetupStepAccounts,
        intro: strings.positionSetupIntro,
        addLabel: strings.positionAddAccount,
        onAdd: () => context.push(Routes.positionAccountNew),
        rows: [
          for (final row in position.accounts)
            _Line(
              name: row.name,
              kind: PositionLabels.accountType(strings, row.accountType),
              amount: row.currentBalance,
              needsBalance: row.isUnopened,
              onBalance: row.isUnopened
                  ? () => _askBalance(
                      context,
                      ref,
                      kind: RecordKinds.account,
                      id: row.id,
                      name: row.name,
                      currency: row.currentBalance.currency,
                    )
                  : null,
            ),
        ],
        onNext: onNext,
      ),
      1 => _Collect(
        title: strings.positionSetupStepAssets,
        intro: strings.positionAssetsWhy,
        addLabel: strings.positionAddAsset,
        onAdd: () => context.push(Routes.positionAssetNew),
        rows: [
          for (final row in position.assets)
            _Line(
              name: row.name,
              kind: PositionLabels.assetCategory(strings, row.category),
              amount: row.value,
              needsBalance: row.isUnopened,
              onBalance: row.isUnopened
                  ? () => _askBalance(
                      context,
                      ref,
                      kind: RecordKinds.asset,
                      id: row.id,
                      name: row.name,
                      currency: row.value.currency,
                    )
                  : null,
            ),
        ],
        onNext: onNext,
      ),
      2 => _Collect(
        title: strings.positionSetupStepLiabilities,
        intro: strings.positionLiabilitiesWhy,
        addLabel: strings.positionAddLiability,
        onAdd: () => context.push(Routes.positionLiabilityNew),
        rows: [
          for (final row in position.liabilities)
            _Line(
              name: row.name,
              kind: PositionLabels.liabilityCategory(strings, row.category),
              amount: row.outstanding,
              needsBalance: row.isUnopened,
              onBalance: row.isUnopened
                  ? () => _askBalance(
                      context,
                      ref,
                      kind: RecordKinds.liability,
                      id: row.id,
                      name: row.name,
                      currency: row.outstanding.currency,
                    )
                  : null,
            ),
        ],
        onNext: onNext,
      ),
      _ => _Review(position: position, onDone: onDone),
    };
  }

  /// Ask for a balance for a record that was set up and skipped.
  ///
  /// A sheet rather than a screen: it is one number and a date, and the
  /// person is in the middle of a list they want to stay in.
  Future<void> _askBalance(
    BuildContext context,
    WidgetRef ref, {
    required String kind,
    required String id,
    required String name,
    required Currency currency,
  }) async {
    final strings = context.strings;
    final today = ref.read(clockProvider)();
    // No controller, deliberately. `AppBottomSheet.show` completes the
    // moment the sheet is popped and the sheet keeps rebuilding through
    // its exit animation, so disposing one here used it after it was
    // disposed — an assertion in a debug build, on the first tap of
    // *Save*. `onChangedMinorUnits` is all this needs, and a field with
    // no controller has nothing to dispose.
    var minor = 0;

    final confirmed = await AppBottomSheet.show<bool>(
      context,
      title: name,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const NotIncomeNote(),
            const SizedBox(height: AppSpacing.lg),
            AmountField(
              label: strings.positionOpeningBalanceLabel,
              helper: strings.positionOpeningBalanceHelp,
              currency: currency,
              autofocus: true,
              onChangedMinorUnits: (value) => minor = value ?? 0,
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton.primary(
              label: strings.positionSave,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await ref
          .read(positionActionsProvider)
          .recordOpeningBalance(
            kind: kind,
            recordId: id,
            amountMinor: minor,
            effectiveOn: today,
          );
      if (context.mounted) {
        AppSnackbar.success(context, strings.positionSaved);
      }
    } on Object catch (error) {
      if (context.mounted) {
        AppSnackbar.error(context, apiMessageIn(context, error));
      }
    }
  }
}

/// One collecting step: what is here so far, how to add more, how to move on.
class _Collect extends StatelessWidget {
  const _Collect({
    required this.title,
    required this.intro,
    required this.addLabel,
    required this.onAdd,
    required this.rows,
    required this.onNext,
  });

  final String title;
  final String intro;
  final String addLabel;
  final VoidCallback onAdd;
  final List<Widget> rows;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.md,
              AppSpacing.screenH,
              AppSpacing.md,
            ),
            children: [
              Text(
                title,
                style: AppTypography.titleSection.copyWith(
                  color: finance.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                intro,
                style: AppTypography.bodySmall.copyWith(
                  color: finance.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              for (final row in rows) ...[
                row,
                const SizedBox(height: AppSpacing.cardGap),
              ],

              const SizedBox(height: AppSpacing.sm),
              AppButton.outlined(
                label: addLabel,
                icon: AppIcons.add,
                onPressed: onAdd,
              ),

              const SizedBox(height: AppSpacing.md),
              Text(
                strings.positionSetupSkipNote,
                style: AppTypography.caption.copyWith(
                  color: finance.textTertiary,
                ),
              ),
            ],
          ),
        ),

        // Outside the scroll view, for D418's reason: a list that grows
        // with every record somebody adds would push the only way forward
        // past the fold, and a `ListView` builds lazily — so the button
        // would be absent from the tree rather than merely off screen.
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.sm,
            AppSpacing.screenH,
            AppSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppButton.primary(
                label: rows.isEmpty
                    ? strings.positionSetupSkip
                    : strings.positionSetupNext,
                onPressed: onNext,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One record inside the setup flow, with the balance it is still missing.
class _Line extends StatelessWidget {
  const _Line({
    required this.name,
    required this.kind,
    required this.amount,
    required this.needsBalance,
    this.onBalance,
  });

  final String name;
  final String kind;
  final Money amount;
  final bool needsBalance;
  final VoidCallback? onBalance;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return AppCard(
      child: Row(
        children: [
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
                  kind,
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
          if (needsBalance)
            AppButton.text(
              label: strings.positionAddBalance,
              onPressed: onBalance,
            )
          else
            Flexible(
              child: MoneyText(
                amount,
                size: MoneySize.small,
                colorBySign: false,
                color: finance.textPrimary,
                alignment: Alignment.centerRight,
              ),
            ),
        ],
      ),
    );
  }
}

/// The last step: where that leaves them.
///
/// §7 step 6, "review their initial financial position". It shows the
/// same `NetWorthCard` the hub does, from the same read — so the figure
/// somebody confirms here is the figure they will see afterwards.
class _Review extends StatelessWidget {
  const _Review({required this.position, required this.onDone});

  final FinancialPosition position;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.md,
              AppSpacing.screenH,
              AppSpacing.md,
            ),
            children: [
              Text(
                position.isEmpty
                    ? strings.positionSetupStepReview
                    : strings.positionSetupDone,
                style: AppTypography.titleSection.copyWith(
                  color: finance.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              if (position.totals.isEmpty)
                AppCard(
                  child: Text(
                    strings.positionEmptyBody,
                    style: AppTypography.bodySmall.copyWith(
                      color: finance.textSecondary,
                    ),
                  ),
                )
              else
                for (final totals in position.totals) ...[
                  NetWorthCard(totals: totals),
                  const SizedBox(height: AppSpacing.cardGap),
                ],

              if (position.unopened > 0) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  strings.positionUnopened(position.unopened),
                  style: AppTypography.caption.copyWith(
                    color: finance.warningText,
                  ),
                ),
              ],

              const SizedBox(height: AppSpacing.md),
              Text(
                strings.positionSetupDoneBody,
                style: AppTypography.caption.copyWith(
                  color: finance.textTertiary,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.sm,
            AppSpacing.screenH,
            AppSpacing.md,
          ),
          child: AppButton.primary(
            label: strings.positionSetupFinish,
            onPressed: onDone,
          ),
        ),
      ],
    );
  }
}

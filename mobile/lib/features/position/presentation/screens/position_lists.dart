import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/time/clock.dart';
import '../../domain/position.dart';
import '../providers/position_providers.dart';
import '../widgets/position_widgets.dart';

/// The three lists: My Accounts, My Assets, My Liabilities.
///
/// One file and one shell, because the three differ in their words, their
/// rows and where *add* goes — and not at all in their shape. Three
/// separate screens would be three places to keep the empty state, the
/// error state and the refresh in step, which is how two of them end up
/// subtly different.
///
/// Each is a **destination**: reached from the position hub, keeping the
/// bottom bar, with the forms over the shell as errands.
class PositionAccountsScreen extends ConsumerWidget {
  const PositionAccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final found = ref.watch(positionAccountsProvider);

    return _ListShell(
      title: strings.positionAccountsTitle,
      addLabel: strings.positionAddAccount,
      onAdd: () => context.push(Routes.positionAccountNew),
      emptyTitle: strings.positionAccountsEmptyTitle,
      emptyBody: strings.positionAccountsEmptyBody,
      emptyIcon: AppIcons.bank,
      state: found,
      rowFor: (row) => PositionRow(
        icon: PositionLabels.iconFor(row.accountType),
        name: row.name,
        kind: PositionLabels.accountType(strings, row.accountType),
        subtitle: row.institution,
        amount: row.currentBalance,
        needsBalance: row.isUnopened,
        onTap: () => context.push(Routes.positionAccountEdit(row.id)),
      ),
    );
  }
}

class PositionAssetsScreen extends ConsumerWidget {
  const PositionAssetsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final found = ref.watch(positionAssetsProvider);
    final holdsAccounts = switch (ref.watch(financialPositionProvider)) {
      AsyncData(:final value) => value.accounts.isNotEmpty,
      _ => false,
    };

    return _ListShell(
      title: strings.positionAssetsTitle,
      addLabel: strings.positionAddAsset,
      onAdd: () => context.push(Routes.positionAssetNew),
      emptyTitle: strings.positionAssetsEmptyTitle,
      emptyBody: strings.positionAssetsEmptyBody,
      emptyIcon: AppIcons.land,
      state: found,
      rowFor: (row) => PositionRow(
        icon: PositionLabels.iconFor(row.category),
        name: row.name,
        kind: PositionLabels.assetCategory(strings, row.category),
        amount: row.value,
        needsBalance: row.isUnopened,
        // The duplicate warning, on the row it is about. The hub says it
        // in a sentence; this is which one.
        warns: holdsAccounts && row.mayDuplicateAnAccount,
        onTap: () => context.push(Routes.positionAssetEdit(row.id)),
      ),
    );
  }
}

class PositionLiabilitiesScreen extends ConsumerWidget {
  const PositionLiabilitiesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final found = ref.watch(positionLiabilitiesProvider);

    return _ListShell(
      title: strings.positionLiabilitiesTitle,
      addLabel: strings.positionAddLiability,
      onAdd: () => context.push(Routes.positionLiabilityNew),
      emptyTitle: strings.positionLiabilitiesEmptyTitle,
      emptyBody: strings.positionLiabilitiesEmptyBody,
      emptyIcon: AppIcons.loan,
      state: found,
      rowFor: (row) => PositionRow(
        icon: PositionLabels.iconFor(row.category),
        name: row.name,
        kind: PositionLabels.liabilityCategory(strings, row.category),
        subtitle: row.hasRate ? '${row.ratePercent}%' : row.lender,
        amount: row.outstanding,
        // Red, because what is owed is not what is held. Every other
        // figure on these screens is neutral or green.
        tone: finance.expenseText,
        needsBalance: row.isUnopened,
        onTap: () => context.push(Routes.positionLiabilityEdit(row.id)),
      ),
    );
  }
}

/// What the three have in common.
class _ListShell<T> extends ConsumerWidget {
  const _ListShell({
    required this.title,
    required this.addLabel,
    required this.onAdd,
    required this.emptyTitle,
    required this.emptyBody,
    required this.emptyIcon,
    required this.state,
    required this.rowFor,
  });

  final String title;
  final String addLabel;
  final VoidCallback onAdd;
  final String emptyTitle;
  final String emptyBody;
  final IconData emptyIcon;
  final AsyncValue<List<T>> state;
  final Widget Function(T row) rowFor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;

    return Scaffold(
      appBar: AppTopBar(
        title: title,
        showBack: true,
        actions: [
          AppIconButton(
            icon: AppIcons.add,
            tooltip: addLabel,
            onPressed: onAdd,
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: SafeArea(
        child: switch (state) {
          AsyncError(:final error) => ErrorState(
            title: strings.positionLoadFailed,
            message: apiMessage(strings, error),
            onRetry: () => ref.invalidate(financialPositionProvider),
          ),
          AsyncData(:final value) when value.isEmpty => LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.screenH),
                    child: EmptyState(
                      icon: emptyIcon,
                      title: emptyTitle,
                      message: emptyBody,
                      actionLabel: addLabel,
                      onAction: onAdd,
                    ),
                  ),
                ),
              ),
            ),
          ),
          AsyncData(:final value) => RefreshIndicator(
            onRefresh: () async => ref.invalidate(financialPositionProvider),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenH,
                AppSpacing.md,
                AppSpacing.screenH,
                AppSpacing.xxxl,
              ),
              children: [
                for (final row in value) ...[
                  rowFor(row),
                  const SizedBox(height: AppSpacing.cardGap),
                ],
              ],
            ),
          ),
          _ => const LoadingState(),
        },
      ),
    );
  }
}

/// Every change to the position, and when it took effect.
///
/// §8's audit history. It is the screen that makes §7's "auditable
/// process" true rather than claimed: a correction shows up here beside
/// what it corrected, and a reversal names the entry it undoes.
class PositionHistoryScreen extends ConsumerWidget {
  const PositionHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final found = ref.watch(positionHistoryProvider);
    final today = ref.watch(clockProvider)();

    return Scaffold(
      appBar: AppTopBar(title: strings.positionHistoryTitle, showBack: true),
      body: SafeArea(
        child: switch (found) {
          AsyncError(:final error) => ErrorState(
            title: strings.positionLoadFailed,
            message: apiMessage(strings, error),
            onRetry: () => ref.invalidate(financialPositionProvider),
          ),
          AsyncData(:final value) when value.isEmpty => Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.screenH),
              child: EmptyState(
                icon: AppIcons.history,
                title: strings.positionHistoryTitle,
                message: strings.positionHistoryEmpty,
              ),
            ),
          ),
          AsyncData(:final value) => ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.md,
              AppSpacing.screenH,
              AppSpacing.xxxl,
            ),
            children: [
              for (final entry in value) ...[
                PositionEntryRow(
                  entry: entry,
                  today: today,
                  onReverse: entry.canBeReversed
                      ? () => _reverse(context, ref, entry)
                      : null,
                ),
                const SizedBox(height: AppSpacing.cardGap),
              ],
            ],
          ),
          _ => const LoadingState(),
        },
      ),
    );
  }

  /// Undo an entry by posting its opposite. Confirmed first, because the
  /// result is a second entry rather than a tidy-up and somebody should
  /// know that before it happens.
  Future<void> _reverse(
    BuildContext context,
    WidgetRef ref,
    PositionEntry entry,
  ) async {
    final strings = context.strings;
    final confirmed = await AppDialog.confirm(
      context,
      title: strings.positionReverse,
      message: strings.positionReverseConfirm,
      confirmLabel: strings.positionReverse,
      cancelLabel: strings.actionCancel,
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await ref.read(positionActionsProvider).reverseEntry(entry.id);
      if (context.mounted) {
        AppSnackbar.success(context, strings.positionReversed);
      }
    } on Object catch (error) {
      if (context.mounted) {
        AppSnackbar.error(context, apiMessageIn(context, error));
      }
    }
  }
}

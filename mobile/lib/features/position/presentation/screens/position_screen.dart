import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../domain/position.dart';
import '../providers/position_providers.dart';
import '../widgets/as_of_widgets.dart';
import '../widgets/position_widgets.dart';

/// Where somebody stands: what they own, what they owe, what that leaves.
///
/// Release 2 Phase I. The hub for the three lists and the setup flow, and
/// the screen §7 step 6 calls "review their initial financial position".
///
/// ## Every figure here is the server's
///
/// Net worth is `positions.net_worth`, the totals are sums of journal
/// lines, and `balances` is `positions.equation_holds`. This screen reads
/// them and chooses an ink; it computes nothing, which is Rule 1 in the
/// module where breaking it would be least visible.
///
/// ## One card per currency
///
/// There are no exchange rates in this product, so a position in shillings
/// and dollars is two positions shown side by side. A single "total net
/// worth" would need a rate, and a guessed rate in a net worth is the
/// worst place in the product to put one.
class PositionScreen extends ConsumerWidget {
  const PositionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final found = ref.watch(financialPositionProvider);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.positionTitle,
        showBack: true,
        actions: [
          AppIconButton(
            icon: AppIcons.check,
            tooltip: strings.positionReconcile,
            onPressed: () => context.push(Routes.positionReconcile),
          ),
          AppIconButton(
            icon: AppIcons.history,
            tooltip: strings.positionHistoryTitle,
            onPressed: () => context.push(Routes.positionHistory),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: SafeArea(
        child: switch (found) {
          AsyncError(:final error) => ErrorState(
            title: strings.positionLoadFailed,
            message: apiMessage(strings, error),
            onRetry: () => ref.invalidate(financialPositionProvider),
          ),
          AsyncData(value: final position) when position.isEmpty =>
            _Empty(onStart: () => context.push(Routes.positionSetup)),
          AsyncData(value: final position) => _Loaded(position: position),
          _ => const LoadingState(),
        },
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.screenH),
              child: EmptyState(
                icon: AppIcons.netWorth,
                title: context.strings.positionEmptyTitle,
                message: context.strings.positionEmptyBody,
                actionLabel: context.strings.positionStartSetup,
                onAction: onStart,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Loaded extends ConsumerWidget {
  const _Loaded({required this.position});

  final FinancialPosition position;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(financialPositionProvider),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenH,
          AppSpacing.md,
          AppSpacing.screenH,
          AppSpacing.xxxl,
        ),
        children: [
          Text(
            strings.positionSubtitle,
            style: AppTypography.bodySmall.copyWith(
              color: finance.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Release 2 Phase J §5. Above the figures, because it changes
          // what every one of them means: a reader who scrolled past this
          // would be looking at March's net worth believing it was
          // today's.
          AsOfBar(openedAfter: position.openedAfter.length),
          const SizedBox(height: AppSpacing.cardGap),

          for (final totals in position.totals) ...[
            NetWorthCard(totals: totals),
            const SizedBox(height: AppSpacing.cardGap),
          ],

          // §8. The same figures in one currency, under the originals and
          // never in place of them — and absent entirely unless somebody
          // asked, which is what `reportingCurrency` being null means.
          if (position.reportingCurrency != null) ...[
            ConvertedCard(position: position),
            const SizedBox(height: AppSpacing.cardGap),
          ],

          // Offered only where it would do something: one currency needs
          // no conversion, and a control that changed nothing would teach
          // somebody to ignore it.
          if (position.totals.length > 1 ||
              position.reportingCurrency != null) ...[
            const ReportingCurrencyBar(),
            const SizedBox(height: AppSpacing.cardGap),
          ],

          // What is still to do, when anything is. A record set up and
          // skipped has no balance, and §7 asks that somebody be able to
          // come back and finish — so the hub says how many are waiting
          // rather than leaving them to be found.
          if (position.unopened > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            AppCard(
              onTap: () => context.push(Routes.positionSetup),
              child: Row(
                children: [
                  Icon(
                    AppIcons.pending,
                    size: AppIconSize.md,
                    color: finance.warningText,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.positionFinishSetup,
                          style: AppTypography.titleCard.copyWith(
                            color: finance.textPrimary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          strings.positionUnopened(position.unopened),
                          style: AppTypography.bodySmall.copyWith(
                            color: finance.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    AppIcons.chevronRight,
                    size: AppIconSize.sm,
                    color: finance.textTertiary,
                  ),
                ],
              ),
            ),
          ],

          // The duplicate warning §5 asks for. Reported, never refused:
          // somebody may hold cash in a tin that is in no account they
          // have recorded, so the engine counts it and says so here.
          if (position.possibleDuplicates.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.cardGap),
            AppCard(
              borderColor: finance.warningText,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    AppIcons.warning,
                    size: AppIconSize.sm,
                    color: finance.warningText,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      strings.positionDuplicateWarning,
                      style: AppTypography.caption.copyWith(
                        color: finance.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: AppSpacing.sectionGap),
          HubRow(
            icon: AppIcons.bank,
            tone: AppIconTone.forModule('transactions'),
            title: strings.positionAccountsTitle,
            why: strings.positionAccountsWhy,
            summary: '${position.accounts.length}',
            onTap: () => context.push(Routes.positionAccounts),
          ),
          const SizedBox(height: AppSpacing.cardGap),
          HubRow(
            icon: AppIcons.land,
            tone: AppIconTone.forModule('goals'),
            title: strings.positionAssetsTitle,
            why: strings.positionAssetsWhy,
            summary: '${position.assets.length}',
            onTap: () => context.push(Routes.positionAssets),
          ),
          const SizedBox(height: AppSpacing.cardGap),
          HubRow(
            icon: AppIcons.loan,
            tone: AppIconTone.critical,
            title: strings.positionLiabilitiesTitle,
            why: strings.positionLiabilitiesWhy,
            summary: '${position.liabilities.length}',
            onTap: () => context.push(Routes.positionLiabilities),
          ),
          const SizedBox(height: AppSpacing.cardGap),
          // Release 2 Phase L, §10.
          HubRow(
            icon: AppIcons.currency,
            tone: AppIconTone.calm,
            title: strings.exchangeTitle,
            why: strings.exchangeWhy,
            onTap: () => context.push(Routes.positionExchange),
          ),
          const SizedBox(height: AppSpacing.cardGap),
          // **Phase J shipped this screen with no way into it.** Every
          // other destination in this feature is reached from a row or an
          // app-bar button; `Routes.positionRates` was referenced by the
          // router and by tests and by nothing a person could tap, so the
          // exchange rates a conversion depends on could be neither seen
          // nor recorded. Found while adding the row above.
          HubRow(
            icon: AppIcons.insights,
            tone: AppIconTone.neutral,
            title: strings.positionRatesTitle,
            why: strings.positionRatesIntro,
            onTap: () => context.push(Routes.positionRates),
          ),
          const SizedBox(height: AppSpacing.cardGap),
          HubRow(
            icon: AppIcons.history,
            tone: AppIconTone.neutral,
            title: strings.positionHistoryTitle,
            why: strings.positionHistoryWhy,
            onTap: () => context.push(Routes.positionHistory),
          ),
        ],
      ),
    );
  }
}

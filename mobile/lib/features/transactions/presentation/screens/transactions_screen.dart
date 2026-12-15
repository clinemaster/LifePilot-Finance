import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/time/clock.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/api/failure_message.dart';
import '../../domain/transaction.dart';
import '../../domain/transaction_filter.dart';
import '../../domain/transaction_view.dart';
import '../providers/transaction_providers.dart';
import '../widgets/transaction_detail_sheet.dart';
import '../widgets/transaction_filter_sheet.dart';
import '../widgets/transactions_summary_strip.dart';

/// The transaction history.
///
/// Search and the two type chips live on the screen because they are used
/// constantly; everything else is a tap away in the filter sheet. The
/// summary describes whatever is currently listed, so narrowing the list
/// answers "what did Food cost me" without a separate report.
class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(transactionFilterProvider);
    final filterController = ref.read(transactionFilterProvider.notifier);
    final listing = ref.watch(transactionListProvider);
    final finance = context.finance;
    final strings = context.strings;

    return Scaffold(
      appBar: AppTopBar(
        title: strings.txnTitle,
        // A section of the Finance hub since Stage 12, not a tab root, so
        // there is somewhere to go back to. `AppTopBar` draws the arrow
        // only when something can actually be popped, which is what makes
        // this safe on a deep link straight to this path.
        showBack: true,
        actions: [
          AppIconButton(
            icon: AppIcons.filter,
            tooltip: filter.activeCount == 0
                ? strings.txnFilter
                : strings.txnFilterActive(filter.activeCount),
            // Tinted when something is applied: a filtered list that looks
            // identical to an unfiltered one is how people conclude their
            // transactions have disappeared.
            color: filter.hasFilters ? context.colors.primary : null,
            background: filter.hasFilters ? finance.infoSurface : null,
            onPressed: () => TransactionFilterSheet.show(context),
          ),
          AppIconButton(
            icon: AppIcons.insights,
            tooltip: strings.navReports,
            onPressed: () => context.push(Routes.reports),
          ),
          // Speaking first (Release 2 Phase G). The voice screen's own
          // first stage offers the keyboard, so nothing is further away
          // than it was -- the order of the two is what changed.
          AppIconButton(
            icon: AppIcons.voice,
            tooltip: strings.txnAdd,
            onPressed: () => context.push(Routes.addVoice),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenH,
                AppSpacing.md,
                AppSpacing.screenH,
                AppSpacing.sm,
              ),
              child: Column(
                children: [
                  SearchField(
                    hint: strings.txnSearchHint,
                    controller: _searchController,
                    onChanged: filterController.setQuery,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _TypeChips(
                    selected: filter.type,
                    onSelected: filterController.toggleType,
                  ),
                  if (filter.hasFilters) ...[
                    const SizedBox(height: AppSpacing.md),
                    _ActiveFilterBar(
                      count: filter.activeCount,
                      onClear: filterController.clearFilters,
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: switch (listing) {
                AsyncData(:final value) => _Listing(
                  view: value,
                  filter: filter,
                  onClearSearch: () {
                    _searchController.clear();
                    filterController.clearQuery();
                  },
                  onClearFilters: filterController.clearFilters,
                ),
                // apiMessage, not the exception: every failure has a
                // sentence written for the person holding the phone, in
                // their language, and an interpolated Dart exception is
                // not one. The title says what failed; the message says
                // why.
                AsyncError(:final error) => ErrorState(
                  title: strings.txnLoadFailedTitle,
                  message: apiMessage(strings, error),
                  onRetry: () => ref.invalidate(transactionListProvider),
                ),
                // Scrollable, because the placeholder stands in for a list
                // and has to behave like one. SkeletonList is a fixed
                // column of rows: dropped straight into this Expanded it
                // overflows a short phone by a few pixels while loading.
                _ => const SingleChildScrollView(child: SkeletonList()),
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _TypeChips extends StatelessWidget {
  const _TypeChips({required this.selected, required this.onSelected});

  final TransactionType? selected;
  final ValueChanged<TransactionType> onSelected;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final type in TransactionType.values) ...[
          if (type != TransactionType.values.first)
            const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: _Chip(
              label: type.isIncome
                  ? context.strings.txnIncomes
                  : context.strings.txnExpenses,
              icon: type.isIncome ? AppIcons.income : AppIcons.expense,
              isSelected: selected == type,
              onTap: () => onSelected(type),
            ),
          ),
        ],
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final foreground = isSelected
        ? context.colors.onPrimary
        : finance.textSecondary;

    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: isSelected ? context.colors.primary : finance.surfaceMuted,
        borderRadius: const BorderRadius.all(Radius.circular(AppRadius.pill)),
        child: InkWell(
          onTap: onTap,
          borderRadius: const BorderRadius.all(Radius.circular(AppRadius.pill)),
          child: Container(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: AppIconSize.sm, color: foreground),
                const SizedBox(width: AppSpacing.xs),
                // Flexible since Stage 32: two chips share the width, so
                // half a 320pt phone at 2.0x text is narrower than the
                // word *Matumizi*. The icon carries the meaning when the
                // label has to give way.
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.labelSmall.copyWith(
                      color: foreground,
                    ),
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

/// A standing reminder that the list is narrowed, with one tap to undo it.
class _ActiveFilterBar extends StatelessWidget {
  const _ActiveFilterBar({required this.count, required this.onClear});

  final int count;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Container(
      padding: const EdgeInsets.only(left: AppSpacing.md),
      decoration: BoxDecoration(
        color: finance.infoSurface,
        borderRadius: AppRadius.cardAll,
      ),
      child: Row(
        children: [
          Icon(AppIcons.filter, size: AppIconSize.sm, color: finance.infoText),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              context.strings.txnFiltersApplied(count),
              style: AppTypography.caption.copyWith(color: finance.infoText),
            ),
          ),
          AppButton.text(
            label: context.strings.actionClear,
            size: AppButtonSize.small,
            onPressed: onClear,
          ),
        ],
      ),
    );
  }
}

class _Listing extends ConsumerWidget {
  const _Listing({
    required this.view,
    required this.filter,
    required this.onClearSearch,
    required this.onClearFilters,
  });

  final TransactionListView view;
  final TransactionFilter filter;
  final VoidCallback onClearSearch;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (view.isAccountEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenH),
          child: EmptyState(
            icon: AppIcons.transactions,
            title: context.strings.txnEmptyTitle,
            message: context.strings.txnEmptyBody,
            actionLabel: context.strings.txnEmptyAction,
            onAction: () => context.push(Routes.addVoice),
          ),
        ),
      );
    }

    if (!view.hasResults) {
      // A different fact from an empty account, and it needs a different
      // way out: the records exist, the question was just too narrow.
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenH),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              EmptyState(
                icon: AppIcons.search,
                title: context.strings.txnNoMatchTitle,
                message: context.strings.txnNoMatchBody,
              ),
              const SizedBox(height: AppSpacing.lg),
              // Stacked, not side by side. When both a search and filters
              // are narrowing the list — the case that most often produces
              // no results — two full labels do not fit a phone row.
              if (filter.hasQuery)
                AppButton.outlined(
                  label: context.strings.txnClearSearch,
                  onPressed: onClearSearch,
                ),
              if (filter.hasQuery && filter.hasFilters)
                const SizedBox(height: AppSpacing.sm),
              if (filter.hasFilters)
                AppButton.outlined(
                  label: context.strings.txnClearFilters,
                  onPressed: onClearFilters,
                ),
            ],
          ),
        ),
      );
    }

    final today = ref.watch(clockProvider)();
    final groups = view.groups;
    final paging = ref.watch(transactionLoadMoreProvider);

    // One extra row at the bottom when there is more to fetch, or when the
    // last attempt to fetch it failed and the user needs a way to retry.
    final hasFooter = view.hasMore || paging.error != null;

    // Lazy, not a ListView with every child built up front. The history
    // runs to three years and a few hundred rows; laying all of them out
    // on every build is work nobody sees.
    //
    // Item 0 is the summary; after that each group costs two items, a
    // heading and the card holding that day's rows.
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.sm,
        AppSpacing.screenH,
        AppSpacing.xxxl,
      ),
      itemCount: 1 + groups.length * 2 + (hasFooter ? 1 : 0),
      itemBuilder: (context, index) {
        if (hasFooter && index == groups.length * 2 + 1) {
          return _ListFooter(
            isLoading: paging.isLoading,
            error: paging.error,
            onLoad: () =>
                ref.read(transactionListProvider.notifier).loadMore(),
          );
        }

        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            child: Column(
              children: [
                TransactionsSummaryStrip(
                  totals: view.totals,
                  isFiltered: !filter.isEmpty,
                ),
                if (view.otherCurrencies.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _Caption(
                    context.strings.txnMixedCurrencies(
                      view.totals.net.currency.code,
                      view.otherCurrencies.join(', '),
                    ),
                  ),
                ],
                if (!ref.watch(usingLiveTransactionsProvider)) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _Caption(context.strings.txnDemoNotice),
                ],
              ],
            ),
          );
        }

        final group = groups[(index - 1) ~/ 2];
        final isHeader = index.isOdd;

        if (isHeader) return _GroupHeader(label: group.label);

        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          child: AppCard(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.cardPadding,
              vertical: AppSpacing.xs,
            ),
            child: Column(
              children: [
                for (final transaction in group.transactions) ...[
                  TransactionTile(
                    description: transaction.title(context.strings),
                    // The label, not the id: the tile shows this string to
                    // the reader as well as using it for the icon, and
                    // `AppIcons.forCategory` lowercases before looking up,
                    // so "Food" resolves to the same icon as "food".
                    category: transaction.categoryId,
                    categoryLabel: transaction.categoryLabel,
                    amount: transaction.amount,
                    date: DateLabels.of(context).rowLabel(transaction.date, today),
                    // Only on a row nobody has confirmed. A badge on every
                    // recurring row would be noise on a list that is
                    // mostly recurring — once it is confirmed, how it got
                    // there is history rather than a warning.
                    trailing: transaction.isUnconfirmed
                        ? AppBadge(
                            label: context.strings.txnUnconfirmedBadge,
                            icon: AppIcons.awaitingConfirmation,
                            tone: BadgeTone.warning,
                          )
                        : null,
                    onTap: () =>
                        TransactionDetailSheet.show(context, transaction),
                  ),
                  if (transaction != group.transactions.last)
                    const AppDivider(),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A quiet line under the summary, for a fact the figures cannot carry.
///
/// Two of them exist, and both say something the user would otherwise
/// have to guess: that a total covers one currency out of several, and
/// that a build with no server behind it is showing invented records. The
/// second disappears the moment the app is pointed at a real one.
class _Caption extends StatelessWidget {
  const _Caption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(AppIcons.info, size: AppIconSize.sm, color: finance.textTertiary),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            text,
            style: AppTypography.caption.copyWith(color: finance.textTertiary),
          ),
        ),
      ],
    );
  }
}

/// The bottom of the list: more on the way, or a way to ask again.
///
/// ## Why it fetches itself
///
/// Reaching the end of a list is the gesture that means "show me more" —
/// a button to press as well would be a second way to say the same thing,
/// and the one people would not find. So building this widget is what
/// triggers the fetch, because it is only built when the user has
/// scrolled far enough to see it.
///
/// It becomes a button only when something went wrong. An automatic retry
/// of a failed request produces a loop that drains a battery and a data
/// bundle on a connection that is already not working.
class _ListFooter extends StatefulWidget {
  const _ListFooter({
    required this.isLoading,
    required this.error,
    required this.onLoad,
  });

  final bool isLoading;
  final String? error;
  final VoidCallback onLoad;

  @override
  State<_ListFooter> createState() => _ListFooterState();
}

class _ListFooterState extends State<_ListFooter> {
  @override
  void initState() {
    super.initState();
    if (widget.error == null && !widget.isLoading) {
      // After the frame: this runs during a build, and a provider cannot
      // be written to while one is in progress.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onLoad();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    if (widget.error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
        child: Column(
          children: [
            Text(
              widget.error!,
              textAlign: TextAlign.center,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton.outlined(
              label: context.strings.actionRetry,
              size: AppButtonSize.small,
              onPressed: widget.onLoad,
            ),
          ],
        ),
      );
    }

    return const Padding(
      padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
      child: Center(
        child: SizedBox.square(
          dimension: AppIconSize.lg,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpacing.xs,
        bottom: AppSpacing.sm,
      ),
      child: Text(
        label,
        style: AppTypography.label.copyWith(
          color: context.finance.textSecondary,
        ),
      ),
    );
  }
}

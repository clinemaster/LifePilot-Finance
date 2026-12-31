import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/design_system/design_system.dart';
import '../../domain/dashboard_data.dart';
import '../../domain/dashboard_period.dart';

/// The three figures the dashboard exists to deliver.
///
/// ## Net movement is not a balance, and the wording has to carry that
///
/// This app has no account connection. It knows what the user recorded, so
/// it can state what moved; it cannot state what is in anyone's bank. A
/// hero figure labelled "Balance" would be a claim the product cannot
/// support, and the user would discover the gap the first time they checked
/// their bank app.
///
/// Hence "Net this month" plus an explicit caption. The caption is not
/// decoration — it is the part that keeps the headline honest, and it
/// should survive any future tidy-up of this card. It did survive one:
/// the hero is a [CircularBalanceWidget] rather than a `BalanceCard` since
/// the home screen took the ring, and that widget carries the same rule in
/// its own doc comment because the design it came from does the opposite
/// — an account number and a balance, inside the ring.
///
/// ## The two cards below are what the ring's arcs mean
///
/// The ring is a *proportion*: how much of the period's movement was in
/// and how much was out. The cards are the same two semantics as
/// figures, in the same two colours, immediately underneath — so they
/// are the dial's key as well as its detail. The dial carried a legend
/// of its own for about an hour; it repeated these two labels verbatim,
/// and `dashboard_screen_test.dart` failed on finding "Money in" twice.
/// Keep them adjacent: separating them would leave the arcs unexplained.
///
/// **The same collision came back when the cards were renamed.** These
/// now read *Income* and *Expenses*, and the trend chart's legend below
/// says *Income* too — a different key (`dashSeriesIncome`) that happens
/// to say the same word. Three tests caught it by failing on
/// `findsOneWidget`, which is them working, and they are scoped with
/// `find.descendant` rather than relaxed to `findsWidgets`: a bare
/// `find.text('Income')` matches both and proves neither.
class SummarySection extends ConsumerWidget {
  const SummarySection({required this.data, required this.period, super.key});

  final DashboardData data;
  final DashboardPeriod period;

  String _netLabel(AppStrings strings) => switch (period.kind) {
    PeriodKind.thisMonth => strings.dashNetThisMonth,
    PeriodKind.thisYear => strings.dashNetThisYear,
    PeriodKind.custom => strings.dashNetThisPeriod,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final hidden = ref.watch(amountsHiddenProvider);
    final window = period.describe(DateLabels.of(context));

    return Column(
      children: [
        CircularBalanceWidget(
          label: _netLabel(strings),
          net: data.net,
          income: data.income,
          caption: strings.dashNetCaption,
          hidden: hidden,
          onToggleHidden: () =>
              ref.read(amountsHiddenProvider.notifier).toggle(),
          revealTooltip: strings.dashRevealAmounts,
          hideTooltip: strings.dashHideAmounts,
        ),
        const SizedBox(height: AppSpacing.cardGap),
        // IntrinsicHeight so the two cards match whichever is taller.
        // `stretch` alone cannot do it here: the Row sits in a scroll view,
        // where its height is unbounded, and stretching to infinity is not
        // a layout. The cost is one extra measuring pass over two cards.
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: FinanceSummaryCard.income(
                  label: strings.dashMoneyIn,
                  amount: data.income,
                  caption: window,
                ),
              ),
              const SizedBox(width: AppSpacing.cardGap),
              Expanded(
                child: FinanceSummaryCard.expense(
                  label: strings.dashMoneyOut,
                  amount: data.expenses,
                  caption: window,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

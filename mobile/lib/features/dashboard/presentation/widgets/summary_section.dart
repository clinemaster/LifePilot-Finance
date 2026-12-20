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
/// ## Split in two, with the quick actions between them
///
/// [SummaryHero] is the ring; [SummaryFigures] is the pair of cards.
/// The dashboard puts *Add expense / Add income / Type it* between
/// them, which is its own stated reading order — where do I stand,
/// what can I do about it, what happened — and which keeps the actions
/// on the first screenful. With the ring as hero they had been pushed
/// to the fold: measured at y=773 of an 800pt viewport, and off-screen
/// entirely at 320x640.
///
/// **This replaces a rule that had stopped being true.** The comment
/// here used to say "keep them adjacent: separating them would leave
/// the arcs unexplained", and that was right when the ring drew *two*
/// arcs, income and spending, with the two cards as its legend. The
/// ring has drawn a single arc since — `|net| / max(income, |net|)` —
/// so there is no colour left to decode, and the cards are detail
/// rather than key. A rule written for a design that has since changed
/// reads exactly like a rule that still applies.
class SummaryHero extends ConsumerWidget {
  const SummaryHero({required this.data, required this.period, super.key});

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
      ],
    );
  }
}

/// Money in and money out, side by side.
///
/// Separated from [SummaryHero] so the quick actions can sit between
/// them; see that widget's doc for why that is not the separation the
/// old "keep them adjacent" note was warning about.
class SummaryFigures extends StatelessWidget {
  const SummaryFigures({required this.data, required this.period, super.key});

  final DashboardData data;
  final DashboardPeriod period;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final window = period.describe(DateLabels.of(context));

    return Column(
      children: [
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

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../domain/dashboard_data.dart';
import '../../domain/dashboard_period.dart';
import '../providers/dashboard_providers.dart';
import '../widgets/budget_overview_section.dart';
import '../widgets/dashboard_empty.dart';
import '../widgets/dashboard_header.dart';
import '../widgets/period_selector.dart';
import '../widgets/quick_actions.dart';
import '../widgets/recent_transactions_section.dart';
import '../widgets/savings_overview_section.dart';
import '../widgets/summary_section.dart';
import '../widgets/trend_chart_section.dart';

/// The dashboard.
///
/// ## Reading order
///
/// The sections descend by how often the answer is needed: where do I
/// stand, what can I do about it, what happened, and then the two
/// commitments (budget, goals) that give the figures meaning. A user who
/// reads only the first screenful has the answer they opened the app for.
///
/// The header and period selector stay above the async boundary. They
/// depend on the profile and the user's own choice, not on the figures, so
/// reloading a period should not blank out the greeting or the control that
/// triggered the reload.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(selectedPeriodProvider);
    final dashboard = ref.watch(dashboardProvider);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async => ref.refresh(dashboardProvider.future),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.lg,
              AppSpacing.screenH,
              AppSpacing.xxxl,
            ),
            children: [
              const DashboardHeader(),
              const SizedBox(height: AppSpacing.xl),
              const PeriodSelector(),
              const SizedBox(height: AppSpacing.sectionGap),

              switch (dashboard) {
                AsyncData(:final value) when value.isEmpty =>
                  const DashboardEmpty(),
                AsyncData(:final value) => _Loaded(data: value, period: period),
                AsyncError(:final error) => ErrorState(
                  title: context.strings.dashLoadFailedTitle,
                  message: apiMessage(context.strings, error),
                  onRetry: () => ref.invalidate(dashboardProvider),
                ),
                _ => const _LoadingSkeleton(),
              },
            ],
          ),
        ),
      ),
    );
  }
}

class _Loaded extends ConsumerWidget {
  const _Loaded({required this.data, required this.period});

  final DashboardData data;
  final DashboardPeriod period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Hero, then what to do about it, then the detail.
        //
        // The quick actions sit **between** the ring and the two
        // figures rather than after both. That is this screen's own
        // reading order — where do I stand, what can I do about it,
        // what happened — and it is what keeps the actions on the
        // first screenful: with the ring as hero and the actions below
        // the figures they measured y=773 of an 800pt viewport, and
        // were off-screen entirely at 320x640. `quick_actions.dart`
        // asks to be placed high because "a habit does not survive
        // being four taps deep", and that had quietly stopped being
        // honoured.
        SummaryHero(data: data, period: period),
        const SizedBox(height: AppSpacing.cardGap),
        const QuickActions(),
        const SizedBox(height: AppSpacing.cardGap),
        SummaryFigures(data: data, period: period),
        const SizedBox(height: AppSpacing.sectionGap),
        TrendChartSection(data: data, period: period),
        const SizedBox(height: AppSpacing.sectionGap),
        // No note any more: with a server configured the limit is stored
        // there and the spending against it is measured there, so this
        // card is as real as the figures above it.
        BudgetOverviewSection(budget: data.budget),
        const SizedBox(height: AppSpacing.sectionGap),
        // No note any more either: the goals are on the server and
        // their balances are measured there, from the movements.
        SavingsOverviewSection(savings: data.savings),
        const SizedBox(height: AppSpacing.sectionGap),
        RecentTransactionsSection(transactions: data.recentTransactions),
      ],
    );
  }
}

/// Shapes rather than a spinner.
///
/// A centred spinner on a screen this tall tells the user nothing about
/// what is coming and makes the layout jump when it resolves. Blocks in the
/// shape of the real cards keep the page still.
class _LoadingSkeleton extends StatelessWidget {
  const _LoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // **These track the real cards, and they had stopped.**
        //
        // The hero said 112 — the height of the flat balance card it
        // used to stand in for — while the ring that replaced it
        // measures 282. So the page grew by about 170 points the
        // instant the figures arrived, which is the exact jump a
        // skeleton exists to prevent. Measured with
        // `probe_density_test`, not estimated; if the hero changes
        // shape again, these are the numbers that have to move with it.
        Skeleton(height: 280, radius: AppRadius.card),
        SizedBox(height: AppSpacing.cardGap),
        Row(
          children: [
            Expanded(child: Skeleton(height: 116, radius: AppRadius.card)),
            SizedBox(width: AppSpacing.cardGap),
            Expanded(child: Skeleton(height: 116, radius: AppRadius.card)),
          ],
        ),
        SizedBox(height: AppSpacing.sectionGap),
        Skeleton(height: 120, radius: AppRadius.card),
        SizedBox(height: AppSpacing.sectionGap),
        Skeleton(height: 312, radius: AppRadius.card),
      ],
    );
  }
}

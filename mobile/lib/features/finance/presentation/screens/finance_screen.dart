import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/finance_providers.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';

/// Everything about money, one tap from the bar.
///
/// ## Why this screen exists at all
///
/// Decision **D69**. The bar held five destinations and all five were
/// finance; Phase 2 added three modules that are not about money and
/// there was no room for them. Activity, Budgets and Goals are sections
/// here now, Reports is the fourth, and the tab they vacated is Organize.
///
/// **The cost, named rather than discovered:** those three had a
/// navigation stack each and share one now. *Open a budget, switch to
/// Organize, come back* still returns to the budget — that is what the
/// branch preserves — but pressing back from the budget lands on this hub
/// rather than on the dashboard. D69 accepted that trade deliberately,
/// and it is the only behaviour in the app this stage changes.
///
/// ## Pushed, not switched to
///
/// Each row **pushes** its section onto this branch rather than replacing
/// it. That is what gives the section a back arrow to the hub: `go` would
/// make the section the branch's root, and somebody who tapped Budgets
/// could then only leave by pressing the tab they were already on.
///
/// ## Why a hub of four rows and not a screen with four tabs
///
/// A tab bar inside a tab is two rows of navigation on one screen, and
/// the directive asks for simple and uncrowded. A hub is also honest
/// about what it is: a place you pass through, not a place you work.
///
/// ## Two rows carry a figure and two do not
///
/// Budgets and goals are **collections somebody keeps**, so how many
/// there are is worth knowing before tapping. Activity is the whole
/// ledger and Reports is a lens over it; a count of either would be a
/// number with no meaning. The figures come from the same server payload
/// the sections themselves draw — nothing here adds anything up.
class FinanceScreen extends ConsumerWidget {
  const FinanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;

    return Scaffold(
      // No back button: this is a tab root, and a back arrow on one is an
      // affordance that does nothing.
      appBar: AppTopBar(title: strings.navFinance),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.md,
            AppSpacing.screenH,
            AppSpacing.xxxl,
          ),
          children: [
            Text(
              strings.financeSubtitle,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            // Release 2 Phase I, and **first**: where somebody stands is
            // the question the rest of this hub answers pieces of, and
            // it is the one a person opening Finance most often has.
            HubRow(
              icon: AppIcons.netWorth,
              tone: AppIconTone.forModule('goals'),
              title: strings.positionTitle,
              why: strings.positionHubWhy,
              onTap: () => context.push(Routes.position),
            ),
            const SizedBox(height: AppSpacing.md),

            HubRow(
              icon: AppIcons.transactions,
              tone: AppIconTone.forModule('transactions'),
              title: strings.navActivity,
              why: strings.financeActivityWhy,
              onTap: () => context.push(Routes.transactions),
            ),
            const SizedBox(height: AppSpacing.md),

            HubRow(
              icon: AppIcons.budgets,
              tone: AppIconTone.forModule('budgets'),
              title: strings.navBudgets,
              why: strings.financeBudgetsWhy,
              summary: _budgetSummary(ref, strings),
              onTap: () => context.push(Routes.budgets),
            ),
            const SizedBox(height: AppSpacing.md),

            HubRow(
              icon: AppIcons.goals,
              tone: AppIconTone.forModule('goals'),
              title: strings.navGoals,
              why: strings.financeGoalsWhy,
              summary: _goalSummary(ref, strings),
              onTap: () => context.push(Routes.goals),
            ),
            const SizedBox(height: AppSpacing.md),

            HubRow(
              icon: AppIcons.repeating,
              tone: AppIconTone.forModule('recurring'),
              title: strings.recurringTitle,
              why: strings.recurringHubWhy,
              onTap: () => context.push(Routes.recurring),
            ),
            const SizedBox(height: AppSpacing.md),

            HubRow(
              icon: AppIcons.other,
              tone: AppIconTone.neutral,
              title: strings.categoriesTitle,
              why: strings.categoriesWhy,
              onTap: () => context.push(Routes.categories),
            ),
            const SizedBox(height: AppSpacing.md),

            HubRow(
              icon: AppIcons.netWorth,
              tone: AppIconTone.saving,
              title: strings.statementsTitle,
              why: strings.statementsIntro,
              // Release 2 Phase K. Pushed rather than `go` for the same
              // reason reports are: a statement is read and come back
              // from, and it is reached from here and from the position
              // hub both.
              onTap: () => context.push(Routes.statements),
            ),
            const SizedBox(height: AppSpacing.md),

            HubRow(
              icon: AppIcons.insights,
              tone: AppIconTone.forModule('reports'),
              title: strings.navReports,
              why: strings.financeReportsWhy,
              // Pushed rather than `go`: reports are not in this branch,
              // because they are reached from the dashboard and from the
              // transactions screen too, and a destination that three
              // places lead into belongs over the shell.
              onTap: () => context.push(Routes.reports),
            ),
          ],
        ),
      ),
    );
  }

  /// How many budgets this month has.
  ///
  /// From `finance/counts/`, which answers in 23 bytes. This used to watch
  /// `budgetBoardProvider` — every budget in the month measured against
  /// its spending and sorted by how much attention it needs — to render
  /// one integer, and the dashboard had already fetched that same board
  /// seconds earlier for its preview card.
  String? _budgetSummary(WidgetRef ref, AppStrings strings) =>
      switch (ref.watch(financeCountsProvider)) {
        AsyncData(:final value) => strings.financeBudgetCount(value.budgets),
        _ => null,
      };

  String? _goalSummary(WidgetRef ref, AppStrings strings) =>
      switch (ref.watch(financeCountsProvider)) {
        AsyncData(:final value) => strings.financeGoalCount(value.goals),
        _ => null,
      };
}

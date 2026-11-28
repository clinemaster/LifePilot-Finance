/// The two dashboard sections that are still on this phone.
///
/// Budgets and savings goals have no backend yet. Their figures come from
/// the on-device repositories whether the transactions are mocked or real,
/// so the code that builds those two cards is shared rather than written
/// twice — once in each dashboard repository — where the two copies would
/// drift and the cards would disagree depending on whether a server was
/// configured.
///
/// Both of these return null rather than a zeroed card when there is
/// nothing to show: no budget set is not a budget of zero, and no goals is
/// not zero progress. The sections render an invitation instead.
///
/// When budgets and goals get endpoints of their own, this file is what
/// gets deleted.
library;

import '../../budgets/domain/budget_repository.dart';
import '../../budgets/domain/budget_status.dart' as plans;
import '../../savings/domain/goal_timing.dart';
import '../../savings/domain/savings_repository.dart';
import '../domain/dashboard_data.dart';

/// The overall budget for [today]'s month, if one is set.
///
/// Only ever a month: the card is titled "Monthly budget", so showing it
/// against a year would compare a year's spending with a month's limit.
Future<BudgetOverview?> budgetOverview({
  required BudgetRepository budgets,
  required DateTime today,
}) async {
  final board = await budgets.board(year: today.year, month: today.month);

  final overall = board.overall;
  if (overall == null) return null;

  return BudgetOverview(
    limit: overall.budget.amount,
    spent: overall.spent,
    remaining: overall.remaining,
    ratio: overall.ratio,
    status: statusFor(overall.status),
    // The categories the user actually budgeted, not a fixed number.
    categoryCount: board.categories.length,
  );
}

/// The budgets feature keeps four levels; the dashboard card shows three.
///
/// "Approaching" folds into "close to limit" rather than into "on track":
/// on a card the user only glances at, the earlier warning is the more
/// useful of the two.
BudgetStatus statusFor(plans.BudgetStatus status) => switch (status) {
  plans.BudgetStatus.over => BudgetStatus.overBudget,
  plans.BudgetStatus.nearLimit ||
  plans.BudgetStatus.approaching => BudgetStatus.closeToLimit,
  plans.BudgetStatus.onTrack => BudgetStatus.comfortable,
};

/// Everything set aside, and the two goals closest to done.
///
/// Not scoped to the selected period, deliberately. Savings are a balance,
/// not a movement — "how much have I put aside this month" is a different
/// question from the one this card answers, and shrinking the figure when
/// someone switches to a shorter window would read as money disappearing.
Future<SavingsOverview?> savingsOverview({
  required SavingsRepository savings,
  required DateTime today,
}) async {
  final board = await savings.board();

  if (board.active.isEmpty) return null;

  return SavingsOverview(
    activeGoals: board.activeCount,
    totalSaved: board.totalSaved,
    totalTarget: board.totalTarget,
    ratio: board.ratio,
    previews: [
      for (final progress in board.active.take(2))
        GoalPreview(
          name: progress.goal.name,
          saved: progress.saved,
          target: progress.goal.target,
          ratio: progress.ratio,
          caption: GoalTiming.caption(
            progress.goal.targetDate,
            progress.goal.createdAt,
            today,
          ),
        ),
    ],
  );
}

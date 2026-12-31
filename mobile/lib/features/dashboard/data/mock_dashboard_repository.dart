import '../../../core/mock/mock_delay.dart';
import '../../budgets/domain/budget_repository.dart';
import '../../reports/domain/report_period.dart';

import '../../../core/api/api_client.dart';
import '../../../core/review/broken_reads.dart';
import '../../reports/domain/report_repository.dart';
import '../../savings/domain/goal_timing.dart';
import '../../savings/domain/savings_repository.dart';
import '../../../core/l10n/date_labels.dart';
import '../../transactions/domain/transaction_filter.dart';
import '../../transactions/domain/transaction_repository.dart';
import '../domain/dashboard_data.dart';
import '../domain/dashboard_period.dart';
import '../domain/dashboard_repository.dart';
import 'dashboard_previews.dart' as previews;

/// Whether the mock has anything to report.
///
/// The empty dashboard is a required state and is unreachable while the
/// account has records. The Settings screen exposes the switch; it goes
/// away with the mock.
enum MockDataMode { populated, empty }

/// The dashboard, derived from the same records as everything else.
///
/// ## Why this reads the report repository
///
/// It used to return authored constants. That made the dashboard the only
/// screen in the app inventing its own figures, and once Phase 06 put a
/// Reports entry in the dashboard header the two sat one tap apart saying
/// different things about the same month — November read TSh 3,200,000 in
/// on one screen and TSh 1,965,000 on the other. A user cannot tell which
/// to believe, and neither can a reviewer.
///
/// So the totals and the trend come from [ReportRepository], which derives
/// them from recorded transactions, and the recent rows come from the
/// transaction repository directly. The dashboard is now a summary of the
/// same truth rather than a parallel one.
///
/// ## Nothing here is authored any more
///
/// Every card reads the feature that owns it: totals and the trend from
/// reports, recent rows from transactions, the budget from budgets and
/// the savings preview from savings. The dashboard is a summary of the
/// same truth rather than a parallel one, so a figure cannot differ
/// between it and the screen one tap away.
class MockDashboardRepository implements DashboardRepository {
  MockDashboardRepository({
    required this.reports,
    required this.transactions,
    required this.budgets,
    required this.savings,
    required this.now,
    this.mode = MockDataMode.populated,
    this.delay = MockDelay.read,
    DateLabels? labels,
    this.readsFail = readsWork,
  }) : labels = labels ?? DateLabels.fallback;

  /// Whether a read should fail, asked **at the moment of the read**.
  ///
  /// Review controls' one switch (Stage 23, risk R72), so the error state
  /// every list has is reachable in a build with no backend. A callback
  /// rather than a flag on the instance for the reason `now` is one: the
  /// answer can change without this object being rebuilt, and rebuilding
  /// it would throw away the seeded data somebody is looking at.
  final bool Function() readsFail;


  /// How dates become words. Optional so a unit test can build the
  /// repository without wiring up localisation; every provider in the
  /// app passes the user's own language.
  final DateLabels labels;

  final ReportRepository reports;
  final TransactionRepository transactions;

  /// Where the month's plan comes from. Reading it rather than carrying
  /// an authored limit is what keeps the dashboard's budget card and the
  /// Budgets screen from quoting different numbers.
  final BudgetRepository budgets;

  /// Where the goals come from. Reading them rather than carrying
  /// authored goals is what keeps the dashboard's preview and the Goals
  /// screen from quoting different totals.
  final SavingsRepository savings;
  final DateTime Function() now;

  MockDataMode mode;

  /// Long enough that the loading state is real. Tests pass zero.
  final Duration delay;

  @override
  Future<DashboardData> load(DashboardPeriod period) async {
    if (readsFail()) throw const ApiUnreachable();
    await Future<void>.delayed(delay);

    if (mode == MockDataMode.empty) return const DashboardData.empty();

    final report = await reports.report(_asReportPeriod(period));
    if (report.isEmpty) return const DashboardData.empty();

    return DashboardData(
      income: report.income,
      expenses: report.expenses,
      net: report.net,
      trend: TrendSeries(
        labels: [for (final point in report.points) point.label],
        income: [for (final point in report.points) point.income],
        expenses: [for (final point in report.points) point.expenses],
      ),
      budget: await _budgetFor(period),
      savings: await _savingsPreview(),
      recentTransactions: await _recent(),
    );
  }

  /// Dashboard windows and report windows are the same windows.
  ReportPeriod _asReportPeriod(DashboardPeriod period) => switch (period.kind) {
    PeriodKind.thisMonth => ReportPeriod.month(now()),
    PeriodKind.thisYear => ReportPeriod.year(now()),
    PeriodKind.custom => ReportPeriod.custom(
      from: period.start ?? now(),
      to: period.end ?? now(),
    ),
  };

  /// The five most recent transactions, whatever the selected period.
  ///
  /// "Recent activity" means recent, not "recent within the window" — a
  /// user switching to the year view is not asking to see January again.
  Future<List<TransactionSummary>> _recent() async {
    final today = now();
    final rows = (await transactions.allMatching(TransactionFilter.none)).take(5);

    return [
      for (final row in rows)
        TransactionSummary(
          id: row.id,
          description: row.title(labels.strings),
          category: row.categoryId,
          amount: row.amount,
          date: labels.rowLabel(row.date, today),
        ),
    ];
  }

  /// A budget, but only where a monthly limit means something.
  ///
  /// The card is titled "Monthly budget", so showing it against a year
  /// would be comparing a year's spending with a month's limit. For
  /// other windows the section invites the user to set one.
  Future<BudgetOverview?> _budgetFor(DashboardPeriod period) async {
    if (period.kind != PeriodKind.thisMonth) return null;

    return previews.budgetOverview(budgets: budgets, today: now());
  }

  Future<SavingsOverview?> _savingsPreview() =>
      previews.savingsOverview(
        savings: savings,
        today: now(),
        timing: GoalTiming(labels),
      );
}

import '../../budgets/domain/budget_progress.dart';
import '../../budgets/domain/budget_repository.dart';
import '../../reports/domain/report_data.dart';
import '../../reports/domain/report_period.dart';
import '../../reports/domain/report_repository.dart';
import '../../savings/domain/goal_progress.dart';
import '../../savings/domain/savings_repository.dart';
import '../domain/question_period.dart';

/// Everything the assistant is allowed to know.
///
/// ## The assistant reads the app, not a script
///
/// Every figure here comes from the repository that owns it — reports
/// for spending and income, budgets for limits, savings for goals. The
/// answers are therefore the same numbers the user can go and check on
/// the other screens, which is the only version of this feature worth
/// shipping: an assistant that quotes 420,000 while Reports says
/// 1,073,900 is worse than no assistant.
///
/// It is also the whole of what the assistant can see. There is no
/// profile, no location, no device data, nothing from outside the app —
/// which is what lets the privacy note say so plainly.
class FinancialSnapshot {
  const FinancialSnapshot({
    required this.today,
    required this.asked,
    required this.askedPeriod,
    required this.thisMonth,
    required this.lastMonth,
    required this.thisYear,
    required this.lastYear,
    required this.budgets,
    required this.savings,
  });

  final DateTime today;

  /// The window the question named, and its figures.
  ///
  /// Every answer used to come from [thisMonth] whatever was asked, so
  /// "nimetumia kiasi gani mwezi uliopita?" reported this month and
  /// called it this month. The figure was never wrong; it was an answer
  /// to a different question.
  final ReportData asked;
  final QuestionPeriod askedPeriod;

  final ReportData thisMonth;
  final ReportData lastMonth;
  final ReportData thisYear;
  final ReportData lastYear;

  final BudgetBoard budgets;
  final SavingsBoard savings;

  /// Nothing recorded at all — no transactions, no budgets, no goals.
  ///
  /// Checked across all three rather than transactions alone: someone
  /// who has set a savings goal and recorded nothing else still has a
  /// question worth answering about that goal.
  bool get hasNothing =>
      thisYear.transactionCount == 0 &&
      lastYear.transactionCount == 0 &&
      budgets.isEmpty &&
      savings.isEmpty;

  bool get hasThisMonth => thisMonth.transactionCount > 0;

  /// Whether the window actually asked about holds anything.
  ///
  /// Separate from [hasThisMonth] because a zero is not a nothing: an
  /// empty October is not an October in which somebody spent nothing,
  /// and reporting it as a total would be a claim about their life.
  bool get hasAsked => asked.transactionCount > 0;

  /// Whether the window asked about has not finished.
  bool get askedIsRunning => askedPeriod.isRunning(today);

  CategorySlice? get topCategory =>
      asked.categories.isEmpty ? null : asked.categories.first;

  /// Gathers a snapshot from the repositories that own each figure.
  static Future<FinancialSnapshot> gather({
    required DateTime now,
    required ReportRepository reports,
    required BudgetRepository budgets,
    required SavingsRepository savings,
    QuestionPeriod period = QuestionPeriod.thisMonth,
  }) async {
    final lastMonthDate = DateTime(now.year, now.month - 1);
    final asked = period.window(now);

    final results = await Future.wait([
      reports.report(ReportPeriod.month(now)),
      reports.report(
        ReportPeriod.monthOf(lastMonthDate.year, lastMonthDate.month),
      ),
      reports.report(ReportPeriod.year(now)),
      reports.report(ReportPeriod.yearOf(now.year - 1)),
      reports.report(asked),
    ]);

    // Budgets are set per calendar month and there is no such thing as
    // a weekly or yearly one, so a period that is not a month is
    // measured against the month it starts in.
    final budgetMonth = asked.start;

    return FinancialSnapshot(
      today: now,
      asked: results[4],
      askedPeriod: period,
      thisMonth: results[0],
      lastMonth: results[1],
      thisYear: results[2],
      lastYear: results[3],
      budgets: await budgets.board(
        year: budgetMonth.year,
        month: budgetMonth.month,
      ),
      savings: await savings.board(),
    );
  }
}

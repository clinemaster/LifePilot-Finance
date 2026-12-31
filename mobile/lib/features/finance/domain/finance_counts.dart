/// The two numbers the Finance hub puts under its rows.
///
/// Deliberately not a summary. The hub shows *"6 budgets this month"* and
/// *"3 goals"*; it shows nothing about what any of them contain, so it has
/// no business fetching a board to find out. See
/// `features/finance/data/api_finance_repository.dart`.
class FinanceCounts {
  const FinanceCounts({required this.budgets, required this.goals});

  const FinanceCounts.none() : budgets = 0, goals = 0;

  /// Budgets that apply to the month being shown, standing ones included.
  final int budgets;

  /// Goals still being saved toward. A finished goal is not counted,
  /// which is what the hub's "3 goals" has always meant.
  final int goals;

  @override
  bool operator ==(Object other) =>
      other is FinanceCounts && other.budgets == budgets && other.goals == goals;

  @override
  int get hashCode => Object.hash(budgets, goals);
}

/// What the hub reads.
abstract class FinanceRepository {
  Future<FinanceCounts> counts({required int year, required int month});
}

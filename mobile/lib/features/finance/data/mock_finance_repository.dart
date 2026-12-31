import '../../budgets/domain/budget_repository.dart';
import '../../savings/domain/savings_repository.dart';
import '../domain/finance_counts.dart';

/// The hub's counts in a build with no backend.
///
/// Counts the boards the other two mocks already hold, which is the
/// cheapest path when there is no network: nothing is fetched, so there is
/// nothing to collapse. The server's own endpoint counts rows instead of
/// measuring boards, and the two agree on the answer — which is what
/// `tests/test_api_finance_counts.py` holds them to.
///
/// It takes the **interfaces** rather than the concrete mocks, which is
/// risk R63's lesson: one feature's mock reaching into another's concrete
/// class is how the wallet came to hold `StorageUsage`.
class MockFinanceRepository implements FinanceRepository {
  MockFinanceRepository({required this.budgets, required this.savings});

  final BudgetRepository budgets;
  final SavingsRepository savings;

  @override
  Future<FinanceCounts> counts({required int year, required int month}) async {
    final board = await budgets.board(year: year, month: month);
    final goals = await savings.board();

    return FinanceCounts(
      budgets: board.categories.length + (board.overall == null ? 0 : 1),
      goals: goals.active.length,
    );
  }
}

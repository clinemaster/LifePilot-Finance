import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/providers/revision.dart';
import '../../../../core/time/clock.dart';
import '../../../budgets/presentation/providers/budget_providers.dart';
import '../../../savings/presentation/providers/savings_providers.dart';
import '../../data/api_finance_repository.dart';
import '../../data/mock_finance_repository.dart';
import '../../domain/finance_counts.dart';

/// Where the hub's two counts come from.
final financeRepositoryProvider = Provider<FinanceRepository>((ref) {
  final client = ref.watch(apiClientProvider);

  if (client != null) {
    return ApiFinanceRepository(client: client, now: ref.watch(clockProvider));
  }

  return MockFinanceRepository(
    budgets: ref.watch(budgetRepositoryProvider),
    savings: ref.watch(savingsRepositoryProvider),
  );
});

/// How many budgets this month and how many goals are running.
///
/// Watches the month so stepping it re-counts, and the revision so that
/// writing a budget or finishing a goal moves the number underneath the
/// row. It does **not** watch the boards: reading a board to count it is
/// the thing this provider exists to stop.
final financeCountsProvider = FutureProvider<FinanceCounts>((ref) async {
  final month = ref.watch(budgetMonthProvider);
  ref.watch(ledgerRevisionProvider);

  return ref
      .read(financeRepositoryProvider)
      .counts(year: month.year, month: month.month);
});

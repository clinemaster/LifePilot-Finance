import '../../../core/api/api_client.dart';
import '../domain/finance_counts.dart';

/// The hub's two counts, from the server.
///
/// One request of 23 bytes where there were two of 1.2 KB. Measured on
/// 2026-12-29: the hub read `budgets/summary/` and `savings-goals/summary/`
/// purely to count what came back, and the dashboard had already fetched
/// both seconds earlier for its preview cards — two screens asking the same
/// expensive question for different reasons, which in-flight sharing cannot
/// collapse because they are sequential.
class ApiFinanceRepository implements FinanceRepository {
  ApiFinanceRepository({required this.client, required this.now});

  final ApiClient client;
  final DateTime Function() now;

  @override
  Future<FinanceCounts> counts({required int year, required int month}) async {
    final today = now();
    final body = await client.get(
      '/finance/counts/',
      query: {
        'month': '${year.toString().padLeft(4, '0')}-'
            '${month.toString().padLeft(2, '0')}',
        'today': '${today.year.toString().padLeft(4, '0')}-'
            '${today.month.toString().padLeft(2, '0')}-'
            '${today.day.toString().padLeft(2, '0')}',
      },
    );

    return FinanceCounts(
      budgets: _int(body['budgets']),
      goals: _int(body['goals']),
    );
  }

  static int _int(Object? value) => switch (value) {
    final int v => v,
    final num v => v.toInt(),
    _ => 0,
  };
}

import '../../../core/api/api_client.dart';
import '../../../core/money/money.dart';
import '../domain/budget.dart';
import '../domain/budget_progress.dart';
import '../domain/budget_repository.dart';
import '../domain/budget_status.dart';

/// Budgets, from the server.
///
/// ## What arrives measured
///
/// Spent, remaining, overspend, the share of the limit used and the
/// status all come off the wire. A budget stores no total anywhere —
/// it is measured against the transactions on every read, which is why
/// recording an expense needs no budget bookkeeping at all and why the
/// figure on a budget card is the same figure the reports show.
///
/// The status is the server's too. Four levels and three thresholds are
/// a rule, and a rule implemented twice is a rule that will be two
/// rules: a bar coloured amber beside a label reading "On track" is the
/// shape that bug takes.
///
/// ## What is made here
///
/// The label on a category, and nothing else. The server sends one as
/// well; the app's own catalogue wins so that a build whose wording has
/// moved on does not show two vocabularies at once.
class ApiBudgetRepository implements BudgetRepository {
  ApiBudgetRepository({required this.client, required this.now});

  final ApiClient client;
  final DateTime Function() now;

  static const String _path = '/budgets/';

  @override
  Future<BudgetBoard> board({required int year, required int month}) async {
    final body = await client.get(
      '${_path}summary/',
      query: _monthQuery(year, month),
    );

    return _boardFrom(body, year: year, month: month);
  }

  @override
  Future<List<Budget>> forMonth({
    required int year,
    required int month,
  }) async {
    final body = await client.get(_path, query: _monthQuery(year, month));

    return [
      for (final row in (body['results'] as List<Object?>? ?? const [])
          .whereType<Map<String, dynamic>>())
        _budgetFrom(row),
    ];
  }

  @override
  Future<Budget?> byId(String id) async {
    try {
      return _budgetFrom(await client.get('$_path$id/'));
    } on ApiNotFound {
      // A detail screen opened from a stale list is ordinary, and every
      // caller already handles the null.
      return null;
    }
  }

  @override
  Future<Budget> create(Budget budget) async {
    final body = await client.post(_path, _writeBody(budget));

    return _budgetFrom(body);
  }

  @override
  Future<Budget> update(Budget budget) async {
    final body = await client.patch('$_path${budget.id}/', _writeBody(budget));

    return _budgetFrom(body);
  }

  @override
  Future<void> delete(String id) => client.delete('$_path$id/');

  // ------------------------------------------------------------- requests

  Map<String, String?> _monthQuery(int year, int month) => {
    'month': _monthKey(year, month),
    // The device's date, so the server knows which month is still
    // running and which has finished.
    'today': _dateOnly(now()),
  };

  Map<String, Object?> _writeBody(Budget budget) => {
    'budget_type': budget.isOverall ? 'overall' : 'category',
    'amount_minor': budget.amount.minorUnits.abs(),
    'currency': budget.amount.currency.code,
    'category': budget.isOverall ? null : budget.categoryId,
    'month': _monthKey(budget.year, budget.month),
    'note': budget.description,
  };

  static String _monthKey(int year, int month) =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';

  static String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  // -------------------------------------------------------------- reading

  BudgetBoard _boardFrom(
    Map<String, dynamic> body, {
    required int year,
    required int month,
  }) {
    final currency = _currencyFor('${body['currency']}');

    final overall = body['overall'];
    final categories = (body['results'] as List<Object?>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(_progressFrom)
        .toList();

    return BudgetBoard(
      overall: overall is Map<String, dynamic> ? _progressFrom(overall) : null,
      // Already ordered by the server: the ones needing attention first.
      // Re-sorting here would be a second opinion about what "pressing"
      // means.
      categories: categories,
      totalBudgeted: Money(
        _int(body['total_budgeted_minor']),
        currency: currency,
      ),
      totalSpent: Money(_int(body['total_spent_minor']), currency: currency),
      unbudgetedSpending: Money(
        _int(body['unbudgeted_spending_minor']),
        currency: currency,
      ),
    );
  }

  BudgetProgress _progressFrom(Map<String, dynamic> row) {
    final currency = _currencyFor('${row['currency']}');

    return BudgetProgress(
      budget: _budgetFrom(row),
      spent: Money(_int(row['spent_minor']), currency: currency),
      // Negative once the limit is passed. Taken as sent rather than
      // derived: negating a stored amount is still arithmetic on money.
      remaining: Money(_int(row['remaining_minor']), currency: currency),
      ratio: _double(row['utilization']),
      overspend: Money(_int(row['overspend_minor']), currency: currency),
      status: _statusFrom('${row['status']}'),
      transactionCount: _int(row['transaction_count']),
    );
  }

  Budget _budgetFrom(Map<String, dynamic> row) {
    final currency = _currencyFor('${row['currency']}');
    final month = '${row['month'] ?? ''}'.split('-');

    return Budget(
      id: '${row['id']}',
      kind: '${row['budget_type']}' == 'overall'
          ? BudgetKind.overall
          : BudgetKind.category,
      amount: Money(_int(row['amount_minor']), currency: currency),
      year: month.length == 2 ? int.tryParse(month[0]) ?? now().year : now().year,
      month: month.length == 2 ? int.tryParse(month[1]) ?? now().month : now().month,
      categoryId: row['category'] as String?,
      categoryLabel: row['category_label'] as String?,
      description: '${row['note'] ?? ''}',
    );
  }

  /// The server's status, as the app's enum.
  ///
  /// An unknown value reads as on track rather than throwing: a server
  /// that grows a fifth level should not blank a screen on an older
  /// build, and the figures beside the label are still true.
  static BudgetStatus _statusFrom(String value) => switch (value) {
    'over' => BudgetStatus.over,
    'near_limit' => BudgetStatus.nearLimit,
    'approaching' => BudgetStatus.approaching,
    _ => BudgetStatus.onTrack,
  };

  /// The currency for [code].
  ///
  /// `Currency.byCode` rather than a loop of its own: this walked
  /// `Currency.supported` and fell back to `Currency.tzs` until
  /// Release 2 Phase L, which was one of fifteen copies of the same
  /// six lines — and a mislabelling bug once the catalogue grew to
  /// 155, because an unrecognised code came back as shillings.
  static Currency _currencyFor(String? code) =>
      Currency.byCode(code ?? '');

  static int _int(Object? value) => switch (value) {
    final int number => number,
    final String text => int.tryParse(text) ?? 0,
    _ => 0,
  };

  static double _double(Object? value) => switch (value) {
    final double number => number,
    final int number => number.toDouble(),
    final String text => double.tryParse(text) ?? 0,
    _ => 0,
  };
}

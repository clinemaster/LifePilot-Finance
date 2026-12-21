import '../../../core/api/api_client.dart';
import '../../../core/money/money.dart';
import '../../../core/l10n/date_labels.dart';
import '../domain/transaction.dart';
import '../domain/transaction_filter.dart';
import '../domain/transaction_repository.dart';
import '../domain/transaction_view.dart';

/// Transactions, from the server.
///
/// ## What this class does not do
///
/// Arithmetic. Every figure in a [TransactionListView] it returns — the
/// income, the expenses, the net, both counts — came off the wire already
/// computed by `reports.totals_by_currency` in Python. Architecture Rule 1
/// says the app has one financial engine and it is not in Dart, and the
/// test suite enforces it: `test/transactions/architecture_test.dart` fails
/// the build if this file starts adding up `minorUnits`.
///
/// What it does do is translate. JSON into domain objects, a filter into
/// query parameters, and a flat page of rows into the day groups the
/// screen draws. Grouping is presentation — which rows share a heading,
/// and whether that heading says "Today" — so it belongs on this side.
///
/// ## Why the amount is not reconstructed from the type
///
/// The server sends a signed `amount_minor`, and it is used as sent.
/// Rebuilding the sign here from the `type` field would be a second place
/// that decides which way round an expense goes, and the two would
/// eventually disagree for one row somewhere.
class ApiTransactionRepository implements TransactionRepository {
  ApiTransactionRepository({
    required this.client,
    required this.now,
    this.pageSize = 50,
    DateLabels? labels,
  }) : labels = labels ?? DateLabels.fallback;

  /// How dates become words. Optional so a unit test can build the
  /// repository without wiring up localisation; every provider in the
  /// app passes the user's own language.
  final DateLabels labels;

  final ApiClient client;

  /// The clock, for "Today" and "Yesterday" on the group headings. Pinned
  /// by tests, so a run at midnight does not label yesterday's rows today.
  final DateTime Function() now;

  /// How many rows one page holds. The server caps this at 200; the limit
  /// that matters is the phone's, which has to lay out whatever arrives.
  final int pageSize;

  static const String _path = '/transactions/';

  @override
  Future<TransactionListView> list(
    TransactionFilter filter, {
    int offset = 0,
  }) async {
    final body = await client.get(
      _path,
      query: {
        ..._queryFor(filter),
        'limit': '$pageSize',
        if (offset > 0) 'offset': '$offset',
      },
    );

    return _viewFrom(body);
  }

  /// Every matching row, following the pages until there are none left.
  ///
  /// ## Why this exists and why it is capped
  ///
  /// The reporting repositories total a period, and a total of the first
  /// fifty rows of a month is not a total — it is a wrong number that
  /// looks right. So this follows `next_offset` to the end.
  ///
  /// The cap is a guard against a server that keeps saying there is more:
  /// a client that loops on that answer locks up the phone. Twenty pages
  /// is a thousand rows, far past any month a person records by hand, and
  /// hitting it means something is wrong rather than that someone has
  /// been busy.
  @override
  Future<List<Transaction>> allMatching(TransactionFilter filter) async {
    const maxPages = 20;

    final rows = <Transaction>[];
    int? offset = 0;

    for (var page = 0; page < maxPages && offset != null; page++) {
      final view = await list(filter, offset: offset);
      for (final group in view.groups) {
        rows.addAll(group.transactions);
      }
      offset = view.nextOffset;
    }

    return rows;
  }

  @override
  Future<Transaction?> byId(String id) async {
    try {
      return _transactionFrom(await client.get('$_path$id/'));
    } on ApiNotFound {
      // The contract is null for a record that is gone, not an exception:
      // a detail screen opened from a stale list is an ordinary thing to
      // happen, and every caller already handles the null.
      return null;
    }
  }

  @override
  Future<Transaction> add(Transaction transaction) async {
    final body = await client.post(_path, {
      'type': transaction.type.name,
      // The magnitude; the server applies the sign from the type. Sending
      // the signed amount would work too — it takes the absolute value —
      // but the intent is clearer this way round.
      'amount_minor': transaction.amount.minorUnits.abs(),
      'currency': transaction.amount.currency.code,
      'category': transaction.categoryId,
      'date': _dateOnly(transaction.date),
      'description': transaction.description,
      // Release 2 Phase G. Sent on every write, so a record somebody
      // spoke keeps its merchant and its method, and a record somebody
      // cleared them on actually loses them -- the server reads a blank
      // as "nobody said", which is exactly what clearing means.
      'notes': transaction.notes,
      'merchant': transaction.merchant,
      'payment_method': transaction.paymentMethodId ?? '',
      // Release 2 Phase J. What this moved and against what, sent on
      // every write for Phase G's reason: a record rebuilt without them
      // would take the account off the row, and the entries behind it
      // would then belong to a transaction that no longer claims them.
      //
      // Zero and the empty string are what the server reads as *nobody
      // said*, which is exactly what clearing the account means.
      'financial_account_id': _idOf(transaction.financialAccountId),
      'counterpart_kind': transaction.counterpartKind ?? '',
      'counterpart_id': _idOf(transaction.counterpartId),
      'interest_minor': transaction.interestMinorUnits,
      // The id the app minted for the optimistic local record doubles as
      // the idempotency key: a save that times out and is retried returns
      // the record the first attempt made instead of recording it twice.
      'idempotency_key': transaction.id,
    });

    return _transactionFrom(body);
  }

  @override
  Future<Transaction> update(Transaction transaction) async {
    final body = await client.patch('$_path${transaction.id}/', {
      'type': transaction.type.name,
      'amount_minor': transaction.amount.minorUnits.abs(),
      'currency': transaction.amount.currency.code,
      'category': transaction.categoryId,
      'date': _dateOnly(transaction.date),
      'description': transaction.description,
      // Release 2 Phase G. Sent on every write, so a record somebody
      // spoke keeps its merchant and its method, and a record somebody
      // cleared them on actually loses them -- the server reads a blank
      // as "nobody said", which is exactly what clearing means.
      'notes': transaction.notes,
      'merchant': transaction.merchant,
      'payment_method': transaction.paymentMethodId ?? '',
      // Release 2 Phase J. What this moved and against what, sent on
      // every write for Phase G's reason: a record rebuilt without them
      // would take the account off the row, and the entries behind it
      // would then belong to a transaction that no longer claims them.
      //
      // Zero and the empty string are what the server reads as *nobody
      // said*, which is exactly what clearing the account means.
      'financial_account_id': _idOf(transaction.financialAccountId),
      'counterpart_kind': transaction.counterpartKind ?? '',
      'counterpart_id': _idOf(transaction.counterpartId),
      'interest_minor': transaction.interestMinorUnits,
    });

    return _transactionFrom(body);
  }

  @override
  Future<void> delete(String id) => client.delete('$_path$id/');

  // ------------------------------------------------------------- requests

  Map<String, String?> _queryFor(TransactionFilter filter) => {
    if (filter.hasQuery) 'search': filter.query.trim(),
    if (filter.type != null) 'type': filter.type!.name,
    if (filter.categoryIds.isNotEmpty) 'category': filter.categoryIds.join(','),
    if (filter.from != null) 'from': _dateOnly(filter.from!),
    if (filter.to != null) 'to': _dateOnly(filter.to!),
  };

  static String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  // -------------------------------------------------------------- reading

  TransactionListView _viewFrom(Map<String, dynamic> body) {
    final rows = (body['results'] as List<Object?>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(_transactionFrom)
        .toList();

    final totalsByCurrency = (body['totals'] as List<Object?>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();

    return TransactionListView(
      groups: _group(rows),
      totals: _totalsFrom(totalsByCurrency),
      matchCount: _int(body['count']),
      totalCount: _int(body['total_count']),
      nextOffset: body['next_offset'] as int?,
      otherCurrencies: totalsByCurrency
          .skip(1)
          .map((entry) => '${entry['currency']}')
          .toList(),
    );
  }

  /// The totals the strip shows.
  ///
  /// The server returns one entry per currency and never adds them
  /// together, because that would need an exchange rate it does not have.
  /// The first entry is the one with the most rows in it — the account's
  /// working currency in every ordinary case — and the rest are named in
  /// `otherCurrencies` so the strip can say that it is not showing them,
  /// rather than quietly leaving them out.
  TransactionTotals _totalsFrom(List<Map<String, dynamic>> totals) {
    if (totals.isEmpty) return TransactionTotals.zero;

    final primary = totals.first;
    final currency = _currencyFor('${primary['currency']}');

    return TransactionTotals(
      income: Money(_int(primary['income_minor']), currency: currency),
      expenses: Money(_int(primary['expense_minor']), currency: currency),
      net: Money(_int(primary['net_minor']), currency: currency),
      count: _int(primary['count']),
    );
  }

  @override
  Future<Transaction> confirm(String id, {bool confirmed = true}) async =>
      _transactionFrom(
        await client.post('$_path$id/confirm/', {'confirmed': confirmed}),
      );

  Transaction _transactionFrom(Map<String, dynamic> row) {
    final minorUnits = _int(row['amount_minor']);

    return Transaction(
      id: '${row['id']}',
      type: '${row['type']}' == 'income'
          ? TransactionType.income
          : TransactionType.expense,
      amount: Money(minorUnits, currency: _currencyFor('${row['currency']}')),
      categoryId: '${row['category']}',
      categoryLabel: '${row['category_label']}',
      date: _dateFrom(row['date']),
      createdAt: _dateFrom(row['created_at']),
      description: '${row['description'] ?? ''}',
      // Release 2, both additive. A row from a server that predates them
      // reads as confirmed and belongs to no schedule, which is what
      // every row written before Release 2 actually is.
      status: TransactionStatus.of('${row['status'] ?? ''}'),
      scheduleId: row['schedule_id'] == null
          ? null
          : '${row['schedule_id']}',
      // Release 2 Phase G, additive in the same way: a row from a server
      // that predates them carries no merchant and no method, which is
      // the truth about it rather than a gap.
      notes: '${row['notes'] ?? ''}',
      merchant: '${row['merchant'] ?? ''}',
      paymentMethodId: row['payment_method'] == null
          ? null
          : '${row['payment_method']}',
      paymentMethodLabel: row['payment_method_label'] == null
          ? null
          : '${row['payment_method_label']}',
      // Release 2 Phase J, additive in the same way: a row from a server
      // that predates them names no account, which is the truth about it
      // -- it is not in the books and nothing pretends it is.
      financialAccountId: row['financial_account_id'] == null
          ? null
          : '${row['financial_account_id']}',
      counterpartKind: row['counterpart_kind'] == null
          ? null
          : '${row['counterpart_kind']}',
      counterpartId: row['counterpart_id'] == null
          ? null
          : '${row['counterpart_id']}',
      interestMinorUnits: _int(row['interest_minor']),
    );
  }

  /// An id for the wire: the number the server keys on, or zero.
  ///
  /// Zero is the server's *nobody said*, and sending it is how a client
  /// clears an account rather than leaving the old one in place -- the
  /// same reason Phase G sends an empty merchant rather than omitting the
  /// key.
  static int _idOf(String? id) => int.tryParse(id ?? '') ?? 0;

  /// The currency a row is in.
  ///
  /// Looked up in the app's own table first, because that is where the
  /// symbol lives. A code the app has never heard of still has to render:
  /// the server sends `currency_digits` with every row precisely so a
  /// newer currency shows the right number of decimals instead of being
  /// dropped or shown as shillings.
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

  static DateTime _dateFrom(Object? value) =>
      DateTime.tryParse('$value')?.toLocal() ?? DateTime(1970);

  /// Days, newest first, each with the heading the screen draws.
  ///
  /// Presentation, not arithmetic: which rows share a heading and whether
  /// that heading reads "Today". The order comes from the server, and is
  /// preserved rather than re-sorted — a client that re-sorts has quietly
  /// taken over deciding what "newest" means.
  List<TransactionGroup> _group(List<Transaction> rows) {
    final today = now();
    final byDay = <DateTime, List<Transaction>>{};

    for (final row in rows) {
      byDay.putIfAbsent(DateLabels.dayOf(row.date), () => []).add(row);
    }

    return [
      for (final day in byDay.keys)
        TransactionGroup(
          date: day,
          label: labels.groupLabel(day, today),
          transactions: byDay[day]!,
        ),
    ];
  }
}

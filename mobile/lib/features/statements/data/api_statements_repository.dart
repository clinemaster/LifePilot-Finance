import '../../../core/api/api_client.dart';
import '../../../core/money/money.dart';
import '../domain/statement.dart';
import '../domain/statements_repository.dart';

/// Financial statements, from the server.
///
/// ## Translation only, and this is the file where that matters most
///
/// Every figure arrives summed: a section's subtotal, a total, a net, a
/// difference, a percentage. Rule 1 says one financial engine and it is
/// the Python one — so a `+` or a `-` over any `*_minor` value in this
/// file would be the defect that rule exists to prevent, in the module
/// where a reviewer would be least likely to look for it. There is none,
/// and `test/statements/architecture_test.dart` fails the build if one
/// appears.
///
/// That extends to the two figures a client is most tempted by. `net` is
/// **read**, not `totalIncome − totalExpenses`; `percent` is read, not
/// `difference / was`. Deriving either here would put the formula in two
/// places, and the second copy is the one that stops matching §6's rule
/// about a zero baseline.
///
/// ## `currency_digits` travels with every amount
///
/// The same arrangement `api_position_repository` follows and for the
/// same reason: TZS has no subunit and USD has two, so a client that
/// assumed either would render one of them wrong by a factor of a
/// hundred.
class ApiStatementsRepository implements StatementsRepository {
  const ApiStatementsRepository({required this.client});

  final ApiClient client;

  static const String _root = '/statements/';

  @override
  Future<IncomeReport> income(StatementRequest request) async {
    final body = await client.get('${_root}income/', query: _query(request));
    return _incomeFrom(body);
  }

  @override
  Future<PositionReport> position({DateTime? asOf, String? currency}) async {
    final body = await client.get(
      '${_root}position/',
      query: {
        if (asOf != null) 'as_of': _date(asOf),
        'currency': ?currency,
      },
    );
    return _positionFrom(body);
  }

  @override
  Future<ComparativeReport> comparative(
    StatementRequest request, {
    DateTime? againstFrom,
    DateTime? againstTo,
  }) async {
    final body = await client.get(
      '${_root}comparative/',
      query: {
        ..._query(request),
        if (againstFrom != null) 'against_from': _date(againstFrom),
        if (againstTo != null) 'against_to': _date(againstTo),
      },
    );

    return ComparativeReport(
      period: _periodFrom(body['period']),
      against: _periodFrom(body['against']),
      changes: [for (final row in _rows(body['changes'])) _comparisonFrom(row)],
    );
  }

  @override
  Future<List<StatementPosting>> postings(
    int ledgerAccountId, {
    DateTime? from,
    DateTime? to,
  }) async {
    final body = await client.get(
      '${_root}lines/$ledgerAccountId/',
      query: {
        if (from != null) 'from': _date(from),
        if (to != null) 'to': _date(to),
      },
    );

    return [for (final row in _rows(body['results'])) _postingFrom(row)];
  }

  @override
  Future<List<SavedStatement>> saved() async {
    final body = await client.get('${_root}saved/');
    return [for (final row in _rows(body['results'])) _savedFrom(row)];
  }

  @override
  Future<SavedStatement> save({
    required String kind,
    String title = '',
    StatementRequest? request,
    DateTime? asOf,
  }) async {
    final body = await client.post('${_root}saved/', {
      'kind': kind,
      if (title.isNotEmpty) 'title': title,
      if (asOf != null) 'as_of': _date(asOf),
      if (request != null) ...{
        'period': request.period,
        if (request.anchor != null) 'anchor': _date(request.anchor!),
        if (request.from != null) 'from': _date(request.from!),
        if (request.to != null) 'to': _date(request.to!),
        if (request.currency != null) 'currency': request.currency,
      },
    });

    return _savedFrom(body);
  }

  @override
  Future<RestatedStatement> restated(String id) async {
    final body = await client.get('${_root}saved/$id/');
    final kept =
        body['saved'] as Map<String, dynamic>? ?? const <String, dynamic>{};

    return RestatedStatement(
      saved: _savedFrom(kept),
      differs: body['differs'] == true,
      issued: _figuresFrom(kept['figures']),
      current: _figuresFrom(body['now']),
    );
  }

  @override
  Future<void> forget(String id) => client.delete('${_root}saved/$id/');

  // --- the wire ----------------------------------------------------------

  /// A request as query parameters.
  ///
  /// The anchored kinds send `anchor` and the two-edged kinds send `from`
  /// and `to`, which is `periods.resolve`'s own contract. Sending both
  /// would let a picker's leftover state decide the window.
  static Map<String, String?> _query(StatementRequest request) {
    final anchored = StatementPeriods.isAnchored(request.period);

    return {
      'period': request.period,
      if (anchored && request.anchor != null) 'anchor': _date(request.anchor!),
      if (!anchored) ...{
        if (request.from != null) 'from': _date(request.from!),
        if (request.to != null) 'to': _date(request.to!),
      },
      'currency': ?request.currency,
    };
  }

  static IncomeReport _incomeFrom(Map<String, dynamic> body) => IncomeReport(
    period: _periodFrom(body['period']),
    statements: [
      for (final row in _rows(body['statements']))
        IncomeStatement(
          currency: '${row['currency'] ?? ''}',
          income: [for (final one in _rows(row['income'])) _sectionFrom(one)],
          expenses: [
            for (final one in _rows(row['expenses'])) _sectionFrom(one),
          ],
          totalIncome: _moneyFrom(row['total_income']),
          totalExpenses: _moneyFrom(row['total_expenses']),
          net: _moneyFrom(row['net']),
          isSurplus: row['is_surplus'] == true,
        ),
    ],
    notes: _notesFrom(body['disclosures']),
    isReliable: body['is_reliable'] != false,
  );

  static PositionReport _positionFrom(Map<String, dynamic> body) =>
      PositionReport(
        asOf: _dateFrom(body['as_of']),
        statements: [
          for (final row in _rows(body['statements']))
            PositionStatement(
              currency: '${row['currency'] ?? ''}',
              assets: [
                for (final one in _rows(row['assets'])) _sectionFrom(one),
              ],
              liabilities: [
                for (final one in _rows(row['liabilities'])) _sectionFrom(one),
              ],
              totalAssets: _moneyFrom(row['total_assets']),
              totalLiabilities: _moneyFrom(row['total_liabilities']),
              netWorth: _moneyFrom(row['net_worth']),
              balances: row['balances'] == true,
            ),
        ],
        notes: _notesFrom(body['disclosures']),
        isReliable: body['is_reliable'] != false,
      );

  static StatementSection _sectionFrom(Map<String, dynamic> row) =>
      StatementSection(
        key: '${row['key'] ?? ''}',
        label: '${row['label'] ?? ''}',
        total: _moneyFrom(row['total']),
        lines: [
          for (final line in _rows(row['lines']))
            StatementLine(
              key: '${line['key'] ?? ''}',
              label: '${line['label'] ?? ''}',
              amount: _moneyFrom(line['amount']),
              count: _int(line['count']),
              ledgerAccountId: _int(line['ledger_account_id']),
            ),
        ],
      );

  static List<StatementNote> _notesFrom(Object? value) => [
    for (final row in _rows(value))
      StatementNote(
        kind: '${row['kind'] ?? ''}',
        note: '${row['note'] ?? ''}',
        count: _int(row['count']),
        code: '${row['code'] ?? ''}',
      ),
  ];

  static CurrencyComparison _comparisonFrom(Map<String, dynamic> row) {
    final code = '${row['currency'] ?? ''}';
    final digits = _int(row['currency_digits']);

    StatementChange named(String name) => _changeFrom(row[name], code, digits);

    return CurrencyComparison(
      currency: code,
      income: named('income'),
      expenses: named('expenses'),
      net: named('net'),
      assets: named('assets'),
      liabilities: named('liabilities'),
      netWorth: named('net_worth'),
      incomeSections: [
        for (final one in _rows(row['income_sections']))
          _changeFrom(
            one,
            code,
            digits,
            key: '${one['key'] ?? ''}',
            label: '${one['label'] ?? ''}',
          ),
      ],
      expenseSections: [
        for (final one in _rows(row['expense_sections']))
          _changeFrom(
            one,
            code,
            digits,
            key: '${one['key'] ?? ''}',
            label: '${one['label'] ?? ''}',
          ),
      ],
    );
  }

  /// One figure's before and after.
  ///
  /// `percent` is read as it arrives and **stays null when it is null**.
  /// Defaulting it to zero here would undo §6's whole point: *nothing
  /// changed* and *there was nothing to change from* are different
  /// statements, and only one of them is true when the baseline is zero.
  static StatementChange _changeFrom(
    Object? value,
    String code,
    int digits, {
    String key = '',
    String label = '',
  }) {
    final row = value is Map<String, dynamic>
        ? value
        : const <String, dynamic>{};
    final currency = _currencyFor(code, digits);

    return StatementChange(
      was: _moneyFrom(row['was'], fallback: currency),
      now: _moneyFrom(row['now'], fallback: currency),
      difference: _moneyFrom(row['difference'], fallback: currency),
      percent: switch (row['percent']) {
        final double number => number,
        final int number => number.toDouble(),
        _ => null,
      },
      key: key,
      label: label,
    );
  }

  static StatementPosting _postingFrom(Map<String, dynamic> row) {
    final debit = _moneyFrom(row['debit']);
    final credit = _moneyFrom(row['credit']);
    final isDebit = debit.minorUnits != 0;

    return StatementPosting(
      entryId: '${row['entry_id']}',
      entryDate: _dateFrom(row['entry_date']),
      source: '${row['source'] ?? ''}',
      // One of the two is zero, which is what double entry means: a line
      // is a debit or a credit and never both. Picking the non-zero one
      // reads the pair; it does not add it.
      amount: isDebit ? debit : credit,
      isDebit: isDebit,
      memo: '${row['memo'] ?? ''}',
      reference: '${row['reference'] ?? ''}',
    );
  }

  static SavedStatement _savedFrom(Map<String, dynamic> row) => SavedStatement(
    id: '${row['id']}',
    kind: '${row['kind'] ?? ''}',
    title: '${row['title'] ?? ''}',
    periodKind: '${row['period_kind'] ?? ''}',
    periodStart: _optionalDate(row['period_start']),
    periodEnd: _optionalDate(row['period_end']),
    asOf: _optionalDate(row['as_of']),
    currency: '${row['currency'] ?? ''}',
    generatedAt: _dateFrom(row['generated_at']),
  );

  /// The figures a saved statement holds, or a statement's current ones.
  ///
  /// Deliberately untyped past the integers: the server decides which
  /// figures a kind of statement has, and a client that named them would
  /// need rebuilding for a kind added later. A screen shows the pairs.
  static Map<String, Map<String, int>> _figuresFrom(Object? value) {
    final outer = value is Map<String, dynamic>
        ? value
        : const <String, dynamic>{};

    return {
      for (final entry in outer.entries)
        if (entry.value is Map)
          entry.key: {
            for (final figure in (entry.value as Map).entries)
              '${figure.key}': _int(figure.value),
          },
    };
  }

  static StatementPeriod _periodFrom(Object? value) {
    final row = value is Map<String, dynamic>
        ? value
        : const <String, dynamic>{};

    return StatementPeriod(
      kind: '${row['kind'] ?? ''}',
      start: _dateFrom(row['from']),
      end: _dateFrom(row['to']),
    );
  }

  static Money _moneyFrom(Object? value, {Currency? fallback}) {
    final row = value is Map<String, dynamic>
        ? value
        : const <String, dynamic>{};

    return Money(
      _int(row['amount_minor']),
      currency: row['currency'] == null
          ? (fallback ?? Currency.tzs)
          : _currencyFor('${row['currency']}', _int(row['currency_digits'])),
    );
  }

  /// The currency a figure is in.
  ///
  /// The app's own table first, because that is where the symbol lives. A
  /// code this build has never heard of still has to render, and the
  /// server sent `currency_digits` for exactly that.
  ///
  /// **This one keeps its own lookup** where Release 2 Phase L collapsed
  /// thirteen others into `Currency.byCode`, and the difference is the
  /// digit count: `byCode` assumes ISO's modal two for an unknown code,
  /// and this has been *told* the right number by the server. Two is a
  /// guess; `currency_digits` is a fact, and for a currency with no
  /// subunit the guess is wrong by a hundred.
  static Currency _currencyFor(String code, int digits) {
    for (final currency in Currency.supported) {
      if (currency.code == code) return currency;
    }
    if (code.isEmpty) return Currency.tzs;

    return Currency(code: code, symbol: code, decimalDigits: digits);
  }

  static Iterable<Map<String, dynamic>> _rows(Object? value) =>
      (value as List<Object?>? ?? const []).whereType<Map<String, dynamic>>();

  static int _int(Object? value) => switch (value) {
    final int number => number,
    final String text => int.tryParse(text) ?? 0,
    _ => 0,
  };

  static DateTime _dateFrom(Object? value) =>
      DateTime.tryParse('$value') ?? DateTime(1970);

  /// A date the server may send as an **empty string**.
  ///
  /// `saved_statements` stores the parameters of whichever kind it holds,
  /// so an income statement's row has no `as_of` and a position's has no
  /// `period_start`. The absent half is `""`, not null — the column has a
  /// default and Rule 4 forbids changing it — and `DateTime.tryParse('')`
  /// is null, which is the honest reading.
  static DateTime? _optionalDate(Object? value) {
    final text = '${value ?? ''}';
    return text.isEmpty ? null : DateTime.tryParse(text);
  }

  static String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}

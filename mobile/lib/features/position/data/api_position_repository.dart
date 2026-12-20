import '../../../core/api/api_client.dart';
import '../../../core/money/money.dart';
import '../domain/position.dart';
import '../domain/position_repository.dart';

/// A financial position, from the server.
///
/// ## Translation only
///
/// Every figure arrives finished: a balance summed from journal lines,
/// `net_worth_minor`, and `balances` — whether `assets = liabilities +
/// net worth` held for that currency. Nothing here computes one, and a
/// `+` or a `-` over any `*_minor` value in this file would be the
/// defect Rule 1 exists to prevent, in the module where it would be
/// least visible.
///
/// ## `currency_digits` travels with every amount
///
/// TZS has no subunit and USD has two, so a client that assumed either
/// would render one of them wrong by a factor of a hundred. The server
/// sends the digit count beside each figure precisely so a currency this
/// build has never heard of still renders correctly — the arrangement
/// `api_transaction_repository` already follows.
class ApiPositionRepository implements PositionRepository {
  const ApiPositionRepository({required this.client});

  final ApiClient client;

  static const String _root = '/position/';

  @override
  Future<FinancialPosition> position() async {
    final body = await client.get(_root);

    return FinancialPosition(
      totals: [for (final row in _rows(body['totals'])) _totalsFrom(row)],
      accounts: [for (final row in _rows(body['accounts'])) _accountFrom(row)],
      assets: [for (final row in _rows(body['assets'])) _assetFrom(row)],
      liabilities: [
        for (final row in _rows(body['liabilities'])) _liabilityFrom(row),
      ],
      possibleDuplicates: [
        for (final one in (body['possible_duplicates'] as List? ?? const []))
          '$one',
      ],
      isEmpty: body['is_empty'] == true,
    );
  }

  @override
  Future<List<PositionEntry>> history({int offset = 0}) async {
    final body = await client.get(
      '${_root}history/',
      query: {if (offset > 0) 'offset': '$offset'},
    );

    return [for (final row in _rows(body['results'])) _entryFrom(row)];
  }

  @override
  Future<PositionVocabulary> kinds() async {
    final body = await client.get('${_root}kinds/');

    List<PositionKind> group(String key) => [
      for (final row in _rows(body[key]))
        PositionKind(
          id: '${row['id'] ?? ''}',
          label: '${row['label'] ?? row['id'] ?? ''}',
        ),
    ];

    return PositionVocabulary(
      accountTypes: group('account_types'),
      assetCategories: group('asset_categories'),
      liabilityCategories: group('liability_categories'),
    );
  }

  // --- financial accounts -------------------------------------------------

  @override
  Future<List<FinancialAccount>> accounts() async {
    final body = await client.get('${_root}accounts/');

    return [for (final row in _rows(body['results'])) _accountFrom(row)];
  }

  @override
  Future<FinancialAccount> createAccount(AccountDraft draft) async =>
      _accountFrom(await client.post('${_root}accounts/', _accountBody(draft)));

  @override
  Future<FinancialAccount> updateAccount(String id, AccountDraft draft) async =>
      _accountFrom(
        await client.patch('${_root}accounts/$id/', {
          'name': draft.name.trim(),
          'account_type': draft.accountType,
          'institution': draft.institution.trim(),
          'description': draft.description.trim(),
          'opened_on': _date(draft.openedOn),
          // **No balance.** A correction to the description is not a
          // correction to the money, and there is no endpoint that would
          // accept one — see `PositionRepository`.
        }),
      );

  Map<String, Object?> _accountBody(AccountDraft draft) => {
    'name': draft.name.trim(),
    'account_type': draft.accountType,
    'institution': draft.institution.trim(),
    'currency': draft.currency,
    'description': draft.description.trim(),
    'opened_on': _date(draft.openedOn),
    'opening_balance_minor': draft.openingBalanceMinor,
  };

  // --- assets -------------------------------------------------------------

  @override
  Future<List<PositionAsset>> assets() async {
    final body = await client.get('${_root}assets/');

    return [for (final row in _rows(body['results'])) _assetFrom(row)];
  }

  @override
  Future<PositionAsset> createAsset(AssetDraft draft) async =>
      _assetFrom(await client.post('${_root}assets/', {
        'name': draft.name.trim(),
        'category': draft.category,
        'currency': draft.currency,
        'description': draft.description.trim(),
        'value_minor': draft.valueMinor,
        'valued_on': _date(draft.valuedOn),
        if (draft.acquiredOn != null) 'acquired_on': _date(draft.acquiredOn!),
      }));

  @override
  Future<PositionAsset> updateAsset(String id, AssetDraft draft) async =>
      _assetFrom(await client.patch('${_root}assets/$id/', {
        'name': draft.name.trim(),
        'category': draft.category,
        'description': draft.description.trim(),
        if (draft.acquiredOn != null) 'acquired_on': _date(draft.acquiredOn!),
      }));

  @override
  Future<PositionAsset> revalueAsset(
    String id, {
    required int valueMinor,
    required DateTime valuedOn,
    String memo = '',
  }) async => _assetFrom(
    await client.post('${_root}assets/$id/valuation/', {
      'value_minor': valueMinor,
      'valued_on': _date(valuedOn),
      'memo': memo.trim(),
    }),
  );

  // --- liabilities --------------------------------------------------------

  @override
  Future<List<Liability>> liabilities() async {
    final body = await client.get('${_root}liabilities/');

    return [for (final row in _rows(body['results'])) _liabilityFrom(row)];
  }

  @override
  Future<Liability> createLiability(LiabilityDraft draft) async =>
      _liabilityFrom(await client.post('${_root}liabilities/', {
        'name': draft.name.trim(),
        'category': draft.category,
        'lender': draft.lender.trim(),
        'currency': draft.currency,
        'original_minor': draft.originalMinor,
        'outstanding_minor': draft.outstandingMinor,
        'interest_rate_bp': draft.interestRateBasisPoints,
        'repayment': draft.repayment.trim(),
        'description': draft.description.trim(),
        'opened_on': _date(draft.openedOn),
      }));

  @override
  Future<Liability> updateLiability(String id, LiabilityDraft draft) async =>
      _liabilityFrom(await client.patch('${_root}liabilities/$id/', {
        'name': draft.name.trim(),
        'category': draft.category,
        'lender': draft.lender.trim(),
        'original_minor': draft.originalMinor,
        'interest_rate_bp': draft.interestRateBasisPoints,
        'repayment': draft.repayment.trim(),
        'description': draft.description.trim(),
        'opened_on': _date(draft.openedOn),
      }));

  @override
  Future<Liability> adjustLiability(
    String id, {
    required int outstandingMinor,
    required DateTime effectiveOn,
    String memo = '',
  }) async => _liabilityFrom(
    await client.post('${_root}liabilities/$id/adjustment/', {
      'outstanding_minor': outstandingMinor,
      'effective_on': _date(effectiveOn),
      'memo': memo.trim(),
    }),
  );

  // --- opening balances and corrections -----------------------------------

  @override
  Future<void> recordOpeningBalance({
    required String kind,
    required String recordId,
    required int amountMinor,
    required DateTime effectiveOn,
  }) async {
    await client.post('${_root}opening-balance/', {
      'kind': kind,
      'record_id': int.tryParse(recordId) ?? 0,
      'amount_minor': amountMinor,
      'effective_on': _date(effectiveOn),
    });
  }

  @override
  Future<PositionEntry> reverseEntry(String id, {String memo = ''}) async =>
      _entryFrom(
        await client.post('${_root}entries/$id/reversal/', {
          'memo': memo.trim(),
        }),
      );

  // --- supporting documents -----------------------------------------------

  @override
  Future<PositionAsset> attachDocument(String assetId, String documentId) async =>
      _assetFrom(
        await client.post('${_root}assets/$assetId/documents/', {
          'document_id': int.tryParse(documentId) ?? 0,
        }),
      );

  @override
  Future<PositionAsset> detachDocument(String assetId, String documentId) async =>
      _assetFrom(
        await client.deleteJson(
          '${_root}assets/$assetId/documents/',
          query: {'document_id': documentId},
        ),
      );

  // --- turning JSON into objects ------------------------------------------

  static FinancialAccount _accountFrom(Map<String, dynamic> row) =>
      FinancialAccount(
        id: '${row['id']}',
        name: '${row['name'] ?? ''}',
        accountType: '${row['account_type'] ?? AccountTypes.other}',
        institution: '${row['institution'] ?? ''}',
        description: '${row['description'] ?? ''}',
        currentBalance: _moneyFrom(row['current_balance']),
        openedOn: _dateFrom(row['opened_on']),
        isActive: row['is_active'] != false,
      );

  static PositionAsset _assetFrom(Map<String, dynamic> row) => PositionAsset(
    id: '${row['id']}',
    name: '${row['name'] ?? ''}',
    category: '${row['category'] ?? AssetCategories.other}',
    description: '${row['description'] ?? ''}',
    value: _moneyFrom(row['value']),
    valuedOn: _dateFrom(row['valued_on']),
    acquiredOn: row['acquired_on'] == null ? null : _dateFrom(row['acquired_on']),
    isActive: row['is_active'] != false,
    documentIds: [
      for (final one in (row['document_ids'] as List? ?? const [])) '$one',
    ],
  );

  static Liability _liabilityFrom(Map<String, dynamic> row) => Liability(
    id: '${row['id']}',
    name: '${row['name'] ?? ''}',
    category: '${row['category'] ?? LiabilityCategories.other}',
    lender: '${row['lender'] ?? ''}',
    description: '${row['description'] ?? ''}',
    repayment: '${row['repayment'] ?? ''}',
    interestRateBasisPoints: _int(row['interest_rate_bp']),
    original: _moneyFrom(row['original']),
    outstanding: _moneyFrom(row['outstanding']),
    openedOn: _dateFrom(row['opened_on']),
    isActive: row['is_active'] != false,
  );

  static PositionTotals _totalsFrom(Map<String, dynamic> row) {
    final currency = _currencyFor(
      '${row['currency'] ?? ''}',
      _int(row['currency_digits']),
    );

    return PositionTotals(
      assets: Money(_int(row['assets_minor']), currency: currency),
      liabilities: Money(_int(row['liabilities_minor']), currency: currency),
      netWorth: Money(_int(row['net_worth_minor']), currency: currency),
      balances: row['balances'] == true,
    );
  }

  static PositionEntry _entryFrom(Map<String, dynamic> row) {
    final currency = _currencyFor(
      '${row['currency'] ?? ''}',
      _int(row['currency_digits']),
    );

    return PositionEntry(
      id: '${row['id']}',
      entryDate: _dateFrom(row['entry_date']),
      source: '${row['source'] ?? ''}',
      memo: '${row['memo'] ?? ''}',
      reference: '${row['reference'] ?? ''}',
      reversesId: row['reverses_id'] == null ? null : '${row['reverses_id']}',
      lines: [
        for (final line in _rows(row['lines']))
          PositionLine(
            ledgerAccountName: '${line['ledger_account_name'] ?? ''}',
            classification: '${line['classification'] ?? ''}',
            debit: Money(_int(line['debit_minor']), currency: currency),
            credit: Money(_int(line['credit_minor']), currency: currency),
            memo: '${line['memo'] ?? ''}',
          ),
      ],
    );
  }

  /// An amount as the server sends it: an integer, a code and its digits.
  static Money _moneyFrom(Object? value) {
    final row = value is Map<String, dynamic> ? value : const <String, dynamic>{};

    return Money(
      _int(row['amount_minor']),
      currency: _currencyFor(
        '${row['currency'] ?? ''}',
        _int(row['currency_digits']),
      ),
    );
  }

  /// The currency a figure is in.
  ///
  /// The app's own table first, because that is where the symbol lives. A
  /// code this build has never heard of still has to render, and the
  /// server sent `currency_digits` for exactly that: it gets a currency
  /// with the right number of decimals and its own code as the symbol,
  /// rather than being silently shown as shillings.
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

  static String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}

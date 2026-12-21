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
  Future<FinancialPosition> position({DateTime? asOf, String? currency}) async {
    final body = await client.get(
      _root,
      query: {
        if (asOf != null) 'as_of': _date(asOf),
        'currency': ?currency,
      },
    );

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
      // Release 2 Phase J. Null when the reading is of today, which is
      // what a client that sent no `as_of` asked for -- so a screen can
      // tell a historical answer from a current one without keeping track
      // of what it asked.
      asOf: body['as_of'] == null ? null : _dateFrom(body['as_of']),
      openedAfter: [
        for (final one in (body['opened_after'] as List? ?? const [])) '$one',
      ],
      // The conversion keys are **absent** unless a reporting currency
      // was asked for, rather than present as nulls -- so a client that
      // did not ask has nothing to ignore, and one that did can tell *no
      // rate on record* from *not requested*.
      reportingCurrency: body['reporting_currency'] == null
          ? null
          : '${body['reporting_currency']}',
      converted: [
        for (final row in _rows(body['converted'])) _convertedFrom(row),
      ],
      combined: body['combined'] == null
          ? null
          : _combinedFrom(body['combined'] as Map<String, dynamic>),
      unconvertible: [
        for (final row in _rows(body['unconvertible']))
          CurrencyPair(
            from: '${row['from_currency'] ?? ''}',
            to: '${row['to_currency'] ?? ''}',
          ),
      ],
    );
  }

  @override
  Future<PositionReconciliation> reconcile({DateTime? asOf}) async {
    final body = await client.get(
      '${_root}reconcile/',
      query: {if (asOf != null) 'as_of': _date(asOf)},
    );

    final checked = body['checked'] as Map<String, dynamic>? ?? const {};

    return PositionReconciliation(
      isReconciled: body['is_reconciled'] == true,
      asOf: body['as_of'] == null ? null : _dateFrom(body['as_of']),
      entriesChecked: _int(checked['entries']),
      ledgerAccountsChecked: _int(checked['ledger_accounts']),
      currenciesChecked: _int(checked['currencies']),
      totals: [for (final row in _rows(body['totals'])) _totalsFrom(row)],
      unbalancedEntries: [
        for (final row in _rows(body['unbalanced_entries']))
          '${row['entry_id']}',
      ],
      orphanedLines: [
        for (final row in _rows(body['orphaned_lines'])) '${row['entry_id']}',
      ],
      unpostedTransactions: [
        for (final row in _rows(body['unposted_transactions']))
          UnpostedTransaction(
            transactionId: '${row['transaction_id']}',
            date: _dateFrom(row['date']),
            // The server sends the **signed** amount, so a screen can
            // show which way the money went without guessing. No
            // currency travels with it -- a reconciliation names rows
            // rather than totalling them -- so the reading currency is
            // the one the position is in.
            amount: Money(_int(row['amount_minor'])),
            description: '${row['description'] ?? ''}',
          ),
      ],
      doubledTransactions: [
        for (final row in _rows(body['doubled_transactions']))
          '${row['transaction_id']}',
      ],
      currenciesOutOfBalance: [
        for (final one in
            (body['currencies_out_of_balance'] as List? ?? const []))
          '$one',
      ],
    );
  }

  // --- exchange rates -----------------------------------------------------

  @override
  Future<List<ExchangeRate>> rates() async {
    final body = await client.get('${_root}rates/');
    return [for (final row in _rows(body['results'])) _rateFrom(row)];
  }

  @override
  Future<ExchangeRate> recordRate(RateDraft draft) async {
    final body = await client.post('${_root}rates/', {
      'source': draft.source,
      'target': draft.target,
      'from_minor': draft.fromMinor,
      'to_minor': draft.toMinor,
      'effective_on': _date(draft.effectiveOn),
      'note': draft.note.trim(),
    });
    return _rateFrom(body);
  }

  @override
  Future<ExchangeResult> exchangeCurrency(ExchangeDraft draft) async {
    final body = await client.post('${_root}exchange/', {
      'from_account_id': int.tryParse(draft.fromAccountId) ?? 0,
      'to_account_id': int.tryParse(draft.toAccountId) ?? 0,
      'from_minor': draft.fromMinor,
      'to_minor': draft.toMinor,
      'effective_on': _date(draft.effectiveOn),
      if (draft.feeMinor > 0) 'fee_minor': draft.feeMinor,
      if (draft.feeCategory.isNotEmpty) 'fee_category': draft.feeCategory,
      if (draft.memo.trim().isNotEmpty) 'memo': draft.memo.trim(),
    });

    return ExchangeResult(
      group: '${body['exchange_of']}',
      fromEntryId: '${body['from_entry_id']}',
      toEntryId: '${body['to_entry_id']}',
      // Null rather than "null": the server sends null where no fee was
      // charged, and interpolating that would give a client the string.
      feeEntryId: body['fee_entry_id'] == null
          ? null
          : '${body['fee_entry_id']}',
      fromCurrency: '${body['from_currency'] ?? ''}',
      toCurrency: '${body['to_currency'] ?? ''}',
      fromMinor: _int(body['from_minor']),
      toMinor: _int(body['to_minor']),
      feeMinor: _int(body['fee_minor']),
    );
  }

  @override
  Future<void> forgetRate(String id) => client.delete('${_root}rates/$id/');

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

  static ConvertedTotals _convertedFrom(Map<String, dynamic> row) {
    final currency = _currencyFor(
      '${row['currency'] ?? ''}',
      _int(row['currency_digits']),
    );
    final rate = row['rate'] as Map<String, dynamic>?;

    return ConvertedTotals(
      fromCurrency: '${row['from_currency'] ?? ''}',
      assets: Money(_int(row['assets_minor']), currency: currency),
      liabilities: Money(_int(row['liabilities_minor']), currency: currency),
      netWorth: Money(_int(row['net_worth_minor']), currency: currency),
      // Null when nothing was converted, because the figures were
      // already in the reporting currency. A reader has to be able to
      // tell that from a conversion.
      rate: rate == null
          ? null
          : AppliedRate(
              fromMinor: _int(rate['from_minor']),
              toMinor: _int(rate['to_minor']),
              effectiveOn: _dateFrom(rate['effective_on']),
            ),
    );
  }

  static PositionTotals _combinedFrom(Map<String, dynamic> row) {
    final currency = _currencyFor(
      '${row['currency'] ?? ''}',
      _int(row['currency_digits']),
    );

    return PositionTotals(
      assets: Money(_int(row['assets_minor']), currency: currency),
      liabilities: Money(_int(row['liabilities_minor']), currency: currency),
      netWorth: Money(_int(row['net_worth_minor']), currency: currency),
      // A combined total is a sum of figures that each balanced; the
      // server does not send a `balances` for it and inventing a false
      // one would be worse than the true one.
      balances: true,
    );
  }

  static ExchangeRate _rateFrom(Map<String, dynamic> row) => ExchangeRate(
    id: '${row['id']}',
    source: _currencyFor('${row['source'] ?? ''}', _int(row['source_digits'])),
    target: _currencyFor('${row['target'] ?? ''}', _int(row['target_digits'])),
    fromMinor: _int(row['from_minor']),
    toMinor: _int(row['to_minor']),
    effectiveOn: _dateFrom(row['effective_on']),
    note: '${row['note'] ?? ''}',
  );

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
  ///
  /// This file had that right before the rest of the app did. Release 2
  /// Phase L found thirteen other lookups that fell back to
  /// `Currency.tzs` and collapsed them into `Currency.byCode`; this one
  /// **keeps its own**, because `byCode` assumes ISO's modal two digits
  /// for a code it does not know and this has been told the real number.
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

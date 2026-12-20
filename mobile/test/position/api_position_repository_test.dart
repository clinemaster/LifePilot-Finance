import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/api/api_client.dart';
import 'package:lifepilot_finance/features/position/data/api_position_repository.dart';
import 'package:lifepilot_finance/features/position/domain/position.dart';

import '../api/fake_backend.dart';

/// What the app believes the position endpoints send.
///
/// These fixtures are the app's idea of the wire, and on their own they
/// are only that: accurate when written and tied to nothing.
/// `tests/test_app_contract.py` builds the **real** payloads through the
/// API and fails if a key or a type here is not one the server sends —
/// which is what keeps a rename from leaving every test in this file
/// passing while a screen reads `null`.

Map<String, Object?> wireMoney({
  int amount = 450000,
  String currency = 'TZS',
  int currencyDigits = 0,
}) => {
  'amount_minor': amount,
  'currency': currency,
  'currency_digits': currencyDigits,
};

Map<String, Object?> wirePositionAccount({
  int id = 1,
  String name = 'CRDB current',
  String accountType = 'bank',
  String institution = 'CRDB Bank',
  String description = '',
  String openedOn = '2026-01-15',
  bool isActive = true,
  int balance = 450000,
}) => {
  'id': id,
  'name': name,
  'account_type': accountType,
  'institution': institution,
  'description': description,
  'opened_on': openedOn,
  'is_active': isActive,
  'current_balance': wireMoney(amount: balance),
  'created_at': '2026-01-15T08:00:00Z',
  'updated_at': '2026-01-15T08:00:00Z',
};

Map<String, Object?> wirePositionAsset({
  int id = 3,
  String name = 'Plot, Mbezi Beach',
  String category = 'land',
  String description = 'Half an acre',
  String? acquiredOn = '2020-05-02',
  String valuedOn = '2026-10-20',
  bool isActive = true,
  int value = 28000000,
  List<Object?> documentIds = const [],
}) => {
  'id': id,
  'name': name,
  'category': category,
  'description': description,
  'acquired_on': acquiredOn,
  'valued_on': valuedOn,
  'is_active': isActive,
  'value': wireMoney(amount: value),
  'document_ids': documentIds,
  'created_at': '2026-10-20T08:00:00Z',
  'updated_at': '2026-10-20T08:00:00Z',
};

Map<String, Object?> wirePositionLiability({
  int id = 5,
  String name = 'NMB home loan',
  String category = 'mortgage',
  String lender = 'NMB Bank',
  String description = '',
  String repayment = '240,000 on the 5th',
  int rateBasisPoints = 1550,
  int original = 40000000,
  int outstanding = 11800000,
  String openedOn = '2022-01-05',
  bool isActive = true,
}) => {
  'id': id,
  'name': name,
  'category': category,
  'lender': lender,
  'description': description,
  'repayment': repayment,
  'interest_rate_bp': rateBasisPoints,
  'original': wireMoney(amount: original),
  'outstanding': wireMoney(amount: outstanding),
  'opened_on': openedOn,
  'is_active': isActive,
  'created_at': '2022-01-05T08:00:00Z',
  'updated_at': '2022-01-05T08:00:00Z',
};

Map<String, Object?> wirePositionTotals({
  String currency = 'TZS',
  int currencyDigits = 0,
  int assets = 38825000,
  int liabilities = 11800000,
  int netWorth = 27025000,
  bool balances = true,
}) => {
  'currency': currency,
  'currency_digits': currencyDigits,
  'assets_minor': assets,
  'liabilities_minor': liabilities,
  'net_worth_minor': netWorth,
  'balances': balances,
};

Map<String, Object?> wireFinancialPosition({
  List<Object?>? totals,
  List<Object?>? accounts,
  List<Object?>? assets,
  List<Object?>? liabilities,
  List<Object?> possibleDuplicates = const [],
  bool isEmpty = false,
  String? asOf,
  List<Object?> openedAfter = const [],
}) => {
  'totals': totals ?? [wirePositionTotals()],
  'accounts': accounts ?? [wirePositionAccount()],
  'assets': assets ?? [wirePositionAsset()],
  'liabilities': liabilities ?? [wirePositionLiability()],
  'possible_duplicates': possibleDuplicates,
  'is_empty': isEmpty,
  // Release 2 Phase J. Null for a reading of today, and the ids of
  // records that did not exist yet when it is not — the disclosure §6
  // asks for rather than a shorter list that looks complete.
  //
  // Named here rather than left out, because
  // `tests/test_app_contract.py` reported them as fields the server
  // sends and this fixture does not describe: additive is allowed, and
  // uncompared is the thing to avoid.
  //
  // No apostrophe anywhere in this comment, deliberately: the fixture
  // reader in that gate scans a block character by character and takes a
  // lone quote as the start of a Dart string, so a possessive here makes
  // it read past the end of the map and fail with `substring not found`.
  // Measured, not guessed — it did.
  'as_of': asOf,
  'opened_after': openedAfter,
};

Map<String, Object?> wirePositionLine({
  int ledgerAccountId = 11,
  String ledgerAccountName = 'CRDB current',
  String classification = 'asset',
  int debit = 450000,
  int credit = 0,
  String memo = '',
}) => {
  'ledger_account_id': ledgerAccountId,
  'ledger_account_name': ledgerAccountName,
  'classification': classification,
  'debit_minor': debit,
  'credit_minor': credit,
  'memo': memo,
};

Map<String, Object?> wirePositionEntry({
  int id = 100,
  String entryDate = '2026-01-15',
  String currency = 'TZS',
  int currencyDigits = 0,
  String source = 'opening',
  String reference = 'account:1',
  String memo = 'CRDB current',
  int? reversesId,
  List<Object?>? lines,
}) => {
  'id': id,
  'entry_date': entryDate,
  'currency': currency,
  'currency_digits': currencyDigits,
  'source': source,
  'reference': reference,
  'memo': memo,
  'reverses_id': reversesId,
  'posted_at': '2026-01-15T08:00:00Z',
  'lines':
      lines ??
      [
        wirePositionLine(),
        wirePositionLine(
          ledgerAccountId: 12,
          ledgerAccountName: 'Opening balances',
          classification: 'equity',
          debit: 0,
          credit: 450000,
        ),
      ],
};

Map<String, Object?> wirePositionHistory({List<Object?>? results}) => {
  'count': (results ?? [wirePositionEntry()]).length,
  'total_count': (results ?? [wirePositionEntry()]).length,
  'next_offset': null,
  'results': results ?? [wirePositionEntry()],
};

Map<String, Object?> wirePositionKinds() => {
  'account_types': [
    {'id': 'bank', 'label': 'Bank account'},
  ],
  'asset_categories': [
    {'id': 'land', 'label': 'Land'},
  ],
  'liability_categories': [
    {'id': 'mortgage', 'label': 'Mortgage'},
  ],
};

ApiPositionRepository repositoryOver(FakeBackend backend) =>
    ApiPositionRepository(client: backend.apiClient());

void main() {
  group('reading the position', () {
    test('takes every figure as it was computed', () async {
      final backend = FakeBackend()
        ..endpoint('position/', wireFinancialPosition());

      final found = await repositoryOver(backend).position();
      final totals = found.totals.single;

      // Rule 1: nothing here works a figure out. `net_worth_minor` is the
      // server's answer and the app's job is to render it.
      expect(totals.assets.minorUnits, 38825000);
      expect(totals.liabilities.minorUnits, 11800000);
      expect(totals.netWorth.minorUnits, 27025000);
      expect(totals.balances, isTrue);
      expect(found.accounts.single.name, 'CRDB current');
      expect(found.assets.single.value.minorUnits, 28000000);
      expect(found.liabilities.single.outstanding.minorUnits, 11800000);
    });

    test('keeps each currency apart, with its own digits', () async {
      final backend = FakeBackend()
        ..endpoint(
          'position/',
          wireFinancialPosition(
            totals: [
              wirePositionTotals(),
              wirePositionTotals(
                currency: 'USD',
                currencyDigits: 2,
                assets: 120000,
                liabilities: 0,
                netWorth: 120000,
              ),
            ],
          ),
        );

      final found = await repositoryOver(backend).position();

      expect(found.totals.map((row) => row.currency), ['TZS', 'USD']);
      expect(found.totals.last.netWorth.currency.decimalDigits, 2);
    });

    test('renders a currency this build has never heard of', () async {
      final backend = FakeBackend()
        ..endpoint(
          'position/',
          wireFinancialPosition(
            totals: [
              wirePositionTotals(currency: 'KES', currencyDigits: 2),
            ],
            accounts: const [],
            assets: const [],
            liabilities: const [],
          ),
        );

      final found = await repositoryOver(backend).position();

      // `currency_digits` travels with the figure for exactly this: a
      // code the app's own table lacks still renders with the right
      // number of decimals rather than being shown as shillings.
      expect(found.totals.single.currency, 'KES');
      expect(found.totals.single.netWorth.currency.decimalDigits, 2);
    });

    test('reports a record that may already be an account', () async {
      final backend = FakeBackend()
        ..endpoint(
          'position/',
          wireFinancialPosition(possibleDuplicates: [3]),
        );

      final found = await repositoryOver(backend).position();

      expect(found.possibleDuplicates, ['3']);
    });

    test('an empty position says so rather than being inferred', () async {
      final backend = FakeBackend()
        ..endpoint(
          'position/',
          wireFinancialPosition(
            totals: const [],
            accounts: const [],
            assets: const [],
            liabilities: const [],
            isEmpty: true,
          ),
        );

      expect((await repositoryOver(backend).position()).isEmpty, isTrue);
    });
  });

  group('reading the history', () {
    test('reads both sides of an entry', () async {
      final backend = FakeBackend()
        ..endpoint('position/history/', wirePositionHistory());

      final entry = (await repositoryOver(backend).history()).single;

      expect(entry.source, EntrySources.opening);
      expect(entry.reference, 'account:1');
      expect(entry.lines, hasLength(2));
      expect(entry.lines.first.isDebit, isTrue);
      expect(entry.lines.last.classification, 'equity');
      // Worded by the edge, because the stored name of a system account
      // is its key — see `_line_name` in `backend/api/positions.py`.
      expect(entry.lines.last.ledgerAccountName, 'Opening balances');
    });

    test('a reversal names the entry it undoes and offers no undo', () async {
      final backend = FakeBackend()
        ..endpoint(
          'position/history/',
          wirePositionHistory(
            results: [
              wirePositionEntry(id: 101, source: 'reversal', reversesId: 100),
            ],
          ),
        );

      final entry = (await repositoryOver(backend).history()).single;

      expect(entry.reversesId, '100');
      expect(entry.canBeReversed, isFalse);
    });

    test('asks for the next page by offset, and not at all for the first',
        () async {
      final backend = FakeBackend()
        ..endpoint('position/history/', wirePositionHistory());
      final repository = repositoryOver(backend);

      await repository.history();
      expect(
        backend.requestsTo('position/history').last.url.queryParameters,
        isEmpty,
      );

      await repository.history(offset: 50);
      expect(
        backend.requestsTo('position/history').last.url.queryParameters['offset'],
        '50',
      );
    });
  });

  group('writing a record', () {
    test('an account goes as minor units and a date', () async {
      final backend = FakeBackend()..write(wirePositionAccount());

      await repositoryOver(backend).createAccount(
        AccountDraft(
          name: '  NBC savings  ',
          accountType: AccountTypes.savings,
          institution: 'NBC',
          description: 'school fees',
          currency: 'TZS',
          openedOn: DateTime(2026, 3, 4, 17, 45),
          openingBalanceMinor: 450000,
        ),
      );

      final sent = backend.lastWriteBody;

      expect(sent['name'], 'NBC savings');
      expect(sent['account_type'], 'savings');
      expect(sent['opening_balance_minor'], 450000);
      // A **date**, not a timestamp: the hour a form happened to leave on
      // a `DateTime` is not part of when somebody opened an account, and
      // a server comparing it against today would refuse every record
      // saved after midnight.
      expect(sent['opened_on'], '2026-03-04');
    });

    test('an asset carries its valuation date and its acquisition', () async {
      final backend = FakeBackend()..write(wirePositionAsset());

      await repositoryOver(backend).createAsset(
        AssetDraft(
          name: 'Toyota Noah',
          category: AssetCategories.vehicle,
          description: '',
          currency: 'TZS',
          valuedOn: DateTime(2026, 10, 20),
          acquiredOn: DateTime(2024, 7, 1),
          valueMinor: 9500000,
        ),
      );

      final sent = backend.lastWriteBody;

      expect(sent['category'], 'vehicle');
      expect(sent['valued_on'], '2026-10-20');
      expect(sent['acquired_on'], '2024-07-01');
      expect(sent['value_minor'], 9500000);
    });

    test('a debt sends its rate as basis points', () async {
      final backend = FakeBackend()..write(wirePositionLiability());

      await repositoryOver(backend).createLiability(
        LiabilityDraft(
          name: 'NMB home loan',
          category: LiabilityCategories.mortgage,
          lender: 'NMB Bank',
          description: '',
          repayment: '240,000 on the 5th',
          currency: 'TZS',
          openedOn: DateTime(2022, 1, 5),
          originalMinor: 40000000,
          outstandingMinor: 11800000,
          interestRateBasisPoints: 1550,
        ),
      );

      final sent = backend.lastWriteBody;

      // Not 15.5. A rate is the one figure on a loan that would have
      // reintroduced a float, and the server stores the integer.
      expect(sent['interest_rate_bp'], 1550);
      expect(sent['outstanding_minor'], 11800000);
      expect(sent['original_minor'], 40000000);
    });

    test('an edit sends no amount at all', () async {
      final backend = FakeBackend()..write(wirePositionAccount());

      await repositoryOver(backend).updateAccount(
        '1',
        AccountDraft(
          name: 'CRDB current',
          accountType: AccountTypes.bank,
          institution: 'CRDB Bank',
          description: 'corrected',
          currency: 'TZS',
          openedOn: DateTime(2026, 1, 15),
          openingBalanceMinor: 999999,
        ),
      );

      final sent = backend.lastWriteBody;

      // §7's auditable process, enforced where it would be easiest to
      // break: a correction to the description must not be able to carry
      // a balance with it, even when the draft happens to hold one.
      expect(sent.containsKey('opening_balance_minor'), isFalse);
      expect(sent.containsKey('current_balance'), isFalse);
      expect(sent['description'], 'corrected');
    });
  });

  group('restating a figure', () {
    test('a valuation posts to its own endpoint with a date', () async {
      final backend = FakeBackend()..write(wirePositionAsset(value: 31000000));

      await repositoryOver(backend).revalueAsset(
        '3',
        valueMinor: 31000000,
        valuedOn: DateTime(2026, 12, 1),
        memo: 'valuer visited',
      );

      final sent = backend.lastWriteBody;

      expect(backend.lastWrite.url.path, endsWith('/position/assets/3/valuation/'));
      expect(sent['value_minor'], 31000000);
      expect(sent['valued_on'], '2026-12-01');
      expect(sent['memo'], 'valuer visited');
    });

    test('an adjustment does the same for what is left to pay', () async {
      final backend = FakeBackend()
        ..write(wirePositionLiability(outstanding: 11000000));

      final updated = await repositoryOver(backend).adjustLiability(
        '5',
        outstandingMinor: 11000000,
        effectiveOn: DateTime(2026, 12, 1),
      );

      expect(
        backend.lastWrite.url.path,
        endsWith('/position/liabilities/5/adjustment/'),
      );
      expect(backend.lastWriteBody['outstanding_minor'], 11000000);
      expect(updated.outstanding.minorUnits, 11000000);
    });

    test('an opening balance names the record it belongs to', () async {
      final backend = FakeBackend()..write(wirePositionAccount());

      await repositoryOver(backend).recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '1',
        amountMinor: 250000,
        effectiveOn: DateTime(2026, 1, 15),
      );

      final sent = backend.lastWriteBody;

      expect(sent['kind'], 'account');
      expect(sent['record_id'], 1);
      expect(sent['amount_minor'], 250000);
      expect(sent['effective_on'], '2026-01-15');
    });

    test('a reversal is a post, not a delete', () async {
      final backend = FakeBackend()
        ..write(wirePositionEntry(id: 101, source: 'reversal', reversesId: 100));

      final reversal = await repositoryOver(backend).reverseEntry('100');

      // Undoing is a second entry. Nothing in this feature deletes a
      // posting, which is what makes the history an audit history.
      expect(backend.lastWrite.method, 'POST');
      expect(reversal.reversesId, '100');
    });
  });

  group('the vocabulary', () {
    test('comes from the server so a newer one can offer more', () async {
      final backend = FakeBackend()
        ..endpoint('position/kinds/', wirePositionKinds());

      final kinds = await repositoryOver(backend).kinds();

      expect(kinds.accountTypes.single.id, 'bank');
      expect(kinds.accountTypes.single.label, 'Bank account');
      expect(kinds.assetCategories.single.id, 'land');
      expect(kinds.liabilityCategories.single.id, 'mortgage');
    });
  });

  group('attaching a scan', () {
    test('sends the document id as a number', () async {
      final backend = FakeBackend()
        ..write(wirePositionAsset(documentIds: [7]));

      final updated = await repositoryOver(backend).attachDocument('3', '7');

      expect(backend.lastWriteBody['document_id'], 7);
      expect(updated.documentIds, ['7']);
    });
  });

  group('when the server refuses', () {
    test('a refusal arrives as one, with its field', () async {
      final backend = FakeBackend()
        ..write({
          'detail': 'Give this a name you will recognise.',
          'code': 'position.name.missing',
          'name': ['Give this a name you will recognise.'],
        }, status: 400);

      await expectLater(
        repositoryOver(backend).createAccount(
          AccountDraft(
            name: '',
            accountType: AccountTypes.bank,
            currency: 'TZS',
            openedOn: DateTime(2026, 1, 15),
          ),
        ),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('an unreachable server is not an empty position', () async {
      final backend = FakeBackend.unreachable();

      // The distinction every list in this app depends on: nothing to
      // show and could not ask are different screens.
      await expectLater(
        repositoryOver(backend).position(),
        throwsA(isA<ApiUnreachable>()),
      );
    });
  });
}

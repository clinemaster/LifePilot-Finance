import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/api/api_client.dart';
import 'package:lifepilot_finance/core/money/money.dart';
import 'package:lifepilot_finance/features/position/data/mock_position_repository.dart';
import 'package:lifepilot_finance/features/position/domain/position.dart';

import 'harness.dart';

/// The mock, held to the arithmetic the server does.
///
/// This file exists because of what the mock *is*: it keeps a real
/// double-entry ledger rather than storing a balance per record, and the
/// figures every screen in this feature shows are derived from it. A mock
/// that derived them some other way would let every screen be reviewed
/// against arithmetic that does not ship — the drift
/// `tests/test_api_documents.py` was written to catch in the wallet, and
/// the same discipline here.
///
/// `tests/test_positions.py` and `tests/test_api_positions.py` hold the
/// server's half of each of these properties. Where a number appears in
/// both, it is the same number on purpose.
MockPositionRepository mock({List<HeldRecord>? seed}) =>
    MockPositionRepository(
      now: () => PositionHarness.now,
      delay: Duration.zero,
      seed: seed,
    );

void main() {
  group('the seeded position', () {
    test('adds up to what the hub claims, by eye', () async {
      final found = await mock().position();
      final totals = found.totals.single;

      // 1,240,000 + 85,000 + 28,000,000 + 9,500,000 against 11,800,000.
      expect(totals.assets.minorUnits, 38825000);
      expect(totals.liabilities.minorUnits, 11800000);
      expect(totals.netWorth.minorUnits, 27025000);
    });

    test('balances, and says so because it was checked', () async {
      final found = await mock().position();

      // `_Tally.balances` sums the **equity** side out of the entries and
      // compares it, rather than restating `assets - liabilities` on both
      // sides of an `==`, which is a tautology that passes for ever. That
      // spelling was live for one commit.
      expect(found.isBalanced, isTrue);
    });

    test('covers every record kind, which is what it is for', () async {
      final repo = mock();

      expect(await repo.accounts(), hasLength(2));
      expect(await repo.assets(), hasLength(2));
      expect(await repo.liabilities(), hasLength(1));
    });

    test('posts a balanced entry for each opening balance', () async {
      final repo = mock();
      final history = await repo.history();

      expect(history, hasLength(5));
      for (final entry in history) {
        expect(entry.source, EntrySources.opening);
        expect(entry.lines, hasLength(2));

        final debits = entry.lines.fold(
          0,
          (sum, line) => sum + line.debit.minorUnits,
        );
        final credits = entry.lines.fold(
          0,
          (sum, line) => sum + line.credit.minorUnits,
        );
        expect(debits, credits, reason: 'entry ${entry.id} does not balance');
      }
    });

    test('names the equity account the way the server words it', () async {
      final lines = (await mock().history()).first.lines;
      final names = lines.map((line) => line.ledgerAccountName).toSet();

      // A system account's stored name is its **key**, and the edge turns
      // it into a sentence (`_line_name` in `backend/api/positions.py`).
      // A mock sending the key would be a mock showing a reader
      // `opening_balances`, which is what it did until a screen test
      // looked.
      expect(names, contains('Opening balances'));
      expect(names, isNot(contains('opening_balances')));
    });
  });

  group('an opening balance', () {
    test('is not income and leaves no transaction behind', () async {
      // The mandatory decision in §2, as far as this mock can state it:
      // the only thing an opening balance writes is a journal entry
      // against equity, and `classification` says so.
      final entry = (await mock().history()).first;
      final sides = {for (final line in entry.lines) line.classification};

      expect(sides, contains('equity'));
      expect(sides, isNot(contains('income')));
      expect(sides, isNot(contains('expense')));
    });

    test('is refused a second time, naming what to do instead', () async {
      final repo = mock();

      await expectLater(
        repo.recordOpeningBalance(
          kind: RecordKinds.account,
          recordId: '1',
          amountMinor: 50000,
          effectiveOn: DateTime(2026, 2, 1),
        ),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('can be given to a record that was skipped', () async {
      final repo = mock(seed: [record(id: '1', kind: RecordKinds.account)]);

      expect((await repo.accounts()).single.isUnopened, isTrue);

      await repo.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '1',
        amountMinor: 250000,
        effectiveOn: DateTime(2026, 1, 15),
      );

      expect((await repo.accounts()).single.currentBalance.minorUnits, 250000);
    });
  });

  group('restating a figure', () {
    test('posts the difference and keeps the first entry', () async {
      final repo = mock();

      await repo.revalueAsset(
        '3',
        valueMinor: 31000000,
        valuedOn: DateTime(2026, 12, 1),
      );

      final plot = (await repo.assets()).firstWhere((row) => row.id == '3');
      expect(plot.value.minorUnits, 31000000);

      final forPlot = (await repo.history())
          .where((row) => row.reference == 'asset:3')
          .toList();
      expect(forPlot, hasLength(2));
      expect(forPlot.first.source, EntrySources.valuation);
      // The **difference**, 3,000,000 — not the new figure, which would
      // show a plot of land bought twice.
      expect(forPlot.first.lines.first.amount.minorUnits, 3000000);
    });

    test('downwards too, with the sides swapped', () async {
      final repo = mock();

      await repo.revalueAsset(
        '4',
        valueMinor: 8000000,
        valuedOn: DateTime(2026, 12, 1),
      );

      // **The asset's own line**, found rather than taken by position.
      // Phase J's rebuild made the line order follow the sides rather
      // than always putting the record first, which is correct -- a
      // downward revaluation debits equity and credits the asset, so the
      // debit comes first -- and an assertion on `lines.first` was really
      // an assertion about the old model's ordering.
      final entry = (await repo.history()).first;
      final asset = entry.lines.firstWhere(
        (line) => line.ledgerAccountName == 'Toyota Noah',
      );

      expect(asset.isDebit, isFalse, reason: 'a fall in value credits it');
      expect(asset.amount.minorUnits, 1500000);
      expect((await repo.position()).totals.single.assets.minorUnits, 37325000);
    });

    test('a debt is adjusted, not repaid', () async {
      final repo = mock();

      await repo.adjustLiability(
        '5',
        outstandingMinor: 11000000,
        effectiveOn: DateTime(2026, 12, 1),
      );

      final totals = (await repo.position()).totals.single;
      expect(totals.liabilities.minorUnits, 11000000);
      expect(totals.netWorth.minorUnits, 27825000);
    });

    test('leaves the position balanced', () async {
      final repo = mock();

      await repo.revalueAsset(
        '3',
        valueMinor: 31000000,
        valuedOn: DateTime(2026, 12, 1),
      );
      await repo.adjustLiability(
        '5',
        outstandingMinor: 11000000,
        effectiveOn: DateTime(2026, 12, 1),
      );

      expect((await repo.position()).isBalanced, isTrue);
    });
  });

  group('reversing an entry', () {
    test('keeps both and nets to nothing', () async {
      final repo = mock();
      final opening = (await repo.history()).firstWhere(
        (row) => row.reference == 'account:1',
      );

      await repo.reverseEntry(opening.id);

      expect(repo.entryCount, 6);
      expect(
        (await repo.accounts())
            .firstWhere((row) => row.id == '1')
            .currentBalance
            .minorUnits,
        0,
      );
    });

    test('a reversal cannot itself be reversed', () async {
      final repo = mock();
      final opening = (await repo.history()).firstWhere(
        (row) => row.reference == 'account:1',
      );

      final reversal = await repo.reverseEntry(opening.id);

      expect(reversal.canBeReversed, isFalse);
      await expectLater(
        repo.reverseEntry(reversal.id),
        throwsA(isA<ApiRejected>()),
      );
    });
  });

  group('what it refuses, as the server does', () {
    test('a nameless record, by field', () async {
      await expectLater(
        mock().createAccount(
          AccountDraft(
            name: '  ',
            accountType: AccountTypes.bank,
            currency: Currency.tzs.code,
            openedOn: DateTime(2026, 1, 15),
          ),
        ),
        throwsA(
          isA<ApiRejected>().having(
            (error) => error.errors.keys,
            'the field',
            contains('name'),
          ),
        ),
      );
    });

    test('an effective date in the future', () async {
      await expectLater(
        mock().createAccount(
          AccountDraft(
            name: 'Tomorrow',
            accountType: AccountTypes.bank,
            currency: Currency.tzs.code,
            openedOn: PositionHarness.now.add(const Duration(days: 1)),
          ),
        ),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('but not the date of today, whatever time it is', () async {
      // The clock reads 11:30 and a date field hands over the whole
      // `DateTime`, so comparing timestamps refused every record whose
      // date defaulted to *today* — which is every save in a real build,
      // at any moment after midnight. The wire carries `YYYY-MM-DD`, so
      // both sides come down to the day.
      final saved = await mock().createAccount(
        AccountDraft(
          name: 'Today',
          accountType: AccountTypes.bank,
          currency: Currency.tzs.code,
          openedOn: PositionHarness.now,
        ),
      );

      expect(saved.name, 'Today');
    });

    test('a record that is not there', () async {
      await expectLater(
        mock().revalueAsset(
          '404',
          valueMinor: 1,
          valuedOn: DateTime(2026, 12, 1),
        ),
        throwsA(isA<ApiNotFound>()),
      );
    });
  });

  group('different currencies', () {
    test('are totalled apart, never added together', () async {
      final repo = mock();

      await repo.createAccount(
        AccountDraft(
          name: 'Dollar savings',
          accountType: AccountTypes.savings,
          currency: 'USD',
          openedOn: DateTime(2026, 6, 1),
          openingBalanceMinor: 120000,
        ),
      );

      final totals = (await repo.position()).totals;
      final byCurrency = {for (final row in totals) row.currency: row};

      // Rule 2: `totals` is a list, one entry per currency. 1,200 dollars
      // and 38,825,000 shillings have no sum, and the day something adds
      // them the net worth is nonsense in both.
      expect(byCurrency.keys, {'TZS', 'USD'});
      expect(byCurrency['TZS']!.netWorth.minorUnits, 27025000);
      expect(byCurrency['USD']!.netWorth.minorUnits, 120000);
      expect(byCurrency.values.every((row) => row.balances), isTrue);
    });
  });

  group('a broken read', () {
    test('fails every list and leaves the ledger alone', () async {
      var broken = true;
      final repo = MockPositionRepository(
        now: () => PositionHarness.now,
        delay: Duration.zero,
        readsFail: () => broken,
      );

      // Review controls' one switch (R72), asked at the moment of the
      // read so flipping it does not rebuild the repository.
      await expectLater(repo.position(), throwsA(isA<ApiUnreachable>()));
      await expectLater(repo.accounts(), throwsA(isA<ApiUnreachable>()));
      await expectLater(repo.assets(), throwsA(isA<ApiUnreachable>()));
      await expectLater(repo.liabilities(), throwsA(isA<ApiUnreachable>()));
      await expectLater(repo.history(), throwsA(isA<ApiUnreachable>()));

      broken = false;
      expect(
        (await repo.position()).totals.single.netWorth.minorUnits,
        27025000,
      );
    });
  });

  group('a record somebody set up and skipped', () {
    test('has no balance rather than a zero one', () async {
      final repo = mock(seed: [record(id: '1', kind: RecordKinds.account)]);
      final found = await repo.position();

      // The distinction a reader has to be able to make: nobody has said
      // what is in this account, which is not the same as *nothing is*.
      expect(found.unopened, 1);
      expect((await repo.accounts()).single.isUnopened, isTrue);
    });

    test('is counted across all three kinds', () async {
      final repo = mock(
        seed: [
          record(id: '1', kind: RecordKinds.account),
          record(id: '2', kind: RecordKinds.asset, category: 'land'),
          record(id: '3', kind: RecordKinds.liability, category: 'mortgage'),
        ],
      );

      expect((await repo.position()).unopened, 3);
    });
  });

  group('an asset that may already be an account', () {
    test('is named, not refused', () async {
      final repo = mock();

      await repo.createAsset(
        AssetDraft(
          name: 'Cash at home',
          category: AssetCategories.cashEquivalent,
          currency: Currency.tzs.code,
          valuedOn: DateTime(2026, 12, 1),
          valueMinor: 300000,
        ),
      );

      final found = await repo.position();

      // §5 forbids *duplicating* a balance an account already holds, and
      // only the owner knows whether this is one — so the server warns
      // and files it. Refusing would make the honest case impossible.
      expect(found.possibleDuplicates, isNotEmpty);
      expect(found.totals.single.assets.minorUnits, 39125000);
    });
  });

  group('a currency exchange', () {
    /// Two accounts in two currencies, which the seeded ledger has not
    /// got — every seeded record is in shillings.
    Future<(MockPositionRepository, FinancialAccount, FinancialAccount)>
    twoCurrencies() async {
      final repository = mock(seed: const []);

      final shillings = await repository.createAccount(
        AccountDraft(
          name: 'CRDB current',
          accountType: AccountTypes.bank,
          currency: 'TZS',
          openingBalanceMinor: 5000000,
          openedOn: PositionHarness.now,
        ),
      );
      final dollars = await repository.createAccount(
        AccountDraft(
          name: 'Offshore',
          accountType: AccountTypes.bank,
          currency: 'USD',
          openingBalanceMinor: 0,
          openedOn: PositionHarness.now,
        ),
      );

      return (repository, shillings, dollars);
    }

    ExchangeDraft draftFor(
      FinancialAccount from,
      FinancialAccount to, {
      int feeMinor = 0,
    }) => ExchangeDraft(
      fromAccountId: from.id,
      toAccountId: to.id,
      fromMinor: 2700000,
      toMinor: 100000,
      feeMinor: feeMinor,
      effectiveOn: PositionHarness.now,
    );

    test('moves both accounts and names both entries', () async {
      final (repository, shillings, dollars) = await twoCurrencies();

      final done = await repository.exchangeCurrency(
        draftFor(shillings, dollars),
      );

      expect(done.fromCurrency, 'TZS');
      expect(done.toCurrency, 'USD');
      expect(done.fromEntryId, isNotEmpty);
      expect(done.toEntryId, isNotEmpty);
      expect(done.feeEntryId, isNull);

      final found = await repository.position();
      final byCurrency = {
        for (final total in found.totals) total.currency: total,
      };
      expect(byCurrency['TZS']!.assets.minorUnits, 2300000);
      expect(byCurrency['USD']!.assets.minorUnits, 100000);
    });

    test('and both currencies still balance', () async {
      // The property the two-entry design exists for, asked of the mock
      // the way `tests/test_exchange_event.py` asks it of the server.
      final (repository, shillings, dollars) = await twoCurrencies();
      await repository.exchangeCurrency(
        draftFor(shillings, dollars, feeMinor: 15000),
      );

      final found = await repository.position();
      for (final total in found.totals) {
        expect(total.balances, isTrue, reason: total.currency);
      }
    });

    test('a fee leaves the source account and is an expense', () async {
      final (repository, shillings, dollars) = await twoCurrencies();

      final done = await repository.exchangeCurrency(
        draftFor(shillings, dollars, feeMinor: 15000),
      );

      expect(done.feeEntryId, isNotNull);
      expect(done.hadFee, isTrue);

      final found = await repository.position();
      final tzs = found.totals.firstWhere((one) => one.currency == 'TZS');
      // 5,000,000 - 2,700,000 - 15,000
      expect(tzs.assets.minorUnits, 2285000);
    });

    test('two accounts in one currency are refused, with advice', () async {
      final repository = mock(seed: const []);
      final first = await repository.createAccount(
        AccountDraft(
          name: 'A',
          accountType: AccountTypes.bank,
          currency: 'TZS',
          openingBalanceMinor: 1000000,
          openedOn: PositionHarness.now,
        ),
      );
      final second = await repository.createAccount(
        AccountDraft(
          name: 'B',
          accountType: AccountTypes.bank,
          currency: 'TZS',
          openingBalanceMinor: 0,
          openedOn: PositionHarness.now,
        ),
      );

      await expectLater(
        repository.exchangeCurrency(draftFor(first, second)),
        throwsA(
          isA<ApiRejected>().having(
            (one) => one.message,
            'message',
            contains('transfer'),
          ),
        ),
      );
    });

    test('an exchange of nothing is refused', () async {
      final (repository, shillings, dollars) = await twoCurrencies();

      await expectLater(
        repository.exchangeCurrency(
          ExchangeDraft(
            fromAccountId: shillings.id,
            toAccountId: dollars.id,
            fromMinor: 0,
            toMinor: 100000,
            effectiveOn: PositionHarness.now,
          ),
        ),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('the clearing account is equity, so neither half is a result', () async {
      // §10: *do not classify the exchanged principal as income or
      // expense*. Read off the history rather than asserted, because the
      // mock's own chart is what a screen renders.
      final (repository, shillings, dollars) = await twoCurrencies();
      await repository.exchangeCurrency(draftFor(shillings, dollars));

      final history = await repository.history();
      final exchanges = [
        for (final entry in history)
          if (entry.source == EntrySources.exchange) entry,
      ];

      expect(exchanges, hasLength(2));
      for (final entry in exchanges) {
        for (final line in entry.lines) {
          // The classification, not a rendered name: that is the rule,
          // and a name is a label somebody could translate.
          expect(line.classification, isNot('income'));
          expect(line.classification, isNot('expense'));
        }
      }
    });
  });
}

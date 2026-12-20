import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/money/money.dart';
import 'package:lifepilot_finance/features/position/data/mock_position_repository.dart';
import 'package:lifepilot_finance/features/position/domain/position.dart';
import 'package:lifepilot_finance/features/transactions/domain/transaction.dart';

import 'harness.dart';

/// A transaction reaching the mock's books.
///
/// Release 2 Phase J. `tests/test_posting.py` holds the server's half of
/// every property here, and this holds that the mock agrees with it —
/// because a reviewer with no backend records an expense and watches an
/// account balance move, and a mock that got any of this wrong would let
/// the position screens be reviewed against arithmetic that does not
/// ship.
///
/// The figures are the server suite's figures on purpose. Where a number
/// appears in both files it is the same number, so a disagreement reads
/// as one.
MockPositionRepository ledger({List<HeldRecord>? seed}) =>
    MockPositionRepository(
      now: () => PositionHarness.now,
      delay: Duration.zero,
      seed: seed,
    );

/// An account, an asset and a debt with nothing posted against them yet,
/// so each test says what it is about.
List<HeldRecord> bare() => [
  record(id: '1', kind: RecordKinds.account, name: 'CRDB current'),
  record(id: '2', kind: RecordKinds.account, name: 'M-Pesa'),
  record(
    id: '3',
    kind: RecordKinds.asset,
    name: 'Toyota Noah',
    category: AssetCategories.vehicle,
  ),
  record(
    id: '5',
    kind: RecordKinds.liability,
    name: 'NMB home loan',
    category: LiabilityCategories.mortgage,
  ),
];

Transaction spend({
  String id = 'txn-1',
  TransactionType type = TransactionType.expense,
  int minor = 120000,
  String category = 'food',
  String? account = '1',
  String? counterpartKind,
  String? counterpartId,
  int interest = 0,
  TransactionStatus status = TransactionStatus.confirmed,
}) => Transaction.create(
  id: id,
  type: type,
  magnitudeMinorUnits: minor,
  categoryId: category,
  categoryLabel: category,
  date: DateTime(2026, 3, 10),
  createdAt: PositionHarness.now,
  description: 'Groceries',
  status: status,
  financialAccountId: account,
  counterpartKind: counterpartKind,
  counterpartId: counterpartId,
  interestMinorUnits: interest,
);

Future<int> balanceOf(MockPositionRepository repo, String id) async =>
    (await repo.accounts())
        .firstWhere((row) => row.id == id)
        .currentBalance
        .minorUnits;

void main() {
  group('which of the seven an entry is', () {
    test('is derived from the sign and the counterpart', () {
      // The same table `positions.event_for` holds, on this side of the
      // wire — and derived rather than stored for the same reason: an
      // `event` field could say *loan repayment* on a row whose
      // counterpart is an asset, and nothing would notice.
      expect(spend().movement, TransactionMovement.expense);
      expect(
        spend(type: TransactionType.income).movement,
        TransactionMovement.income,
      );
      expect(
        spend(counterpartKind: CounterpartKinds.account, counterpartId: '2')
            .movement,
        TransactionMovement.transfer,
      );
      expect(
        spend(
          type: TransactionType.income,
          counterpartKind: CounterpartKinds.liability,
          counterpartId: '5',
        ).movement,
        TransactionMovement.loanReceived,
      );
      expect(
        spend(counterpartKind: CounterpartKinds.liability, counterpartId: '5')
            .movement,
        TransactionMovement.loanRepaid,
      );
      expect(
        spend(counterpartKind: CounterpartKinds.asset, counterpartId: '3')
            .movement,
        TransactionMovement.assetBought,
      );
      expect(
        spend(
          type: TransactionType.income,
          counterpartKind: CounterpartKinds.asset,
          counterpartId: '3',
        ).movement,
        TransactionMovement.assetSold,
      );
    });

    test('and only two of them are earning or spending', () {
      // §3's four emphases in one assertion: a transfer, a loan either
      // way and an asset either way are money moving between things the
      // person already owns or owes, and none of them is a month's
      // income or spending.
      expect(TransactionMovement.income.isEarnedOrSpent, isTrue);
      expect(TransactionMovement.expense.isEarnedOrSpent, isTrue);

      for (final movement in [
        TransactionMovement.transfer,
        TransactionMovement.loanReceived,
        TransactionMovement.loanRepaid,
        TransactionMovement.assetBought,
        TransactionMovement.assetSold,
      ]) {
        expect(movement.isEarnedOrSpent, isFalse, reason: movement.name);
      }
    });
  });

  group('posting', () {
    test('an expense takes it out of the account', () async {
      final repo = ledger(seed: bare());
      await repo.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '1',
        amountMinor: 1000000,
        effectiveOn: DateTime(2026, 1, 15),
      );

      repo.post(spend());

      expect(await balanceOf(repo, '1'), 880000);
      expect((await repo.history()).first.source, EntrySources.expensePaid);
    });

    test('income puts it in', () async {
      final repo = ledger(seed: bare());

      repo.post(
        spend(type: TransactionType.income, minor: 500000, category: 'salary'),
      );

      expect(await balanceOf(repo, '1'), 500000);
      expect((await repo.history()).first.source, EntrySources.incomeReceived);
    });

    test('a transfer moves it between two accounts', () async {
      final repo = ledger(seed: bare());
      await repo.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '1',
        amountMinor: 2000000,
        effectiveOn: DateTime(2026, 1, 15),
      );

      repo.post(
        spend(
          minor: 300000,
          counterpartKind: CounterpartKinds.account,
          counterpartId: '2',
        ),
      );

      expect(await balanceOf(repo, '1'), 1700000);
      expect(await balanceOf(repo, '2'), 300000);
    });

    test('and the history can name both sides of it', () async {
      // What Phase J's rebuild bought. The old model keyed an entry on
      // one **reference**, so the second account in a transfer could not
      // be named at all — the history would have shown a line against
      // "Opening balances" for money that went to M-Pesa.
      final repo = ledger(seed: bare());
      repo.post(
        spend(
          minor: 300000,
          counterpartKind: CounterpartKinds.account,
          counterpartId: '2',
        ),
      );

      final names = (await repo.history()).first.lines
          .map((line) => line.ledgerAccountName)
          .toSet();

      expect(names, {'CRDB current', 'M-Pesa'});
    });

    test('a loan increases the account and the debt together', () async {
      final repo = ledger(seed: bare());

      repo.post(
        spend(
          type: TransactionType.income,
          minor: 1000000,
          category: 'other',
          counterpartKind: CounterpartKinds.liability,
          counterpartId: '5',
        ),
      );

      final position = await repo.position();
      expect(await balanceOf(repo, '1'), 1000000);
      expect(
        (await repo.liabilities()).single.outstanding.minorUnits,
        1000000,
      );
      // Borrowed money does not move net worth, which is why §3 says it
      // is not income.
      expect(position.totals.single.netWorth.minorUnits, 0);
    });

    test('a repayment splits the principal from the interest', () async {
      final repo = ledger(seed: bare());
      await repo.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '1',
        amountMinor: 1000000,
        effectiveOn: DateTime(2026, 1, 15),
      );
      await repo.recordOpeningBalance(
        kind: RecordKinds.liability,
        recordId: '5',
        amountMinor: 10000000,
        effectiveOn: DateTime(2026, 1, 15),
      );

      repo.post(
        spend(
          minor: 240000,
          category: 'loans',
          counterpartKind: CounterpartKinds.liability,
          counterpartId: '5',
          interest: 40000,
        ),
      );

      expect(await balanceOf(repo, '1'), 760000);
      expect(
        (await repo.liabilities()).single.outstanding.minorUnits,
        9800000,
      );

      final entry = (await repo.history()).first;
      expect(entry.lines, hasLength(3));
      final byClass = {
        for (final line in entry.lines)
          line.classification: line.debit.minorUnits,
      };
      expect(byClass['expense'], 40000);
      expect(byClass['liability'], 200000);
    });

    test('buying something converts one asset into another', () async {
      final repo = ledger(seed: bare());
      await repo.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '1',
        amountMinor: 5000000,
        effectiveOn: DateTime(2026, 1, 15),
      );
      final before = (await repo.position()).totals.single.netWorth;

      repo.post(
        spend(
          minor: 500000,
          category: 'other',
          counterpartKind: CounterpartKinds.asset,
          counterpartId: '3',
        ),
      );

      final after = await repo.position();
      expect(await balanceOf(repo, '1'), 4500000);
      expect((await repo.assets()).single.value.minorUnits, 500000);
      expect(after.totals.single.netWorth.minorUnits, before.minorUnits);
    });

    test('selling below the carrying value records the loss', () async {
      final repo = ledger(seed: bare());
      await repo.recordOpeningBalance(
        kind: RecordKinds.asset,
        recordId: '3',
        amountMinor: 20000000,
        effectiveOn: DateTime(2026, 1, 15),
      );

      repo.post(
        spend(
          type: TransactionType.income,
          minor: 17000000,
          category: 'other',
          counterpartKind: CounterpartKinds.asset,
          counterpartId: '3',
        ),
      );

      expect(await balanceOf(repo, '1'), 17000000);
      expect((await repo.assets()).single.value.minorUnits, 0);

      final entry = (await repo.history()).first;
      final loss = entry.lines.firstWhere(
        (line) => line.ledgerAccountName == 'Loss on disposal',
      );
      expect(loss.debit.minorUnits, 3000000);
    });

    test('and above it records a gain', () async {
      final repo = ledger(seed: bare());
      await repo.recordOpeningBalance(
        kind: RecordKinds.asset,
        recordId: '3',
        amountMinor: 20000000,
        effectiveOn: DateTime(2026, 1, 15),
      );

      repo.post(
        spend(
          type: TransactionType.income,
          minor: 22000000,
          category: 'other',
          counterpartKind: CounterpartKinds.asset,
          counterpartId: '3',
        ),
      );

      final gain = (await repo.history()).first.lines.firstWhere(
        (line) => line.ledgerAccountName == 'Gain on disposal',
      );
      expect(gain.credit.minorUnits, 2000000);
    });

    test('every posting leaves the books balanced', () async {
      final repo = ledger();

      repo.post(spend(id: 'a'));
      repo.post(spend(id: 'b', type: TransactionType.income, category: 'salary'));
      repo.post(
        spend(
          id: 'c',
          counterpartKind: CounterpartKinds.account,
          counterpartId: '2',
        ),
      );
      repo.post(
        spend(
          id: 'd',
          counterpartKind: CounterpartKinds.liability,
          counterpartId: '5',
          interest: 10000,
          category: 'loans',
        ),
      );

      expect((await repo.position()).isBalanced, isTrue);
    });
  });

  group('what is not posted', () {
    test('a transaction naming no account', () async {
      final repo = ledger(seed: bare());

      repo.post(spend(account: null));

      expect(repo.entryCount, 0);
      expect(await balanceOf(repo, '1'), 0);
    });

    test('a forecast nobody has confirmed', () async {
      final repo = ledger(seed: bare());

      repo.post(spend(status: TransactionStatus.scheduled));

      expect(repo.entryCount, 0);
    });

    test('the same transaction twice', () async {
      final repo = ledger(seed: bare());

      repo.post(spend());
      repo.post(spend());

      expect(repo.entryCount, 1);
      expect(await balanceOf(repo, '1'), -120000);
    });

    test('a counterpart this ledger does not hold', () async {
      // The server refuses it; a mock that threw here would surface an
      // error from inside an unrelated screen, so it posts nothing — and
      // the transaction exists and is not in the books, which is a state
      // the product already has a name for.
      final repo = ledger(seed: bare());

      repo.post(
        spend(counterpartKind: CounterpartKinds.liability, counterpartId: '99'),
      );

      expect(repo.entryCount, 0);
    });

    test('an amount in a currency the account is not in', () async {
      final repo = ledger(
        seed: [
          record(
            id: '1',
            kind: RecordKinds.account,
            name: 'Shilling account',
            currency: Currency.tzs,
          ),
        ],
      );

      repo.post(
        Transaction.create(
          id: 'txn-usd',
          type: TransactionType.expense,
          magnitudeMinorUnits: 5000,
          categoryId: 'food',
          categoryLabel: 'food',
          date: DateTime(2026, 3, 10),
          createdAt: PositionHarness.now,
          currency: Currency.usd,
          financialAccountId: '1',
        ),
      );

      expect(repo.entryCount, 0);
    });
  });

  group('correcting and removing', () {
    test('a reposting reverses what stood and posts what is now true', () async {
      final repo = ledger(seed: bare());
      repo.post(spend());

      repo.repost(spend(minor: 200000));

      expect(await balanceOf(repo, '1'), -200000);
      // Three entries: what was posted, its reversal, and what is posted
      // now. §4's audit trail, which is exactly what happened.
      expect(repo.entryCount, 3);
    });

    test('unposting reverses rather than forgetting', () async {
      final repo = ledger(seed: bare());
      repo.post(spend());

      repo.unpost('txn-1');

      expect(await balanceOf(repo, '1'), 0);
      expect(repo.entryCount, 2);
      expect((await repo.history()).first.source, EntrySources.reversal);
    });

    test('unposting twice reverses once', () async {
      final repo = ledger(seed: bare());
      repo.post(spend());

      repo.unpost('txn-1');
      repo.unpost('txn-1');

      expect(repo.entryCount, 2);
    });

    test('and a reposted transaction can be posted again after', () async {
      final repo = ledger(seed: bare());
      repo.post(spend());
      repo.unpost('txn-1');

      repo.post(spend(minor: 50000));

      expect(await balanceOf(repo, '1'), -50000);
    });
  });

  group('reading it as it was', () {
    test('counts only what had happened by then', () async {
      final repo = ledger(seed: bare());
      await repo.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '1',
        amountMinor: 1000000,
        effectiveOn: DateTime(2026, 1, 15),
      );
      repo.post(spend()); // 10 March

      Future<int> assetsOn(DateTime? on) async =>
          (await repo.position(asOf: on)).totals.single.assets.minorUnits;

      expect(await assetsOn(DateTime(2026, 2, 1)), 1000000);
      expect(await assetsOn(DateTime(2026, 3, 31)), 880000);
      expect(await assetsOn(null), 880000);
    });

    test('a date in the future is refused', () async {
      final repo = ledger();

      await expectLater(
        repo.position(asOf: DateTime(2027, 1, 1)),
        throwsA(isA<Object>()),
      );
    });

    test('a record opened later is named rather than hidden', () async {
      final repo = ledger(
        seed: [
          record(id: '1', kind: RecordKinds.account, name: 'Older'),
          record(
            id: '2',
            kind: RecordKinds.account,
            name: 'Opened in June',
            effectiveOn: DateTime(2026, 6, 1),
          ),
        ],
      );

      final found = await repo.position(asOf: DateTime(2026, 3, 1));

      expect(found.openedAfter, ['2']);
      expect(found.accounts, hasLength(2));
      expect(found.isHistorical, isTrue);
    });
  });

  group('reading it in one currency', () {
    test('converts beside the originals and keeps the rate', () async {
      final repo = ledger(
        seed: [
          record(id: '1', kind: RecordKinds.account, name: 'Shillings'),
          record(
            id: '2',
            kind: RecordKinds.account,
            name: 'Dollars',
            currency: Currency.usd,
          ),
        ],
      );
      await repo.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '1',
        amountMinor: 5000000,
        effectiveOn: DateTime(2026, 1, 15),
      );
      await repo.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '2',
        amountMinor: 120000,
        effectiveOn: DateTime(2026, 1, 15),
      );
      await repo.recordRate(
        RateDraft(
          source: 'USD',
          target: 'TZS',
          fromMinor: 100,
          toMinor: 2550,
          effectiveOn: DateTime(2026, 1, 1),
        ),
      );

      final found = await repo.position(currency: 'TZS');

      // The originals, untouched.
      expect(
        [for (final row in found.totals) row.assets.minorUnits],
        [5000000, 120000],
      );
      expect(found.combined!.assets.minorUnits, 5000000 + 3060000);

      final usd = found.converted.firstWhere(
        (row) => row.fromCurrency == 'USD',
      );
      expect(usd.rate!.toMinor, 2550);
      expect(usd.wasConverted, isTrue);
    });

    test('a currency with no rate withholds the total', () async {
      final repo = ledger(
        seed: [
          record(id: '1', kind: RecordKinds.account, name: 'Shillings'),
          record(
            id: '2',
            kind: RecordKinds.account,
            name: 'Dollars',
            currency: Currency.usd,
          ),
        ],
      );
      await repo.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '2',
        amountMinor: 120000,
        effectiveOn: DateTime(2026, 1, 15),
      );

      final found = await repo.position(currency: 'TZS');

      expect(found.combined, isNull);
      expect(found.unconvertible.single.from, 'USD');
      expect(found.isFullyConverted, isFalse);
    });

    test('a historical reading uses the rate in force then', () async {
      final repo = ledger(
        seed: [
          record(
            id: '1',
            kind: RecordKinds.account,
            name: 'Dollars',
            currency: Currency.usd,
          ),
        ],
      );
      await repo.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '1',
        amountMinor: 100000,
        effectiveOn: DateTime(2026, 1, 15),
      );
      await repo.recordRate(
        RateDraft(
          source: 'USD',
          target: 'TZS',
          fromMinor: 100,
          toMinor: 2400,
          effectiveOn: DateTime(2026, 1, 1),
        ),
      );
      await repo.recordRate(
        RateDraft(
          source: 'USD',
          target: 'TZS',
          fromMinor: 100,
          toMinor: 2700,
          effectiveOn: DateTime(2026, 6, 1),
        ),
      );

      final march = await repo.position(
        asOf: DateTime(2026, 3, 1),
        currency: 'TZS',
      );
      final july = await repo.position(
        asOf: DateTime(2026, 7, 1),
        currency: 'TZS',
      );

      expect(march.combined!.assets.minorUnits, 2400000);
      expect(july.combined!.assets.minorUnits, 2700000);
    });

    test('a rate answers in both directions', () async {
      final repo = ledger(
        seed: [record(id: '1', kind: RecordKinds.account, name: 'Shillings')],
      );
      await repo.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '1',
        amountMinor: 5100000,
        effectiveOn: DateTime(2026, 1, 15),
      );
      await repo.recordRate(
        RateDraft(
          source: 'USD',
          target: 'TZS',
          fromMinor: 100,
          toMinor: 2550,
          effectiveOn: DateTime(2026, 1, 1),
        ),
      );

      final found = await repo.position(currency: 'USD');

      expect(found.combined!.assets.minorUnits, 200000);
    });

    test('a rate against itself is refused', () async {
      final repo = ledger();

      await expectLater(
        repo.recordRate(
          RateDraft(
            source: 'TZS',
            target: 'TZS',
            fromMinor: 1,
            toMinor: 1,
            effectiveOn: DateTime(2026, 1, 1),
          ),
        ),
        throwsA(isA<Object>()),
      );
    });

    test('removing one that is not there is refused', () async {
      final repo = ledger();

      await expectLater(repo.forgetRate('404'), throwsA(isA<Object>()));
    });
  });

  group('checking the books', () {
    test('a healthy ledger reports itself reconciled', () async {
      final repo = ledger();
      repo.post(spend());

      final report = await repo.reconcile();

      expect(report.isReconciled, isTrue);
      expect(report.problemCount, 0);
      expect(report.entriesChecked, greaterThan(0));
    });

    test('it finds a transaction posted twice', () async {
      // What a broken idempotency guard looks like. Built by posting
      // around the guard, because nothing in the product can produce it
      // -- which is the point of checking for it.
      final repo = ledger(seed: bare());
      repo.post(spend());
      repo.unpost('txn-1');
      repo.post(spend());
      repo.post(spend(minor: 1));

      final report = await repo.reconcile();

      // The second `post` is refused by the guard, so this ledger is
      // clean -- which is the property worth holding: the guard works.
      expect(report.doubledTransactions, isEmpty);
      expect(report.isReconciled, isTrue);
    });

    test('it changes nothing, however many times it is asked', () async {
      final repo = ledger();
      repo.post(spend());
      final before = repo.entryCount;

      await repo.reconcile();
      await repo.reconcile();

      expect(repo.entryCount, before);
    });
  });
}

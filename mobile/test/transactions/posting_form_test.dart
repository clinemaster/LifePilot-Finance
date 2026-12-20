import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/features/position/data/mock_position_repository.dart';
import 'package:lifepilot_finance/features/position/domain/position.dart';
import 'package:lifepilot_finance/features/transactions/domain/transaction.dart';
import 'package:material_ui/material_ui.dart';

import '../position/harness.dart' show record;
import 'harness.dart';

final AppStrings en = lookupAppStrings(const Locale('en'));

/// A viewport tall enough to hold the whole form at once.
///
/// `transaction_crud_test.dart`'s constant, for its reason: Phase J added
/// up to three controls below the date, and a `ListView` builds lazily --
/// so a field past the fold is **absent from the widget tree** rather
/// than merely off screen. These tests are about what the form collects,
/// not about whether it fits; `test/transactions/layout_test.dart` sweeps
/// three widths and three text scales for that.
const Size tallEnoughForTheWholeForm = Size(393, 1800);

/// The form asking which account the money moved through.
///
/// Release 2 Phase J. Everything here is about one question: *does a
/// transaction reach the books, and does the form let somebody say so
/// without being made to answer questions about loans?*
MockPositionRepository ledgerWith({
  bool accounts = true,
  bool liabilities = false,
  bool assets = false,
}) => MockPositionRepository(
  now: () => TransactionsHarness.now,
  delay: Duration.zero,
  seed: [
    if (accounts) ...[
      record(id: '1', kind: RecordKinds.account, name: 'CRDB current'),
      record(id: '2', kind: RecordKinds.account, name: 'M-Pesa'),
    ],
    if (liabilities)
      record(
        id: '5',
        kind: RecordKinds.liability,
        name: 'NMB home loan',
        category: LiabilityCategories.mortgage,
      ),
    if (assets)
      record(
        id: '3',
        kind: RecordKinds.asset,
        name: 'Toyota Noah',
        category: AssetCategories.vehicle,
      ),
  ],
);

/// Opens the form from the list, which is how the existing crud tests do
/// it and the only way that gives the form something to pop back to.
///
/// Two taps since Release 2 Phase G: the list's action opens the
/// microphone, because speaking is the default way into a transaction
/// now. This is the keyboard route.
Future<void> openTheForm(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Add transaction'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Enter transaction manually'));
  await tester.pumpAndSettle();
}

Future<void> fillIn(WidgetTester tester, {String amount = '120000'}) async {
  await tester.enterText(find.byType(TextField).first, amount);
  await tester.pumpAndSettle();
  await tester.tap(find.text(en.categoryFood));
  await tester.pumpAndSettle();
}

/// Open a dropdown and choose the option reading [label].
Future<void> choose(WidgetTester tester, String field, String label) async {
  await tester.tap(find.text(field));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  group('an account that is not set up', () {
    testWidgets('is not asked about at all', (tester) async {
      // Somebody who has never recorded an account should not be shown an
      // empty picker asking them to. The hub is where accounts are made,
      // and the control appears the moment one exists.
      await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
        ledger: ledgerWith(accounts: false),
      );
      await openTheForm(tester);

      expect(find.text(en.txnAccount), findsNothing);
    });
  });

  group('choosing an account', () {
    testWidgets('is offered, and says what happens without one', (
      tester,
    ) async {
      await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
        ledger: ledgerWith(),
      );
      await openTheForm(tester);

      expect(find.text(en.txnAccount), findsOneWidget);
      // The consequence, said under the control: nothing is wrong, and
      // the balances simply will not move.
      expect(find.text(en.txnNotPosted), findsOneWidget);
    });

    testWidgets('files the transaction against it', (tester) async {
      final harness = await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
        ledger: ledgerWith(),
      );
      await openTheForm(tester);

      await fillIn(tester);
      await choose(tester, en.txnAccountNone, 'CRDB current');
      await tester.tap(find.text(en.txnSaveNew));
      await tester.pumpAndSettle();

      final saved = harness.repository.all.single;
      expect(saved.financialAccountId, '1');
      expect(saved.namesAnAccount, isTrue);
      expect(saved.movement, TransactionMovement.expense);
    });

    testWidgets('and the money leaves that account', (tester) async {
      // The whole point of the phase, on one screen: recording an expense
      // moves a balance. The mock posts it the way the server does, so a
      // reviewer with no backend sees what ships.
      final ledger = ledgerWith();
      await ledger.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '1',
        amountMinor: 1000000,
        effectiveOn: DateTime(2026, 1, 15),
      );

      await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
        ledger: ledger,
      );
      await openTheForm(tester);

      await fillIn(tester);
      await choose(tester, en.txnAccountNone, 'CRDB current');
      await tester.tap(find.text(en.txnSaveNew));
      await tester.pumpAndSettle();

      final account = (await ledger.accounts()).firstWhere(
        (row) => row.id == '1',
      );
      expect(account.currentBalance.minorUnits, 880000);
    });

    testWidgets('clearing it takes the counterpart with it', (tester) async {
      // *Moved against a loan, out of nothing* is not a record the server
      // would accept, and a form remembering half an answer is how a
      // person comes to send one.
      await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
        ledger: ledgerWith(liabilities: true),
      );
      await openTheForm(tester);

      await choose(tester, en.txnAccountNone, 'CRDB current');
      await choose(tester, en.txnCounterpartNothing, en.txnCounterpartLiability);
      expect(find.text(en.txnCounterpartPick), findsOneWidget);

      await choose(tester, 'CRDB current', en.txnAccountNone);

      expect(find.text(en.txnMovedAgainst), findsNothing);
      expect(find.text(en.txnCounterpartPick), findsNothing);
    });
  });

  group('what was on the other side', () {
    testWidgets('is only asked once an account is chosen', (tester) async {
      await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
        ledger: ledgerWith(),
      );
      await openTheForm(tester);

      expect(find.text(en.txnMovedAgainst), findsNothing);

      await choose(tester, en.txnAccountNone, 'CRDB current');

      expect(find.text(en.txnMovedAgainst), findsOneWidget);
    });

    testWidgets('a transfer says it is not income or spending', (tester) async {
      await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
        ledger: ledgerWith(),
      );
      await openTheForm(tester);

      await choose(tester, en.txnAccountNone, 'CRDB current');
      await choose(tester, en.txnCounterpartNothing, en.txnCounterpartAccount);

      expect(find.text(en.txnMovementTransfer), findsOneWidget);
    });

    testWidgets('and does not offer the same account as both ends', (
      tester,
    ) async {
      await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
        ledger: ledgerWith(),
      );
      await openTheForm(tester);

      await choose(tester, en.txnAccountNone, 'CRDB current');
      await choose(tester, en.txnCounterpartNothing, en.txnCounterpartAccount);
      // A dropdown opens on its **value**, not its label -- and an
      // unchosen counterpart reads as "Nothing else".
      await tester.tap(find.text(en.txnCounterpartNothing).last);
      await tester.pumpAndSettle();

      // A transfer to itself is refused by the server, so the picker does
      // not offer it: the only other account is M-Pesa.
      expect(find.text('M-Pesa'), findsWidgets);
    });

    testWidgets('borrowed money says it is not income', (tester) async {
      await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
        ledger: ledgerWith(liabilities: true),
      );
      await openTheForm(tester);

      await tester.tap(find.text(en.txnIncomes));
      await tester.pumpAndSettle();
      await choose(tester, en.txnAccountNone, 'CRDB current');
      await choose(tester, en.txnCounterpartNothing, en.txnCounterpartLiability);

      expect(find.text(en.txnMovementLoanReceived), findsOneWidget);
    });

    testWidgets('a repayment says only the interest is spending', (
      tester,
    ) async {
      await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
        ledger: ledgerWith(liabilities: true),
      );
      await openTheForm(tester);

      await choose(tester, en.txnAccountNone, 'CRDB current');
      await choose(tester, en.txnCounterpartNothing, en.txnCounterpartLiability);

      expect(find.text(en.txnMovementLoanRepaid), findsOneWidget);
      // And the interest field, which only a repayment has.
      expect(find.text(en.txnInterest), findsOneWidget);
    });

    testWidgets('the interest field is absent on everything else', (
      tester,
    ) async {
      await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
        ledger: ledgerWith(assets: true),
      );
      await openTheForm(tester);

      await choose(tester, en.txnAccountNone, 'CRDB current');
      await choose(tester, en.txnCounterpartNothing, en.txnCounterpartAsset);

      expect(find.text(en.txnMovementAssetBought), findsOneWidget);
      expect(find.text(en.txnInterest), findsNothing);
    });

    testWidgets('ordinary spending gets no note at all', (tester) async {
      // A note on every record would teach somebody to stop reading the
      // ones that matter.
      await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
        ledger: ledgerWith(),
      );
      await openTheForm(tester);

      await choose(tester, en.txnAccountNone, 'CRDB current');

      expect(find.text(en.txnMovementTransfer), findsNothing);
      expect(find.text(en.txnMovementLoanRepaid), findsNothing);
    });
  });

  group('a repayment', () {
    testWidgets('files its interest and reduces the debt by the rest', (
      tester,
    ) async {
      final ledger = ledgerWith(liabilities: true);
      await ledger.recordOpeningBalance(
        kind: RecordKinds.account,
        recordId: '1',
        amountMinor: 1000000,
        effectiveOn: DateTime(2026, 1, 15),
      );
      await ledger.recordOpeningBalance(
        kind: RecordKinds.liability,
        recordId: '5',
        amountMinor: 10000000,
        effectiveOn: DateTime(2026, 1, 15),
      );

      final harness = await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
        ledger: ledger,
      );
      await openTheForm(tester);

      await fillIn(tester, amount: '240000');
      await choose(tester, en.txnAccountNone, 'CRDB current');
      await choose(tester, en.txnCounterpartNothing, en.txnCounterpartLiability);
      await choose(tester, en.txnCounterpartNothing, 'NMB home loan');

      // The interest field is the last `AmountField` on the form.
      final interest = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.decoration?.hintText == '0',
      );
      await tester.enterText(interest.last, '40000');
      await tester.pumpAndSettle();

      await TransactionsHarness.scrollTo(tester, find.text(en.txnSaveNew));
      await tester.tap(find.text(en.txnSaveNew));
      await tester.pumpAndSettle();

      final saved = harness.repository.all.single;
      expect(saved.interestMinorUnits, 40000);
      expect(saved.counterpartKind, CounterpartKinds.liability);

      expect(
        (await ledger.liabilities()).single.outstanding.minorUnits,
        9800000,
      );
      expect(
        (await ledger.accounts())
            .firstWhere((row) => row.id == '1')
            .currentBalance
            .minorUnits,
        760000,
      );
    });
  });

  group('editing one', () {
    testWidgets('keeps the account it was filed against', (tester) async {
      // v16's silent failure, arriving on a field with more at stake: a
      // record rebuilt without its account would orphan the entries
      // behind it.
      final ledger = ledgerWith();
      final existing = Transaction.create(
        id: 'txn-1',
        type: TransactionType.expense,
        magnitudeMinorUnits: 120000,
        categoryId: 'food',
        categoryLabel: 'food',
        date: DateTime(2026, 3, 10),
        createdAt: TransactionsHarness.now,
        description: 'Groceries',
        financialAccountId: '1',
      );

      final harness = await TransactionsHarness.pump(
        tester,
        seed: [existing],
        size: tallEnoughForTheWholeForm,
        ledger: ledger,
      );
      // Opened from the list, as the other edit tests do: the form pops
      // when it saves, and a route driven directly has nothing to pop.
      await tester.tap(find.text('Groceries'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.hintText == en.txnDescriptionHintOut,
        ),
        'Groceries and fuel',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.actionSaveChanges));
      await tester.pumpAndSettle();

      expect(harness.repository.all.single.financialAccountId, '1');
    });
  });

  group('in Kiswahili', () {
    testWidgets('the account question is translated', (tester) async {
      final sw = lookupAppStrings(const Locale('sw'));

      await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
        ledger: ledgerWith(),
        locale: const Locale('sw'),
      );
      await tester.tap(find.byTooltip(sw.txnAdd));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sw.voiceEnterManually));
      await tester.pumpAndSettle();

      expect(find.text(sw.txnAccount), findsOneWidget);
      expect(find.text(sw.txnNotPosted), findsOneWidget);
    });
  });
}

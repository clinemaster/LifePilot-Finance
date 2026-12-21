import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/date_labels.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/features/transactions/domain/transaction.dart';
import 'package:lifepilot_finance/features/transactions/domain/transaction_validator.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// The amount is the first TextField on the form. The category is a grid
/// of buttons and the date is a picker, so neither is a TextField — which
/// is what keeps that index stable.
Finder get amountField => find.byType(TextField).first;

/// The description, found by the hint only it has.
///
/// It **was** `find.byType(TextField).last`, and that stopped being true
/// in Release 2 Phase G: the form grew a merchant and a note below the
/// description, so "last" became the note. A test that writes a
/// description into the note field and then asserts the row shows it is
/// a test that fails for a reason nowhere near the change.
Finder fieldHinted(String hint) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.hintText == hint,
);

Finder get descriptionField => fieldHinted('Lunch, bus fare, airtime');

/// Brings a field below the fold into the widget tree.
///
/// Release 2 Phase L put a currency selector on this form (§3) and the
/// description now starts below the viewport — and a field past the
/// viewport of a `ListView` is **absent from the widget tree**, not
/// merely off screen, which is D391's lesson arriving from a new
/// direction. `find` cannot see it and `enterText` throws *No element*.
///
/// `scrollable:` is named because the screen has more than one
/// `Scrollable` and `scrollUntilVisible` wants exactly one.
Future<void> scrollToField(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isNotEmpty) return;

  await tester.scrollUntilVisible(
    finder,
    160,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}
Finder get merchantField => fieldHinted('Shop, person or company');
Finder get notesField => fieldHinted('Anything else worth keeping');

/// A viewport tall enough to hold the whole form at once.
///
/// Release 2 Phase G put three more fields under the description, so on a
/// phone they sit below the fold -- and a `ListView` builds lazily, which
/// means they are **absent from the widget tree** rather than merely off
/// screen. Decision D391's lesson, arriving on a different form.
///
/// These tests are about what the form collects and files, not about
/// whether it fits: `test/transactions/layout_test.dart` sweeps three
/// widths and three text scales for that, which is the right place for
/// it. Giving them room is what keeps them about one thing.
const Size tallEnoughForTheWholeForm = Size(393, 1600);

/// Opens the form from the list.
///
/// Two taps since Release 2 Phase G: the list's action opens the
/// microphone, because speaking is the default way into a transaction
/// now. This is the keyboard route, which is what these tests are about.
Future<void> openNewTransaction(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Add transaction'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Enter transaction manually'));
  await tester.pumpAndSettle();
}

void main() {
  group('who it was paid to, and how', () {
    // Release 2 Phase G. The three fields a spoken sentence can now fill
    // in, which the form has to be able to fill in too -- §5 of the
    // directive keeps keyboard entry as a first-class way to record
    // anything voice can.

    testWidgets('are saved with the transaction', (tester) async {
      final harness = await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
      );
      await openNewTransaction(tester);

      await tester.enterText(amountField, '15000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Transport'));
      await tester.pumpAndSettle();

      await tester.enterText(merchantField, 'Puma');
      await tester.pumpAndSettle();
      await tester.enterText(notesField, 'Filled the tank');
      await tester.pumpAndSettle();

      // The closed dropdown shows its current value, which is "Not
      // stated" -- the label above it is a Text and taps nothing.
      await tester.tap(find.text('Not stated').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cash').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save transaction'));
      await tester.pumpAndSettle();

      final saved = harness.repository.all.single;
      expect(saved.merchant, 'Puma');
      expect(saved.notes, 'Filled the tank');
      expect(saved.paymentMethodId, 'cash');
    });

    testWidgets('are empty when nobody fills them in', (tester) async {
      // Nobody was asked, which is not the same as cash -- the whole
      // reason the method's absence is spelled as an absence.
      final harness = await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
      );
      await openNewTransaction(tester);

      await tester.enterText(amountField, '15000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Transport'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save transaction'));
      await tester.pumpAndSettle();

      final saved = harness.repository.all.single;
      expect(saved.merchant, isEmpty);
      expect(saved.notes, isEmpty);
      expect(saved.paymentMethodId, isNull);
      expect(saved.hasPaymentMethod, isFalse);
    });

    testWidgets('the merchant is named for the side of the ledger', (
      tester,
    ) async {
      // "Paid to" on an income record asks the wrong question.
      await TransactionsHarness.pump(
        tester,
        seed: const [],
        size: tallEnoughForTheWholeForm,
      );
      await openNewTransaction(tester);

      expect(find.text('Paid to'), findsOneWidget);
      expect(find.text('Received from'), findsNothing);

      await tester.tap(find.text('Income'));
      await tester.pumpAndSettle();

      expect(find.text('Received from'), findsOneWidget);
      expect(find.text('Paid to'), findsNothing);
    });

    testWidgets('an edit shows what the record already carries', (
      tester,
    ) async {
      final harness = await TransactionsHarness.pump(
        tester,
        size: tallEnoughForTheWholeForm,
        seed: [
          Transaction.create(
            id: 'one',
            type: TransactionType.expense,
            magnitudeMinorUnits: 15000,
            categoryId: 'transport',
            categoryLabel: 'transport',
            date: DateTime(2026, 11, 20),
            createdAt: DateTime(2026, 11, 20),
            merchant: 'Puma',
            notes: 'Filled the tank',
            paymentMethodId: 'cash',
          ),
        ],
      );

      await tester.tap(find.text('Transport').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      expect(find.text('Puma'), findsWidgets);
      expect(find.text('Filled the tank'), findsWidgets);
      expect(find.text('Cash'), findsWidgets);
      expect(harness.repository.all, hasLength(1));
    });
  });

  group('adding', () {
    testWidgets('an expense appears in the list immediately', (tester) async {
      final harness = await TransactionsHarness.pump(tester, seed: const []);
      await openNewTransaction(tester);

      await tester.enterText(amountField, '25000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food'));
      await tester.pumpAndSettle();

      await scrollToField(tester, descriptionField);
      await tester.enterText(descriptionField, 'Nyama choma');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save transaction'));
      await tester.pumpAndSettle();

      expect(find.text('Nyama choma'), findsOneWidget);
      expect(find.text('-TSh 25,000'), findsOneWidget);
      expect(harness.repository.all, hasLength(1));
      expect(harness.repository.all.single.amount.minorUnits, -25000);
    });

    testWidgets('income is stored positive and shown positive', (
      tester,
    ) async {
      final harness = await TransactionsHarness.pump(tester, seed: const []);
      await openNewTransaction(tester);

      await tester.tap(find.text('Income'));
      await tester.pumpAndSettle();
      await tester.enterText(amountField, '900000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salary'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save transaction'));
      await tester.pumpAndSettle();

      expect(harness.repository.all.single.amount.minorUnits, 900000);
      expect(find.text('+TSh 900,000'), findsOneWidget);
    });

    testWidgets('the form offers only the chosen side of the ledger', (
      tester,
    ) async {
      await TransactionsHarness.pump(tester, seed: const []);
      await openNewTransaction(tester);

      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Salary'), findsNothing);

      await tester.tap(find.text('Income'));
      await tester.pumpAndSettle();

      expect(find.text('Salary'), findsOneWidget);
      expect(find.text('Food'), findsNothing);
    });

    testWidgets('switching type drops a category the new side lacks', (
      tester,
    ) async {
      // Keeping "Salary" selected after switching to Expense would file an
      // expense under a category its own type does not offer.
      final harness = await TransactionsHarness.pump(tester, seed: const []);
      await openNewTransaction(tester);

      await tester.tap(find.text('Income'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salary'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Expense'));
      await tester.pumpAndSettle();

      await tester.enterText(amountField, '1000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save transaction'));
      await tester.pumpAndSettle();

      expect(find.text('Choose a category'), findsOneWidget);
      expect(harness.repository.all, isEmpty);
    });

    testWidgets('returns to the list after saving', (tester) async {
      await TransactionsHarness.pump(tester, seed: const []);
      await openNewTransaction(tester);

      await tester.enterText(amountField, '1000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save transaction'));
      await tester.pumpAndSettle();

      expect(find.text('Transactions'), findsOneWidget);
      expect(find.text('New transaction'), findsNothing);
    });

    testWidgets('confirms the save', (tester) async {
      await TransactionsHarness.pump(tester, seed: const []);
      await openNewTransaction(tester);

      await tester.enterText(amountField, '1000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save transaction'));
      await tester.pumpAndSettle();

      expect(find.text('Transaction saved'), findsOneWidget);
    });
  });

  group('validation', () {
    testWidgets('an empty form explains what is missing rather than doing '
        'nothing', (tester) async {
      final harness = await TransactionsHarness.pump(tester, seed: const []);
      await openNewTransaction(tester);

      await tester.tap(find.text('Save transaction'));
      await tester.pumpAndSettle();

      expect(find.text('Enter an amount'), findsOneWidget);
      expect(find.text('Choose a category'), findsOneWidget);
      expect(harness.repository.all, isEmpty);
    });

    testWidgets('zero is rejected', (tester) async {
      final harness = await TransactionsHarness.pump(tester, seed: const []);
      await openNewTransaction(tester);

      await tester.enterText(amountField, '0');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save transaction'));
      await tester.pumpAndSettle();

      expect(find.text('Enter an amount greater than zero'), findsOneWidget);
      expect(harness.repository.all, isEmpty);
    });

    testWidgets('errors clear as soon as the field is fixed', (tester) async {
      await TransactionsHarness.pump(tester, seed: const []);
      await openNewTransaction(tester);

      await tester.tap(find.text('Save transaction'));
      await tester.pumpAndSettle();
      expect(find.text('Enter an amount'), findsOneWidget);

      await tester.enterText(amountField, '500');
      await tester.pumpAndSettle();

      expect(find.text('Enter an amount'), findsNothing);
    });

    test('the validator rejects an absurd amount', () {
      expect(TransactionValidator.amount(DateLabels.fallback.strings, null), isNotNull);
      expect(TransactionValidator.amount(DateLabels.fallback.strings, 0), isNotNull);
      expect(TransactionValidator.amount(DateLabels.fallback.strings, -1), isNotNull);
      expect(TransactionValidator.amount(DateLabels.fallback.strings, 1), isNull);
      expect(
        TransactionValidator.amount(DateLabels.fallback.strings, TransactionValidator.maxMinorUnits + 1),
        isNotNull,
      );
    });

    test('the validator refuses a future date', () {
      final today = DateTime(2026, 11, 26);

      expect(
        TransactionValidator.date(DateLabels.fallback.strings, DateTime(2026, 11, 27), today: today),
        isNotNull,
      );
      expect(
        TransactionValidator.date(DateLabels.fallback.strings, DateTime(2026, 11, 26, 23), today: today),
        isNull,
        reason: 'later today is still today',
      );
      expect(
        TransactionValidator.date(DateLabels.fallback.strings, DateTime(2020, 1, 1), today: today),
        isNull,
      );
    });

    test('the validator bounds the description', () {
      expect(TransactionValidator.description(DateLabels.fallback.strings, ''), isNull);
      expect(TransactionValidator.description(DateLabels.fallback.strings, 'a' * 120), isNull);
      expect(TransactionValidator.description(DateLabels.fallback.strings, 'a' * 121), isNotNull);
    });
  });

  group('details', () {
    testWidgets('tapping a row opens everything recorded about it', (
      tester,
    ) async {
      await TransactionsHarness.pump(tester);

      await tester.tap(find.text('Lunch at Chef Amin'));
      await tester.pumpAndSettle();

      expect(find.text('Transaction'), findsOneWidget);
      expect(find.text('Category'), findsOneWidget);
      expect(find.text('Reference'), findsOneWidget);
      expect(find.text('Expense'), findsWidgets);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    });
  });

  group('editing', () {
    Future<void> openEditor(WidgetTester tester) async {
      await tester.tap(find.text('Lunch at Chef Amin'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
    }

    testWidgets('the form opens pre-filled', (tester) async {
      await TransactionsHarness.pump(tester);
      await openEditor(tester);

      expect(find.text('Edit transaction'), findsOneWidget);
      // The amount is above the fold and the description is below it
      // since Phase L, so this asserts on each where it actually is.
      expect(find.text('12000'), findsOneWidget);

      await scrollToField(tester, find.text('Lunch at Chef Amin'));
      expect(find.text('Lunch at Chef Amin'), findsOneWidget);
    });

    testWidgets('a changed amount shows in the list straight away', (
      tester,
    ) async {
      await TransactionsHarness.pump(tester);
      await openEditor(tester);

      await tester.enterText(amountField, '18500');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(find.text('-TSh 18,500'), findsOneWidget);
      expect(find.text('-TSh 12,000'), findsNothing);
      expect(find.text('Transaction updated'), findsOneWidget);
    });

    testWidgets('editing replaces rather than duplicating', (tester) async {
      final harness = await TransactionsHarness.pump(tester);
      final before = harness.repository.all.length;

      await openEditor(tester);

      await scrollToField(tester, descriptionField);
      await tester.enterText(descriptionField, 'Lunch with Juma');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(harness.repository.all, hasLength(before));
      expect(find.text('Lunch with Juma'), findsOneWidget);
    });

    testWidgets('an expense can be corrected into income', (tester) async {
      final harness = await TransactionsHarness.pump(tester);
      await openEditor(tester);

      await tester.tap(find.text('Income'));
      await tester.pumpAndSettle();
      // Any income category the form shows; this test is about the sign.
      await tester.tap(find.text('Salary'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      final edited = harness.repository.all.firstWhere(
        (t) => t.description == 'Lunch at Chef Amin',
      );
      expect(edited.type, TransactionType.income);
      expect(edited.amount.minorUnits, 12000, reason: 'sign follows the type');
    });

    testWidgets('a category past the first group is reached through More', (
      tester,
    ) async {
      // The form shows the first group for the chosen side and *More*
      // opens the rest (Release 2 Phase E): twenty-one tiles is seven
      // rows on a phone and pushed the save button off the screen.
      //
      // So a less common category costs two taps, and this is the only
      // test that takes that path -- every other one here picks
      // something the form already shows, which is how it would have
      // shipped untested.
      final harness = await TransactionsHarness.pump(tester);
      await openEditor(tester);

      await tester.tap(find.text('Income'));
      await tester.pumpAndSettle();
      expect(
        find.text('Gift'),
        findsNothing,
        reason: 'it is not in the first group, so it is behind More',
      );

      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gift'));
      await tester.pumpAndSettle();

      // The sheet closes and the choice is on the form.
      expect(find.text('All categories'), findsNothing);

      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      final edited = harness.repository.all.firstWhere(
        (t) => t.description == 'Lunch at Chef Amin',
      );
      expect(edited.categoryId, 'gift');
    });
  });

  group('deleting', () {
    Future<void> openDetail(WidgetTester tester) async {
      await tester.tap(find.text('Lunch at Chef Amin'));
      await tester.pumpAndSettle();
    }

    testWidgets('asks before removing anything', (tester) async {
      final harness = await TransactionsHarness.pump(tester);
      final before = harness.repository.all.length;

      await openDetail(tester);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Delete this transaction?'), findsOneWidget);
      expect(
        find.textContaining('removed from your transaction history'),
        findsOneWidget,
      );
      expect(harness.repository.all, hasLength(before));
    });

    testWidgets('cancelling keeps the transaction', (tester) async {
      final harness = await TransactionsHarness.pump(tester);
      final before = harness.repository.all.length;

      await openDetail(tester);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(harness.repository.all, hasLength(before));
      expect(find.text('Lunch at Chef Amin'), findsWidgets);
    });

    testWidgets('confirming removes it from the list and the totals', (
      tester,
    ) async {
      final harness = await TransactionsHarness.pump(tester);
      final before = harness.repository.all.length;

      await openDetail(tester);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      // The dialog's own Delete, which sits above the sheet's.
      await tester.tap(find.widgetWithText(AppButton, 'Delete').last);
      await tester.pumpAndSettle();

      expect(harness.repository.all, hasLength(before - 1));
      expect(find.text('Lunch at Chef Amin'), findsNothing);
      expect(find.text('Transaction deleted'), findsOneWidget);
    });

    testWidgets('deleting the last one shows the empty account state', (
      tester,
    ) async {
      await TransactionsHarness.pump(
        tester,
        seed: [
          Transaction.create(
            id: 'only',
            type: TransactionType.expense,
            magnitudeMinorUnits: 5000,
            categoryId: 'food',
            categoryLabel: 'Food',
            description: 'The only one',
            date: TransactionsHarness.now,
            createdAt: TransactionsHarness.now,
          ),
        ],
      );

      await tester.tap(find.text('The only one'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppButton, 'Delete').last);
      await tester.pumpAndSettle();

      expect(find.text('No transactions yet'), findsOneWidget);
    });
  });
}

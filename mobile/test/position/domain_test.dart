import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/money/money.dart';
import 'package:lifepilot_finance/features/position/domain/position.dart';
import 'package:material_ui/material_ui.dart';

final AppStrings en = lookupAppStrings(const Locale('en'));
final AppStrings sw = lookupAppStrings(const Locale('sw'));

FinancialAccount account({
  String id = '1',
  String type = AccountTypes.bank,
  int minor = 450000,
  String institution = 'CRDB Bank',
}) => FinancialAccount(
  id: id,
  name: 'CRDB current',
  accountType: type,
  currentBalance: Money(minor, currency: Currency.tzs),
  openedOn: DateTime(2026, 1, 15),
  institution: institution,
);

PositionAsset asset({
  String id = '3',
  String category = AssetCategories.land,
  int minor = 28000000,
}) => PositionAsset(
  id: id,
  name: 'Plot, Mbezi Beach',
  category: category,
  value: Money(minor, currency: Currency.tzs),
  valuedOn: DateTime(2026, 10, 20),
);

Liability debt({
  String id = '5',
  String category = LiabilityCategories.mortgage,
  int minor = 11800000,
  int rate = 1550,
  String repayment = '',
}) => Liability(
  id: id,
  name: 'NMB home loan',
  category: category,
  outstanding: Money(minor, currency: Currency.tzs),
  original: Money(40000000, currency: Currency.tzs),
  openedOn: DateTime(2022, 1, 5),
  lender: 'NMB Bank',
  repayment: repayment,
  interestRateBasisPoints: rate,
);

PositionTotals totals({
  int assets = 38825000,
  int liabilities = 11800000,
  bool balances = true,
}) => PositionTotals(
  assets: Money(assets, currency: Currency.tzs),
  liabilities: Money(liabilities, currency: Currency.tzs),
  netWorth: Money(assets - liabilities, currency: Currency.tzs),
  balances: balances,
);

PositionEntry entry({
  String id = '100',
  String source = EntrySources.opening,
  String? reverses,
}) => PositionEntry(
  id: id,
  entryDate: DateTime(2026, 1, 15),
  source: source,
  memo: 'CRDB current',
  reference: 'account:1',
  reversesId: reverses,
  lines: const [],
);

/// The rules this feature keeps in Dart, and the one line that divides.
///
/// Almost nothing is decided here: the balances, the totals and whether
/// the equation holds all come down the wire computed, which is Rule 1.
/// What is left are the few questions about a record that only the screen
/// showing it needs answered — *has anybody said what is in this?*, *is
/// this asset probably the same money as that account?*, *what is 1550
/// basis points as a percentage?* — and this file is them.
void main() {
  group('a record with no balance', () {
    test('is unopened rather than empty, in all three kinds', () {
      // R94's distinction, and the one that most needs stating: a reader
      // has to be able to tell *nobody has said what is in this account*
      // from *there is nothing in it*. The screens show a sentence for
      // the first and a figure for the second.
      expect(account(minor: 0).isUnopened, isTrue);
      expect(asset(minor: 0).isUnopened, isTrue);
      expect(debt(minor: 0).isUnopened, isTrue);

      expect(account().isUnopened, isFalse);
      expect(asset().isUnopened, isFalse);
      expect(debt().isUnopened, isFalse);
    });

    test('is counted by the hub so it can be finished later', () {
      final position = FinancialPosition(
        totals: [totals()],
        accounts: [account(minor: 0), account(id: '2')],
        assets: [asset(minor: 0)],
        liabilities: [debt()],
        isEmpty: false,
      );

      // §7: a category may be skipped and completed later, so the count
      // is how the flow is re-entered rather than restarted.
      expect(position.unopened, 2);
    });
  });

  group('an asset that may already be an account', () {
    test('is the two categories that hold money, and only those', () {
      // §5's "do not duplicate cash and bank balances already represented
      // by financial accounts". Land cannot be a bank balance; a cash
      // equivalent can be exactly one.
      expect(asset(category: AssetCategories.cashEquivalent)
          .mayDuplicateAnAccount, isTrue);
      expect(asset(category: AssetCategories.savingsInvestment)
          .mayDuplicateAnAccount, isTrue);

      for (final category in AssetCategories.ids) {
        if (AssetCategories.overlapsAccounts.contains(category)) continue;
        expect(
          asset(category: category).mayDuplicateAnAccount,
          isFalse,
          reason: category,
        );
      }
    });

    test('is only a warning while there are accounts to duplicate', () {
      final alone = FinancialPosition(
        totals: [totals()],
        accounts: const [],
        assets: [asset(category: AssetCategories.cashEquivalent)],
        liabilities: const [],
        isEmpty: false,
      );

      // The server decides this — `possibleDuplicates` arrives on the
      // wire — and an empty list is what a position with no accounts
      // gets. Warning about a duplicate of nothing would teach somebody
      // to ignore the warning.
      expect(alone.possibleDuplicates, isEmpty);
    });
  });

  group('a rate', () {
    test('is basis points, written as a percentage once', () {
      // The only division in this feature, and the reason the rate is
      // stored as an integer: 15.5% is 1550, and a float would have been
      // the one figure on a loan that drifts.
      expect(debt(rate: 1550).ratePercent, '15.5');
      expect(debt(rate: 1200).ratePercent, '12');
      expect(debt(rate: 725).ratePercent, '7.25');
      expect(debt(rate: 10000).ratePercent, '100');
    });

    test('is absent rather than zero when nobody gave one', () {
      // A loan at 0% and a loan whose rate nobody recorded are different
      // facts, and a row showing *0%* claims the first.
      expect(debt(rate: 0).hasRate, isFalse);
      expect(debt(rate: 1).hasRate, isTrue);
    });
  });

  group('an entry', () {
    test('can be reversed unless it is itself a reversal', () {
      // Undoing an undo is a third entry that says nothing, and the
      // server refuses it — so the screen does not offer it.
      expect(entry().canBeReversed, isTrue);
      expect(entry(source: EntrySources.valuation).canBeReversed, isTrue);
      expect(entry(source: EntrySources.reversal).canBeReversed, isFalse);
    });

    test('knows which side a line fell on', () {
      const line = PositionLine(
        ledgerAccountName: 'CRDB current',
        classification: 'asset',
        debit: Money(450000, currency: Currency.tzs),
        credit: Money(0, currency: Currency.tzs),
      );

      expect(line.isDebit, isTrue);
      expect(line.amount.minorUnits, 450000);
    });
  });

  group('the words', () {
    test('every id a form can send has one, in both languages', () {
      // The ARB gate catches a key in one language and not the other;
      // this catches an **id** with no key at all, which reads as
      // translated because the fallback is a de-slugged English word.
      for (final id in AccountTypes.ids) {
        expect(PositionLabels.accountType(en, id), isNotEmpty, reason: id);
        expect(
          PositionLabels.accountType(sw, id),
          isNot(PositionLabels.accountType(en, id)),
          reason: '$id reads the same in both languages',
        );
      }
      for (final id in AssetCategories.ids) {
        expect(PositionLabels.assetCategory(en, id), isNotEmpty, reason: id);
      }
      for (final id in LiabilityCategories.ids) {
        expect(
          PositionLabels.liabilityCategory(en, id),
          isNotEmpty,
          reason: id,
        );
      }
      for (final id in EntrySources.ids) {
        expect(PositionLabels.source(en, id), isNotEmpty, reason: id);
      }
    });

    test('an id this build has never heard of falls back to the server', () {
      // The `/document-kinds/` arrangement: the vocabulary comes down the
      // wire so a build talking to a newer server offers its seventh
      // category. This build has no word for it, so the server's travels
      // too.
      expect(
        PositionLabels.accountType(en, 'crypto', fallback: 'Crypto wallet'),
        'Crypto wallet',
      );
      expect(
        PositionLabels.assetCategory(en, 'livestock', fallback: 'Livestock'),
        'Livestock',
      );
    });

    test('and every id has an icon', () {
      for (final id in [
        ...AccountTypes.ids,
        ...AssetCategories.ids,
        ...LiabilityCategories.ids,
      ]) {
        expect(PositionLabels.iconFor(id), isNotNull, reason: id);
      }
    });
  });

  group('the totals', () {
    test('report one currency each and never a sum of two', () {
      final position = FinancialPosition(
        totals: [
          totals(),
          PositionTotals(
            assets: const Money(120000, currency: Currency.usd),
            liabilities: const Money(0, currency: Currency.usd),
            netWorth: const Money(120000, currency: Currency.usd),
            balances: true,
          ),
        ],
        accounts: [account()],
        assets: const [],
        liabilities: const [],
        isEmpty: false,
      );

      // Rule 2: currencies are never summed. One entry per currency, and
      // a screen that wanted a single figure would have to invent an
      // exchange rate — which this phase deliberately does not have.
      expect(position.totals.map((row) => row.currency), ['TZS', 'USD']);
      expect(position.isBalanced, isTrue);
    });

    test('are out of balance if any single currency is', () {
      final position = FinancialPosition(
        totals: [totals(), totals(balances: false)],
        accounts: const [],
        assets: const [],
        liabilities: const [],
        isEmpty: false,
      );

      expect(position.isBalanced, isFalse);
    });
  });

  group('a draft', () {
    test('knows whether it has a name, which is the one required field', () {
      expect(
        AccountDraft(
          name: '   ',
          accountType: AccountTypes.bank,
          currency: Currency.tzs.code,
          openedOn: DateTime(2026, 1, 15),
        ).hasName,
        isFalse,
      );
      expect(
        AssetDraft(
          name: 'Plot',
          category: AssetCategories.land,
          currency: Currency.tzs.code,
          valuedOn: DateTime(2026, 1, 15),
          valueMinor: 0,
        ).hasName,
        isTrue,
      );
    });
  });
}

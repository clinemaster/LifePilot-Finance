/// What somebody owns, what they owe, and what that makes them worth.
///
/// Release 2 Phase I. Every figure in this file arrives **computed**: a
/// balance is summed from journal lines on the server, net worth is
/// `positions.net_worth`, and whether the books balance is
/// `positions.equation_holds`. Nothing here adds, subtracts or compares a
/// minor-unit value, which is Rule 1 in the one module where getting it
/// wrong would be least visible — a wrong net worth looks exactly like a
/// right one.
///
/// `test/position/architecture_test.dart` fails the build on arithmetic
/// over a `*Minor` value anywhere under `features/position/`.
library;

import 'package:material_ui/material_ui.dart';

import '../../../core/design_system/design_system.dart';
import '../../../core/l10n/strings.dart';

/// A kind of financial account, as the server names it.
///
/// Ids, never labels. The words come from the ARB — see
/// [PositionLabels] — with the server's label as the fallback for an id a
/// newer server knows and this build does not. That is
/// `DocumentKindLabels`' arrangement, and risk R78 is why: a label the
/// server wrote is English always, so a build that showed it would put an
/// English word on a Kiswahili screen.
abstract final class AccountTypes {
  const AccountTypes._();

  static const String cash = 'cash';
  static const String bank = 'bank';
  static const String mobileMoney = 'mobile_money';
  static const String savings = 'savings';
  static const String investment = 'investment';
  static const String other = 'other';

  /// The order a picker offers them in, which is the server's.
  static const List<String> ids = [
    cash,
    bank,
    mobileMoney,
    savings,
    investment,
    other,
  ];
}

abstract final class AssetCategories {
  const AssetCategories._();

  static const String cashEquivalent = 'cash_equivalent';
  static const String savingsInvestment = 'savings_investment';
  static const String land = 'land';
  static const String building = 'building';
  static const String vehicle = 'vehicle';
  static const String equipment = 'equipment';
  static const String other = 'other';

  static const List<String> ids = [
    cashEquivalent,
    savingsInvestment,
    land,
    building,
    vehicle,
    equipment,
    other,
  ];

  /// The categories a financial account already represents.
  ///
  /// Recording a bank balance as an account **and** as a cash asset is the
  /// commonest way a position comes out wrong, and it is an honest
  /// mistake: both are true statements about the same money. The server
  /// reports it rather than refusing it — somebody may hold cash in a tin
  /// that is in no account they have recorded — and the review step says
  /// so in words.
  static const List<String> overlapsAccounts = [cashEquivalent, savingsInvestment];
}

abstract final class LiabilityCategories {
  const LiabilityCategories._();

  static const String bankLoan = 'bank_loan';
  static const String personalLoan = 'personal_loan';
  static const String mortgage = 'mortgage';
  static const String vehicleFinance = 'vehicle_finance';
  static const String creditCard = 'credit_card';
  static const String other = 'other';

  static const List<String> ids = [
    bankLoan,
    personalLoan,
    mortgage,
    vehicleFinance,
    creditCard,
    other,
  ];
}

/// Why an entry exists, for the audit history.
abstract final class EntrySources {
  const EntrySources._();

  static const String opening = 'opening';
  static const String valuation = 'valuation';
  static const String adjustment = 'adjustment';
  static const String reversal = 'reversal';

  /// Release 2 Phase L, §10. Both halves of a currency exchange, and the
  /// fee entry beside them, carry this.
  static const String exchange = 'currency_exchange';

  /// The seven a transaction posts (Release 2 Phase J).
  ///
  /// The source of a transaction's entry is the **event**, not the word
  /// "transaction": a reader of the history is asking what happened, and
  /// *Loan repayment* answers that where *Transaction* would make them
  /// open the entry and work it out from the accounts it touched.
  static const String incomeReceived = 'income';
  static const String expensePaid = 'expense';
  static const String transfer = 'transfer';
  static const String loanDisbursement = 'loan_disbursement';
  static const String loanRepayment = 'loan_repayment';
  static const String assetPurchase = 'asset_purchase';
  static const String assetSale = 'asset_sale';

  /// The seven, in the order §3 of the directive lists them.
  static const List<String> events = [
    incomeReceived,
    expensePaid,
    transfer,
    loanDisbursement,
    loanRepayment,
    assetPurchase,
    assetSale,
  ];

  /// All eleven `positions.SOURCES` holds, so a twelfth arriving without
  /// a word for it fails a test rather than reaching a screen as a slug.
  static const List<String> ids = [
    opening,
    valuation,
    adjustment,
    reversal,
    ...events,
  ];
}

/// Which kind of record an opening balance is being recorded against.
///
/// The three keys `services.OPENING_TARGETS` holds. A closed set, so the
/// setup flow cannot send a fourth.
abstract final class RecordKinds {
  const RecordKinds._();

  static const String account = 'account';
  static const String asset = 'asset';
  static const String liability = 'liability';
}

/// One of the account's financial accounts.
class FinancialAccount {
  const FinancialAccount({
    required this.id,
    required this.name,
    required this.accountType,
    required this.currentBalance,
    required this.openedOn,
    this.institution = '',
    this.description = '',
    this.isActive = true,
  });

  final String id;
  final String name;
  final String accountType;

  /// What the ledger says it holds. **Never stored** server-side — it is
  /// summed from the entries behind it, so this figure and the history
  /// cannot disagree.
  final Money currentBalance;

  final DateTime openedOn;
  final String institution;
  final String description;
  final bool isActive;

  /// Whether this kind of account names a provider.
  ///
  /// Cash in a tin has none, and a form asking for one would be asking a
  /// question with no answer.
  bool get namesAnInstitution => const {
    AccountTypes.bank,
    AccountTypes.mobileMoney,
    AccountTypes.savings,
    AccountTypes.investment,
  }.contains(accountType);

  /// Whether an opening balance has been recorded yet.
  ///
  /// Read from the balance rather than from a flag, which is the one
  /// place that could lie: a record set up and skipped during setup has
  /// no entries, so its balance is zero and the setup flow knows there is
  /// still something to ask for.
  bool get isUnopened => currentBalance.isZero;
}

/// Something the account owns that is not a financial account.
class PositionAsset {
  const PositionAsset({
    required this.id,
    required this.name,
    required this.category,
    required this.value,
    required this.valuedOn,
    this.description = '',
    this.acquiredOn,
    this.isActive = true,
    this.documentIds = const [],
  });

  final String id;
  final String name;
  final String category;

  /// What it is worth, as last valued. Summed from the ledger.
  final Money value;

  final DateTime valuedOn;
  final String description;
  final DateTime? acquiredOn;
  final bool isActive;

  /// Scans in Smart Wallet that support this valuation — a title deed, a
  /// logbook. Ids only: the bytes stay in the wallet (decision D67).
  final List<String> documentIds;

  bool get isUnopened => value.isZero;

  /// Whether this probably duplicates money already in an account.
  bool get mayDuplicateAnAccount =>
      AssetCategories.overlapsAccounts.contains(category);
}

/// Something the account owes.
class Liability {
  const Liability({
    required this.id,
    required this.name,
    required this.category,
    required this.outstanding,
    required this.original,
    required this.openedOn,
    this.lender = '',
    this.description = '',
    this.repayment = '',
    this.interestRateBasisPoints = 0,
    this.isActive = true,
  });

  final String id;
  final String name;
  final String category;

  /// What is left to pay. Summed from the ledger.
  final Money outstanding;

  /// What was borrowed. A fact about the loan that does not change, and a
  /// different one from [outstanding] — a mortgage taken out at 40,000,000
  /// with 12,000,000 left is one record with both numbers, and only the
  /// second belongs in the position.
  final Money original;

  final DateTime openedOn;
  final String lender;
  final String description;
  final String repayment;

  /// Hundredths of a percent, so 12.5% is 1250.
  ///
  /// **Not a double**, which is the point: a rate is the one field on a
  /// loan that would otherwise have reintroduced a float, and Rule 2's
  /// discipline is integers at every boundary.
  ///
  /// Zero means nobody said. An interest-free loan from a relative is a
  /// real liability, and the two cases read the same to anybody looking
  /// at the figure.
  final int interestRateBasisPoints;

  final bool isActive;

  bool get isUnopened => outstanding.isZero;

  bool get hasRate => interestRateBasisPoints > 0;

  /// The rate as it is written, built by the server's own arithmetic.
  ///
  /// `1550` becomes `15.5`. This is a **format**, not a derivation — the
  /// same exemption `readableBytes` has in the wallet — and it is the one
  /// place in this feature that divides anything.
  String get ratePercent {
    final whole = interestRateBasisPoints ~/ 100;
    final fraction = interestRateBasisPoints % 100;
    if (fraction == 0) return '$whole';
    final written = fraction.toString().padLeft(2, '0');
    return '$whole.${written.endsWith('0') ? written[0] : written}';
  }

  /// Whether this kind of debt carries a repayment schedule worth asking
  /// about on a form.
  bool get hasRepaymentTerms => const {
    LiabilityCategories.bankLoan,
    LiabilityCategories.personalLoan,
    LiabilityCategories.mortgage,
    LiabilityCategories.vehicleFinance,
  }.contains(category);
}

/// One currency's worth of position.
///
/// There is one of these per currency and they are **never summed**:
/// there are no exchange rates in this product, so two currencies are two
/// positions reported side by side. `reports.py` already refuses the same
/// addition for its own totals.
class PositionTotals {
  const PositionTotals({
    required this.assets,
    required this.liabilities,
    required this.netWorth,
    required this.balances,
  });

  final Money assets;
  final Money liabilities;
  final Money netWorth;

  /// Whether `assets = liabilities + net worth` held for this currency.
  ///
  /// Computed on the server rather than asserted, and shown rather than
  /// hidden: a ledger that somehow went out of balance says so on the
  /// screen that reads it, instead of quietly reporting a wrong figure.
  final bool balances;

  String get currency => netWorth.currency.code;
}

/// Everything, as the review step shows it.
class FinancialPosition {
  const FinancialPosition({
    this.totals = const [],
    this.accounts = const [],
    this.assets = const [],
    this.liabilities = const [],
    this.possibleDuplicates = const [],
    this.isEmpty = true,
    this.asOf,
    this.openedAfter = const [],
    this.reportingCurrency,
    this.converted = const [],
    this.combined,
    this.unconvertible = const [],
  });

  final List<PositionTotals> totals;
  final List<FinancialAccount> accounts;
  final List<PositionAsset> assets;
  final List<Liability> liabilities;

  /// Assets the server thinks may already be counted as an account.
  final List<String> possibleDuplicates;

  final bool isEmpty;

  /// How many records were set up and left without a balance.
  ///
  /// What the setup flow's "finish this later" step counts. It is a
  /// **count of records**, not of money, so it adds nothing and breaks no
  /// rule.
  int get unopened =>
      accounts.where((row) => row.isUnopened).length +
      assets.where((row) => row.isUnopened).length +
      liabilities.where((row) => row.isUnopened).length;

  bool get isBalanced => totals.every((row) => row.balances);

  // --- Release 2 Phase J ---------------------------------------------

  /// The date this reading is of, or null for *now*.
  ///
  /// Null is what every reading before this phase was and what the hub
  /// still asks for. A screen showing a historical position says so, and
  /// this is how it knows to.
  final DateTime? asOf;

  /// Records that did not exist yet on [asOf].
  ///
  /// They are **still in the lists**, with a balance of nothing. §6 asks
  /// for a limitation to be disclosed rather than invented, and a reader
  /// who sees an account at zero with a note saying it was not open yet
  /// knows more than one who sees a shorter list.
  final List<String> openedAfter;

  bool get isHistorical => asOf != null;

  bool get namesRecordsOpenedLater => openedAfter.isNotEmpty;

  /// The currency the figures were also stated in, or null.
  ///
  /// Null means nobody asked for one, which is not the same as asking and
  /// getting nothing back — that is [unconvertible].
  final String? reportingCurrency;

  /// Each currency's figures, stated in [reportingCurrency].
  ///
  /// Beside [totals] and never in place of them: §8 asks for the original
  /// amount and currency to be preserved, so both travel and a screen
  /// shows which is which.
  final List<ConvertedTotals> converted;

  /// The sum of [converted], or null when anything could not be reached.
  ///
  /// Null is the honest answer rather than a smaller number: a combined
  /// total that silently dropped a currency with no rate would be exactly
  /// what §8's *avoid combining different currencies without conversion*
  /// forbids, wearing the clothes of an answer.
  final PositionTotals? combined;

  /// The currency pairs with no rate on record.
  final List<CurrencyPair> unconvertible;

  bool get isFullyConverted =>
      reportingCurrency != null && unconvertible.isEmpty;
}

/// One currency's figures, restated in another.
///
/// Carries the rate that made it, because §8 asks for the rate and its
/// effective date to be recorded and because a converted figure nobody can
/// check is a figure nobody should trust.
class ConvertedTotals {
  const ConvertedTotals({
    required this.fromCurrency,
    required this.assets,
    required this.liabilities,
    required this.netWorth,
    this.rate,
  });

  final String fromCurrency;
  final Money assets;
  final Money liabilities;
  final Money netWorth;

  /// Null when nothing was converted — the figures were already in the
  /// reporting currency. A reader has to be able to tell that from a
  /// conversion.
  final AppliedRate? rate;

  bool get wasConverted => rate != null;
}

/// The rate a conversion used, and the day it was in force.
class AppliedRate {
  const AppliedRate({
    required this.fromMinor,
    required this.toMinor,
    required this.effectiveOn,
  });

  final int fromMinor;
  final int toMinor;
  final DateTime effectiveOn;
}

/// Two currencies with nothing between them.
class CurrencyPair {
  const CurrencyPair({required this.from, required this.to});

  final String from;
  final String to;
}

/// What one currency was worth in another, on a day somebody recorded.
///
/// **Two integers, each in its own currency's minor unit**: *1 USD = 2,550
/// TZS* is `fromMinor: 100, toMinor: 2550`. Rule 2 applied to something
/// that is not money — there is no scale for a reader to agree on, a
/// currency with no subunit needs no special case, and it is exactly what
/// a bureau's board says, so somebody can check it against what they were
/// told.
class ExchangeRate {
  const ExchangeRate({
    required this.id,
    required this.source,
    required this.target,
    required this.fromMinor,
    required this.toMinor,
    required this.effectiveOn,
    this.note = '',
  });

  final String id;
  final Currency source;
  final Currency target;
  final int fromMinor;
  final int toMinor;
  final DateTime effectiveOn;
  final String note;

  /// The two sides as money, so a screen can render *TSh 2,550* for
  /// *US\$ 1.00* without doing the formatting itself.
  Money get from => Money(fromMinor, currency: source);
  Money get to => Money(toMinor, currency: target);
}

/// What a rate says, before it has been recorded.
class RateDraft {
  const RateDraft({
    required this.source,
    required this.target,
    required this.fromMinor,
    required this.toMinor,
    required this.effectiveOn,
    this.note = '',
  });

  final String source;
  final String target;
  final int fromMinor;
  final int toMinor;
  final DateTime effectiveOn;
  final String note;

  bool get isPair => source != target;
  bool get hasFigures => fromMinor > 0 && toMinor > 0;
}

/// Changing one of somebody's own currencies for another (§10).
///
/// Release 2 Phase L. **Both amounts, never a rate**: what somebody was
/// actually given is the fact worth storing, and the rate it implies is
/// readable from the two. Deriving one from the other here would make a
/// stored figure depend on arithmetic done in the app, which is Rule 1
/// pointing the other way.
class ExchangeDraft {
  const ExchangeDraft({
    required this.fromAccountId,
    required this.toAccountId,
    required this.fromMinor,
    required this.toMinor,
    required this.effectiveOn,
    this.feeMinor = 0,
    this.feeCategory = '',
    this.memo = '',
  });

  final String fromAccountId;
  final String toAccountId;

  /// What leaves the source account, in **its** currency's minor units.
  final int fromMinor;

  /// What arrives in the destination account, in **its** currency's.
  final int toMinor;

  final DateTime effectiveOn;

  /// Taken from the **source** account, because that is where it was
  /// charged. §10 asks for fees to be recorded separately as expenses,
  /// and the server posts this as an ordinary expense rather than folding
  /// it into either half of the exchange.
  final int feeMinor;

  final String feeCategory;
  final String memo;

  /// Whether the form has enough to send.
  ///
  /// Two different accounts and two positive amounts. Whether the two are
  /// in **different currencies** is the server's to refuse — the app
  /// knows each account's currency and could check, and the screen does
  /// so it can say something useful before a round trip, but the rule
  /// lives in one place and that place is the engine.
  bool get isComplete =>
      fromAccountId.isNotEmpty &&
      toAccountId.isNotEmpty &&
      fromAccountId != toAccountId &&
      fromMinor > 0 &&
      toMinor > 0;
}

/// What the server wrote for one exchange.
///
/// Three entry ids at most, because §10's one financial event is two
/// balanced entries — one per currency, since an entry is
/// single-currency — plus a third for a fee. A screen shows what was
/// recorded rather than claiming the ledger moved and hoping.
class ExchangeResult {
  const ExchangeResult({
    required this.group,
    required this.fromEntryId,
    required this.toEntryId,
    required this.fromCurrency,
    required this.toCurrency,
    required this.fromMinor,
    required this.toMinor,
    this.feeEntryId,
    this.feeMinor = 0,
  });

  /// The id both halves carry, so the two can be found as one event.
  final String group;

  final String fromEntryId;
  final String toEntryId;

  /// Null where no fee was charged, which is the ordinary case.
  final String? feeEntryId;

  final String fromCurrency;
  final String toCurrency;
  final int fromMinor;
  final int toMinor;
  final int feeMinor;

  bool get hadFee => (feeEntryId ?? '').isNotEmpty && feeMinor > 0;
}

/// What checking the books against themselves found.
///
/// Five lists, each a different way for a ledger to be wrong — named
/// separately rather than merged, because what somebody does about an
/// unposted transaction and about an unbalanced entry are not the same
/// thing.
class PositionReconciliation {
  const PositionReconciliation({
    required this.isReconciled,
    this.asOf,
    this.entriesChecked = 0,
    this.ledgerAccountsChecked = 0,
    this.currenciesChecked = 0,
    this.totals = const [],
    this.unbalancedEntries = const [],
    this.orphanedLines = const [],
    this.unpostedTransactions = const [],
    this.doubledTransactions = const [],
    this.currenciesOutOfBalance = const [],
  });

  /// The one question, answered once, so a screen does not have to decide
  /// which of five lists makes a ledger wrong.
  final bool isReconciled;

  final DateTime? asOf;
  final int entriesChecked;
  final int ledgerAccountsChecked;
  final int currenciesChecked;
  final List<PositionTotals> totals;

  final List<String> unbalancedEntries;
  final List<String> orphanedLines;

  /// Confirmed transactions naming an account with nothing standing in
  /// the books — what a crashed worker or a restored backup looks like.
  final List<UnpostedTransaction> unpostedTransactions;

  /// More than one standing entry under one transaction — what a broken
  /// idempotency guard looks like.
  final List<String> doubledTransactions;

  final List<String> currenciesOutOfBalance;

  /// How many things are wrong, for a screen that wants one number.
  int get problemCount =>
      unbalancedEntries.length +
      orphanedLines.length +
      unpostedTransactions.length +
      doubledTransactions.length +
      currenciesOutOfBalance.length;
}

/// A transaction the books have never heard of.
class UnpostedTransaction {
  const UnpostedTransaction({
    required this.transactionId,
    required this.date,
    required this.amount,
    this.description = '',
  });

  final String transactionId;
  final DateTime date;
  final Money amount;
  final String description;
}

/// One line of one entry, for the audit history.
class PositionLine {
  const PositionLine({
    required this.ledgerAccountName,
    required this.classification,
    required this.debit,
    required this.credit,
    this.memo = '',
  });

  final String ledgerAccountName;
  final String classification;

  /// One of these is zero. Which one says what the line did — an asset
  /// grows on the debit side, a liability and equity on the credit side.
  final Money debit;
  final Money credit;

  final String memo;

  bool get isDebit => !debit.isZero;

  /// The figure, whichever side it is on.
  Money get amount => isDebit ? debit : credit;
}

/// One posting, for the audit history §8 asks for.
class PositionEntry {
  const PositionEntry({
    required this.id,
    required this.entryDate,
    required this.source,
    this.memo = '',
    this.reference = '',
    this.reversesId,
    this.lines = const [],
  });

  final String id;

  /// The day it took effect, which is not the day it was typed.
  final DateTime entryDate;

  final String source;
  final String memo;
  final String reference;

  /// The entry this one undoes, when it is a reversal.
  final String? reversesId;

  final List<PositionLine> lines;

  bool get isReversal => source == EntrySources.reversal;

  /// Whether a *reversal* can still be offered for this entry.
  ///
  /// A reversal cannot itself be reversed — the server refuses it — and
  /// offering a button that would be refused is an affordance that lies.
  /// Whether this entry has *already* been reversed is a question only
  /// the server can answer, so that refusal arrives as a sentence.
  bool get canBeReversed => !isReversal;
}

/// What a form sends to open an account.
class AccountDraft {
  const AccountDraft({
    required this.name,
    required this.accountType,
    required this.currency,
    required this.openedOn,
    this.institution = '',
    this.description = '',
    this.openingBalanceMinor = 0,
  });

  final String name;
  final String accountType;
  final String currency;
  final DateTime openedOn;
  final String institution;
  final String description;

  /// May be negative: an overdrawn current account is a real opening
  /// position, and refusing it would make somebody record a liability for
  /// money they have simply spent.
  final int openingBalanceMinor;

  bool get hasName => name.trim().isNotEmpty;
}

class AssetDraft {
  const AssetDraft({
    required this.name,
    required this.category,
    required this.currency,
    required this.valuedOn,
    this.description = '',
    this.valueMinor = 0,
    this.acquiredOn,
  });

  final String name;
  final String category;
  final String currency;
  final DateTime valuedOn;
  final String description;
  final int valueMinor;
  final DateTime? acquiredOn;

  bool get hasName => name.trim().isNotEmpty;
}

class LiabilityDraft {
  const LiabilityDraft({
    required this.name,
    required this.category,
    required this.currency,
    required this.openedOn,
    this.lender = '',
    this.description = '',
    this.repayment = '',
    this.originalMinor = 0,
    this.outstandingMinor = 0,
    this.interestRateBasisPoints = 0,
  });

  final String name;
  final String category;
  final String currency;
  final DateTime openedOn;
  final String lender;
  final String description;
  final String repayment;
  final int originalMinor;
  final int outstandingMinor;
  final int interestRateBasisPoints;

  bool get hasName => name.trim().isNotEmpty;
}

/// The words for an id, in the reader's own language.
///
/// This build's word always wins and the server's is the fallback, which
/// is `DocumentKindLabels`' rule and risk R78's lesson: a server label is
/// English always, so showing it would put an English word on a Kiswahili
/// screen. A server that gains a seventh asset category is still readable
/// — as the server's English — until this build learns the word.
abstract final class PositionLabels {
  const PositionLabels._();

  static String accountType(AppStrings strings, String id, {String fallback = ''}) =>
      switch (id) {
        AccountTypes.cash => strings.positionAccountCash,
        AccountTypes.bank => strings.positionAccountBank,
        AccountTypes.mobileMoney => strings.positionAccountMobileMoney,
        AccountTypes.savings => strings.positionAccountSavings,
        AccountTypes.investment => strings.positionAccountInvestment,
        AccountTypes.other => strings.positionKindOther,
        _ => fallback.isEmpty ? id : fallback,
      };

  static String assetCategory(
    AppStrings strings,
    String id, {
    String fallback = '',
  }) => switch (id) {
    AssetCategories.cashEquivalent => strings.positionAssetCash,
    AssetCategories.savingsInvestment => strings.positionAssetSavings,
    AssetCategories.land => strings.positionAssetLand,
    AssetCategories.building => strings.positionAssetBuilding,
    AssetCategories.vehicle => strings.positionAssetVehicle,
    AssetCategories.equipment => strings.positionAssetEquipment,
    AssetCategories.other => strings.positionKindOther,
    _ => fallback.isEmpty ? id : fallback,
  };

  static String liabilityCategory(
    AppStrings strings,
    String id, {
    String fallback = '',
  }) => switch (id) {
    LiabilityCategories.bankLoan => strings.positionDebtBankLoan,
    LiabilityCategories.personalLoan => strings.positionDebtPersonalLoan,
    LiabilityCategories.mortgage => strings.positionDebtMortgage,
    LiabilityCategories.vehicleFinance => strings.positionDebtVehicle,
    LiabilityCategories.creditCard => strings.positionDebtCreditCard,
    LiabilityCategories.other => strings.positionKindOther,
    _ => fallback.isEmpty ? id : fallback,
  };

  static String source(AppStrings strings, String id) => switch (id) {
    EntrySources.opening => strings.positionSourceOpening,
    EntrySources.valuation => strings.positionSourceValuation,
    EntrySources.adjustment => strings.positionSourceAdjustment,
    EntrySources.reversal => strings.positionSourceReversal,
    _ => id,
  };

  /// The icon a kind wears, so a list reads at a glance.
  static IconData iconFor(String id) => switch (id) {
    AccountTypes.cash => AppIcons.currency,
    AccountTypes.bank => AppIcons.bank,
    AccountTypes.mobileMoney => AppIcons.mobileMoney,
    AccountTypes.savings || AssetCategories.savingsInvestment => AppIcons.goals,
    AccountTypes.investment => AppIcons.insights,
    AssetCategories.cashEquivalent => AppIcons.currency,
    AssetCategories.land => AppIcons.land,
    AssetCategories.building => AppIcons.building,
    AssetCategories.vehicle || LiabilityCategories.vehicleFinance => AppIcons.car,
    AssetCategories.equipment => AppIcons.equipment,
    LiabilityCategories.bankLoan || LiabilityCategories.personalLoan =>
      AppIcons.loan,
    LiabilityCategories.mortgage => AppIcons.building,
    LiabilityCategories.creditCard => AppIcons.creditCard,
    _ => AppIcons.other,
  };
}

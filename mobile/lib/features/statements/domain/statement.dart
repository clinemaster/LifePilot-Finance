import '../../../core/money/money.dart';

/// What a statement covers.
///
/// Release 2 Phase K §5. The server's `periods.STATEMENT_KINDS`, minus
/// the two it refuses: an income statement for a Tuesday is a thing the
/// arithmetic allows and nobody wants, so `day` and `week` are not here
/// and the picker cannot offer them.
abstract final class StatementPeriods {
  const StatementPeriods._();

  static const String month = 'month';
  static const String quarter = 'quarter';
  static const String half = 'half';
  static const String year = 'year';

  /// A span of **whole months**, first of one to last of another.
  ///
  /// What §5 calls a custom month-to-month period, and what carries its
  /// cross-year and multiple-consecutive-year examples: *November 2025 to
  /// February 2026* is one window, and so is *January 2024 to December
  /// 2026*. It is not [custom] with tidier edges — a reader of a
  /// statement headed *Jan–Jun 2026* is entitled to assume whole months,
  /// and `custom` makes no such promise.
  static const String months = 'months';

  /// Exactly two dates, whatever they are.
  static const String custom = 'custom';

  static const List<String> ids = [month, quarter, half, year, months, custom];

  /// Which take an anchor rather than a pair of dates.
  ///
  /// An anchor is any day inside the window, so the 17th resolves to the
  /// whole of that month and a picker never has to send the 1st.
  static bool isAnchored(String id) =>
      id == month || id == quarter || id == half || id == year;
}

/// The window a statement was asked for.
class StatementPeriod {
  const StatementPeriod({
    required this.kind,
    required this.start,
    required this.end,
  });

  final String kind;
  final DateTime start;
  final DateTime end;

  int get days => end.difference(start).inDays + 1;
}

/// One line of a statement: a category, and what it came to.
class StatementLine {
  const StatementLine({
    required this.amount,
    this.key = '',
    this.label = '',
    this.count = 0,
    this.ledgerAccountId = 0,
  });

  final Money amount;
  final String key;
  final String label;

  /// How many postings are behind it, so a reader can tell a line made of
  /// one entry from a line made of forty — and so a screen knows whether
  /// expanding it is worth offering.
  final int count;

  /// What a drill-through asks for. Zero where a line merges several
  /// accounts and there is nothing single to open.
  final int ledgerAccountId;

  bool get canBeOpened => ledgerAccountId > 0 && count > 0;
}

/// A group of lines with a subtotal.
class StatementSection {
  const StatementSection({
    required this.key,
    required this.label,
    required this.total,
    this.lines = const [],
  });

  final String key;
  final String label;
  final Money total;
  final List<StatementLine> lines;

  bool get hasLines => lines.isNotEmpty;
}

/// What was earned and spent over a period (§3).
class IncomeStatement {
  const IncomeStatement({
    required this.currency,
    required this.totalIncome,
    required this.totalExpenses,
    required this.net,
    required this.isSurplus,
    this.income = const [],
    this.expenses = const [],
  });

  final String currency;
  final List<StatementSection> income;
  final List<StatementSection> expenses;
  final Money totalIncome;
  final Money totalExpenses;

  /// `totalIncome − totalExpenses`, computed on the server.
  ///
  /// Read rather than derived here, which is Rule 1: if a figure appears
  /// on a screen, a report function produced it. Subtracting the two
  /// above would be a second place the formula lives.
  final Money net;

  /// Which word to put on [net]. *Surplus* and *deficit* are two names
  /// for one signed figure, and the server says which.
  final bool isSurplus;

  bool get isEmpty => income.isEmpty && expenses.isEmpty;
}

/// What was held and owed on one date (§4).
class PositionStatement {
  const PositionStatement({
    required this.currency,
    required this.totalAssets,
    required this.totalLiabilities,
    required this.netWorth,
    required this.balances,
    this.assets = const [],
    this.liabilities = const [],
  });

  final String currency;
  final List<StatementSection> assets;
  final List<StatementSection> liabilities;
  final Money totalAssets;
  final Money totalLiabilities;
  final Money netWorth;

  /// Whether `assets = liabilities + equity + income − expense` held.
  ///
  /// Shown rather than hidden when false: a ledger that somehow went out
  /// of balance says so on the screen that reads it, instead of quietly
  /// reporting a wrong net worth.
  final bool balances;

  bool get isEmpty => assets.isEmpty && liabilities.isEmpty;
}

/// Something a reader has to know before trusting the totals (§10).
class StatementNote {
  const StatementNote({
    required this.kind,
    required this.note,
    this.count = 0,
    this.code = '',
  });

  /// The stable value, for a screen that wants to **do** something about
  /// one — offer to open the unfiled transactions, say. Matching on the
  /// sentence would be a second copy of the catalogue in Dart.
  final String kind;

  /// Already worded by the server in the reader's language.
  final String note;

  final int count;
  final String code;

  static const String unposted = 'unposted_transactions';
  static const String staleValuation = 'stale_valuation';
  static const String unconverted = 'unconverted_currency';
  static const String outOfBalance = 'out_of_balance';

  /// The only one that makes a statement unreliable rather than merely
  /// incomplete. The others are things a reader can act on.
  bool get isSerious => kind == outOfBalance;
}

/// An income statement with its period and its notes.
class IncomeReport {
  const IncomeReport({
    required this.period,
    this.statements = const [],
    this.notes = const [],
    this.isReliable = true,
  });

  final StatementPeriod period;
  final List<IncomeStatement> statements;
  final List<StatementNote> notes;
  final bool isReliable;

  bool get isEmpty => statements.isEmpty;

  /// The first currency's statement, which is what a single-currency
  /// account always wants and what a screen shows first.
  IncomeStatement? get first => statements.isEmpty ? null : statements.first;
}

/// A statement of financial position with its date and its notes.
class PositionReport {
  const PositionReport({
    required this.asOf,
    this.statements = const [],
    this.notes = const [],
    this.isReliable = true,
  });

  final DateTime asOf;
  final List<PositionStatement> statements;
  final List<StatementNote> notes;
  final bool isReliable;

  bool get isEmpty => statements.isEmpty;

  PositionStatement? get first => statements.isEmpty ? null : statements.first;
}

/// What one figure did between two periods (§6).
class StatementChange {
  const StatementChange({
    required this.was,
    required this.now,
    required this.difference,
    this.percent,
    this.key = '',
    this.label = '',
  });

  final Money was;
  final Money now;
  final Money difference;

  /// **Null where the baseline was zero**, which is §6's own requirement:
  /// all three available answers are worse than silence — 0% says nothing
  /// changed, and 100% or infinity say something a reader takes as
  /// measured. [difference] is always there and always true.
  final double? percent;

  final String key;
  final String label;

  bool get grew => difference.minorUnits > 0;
  bool get isUnchanged => difference.minorUnits == 0;
  bool get hasPercent => percent != null;
}

/// Two periods, and what the later has to say about the earlier.
class ComparativeReport {
  const ComparativeReport({
    required this.period,
    required this.against,
    this.changes = const [],
  });

  final StatementPeriod period;
  final StatementPeriod against;
  final List<CurrencyComparison> changes;

  bool get isEmpty => changes.isEmpty;

  CurrencyComparison? get first => changes.isEmpty ? null : changes.first;
}

/// One currency's before and after.
class CurrencyComparison {
  const CurrencyComparison({
    required this.currency,
    required this.income,
    required this.expenses,
    required this.net,
    required this.assets,
    required this.liabilities,
    required this.netWorth,
    this.incomeSections = const [],
    this.expenseSections = const [],
  });

  final String currency;
  final StatementChange income;
  final StatementChange expenses;
  final StatementChange net;
  final StatementChange assets;
  final StatementChange liabilities;
  final StatementChange netWorth;

  /// The section-by-section trends §6 asks for.
  final List<StatementChange> incomeSections;
  final List<StatementChange> expenseSections;
}

/// A statement somebody issued, kept (§9).
class SavedStatement {
  const SavedStatement({
    required this.id,
    required this.kind,
    required this.generatedAt,
    this.title = '',
    this.periodKind = '',
    this.periodStart,
    this.periodEnd,
    this.asOf,
    this.currency = '',
  });

  final String id;

  /// `income` or `position`.
  final String kind;

  final String title;
  final String periodKind;
  final DateTime? periodStart;
  final DateTime? periodEnd;
  final DateTime? asOf;
  final String currency;
  final DateTime generatedAt;

  bool get isPosition => kind == 'position';
}

/// A saved statement beside what the same parameters say now (§9).
///
/// [differs] is the finding: a correction posted after the fact is the
/// ordinary reason the two would disagree, because a reversal is dated at
/// the **original** entry's date — so putting a March mistake right in
/// July genuinely changes what a March statement says. Nothing is frozen
/// and nothing is hidden.
class RestatedStatement {
  const RestatedStatement({
    required this.saved,
    required this.differs,
    this.issued = const {},
    this.current = const {},
  });

  final SavedStatement saved;
  final bool differs;

  /// The figures as issued, and as they read now, keyed by currency and
  /// then by figure name. Deliberately loose: a client shows them side by
  /// side and the server decides which figures a kind of statement has.
  final Map<String, Map<String, int>> issued;
  final Map<String, Map<String, int>> current;
}

/// One posting behind a statement line (§3's drill-through).
class StatementPosting {
  const StatementPosting({
    required this.entryId,
    required this.entryDate,
    required this.source,
    required this.amount,
    required this.isDebit,
    this.memo = '',
    this.reference = '',
  });

  final String entryId;
  final DateTime entryDate;
  final String source;
  final Money amount;
  final bool isDebit;
  final String memo;

  /// `transaction:42` — what a client turns back into a transaction it
  /// can open. The string the server's own `_reference_for` writes.
  final String reference;

  /// The transaction this posting came from, or null when it came from
  /// something else — an opening balance, a valuation, an adjustment.
  String? get transactionId =>
      reference.startsWith('transaction:') ? reference.split(':').last : null;
}

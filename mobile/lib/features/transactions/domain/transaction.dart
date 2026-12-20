import '../../../core/l10n/category_labels.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/money/money.dart';

/// Money in, or money out. The one distinction the whole feature turns on.
enum TransactionType {
  income,
  expense;

  String label(AppStrings strings) => switch (this) {
    TransactionType.income => strings.typeIncome,
    TransactionType.expense => strings.typeExpense,
  };

  bool get isIncome => this == TransactionType.income;
}

/// One recorded movement of money.
///
/// ## The sign lives in [amount], and is set once
///
/// [amount] is signed: negative for an expense, positive for income. That
/// matches the design system — `MoneyText` and `TransactionTile` colour and
/// prefix from the sign — so no widget has to pair an amount with a type to
/// know how to draw it, and no widget can get that pairing wrong.
///
/// The form collects a magnitude and a type and calls [create], which
/// applies the sign in one place. That is sign assignment from an explicit
/// user choice, not a derived financial result, so it does not breach the
/// rule against computing money in Dart: nothing here sums, nets or
/// evaluates anything.
/// Whether a transaction records money that actually moved.
///
/// Release 2. A schedule can write a transaction before anybody knows the
/// money arrived, and the directive is explicit that such an entry is
/// *"not proof that money has actually been received or paid"*. So the
/// server says which it is, and the engine counts only [confirmed] in
/// every figure it produces.
///
/// The app's part is narrow and worth stating: it **shows** which, and it
/// offers the one gesture that changes it. It never decides. A screen that
/// treated a scheduled row as spent would be re-implementing the rule that
/// `reports._COUNTED` already enforces, and the two would disagree.
enum TransactionStatus {
  /// Money moved. Counts everywhere.
  confirmed('confirmed'),

  /// A schedule wrote it and nobody has confirmed it. In the ledger, in
  /// no total.
  scheduled('scheduled');

  const TransactionStatus(this.id);

  final String id;

  static TransactionStatus of(String id) => TransactionStatus.values.firstWhere(
    (one) => one.id == id,
    // A status a newer server knows and this build does not reads as
    // confirmed, which is what every row written before Release 2 is and
    // what the server's own column defaults to.
    orElse: () => TransactionStatus.confirmed,
  );

  bool get isScheduled => this == TransactionStatus.scheduled;
}

/// What the other side of a transaction can be.
///
/// Release 2 Phase J. The server's `positions.COUNTERPARTS`, minus the
/// empty string: *nothing* is the absence of one of these rather than a
/// fourth member, which is what keeps a picker from offering "none" as a
/// thing to choose.
abstract final class CounterpartKinds {
  const CounterpartKinds._();

  static const String account = 'account';
  static const String liability = 'liability';
  static const String asset = 'asset';

  static const List<String> ids = [account, liability, asset];
}

/// Which of §3's seven events a transaction is.
///
/// **Derived, never stored** — see [Transaction.movement]. It exists so a
/// screen can say *Loan repayment* where it would otherwise have to say
/// *Expense* and leave somebody to work out why their debt went down.
enum TransactionMovement {
  income,
  expense,
  transfer,
  loanReceived,
  loanRepaid,
  assetBought,
  assetSold;

  /// Whether this is money the person earned or spent, rather than money
  /// that moved between things they already own or owe.
  ///
  /// The four that are not are the ones §3 is explicit about: a transfer,
  /// a loan either way, and buying or selling something. None of them
  /// changes net worth, and none of them belongs in a report of a month.
  bool get isEarnedOrSpent =>
      this == TransactionMovement.income || this == TransactionMovement.expense;
}

class Transaction {
  const Transaction({
    required this.id,
    required this.type,
    required this.amount,
    required this.categoryId,
    required this.categoryLabel,
    required this.date,
    required this.createdAt,
    this.description = '',
    this.status = TransactionStatus.confirmed,
    this.scheduleId,
    this.notes = '',
    this.merchant = '',
    this.paymentMethodId,
    this.paymentMethodLabel,
    this.financialAccountId,
    this.counterpartKind,
    this.counterpartId,
    this.interestMinorUnits = 0,
  });

  /// Builds a transaction from what the form collects.
  ///
  /// [magnitudeMinorUnits] is always positive — the amount field cannot
  /// produce a negative — and the type decides the sign.
  factory Transaction.create({
    required String id,
    required TransactionType type,
    required int magnitudeMinorUnits,
    required String categoryId,
    required String categoryLabel,
    required DateTime date,
    required DateTime createdAt,
    String description = '',
    Currency currency = Currency.tzs,
    TransactionStatus status = TransactionStatus.confirmed,
    String? scheduleId,
    String notes = '',
    String merchant = '',
    String? paymentMethodId,
    String? paymentMethodLabel,
    String? financialAccountId,
    String? counterpartKind,
    String? counterpartId,
    int interestMinorUnits = 0,
  }) {
    final magnitude = magnitudeMinorUnits.abs();
    return Transaction(
      id: id,
      type: type,
      amount: Money(
        type.isIncome ? magnitude : -magnitude,
        currency: currency,
      ),
      categoryId: categoryId,
      categoryLabel: categoryLabel,
      date: date,
      createdAt: createdAt,
      description: description,
      status: status,
      scheduleId: scheduleId,
      notes: notes,
      merchant: merchant,
      paymentMethodId: paymentMethodId,
      paymentMethodLabel: paymentMethodLabel,
      financialAccountId: financialAccountId,
      counterpartKind: counterpartKind,
      counterpartId: counterpartId,
      interestMinorUnits: interestMinorUnits,
    );
  }

  final String id;
  final TransactionType type;

  /// Which of the owner's financial accounts this money moved through.
  ///
  /// Release 2 Phase J. **Null means nobody said**, which is the truth
  /// about every row recorded before this phase and about every row a CSV
  /// import writes — and what keeps such a row out of the books rather
  /// than guessing an account for it. The server sends null rather than
  /// zero for exactly that reason.
  ///
  /// It is not the free-text statement label the server also calls
  /// `account`; that field is what a CSV import puts the file's name in,
  /// which is why this one had to exist.
  final String? financialAccountId;

  /// What was on the other side, when it is a record rather than a
  /// category: `account` (a transfer), `liability` (a loan), `asset` (a
  /// purchase or a sale). Null is ordinary income or an ordinary expense.
  ///
  /// Together with the sign of [amount] this *is* the event — see
  /// [movement]. The app stores no event of its own, for the server's
  /// reason: a second source of truth could contradict the amount.
  final String? counterpartKind;
  final String? counterpartId;

  /// The part of a loan repayment that is interest, in minor units.
  ///
  /// Zero for everything else. The principal reduces the debt and the
  /// interest is an expense, which is why the split has to travel: only
  /// the person holding the statement knows it.
  final int interestMinorUnits;

  /// Whether this is in the books, as far as the app can tell.
  ///
  /// It cannot tell for certain — the entries are the server's — so this
  /// asks the only question the app can answer: *did anybody say which
  /// account this moved through?* A row with no account is one the server
  /// will not post, and the screens say so rather than leaving a reader to
  /// wonder why a balance did not move.
  bool get namesAnAccount => (financialAccountId ?? '').isNotEmpty;

  /// Which of the seven events this transaction is.
  ///
  /// Derived from the sign and the counterpart, never stored — the same
  /// rule `positions.event_for` holds on the server, kept here so the two
  /// cannot disagree about one row. `tests/test_api_posting.py` and
  /// `test/transactions/domain_test.dart` hold them equal.
  TransactionMovement get movement {
    final kind = counterpartKind;
    if (kind == null || kind.isEmpty) {
      return type.isIncome
          ? TransactionMovement.income
          : TransactionMovement.expense;
    }
    if (kind == CounterpartKinds.account) return TransactionMovement.transfer;
    if (kind == CounterpartKinds.liability) {
      return type.isIncome
          ? TransactionMovement.loanReceived
          : TransactionMovement.loanRepaid;
    }
    return type.isIncome
        ? TransactionMovement.assetSold
        : TransactionMovement.assetBought;
  }

  /// Whether this records money that moved. See [TransactionStatus].
  ///
  /// Defaulted rather than required, so every caller written before
  /// Release 2 — the form, the voice flow, every test — keeps meaning what
  /// it meant.
  final TransactionStatus status;

  /// The repeating schedule that wrote this, or null for a row somebody
  /// typed. What makes a recurring entry identifiable without guessing.
  final String? scheduleId;

  /// Signed. Negative is money out.
  final Money amount;

  /// Lowercase key, resolved to an icon by `AppIcons.forCategory`.
  final String categoryId;

  /// The category's name as it was stored.
  ///
  /// A fallback, not the display value: [title] and the list resolve
  /// [categoryId] through `CategoryLabels`, which is where the
  /// translated wording lives. This carries whatever the server sent,
  /// so a category a newer backend knows about and this build does not
  /// still appears under a real name. A record created on the device
  /// stores its own id here, because an id is the one wording that is
  /// correct in every language.
  final String categoryLabel;

  /// Optional note. Empty means the user did not add one, and the row falls
  /// back to the category name rather than showing a blank line.
  final String description;

  /// The day the money moved, which is not necessarily when it was typed in.
  final DateTime date;

  /// When the record was created. Breaks ties for same-day ordering, so a
  /// list does not reshuffle between builds.
  final DateTime createdAt;

  /// Anything else worth keeping about this record.
  ///
  /// Release 2 Phase G. A transaction recorded by speaking keeps what was
  /// said here, verbatim, because the transcript exists only while the
  /// review screen is open — after the save this is the only place the
  /// user's own words survive. Typed records leave it empty unless
  /// somebody writes something.
  final String notes;

  /// Who the money went to, or came from. Empty when nobody said.
  final String merchant;

  /// How it moved, as the server's id — `cash`, `mobile`, `bank`, `card`.
  ///
  /// The id rather than the enum, which is the same arrangement
  /// [categoryId] has and for the same reason: a method a newer server
  /// knows about has to survive a round trip through a build that has no
  /// word for it. Resolve it with `PaymentMethod.labelFor`, never by
  /// switching on the string.
  final String? paymentMethodId;

  /// The server's own English label for [paymentMethodId].
  ///
  /// A fallback, not the display value — exactly as [categoryLabel] is.
  final String? paymentMethodLabel;

  /// Whether anybody said how this was paid.
  bool get hasPaymentMethod => (paymentMethodId ?? '').isNotEmpty;

  Currency get currency => amount.currency;

  /// What the row shows as its headline. A description if there is one,
  /// otherwise the category — never an empty line.
  String title(AppStrings strings) => description.trim().isEmpty
      ? CategoryLabels.of(strings, categoryId, fallback: categoryLabel)
      : description.trim();

  /// Everything a search should look at, lowercased once.
  ///
  /// The translated category name is in here too, so someone reading the
  /// app in Kiswahili can search for "chakula" and find the row that the
  /// ledger stores as `food`.
  String searchHaystack(AppStrings strings) =>
      '$description $merchant $notes $categoryLabel $categoryId '
              '${CategoryLabels.of(strings, categoryId, fallback: categoryLabel)}'
          .toLowerCase();

  Transaction copyWith({
    TransactionType? type,
    Money? amount,
    String? categoryId,
    String? categoryLabel,
    String? description,
    DateTime? date,
    String? notes,
    String? merchant,
    String? paymentMethodId,
    bool clearPaymentMethod = false,
  }) => Transaction(
    id: id,
    type: type ?? this.type,
    amount: amount ?? this.amount,
    categoryId: categoryId ?? this.categoryId,
    categoryLabel: categoryLabel ?? this.categoryLabel,
    description: description ?? this.description,
    date: date ?? this.date,
    createdAt: createdAt,
    notes: notes ?? this.notes,
    merchant: merchant ?? this.merchant,
    // Clearable, unlike the category: "nothing was said about how this
    // was paid" is a value somebody can go back to, and `?? this` alone
    // would make a method impossible to take off a record once set.
    paymentMethodId: clearPaymentMethod
        ? null
        : (paymentMethodId ?? this.paymentMethodId),
    paymentMethodLabel: clearPaymentMethod ? null : paymentMethodLabel,
    // Carried, and deliberately not editable through here. An edit is
    // somebody correcting what a record says; confirming is somebody
    // asserting that it happened. Letting `copyWith` touch these would
    // make "I fixed the amount" quietly confirm a forecast and detach it
    // from the schedule that wrote it — which is the rule the server's
    // own `update_transaction` enforces by not writing the columns.
    status: status,
    scheduleId: scheduleId,
  );

  /// Written by a schedule and not yet confirmed by anybody.
  ///
  /// Not the same question as [isRecurring]: a schedule the owner called
  /// reliable writes rows that are recurring and confirmed from the
  /// moment they exist.
  bool get isUnconfirmed => status.isScheduled;

  /// Whether a schedule wrote this, whatever its status.
  bool get isRecurring => (scheduleId ?? '').isNotEmpty;

  @override
  bool operator ==(Object other) => other is Transaction && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Transaction($id, ${type.name}, $amount)';
}

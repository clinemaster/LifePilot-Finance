import 'statement.dart';

/// What a client is asking a statement for.
///
/// One object rather than four parameters repeated at five call sites,
/// because the period is **state a screen holds**: a picker changes one
/// field of it and every read below re-runs. It is also what makes the
/// comparative screen possible — the same request, handed to a second
/// endpoint.
class StatementRequest {
  const StatementRequest({
    this.period = StatementPeriods.month,
    this.anchor,
    this.from,
    this.to,
    this.currency,
  });

  final String period;

  /// Any day inside the window, for the four anchored kinds.
  final DateTime? anchor;

  /// The two edges, for `months` and `custom`.
  final DateTime? from;
  final DateTime? to;

  /// A reporting currency to convert into, or null for each currency on
  /// its own. Never a currency to *filter* by: §10 forbids dropping a
  /// holding from a statement without saying so.
  ///
  /// **Nothing in the app sets it**, deliberately. The server takes it
  /// and `api_statements_repository` sends it, so the contract is whole;
  /// what is missing is a picker, and a picker nothing in a build with no
  /// backend could exercise is one nobody could review. A single-currency
  /// account — which is every account this product has — reads the same
  /// either way, and an account holding two reads them side by side with
  /// §10's note about any that has no rate. See
  /// `docs/RELEASE_2_PHASE_K_DELIVERY.md` §7.
  final String? currency;

  StatementRequest copyWith({
    String? period,
    DateTime? anchor,
    DateTime? from,
    DateTime? to,
    String? currency,
  }) => StatementRequest(
    period: period ?? this.period,
    anchor: anchor ?? this.anchor,
    from: from ?? this.from,
    to: to ?? this.to,
    currency: currency ?? this.currency,
  );

  /// Whether the two edges a `months` or `custom` window needs are there.
  ///
  /// A screen asks before reading rather than sending half a window and
  /// reading a refusal, which is the same courtesy the transaction form
  /// pays its save button.
  bool get isComplete =>
      StatementPeriods.isAnchored(period) || (from != null && to != null);

  @override
  bool operator ==(Object other) =>
      other is StatementRequest &&
      other.period == period &&
      other.anchor == anchor &&
      other.from == from &&
      other.to == to &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(period, anchor, from, to, currency);
}

/// Where financial statements come from.
///
/// ## Reads, and one small filing cabinet
///
/// Everything here but [save] and [forget] is a read, and that is the
/// shape of the phase: a statement is a **view of the ledger**, not a
/// record of its own. There is no `postAdjustment`, no `setOpeningFigure`
/// and nothing else that could change a figure — §14 forbids a competing
/// balance engine, and an interface offering no way to write one is how
/// that is kept true rather than remembered.
///
/// [save] is the exception and it writes **no figures of its own**: the
/// server re-reads them from the ledger and stores its own answer, which
/// is what makes a saved copy evidence rather than an assertion.
abstract interface class StatementsRepository {
  /// What was earned and spent over a period (§3).
  Future<IncomeReport> income(StatementRequest request);

  /// What was held and owed on a date (§4).
  ///
  /// A **date**, never a period, because §4 is explicit that a position
  /// must not be a sum of the transactions inside a window. Null is the
  /// device's today.
  Future<PositionReport> position({DateTime? asOf, String? currency});

  /// Two periods, and what the later has to say about the earlier (§6).
  ///
  /// [againstFrom] and [againstTo] override the default comparison, which
  /// is the same calendar unit one step back.
  Future<ComparativeReport> comparative(
    StatementRequest request, {
    DateTime? againstFrom,
    DateTime? againstTo,
  });

  /// The postings behind one statement line (§3's drill-through).
  ///
  /// Takes the `ledgerAccountId` a [StatementLine] carries. Somebody
  /// else's ledger account is a not-found, never a forbidden — a
  /// forbidden would confirm it exists.
  Future<List<StatementPosting>> postings(
    int ledgerAccountId, {
    DateTime? from,
    DateTime? to,
  });

  /// Statements somebody has issued and kept, newest first (§9).
  Future<List<SavedStatement>> saved();

  /// Keep a copy of what a statement says today.
  ///
  /// [kind] is `income` or `position`. The figures are not sent: see the
  /// note on this interface.
  Future<SavedStatement> save({
    required String kind,
    String title,
    StatementRequest? request,
    DateTime? asOf,
  });

  /// A kept copy beside what the same parameters say now (§9).
  Future<RestatedStatement> restated(String id);

  /// Remove a kept copy.
  ///
  /// Removing the **copy** is allowed where editing it is not: a filing
  /// cabinet somebody cannot tidy fills with statements they ran twice,
  /// and deleting one changes no figure anywhere.
  Future<void> forget(String id);
}

import 'position.dart';

/// Where a financial position lives.
///
/// ## The shape of this interface is the shape of the rule
///
/// There is **no `setBalance`**, and that absence is the contract. A
/// record gets an opening balance once, and every change after it is a
/// posting that leaves the previous figure standing:
///
/// - [revalueAsset] restates what something is worth;
/// - [adjustLiability] restates what is left to pay;
/// - [reverseEntry] undoes a posting by making its mirror image.
///
/// §7 of the directive asks that corrections be auditable, and the way to
/// make that true is to offer no unauditable alternative — so a method
/// that overwrote a balance would not be a shortcut, it would be the
/// defect.
///
/// There is also no `postEntry`. Every line the ledger holds comes from a
/// named operation on a named record, which is what keeps the books
/// something the server can reason about rather than free-text.
abstract interface class PositionRepository {
  /// Everything, with the totals per currency and whether they balance.
  ///
  /// [asOf] reads the position **as it was** on that date: only entries
  /// whose effective date is on or before it count (Release 2 Phase J,
  /// §5). Null is today's, which is what every caller written before that
  /// phase asks for.
  ///
  /// [currency] adds a converted view **beside** the originals, with the
  /// rate each conversion used (§8). A currency with no rate on record is
  /// named in `unconvertible` and left out of `combined`, which is then
  /// null — because a combined total that silently dropped it would be
  /// the thing §8 forbids wearing the clothes of an answer.
  Future<FinancialPosition> position({DateTime? asOf, String? currency});

  /// Check the books against themselves and report what does not agree.
  ///
  /// **Reads only.** There is no `fixPosition` beside it and there must
  /// never be: §7 asks for an imbalance to be investigated rather than
  /// silently adjusted, the only legitimate reason this ledger disagrees
  /// with itself is a defect, and a defect papered over with a balancing
  /// entry is one nobody will ever find.
  Future<PositionReconciliation> reconcile({DateTime? asOf});

  /// Every exchange rate this account has recorded, newest first.
  Future<List<ExchangeRate>> rates();

  /// Record what one currency was worth in another, on a day.
  ///
  /// Appended, never updated — a rate is a fact about a date, so
  /// correcting one means recording the right one for that date and both
  /// stay. There is deliberately no `updateRate`.
  Future<ExchangeRate> recordRate(RateDraft draft);

  /// Change one of somebody's own currencies for another (§10).
  ///
  /// Release 2 Phase L. One call, because it is **one financial event**:
  /// the server writes two balanced entries, one per currency, bridged by
  /// a clearing account and sharing a group — an entry is
  /// single-currency and an exchange is the one event that spans two.
  ///
  /// Two calls from here would be two events and could half-fail, which
  /// is the worst shape an inconsistency can take: each entry balances on
  /// its own, so every per-entry check passes and only the event is
  /// wrong.
  ///
  /// There is deliberately **no `undoExchange`**. An exchange is undone
  /// the way every other posting is — by reversing its entries, which
  /// `reverseEntry` already does and which keeps both standing.
  Future<ExchangeResult> exchangeCurrency(ExchangeDraft draft);

  /// Remove one recorded rate.
  ///
  /// Allowed, unlike removing a journal entry, because a rate records
  /// nothing that happened to anybody's money: a rate typed wrongly is a
  /// typo rather than a transaction.
  Future<void> forgetRate(String id);

  /// The audit history, newest effective date first.
  Future<List<PositionEntry>> history({int offset = 0});

  /// The ids a form may send, named in the reader's language.
  ///
  /// Fetched from the server rather than compiled in, so a build talking
  /// to a newer one offers its seventh asset category without being
  /// rebuilt — `/document-kinds/`'s arrangement.
  Future<PositionVocabulary> kinds();

  Future<List<FinancialAccount>> accounts();

  Future<FinancialAccount> createAccount(AccountDraft draft);

  Future<FinancialAccount> updateAccount(String id, AccountDraft draft);

  Future<List<PositionAsset>> assets();

  Future<PositionAsset> createAsset(AssetDraft draft);

  Future<PositionAsset> updateAsset(String id, AssetDraft draft);

  /// A dated restatement of what an asset is worth.
  ///
  /// Posts the **difference**, never the figure: posting the whole new
  /// value would double the asset and the history would show a plot of
  /// land bought twice.
  Future<PositionAsset> revalueAsset(
    String id, {
    required int valueMinor,
    required DateTime valuedOn,
    String memo = '',
  });

  Future<List<Liability>> liabilities();

  Future<Liability> createLiability(LiabilityDraft draft);

  Future<Liability> updateLiability(String id, LiabilityDraft draft);

  /// A dated restatement of what is left to pay.
  ///
  /// **Not a repayment.** Nothing in this phase records money moving;
  /// recording a repayment as an expense *and* adjusting here would be
  /// double counting, so only one of the two is offered.
  Future<Liability> adjustLiability(
    String id, {
    required int outstandingMinor,
    required DateTime effectiveOn,
    String memo = '',
  });

  /// Give a record its opening balance after the fact.
  ///
  /// For a record created during setup and skipped — §7's "complete setup
  /// later". A record that already has one is refused, with the
  /// adjustment named as the thing to do instead.
  Future<void> recordOpeningBalance({
    required String kind,
    required String recordId,
    required int amountMinor,
    required DateTime effectiveOn,
  });

  /// Undo an entry by posting its opposite. Both are kept.
  Future<PositionEntry> reverseEntry(String id, {String memo = ''});

  /// Point an asset at a scan Smart Wallet already holds.
  Future<PositionAsset> attachDocument(String assetId, String documentId);

  Future<PositionAsset> detachDocument(String assetId, String documentId);
}

/// The ids a picker offers, with the words for them.
class PositionVocabulary {
  const PositionVocabulary({
    this.accountTypes = const [],
    this.assetCategories = const [],
    this.liabilityCategories = const [],
  });

  final List<PositionKind> accountTypes;
  final List<PositionKind> assetCategories;
  final List<PositionKind> liabilityCategories;

  bool get isEmpty =>
      accountTypes.isEmpty &&
      assetCategories.isEmpty &&
      liabilityCategories.isEmpty;
}

/// One id and the server's word for it.
///
/// The app prefers its own word and keeps this as the fallback — see
/// [PositionLabels]. Both travel so that an id this build has never heard
/// of is still readable.
class PositionKind {
  const PositionKind({required this.id, required this.label});

  final String id;
  final String label;
}

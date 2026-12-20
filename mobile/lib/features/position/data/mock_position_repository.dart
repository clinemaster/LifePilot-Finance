import '../../../core/api/api_client.dart';
import '../../../core/money/money.dart';
import '../../../core/review/broken_reads.dart';
import '../domain/position.dart';
import '../domain/position_repository.dart';

/// A financial position, without a server.
///
/// ## It keeps a ledger, and that is the point
///
/// This mock could have stored a balance on each record and been a third
/// shorter. It posts **double entries** instead, because the figures every
/// screen in this feature shows are derived ones — a balance, a net worth,
/// and whether `assets = liabilities + net worth` — and a mock that
/// computed them some other way would be a mock that disagrees with the
/// server about the one property the whole phase exists to establish.
///
/// So [_post] keeps the same invariant `positions.balanced` does, a
/// valuation posts the **difference** the way `restatement_lines` does,
/// and `balances` comes out of the sums rather than being hard-coded to
/// true. A screen reviewed in a mock build is reviewed against the real
/// arithmetic.
///
/// `tests/test_api_positions.py` and `tests/test_positions.py` hold the
/// server's half; `test/position/mock_position_repository_test.dart` holds
/// that this one agrees with it.
///
/// ## Refusals arrive as `ApiRejected`, in English only
///
/// The same exception an API build raises, so a screen has one failure
/// surface rather than two. English here while the server's are written in
/// both languages — the trade every mock in this project makes, and
/// acceptable for the same reason: this path has no server to word
/// anything, and it is a review affordance rather than a shipping one.
class MockPositionRepository implements PositionRepository {
  MockPositionRepository({
    required this.now,
    this.delay = const Duration(milliseconds: 250),
    List<HeldRecord>? seed,
    this.readsFail = readsWork,
    // Copied, never held: a test passes `const []` to review the empty
    // state and the first save then dies on an unmodifiable list, which
    // is a defect in the mock wearing the shape of a broken screen.
  }) : _held = seed == null ? _seeded(now()) : [...seed] {
    // A seeded wallet with no entries would show five records and a net
    // worth of nothing, which is a demo of the empty state wearing the
    // full one's clothes. The openings are posted here rather than built
    // as literals so they go through `_post` — the same balanced entry a
    // real one does.
    if (seed == null) _seedOpenings();
  }

  final DateTime Function() now;
  final Duration delay;

  /// Whether a read should fail, asked **at the moment of the read**.
  ///
  /// Review controls' one switch (Stage 23, risk R72), so the error state
  /// every list here has is reachable in a build with no backend.
  final bool Function() readsFail;

  final List<HeldRecord> _held;
  final List<_Entry> _entries = [];

  int _next = 100;

  /// Everything held, for tests.
  List<HeldRecord> get all => List.unmodifiable(_held);

  /// How many postings the ledger carries. A count rather than the
  /// entries themselves: `_Entry` is this file's own shape, and a test
  /// that wants the postings reads them through `history()` like a
  /// screen does.
  int get entryCount => _entries.length;

  /// What the seeded records were worth on the day they were opened.
  ///
  /// Chosen so the arithmetic is checkable by eye: 1,240,000 + 85,000 +
  /// 28,000,000 + 9,500,000 of assets against 11,800,000 owed leaves a
  /// net worth of 27,025,000 shillings.
  static const Map<String, int> _seededOpenings = {
    '1': 1240000,
    '2': 85000,
    '3': 28000000,
    '4': 9500000,
    '5': 11800000,
  };

  void _seedOpenings() {
    for (final held in _held) {
      _open(held, _seededOpenings[held.id] ?? 0);
    }
  }

  // --- the ledger -----------------------------------------------------------

  /// Post one balanced entry, or refuse it.
  ///
  /// The same invariant the engine's `positions.balanced` holds. A mock
  /// that skipped it would let a screen be designed against a ledger that
  /// cannot exist.
  void _post({
    required DateTime on,
    required String source,
    required String reference,
    required String memo,
    required Currency currency,
    required int debitRecord,
    required int creditEquity,
    String? reversesId,
  }) {
    if (debitRecord != creditEquity) {
      throw const ApiRejected('That entry does not balance.');
    }
    if (debitRecord == 0) return;

    _entries.insert(
      0,
      _Entry(
        id: '${_next++}',
        on: on,
        source: source,
        reference: reference,
        memo: memo,
        currency: currency,
        amount: debitRecord,
        reversesId: reversesId,
      ),
    );
  }

  /// What the entries say a record holds.
  ///
  /// Summed rather than stored, which is the decision the whole feature
  /// rests on: the figure on a card and the history behind it cannot
  /// disagree.
  int _balanceOf(String reference) {
    var total = 0;
    for (final entry in _entries) {
      if (entry.reference != reference) continue;
      total += entry.isReversal ? -entry.amount : entry.amount;
    }
    return total;
  }

  // --- reads ----------------------------------------------------------------

  @override
  Future<FinancialPosition> position() async {
    _refuseIfReadsAreBroken();
    await _wait();

    final accounts = _accounts();
    final assets = _assets();
    final liabilities = _liabilities();

    final byCurrency = <String, _Tally>{};
    for (final row in accounts) {
      byCurrency
          .putIfAbsent(row.currentBalance.currency.code, _Tally.new)
          .addAsset(row.currentBalance);
    }
    for (final row in assets) {
      byCurrency
          .putIfAbsent(row.value.currency.code, _Tally.new)
          .addAsset(row.value);
    }
    for (final row in liabilities) {
      byCurrency
          .putIfAbsent(row.outstanding.currency.code, _Tally.new)
          .addLiability(row.outstanding);
    }

    // The other side of every entry, read off **the same two lines a
    // screen reads** rather than from the figure behind them. That is
    // what makes `balances` a comparison rather than a restatement — and
    // the sign matters: an asset's opening credits equity and a debt's
    // opening debits it, so adding the magnitudes made `balances` false
    // for every ledger holding a debt. Which is the right kind of
    // failure for a check that is a real comparison, and it is how this
    // was found.
    for (final entry in _entries) {
      final tally = byCurrency.putIfAbsent(entry.currency.code, _Tally.new);
      for (final line in entry.asEntry(this).lines) {
        if (line.classification != 'equity') continue;
        tally.addEquity(line.credit.minorUnits - line.debit.minorUnits);
      }
    }

    final codes = byCurrency.keys.toList()..sort();

    return FinancialPosition(
      totals: [for (final code in codes) byCurrency[code]!.totals()],
      accounts: accounts,
      assets: assets,
      liabilities: liabilities,
      possibleDuplicates: [
        if (accounts.isNotEmpty)
          for (final row in assets)
            if (row.mayDuplicateAnAccount) row.id,
      ],
      isEmpty: accounts.isEmpty && assets.isEmpty && liabilities.isEmpty,
    );
  }

  @override
  Future<List<PositionEntry>> history({int offset = 0}) async {
    _refuseIfReadsAreBroken();
    await _wait();

    return [
      for (final entry in _entries.skip(offset).take(50)) entry.asEntry(this),
    ];
  }

  @override
  Future<PositionVocabulary> kinds() async {
    await _wait();

    // Ids with the server's English beside them, which is what the real
    // one sends. The app prefers its own ARB word; this is the fallback,
    // and seeding it with something real is how a test can tell the two
    // apart.
    return PositionVocabulary(
      accountTypes: [
        for (final id in AccountTypes.ids) PositionKind(id: id, label: id),
      ],
      assetCategories: [
        for (final id in AssetCategories.ids) PositionKind(id: id, label: id),
      ],
      liabilityCategories: [
        for (final id in LiabilityCategories.ids)
          PositionKind(id: id, label: id),
      ],
    );
  }

  @override
  Future<List<FinancialAccount>> accounts() async {
    _refuseIfReadsAreBroken();
    await _wait();
    return _accounts();
  }

  @override
  Future<List<PositionAsset>> assets() async {
    _refuseIfReadsAreBroken();
    await _wait();
    return _assets();
  }

  @override
  Future<List<Liability>> liabilities() async {
    _refuseIfReadsAreBroken();
    await _wait();
    return _liabilities();
  }

  List<FinancialAccount> _accounts() => [
    for (final held in _held)
      if (held.kind == RecordKinds.account)
        FinancialAccount(
          id: held.id,
          name: held.name,
          accountType: held.category,
          institution: held.counterparty,
          description: held.description,
          currentBalance: Money(
            _balanceOf('${held.kind}:${held.id}'),
            currency: held.currency,
          ),
          openedOn: held.effectiveOn,
          isActive: held.isActive,
        ),
  ];

  List<PositionAsset> _assets() => [
    for (final held in _held)
      if (held.kind == RecordKinds.asset)
        PositionAsset(
          id: held.id,
          name: held.name,
          category: held.category,
          description: held.description,
          value: Money(
            _balanceOf('${held.kind}:${held.id}'),
            currency: held.currency,
          ),
          valuedOn: held.effectiveOn,
          acquiredOn: held.acquiredOn,
          isActive: held.isActive,
          documentIds: List.unmodifiable(held.documentIds),
        ),
  ];

  List<Liability> _liabilities() => [
    for (final held in _held)
      if (held.kind == RecordKinds.liability)
        Liability(
          id: held.id,
          name: held.name,
          category: held.category,
          lender: held.counterparty,
          description: held.description,
          repayment: held.repayment,
          interestRateBasisPoints: held.rateBasisPoints,
          original: Money(held.originalMinor, currency: held.currency),
          outstanding: Money(
            _balanceOf('${held.kind}:${held.id}'),
            currency: held.currency,
          ),
          openedOn: held.effectiveOn,
          isActive: held.isActive,
        ),
  ];

  // --- writes ---------------------------------------------------------------

  @override
  Future<FinancialAccount> createAccount(AccountDraft draft) async {
    await _wait();
    _checkName(draft.name);
    _checkEffective(draft.openedOn);

    final held = HeldRecord(
      id: '${_next++}',
      kind: RecordKinds.account,
      name: draft.name.trim(),
      category: draft.accountType,
      counterparty: draft.institution.trim(),
      description: draft.description.trim(),
      currency: _currencyFor(draft.currency),
      effectiveOn: draft.openedOn,
    );
    _held.add(held);

    _open(held, draft.openingBalanceMinor);
    return _accounts().firstWhere((row) => row.id == held.id);
  }

  @override
  Future<FinancialAccount> updateAccount(String id, AccountDraft draft) async {
    await _wait();
    _checkName(draft.name);

    final held = _find(id, RecordKinds.account)
      ..name = draft.name.trim()
      ..category = draft.accountType
      ..counterparty = draft.institution.trim()
      ..description = draft.description.trim()
      ..effectiveOn = draft.openedOn;

    return _accounts().firstWhere((row) => row.id == held.id);
  }

  @override
  Future<PositionAsset> createAsset(AssetDraft draft) async {
    await _wait();
    _checkName(draft.name);
    _checkEffective(draft.valuedOn);
    final acquired = draft.acquiredOn;
    if (acquired != null && draft.valuedOn.isBefore(acquired)) {
      throw const ApiRejected(
        'This was valued before the date it was acquired.',
      );
    }

    final held = HeldRecord(
      id: '${_next++}',
      kind: RecordKinds.asset,
      name: draft.name.trim(),
      category: draft.category,
      description: draft.description.trim(),
      currency: _currencyFor(draft.currency),
      effectiveOn: draft.valuedOn,
      acquiredOn: acquired,
    );
    _held.add(held);

    _open(held, draft.valueMinor);
    return _assets().firstWhere((row) => row.id == held.id);
  }

  @override
  Future<PositionAsset> updateAsset(String id, AssetDraft draft) async {
    await _wait();
    _checkName(draft.name);

    final held = _find(id, RecordKinds.asset)
      ..name = draft.name.trim()
      ..category = draft.category
      ..description = draft.description.trim()
      ..acquiredOn = draft.acquiredOn;

    return _assets().firstWhere((row) => row.id == held.id);
  }

  @override
  Future<PositionAsset> revalueAsset(
    String id, {
    required int valueMinor,
    required DateTime valuedOn,
    String memo = '',
  }) async {
    await _wait();
    _checkEffective(valuedOn);

    final held = _find(id, RecordKinds.asset);
    final reference = '${held.kind}:${held.id}';
    final difference = valueMinor - _balanceOf(reference);

    // The **difference**, as `positions.restatement_lines` posts it.
    // Posting the figure would double the asset and the history would
    // show a plot of land bought twice.
    _post(
      on: valuedOn,
      source: EntrySources.valuation,
      reference: reference,
      memo: memo.trim().isEmpty ? held.name : memo.trim(),
      currency: held.currency,
      debitRecord: difference,
      creditEquity: difference,
    );
    // The date moves even when the figure did not: "I looked again in
    // March and it is still worth the same" is a fact worth keeping.
    held.effectiveOn = valuedOn;

    return _assets().firstWhere((row) => row.id == held.id);
  }

  @override
  Future<Liability> createLiability(LiabilityDraft draft) async {
    await _wait();
    _checkName(draft.name);
    _checkEffective(draft.openedOn);

    final held = HeldRecord(
      id: '${_next++}',
      kind: RecordKinds.liability,
      name: draft.name.trim(),
      category: draft.category,
      counterparty: draft.lender.trim(),
      description: draft.description.trim(),
      repayment: draft.repayment.trim(),
      rateBasisPoints: draft.interestRateBasisPoints,
      originalMinor: draft.originalMinor,
      currency: _currencyFor(draft.currency),
      effectiveOn: draft.openedOn,
    );
    _held.add(held);

    _open(held, draft.outstandingMinor);
    return _liabilities().firstWhere((row) => row.id == held.id);
  }

  @override
  Future<Liability> updateLiability(String id, LiabilityDraft draft) async {
    await _wait();
    _checkName(draft.name);

    final held = _find(id, RecordKinds.liability)
      ..name = draft.name.trim()
      ..category = draft.category
      ..counterparty = draft.lender.trim()
      ..description = draft.description.trim()
      ..repayment = draft.repayment.trim()
      ..rateBasisPoints = draft.interestRateBasisPoints
      ..originalMinor = draft.originalMinor
      ..effectiveOn = draft.openedOn;

    return _liabilities().firstWhere((row) => row.id == held.id);
  }

  @override
  Future<Liability> adjustLiability(
    String id, {
    required int outstandingMinor,
    required DateTime effectiveOn,
    String memo = '',
  }) async {
    await _wait();
    _checkEffective(effectiveOn);

    final held = _find(id, RecordKinds.liability);
    final reference = '${held.kind}:${held.id}';
    final difference = outstandingMinor - _balanceOf(reference);

    _post(
      on: effectiveOn,
      source: EntrySources.adjustment,
      reference: reference,
      memo: memo.trim().isEmpty ? held.name : memo.trim(),
      currency: held.currency,
      debitRecord: difference,
      creditEquity: difference,
    );

    return _liabilities().firstWhere((row) => row.id == held.id);
  }

  @override
  Future<void> recordOpeningBalance({
    required String kind,
    required String recordId,
    required int amountMinor,
    required DateTime effectiveOn,
  }) async {
    await _wait();
    _checkEffective(effectiveOn);

    final held = _find(recordId, kind);
    final reference = '${held.kind}:${held.id}';

    // A second opening balance is refused and names the thing to do
    // instead, which is the server's rule and §7's auditable process:
    // overwriting would destroy the only evidence it was ever different.
    if (_entries.any(
      (entry) =>
          entry.reference == reference && entry.source == EntrySources.opening,
    )) {
      throw const ApiRejected(
        'This already has an opening balance. '
        'Correct it with an adjustment so the change is recorded.',
      );
    }

    _post(
      on: effectiveOn,
      source: EntrySources.opening,
      reference: reference,
      memo: held.name,
      currency: held.currency,
      debitRecord: amountMinor,
      creditEquity: amountMinor,
    );
    held.effectiveOn = effectiveOn;
  }

  @override
  Future<PositionEntry> reverseEntry(String id, {String memo = ''}) async {
    await _wait();

    final original = _entries.firstWhere(
      (entry) => entry.id == id,
      orElse: () => throw const ApiNotFound(),
    );
    if (original.isReversal) {
      throw const ApiRejected('A reversal cannot itself be reversed.');
    }
    if (_entries.any((entry) => entry.reversesId == id)) {
      throw const ApiRejected('That entry has already been reversed.');
    }

    _post(
      on: original.on,
      source: EntrySources.reversal,
      reference: original.reference,
      memo: memo.trim().isEmpty ? original.memo : memo.trim(),
      currency: original.currency,
      debitRecord: original.amount,
      creditEquity: original.amount,
      reversesId: id,
    );
    return _entries.first.asEntry(this);
  }

  @override
  Future<PositionAsset> attachDocument(String assetId, String documentId) async {
    await _wait();
    final held = _find(assetId, RecordKinds.asset);
    if (!held.documentIds.contains(documentId)) {
      held.documentIds.add(documentId);
    }
    return _assets().firstWhere((row) => row.id == assetId);
  }

  @override
  Future<PositionAsset> detachDocument(String assetId, String documentId) async {
    await _wait();
    _find(assetId, RecordKinds.asset).documentIds.remove(documentId);
    return _assets().firstWhere((row) => row.id == assetId);
  }

  // --- the rules, as the server has them ------------------------------------

  void _open(HeldRecord held, int minor) {
    if (minor == 0) return;
    _post(
      on: held.effectiveOn,
      source: EntrySources.opening,
      reference: '${held.kind}:${held.id}',
      memo: held.name,
      currency: held.currency,
      debitRecord: minor,
      creditEquity: minor,
    );
  }

  void _checkName(String name) {
    if (name.trim().isEmpty) {
      throw const ApiRejected(
        'Give this a name you will recognise.',
        errors: {'name': 'Give this a name you will recognise.'},
      );
    }
  }

  void _checkEffective(DateTime when) {
    final today = now();
    // Both sides to the **day**, which is what the wire carries: the API
    // repository sends `YYYY-MM-DD`, so the time of day a screen happened
    // to leave on a `DateTime` never reaches the server. Comparing the
    // whole timestamp here made this mock stricter than the thing it
    // plays — it refused every record whose date defaulted to *today*,
    // at any moment after midnight, which is every save in a real build.
    // Caught by this feature's own screen tests, on their first run.
    if (DateTime(when.year, when.month, when.day).isAfter(
      DateTime(today.year, today.month, today.day),
    )) {
      throw const ApiRejected('An effective date cannot be in the future.');
    }
  }

  HeldRecord _find(String id, String kind) => _held.firstWhere(
    (held) => held.id == id && held.kind == kind,
    orElse: () => throw const ApiNotFound(),
  );

  void _refuseIfReadsAreBroken() {
    if (readsFail()) throw const ApiUnreachable();
  }

  Future<void> _wait() =>
      delay == Duration.zero ? Future.value() : Future<void>.delayed(delay);

  static Currency _currencyFor(String code) {
    for (final currency in Currency.supported) {
      if (currency.code == code) return currency;
    }
    return Currency.tzs;
  }

  /// A plausible position for somebody in Dar es Salaam.
  ///
  /// It holds a bank account, mobile money, a plot of land, a car and a
  /// mortgage — the six §4 to §6 name, minus the ones that would make a
  /// demo list too long to read. The figures are chosen so that the net
  /// worth is positive and the arithmetic is checkable by eye.
  static List<HeldRecord> _seeded(DateTime now) {
    final year = DateTime(now.year, now.month, now.day);

    return [
      HeldRecord(
        id: '1',
        kind: RecordKinds.account,
        name: 'CRDB current',
        category: AccountTypes.bank,
        counterparty: 'CRDB Bank',
        currency: Currency.tzs,
        effectiveOn: year.subtract(const Duration(days: 300)),
      ),
      HeldRecord(
        id: '2',
        kind: RecordKinds.account,
        name: 'M-Pesa',
        category: AccountTypes.mobileMoney,
        counterparty: 'Vodacom',
        currency: Currency.tzs,
        effectiveOn: year.subtract(const Duration(days: 300)),
      ),
      HeldRecord(
        id: '3',
        kind: RecordKinds.asset,
        name: 'Plot, Mbezi Beach',
        category: AssetCategories.land,
        description: 'Half an acre, title deed with the bank.',
        currency: Currency.tzs,
        effectiveOn: year.subtract(const Duration(days: 60)),
        acquiredOn: year.subtract(const Duration(days: 2400)),
      ),
      HeldRecord(
        id: '4',
        kind: RecordKinds.asset,
        name: 'Toyota Noah',
        category: AssetCategories.vehicle,
        currency: Currency.tzs,
        effectiveOn: year.subtract(const Duration(days: 60)),
        acquiredOn: year.subtract(const Duration(days: 900)),
      ),
      HeldRecord(
        id: '5',
        kind: RecordKinds.liability,
        name: 'NMB home loan',
        category: LiabilityCategories.mortgage,
        counterparty: 'NMB Bank',
        repayment: '240,000 on the 5th of each month',
        rateBasisPoints: 1550,
        originalMinor: 40000000,
        currency: Currency.tzs,
        effectiveOn: year.subtract(const Duration(days: 1800)),
      ),
    ];
  }
}

/// One record, with no balance on it.
///
/// Public because a test seeds the mock with a list of them, which is the
/// arrangement `HeldDocument` has in the wallet's mock and for the same
/// reason: a test that can build the stored shape can prove what a screen
/// does with it.
///
/// The absence is deliberate and is the whole arrangement: a balance lives
/// in the entries, so this holds only what somebody typed.
class HeldRecord {
  HeldRecord({
    required this.id,
    required this.kind,
    required this.name,
    required this.category,
    required this.currency,
    required this.effectiveOn,
    this.counterparty = '',
    this.description = '',
    this.repayment = '',
    this.rateBasisPoints = 0,
    this.originalMinor = 0,
    this.acquiredOn,
    List<String>? documentIds,
  }) : documentIds = documentIds ?? [];

  final String id;
  final String kind;
  String name;
  String category;
  String counterparty;
  String description;
  String repayment;
  int rateBasisPoints;
  int originalMinor;
  final Currency currency;
  DateTime effectiveOn;
  DateTime? acquiredOn;

  /// Always true in this phase. A record is deactivated rather than
  /// deleted on the server, and nothing in the app offers that yet —
  /// the field is here because the payload carries it.
  final bool isActive = true;
  final List<String> documentIds;
}

/// One posting.
class _Entry {
  _Entry({
    required this.id,
    required this.on,
    required this.source,
    required this.reference,
    required this.memo,
    required this.currency,
    required this.amount,
    this.reversesId,
  });

  final String id;
  final DateTime on;
  final String source;
  final String reference;
  final String memo;
  final Currency currency;

  /// Signed: negative is a fall in value, which posts the other way up.
  final int amount;

  final String? reversesId;

  bool get isReversal => source == EntrySources.reversal;

  /// The two lines this entry is, as a screen reads them.
  PositionEntry asEntry(MockPositionRepository repository) {
    final record = repository._held.firstWhere(
      (held) => '${held.kind}:${held.id}' == reference,
      orElse: () => HeldRecord(
        id: '0',
        kind: RecordKinds.account,
        name: memo,
        category: AccountTypes.other,
        currency: currency,
        effectiveOn: on,
      ),
    );
    final isLiability = record.kind == RecordKinds.liability;

    // Which side the record's own line falls on: an asset grows on the
    // debit side, a liability on the credit side — and a reversal, or a
    // fall in value, is the same two lines the other way up.
    final grows = isReversal ? -amount : amount;
    final recordOnDebit = isLiability ? grows < 0 : grows > 0;
    final magnitude = Money(grows.abs(), currency: currency);
    final nothing = Money(0, currency: currency);

    return PositionEntry(
      id: id,
      entryDate: on,
      source: source,
      memo: memo,
      reference: reference,
      reversesId: reversesId,
      lines: [
        PositionLine(
          ledgerAccountName: record.name,
          classification: isLiability ? 'liability' : 'asset',
          debit: recordOnDebit ? magnitude : nothing,
          credit: recordOnDebit ? nothing : magnitude,
        ),
        PositionLine(
          // The **label**, because that is what the server sends: a
          // system account's stored name is its key, and `_line_name` at
          // the edge turns it into a sentence in the reader's language.
          // English only here, as every refusal in this mock is.
          ledgerAccountName: source == EntrySources.opening
              ? 'Opening balances'
              : 'Revaluations',
          classification: 'equity',
          debit: recordOnDebit ? nothing : magnitude,
          credit: recordOnDebit ? magnitude : nothing,
        ),
      ],
    );
  }
}

/// One currency's running totals while a position is being added up.
class _Tally {
  int assets = 0;
  int liabilities = 0;
  int equity = 0;
  Currency currency = Currency.tzs;

  void addAsset(Money amount) {
    assets += amount.minorUnits;
    currency = amount.currency;
  }

  void addLiability(Money amount) {
    liabilities += amount.minorUnits;
    currency = amount.currency;
  }

  /// What the entries put on the equity side, counted separately.
  void addEquity(int minor) => equity += minor;

  PositionTotals totals() => PositionTotals(
    assets: Money(assets, currency: currency),
    liabilities: Money(liabilities, currency: currency),
    netWorth: Money(assets - liabilities, currency: currency),
    // **Compared, not asserted.** The first version of this line read
    // `assets - liabilities == assets - liabilities`, which is true for
    // every input there is — a check that cannot fail, which is worse
    // than no check because the screen would say *balanced* over a
    // ledger that was not.
    //
    // Equity is now summed from the other side of every entry, so this
    // is the same comparison `positions.equation_holds` makes on the
    // server and it can come out false.
    balances: assets - liabilities == equity,
  );
}

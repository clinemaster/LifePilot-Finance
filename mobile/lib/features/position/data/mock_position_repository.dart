import '../../../core/mock/mock_delay.dart';
import '../../../core/api/api_client.dart';
import '../../../core/money/money.dart';
import '../../../core/review/broken_reads.dart';
import '../../transactions/domain/transaction.dart';
import '../domain/position.dart';
import '../domain/position_postings.dart';
import '../domain/position_repository.dart';

/// A financial position, without a server.
///
/// ## It keeps a chart of accounts, and that is the point
///
/// This mock could have stored a balance on each record and been a third
/// shorter. It posts **double entries into named ledger accounts**
/// instead, because the figures every screen in this feature shows are
/// derived ones — a balance, a net worth, and whether `assets =
/// liabilities + equity + income - expense` — and a mock that computed
/// them some other way would be a mock that disagrees with the server
/// about the one property the whole feature exists to establish.
///
/// So [_post] keeps the same invariant `positions.balanced` does, a
/// valuation posts the **difference** the way `restatement_lines` does,
/// and `balances` comes out of the sums rather than being hard-coded to
/// true. A screen reviewed in a mock build is reviewed against the real
/// arithmetic.
///
/// ## Release 2 Phase J rebuilt the ledger underneath it
///
/// Phase I's version keyed everything on a **reference**: one entry was
/// one record plus equity, and a balance was the sum of the entries
/// mentioning that record. That was enough while the only things posting
/// were opening balances and valuations, which always touch exactly one
/// record.
///
/// Phase 2 posts **transfers** — two accounts, neither of them equity —
/// and loan repayments, which touch three accounts at once. A reference
/// cannot name two records, so the model could not express them. It is
/// now what the server has: a chart of ledger accounts, entries made of
/// explicit lines, and balances summed per account and signed by
/// classification.
///
/// Three things fall out of it, and all three are why the rewrite was
/// worth more than a workaround: the history screen shows the **real**
/// account names rather than ones fabricated from the reference, a
/// reading as of a past date is the same sum with one more condition, and
/// `reconcile` has something true to check.
///
/// `tests/test_api_positions.py`, `tests/test_posting.py` and
/// `tests/test_positions.py` hold the server's half;
/// `test/position/mock_position_repository_test.dart` holds that this one
/// agrees with it.
///
/// ## Refusals arrive as `ApiRejected`, in English only
///
/// The same exception an API build raises, so a screen has one failure
/// surface rather than two. English here while the server's are written in
/// both languages — the trade every mock in this project makes, and
/// acceptable for the same reason: this path has no server to word
/// anything, and it is a review affordance rather than a shipping one.
class MockPositionRepository implements PositionRepository, PositionPostings {
  MockPositionRepository({
    required this.now,
    this.delay = MockDelay.read,
    List<HeldRecord>? seed,
    this.readsFail = readsWork,
    // Copied, never held: a test passes `const []` to review the empty
    // state and the first save then dies on an unmodifiable list, which
    // is a defect in the mock wearing the shape of a broken screen.
  }) : _held = seed == null ? _seeded(now()) : [...seed] {
    // A seeded position with no entries would show five records and a net
    // worth of nothing, which is a demo of the empty state wearing the
    // full one's clothes. The openings are posted here rather than built
    // as literals so they go through [_post] — the same balanced entry a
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
  final List<ExchangeRate> _rates = [];

  /// The chart of accounts, keyed by id, as the server keeps it.
  final Map<int, _Ledger> _chart = {};

  int _next = 100;
  int _nextLedger = 1;
  int _nextRate = 1;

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

  // --- the chart ------------------------------------------------------------

  /// The ledger account a record posts to, made on first use.
  ///
  /// Lazily, as `services._system_account` does it, so a chart holds no
  /// accounts nobody has posted to.
  int _ledgerFor(HeldRecord held) {
    final key = '${held.kind}:${held.id}';
    for (final entry in _chart.entries) {
      if (entry.value.systemKey == key) return entry.key;
    }

    final id = _nextLedger++;
    _chart[id] = _Ledger(
      id: id,
      name: held.name,
      classification: held.kind == RecordKinds.liability ? _liability : _asset,
      currency: held.currency,
      systemKey: key,
    );
    return id;
  }

  /// A system account — equity, a category, or a disposal result.
  ///
  /// [name] is the **worded** label rather than the key, because that is
  /// what the server sends: a system account's stored name is its key and
  /// `_line_name` at the edge turns it into a sentence. English only here,
  /// as every refusal in this mock is.
  int _systemLedger({
    required String key,
    required String name,
    required String classification,
    required Currency currency,
  }) {
    for (final entry in _chart.entries) {
      if (entry.value.systemKey == key &&
          entry.value.currency.code == currency.code) {
        return entry.key;
      }
    }

    final id = _nextLedger++;
    _chart[id] = _Ledger(
      id: id,
      name: name,
      classification: classification,
      currency: currency,
      systemKey: key,
    );
    return id;
  }

  int _equityLedger(String source, Currency currency) => _systemLedger(
    key: source == EntrySources.opening ? 'opening_balances' : 'revaluations',
    name: source == EntrySources.opening ? 'Opening balances' : 'Revaluations',
    classification: _equity,
    currency: currency,
  );

  /// Where the two halves of a currency exchange meet (§10).
  ///
  /// **Equity**, matching `positions.FX_CLEARING`, which is what makes
  /// the exchanged principal neither income nor expense in this mock the
  /// same way it is on the server. A mock that classified it as income
  /// would show a screen a reviewer could not trust.
  int _clearingLedger(Currency currency) => _systemLedger(
    key: 'fx_clearing',
    name: 'Currency exchange',
    classification: _equity,
    currency: currency,
  );

  int _categoryLedger(
    String classification,
    String category,
    Currency currency,
  ) => _systemLedger(
    key: '$classification:$category',
    // The category's own id, de-slugged the way `categories.label_for`
    // does it. The real one labels from the catalogue; a mock that
    // invented prose here would be putting words on a screen the server
    // would never send.
    name: _deslug(category),
    classification: classification,
    currency: currency,
  );

  int _disposalLedger({required bool gain, required Currency currency}) =>
      _systemLedger(
        key: gain ? 'gain_on_disposal' : 'loss_on_disposal',
        name: gain ? 'Gain on disposal' : 'Loss on disposal',
        classification: gain ? _income : _expense,
        currency: currency,
      );

  static String _deslug(String id) {
    if (id.isEmpty) return id;
    final words = id.replaceAll('_', ' ');
    return words[0].toUpperCase() + words.substring(1);
  }

  // --- the ledger -----------------------------------------------------------

  /// Post one balanced entry, or refuse it.
  ///
  /// The same invariant the engine's `positions.balanced` holds, and two
  /// of its four refusals: an entry with no lines says nothing, and sides
  /// that disagree is the one the whole method is for. A mock that
  /// skipped either would let a screen be designed against a ledger that
  /// cannot exist.
  _Entry _post({
    required DateTime on,
    required String source,
    required String reference,
    required String memo,
    required Currency currency,
    required List<_Line> lines,
    String? reversesId,
  }) {
    final live = [
      for (final line in lines)
        if (!line.isEmpty) line,
    ];
    if (live.isEmpty) {
      throw const ApiRejected('There is nothing to post.');
    }

    var debits = 0;
    var credits = 0;
    for (final line in live) {
      debits += line.debit;
      credits += line.credit;
    }
    if (debits != credits) {
      throw const ApiRejected('That entry does not balance.');
    }

    final entry = _Entry(
      id: '${_next++}',
      on: on,
      source: source,
      reference: reference,
      memo: memo,
      currency: currency,
      reversesId: reversesId,
      lines: live,
    );
    _entries.insert(0, entry);
    return entry;
  }

  /// Two lines: a figure moved from one account to another.
  ///
  /// A negative figure swaps the sides, which is `movement_lines`' rule
  /// and the reason a fall in value needs no second code path.
  List<_Line> _pair({
    required int debit,
    required int credit,
    required int minor,
  }) {
    if (minor == 0) return const [];
    final from = minor > 0 ? debit : credit;
    final to = minor > 0 ? credit : debit;
    final magnitude = minor.abs();
    return [
      _Line(ledger: from, debit: magnitude),
      _Line(ledger: to, credit: magnitude),
    ];
  }

  /// What the entries say each ledger account holds.
  ///
  /// Summed rather than stored, which is the decision the whole feature
  /// rests on: the figure on a card and the history behind it cannot
  /// disagree. Signed by classification, which is `positions.signed`.
  ///
  /// [asOf] counts only entries whose **effective date** is on or before
  /// it — Phase J §5, and the one condition that makes a historical
  /// reading the same sum rather than a second implementation.
  Map<int, int> _balances({DateTime? asOf}) {
    final totals = <int, int>{for (final id in _chart.keys) id: 0};

    for (final entry in _entries) {
      if (asOf != null && _dayOf(entry.on).isAfter(_dayOf(asOf))) continue;

      for (final line in entry.lines) {
        final ledger = _chart[line.ledger];
        if (ledger == null) continue;
        totals[line.ledger] =
            (totals[line.ledger] ?? 0) +
            (ledger.growsOnDebit
                ? line.debit - line.credit
                : line.credit - line.debit);
      }
    }
    return totals;
  }

  int _balanceOf(HeldRecord held, {DateTime? asOf}) =>
      _balances(asOf: asOf)[_ledgerFor(held)] ?? 0;

  static DateTime _dayOf(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  // --- reads ----------------------------------------------------------------

  @override
  Future<FinancialPosition> position({DateTime? asOf, String? currency}) async {
    _refuseIfReadsAreBroken();
    await _wait();

    if (asOf != null && _dayOf(asOf).isAfter(_dayOf(now()))) {
      throw const ApiRejected(
        'A position can only be read for a date that has happened.',
      );
    }

    final accounts = _accounts(asOf: asOf);
    final assets = _assets(asOf: asOf);
    final liabilities = _liabilities(asOf: asOf);

    // Every figure from the chart, which is what makes `balances` a
    // comparison rather than a restatement: the record side and the
    // contra side are summed independently and then checked against each
    // other.
    final balances = _balances(asOf: asOf);
    final byCurrency = <String, _Tally>{};
    for (final ledger in _chart.values) {
      final tally = byCurrency.putIfAbsent(
        ledger.currency.code,
        () => _Tally(ledger.currency),
      );
      tally.add(ledger.classification, balances[ledger.id] ?? 0);
    }

    final codes = byCurrency.keys.toList()..sort();
    final totals = [for (final code in codes) byCurrency[code]!.totals()];

    final base = FinancialPosition(
      totals: totals,
      accounts: accounts,
      assets: assets,
      liabilities: liabilities,
      possibleDuplicates: [
        if (accounts.isNotEmpty)
          for (final row in assets)
            if (row.mayDuplicateAnAccount) row.id,
      ],
      isEmpty: accounts.isEmpty && assets.isEmpty && liabilities.isEmpty,
      asOf: asOf,
      // Named rather than dropped: §6 asks for a limitation to be
      // disclosed instead of invented, and a reader who sees an account
      // at zero with a note knows more than one who sees a shorter list.
      openedAfter: asOf == null
          ? const []
          : [
              for (final row in accounts)
                if (_dayOf(row.openedOn).isAfter(_dayOf(asOf))) row.id,
            ],
    );

    return currency == null ? base : _converted(base, currency, asOf);
  }

  /// The same position, with every currency also stated in one.
  ///
  /// The originals are untouched — §8 asks for the original amount and
  /// currency to be preserved — and each converted row carries the rate
  /// that made it. A currency with no rate is **named** rather than
  /// dropped, and the combined total is withheld rather than being a
  /// smaller number that looks like an answer.
  FinancialPosition _converted(
    FinancialPosition base,
    String code,
    DateTime? asOf,
  ) {
    final into = _currencyFor(code);
    final on = asOf ?? now();

    final converted = <ConvertedTotals>[];
    final unconvertible = <CurrencyPair>[];
    var assets = 0;
    var liabilities = 0;

    for (final row in base.totals) {
      if (row.currency == into.code) {
        converted.add(
          ConvertedTotals(
            fromCurrency: row.currency,
            assets: row.assets,
            liabilities: row.liabilities,
            netWorth: row.netWorth,
          ),
        );
        assets += row.assets.minorUnits;
        liabilities += row.liabilities.minorUnits;
        continue;
      }

      final rate = _rateOn(source: row.currency, target: into.code, on: on);
      if (rate == null) {
        unconvertible.add(CurrencyPair(from: row.currency, to: into.code));
        continue;
      }

      final theirAssets = _convert(row.assets.minorUnits, rate);
      final theirLiabilities = _convert(row.liabilities.minorUnits, rate);
      converted.add(
        ConvertedTotals(
          fromCurrency: row.currency,
          assets: Money(theirAssets, currency: into),
          liabilities: Money(theirLiabilities, currency: into),
          netWorth: Money(theirAssets - theirLiabilities, currency: into),
          rate: AppliedRate(
            fromMinor: rate.fromMinor,
            toMinor: rate.toMinor,
            effectiveOn: rate.effectiveOn,
          ),
        ),
      );
      assets += theirAssets;
      liabilities += theirLiabilities;
    }

    return FinancialPosition(
      totals: base.totals,
      accounts: base.accounts,
      assets: base.assets,
      liabilities: base.liabilities,
      possibleDuplicates: base.possibleDuplicates,
      isEmpty: base.isEmpty,
      asOf: base.asOf,
      openedAfter: base.openedAfter,
      reportingCurrency: into.code,
      converted: converted,
      combined: unconvertible.isNotEmpty
          ? null
          : PositionTotals(
              assets: Money(assets, currency: into),
              liabilities: Money(liabilities, currency: into),
              netWorth: Money(assets - liabilities, currency: into),
              balances: true,
            ),
      unconvertible: unconvertible,
    );
  }

  /// The newest rate for a pair effective on or before a date.
  ///
  /// Looks for the pair as asked and then for its **inverse**, so a table
  /// holding USD→TZS answers a TZS→USD question without anybody storing
  /// the reciprocal — a second figure to keep in step, and one that
  /// cannot be exactly the reciprocal of the first in integers.
  _Rate? _rateOn({
    required String source,
    required String target,
    required DateTime on,
  }) {
    final day = _dayOf(on);
    _Rate? best;

    for (final rate in _rates) {
      if (_dayOf(rate.effectiveOn).isAfter(day)) continue;
      final forward = rate.source.code == source && rate.target.code == target;
      final backward = rate.source.code == target && rate.target.code == source;
      if (!forward && !backward) continue;
      if (best != null && !rate.effectiveOn.isAfter(best.effectiveOn)) continue;

      best = _Rate(
        fromMinor: forward ? rate.fromMinor : rate.toMinor,
        toMinor: forward ? rate.toMinor : rate.fromMinor,
        effectiveOn: rate.effectiveOn,
      );
    }
    return best;
  }

  /// Integer arithmetic, rounded half away from zero on the magnitude —
  /// `exchange.convert`, line for line, so the two cannot disagree about
  /// a shilling.
  static int _convert(int minor, _Rate rate) {
    if (minor == 0) return 0;
    final magnitude = minor.abs();
    final numerator = magnitude * rate.toMinor;
    var quotient = numerator ~/ rate.fromMinor;
    if ((numerator % rate.fromMinor) * 2 >= rate.fromMinor) quotient += 1;
    return minor > 0 ? quotient : -quotient;
  }

  @override
  Future<PositionReconciliation> reconcile({DateTime? asOf}) async {
    _refuseIfReadsAreBroken();
    await _wait();

    final unbalanced = <String>[];
    final orphaned = <String>[];
    final standing = <String, List<String>>{};
    final undone = {
      for (final entry in _entries)
        if (entry.reversesId != null) entry.reversesId!,
    };

    for (final entry in _entries) {
      var debits = 0;
      var credits = 0;
      for (final line in entry.lines) {
        debits += line.debit;
        credits += line.credit;
        if (!_chart.containsKey(line.ledger)) orphaned.add(entry.id);
      }
      if (debits != credits) unbalanced.add(entry.id);

      if (entry.reference.startsWith('transaction:') &&
          entry.source != EntrySources.reversal &&
          !undone.contains(entry.id)) {
        standing.putIfAbsent(entry.reference, () => []).add(entry.id);
      }
    }

    final found = await position(asOf: asOf);
    final doubled = [
      for (final entry in standing.entries)
        if (entry.value.length > 1) entry.key,
    ];

    return PositionReconciliation(
      // **A mock cannot see the transactions table**, so the check for a
      // transaction the books never heard of is the server's to make —
      // this one reports an empty list there and says so in its own
      // docstring rather than inventing a pass. What it can check is its
      // own books, which is the other four.
      isReconciled:
          unbalanced.isEmpty &&
          orphaned.isEmpty &&
          doubled.isEmpty &&
          found.isBalanced,
      asOf: asOf,
      entriesChecked: _entries.length,
      ledgerAccountsChecked: _chart.length,
      currenciesChecked: found.totals.length,
      totals: found.totals,
      unbalancedEntries: unbalanced,
      orphanedLines: orphaned,
      doubledTransactions: doubled,
      currenciesOutOfBalance: [
        for (final row in found.totals)
          if (!row.balances) row.currency,
      ],
    );
  }

  @override
  Future<List<ExchangeRate>> rates() async {
    _refuseIfReadsAreBroken();
    await _wait();
    return List.unmodifiable(_rates);
  }

  @override
  Future<ExchangeRate> recordRate(RateDraft draft) async {
    await _wait();

    if (!draft.isPair) {
      throw const ApiRejected(
        'A currency does not need a rate against itself.',
      );
    }
    if (!draft.hasFigures) {
      throw const ApiRejected('An exchange rate has to be greater than zero.');
    }
    _checkEffective(draft.effectiveOn);

    final made = ExchangeRate(
      id: '${_nextRate++}',
      source: _currencyFor(draft.source),
      target: _currencyFor(draft.target),
      fromMinor: draft.fromMinor,
      toMinor: draft.toMinor,
      effectiveOn: draft.effectiveOn,
      note: draft.note.trim(),
    );
    // Newest first, as the server lists them.
    _rates.insert(0, made);
    return made;
  }

  @override
  Future<ExchangeResult> exchangeCurrency(ExchangeDraft draft) async {
    await _wait();

    // Accounts only: §10 is an exchange between two **accounts**, and an
    // asset or a liability has no currency to change.
    final from = _recordFor(RecordKinds.account, draft.fromAccountId);
    final to = _recordFor(RecordKinds.account, draft.toAccountId);
    if (from == null || to == null) {
      throw const ApiRejected('That account could not be found.');
    }
    if (draft.fromAccountId == draft.toAccountId) {
      throw const ApiRejected(
        'A transfer has to be between two different accounts.',
      );
    }
    if (from.currency.code == to.currency.code) {
      throw const ApiRejected(
        'Both accounts are in the same currency. Record a transfer instead.',
      );
    }
    if (draft.fromMinor <= 0 || draft.toMinor <= 0) {
      throw const ApiRejected('An amount has to be greater than zero.');
    }
    _checkEffective(draft.effectiveOn);

    // **Two entries, one per currency**, exactly as the server posts
    // them: an entry is single-currency, and `_post` here balances each
    // one on its own just as `services._post` does. A mock that wrote one
    // mixed entry would balance and mean nothing, and would let a screen
    // be reviewed against arithmetic that cannot ship.
    final leaving = _post(
      on: draft.effectiveOn,
      source: EntrySources.exchange,
      reference: '',
      memo: draft.memo.trim(),
      currency: from.currency,
      lines: [
        _Line(ledger: _clearingLedger(from.currency), debit: draft.fromMinor),
        _Line(ledger: _ledgerFor(from), credit: draft.fromMinor),
      ],
    );

    final arriving = _post(
      on: draft.effectiveOn,
      source: EntrySources.exchange,
      reference: '',
      memo: draft.memo.trim(),
      currency: to.currency,
      lines: [
        _Line(ledger: _ledgerFor(to), debit: draft.toMinor),
        _Line(ledger: _clearingLedger(to.currency), credit: draft.toMinor),
      ],
    );

    // §10's fee: an ordinary expense in the **source** currency, never
    // folded into either half, where it would be an expense hiding inside
    // equity.
    _Entry? fee;
    if (draft.feeMinor > 0) {
      fee = _post(
        on: draft.effectiveOn,
        source: EntrySources.exchange,
        reference: '',
        memo: draft.memo.trim(),
        currency: from.currency,
        lines: [
          _Line(
            ledger: _categoryLedger(
              _expense,
              draft.feeCategory.isEmpty ? 'other' : draft.feeCategory,
              from.currency,
            ),
            debit: draft.feeMinor,
          ),
          _Line(ledger: _ledgerFor(from), credit: draft.feeMinor),
        ],
      );
    }

    return ExchangeResult(
      group: leaving.id,
      fromEntryId: leaving.id,
      toEntryId: arriving.id,
      feeEntryId: fee?.id,
      fromCurrency: from.currency.code,
      toCurrency: to.currency.code,
      fromMinor: draft.fromMinor,
      toMinor: draft.toMinor,
      feeMinor: draft.feeMinor,
    );
  }

  @override
  Future<void> forgetRate(String id) async {
    await _wait();
    final before = _rates.length;
    _rates.removeWhere((rate) => rate.id == id);
    if (_rates.length == before) throw const ApiNotFound();
  }

  @override
  Future<List<PositionEntry>> history({int offset = 0}) async {
    _refuseIfReadsAreBroken();
    await _wait();

    return [
      for (final entry in _entries.skip(offset).take(50)) entry.asEntry(_chart),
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

  List<FinancialAccount> _accounts({DateTime? asOf}) => [
    for (final held in _held)
      if (held.kind == RecordKinds.account)
        FinancialAccount(
          id: held.id,
          name: held.name,
          accountType: held.category,
          institution: held.counterparty,
          description: held.description,
          currentBalance: Money(
            _balanceOf(held, asOf: asOf),
            currency: held.currency,
          ),
          openedOn: held.effectiveOn,
          isActive: held.isActive,
        ),
  ];

  List<PositionAsset> _assets({DateTime? asOf}) => [
    for (final held in _held)
      if (held.kind == RecordKinds.asset)
        PositionAsset(
          id: held.id,
          name: held.name,
          category: held.category,
          description: held.description,
          value: Money(_balanceOf(held, asOf: asOf), currency: held.currency),
          valuedOn: held.effectiveOn,
          acquiredOn: held.acquiredOn,
          isActive: held.isActive,
          documentIds: List.unmodifiable(held.documentIds),
        ),
  ];

  List<Liability> _liabilities({DateTime? asOf}) => [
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
            _balanceOf(held, asOf: asOf),
            currency: held.currency,
          ),
          openedOn: held.effectiveOn,
          isActive: held.isActive,
        ),
  ];

  // --- what a transaction posts (Release 2 Phase J) -------------------------
  //
  // The same seven events `positions.py` posts, and the same three
  // reasons for posting nothing. The point of this half is that a
  // reviewer with no backend watches an account balance move when they
  // record an expense, which is what the server does — and a mock that
  // did only its own half would let the position screens be reviewed
  // against a ledger that never changes.

  @override
  void post(Transaction transaction) {
    if (!transaction.namesAnAccount) return;
    if (transaction.status.isScheduled) return;
    if (transaction.amount.minorUnits == 0) return;
    if (_standing(transaction.id).isNotEmpty) return;

    final account = _recordFor(
      RecordKinds.account,
      transaction.financialAccountId!,
    );
    if (account == null) return;
    if (account.currency.code != transaction.amount.currency.code) return;

    // A counterpart this mock cannot find is one the server would refuse.
    // Refusing here would mean a saved transaction and a thrown error
    // from inside an unrelated screen, so posting nothing is the honest
    // half: the transaction exists and is not in the books, which is a
    // state this product already has a name for.
    HeldRecord? other;
    if (transaction.counterpartKind != null) {
      other = _recordFor(
        transaction.counterpartKind!,
        transaction.counterpartId ?? '',
      );
      if (other == null) return;
      if (other.currency.code != transaction.amount.currency.code) return;
    }

    final currency = transaction.amount.currency;
    final magnitude = transaction.amount.minorUnits.abs();
    final ledger = _ledgerFor(account);
    final memo = transaction.description.isEmpty
        ? transaction.categoryLabel
        : transaction.description;

    final lines = switch (transaction.movement) {
      TransactionMovement.income => _pair(
        debit: ledger,
        credit: _categoryLedger(_income, transaction.categoryId, currency),
        minor: magnitude,
      ),
      TransactionMovement.expense => _pair(
        debit: _categoryLedger(_expense, transaction.categoryId, currency),
        credit: ledger,
        minor: magnitude,
      ),
      // The sign says which end of the transfer this row is, and either
      // spelling is the same two lines.
      TransactionMovement.transfer => _pair(
        debit: transaction.amount.minorUnits < 0
            ? _ledgerFor(other!)
            : ledger,
        credit: transaction.amount.minorUnits < 0
            ? ledger
            : _ledgerFor(other!),
        minor: magnitude,
      ),
      TransactionMovement.loanReceived => _pair(
        debit: ledger,
        credit: _ledgerFor(other!),
        minor: magnitude,
      ),
      TransactionMovement.loanRepaid => _repaymentLines(
        transaction,
        account: ledger,
        debt: _ledgerFor(other!),
      ),
      TransactionMovement.assetBought => _pair(
        debit: _ledgerFor(other!),
        credit: ledger,
        minor: magnitude,
      ),
      TransactionMovement.assetSold => _saleLines(
        transaction,
        account: ledger,
        asset: other!,
      ),
    };

    _post(
      on: transaction.date,
      source: _sourceFor(transaction.movement),
      reference: 'transaction:${transaction.id}',
      memo: memo,
      currency: currency,
      lines: lines,
    );
  }

  @override
  void unpost(String transactionId) {
    for (final entry in _standing(transactionId).toList()) {
      _post(
        on: entry.on,
        source: EntrySources.reversal,
        reference: entry.reference,
        memo: entry.memo,
        currency: entry.currency,
        reversesId: entry.id,
        // The same lines, the other way up — `positions.reversing`.
        lines: [
          for (final line in entry.lines)
            _Line(ledger: line.ledger, debit: line.credit, credit: line.debit),
        ],
      );
    }
  }

  @override
  void repost(Transaction transaction) {
    unpost(transaction.id);
    post(transaction);
  }

  /// The entries for a transaction that nothing has reversed.
  ///
  /// The same two clauses `services._live_entries` has, and both are
  /// needed: without the first a corrected transaction looks posted
  /// twice, and without the second its reversal looks like a posting of
  /// its own.
  Iterable<_Entry> _standing(String transactionId) {
    final reference = 'transaction:$transactionId';
    final undone = {
      for (final entry in _entries)
        if (entry.reversesId != null) entry.reversesId!,
    };
    return _entries.where(
      (entry) =>
          entry.reference == reference &&
          entry.reversesId == null &&
          !undone.contains(entry.id),
    );
  }

  /// Three lines: the principal against the debt, the interest as an
  /// expense, the whole payment out of the account.
  List<_Line> _repaymentLines(
    Transaction transaction, {
    required int account,
    required int debt,
  }) {
    final total = transaction.amount.minorUnits.abs();
    final interest = transaction.interestMinorUnits.clamp(0, total);
    final principal = total - interest;

    return [
      if (principal > 0) _Line(ledger: debt, debit: principal),
      if (interest > 0)
        _Line(
          ledger: _categoryLedger(
            _expense,
            transaction.categoryId,
            transaction.amount.currency,
          ),
          debit: interest,
        ),
      _Line(ledger: account, credit: total),
    ];
  }

  /// The proceeds in, the carrying amount out, and the difference as a
  /// gain or a loss — §3's *where the cost-basis information exists*,
  /// which it does because the carrying amount is this ledger's own
  /// figure for the asset.
  List<_Line> _saleLines(
    Transaction transaction, {
    required int account,
    required HeldRecord asset,
  }) {
    final proceeds = transaction.amount.minorUnits.abs();
    final carrying = _balanceOf(asset);
    final difference = proceeds - carrying;
    final currency = transaction.amount.currency;

    return [
      if (proceeds > 0) _Line(ledger: account, debit: proceeds),
      if (carrying > 0) _Line(ledger: _ledgerFor(asset), credit: carrying),
      if (difference > 0)
        _Line(
          ledger: _disposalLedger(gain: true, currency: currency),
          credit: difference,
        ),
      if (difference < 0)
        _Line(
          ledger: _disposalLedger(gain: false, currency: currency),
          debit: -difference,
        ),
    ];
  }

  static String _sourceFor(TransactionMovement movement) => switch (movement) {
    TransactionMovement.income => EntrySources.incomeReceived,
    TransactionMovement.expense => EntrySources.expensePaid,
    TransactionMovement.transfer => EntrySources.transfer,
    TransactionMovement.loanReceived => EntrySources.loanDisbursement,
    TransactionMovement.loanRepaid => EntrySources.loanRepayment,
    TransactionMovement.assetBought => EntrySources.assetPurchase,
    TransactionMovement.assetSold => EntrySources.assetSale,
  };

  HeldRecord? _recordFor(String kind, String id) {
    for (final held in _held) {
      if (held.kind == kind && held.id == id) return held;
    }
    return null;
  }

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
    _renameLedger(held);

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
    _renameLedger(held);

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
    final difference = valueMinor - _balanceOf(held);

    // The **difference**, as `positions.restatement_lines` posts it.
    // Posting the figure would double the asset and the history would
    // show a plot of land bought twice.
    if (difference != 0) {
      _post(
        on: valuedOn,
        source: EntrySources.valuation,
        reference: '${held.kind}:${held.id}',
        memo: memo.trim().isEmpty ? held.name : memo.trim(),
        currency: held.currency,
        lines: _pair(
          debit: _ledgerFor(held),
          credit: _equityLedger(EntrySources.valuation, held.currency),
          minor: difference,
        ),
      );
    }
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
    _renameLedger(held);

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
    final difference = outstandingMinor - _balanceOf(held);

    if (difference != 0) {
      _post(
        on: effectiveOn,
        source: EntrySources.adjustment,
        reference: '${held.kind}:${held.id}',
        memo: memo.trim().isEmpty ? held.name : memo.trim(),
        currency: held.currency,
        lines: _pair(
          debit: _equityLedger(EntrySources.adjustment, held.currency),
          credit: _ledgerFor(held),
          minor: difference,
        ),
      );
    }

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

    _open(held, amountMinor, on: effectiveOn);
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

    final made = _post(
      on: original.on,
      source: EntrySources.reversal,
      reference: original.reference,
      memo: memo.trim().isEmpty ? original.memo : memo.trim(),
      currency: original.currency,
      reversesId: id,
      lines: [
        for (final line in original.lines)
          _Line(ledger: line.ledger, debit: line.credit, credit: line.debit),
      ],
    );
    return made.asEntry(_chart);
  }

  @override
  Future<PositionAsset> attachDocument(
    String assetId,
    String documentId,
  ) async {
    await _wait();
    final held = _find(assetId, RecordKinds.asset);
    if (!held.documentIds.contains(documentId)) {
      held.documentIds.add(documentId);
    }
    return _assets().firstWhere((row) => row.id == assetId);
  }

  @override
  Future<PositionAsset> detachDocument(
    String assetId,
    String documentId,
  ) async {
    await _wait();
    _find(assetId, RecordKinds.asset).documentIds.remove(documentId);
    return _assets().firstWhere((row) => row.id == assetId);
  }

  // --- the rules, as the server has them ------------------------------------

  void _open(HeldRecord held, int minor, {DateTime? on}) {
    if (minor == 0) return;

    // An asset is debited and equity credited; a liability is the other
    // way round — `positions.opening_lines`, which works off the sign so
    // an overdrawn account needs no second path.
    final record = _ledgerFor(held);
    final equity = _equityLedger(EntrySources.opening, held.currency);
    final growsOnDebit = held.kind != RecordKinds.liability;

    _post(
      on: on ?? held.effectiveOn,
      source: EntrySources.opening,
      reference: '${held.kind}:${held.id}',
      memo: held.name,
      currency: held.currency,
      lines: _pair(
        debit: growsOnDebit ? record : equity,
        credit: growsOnDebit ? equity : record,
        minor: minor,
      ),
    );
  }

  /// Keep the chart's name in step with the record's.
  ///
  /// The server has no equivalent — its chart holds the name a record was
  /// created with, and the history shows that — but a mock that let the
  /// two drift would show an old name on the history screen beside a new
  /// one on the list, which a reviewer would read as a bug in the app.
  void _renameLedger(HeldRecord held) {
    final ledger = _chart[_ledgerFor(held)];
    if (ledger != null) ledger.name = held.name;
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
    if (_dayOf(when).isAfter(_dayOf(today))) {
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

  /// The currency for [code].
  ///
  /// `Currency.byCode` rather than a loop of its own: this walked
  /// `Currency.supported` and fell back to `Currency.tzs` until
  /// Release 2 Phase L, which was one of fifteen copies of the same
  /// six lines — and a mislabelling bug once the catalogue grew to
  /// 155, because an unrecognised code came back as shillings.
  static Currency _currencyFor(String? code) =>
      Currency.byCode(code ?? '');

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

/// The five classifications, as the server spells them on the wire.
const String _asset = 'asset';
const String _liability = 'liability';
const String _equity = 'equity';
const String _income = 'income';
const String _expense = 'expense';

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

/// One account in the chart.
class _Ledger {
  _Ledger({
    required this.id,
    required this.name,
    required this.classification,
    required this.currency,
    required this.systemKey,
  });

  final int id;
  String name;
  final String classification;
  final Currency currency;
  final String systemKey;

  /// Which side increases this account — `positions.INCREASES_ON_DEBIT`.
  ///
  /// Expense sits with asset, which is the pairing people misremember:
  /// spending money is `Dr Expense / Cr Cash`, so the expense side has to
  /// be the debit side for the entry to balance against an asset that
  /// fell.
  bool get growsOnDebit =>
      classification == _asset || classification == _expense;
}

/// One side of one posting.
class _Line {
  const _Line({required this.ledger, this.debit = 0, this.credit = 0});

  final int ledger;
  final int debit;
  final int credit;

  bool get isEmpty => debit == 0 && credit == 0;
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
    required this.lines,
    this.reversesId,
  });

  final String id;
  final DateTime on;
  final String source;
  final String reference;
  final String memo;
  final Currency currency;
  final List<_Line> lines;
  final String? reversesId;

  bool get isReversal => source == EntrySources.reversal;

  /// The lines this entry is, as a screen reads them.
  ///
  /// Read **from the chart** rather than fabricated from the reference,
  /// which is what Phase J's rebuild bought: the history screen shows the
  /// account a line actually moved, including the second account in a
  /// transfer — which the old model could not name at all.
  PositionEntry asEntry(Map<int, _Ledger> chart) => PositionEntry(
    id: id,
    entryDate: on,
    source: source,
    memo: memo,
    reference: reference,
    reversesId: reversesId,
    lines: [
      for (final line in lines)
        PositionLine(
          ledgerAccountName: chart[line.ledger]?.name ?? '',
          classification: chart[line.ledger]?.classification ?? '',
          debit: Money(line.debit, currency: currency),
          credit: Money(line.credit, currency: currency),
        ),
    ],
  );
}

/// A rate, reduced to what a conversion needs.
class _Rate {
  const _Rate({
    required this.fromMinor,
    required this.toMinor,
    required this.effectiveOn,
  });

  final int fromMinor;
  final int toMinor;
  final DateTime effectiveOn;
}

/// One currency's running totals while a position is being added up.
class _Tally {
  _Tally(this.currency);

  final Currency currency;

  int assets = 0;
  int liabilities = 0;
  int equity = 0;
  int income = 0;
  int expense = 0;

  void add(String classification, int minor) {
    switch (classification) {
      case _asset:
        assets += minor;
      case _liability:
        liabilities += minor;
      case _income:
        income += minor;
      case _expense:
        expense += minor;
      default:
        equity += minor;
    }
  }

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
    // The two result terms are Phase J's. Nothing here closes a period,
    // so a year's income and expense sit in their own accounts and the
    // equation has to carry them — without them, every ledger that had
    // ever posted a transaction would read as out of balance.
    balances: assets == liabilities + equity + income - expense,
  );
}

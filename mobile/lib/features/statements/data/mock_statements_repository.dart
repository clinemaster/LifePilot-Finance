import '../../../core/mock/mock_delay.dart';
import '../../../core/api/api_client.dart';
import '../../../core/money/money.dart';
import '../../../core/review/broken_reads.dart';
import '../domain/statement.dart';
import '../domain/statements_repository.dart';

/// Financial statements, without a server.
///
/// ## It keeps postings and sums them, like the mock position does
///
/// This could have held a finished income statement per month and been a
/// third shorter. It keeps **dated postings** instead and sums them per
/// window, because the three properties every screen in this feature
/// exists to show are properties of that sum:
///
/// - a statement of financial position is **cumulative** (§4), so the
///   same postings read as at two dates must give two different answers
///   and a period sum must be impossible to write by accident;
/// - a comparison is one window against another over the same postings
///   (§6), which is only interesting if the two windows really differ;
/// - a figure with **nothing before it** has no percentage (§6), and
///   that case has to be reachable in a build with no backend.
///
/// So a screen reviewed in a mock build is reviewed against the real
/// arithmetic, which is `mock_position_repository`'s own argument.
///
/// ## What it deliberately does not do
///
/// It never posts a transfer, a loan disbursement or a principal
/// repayment to an income or expense section, because the server cannot:
/// those entries touch two assets, or an asset and a liability, and
/// §3's three exclusions are structural rather than filtered. [_seeded]
/// includes all three so that the exclusion is **visible** — the loan is
/// in the liabilities and nowhere in the expenses.
///
/// ## Sections carry a key and no words
///
/// The server words a section in the reader's language, and this has no
/// reader to word for. It sends the key with an empty label and the
/// screen's own catalogue supplies the sentence — the arrangement
/// `mock_notification_repository` uses for a notice, and for the same
/// reason: a mock that wrote English would make the Kiswahili review
/// build a build nobody can read.
class MockStatementsRepository implements StatementsRepository {
  MockStatementsRepository({
    required this.now,
    this.delay = MockDelay.read,
    List<MockPosting>? seed,
    this.readsFail = readsWork,
    // Copied, never held: a test passes `const []` to review the empty
    // state and the first save then dies on an unmodifiable list.
  }) : _postings = seed == null ? _seeded(now()) : [...seed];

  final DateTime Function() now;
  final Duration delay;

  /// Whether a read should fail, asked **at the moment of the read**.
  ///
  /// Review controls' one switch (Stage 23, risk R72), so the error state
  /// each of these screens has is reachable with no backend.
  final bool Function() readsFail;

  final List<MockPosting> _postings;
  final List<SavedStatement> _saved = [];
  final Map<String, Map<String, Map<String, int>>> _figures = {};
  int _nextId = 1;

  static const String _currency = 'TZS';

  // --- the reads ---------------------------------------------------------

  @override
  Future<IncomeReport> income(StatementRequest request) async {
    await _wait();
    final window = resolveWindow(request, _today());

    final notes = _notes(window.end);
    return IncomeReport(
      period: window,
      statements: [_incomeFor(window)],
      notes: notes,
      isReliable: _reliable(notes),
    );
  }

  @override
  Future<PositionReport> position({DateTime? asOf, String? currency}) async {
    await _wait();
    final on = _day(asOf ?? _today());

    final notes = _notes(on);
    return PositionReport(
      asOf: on,
      statements: [_positionAt(on)],
      notes: notes,
      isReliable: _reliable(notes),
    );
  }

  @override
  Future<ComparativeReport> comparative(
    StatementRequest request, {
    DateTime? againstFrom,
    DateTime? againstTo,
  }) async {
    await _wait();
    final today = _today();
    final window = resolveWindow(request, today);
    final earlier = againstFrom != null && againstTo != null
        ? StatementPeriod(
            kind: StatementPeriods.custom,
            start: _day(againstFrom),
            end: _day(againstTo),
          )
        : previousWindow(window);

    final nowIncome = _incomeFor(window);
    final wasIncome = _incomeFor(earlier);

    // §6's position figures are read at each window's **end**, clamped to
    // today where the window is still running: somebody may select July to
    // December in November, and a position on the 31st of December is a
    // date that has not happened.
    final nowPosition = _positionAt(_earlier(window.end, today));
    final wasPosition = _positionAt(_earlier(earlier.end, today));

    return ComparativeReport(
      period: window,
      against: earlier,
      changes: [
        CurrencyComparison(
          currency: _currency,
          income: _change(wasIncome.totalIncome, nowIncome.totalIncome),
          expenses: _change(wasIncome.totalExpenses, nowIncome.totalExpenses),
          net: _change(wasIncome.net, nowIncome.net),
          assets: _change(wasPosition.totalAssets, nowPosition.totalAssets),
          liabilities: _change(
            wasPosition.totalLiabilities,
            nowPosition.totalLiabilities,
          ),
          netWorth: _change(wasPosition.netWorth, nowPosition.netWorth),
          incomeSections: _sectionChanges(wasIncome.income, nowIncome.income),
          expenseSections: _sectionChanges(
            wasIncome.expenses,
            nowIncome.expenses,
          ),
        ),
      ],
    );
  }

  @override
  Future<List<StatementPosting>> postings(
    int ledgerAccountId, {
    DateTime? from,
    DateTime? to,
  }) async {
    await _wait();

    final found = <StatementPosting>[];
    for (final posting in _postings) {
      if (posting.ledgerAccountId != ledgerAccountId) continue;
      if (from != null && posting.on.isBefore(_day(from))) continue;
      if (to != null && posting.on.isAfter(_day(to))) continue;

      found.add(
        StatementPosting(
          entryId: posting.entryId,
          entryDate: posting.on,
          source: posting.source,
          amount: Money(posting.minor, currency: _tzs),
          // An expense is a debit and income a credit, which is the one
          // piece of double entry a drill-through shows: the side the
          // posting landed on.
          isDebit: posting.isExpense || posting.isAsset,
          memo: posting.memo,
          reference: posting.reference,
        ),
      );
    }

    found.sort((a, b) => b.entryDate.compareTo(a.entryDate));
    return found;
  }

  // --- the filing cabinet ------------------------------------------------

  @override
  Future<List<SavedStatement>> saved() async {
    await _wait();
    return List.unmodifiable(_saved.reversed);
  }

  @override
  Future<SavedStatement> save({
    required String kind,
    String title = '',
    StatementRequest? request,
    DateTime? asOf,
  }) async {
    await Future<void>.delayed(delay);

    final today = _today();
    final id = '${_nextId++}';

    if (kind == 'position') {
      final on = _day(asOf ?? today);
      final statement = _positionAt(on);
      _figures[id] = {
        _currency: {
          'total_assets_minor': statement.totalAssets.minorUnits,
          'total_liabilities_minor': statement.totalLiabilities.minorUnits,
          'net_worth_minor': statement.netWorth.minorUnits,
        },
      };
      final made = SavedStatement(
        id: id,
        kind: kind,
        title: title,
        asOf: on,
        currency: _currency,
        generatedAt: today,
      );
      _saved.add(made);
      return made;
    }

    final window = resolveWindow(
      request ?? const StatementRequest(),
      today,
    );
    final statement = _incomeFor(window);
    _figures[id] = {
      _currency: {
        'total_income_minor': statement.totalIncome.minorUnits,
        'total_expenses_minor': statement.totalExpenses.minorUnits,
        'net_minor': statement.net.minorUnits,
      },
    };
    final made = SavedStatement(
      id: id,
      kind: kind,
      title: title,
      periodKind: window.kind,
      periodStart: window.start,
      periodEnd: window.end,
      currency: _currency,
      generatedAt: today,
    );
    _saved.add(made);
    return made;
  }

  @override
  Future<RestatedStatement> restated(String id) async {
    await _wait();

    final kept = _saved.where((one) => one.id == id).toList();
    if (kept.isEmpty) throw const ApiRejected('Not found');

    final one = kept.first;
    final issued = _figures[id] ?? const <String, Map<String, int>>{};

    final current = one.isPosition
        ? {
            _currency: () {
              final statement = _positionAt(one.asOf ?? _today());
              return {
                'total_assets_minor': statement.totalAssets.minorUnits,
                'total_liabilities_minor':
                    statement.totalLiabilities.minorUnits,
                'net_worth_minor': statement.netWorth.minorUnits,
              };
            }(),
          }
        : {
            _currency: () {
              final statement = _incomeFor(
                StatementPeriod(
                  kind: one.periodKind,
                  start: one.periodStart ?? _today(),
                  end: one.periodEnd ?? _today(),
                ),
              );
              return {
                'total_income_minor': statement.totalIncome.minorUnits,
                'total_expenses_minor': statement.totalExpenses.minorUnits,
                'net_minor': statement.net.minorUnits,
              };
            }(),
          };

    return RestatedStatement(
      saved: one,
      // Compared as figures, which is what the server compares: a title
      // changing between builds is not a statement changing.
      differs: _differ(issued, current),
      issued: issued,
      current: current,
    );
  }

  @override
  Future<void> forget(String id) async {
    await Future<void>.delayed(delay);
    _saved.removeWhere((one) => one.id == id);
    _figures.remove(id);
  }

  // --- the arithmetic ----------------------------------------------------

  IncomeStatement _incomeFor(StatementPeriod window) {
    final income = <String, Map<String, _Tally>>{};
    final expenses = <String, Map<String, _Tally>>{};

    for (final posting in _postings) {
      if (!posting.isIncome && !posting.isExpense) continue;
      if (posting.on.isBefore(window.start) || posting.on.isAfter(window.end)) {
        continue;
      }

      final into = posting.isIncome ? income : expenses;
      final lines = into.putIfAbsent(posting.section, () => {});
      final tally = lines.putIfAbsent(
        posting.category,
        () => _Tally(posting.ledgerAccountId),
      );
      tally.add(posting.minor);
    }

    final incomeSections = _sections(income, _incomeGroups);
    final expenseSections = _sections(expenses, _expenseGroups);

    var earned = 0;
    for (final section in incomeSections) {
      earned += section.total.minorUnits;
    }
    var spent = 0;
    for (final section in expenseSections) {
      spent += section.total.minorUnits;
    }

    return IncomeStatement(
      currency: _currency,
      income: incomeSections,
      expenses: expenseSections,
      totalIncome: Money(earned, currency: _tzs),
      totalExpenses: Money(spent, currency: _tzs),
      net: Money(earned - spent, currency: _tzs),
      isSurplus: earned >= spent,
    );
  }

  /// What was held and owed on one date.
  ///
  /// **Every posting on or before it**, which is what makes this
  /// cumulative — §4's own warning. A reading as at an earlier date is
  /// the same sum with one more condition, never a different formula.
  PositionStatement _positionAt(DateTime on) {
    final assets = <String, Map<String, _Tally>>{};
    final debts = <String, Map<String, _Tally>>{};

    for (final posting in _postings) {
      if (!posting.isAsset && !posting.isLiability) continue;
      if (posting.on.isAfter(on)) continue;

      final into = posting.isAsset ? assets : debts;
      final lines = into.putIfAbsent(posting.section, () => {});
      final tally = lines.putIfAbsent(
        posting.category,
        () => _Tally(posting.ledgerAccountId),
      );
      tally.add(posting.minor);
    }

    final assetSections = _sections(assets, _assetSections);
    final debtSections = _sections(debts, _liabilitySections);

    var held = 0;
    for (final section in assetSections) {
      held += section.total.minorUnits;
    }
    var owed = 0;
    for (final section in debtSections) {
      owed += section.total.minorUnits;
    }

    return PositionStatement(
      currency: _currency,
      assets: assetSections,
      liabilities: debtSections,
      totalAssets: Money(held, currency: _tzs),
      totalLiabilities: Money(owed, currency: _tzs),
      netWorth: Money(held - owed, currency: _tzs),
      // True because this mock posts nothing unbalanced. It is read off
      // the sums rather than written as a literal so that a seed which
      // *is* unbalanced shows the warning a reviewer needs to see.
      balances: _balanced(),
    );
  }

  List<StatementSection> _sections(
    Map<String, Map<String, _Tally>> found,
    List<String> order,
  ) {
    final sections = <StatementSection>[];

    for (final key in order) {
      final lines = found[key];
      if (lines == null || lines.isEmpty) continue;

      var total = 0;
      final rows = <StatementLine>[];
      final keys = lines.keys.toList()..sort();
      for (final category in keys) {
        final tally = lines[category]!;
        total += tally.minor;
        rows.add(
          StatementLine(
            key: category,
            amount: Money(tally.minor, currency: _tzs),
            count: tally.count,
            ledgerAccountId: tally.ledgerAccountId,
          ),
        );
      }

      sections.add(
        StatementSection(
          key: key,
          // No words: see this class's docstring.
          label: '',
          total: Money(total, currency: _tzs),
          lines: rows,
        ),
      );
    }

    return sections;
  }

  /// One figure's before and after.
  ///
  /// **The percentage is null when the baseline is zero**, which is the
  /// server's rule and the one a mock is most likely to get wrong: a
  /// first month has no month before it, so this is not an edge case in
  /// a build with no backend, it is the default state.
  StatementChange _change(Money was, Money today) {
    final difference = today.minorUnits - was.minorUnits;

    return StatementChange(
      was: was,
      now: today,
      difference: Money(difference, currency: _tzs),
      percent: was.minorUnits == 0
          ? null
          : (difference / was.minorUnits.abs()) * 100,
    );
  }

  List<StatementChange> _sectionChanges(
    List<StatementSection> was,
    List<StatementSection> today,
  ) {
    final keys = <String>{
      for (final one in was) one.key,
      for (final one in today) one.key,
    }.toList()..sort();

    Money totalOf(List<StatementSection> sections, String key) {
      for (final one in sections) {
        if (one.key == key) return one.total;
      }
      return Money(0, currency: _tzs);
    }

    return [
      for (final key in keys)
        () {
          final change = _change(totalOf(was, key), totalOf(today, key));
          return StatementChange(
            was: change.was,
            now: change.now,
            difference: change.difference,
            percent: change.percent,
            key: key,
            label: '',
          );
        }(),
    ];
  }

  /// §10's notes, as keys with no sentence.
  ///
  /// The counts are real — read off the seeded postings — so the screen
  /// shows a number somebody can check against the ledger rather than a
  /// placeholder.
  List<StatementNote> _notes(DateTime on) {
    final found = <StatementNote>[];

    var unposted = 0;
    for (final posting in _postings) {
      if (posting.isUnposted && !posting.on.isAfter(on)) unposted++;
    }
    if (unposted > 0) {
      found.add(
        StatementNote(kind: StatementNote.unposted, note: '', count: unposted),
      );
    }

    var stale = 0;
    for (final posting in _postings) {
      if (!posting.isAsset || posting.valuedOn == null) continue;
      if (on.difference(posting.valuedOn!).inDays > 548) stale++;
    }
    if (stale > 0) {
      found.add(
        StatementNote(
          kind: StatementNote.staleValuation,
          note: '',
          count: stale,
        ),
      );
    }

    if (!_balanced()) {
      found.add(
        const StatementNote(kind: StatementNote.outOfBalance, note: ''),
      );
    }

    return found;
  }

  /// Whether a statement carrying these notes can be relied on.
  ///
  /// `statements.is_reliable` on the server, and the one line of this
  /// mock that was a **literal `true`** until a test caught it: an
  /// unbalanced seed reported its own out-of-balance note and claimed to
  /// be reliable in the same breath. Three of the four notes mean
  /// *incomplete* and one means *wrong*, and only the last of them makes
  /// the figures themselves unusable.
  static bool _reliable(List<StatementNote> notes) =>
      !notes.any((note) => note.isSerious);

  /// Whether the seeded postings balance.
  ///
  /// `assets = liabilities + equity + income − expense`, with equity
  /// standing in for the opening balances — the same equation
  /// `positions.equation_holds` checks, so a seed that does not balance
  /// is reported here rather than silently reported as fine.
  bool _balanced() {
    var difference = 0;
    for (final posting in _postings) {
      if (posting.isAsset) {
        difference += posting.minor;
      } else if (posting.isLiability || posting.isIncome) {
        difference -= posting.minor;
      } else if (posting.isExpense) {
        difference += posting.minor;
      }
      difference -= posting.equityMinor;
    }
    return difference == 0;
  }

  static bool _differ(
    Map<String, Map<String, int>> issued,
    Map<String, Map<String, int>> current,
  ) {
    if (issued.length != current.length) return true;
    for (final entry in issued.entries) {
      final other = current[entry.key];
      if (other == null) return true;
      for (final figure in entry.value.entries) {
        if (other[figure.key] != figure.value) return true;
      }
    }
    return false;
  }

  // --- windows -----------------------------------------------------------

  /// The dates a request resolves to.
  ///
  /// `periods.resolve`'s six statement shapes, in Dart, **and only here**
  /// — the API repository sends the kind and reads the resolved window
  /// back off the answer, so this is a mock standing in for the server
  /// rather than a second copy of a rule the app relies on.
  static StatementPeriod resolveWindow(
    StatementRequest request,
    DateTime today,
  ) {
    final anchor = _day(request.anchor ?? today);

    switch (request.period) {
      case StatementPeriods.month:
        return StatementPeriod(
          kind: StatementPeriods.month,
          start: DateTime(anchor.year, anchor.month),
          end: _endOf(anchor.year, anchor.month),
        );
      case StatementPeriods.quarter:
        final first = ((anchor.month - 1) ~/ 3) * 3 + 1;
        return StatementPeriod(
          kind: StatementPeriods.quarter,
          start: DateTime(anchor.year, first),
          end: _endOf(anchor.year, first + 2),
        );
      case StatementPeriods.half:
        final first = anchor.month <= 6 ? 1 : 7;
        return StatementPeriod(
          kind: StatementPeriods.half,
          start: DateTime(anchor.year, first),
          end: _endOf(anchor.year, first + 5),
        );
      case StatementPeriods.year:
        return StatementPeriod(
          kind: StatementPeriods.year,
          start: DateTime(anchor.year),
          end: DateTime(anchor.year, 12, 31),
        );
      case StatementPeriods.months:
        final from = _day(request.from ?? today);
        final to = _day(request.to ?? today);
        // Both edges widen to whole months, which is what makes this
        // different from `custom` with tidier dates.
        return StatementPeriod(
          kind: StatementPeriods.months,
          start: DateTime(from.year, from.month),
          end: _endOf(to.year, to.month),
        );
      default:
        return StatementPeriod(
          kind: StatementPeriods.custom,
          start: _day(request.from ?? today),
          end: _day(request.to ?? today),
        );
    }
  }

  /// The same calendar unit one step back, which is what people mean by
  /// *versus last time*.
  static StatementPeriod previousWindow(StatementPeriod window) {
    switch (window.kind) {
      case StatementPeriods.month:
        return resolveWindow(
          StatementRequest(
            period: StatementPeriods.month,
            anchor: DateTime(window.start.year, window.start.month - 1, 1),
          ),
          window.start,
        );
      case StatementPeriods.quarter:
        return resolveWindow(
          StatementRequest(
            period: StatementPeriods.quarter,
            anchor: DateTime(window.start.year, window.start.month - 3, 1),
          ),
          window.start,
        );
      case StatementPeriods.half:
        return resolveWindow(
          StatementRequest(
            period: StatementPeriods.half,
            anchor: DateTime(window.start.year, window.start.month - 6, 1),
          ),
          window.start,
        );
      case StatementPeriods.year:
        return resolveWindow(
          StatementRequest(
            period: StatementPeriods.year,
            anchor: DateTime(window.start.year - 1),
          ),
          window.start,
        );
      default:
        // A span of n days or months compares against the n immediately
        // before it, ending the day before this one starts.
        final length = window.days;
        final end = window.start.subtract(const Duration(days: 1));
        return StatementPeriod(
          kind: window.kind,
          start: end.subtract(Duration(days: length - 1)),
          end: end,
        );
    }
  }

  static DateTime _endOf(int year, int month) {
    final normalYear = year + (month - 1) ~/ 12;
    final normalMonth = (month - 1) % 12 + 1;
    return DateTime(normalYear, normalMonth + 1, 0);
  }

  static DateTime _earlier(DateTime a, DateTime b) => a.isAfter(b) ? b : a;

  static DateTime _day(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  DateTime _today() => _day(now());

  Future<void> _wait() async {
    await Future<void>.delayed(delay);
    if (readsFail()) throw const ApiUnreachable();
  }

  static const Currency _tzs = Currency.tzs;

  static const List<String> _incomeGroups = [
    'earned',
    'assets',
    'support',
    'other',
  ];

  static const List<String> _expenseGroups = [
    'everyday',
    'home',
    'people',
    'obligations',
    'other',
  ];

  static const List<String> _assetSections = [
    'cash',
    'bank',
    'savings',
    'property',
    'vehicles',
    'other_assets',
  ];

  static const List<String> _liabilitySections = [
    'loans',
    'mortgages',
    'cards',
    'other_debts',
  ];

  /// A year of somebody's records, so every screen in this feature has
  /// something true to show.
  ///
  /// Three things are deliberate. The **opening balances** are dated at
  /// the start, so a position read in January and one read in December
  /// differ. The **loan** appears as a liability and as the asset it
  /// bought, and nowhere in the expenses — §3's exclusion, made visible.
  /// And the earliest month has **nothing before it**, so the comparative
  /// screen's missing-baseline state is reachable without contriving
  /// anything.
  static List<MockPosting> _seeded(DateTime today) {
    final start = DateTime(today.year, 1, 1);
    final postings = <MockPosting>[];
    var entry = 1;

    void opening(String section, String category, int minor, int account,
        {bool liability = false}) {
      postings.add(
        MockPosting(
          entryId: 'e${entry++}',
          on: start,
          section: section,
          category: category,
          minor: minor,
          ledgerAccountId: account,
          isAsset: !liability,
          isLiability: liability,
          equityMinor: liability ? -minor : minor,
          source: 'opening',
          memo: 'Opening balance',
        ),
      );
    }

    opening('cash', 'cash', 420000, 101);
    opening('bank', 'bank', 2850000, 102);
    opening('savings', 'savings', 6400000, 103);
    opening('property', 'land', 48000000, 104);
    opening('vehicles', 'vehicle', 9200000, 105);
    opening('loans', 'bank_loan', 7400000, 201, liability: true);
    opening('cards', 'credit_card', 310000, 202, liability: true);

    // An asset nobody has revalued in a long time, which is the note §10
    // asks for. Dated before the opening so the window is unambiguous.
    postings.add(
      MockPosting(
        entryId: 'e${entry++}',
        on: start,
        section: 'other_assets',
        category: 'equipment',
        minor: 1150000,
        ledgerAccountId: 106,
        isAsset: true,
        equityMinor: 1150000,
        source: 'opening',
        memo: 'Workshop tools',
        valuedOn: DateTime(today.year - 2, 3, 14),
      ),
    );

    // Each month's earning and spending. The amounts drift rather than
    // repeat, because a comparison of two identical months shows nothing
    // and a trend line of one value is a flat line.
    for (var month = 1; month <= today.month; month++) {
      final on = DateTime(today.year, month, 5);
      final drift = month * 35000;

      void earn(String section, String category, int minor, int account,
          String memo) {
        postings.add(
          MockPosting(
            entryId: 'e${entry++}',
            on: on,
            section: section,
            category: category,
            minor: minor,
            ledgerAccountId: account,
            isIncome: true,
            source: 'income',
            memo: memo,
            reference: 'transaction:${900 + entry}',
          ),
        );
        postings.add(
          MockPosting(
            entryId: 'e${entry - 1}',
            on: on,
            section: 'bank',
            category: 'bank',
            minor: minor,
            ledgerAccountId: 102,
            isAsset: true,
            source: 'income',
            memo: memo,
          ),
        );
      }

      void spend(String section, String category, int minor, int account,
          String memo) {
        postings.add(
          MockPosting(
            entryId: 'e${entry++}',
            on: on,
            section: section,
            category: category,
            minor: minor,
            ledgerAccountId: account,
            isExpense: true,
            source: 'expense',
            memo: memo,
            reference: 'transaction:${900 + entry}',
          ),
        );
        postings.add(
          MockPosting(
            entryId: 'e${entry - 1}',
            on: on,
            section: 'bank',
            category: 'bank',
            minor: -minor,
            ledgerAccountId: 102,
            isAsset: true,
            source: 'expense',
            memo: memo,
          ),
        );
      }

      earn('earned', 'salary', 1850000 + drift, 301, 'Salary');
      if (month % 3 == 0) {
        earn('assets', 'rent_income', 450000, 302, 'Rent from the shop');
      }
      if (month % 4 == 0) {
        earn('support', 'gift', 120000, 303, 'Family contribution');
      }

      spend('everyday', 'groceries', 380000 + drift ~/ 2, 401, 'Groceries');
      spend('everyday', 'transport', 145000, 402, 'Daladala and fuel');
      spend('home', 'utilities', 96000, 403, 'Electricity');
      spend('home', 'rent', 450000, 404, 'Rent');
      spend('people', 'health', 72000, 405, 'Clinic');
      spend('obligations', 'loan_interest', 61000, 406, 'Loan interest');
    }

    // §3's exclusions, made visible. A transfer between two accounts, a
    // loan drawn down against a vehicle, and a principal repayment — none
    // of which may appear in the income or expense sections above.
    final mid = DateTime(today.year, today.month, 12);
    postings.add(
      MockPosting(
        entryId: 'e${entry++}',
        on: mid,
        section: 'bank',
        category: 'bank',
        minor: -900000,
        ledgerAccountId: 102,
        isAsset: true,
        source: 'transfer',
        memo: 'To savings',
      ),
    );
    postings.add(
      MockPosting(
        entryId: 'e${entry - 1}',
        on: mid,
        section: 'savings',
        category: 'savings',
        minor: 900000,
        ledgerAccountId: 103,
        isAsset: true,
        source: 'transfer',
        memo: 'From the current account',
      ),
    );
    postings.add(
      MockPosting(
        entryId: 'e${entry++}',
        on: mid,
        section: 'bank',
        category: 'bank',
        minor: -250000,
        ledgerAccountId: 102,
        isAsset: true,
        source: 'loan_repayment',
        memo: 'Loan repayment, principal',
      ),
    );
    postings.add(
      MockPosting(
        entryId: 'e${entry - 1}',
        on: mid,
        section: 'loans',
        category: 'bank_loan',
        minor: -250000,
        ledgerAccountId: 201,
        isLiability: true,
        source: 'loan_repayment',
        memo: 'Loan repayment, principal',
      ),
    );

    // Two confirmed transactions naming no account, which is §10's most
    // actionable note: each one is a row somebody can open and finish.
    for (var which = 0; which < 2; which++) {
      postings.add(
        MockPosting(
          entryId: 'u$which',
          on: DateTime(today.year, today.month, 3 + which),
          section: '',
          category: '',
          minor: 0,
          ledgerAccountId: 0,
          isUnposted: true,
          source: 'expense',
          memo: 'Unfiled',
        ),
      );
    }

    return postings;
  }
}

/// One posting in the mock's ledger.
///
/// A flat row rather than an entry with lines, because this mock reads by
/// summing and never by walking an entry: the two halves of a transfer
/// are two rows that happen to share an `entryId`, which is enough for a
/// drill-through to group them and far less to get wrong.
class MockPosting {
  const MockPosting({
    required this.entryId,
    required this.on,
    required this.section,
    required this.category,
    required this.minor,
    required this.ledgerAccountId,
    this.isIncome = false,
    this.isExpense = false,
    this.isAsset = false,
    this.isLiability = false,
    this.isUnposted = false,
    this.equityMinor = 0,
    this.source = '',
    this.memo = '',
    this.reference = '',
    this.valuedOn,
  });

  final String entryId;
  final DateTime on;
  final String section;
  final String category;
  final int minor;
  final int ledgerAccountId;

  final bool isIncome;
  final bool isExpense;
  final bool isAsset;
  final bool isLiability;

  /// A confirmed transaction naming no account — in the ledger's sight
  /// and in no statement's figures, which is exactly what §10's note says.
  final bool isUnposted;

  /// What the opening balance credited to equity, so the equation can be
  /// checked rather than asserted.
  final int equityMinor;

  final String source;
  final String memo;
  final String reference;

  /// When an asset was last valued, for §10's stale-valuation note.
  final DateTime? valuedOn;
}

/// A running subtotal and how many postings made it.
class _Tally {
  _Tally(this.ledgerAccountId);

  final int ledgerAccountId;
  int minor = 0;
  int count = 0;

  void add(int amount) {
    minor += amount;
    count++;
  }
}

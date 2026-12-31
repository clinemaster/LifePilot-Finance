import '../../../core/mock/mock_delay.dart';
import '../../../core/money/money.dart';
import '../../../core/l10n/date_labels.dart';

import '../../../core/api/api_client.dart';
import '../../../core/review/broken_reads.dart';
import '../../position/domain/position_postings.dart';
import '../domain/transaction.dart';
import '../domain/transaction_filter.dart';
import '../domain/transaction_repository.dart';
import '../domain/transaction_view.dart';
import 'transaction_history.dart';
import 'transaction_store.dart';

/// An in-memory stand-in for the transactions API.
///
/// ## This is the one file in the app allowed to add up money
///
/// Architecture Rule 1 says the Flutter app contains no financial engine:
/// Dart may format and lay out amounts, never sum, net or evaluate them.
/// That rule protects against the client and the Python reporting layer
/// drifting apart on the six conventions the server encodes.
///
/// A mock that supports adding, editing and deleting cannot hand back
/// pre-authored totals the way the dashboard's mock does — the totals have
/// to move when the data does. So the arithmetic lives here, in the class
/// that *plays the server*, and nowhere else. Everything above
/// [TransactionRepository] receives figures already computed and does not
/// know how they were reached.
///
/// Phase 13 deletes this file and the sums go with it. If a widget, a
/// provider or a domain model ever starts doing its own arithmetic on
/// amounts, that is the defect this arrangement exists to prevent —
/// `test/transactions/architecture_test.dart` fails the build if it does.
class MockTransactionRepository implements TransactionRepository {
  MockTransactionRepository({
    required this.now,
    List<Transaction>? seed,
    this.store,
    this.delay = MockDelay.read,
    DateLabels? labels,
    this.readsFail = readsWork,
    this.ledger,
  }) : labels = labels ?? DateLabels.fallback,
       _transactions = _initial(now: now, seed: seed, store: store);

  /// Whether a read should fail, asked **at the moment of the read**.
  ///
  /// Review controls' one switch (Stage 23, risk R72), so the error state
  /// every list has is reachable in a build with no backend. A callback
  /// rather than a flag on the instance for the reason `now` is one: the
  /// answer can change without this object being rebuilt, and rebuilding
  /// it would throw away the seeded data somebody is looking at.
  final bool Function() readsFail;

  /// Where a saved transaction posts, in a build with no server.
  ///
  /// Release 2 Phase J, and the only place in this app where one
  /// feature's mock reaches another's. It is here because of what a mock
  /// is for: a screen reviewed against a mock that disagrees with the
  /// server is a screen reviewed against behaviour that does not ship,
  /// and after this phase recording an expense **moves an account
  /// balance**. Two mocks that each told half that story would show
  /// somebody a position that never changed while their spending did.
  ///
  /// Null is allowed and means *this build has no position to post to* --
  /// every test that was written before this phase, which keeps them
  /// meaning what they meant.
  final PositionPostings? ledger;

  /// How dates become words. Optional so a unit test can build the
  /// repository without wiring up localisation; every provider in the
  /// app passes the user's own language.
  final DateLabels labels;

  /// What the repository starts with.
  ///
  /// An explicit seed wins — that is a test saying exactly what it wants.
  /// Otherwise anything previously stored, so a relaunch finds the user's
  /// own records. Only a first launch generates the history, and it is
  /// written straight away so the next launch reads it back rather than
  /// generating something new.
  static List<Transaction> _initial({
    required DateTime Function() now,
    required List<Transaction>? seed,
    required TransactionStore? store,
  }) {
    if (seed != null) return [...seed];
    if (store != null && store.hasStoredData) return store.read();

    final generated = _seedFor(now());
    store?.write(generated);
    return generated;
  }

  /// The clock, injected so the seed's relative dates ("Today",
  /// "Yesterday") and the validator agree, and so tests can pin both.
  final DateTime Function() now;

  /// Where records survive a relaunch. Null means in-memory only, which
  /// is what a test wants unless it is testing persistence.
  final TransactionStore? store;

  /// Long enough that the loading state is real. Tests pass zero.
  final Duration delay;

  final List<Transaction> _transactions;

  /// Grows monotonically so two transactions added in the same millisecond
  /// still get distinct ids.
  int _nextId = 0;

  /// Everything held, newest first. For tests and for the empty check.
  List<Transaction> get all => List.unmodifiable(_transactions);

  /// Everything matching, in one answer.
  ///
  /// [offset] is accepted to satisfy the interface and ignored: there is
  /// no server here and nothing to save by splitting an in-memory list,
  /// so the view reports no next page and the caller stops after one.
  @override
  Future<TransactionListView> list(
    TransactionFilter filter, {
    int offset = 0,
  }) async {
    if (readsFail()) throw const ApiUnreachable();
    await Future<void>.delayed(delay);
    return buildView(filter);
  }

  /// The synchronous core of [list].
  ///
  /// Separated so the providers can rebuild a view after a write without
  /// a second simulated round trip, and so tests can exercise filtering
  /// without awaiting anything.
  TransactionListView buildView(TransactionFilter filter) {
    final matches = _transactions.where((t) => _matches(t, filter)).toList()
      ..sort(_newestFirst);

    return TransactionListView(
      groups: _group(matches),
      totals: _totals(matches),
      matchCount: matches.length,
      totalCount: _transactions.length,
    );
  }

  /// Everything matching, as a flat list.
  ///
  /// Distinct from [all], which is the unfiltered contents and exists for
  /// tests. This one is the interface method the reporting repositories
  /// call when they need a whole period rather than a screenful.
  @override
  Future<List<Transaction>> allMatching(TransactionFilter filter) async {
    if (readsFail()) throw const ApiUnreachable();
    await Future<void>.delayed(delay);
    return [
      for (final group in buildView(filter).groups) ...group.transactions,
    ];
  }

  @override
  Future<Transaction?> byId(String id) async {
    if (readsFail()) throw const ApiUnreachable();
    for (final transaction in _transactions) {
      if (transaction.id == id) return transaction;
    }
    return null;
  }

  @override
  Future<Transaction> add(Transaction transaction) async {
    await Future<void>.delayed(delay);
    _transactions.add(transaction);
    await store?.write(_transactions);
    // Release 2 Phase J. Into the books too, so a balance on the position
    // screen moves when somebody records a transaction -- which is what
    // the server does, and a mock that did half of it would let the
    // position screens be reviewed against a ledger that never changes.
    ledger?.post(transaction);
    return transaction;
  }

  @override
  Future<Transaction> update(Transaction transaction) async {
    await Future<void>.delayed(delay);

    final index = _transactions.indexWhere((t) => t.id == transaction.id);
    if (index == -1) {
      throw StateError('No transaction with id ${transaction.id}');
    }
    _transactions[index] = transaction;
    await store?.write(_transactions);
    // Reverse what stood and post what the record now says, which is
    // `services.repost_transaction` on this side of the wire.
    ledger?.repost(transaction);
    return transaction;
  }

  @override
  Future<Transaction> confirm(String id, {bool confirmed = true}) async {
    await Future<void>.delayed(delay);

    final index = _transactions.indexWhere((t) => t.id == id);
    if (index == -1) {
      throw StateError('No transaction with id $id');
    }

    // Through the constructor rather than `copyWith`, which deliberately
    // cannot touch this column — see `Transaction.copyWith`. The mock
    // plays the server, and the server changes a status through its own
    // statement for the same reason.
    final held = _transactions[index];
    final changed = Transaction(
      id: held.id,
      type: held.type,
      amount: held.amount,
      categoryId: held.categoryId,
      categoryLabel: held.categoryLabel,
      date: held.date,
      createdAt: held.createdAt,
      description: held.description,
      status: confirmed
          ? TransactionStatus.confirmed
          : TransactionStatus.scheduled,
      scheduleId: held.scheduleId,
      // Carried, like every other field here. Building the record through
      // the constructor is what keeps the status honest and is also how a
      // field added later gets silently dropped -- confirming a scheduled
      // transaction would have taken its merchant off it.
      notes: held.notes,
      merchant: held.merchant,
      paymentMethodId: held.paymentMethodId,
      paymentMethodLabel: held.paymentMethodLabel,
      // Phase J's four, carried for the reason the comment above gives,
      // with more at stake: confirming a scheduled transaction is what
      // posts it, and a record rebuilt without its account would have
      // nothing to post.
      financialAccountId: held.financialAccountId,
      counterpartKind: held.counterpartKind,
      counterpartId: held.counterpartId,
      interestMinorUnits: held.interestMinorUnits,
    );
    _transactions[index] = changed;
    await store?.write(_transactions);
    // Confirming is what posts; putting it back is what unposts. One
    // rule, as the server has it: the books hold money that moved.
    if (confirmed) {
      ledger?.post(changed);
    } else {
      ledger?.unpost(changed.id);
    }
    return changed;
  }

  @override
  Future<void> delete(String id) async {
    await Future<void>.delayed(delay);
    _transactions.removeWhere((t) => t.id == id);
    await store?.write(_transactions);
    // Reversed rather than forgotten, as the server does it: a deleted
    // transaction did happen, and the books say so.
    ledger?.unpost(id);
  }

  /// An id for a newly created transaction.
  String newId() {
    _nextId++;
    return 'txn-${now().microsecondsSinceEpoch}-$_nextId';
  }

  // ------------------------------------------------------------ filtering

  bool _matches(Transaction transaction, TransactionFilter filter) {
    if (filter.type != null && transaction.type != filter.type) return false;

    if (filter.categoryIds.isNotEmpty &&
        !filter.categoryIds.contains(transaction.categoryId)) {
      return false;
    }

    final day = DateLabels.dayOf(transaction.date);
    final from = filter.from;
    final to = filter.to;
    // Both bounds are inclusive, compared at day precision so a
    // transaction recorded at 18:00 is not excluded from a range that
    // ends on its own date.
    if (from != null && day.isBefore(DateLabels.dayOf(from))) return false;
    if (to != null && day.isAfter(DateLabels.dayOf(to))) return false;

    final query = filter.query.trim().toLowerCase();
    if (query.isEmpty) return true;

    // Every word has to appear somewhere, so "food lunch" narrows rather
    // than widening the way an any-word match would.
    return query
        .split(RegExp(r'\s+'))
        .every(
          (word) => transaction.searchHaystack(labels.strings).contains(word),
        );
  }

  /// Newest first, with creation order breaking same-day ties so the list
  /// does not reshuffle between builds.
  static int _newestFirst(Transaction a, Transaction b) {
    final byDate = b.date.compareTo(a.date);
    if (byDate != 0) return byDate;
    return b.createdAt.compareTo(a.createdAt);
  }

  List<TransactionGroup> _group(List<Transaction> sorted) {
    final today = now();
    final groups = <DateTime, List<Transaction>>{};

    for (final transaction in sorted) {
      groups.putIfAbsent(DateLabels.dayOf(transaction.date), () => []).add(
        transaction,
      );
    }

    final days = groups.keys.toList()..sort((a, b) => b.compareTo(a));

    return [
      for (final day in days)
        TransactionGroup(
          date: day,
          label: labels.groupLabel(day, today),
          transactions: groups[day]!,
        ),
    ];
  }

  // ---------------------------------------------------- the arithmetic

  /// The sums. Confined to this method, in this file, on purpose.
  TransactionTotals _totals(List<Transaction> matches) {
    var income = 0;
    var expenses = 0;

    for (final transaction in matches) {
      final minorUnits = transaction.amount.minorUnits;
      if (minorUnits >= 0) {
        income += minorUnits;
      } else {
        // Expenses are reported as a positive magnitude, matching the
        // reporting contract where `expense_cents` is positive while the
        // stored amount is negative.
        expenses += -minorUnits;
      }
    }

    return TransactionTotals(
      income: Money(income),
      expenses: Money(expenses),
      net: Money(income - expenses),
      count: matches.length,
    );
  }

  // ----------------------------------------------------------- seed data

  /// Three years of deterministic history.
  ///
  /// Lives in [TransactionHistory] rather than here because reports need
  /// years of it, and three hundred rows inline would bury the repository
  /// they belong to.
  static List<Transaction> _seedFor(DateTime now) =>
      TransactionHistory.generate(now: now);
}

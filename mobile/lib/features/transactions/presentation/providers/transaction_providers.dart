import '../../../../core/providers/revision.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/api/api_client.dart';
import '../../../../core/api/failure_message.dart';
import '../../../../core/storage/key_value_store.dart';
import '../../../../core/time/clock.dart';
import '../../data/api_transaction_repository.dart';
import '../../../position/domain/position_postings.dart';
import '../../../position/presentation/providers/position_providers.dart';
import '../../data/mock_transaction_repository.dart';
import '../../data/transaction_store.dart';
import '../../domain/transaction.dart';
import '../../domain/transaction_filter.dart';
import '../../domain/transaction_repository.dart';
import '../../domain/transaction_view.dart';
import '../../../../core/review/broken_reads.dart';

/// Where transactions live.
///
/// ## The one place that chooses
///
/// A build with `API_BASE_URL` compiled in talks to the Django service and
/// the records are real. A build without one — every fresh clone, and
/// anyone reviewing the screens without standing up a server — gets the
/// in-memory mock it had in Phase 05, and the app says so rather than
/// letting invented figures pass for someone's money.
///
/// Everything above this line sees [TransactionRepository] either way.
final transactionRepositoryProvider = Provider<TransactionRepository>((ref) {
  final client = ref.watch(apiClientProvider);

  if (client != null) {
    return ApiTransactionRepository(
      client: client,
      now: ref.watch(clockProvider),
      labels: ref.watch(dateLabelsProvider),
    );
  }

  return MockTransactionRepository(
    now: ref.watch(clockProvider),
    store: TransactionStore(ref.watch(keyValueStoreProvider)),
    labels: ref.watch(dateLabelsProvider),
    // Review controls' one switch (Stage 23, risk R72). `read` in a
    // closure rather than `watch`: the answer is wanted when a read
    // happens, and watching it here would rebuild the repository and
    // lose the seeded data somebody is looking at.
    readsFail: () => ref.read(brokenReadsProvider),
    // Release 2 Phase J. Where a saved transaction posts in a build with
    // no server, so an account balance on the position screen moves when
    // somebody records an expense -- which is what the server does.
    //
    // `read`, not `watch`: the position repository is the same instance
    // for the life of the app, and watching it here would rebuild this
    // one and lose the transactions somebody is looking at. A cast
    // because only the mock implements `PositionPostings` -- an API
    // build has a server doing this and needs no local ledger.
    ledger: ref.read(positionRepositoryProvider) is PositionPostings
        ? ref.read(positionRepositoryProvider) as PositionPostings
        : null,
  );
});

/// Whether this build is reading real records.
///
/// Used for the one line of copy that would otherwise be a lie: a demo
/// build showing three years of invented history should say so on the
/// screen that shows it, not only in the README.
final usingLiveTransactionsProvider = Provider<bool>(
  (ref) => ref.watch(apiClientProvider) != null,
);

/// What the user has narrowed the list to.
class TransactionFilterController extends Notifier<TransactionFilter> {
  @override
  TransactionFilter build() => TransactionFilter.none;

  void setQuery(String query) => state = state.copyWith(query: query);

  void clearQuery() => state = state.copyWith(query: '');

  /// Tapping the active type chip again turns it off, which is what people
  /// expect from a toggle and saves a trip to the filter sheet to undo.
  void toggleType(TransactionType type) => state = state.type == type
      ? state.copyWith(clearType: true)
      : state.copyWith(type: type);

  void setType(TransactionType? type) => state = type == null
      ? state.copyWith(clearType: true)
      : state.copyWith(type: type);

  void toggleCategory(String categoryId) {
    final next = {...state.categoryIds};
    if (!next.remove(categoryId)) next.add(categoryId);
    state = state.copyWith(categoryIds: next);
  }

  void setCategories(Set<String> categoryIds) =>
      state = state.copyWith(categoryIds: categoryIds);

  void setDateRange({DateTime? from, DateTime? to}) => from == null && to == null
      ? state = state.copyWith(clearDates: true)
      : state = state.copyWith(from: from, to: to);

  void clearDateRange() => state = state.copyWith(clearDates: true);

  /// Drops the facets but keeps what the user typed — clearing filters and
  /// clearing a search are two different intentions.
  void clearFilters() => state = state.cleared();

  void reset() => state = TransactionFilter.none;
}

final transactionFilterProvider =
    NotifierProvider<TransactionFilterController, TransactionFilter>(
      TransactionFilterController.new,
    );

/// Whether another page is on its way, and what happened if it failed.
///
/// Separate from the list itself because it describes the *fetch*, not the
/// data: the rows already on screen stay exactly as they are while the
/// next page loads, and stay there if it fails. A failed "load more" must
/// never blank a list the user is reading.
class LoadMoreState {
  const LoadMoreState({this.isLoading = false, this.error});

  static const LoadMoreState idle = LoadMoreState();

  final bool isLoading;

  /// User-facing, or null when nothing has gone wrong.
  final String? error;
}

class LoadMoreController extends Notifier<LoadMoreState> {
  @override
  LoadMoreState build() => LoadMoreState.idle;

  void started() => state = const LoadMoreState(isLoading: true);

  void finished() => state = LoadMoreState.idle;

  void failed(String message) => state = LoadMoreState(error: message);
}

final transactionLoadMoreProvider =
    NotifierProvider<LoadMoreController, LoadMoreState>(
      LoadMoreController.new,
    );

/// The list, filtered, grouped and totalled by the repository.
///
/// One provider for the whole screen: the groups, the summary and the
/// result counts all come from the same snapshot, so they cannot disagree
/// about what is currently shown.
///
/// It holds the pages seen so far rather than only the last one. A list
/// the user has scrolled halfway through must not jump back to the top
/// because a second page arrived.
class TransactionListController extends AsyncNotifier<TransactionListView> {
  @override
  Future<TransactionListView> build() {
    // Watched, not read: changing the filter starts a new list from the
    // first page, which is what narrowing a search means.
    final filter = ref.watch(transactionFilterProvider);
    return ref.read(transactionRepositoryProvider).list(filter);
  }

  /// Appends the next page, if there is one and none is already loading.
  Future<void> loadMore() async {
    final current = state.value;
    final loadMore = ref.read(transactionLoadMoreProvider.notifier);

    if (current == null || !current.hasMore) return;
    if (ref.read(transactionLoadMoreProvider).isLoading) return;

    loadMore.started();

    try {
      final next = await ref
          .read(transactionRepositoryProvider)
          .list(ref.read(transactionFilterProvider), offset: current.nextOffset!);

      // Re-read rather than reusing `current`: a write may have landed and
      // invalidated the list while this page was in flight, and appending
      // to a view that has been replaced would resurrect deleted rows.
      final latest = state.value;
      if (latest == null) return;

      state = AsyncData(latest.followedBy(next));
      loadMore.finished();
    } on Object catch (error) {
      loadMore.failed(apiMessage(ref.read(appStringsProvider), error));
    }
  }
}

final transactionListProvider =
    AsyncNotifierProvider<TransactionListController, TransactionListView>(
      TransactionListController.new,
    );

/// One transaction, for the detail sheet and the edit form.
final transactionByIdProvider = FutureProvider.family<Transaction?, String>((
  ref,
  id,
) async {
  // Depends on the revision so a write refreshes an open detail view
  // rather than leaving it showing the previous values. It watched the
  // list, which kept that promise and also re-ran whenever the list
  // merely reloaded or the user changed a *filter* — neither of which
  // changes one transaction. See `core/providers/revision.dart`.
  ref.watch(ledgerRevisionProvider);
  return ref.read(transactionRepositoryProvider).byId(id);
});

/// Writes, plus the one thing every write has in common: the list has to
/// be rebuilt afterwards.
///
/// A plain object rather than a Notifier because there is no state to
/// hold — the form screens own their own saving flag, since that is a
/// property of the screen rather than of the data.
class TransactionActions {
  const TransactionActions(this._ref);

  final Ref _ref;

  TransactionRepository get _repository =>
      _ref.read(transactionRepositoryProvider);

  /// An id for a new transaction. Only the mock mints ids; a real backend
  /// assigns them, which is why this is not part of the interface.
  String newId() {
    final repository = _repository;
    return repository is MockTransactionRepository
        ? repository.newId()
        : DateTime.now().microsecondsSinceEpoch.toString();
  }

  Future<Transaction> add(Transaction transaction) async {
    final saved = await _repository.add(transaction);
    _invalidate();
    return saved;
  }

  Future<Transaction> update(Transaction transaction) async {
    final saved = await _repository.update(transaction);
    _invalidate();
    return saved;
  }

  /// Say whether a transaction records money that actually moved.
  ///
  /// Release 2. Its own verb rather than a field on [update], because the
  /// two are different acts: an edit corrects what a record *says*, and
  /// confirming asserts that it *happened*. The server keeps them apart
  /// for the same reason, and `Transaction.copyWith` cannot touch this
  /// column at all.
  Future<Transaction> confirm(String id, {bool confirmed = true}) async {
    final changed = await _repository.confirm(id, confirmed: confirmed);
    _invalidate();
    return changed;
  }

  Future<void> delete(String id) async {
    await _repository.delete(id);
    _invalidate();
  }

  void _invalidate() {
    // The paging note goes with it: a stale "could not load more" under a
    // list that has just been rebuilt is a message about a request nobody
    // made any more.
    _ref.read(transactionLoadMoreProvider.notifier).finished();
    _ref.invalidate(transactionListProvider);
    // A transaction moves budgets, the dashboard's figures and the
    // reports. They used to learn that by watching this list and re-running
    // on its every transition; they now learn it here, on the write itself.
    _ref.read(ledgerRevisionProvider.notifier).bump();
  }
}

final transactionActionsProvider = Provider<TransactionActions>(
  TransactionActions.new,
);

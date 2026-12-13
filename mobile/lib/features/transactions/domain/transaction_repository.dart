import 'transaction.dart';
import 'transaction_filter.dart';
import 'transaction_view.dart';

/// Where transactions live.
///
/// The screen asks for a [TransactionListView] — already filtered, already
/// grouped, already totalled — rather than a raw list it would have to
/// process itself. That keeps the grouping rules and the arithmetic on the
/// far side of this boundary, which is where they belong and where Phase 13
/// will put them on a server.
abstract interface class TransactionRepository {
  /// The list, narrowed by [filter], starting at [offset].
  ///
  /// Paging is the repository's business, not the screen's: how many rows
  /// come back in one answer depends on where they come from, and the
  /// in-memory mock has no reason to split anything. A repository that
  /// does page says where the next one starts through
  /// `TransactionListView.nextOffset`; one that does not leaves it null
  /// and the caller asks for nothing more.
  Future<TransactionListView> list(TransactionFilter filter, {int offset = 0});

  /// Every matching transaction, however many pages that takes.
  ///
  /// For the callers that need the whole set rather than a screenful —
  /// the reporting repositories, which total a month and cannot total
  /// the first fifty rows of one. Separate from [list] because the two
  /// want opposite things: a screen wants the first page quickly, and a
  /// report wants all of them or none.
  Future<List<Transaction>> allMatching(TransactionFilter filter);

  /// One transaction, or null if it is gone.
  Future<Transaction?> byId(String id);

  /// Stores a new transaction and returns it as stored.
  Future<Transaction> add(Transaction transaction);

  /// Replaces an existing transaction, matched on id.
  Future<Transaction> update(Transaction transaction);

  Future<void> delete(String id);

  /// Say whether a transaction records money that actually moved.
  ///
  /// Release 2. Its own verb rather than a field on [update] for the
  /// reason the server keeps them apart: an edit is somebody correcting
  /// what a record *says*, and confirming is somebody asserting that it
  /// *happened*. Two different acts, two different audit events, and only
  /// one of them may reach that column.
  ///
  /// `confirmed: false` puts a row back, because a confirmation made by
  /// mistake has to be undoable.
  Future<Transaction> confirm(String id, {bool confirmed = true});
}

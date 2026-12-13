import 'custom_category.dart';
import 'transaction.dart';

/// The categories this account invented, and what may be done to them.
///
/// Release 2 Phase E2. Deliberately **only** the account's own: the
/// shipped list is compiled in, which is what lets a picker draw itself
/// with no backend at all, and a repository that returned both would make
/// the whole catalogue depend on a request.
///
/// So a failed read costs the account's own categories and nothing else.
/// A form still offers every shipped category, which is a complete and
/// usable state rather than an error one — the only screen with a real
/// error state here is the one that manages them.
abstract interface class CategoryRepository {
  /// This account's own, in the order they were made.
  Future<List<CustomCategory>> mine();

  /// Invent one. Refused for a name that is blank, unusable, too long,
  /// already taken on that side of the ledger, or past the ceiling.
  Future<CustomCategory> add({
    required TransactionType type,
    required String label,
  });

  /// Remove one.
  ///
  /// **Two requests when records point at it.** Called without
  /// [refileTo] it throws [CategoryInUse], whose sentence the server
  /// wrote and which already carries the count. Called with one, it moves
  /// every row first and reports what moved.
  ///
  /// That shape is the product decision, not a protocol quirk: refusing
  /// for ever would leave somebody stuck with a category they no longer
  /// want, and moving their records to `Other` on their behalf would be
  /// the app editing a ledger nobody asked it to edit.
  Future<CategoryRemoval> remove(int rowId, {String? refileTo});
}

import 'transaction.dart';
import 'transaction_category.dart';

/// One category this account invented, with the row id that addresses it.
///
/// Release 2 Phase E2. **Two ids**, and the reason is worth knowing before
/// touching either: [rowId] is what the delete endpoint addresses, and
/// `category.id` (`custom:shule`) is what every other endpoint in the
/// product speaks — it is the string stored on a transaction, a budget, a
/// schedule and a keyword rule. Collapsing them would mean either a DELETE
/// path carrying a colon or a transaction payload carrying a number that
/// means nothing anywhere else.
class CustomCategory {
  const CustomCategory({required this.rowId, required this.category});

  /// The row, for addressing it. Never stored on a record.
  final int rowId;

  /// The category itself, indistinguishable from a shipped one everywhere
  /// a category is used — which is the whole point.
  final TransactionCategory category;

  String get id => category.id;
  TransactionType get type => category.type;

  /// The word the user typed. Not translated, and deliberately: their own
  /// word has no translation, and inventing one would be fiction.
  String get label => category.ownLabel ?? category.id;

  @override
  bool operator ==(Object other) =>
      other is CustomCategory && other.rowId == rowId;

  @override
  int get hashCode => rowId.hashCode;

  @override
  String toString() => 'CustomCategory($rowId, ${category.id})';
}

/// What deleting one did, so a screen can say what it cost.
///
/// `moved` is per table, as the server sends it — `{"transactions": 3}` —
/// because *"3 transactions moved to Education"* is a better sentence than
/// *"done"*, and because the four tables are not equally alarming: a
/// schedule being re-pointed is worth telling somebody about.
class CategoryRemoval {
  const CategoryRemoval({
    required this.deleted,
    required this.label,
    required this.moved,
  });

  final String deleted;
  final String label;
  final Map<String, int> moved;

  int get movedTotal => moved.values.fold(0, (sum, count) => sum + count);
}

/// The first of the two requests a delete takes: records point at it.
///
/// **The count is not parsed out of anything.** A field-keyed refusal
/// sends the sentence and not the code, and reading a number back out of
/// a sentence would be the second copy of the catalogue that
/// `MeetingCode`'s docstring exists to prevent — in two languages, which
/// is how the meetings module got it wrong first.
///
/// It does not need to be. A bare delete has exactly **one** refusal: the
/// endpoint takes no body, no serializer sees it, and
/// `services.delete_custom_category` raises on nothing else. So the
/// meaning comes from *which request was refused*, and the sentence —
/// which already carries the count, written by the server in the reader's
/// language — is shown as it arrived.
class CategoryInUse implements Exception {
  const CategoryInUse(this.message);

  /// The server's sentence, with the count already in it.
  final String message;

  @override
  String toString() => message;
}

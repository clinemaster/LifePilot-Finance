import '../../../core/api/api_client.dart';
import '../domain/category_repository.dart';
import '../domain/custom_category.dart';
import '../domain/transaction.dart';
import '../domain/transaction_category.dart';

/// The categories this account invented, from the server.
///
/// Translation only, like every other API repository here.
///
/// ## The label arrives and is kept
///
/// This is the one repository in the product that does **not** prefer the
/// app's own wording. Everywhere else the app's catalogue wins, so a build
/// whose words have moved on does not show two vocabularies at once —
/// but a custom label is not vocabulary, it is the word somebody typed,
/// and there is nothing in the app that could know it.
///
/// ## The destination goes in the query string
///
/// `ApiClient.deleteJson` sends no body, and a DELETE with one is awkward
/// anyway. The server reads `refile_to` from the body *or* the query
/// string for exactly this reason — and it goes through the client's
/// `query` parameter, not glued to the path, because `_url` encodes the
/// path and would turn the `?` into `%3F`.
class ApiCategoryRepository implements CategoryRepository {
  ApiCategoryRepository({required this.client});

  final ApiClient client;

  static const String _path = '/categories/custom/';

  @override
  Future<List<CustomCategory>> mine() async {
    final body = await client.get(_path);

    return [
      for (final row in (body['results'] as List<Object?>? ?? const []))
        if (row is Map<String, dynamic>) _one(row),
    ];
  }

  @override
  Future<CustomCategory> add({
    required TransactionType type,
    required String label,
  }) async {
    final body = await client.post(_path, {
      'type': type.isIncome ? 'income' : 'expense',
      'label': label,
    });

    return _one(body);
  }

  @override
  Future<CategoryRemoval> remove(int rowId, {String? refileTo}) async {
    try {
      // Through `query` rather than appended to the path: `_url` builds
      // the URI, so a `?` inside the path argument is percent-encoded
      // into the path and the server sees no parameter at all. Measured
      // -- the first version produced `/categories/custom/4/%3Frefile_to=…`.
      final body = await client.deleteJson(
        '$_path$rowId/',
        query: {'refile_to': ?refileTo},
      );

      return CategoryRemoval(
        deleted: '${body['deleted'] ?? ''}',
        label: '${body['label'] ?? ''}',
        moved: {
          for (final entry
              in (body['moved'] as Map<String, dynamic>? ?? const {}).entries)
            entry.key: _int(entry.value),
        },
      );
    } on ApiRejected catch (refusal) {
      // A bare delete has exactly one refusal — records point at it — so
      // the meaning comes from which request was refused rather than from
      // reading the sentence. The sentence is the server's, already in
      // the reader's language and already carrying the count, and it is
      // passed through untouched.
      //
      // A delete that *did* carry a destination and was still refused is
      // a different thing (an unknown destination), so it is left as the
      // failure it is.
      if (refileTo == null) {
        throw CategoryInUse(
          refusal.forField('category') ?? refusal.message,
        );
      }
      rethrow;
    }
  }

  CustomCategory _one(Map<String, dynamic> row) {
    final id = '${row['category'] ?? ''}';
    final label = '${row['label'] ?? ''}';

    return CustomCategory(
      rowId: _int(row['id']),
      category: TransactionCategory(
        id: id,
        type: '${row['type']}' == 'income'
            ? TransactionType.income
            : TransactionType.expense,
        group: customGroup,
        ownLabel: label.isEmpty ? null : label,
      ),
    );
  }

  int _int(Object? value) => switch (value) {
    final int number => number,
    final String text => int.tryParse(text) ?? 0,
    _ => 0,
  };
}

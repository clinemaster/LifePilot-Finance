import '../../../core/review/broken_reads.dart';
import '../domain/category_repository.dart';
import '../domain/custom_category.dart';
import '../domain/transaction.dart';
import '../domain/transaction_category.dart';

/// Which unusual state the mock is in.
///
/// Per-module, for states only this module has — the switch under Review
/// controls covers "every read fails" for all of them at once.
enum CategoryScenario {
  /// **No categories of the account's own.** The default, deliberately.
  ///
  /// Every other mock in this product seeds something, because a screen
  /// with nothing on it is not reviewable. This one is the exception: the
  /// shipped list is compiled in, so every picker is already full, and
  /// seeding a *Shule* would mean the default build showed a category
  /// nobody asked for in the one place a user chooses how to file their
  /// money.
  none,

  /// Two of them, one on each side of the ledger.
  seeded,

  /// Two, and one of them has records filed under it — so deleting it
  /// takes the two-step path. Unreachable from an empty mock, which is
  /// exactly why it needs a scenario.
  inUse,

  /// Creating or deleting fails. Separate from the read switch because
  /// the screen is different: a sheet somebody is holding, not a list.
  savingFails,
}

/// The categories an account invented, played locally.
///
/// ## What it plays, and what it refuses to
///
/// It reproduces the server's **refusals**, because those are what the
/// screens exist to show: a duplicate, a name with nothing in it, a name
/// too long, the ceiling, and records pointing at a category somebody is
/// deleting. The sentences are English-only here, which is the one way it
/// cannot play the server — `tests/test_api_categories.py` holds the
/// *rules* equal across the two sides, and the real wording comes from
/// `refusals.py` in the reader's language. A mock that invented Kiswahili
/// refusals would be inventing a translation.
///
/// ## The count it reports is a fiction, and says so
///
/// With no backend there is no ledger to count, so [CategoryScenario.inUse]
/// names a number. The real sentence is the server's, written with the
/// real count; this one exists so the two-step delete is reviewable at
/// all.
class MockCategoryRepository implements CategoryRepository {
  MockCategoryRepository({
    this.scenario = CategoryScenario.none,
    this.readsFail = readsWork,
  }) {
    if (scenario == CategoryScenario.seeded ||
        scenario == CategoryScenario.inUse) {
      _add(TransactionType.expense, 'Shule');
      _add(TransactionType.income, 'Mradi');
    }
  }

  final CategoryScenario scenario;
  final bool Function() readsFail;

  final List<CustomCategory> _stored = [];
  int _nextRow = 1;

  /// How many records the `inUse` scenario pretends are filed under the
  /// first category. A fiction — see the class docstring.
  static const int pretendInUse = 3;

  @override
  Future<List<CustomCategory>> mine() async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (readsFail()) throw Exception('your categories could not be read');

    return List.unmodifiable(_stored);
  }

  @override
  Future<CustomCategory> add({
    required TransactionType type,
    required String label,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 160));

    if (scenario == CategoryScenario.savingFails) {
      throw Exception('that category could not be saved');
    }

    final trimmed = label.trim();
    final slug = _slug(trimmed);

    // The server's refusals, in the server's order.
    if (slug.isEmpty) {
      throw const CategoryRefused(
        'Give the category a name with letters or numbers in it.',
      );
    }
    if (trimmed.length > maxCustomLabel) {
      throw const CategoryRefused(
        'A category name can be up to $maxCustomLabel characters.',
      );
    }
    for (final shipped in TransactionCategories.forType(type)) {
      if (slug == shipped.id || slug == _slug(shipped.id)) {
        throw CategoryRefused('You already have a category called $slug.');
      }
    }
    for (final existing in _stored) {
      if (existing.type == type && existing.id == '$customPrefix$slug') {
        throw CategoryRefused(
          'You already have a category called ${existing.label}.',
        );
      }
    }
    if (_stored.where((one) => one.type == type).length >= maxCustomPerSide) {
      throw const CategoryRefused(
        'You can have up to $maxCustomPerSide categories of your own on '
        'each side.',
      );
    }

    return _add(type, trimmed);
  }

  @override
  Future<CategoryRemoval> remove(int rowId, {String? refileTo}) async {
    await Future<void>.delayed(const Duration(milliseconds: 160));

    if (scenario == CategoryScenario.savingFails) {
      throw Exception('that category could not be removed');
    }

    final index = _stored.indexWhere((one) => one.rowId == rowId);
    if (index < 0) throw const CategoryRefused('That category is not there.');

    final going = _stored[index];
    final held = scenario == CategoryScenario.inUse && index == 0
        ? pretendInUse
        : 0;

    if (held > 0 && refileTo == null) {
      throw CategoryInUse(
        '$held of your records are filed under ${going.label}. Choose '
        'where to move them, then delete it.',
      );
    }

    _stored.removeAt(index);

    return CategoryRemoval(
      deleted: going.id,
      label: going.label,
      moved: held > 0 ? {'transactions': held} : const {},
    );
  }

  CustomCategory _add(TransactionType type, String label) {
    final made = CustomCategory(
      rowId: _nextRow++,
      category: TransactionCategory(
        id: '$customPrefix${_slug(label)}',
        type: type,
        group: customGroup,
        ownLabel: label,
      ),
    );
    _stored.add(made);
    return made;
  }

  /// `categories.slug_for`, played locally.
  ///
  /// The one piece of the server's logic this file reproduces, and it has
  /// to: the id a category gets decides whether the next one is a
  /// duplicate, so a mock that slugged differently would accept names the
  /// server refuses. `tests/test_api_categories.py` holds the two equal.
  static String _slug(String label) => label
      .trim()
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
}

/// The longest name a custom category may carry. `categories.MAX_LABEL`.
const int maxCustomLabel = 24;

/// How many of its own categories an account may have, per side.
/// `categories.MAX_CUSTOM`.
const int maxCustomPerSide = 30;

/// A refusal the server would have worded.
///
/// Carries a sentence and nothing else, like `ApiRejected` does for the
/// real thing, so a screen shows one of these the same way either way.
class CategoryRefused implements Exception {
  const CategoryRefused(this.message);

  final String message;

  @override
  String toString() => message;
}

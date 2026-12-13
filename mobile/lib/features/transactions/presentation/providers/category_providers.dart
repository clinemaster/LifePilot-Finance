import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/review/broken_reads.dart';
import '../../data/api_category_repository.dart';
import '../../data/mock_category_repository.dart';
import '../../domain/category_repository.dart';
import '../../domain/custom_category.dart';
import '../../domain/transaction.dart';
import '../../domain/transaction_category.dart';

/// The repository, api or mock, chosen the way every other one is.
final categoryRepositoryProvider = Provider<CategoryRepository>((ref) {
  final client = ref.watch(apiClientProvider);

  if (client != null) return ApiCategoryRepository(client: client);

  return MockCategoryRepository(
    scenario: ref.watch(categoryScenarioProvider),
    // `read` in a closure, not `watch`: the answer is wanted when a read
    // happens, and watching here would rebuild the repository and lose
    // what somebody is looking at.
    readsFail: () => ref.read(brokenReadsProvider),
  );
});

/// Which unusual state the mock is in, for Review controls.
final categoryScenarioProvider = NotifierProvider<
  CategoryScenarioController,
  CategoryScenario
>(CategoryScenarioController.new);

class CategoryScenarioController extends Notifier<CategoryScenario> {
  @override
  CategoryScenario build() => CategoryScenario.none;

  void select(CategoryScenario scenario) => state = scenario;
}

/// This account's own categories.
///
/// ## It answers an empty list when it cannot load
///
/// Deliberate, and the one provider in this feature that swallows a
/// failure. Every picker in the product watches this, and the shipped
/// list is compiled in — so a failed read costs the account's own
/// categories and leaves a form that still offers thirty-five, which is a
/// complete and usable state rather than a broken one. A form that
/// refused to draw because a *supplementary* list was unavailable would
/// be worse for the person holding the phone.
///
/// The screen that **manages** them does not use this: it watches the
/// future directly, so a failure there is a failure somebody can see and
/// retry. That is where an error state belongs — on the screen the read
/// is for.
final accountCategoriesProvider = FutureProvider<List<CustomCategory>>((
  ref,
) async {
  try {
    return await ref.watch(categoryRepositoryProvider).mine();
  } on Object {
    return const [];
  }
});

/// The account's own categories as the catalogue wants them, or none yet.
///
/// Synchronous on purpose. A picker is drawn inside a form's `build` and
/// cannot await anything, so this hands over what has arrived — which is
/// nothing on the first frame and the account's own on the next.
final customCategoriesProvider = Provider<List<TransactionCategory>>((ref) {
  return ref
      .watch(accountCategoriesProvider)
      .maybeWhen(
        data: (rows) => [for (final row in rows) row.category],
        orElse: () => const <TransactionCategory>[],
      );
});

/// What one side of the ledger offers, shipped plus the account's own.
final offeredCategoriesProvider =
    Provider.family<List<TransactionCategory>, TransactionType>((ref, type) {
      return TransactionCategories.offeredFor(
        type,
        custom: ref.watch(customCategoriesProvider),
      );
    });

/// Managing them: add, remove, and the two-step delete.
final categoryAdminProvider =
    NotifierProvider<CategoryAdmin, AsyncValue<List<CustomCategory>>>(
      CategoryAdmin.new,
    );

class CategoryAdmin extends Notifier<AsyncValue<List<CustomCategory>>> {
  @override
  AsyncValue<List<CustomCategory>> build() {
    load();
    return const AsyncValue.loading();
  }

  CategoryRepository get _repository => ref.read(categoryRepositoryProvider);

  Future<void> load() async {
    state = const AsyncValue.loading();
    try {
      state = AsyncValue.data(await _repository.mine());
    } on Object catch (error, stack) {
      state = AsyncValue.error(error, stack);
    }
  }

  /// Returns null on success, or a sentence to show under the field.
  Future<String?> add({
    required TransactionType type,
    required String label,
  }) async {
    try {
      await _repository.add(type: type, label: label);
      await _refresh();
      return null;
    } on Object catch (error) {
      return _sentence(error);
    }
  }

  /// Removes one. Returns the outcome a screen has to react to.
  ///
  /// Three outcomes rather than two, because the middle one is the whole
  /// design: gone, *records point at it*, or it failed.
  Future<CategoryOutcome> remove(int rowId, {String? refileTo}) async {
    try {
      final removal = await _repository.remove(rowId, refileTo: refileTo);
      await _refresh();
      return CategoryOutcome.removed(removal);
    } on CategoryInUse catch (held) {
      return CategoryOutcome.inUse(held.message);
    } on Object catch (error) {
      return CategoryOutcome.failed(_sentence(error));
    }
  }

  /// Reload, and let every picker in the app know.
  Future<void> _refresh() async {
    ref.invalidate(accountCategoriesProvider);
    state = AsyncValue.data(await _repository.mine());
  }

  String _sentence(Object error) => switch (error) {
    CategoryRefused(:final message) => message,
    CategoryInUse(:final message) => message,
    _ => '$error',
  };
}

/// What removing one did.
sealed class CategoryOutcome {
  const CategoryOutcome();

  factory CategoryOutcome.removed(CategoryRemoval removal) =
      CategoryRemoved._;
  factory CategoryOutcome.inUse(String message) = CategoryHeld._;
  factory CategoryOutcome.failed(String message) = CategoryFailed._;
}

final class CategoryRemoved extends CategoryOutcome {
  const CategoryRemoved._(this.removal);
  final CategoryRemoval removal;
}

final class CategoryHeld extends CategoryOutcome {
  const CategoryHeld._(this.message);
  final String message;
}

final class CategoryFailed extends CategoryOutcome {
  const CategoryFailed._(this.message);
  final String message;
}

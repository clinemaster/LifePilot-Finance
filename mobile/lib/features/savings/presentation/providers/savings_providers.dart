import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/revision.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/storage/key_value_store.dart';
import '../../../../core/time/clock.dart';
import '../../data/api_savings_repository.dart';
import '../../data/mock_savings_repository.dart';
import '../../data/savings_store.dart';
import '../../domain/goal_movement.dart';
import '../../domain/goal_progress.dart';
import '../../domain/savings_goal.dart';
import '../../domain/savings_repository.dart';
import '../../../../core/review/broken_reads.dart';

/// Where savings goals live.
///
/// With a server configured, the goals are stored there and their
/// balances are measured there, from the movements. Without one, the
/// mock does the same against whatever the device holds.
final savingsRepositoryProvider = Provider<SavingsRepository>((ref) {
  final client = ref.watch(apiClientProvider);

  if (client != null) {
    return ApiSavingsRepository(client: client, now: ref.watch(clockProvider));
  }

  return MockSavingsRepository(
    now: ref.watch(clockProvider),
    store: SavingsStore(ref.watch(keyValueStoreProvider)),
    // Review controls' one switch (Stage 23, risk R72). `read` in a
    // closure rather than `watch`: the answer is wanted when a read
    // happens, and watching it here would rebuild the repository and
    // lose the seeded data somebody is looking at.
    readsFail: () => ref.read(brokenReadsProvider)
  );
});

/// Every goal, measured.
final savingsBoardProvider = FutureProvider<SavingsBoard>((ref) {
  // Re-reads after a write, and only then — the arrangement the budget
  // board and the dashboard already use. `SavingsActions` bumped the
  // revision and invalidated this provider separately; the bump alone
  // now does both, which is one invalidation instead of two in a tick.
  ref.watch(ledgerRevisionProvider);

  return ref.read(savingsRepositoryProvider).board();
});

/// One goal's progress, for the detail screen.
///
/// Watches the board so recording a contribution anywhere refreshes it,
/// rather than leaving the screen the user is looking at behind.
final goalProgressProvider = FutureProvider.family<GoalProgress?, String>((
  ref,
  id,
) async {
  // The revision, not this feature's own board: watching a whole
  // `AsyncValue` re-runs on its loading transition as well as its data
  // one, so one contribution became two reads of this. The promise in
  // the line above is unchanged, because every savings write bumps the
  // revision. See `core/providers/revision.dart`.
  ref.watch(ledgerRevisionProvider);
  return ref.read(savingsRepositoryProvider).progressFor(id);
});

/// One goal, for the edit form.
final goalByIdProvider = FutureProvider.family<SavingsGoal?, String>((
  ref,
  id,
) async {
  ref.watch(ledgerRevisionProvider);
  return ref.read(savingsRepositoryProvider).byId(id);
});

/// A goal's movements, newest first.
final goalMovementsProvider = FutureProvider.family<List<GoalMovement>, String>(
  (ref, id) async {
    ref.watch(ledgerRevisionProvider);
    return ref.read(savingsRepositoryProvider).movements(id);
  },
);

/// Writes, plus the rebuild every write needs.
class SavingsActions {
  const SavingsActions(this._ref);

  final Ref _ref;

  SavingsRepository get _repository => _ref.read(savingsRepositoryProvider);

  String newId() {
    final repository = _repository;
    return repository is MockSavingsRepository
        ? repository.newId()
        : DateTime.now().microsecondsSinceEpoch.toString();
  }

  Future<SavingsGoal> create(
    SavingsGoal goal, {
    int initialMinorUnits = 0,
  }) async {
    final saved = await _repository.create(
      goal,
      initialMinorUnits: initialMinorUnits,
    );
    _invalidate();
    return saved;
  }

  Future<SavingsGoal> update(SavingsGoal goal) async {
    final saved = await _repository.update(goal);
    _invalidate();
    return saved;
  }

  Future<void> delete(String id) async {
    await _repository.delete(id);
    _invalidate();
  }

  Future<GoalMovement> addMovement(GoalMovement movement) async {
    final saved = await _repository.addMovement(movement);
    _invalidate();
    return saved;
  }

  /// One invalidation, at the board: everything else watches it, so the
  /// card, the detail screen, the history and the dashboard all refresh
  /// from a single write.
  void _invalidate() {
    // "and the dashboard" in the docstring above: a contribution recorded
    // in Goals shows in the dashboard's savings preview because of this
    // line, now that the dashboard no longer watches this board directly.
    _ref.read(ledgerRevisionProvider.notifier).bump();
  }
}

final savingsActionsProvider = Provider<SavingsActions>(SavingsActions.new);

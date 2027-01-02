import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/providers/revision.dart';
import '../../../../core/review/broken_reads.dart';
import '../../../../core/time/clock.dart';
import '../../../transactions/presentation/providers/transaction_providers.dart';
import '../../data/api_recurring_repository.dart';
import '../../data/mock_recurring_repository.dart';
import '../../domain/recurring_repository.dart';
import '../../domain/recurring_schedule.dart';

/// Where repeating income and expenses live.
///
/// With a server configured the schedules are stored there and their dates
/// decided there; without one the mock does the same against whatever the
/// device holds — and generates into the **same** transaction repository
/// the list and the reports read, so the two cannot disagree.
final recurringRepositoryProvider = Provider<RecurringRepository>((ref) {
  final client = ref.watch(apiClientProvider);

  if (client != null) {
    return ApiRecurringRepository(
      client: client,
      now: ref.watch(clockProvider),
    );
  }

  return MockRecurringRepository(
    transactions: ref.watch(transactionRepositoryProvider),
    now: ref.watch(clockProvider),
    // Review controls' one switch (Stage 23, risk R72). `read` in a
    // closure rather than `watch`: the answer is wanted when a read
    // happens, and watching it here would rebuild the repository and lose
    // the seeded data somebody is looking at.
    readsFail: () => ref.read(brokenReadsProvider),
  );
});

/// Every schedule, soonest first.
final recurringSchedulesProvider = FutureProvider<List<RecurringSchedule>>(
  (ref) => ref.watch(recurringRepositoryProvider).all(),
);

/// One schedule, for the detail screen.
final recurringScheduleProvider =
    FutureProvider.family<RecurringSchedule?, String>(
  (ref, id) => ref.watch(recurringRepositoryProvider).byId(id),
);

/// What a screen is doing to a schedule, so one button can be busy.
///
/// Held as a single value rather than a handful of booleans, so a screen
/// cannot show a spinner on Pause while Resume is also mid-flight.
enum ScheduleAction { idle, saving, pausing, resuming, cancelling, generating }

/// The verbs a screen calls, and whether one is in flight.
///
/// A controller rather than calls straight to the repository, because
/// every one of these has to invalidate the list afterwards: a schedule
/// paused on the detail screen that still reads *active* on the list it
/// came from is the state this exists to prevent.
class RecurringController extends Notifier<ScheduleAction> {
  @override
  ScheduleAction build() => ScheduleAction.idle;

  RecurringRepository get _repository => ref.read(recurringRepositoryProvider);

  Future<RecurringSchedule?> create(RecurringSchedule schedule) =>
      _run(ScheduleAction.saving, () => _repository.create(schedule));

  Future<RecurringSchedule?> update(RecurringSchedule schedule) =>
      _run(ScheduleAction.saving, () => _repository.update(schedule));

  Future<RecurringSchedule?> pause(String id) =>
      _run(ScheduleAction.pausing, () => _repository.pause(id));

  Future<RecurringSchedule?> resume(String id) =>
      _run(ScheduleAction.resuming, () => _repository.resume(id));

  Future<RecurringSchedule?> cancel(String id) =>
      _run(ScheduleAction.cancelling, () => _repository.cancel(id));

  /// Write whatever is owed, and tell the caller what happened.
  ///
  /// Returns null when it could not run, which a screen says out loud
  /// rather than leaving a list quietly short — the honest answer is that
  /// transactions are missing, not that there are none.
  Future<Generation?> generate() async {
    if (state != ScheduleAction.idle) return null;
    state = ScheduleAction.generating;
    try {
      final produced = await _repository.generate();
      if (produced.wroteSomething) {
        // The schedules now have new cursors, and the ledger has rows
        // that were not there a moment ago.
        ref.invalidate(recurringSchedulesProvider);
        ref.invalidate(transactionListProvider);
        // **And everything derived from the ledger is stale.** This line
        // was missing, and the comment above said why it was needed
        // without anybody writing it: generation creates *money rows*,
        // which is exactly what `ledgerRevisionProvider` exists to
        // announce. Without it the dashboard, the budget bars and the
        // finance counts went on showing figures that predated rows the
        // user had just generated — the reports happened to refresh only
        // because they still watched the transaction list directly.
        ref.read(ledgerRevisionProvider.notifier).bump();
      }
      return produced;
    } catch (_) {
      return null;
    } finally {
      state = ScheduleAction.idle;
    }
  }

  Future<RecurringSchedule?> _run(
    ScheduleAction doing,
    Future<RecurringSchedule> Function() work,
  ) async {
    if (state != ScheduleAction.idle) return null;
    state = doing;
    try {
      final stored = await work();
      ref.invalidate(recurringSchedulesProvider);
      ref.invalidate(recurringScheduleProvider(stored.id));
      return stored;
    } catch (_) {
      return null;
    } finally {
      state = ScheduleAction.idle;
    }
  }
}

final recurringControllerProvider =
    NotifierProvider<RecurringController, ScheduleAction>(
  RecurringController.new,
);

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/providers/revision.dart';
import '../../../../core/review/broken_reads.dart';
import '../../../../core/time/clock.dart';
import '../../data/api_statements_repository.dart';
import '../../data/mock_statements_repository.dart';
import '../../domain/statement.dart';
import '../../domain/statements_repository.dart';

/// Where financial statements come from.
///
/// The usual pair: the API repository when a base URL was compiled in,
/// the mock otherwise. The mock sums dated postings rather than holding
/// finished statements — see its own docstring for why that is not
/// over-engineering.
final statementsRepositoryProvider = Provider<StatementsRepository>((ref) {
  final client = ref.watch(apiClientProvider);
  if (client != null) return ApiStatementsRepository(client: client);

  return MockStatementsRepository(
    now: ref.watch(clockProvider),
    readsFail: () => ref.read(brokenReadsProvider),
  );
});

/// The window every statement screen is reading.
///
/// One provider rather than state on each screen, because §5's point is
/// that a reader chooses a period **once**: the income statement, the
/// comparison and the dashboard all answer for the same window, and a
/// period changed on one has to reach the others. It is the same
/// arrangement `positionAsOfProvider` has for a date.
final statementRequestProvider =
    NotifierProvider<StatementRequestController, StatementRequest>(
      StatementRequestController.new,
    );

/// A `Notifier` rather than a `StateProvider`, which is this project's
/// idiom everywhere.
class StatementRequestController extends Notifier<StatementRequest> {
  /// This month, anchored on the device's today.
  ///
  /// The anchor is seeded rather than left null, which the first version
  /// did — and a null anchor made [step] a no-op, so *earlier period* did
  /// nothing at all until somebody had first chosen a kind of window. The
  /// server would have defaulted to today either way, so the only thing
  /// the null bought was a broken button.
  @override
  StatementRequest build() =>
      StatementRequest(anchor: _day(ref.watch(clockProvider)()));

  static DateTime _day(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  /// Choose a kind of window.
  ///
  /// Switching **to** an anchored kind clears the two edges and switching
  /// away clears the anchor, so a half-filled custom range left over from
  /// an earlier choice can never decide a window. The API repository
  /// drops the wrong half too, which is deliberate belt and braces: this
  /// keeps the picker honest and that keeps the request honest.
  void choose(String period, {DateTime? today}) {
    if (StatementPeriods.isAnchored(period)) {
      state = StatementRequest(
        period: period,
        anchor: state.anchor ?? today,
        currency: state.currency,
      );
      return;
    }

    state = StatementRequest(
      period: period,
      from: state.from,
      to: state.to,
      currency: state.currency,
    );
  }

  void anchorOn(DateTime day) => state = state.copyWith(anchor: day);

  void rangeFrom(DateTime day) => state = state.copyWith(from: day);

  void rangeTo(DateTime day) => state = state.copyWith(to: day);

  /// Step one whole window backwards or forwards.
  ///
  /// What *last month* and *next quarter* mean without opening a date
  /// picker, which is the gesture people reach for most. Only the
  /// anchored kinds can step: a custom range has no natural next one, and
  /// guessing would silently change what a reader asked for.
  void step(int by) {
    if (!StatementPeriods.isAnchored(state.period)) return;
    final anchor = state.anchor;
    if (anchor == null) return;

    final months = switch (state.period) {
      StatementPeriods.quarter => 3,
      StatementPeriods.half => 6,
      StatementPeriods.year => 12,
      _ => 1,
    };

    state = state.copyWith(
      anchor: DateTime(anchor.year, anchor.month + (months * by), 1),
    );
  }
}

/// The date a statement of financial position is read for.
///
/// Separate from [statementRequestProvider] because §4 is explicit that a
/// position is **as at a date** and not a period sum. Two different
/// questions, two pieces of state, and no screen that can accidentally
/// ask one of them the other.
final statementAsOfProvider =
    NotifierProvider<StatementAsOfController, DateTime?>(
      StatementAsOfController.new,
    );

class StatementAsOfController extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  void on(DateTime? day) => state = day;
}

/// What was earned and spent over the chosen window (§3).
///
/// **The three statements watch the ledger revision**, which they did not
/// until this fix. They count journal lines, and since Release 2 Phase J
/// every transaction posts to the ledger — so recording an expense changes
/// what all three say. None of them is `autoDispose`, so the figure a
/// reader saw before the write survived leaving the screen and coming
/// back, and only pull-to-refresh replaced it. §14 of the phase record
/// calls a statement evidence; evidence that silently lags a write is the
/// one thing it must not be.
final incomeStatementProvider = FutureProvider<IncomeReport>((ref) {
  ref.watch(ledgerRevisionProvider);

  return ref
      .read(statementsRepositoryProvider)
      .income(ref.watch(statementRequestProvider));
});

/// What was held and owed on the chosen date (§4).
final positionStatementProvider = FutureProvider<PositionReport>((ref) {
  ref.watch(ledgerRevisionProvider);

  return ref
      .read(statementsRepositoryProvider)
      .position(
        asOf: ref.watch(statementAsOfProvider),
        currency: ref.watch(statementRequestProvider).currency,
      );
});

/// Two windows, and what the later says about the earlier (§6).
final comparativeStatementProvider = FutureProvider<ComparativeReport>((ref) {
  ref.watch(ledgerRevisionProvider);

  return ref
      .read(statementsRepositoryProvider)
      .comparative(ref.watch(statementRequestProvider));
});

/// The postings behind one statement line (§3's drill-through).
///
/// A family keyed on the ledger account, bounded by the window currently
/// chosen — so expanding a category on a quarterly statement lists that
/// quarter's entries rather than every entry there has ever been.
final statementPostingsProvider =
    FutureProvider.family<List<StatementPosting>, int>((ref, accountId) async {
      final report = await ref.watch(incomeStatementProvider.future);

      return ref
          .read(statementsRepositoryProvider)
          .postings(
            accountId,
            from: report.period.start,
            to: report.period.end,
          );
    });

/// Statements somebody has issued and kept (§9).
final savedStatementsProvider = FutureProvider<List<SavedStatement>>(
  (ref) => ref.read(statementsRepositoryProvider).saved(),
);

/// A kept copy beside what the same parameters say now (§9).
///
/// Watches the revision because half of what it returns is *now*. §9's
/// whole point is that nothing about a saved statement is frozen — a
/// reversal is dated at the original entry's date, so putting a March
/// mistake right in July genuinely changes what a March statement says,
/// and `differs` is the field that reports it. A `differs` computed
/// before the write and never recomputed answers the question this
/// endpoint exists to answer, wrongly.
///
/// [savedStatementsProvider] deliberately does **not**: it lists which
/// copies exist, and recording a transaction does not file or remove one.
/// `statementFilingProvider` invalidates it, which is the write that
/// actually changes it.
final restatedStatementProvider =
    FutureProvider.family<RestatedStatement, String>((ref, id) {
      ref.watch(ledgerRevisionProvider);

      return ref.read(statementsRepositoryProvider).restated(id);
    });

/// Keeping a copy, and removing one.
///
/// An `AsyncNotifier` because both are writes a screen has to be able to
/// show in flight and refuse out loud — and because the list has to be
/// invalidated afterwards, which is a thing a provider can do and a
/// button cannot.
final statementFilingProvider =
    AsyncNotifierProvider<StatementFiling, SavedStatement?>(
      StatementFiling.new,
    );

class StatementFiling extends AsyncNotifier<SavedStatement?> {
  @override
  Future<SavedStatement?> build() async => null;

  /// Keep what a statement says today.
  ///
  /// **The figures are not sent.** The server re-reads them from the
  /// ledger and stores its own answer, which is what makes a saved copy
  /// evidence rather than an assertion — so this passes the parameters
  /// and nothing else.
  Future<SavedStatement?> keep({
    required String kind,
    String title = '',
  }) async {
    state = const AsyncValue<SavedStatement?>.loading();
    state = await AsyncValue.guard(() async {
      final made = await ref
          .read(statementsRepositoryProvider)
          .save(
            kind: kind,
            title: title,
            request: kind == 'position'
                ? null
                : ref.read(statementRequestProvider),
            asOf: kind == 'position' ? ref.read(statementAsOfProvider) : null,
          );
      ref.invalidate(savedStatementsProvider);
      return made;
    });

    return state.value;
  }

  Future<bool> forget(String id) async {
    state = const AsyncValue<SavedStatement?>.loading();
    state = await AsyncValue.guard(() async {
      await ref.read(statementsRepositoryProvider).forget(id);
      ref.invalidate(savedStatementsProvider);
      return null;
    });

    return !state.hasError;
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/api/api_client.dart';
import '../../../../core/providers/revision.dart';
import '../../../../core/time/clock.dart';
import '../../../transactions/presentation/providers/transaction_providers.dart';
import '../../data/api_report_repository.dart';
import '../../data/mock_report_repository.dart';
import '../../domain/report_data.dart';
import '../../domain/report_period.dart';
import '../../domain/report_repository.dart';
import '../../../../core/review/broken_reads.dart';

/// Where reports come from.
///
/// Built on the transaction repository rather than beside it, so the
/// reports and the transaction list can never disagree about what was
/// recorded. Phase 13 overrides this with an API-backed implementation.
/// Where reports come from.
///
/// With a server configured, the analysis happens there: one request per
/// report, and the totals, shares and averages arrive computed. Without
/// one, the mock does the same analysis on the device over whatever
/// transactions it has — which keeps every screen consistent, and is why
/// the swap is one line here rather than a change to any screen.
final reportRepositoryProvider = Provider<ReportRepository>((ref) {
  final client = ref.watch(apiClientProvider);

  if (client != null) {
    return ApiReportRepository(
      client: client,
      now: ref.watch(clockProvider),
      labels: ref.watch(dateLabelsProvider),
    );
  }

  return MockReportRepository(
    transactions: ref.watch(transactionRepositoryProvider),
    now: ref.watch(clockProvider),
    labels: ref.watch(dateLabelsProvider),
    // Review controls' one switch (Stage 23, risk R72). `read` in a
    // closure rather than `watch`: the answer is wanted when a read
    // happens, and watching it here would rebuild the repository and
    // lose the seeded data somebody is looking at.
    readsFail: () => ref.read(brokenReadsProvider)
  );
});

/// The window the report screen is showing.
class ReportPeriodController extends Notifier<ReportPeriod> {
  @override
  ReportPeriod build() => ReportPeriod.month(ref.watch(clockProvider)());

  void select(ReportPeriod period) => state = period;

  void setKind(ReportPeriodKind kind) {
    final now = ref.read(clockProvider)();
    state = switch (kind) {
      ReportPeriodKind.today => ReportPeriod.today(now),
      ReportPeriodKind.week => ReportPeriod.week(now),
      ReportPeriodKind.month => ReportPeriod.month(now),
      ReportPeriodKind.year => ReportPeriod.year(now),
      // Custom needs dates the user has not chosen yet, so the caller
      // opens the picker and calls select() with the result.
      ReportPeriodKind.custom => state,
    };
  }

  void previous() => state = state.previous();

  /// Refuses to step into a window that has not started. A screen that
  /// lets someone walk into 2031 and find nothing looks broken, not empty.
  void next() {
    if (!state.canGoNext(ref.read(clockProvider)())) return;
    state = state.next();
  }
}

final reportPeriodProvider =
    NotifierProvider<ReportPeriodController, ReportPeriod>(
      ReportPeriodController.new,
    );

/// The report for the selected window.
final reportProvider = FutureProvider<ReportData>((ref) async {
  final period = ref.watch(reportPeriodProvider);

  // Re-reads after a write, and only then. This watched the transaction
  // list, which kept the promise in the line below and also re-ran on
  // that list's *loading* transition and whenever the user merely changed
  // a filter — neither of which moves a report. See
  // `core/providers/revision.dart`.
  ref.watch(ledgerRevisionProvider);

  return ref.read(reportRepositoryProvider).report(period);
});

/// A report for one specific window, independent of the screen's
/// selection. Used by the annual report, which owns its own year.
final reportForProvider = FutureProvider.family<ReportData, ReportPeriod>((
  ref,
  period,
) async {
  ref.watch(ledgerRevisionProvider);
  return ref.read(reportRepositoryProvider).report(period);
});

/// Years that actually hold records, newest first.
final yearsWithDataProvider = FutureProvider<List<int>>((ref) async {
  ref.watch(ledgerRevisionProvider);
  return ref.read(reportRepositoryProvider).yearsWithData();
});

/// Which two years the comparison screen is showing.
///
/// Null until the years are known — the screen picks the two most recent
/// with data, which is the comparison almost everyone wants.
class ComparisonYears {
  const ComparisonYears(this.earlier, this.later);

  final int earlier;
  final int later;

  @override
  bool operator ==(Object other) =>
      other is ComparisonYears &&
      other.earlier == earlier &&
      other.later == later;

  @override
  int get hashCode => Object.hash(earlier, later);
}

class ComparisonYearsController extends Notifier<ComparisonYears?> {
  @override
  ComparisonYears? build() => null;

  void select(ComparisonYears years) => state = years;

  void setEarlier(int year) => state = state == null
      ? ComparisonYears(year, year)
      : ComparisonYears(year, state!.later);

  void setLater(int year) => state = state == null
      ? ComparisonYears(year, year)
      : ComparisonYears(state!.earlier, year);
}

final comparisonYearsProvider =
    NotifierProvider<ComparisonYearsController, ComparisonYears?>(
      ComparisonYearsController.new,
    );

final yearComparisonProvider =
    FutureProvider.family<YearComparison, ComparisonYears>((ref, years) async {
      ref.watch(ledgerRevisionProvider);
      return ref
          .read(reportRepositoryProvider)
          .compareYears(years.earlier, years.later);
    });

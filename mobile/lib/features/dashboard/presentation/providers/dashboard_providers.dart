import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/time/clock.dart';
import '../../../budgets/presentation/providers/budget_providers.dart';
import '../../../savings/presentation/providers/savings_providers.dart';
import '../../../reports/presentation/providers/report_providers.dart';
import '../../../transactions/presentation/providers/transaction_providers.dart';

import '../../../../core/api/api_client.dart';
import '../../data/api_dashboard_repository.dart';
import '../../data/mock_dashboard_repository.dart';
import '../../domain/dashboard_data.dart';
import '../../domain/dashboard_period.dart';
import '../../domain/dashboard_repository.dart';
import '../../../../core/review/broken_reads.dart';

/// Re-exported: the dashboard reads the clock, and callers that already
/// import this file should not need a second import to reach it.
export '../../../../core/time/clock.dart' show clockProvider;

/// Where the dashboard's figures come from.
///
/// Phase 04 binds this to the mock. Phase 05 onwards overrides it with an
/// API-backed repository and nothing above this line changes.
/// Where the dashboard's figures come from.
///
/// With a server configured, one request answers the whole screen and the
/// money on it is real. The budget and savings previews are not — those
/// features have no backend yet — so both repositories build them from
/// the same on-device sources, and the sections that draw them say so
/// when the figures beside them are live.
final dashboardRepositoryProvider = Provider<DashboardRepository>((ref) {
  final client = ref.watch(apiClientProvider);

  if (client != null) {
    return ApiDashboardRepository(
      client: client,
      now: ref.watch(clockProvider),
      budgets: ref.watch(budgetRepositoryProvider),
      savings: ref.watch(savingsRepositoryProvider),
      labels: ref.watch(dateLabelsProvider),
    );
  }

  return MockDashboardRepository(
    // Reads the report repository rather than authoring its own figures,
    // so the dashboard and the reports screen cannot disagree about the
    // same month.
    reports: ref.watch(reportRepositoryProvider),
    transactions: ref.watch(transactionRepositoryProvider),
    budgets: ref.watch(budgetRepositoryProvider),
    savings: ref.watch(savingsRepositoryProvider),
    now: ref.watch(clockProvider),
    labels: ref.watch(dateLabelsProvider),
    // Review controls' one switch (Stage 23, risk R72). `read` in a
    // closure rather than `watch`: the answer is wanted when a read
    // happens, and watching it here would rebuild the repository and
    // lose the seeded data somebody is looking at.
    readsFail: () => ref.read(brokenReadsProvider)
  );
});
/// Whether the mock reports a populated account or an empty one.
///
/// Exists so the empty dashboard — a required state — is reachable without
/// editing code. Settings exposes the switch. Goes away with the mock.
class MockDataModeController extends Notifier<MockDataMode> {
  @override
  MockDataMode build() => MockDataMode.populated;

  void select(MockDataMode mode) => state = mode;

  void toggle() => state = state == MockDataMode.populated
      ? MockDataMode.empty
      : MockDataMode.populated;
}

final mockDataModeProvider =
    NotifierProvider<MockDataModeController, MockDataMode>(
      MockDataModeController.new,
    );

/// The window the dashboard is summarising.
class SelectedPeriodController extends Notifier<DashboardPeriod> {
  @override
  DashboardPeriod build() => const DashboardPeriod.thisMonth();

  void select(DashboardPeriod period) => state = period;
}

final selectedPeriodProvider =
    NotifierProvider<SelectedPeriodController, DashboardPeriod>(
      SelectedPeriodController.new,
    );

/// The dashboard's data for the selected period.
///
/// One provider for the whole screen rather than one per card: the real
/// endpoint is a single request, and six independent futures would give the
/// dashboard six ways to half-load and six spinners to reconcile.
///
/// `AsyncValue` carries loading and error without either being invented
/// here, which is what lets the screen render all three states from one
/// switch.
final dashboardProvider = FutureProvider<DashboardData>((ref) async {
  final period = ref.watch(selectedPeriodProvider);
  final mode = ref.watch(mockDataModeProvider);

  // Depends on the transaction list so recording something from the
  // dashboard's own quick action refreshes the figures behind it. Without
  // this the user adds an expense, lands back on the dashboard, and finds
  // the totals unchanged.
  ref.watch(transactionListProvider);

  // And on budgets, so setting or changing one moves the card that
  // reports it.
  ref.watch(budgetBoardProvider);

  // And on savings, so a contribution recorded in Goals is reflected by
  // the preview the moment the user comes back.
  ref.watch(savingsBoardProvider);

  final repository = ref.read(dashboardRepositoryProvider);

  // Only the mock has a mode. The real repository reports what is there.
  if (repository is MockDashboardRepository) repository.mode = mode;

  return repository.load(period);
});

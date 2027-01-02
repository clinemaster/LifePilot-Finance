import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/providers/revision.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/recurring/domain/recurring_schedule.dart';
import 'package:lifepilot_finance/features/recurring/domain/recurring_repository.dart';
import 'package:lifepilot_finance/features/recurring/presentation/providers/recurring_providers.dart';
import 'package:lifepilot_finance/features/reports/data/mock_report_repository.dart';
import 'package:lifepilot_finance/features/reports/domain/report_data.dart';
import 'package:lifepilot_finance/features/reports/domain/report_period.dart';
import 'package:lifepilot_finance/features/reports/domain/report_repository.dart';
import 'package:lifepilot_finance/features/reports/presentation/providers/report_providers.dart';
import 'package:lifepilot_finance/features/transactions/presentation/providers/transaction_providers.dart';

import '../position/harness.dart';
import '../position/posting_test.dart' show spend;

/// How many times one write makes the app ask the server.
///
/// ## The defect
///
/// `core/providers/revision.dart` records a measurement from 2026-12-28:
/// opening the app and moving between Home and Finance issued
/// `budgets/summary/` six times and `dashboard/summary/` four — **12 of 19
/// requests redundant**. The cause is in that docstring: `ref.watch` on an
/// `AsyncValue` re-runs on **every** state transition, and a refetch
/// publishes `loading` and then `data`. So one write re-ran each watcher
/// twice, and watchers of watchers multiplied it.
///
/// The revision counter was introduced to fix exactly this, and was then
/// applied to three providers. Ten call sites were left watching a whole
/// `AsyncValue` — four in reports, three in savings, two in budgets, one
/// in transactions — so the defect its own docstring describes was still
/// live in most of the app.
///
/// ## Why this is a correctness test and not a performance one
///
/// A duplicate fetch is not only waste. The second one republishes
/// `loading`, so a screen that had just finished drawing its figures
/// flashes back to a skeleton — which is what a user reads as *it did not
/// work*, and what makes them press the button again.
class CountingReports implements ReportRepository {
  CountingReports(this._inner);

  final ReportRepository _inner;

  int reports = 0;
  int years = 0;

  @override
  Future<ReportData> report(ReportPeriod period) {
    reports++;
    return _inner.report(period);
  }

  @override
  Future<List<int>> yearsWithData() {
    years++;
    return _inner.yearsWithData();
  }

  @override
  Future<YearComparison> compareYears(int earlier, int later) =>
      _inner.compareYears(earlier, later);
}

/// Generation that always says it wrote something.
class WroteSomething implements RecurringRepository {
  @override
  Future<Generation> generate() async => const Generation(createdCount: 3);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late CountingReports reports;

  ProviderContainer container() {
    // Built first so the counting decorator can wrap the real mock,
    // which needs the transaction repository to read from.
    final made = ProviderContainer(
      overrides: [
        clockProvider.overrideWithValue(() => PositionHarness.now),
        keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
        reportRepositoryProvider.overrideWith((ref) {
          reports = CountingReports(
            MockReportRepository(
              transactions: ref.watch(transactionRepositoryProvider),
              now: () => PositionHarness.now,
              delay: Duration.zero,
            ),
          );
          return reports;
        }),
      ],
    );
    addTearDown(made.dispose);
    return made;
  }

  group('one write', () {
    test('makes one read of a report, not two', () async {
      final c = container();

      await c.read(reportProvider.future);
      expect(reports.reports, 1, reason: 'the first read');

      await c.read(transactionActionsProvider).add(spend());
      await c.read(reportProvider.future);

      expect(
        reports.reports,
        2,
        reason: 'the write published loading and data, and both re-ran this',
      );
    });
  });

  group('changing a filter', () {
    test('does not re-read a report at all', () async {
      // The report has its own period. Narrowing the *transactions list*
      // cannot change what a report says, and watching that list meant
      // every filter change fetched one anyway.
      final c = container();

      await c.read(reportProvider.future);
      final before = reports.reports;

      c.read(transactionFilterProvider.notifier).setQuery('rent');
      await Future<void>.delayed(Duration.zero);
      await c.read(reportProvider.future);

      expect(
        reports.reports,
        before,
        reason: 'a filter change fetched a report',
      );
    });
  });

  group('generating what a schedule owes', () {
    test('tells everything derived from the ledger', () async {
      // Generation writes **money rows**, which is the revision's whole
      // trigger condition — and it invalidated the schedules and the
      // transaction list and nothing else. The dashboard, the budget bars
      // and the finance counts went on showing figures that predated rows
      // the user had just generated. The reports only escaped because
      // they still watched the transaction list directly, which is the
      // mechanism this same change removes.
      final c = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(() => PositionHarness.now),
          keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
          recurringRepositoryProvider.overrideWithValue(WroteSomething()),
        ],
      );
      addTearDown(c.dispose);

      final before = c.read(ledgerRevisionProvider);
      await c.read(recurringControllerProvider.notifier).generate();

      expect(
        c.read(ledgerRevisionProvider),
        greaterThan(before),
        reason: 'generated transactions did not reach the dashboard',
      );
    });
  });
}

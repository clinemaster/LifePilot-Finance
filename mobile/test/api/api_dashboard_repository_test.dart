import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/budgets/data/mock_budget_repository.dart';
import 'package:lifepilot_finance/features/dashboard/data/api_dashboard_repository.dart';
import 'package:lifepilot_finance/features/dashboard/domain/dashboard_period.dart';
import 'package:lifepilot_finance/features/reports/data/mock_report_repository.dart';
import 'package:lifepilot_finance/features/savings/data/mock_savings_repository.dart';
import 'package:lifepilot_finance/features/transactions/data/mock_transaction_repository.dart';

import 'fake_backend.dart';

final DateTime today = DateTime(2026, 11, 17, 9);

ApiDashboardRepository repositoryOver(
  FakeBackend backend, {
  bool withPlans = false,
}) {
  // The two previews are still on-device whatever the transactions do,
  // so the repository takes the local repositories either way. Empty
  // seeds give an account with no budget and no goals, which is the
  // state most of these tests want.
  final transactions = MockTransactionRepository(
    now: () => today,
    seed: const [],
    delay: Duration.zero,
  );
  final reports = MockReportRepository(
    transactions: transactions,
    now: () => today,
    delay: Duration.zero,
  );

  return ApiDashboardRepository(
    client: backend.apiClient(),
    now: () => today,
    budgets: MockBudgetRepository(
      reports: reports,
      now: () => today,
      seed: withPlans ? null : const [],
      delay: Duration.zero,
    ),
    savings: MockSavingsRepository(
      now: () => today,
      seedGoals: withPlans ? null : const [],
      delay: Duration.zero,
    ),
  );
}

void main() {
  group('what it asks for', () {
    test('this month goes as a month anchored on today', () async {
      final backend = FakeBackend()
        ..endpoint('dashboard/summary', wireReport(recent: const []));

      await repositoryOver(backend).load(const DashboardPeriod.thisMonth());

      final params =
          backend.requestsTo('dashboard/summary').last.url.queryParameters;
      expect(params['period'], 'month');
      expect(params['anchor'], '2026-11-17');
      expect(params['today'], '2026-11-17');
    });

    test('this year goes as a year', () async {
      final backend = FakeBackend()
        ..endpoint('dashboard/summary', wireReport(recent: const []));

      await repositoryOver(backend).load(const DashboardPeriod.thisYear());

      expect(
        backend.requestsTo('dashboard/summary').last.url.queryParameters['period'],
        'year',
      );
    });

    test('a custom range sends both ends', () async {
      final backend = FakeBackend()
        ..endpoint('dashboard/summary', wireReport(recent: const []));

      await repositoryOver(backend).load(
        DashboardPeriod.custom(
          start: DateTime(2026, 10, 1),
          end: DateTime(2026, 10, 15),
        ),
      );

      final params =
          backend.requestsTo('dashboard/summary').last.url.queryParameters;
      expect(params['from'], '2026-10-01');
      expect(params['to'], '2026-10-15');
    });

    test('one request answers the whole screen', () async {
      // Six parallel fetches would be six chances to fail and six
      // spinners to coordinate.
      final backend = FakeBackend()
        ..endpoint('dashboard/summary', wireReport(recent: const []));

      await repositoryOver(backend).load(const DashboardPeriod.thisMonth());

      expect(backend.requestsTo('dashboard').length, 1);
      expect(backend.requestsTo('transactions').length, 0);
    });
  });

  group('the figures', () {
    test('come off the wire', () async {
      final backend = FakeBackend()
        ..endpoint(
          'dashboard/summary',
          wireReport(
            totals: wireTotals(income: 2150000, expense: 637000, count: 10),
            recent: const [],
          ),
        );

      final data = await repositoryOver(
        backend,
      ).load(const DashboardPeriod.thisMonth());

      expect(data.income.minorUnits, 2150000);
      expect(data.expenses.minorUnits, 637000);
      // Not income minus expenses computed here: the figure the server
      // sent. Architecture Rule 1.
      expect(data.net.minorUnits, 1513000);
    });

    test('the trend keeps its gaps', () async {
      final backend = FakeBackend()
        ..endpoint(
          'dashboard/summary',
          wireReport(
            points: [
              wirePoint(from: '2026-11-01', to: '2026-11-05', income: 0, expense: 1000),
              wirePoint(from: '2026-11-06', to: '2026-11-10'),
            ],
            recent: const [],
          ),
        );

      final data = await repositoryOver(
        backend,
      ).load(const DashboardPeriod.thisMonth());

      expect(data.trend.labels, ['1–5', '6–10']);
      expect(data.trend.expenses, [1000, null]);
    });

    test('a year trend is labelled by month', () async {
      final backend = FakeBackend()
        ..endpoint(
          'dashboard/summary',
          wireReport(
            kind: 'year',
            from: '2026-01-01',
            to: '2026-12-31',
            points: [
              wirePoint(from: '2026-01-01', to: '2026-01-31', month: 1, expense: 10),
              wirePoint(from: '2026-02-01', to: '2026-02-28', month: 2),
            ],
            recent: const [],
          ),
        );

      final data = await repositoryOver(
        backend,
      ).load(const DashboardPeriod.thisYear());

      expect(data.trend.labels, ['Jan', 'Feb']);
    });

    test('the recent list comes through with its own currency', () async {
      final backend = FakeBackend()
        ..endpoint(
          'dashboard/summary',
          wireReport(
            recent: [
              wireTransaction(id: 9, description: 'Lunch at Mamboz', date: '2026-11-17'),
            ],
          ),
        );

      final data = await repositoryOver(
        backend,
      ).load(const DashboardPeriod.thisMonth());

      final row = data.recentTransactions.single;
      expect(row.description, 'Lunch at Mamboz');
      expect(row.category, 'Food');
      expect(row.amount.minorUnits, -12000);
      expect(row.date, 'Today');
    });

    test('a recent row with no description falls back to its category', () async {
      final backend = FakeBackend()
        ..endpoint(
          'dashboard/summary',
          wireReport(
            recent: [wireTransaction(description: '', categoryLabel: 'Food')],
          ),
        );

      final data = await repositoryOver(
        backend,
      ).load(const DashboardPeriod.thisMonth());

      expect(data.recentTransactions.single.description, 'Food');
    });
  });

  group('the two cards that are still local', () {
    test('an account with no budget and no goals shows neither', () async {
      // Null, not a zeroed card: no budget set is not a budget of zero,
      // and the sections render an invitation instead.
      final backend = FakeBackend()
        ..endpoint('dashboard/summary', wireReport(recent: const []));

      final data = await repositoryOver(
        backend,
      ).load(const DashboardPeriod.thisMonth());

      expect(data.budget, isNull);
      expect(data.savings, isNull);
    });

    test('they come from the device, not the server', () async {
      final backend = FakeBackend()
        ..endpoint('dashboard/summary', wireReport(recent: const []));

      final data = await repositoryOver(
        backend,
        withPlans: true,
      ).load(const DashboardPeriod.thisMonth());

      // The server was asked nothing about budgets or goals; these came
      // from the on-device repositories.
      expect(backend.requestsTo('budget'), isEmpty);
      expect(data.savings, isNotNull);
    });

    test('the budget card is only offered for a month', () async {
      // It is titled "Monthly budget": against a year it would compare a
      // year of spending with a month's limit.
      final backend = FakeBackend()
        ..endpoint('dashboard/summary', wireReport(recent: const []));

      final data = await repositoryOver(
        backend,
        withPlans: true,
      ).load(const DashboardPeriod.thisYear());

      expect(data.budget, isNull);
    });
  });
}

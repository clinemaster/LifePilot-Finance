import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_backend.dart';
import 'live_harness.dart';

/// The Budgets screens, driven by a server.
void main() {
  Map<String, Object?> aBoard({
    Map<String, Object?>? overall,
    List<Map<String, Object?>>? results,
  }) => wireBudgetBoard(
    overall: overall,
    results: results ??
        [
          wireBudget(
            id: 1,
            category: 'food',
            categoryLabel: 'Food',
            amount: 200000,
            spent: 180000,
            status: 'near_limit',
            transactionCount: 4,
          ),
          wireBudget(
            id: 2,
            category: 'transport',
            categoryLabel: 'Transport',
            amount: 100000,
            spent: 20000,
            status: 'on_track',
            transactionCount: 2,
          ),
        ],
    totalBudgeted: 300000,
    totalSpent: 668000,
    unbudgeted: 468000,
    counts: {'on_track': 1, 'approaching': 0, 'near_limit': 1, 'over': 0},
  );

  /// Budgets read the transactions list too, so a screen that shows
  /// them needs both described.
  FakeBackend backendWith(Map<String, Object?> board) => FakeBackend()
    ..endpoint('budgets/summary', board)
    ..endpoint('budgets', board)
    ..page(wirePage(results: const []));

  group('the budgets screen', () {
    testWidgets('shows the budgets the server measured', (tester) async {
      final backend = backendWith(aBoard());

      await LiveHarness.pump(tester, backend: backend, route: Routes.budgets);

      expect(find.text('Food'), findsWidgets);
      expect(find.text('Transport'), findsWidgets);
      expect(find.textContaining('180,000'), findsWidgets);
    });

    testWidgets('asks for the month it is showing', (tester) async {
      final backend = backendWith(aBoard());

      await LiveHarness.pump(tester, backend: backend, route: Routes.budgets);

      final params =
          backend.requestsTo('budgets/summary').first.url.queryParameters;
      expect(params['month'], '2026-11');
      expect(params['today'], '2026-11-26');
    });

    testWidgets('shows the status the server decided', (tester) async {
      final backend = backendWith(aBoard());

      await LiveHarness.pump(tester, backend: backend, route: Routes.budgets);

      // Only the levels worth acting on carry a badge — a chip on every
      // row makes all of them wallpaper — so the comfortable one shows
      // what is left instead.
      expect(find.text('Near limit'), findsWidgets);

      await LiveHarness.scrollToEnd(tester);
      expect(find.textContaining('80,000 left'), findsWidgets);
    });

    testWidgets('shows the overall budget when there is one', (tester) async {
      final backend = backendWith(
        aBoard(
          overall: wireBudget(
            id: 9,
            type: 'overall',
            amount: 800000,
            spent: 668000,
            status: 'approaching',
          ),
        ),
      );

      await LiveHarness.pump(tester, backend: backend, route: Routes.budgets);

      expect(find.textContaining('800,000'), findsWidgets);
      expect(find.text('Approaching limit'), findsWidgets);
    });

    testWidgets('an over-budget plan reads as over, respectfully', (
      tester,
    ) async {
      final backend = backendWith(
        aBoard(
          results: [
            wireBudget(
              amount: 100000,
              spent: 150000,
              remaining: -50000,
              overspend: 50000,
              utilization: 1.5,
              status: 'over',
            ),
          ],
        ),
      );

      await LiveHarness.pump(tester, backend: backend, route: Routes.budgets);

      expect(find.text('Over budget'), findsWidgets);
      expect(find.textContaining('50,000'), findsWidgets);
    });

    testWidgets('an account with no budgets invites one', (tester) async {
      final backend = backendWith(wireBudgetBoard());

      await LiveHarness.pump(tester, backend: backend, route: Routes.budgets);

      expect(find.byType(EmptyState), findsWidgets);
    });

    testWidgets('an unreachable server leaves a retry', (tester) async {
      final backend = FakeBackend.unreachable();

      await LiveHarness.pump(tester, backend: backend, route: Routes.budgets);

      expect(find.byType(ErrorState), findsWidgets);
    });

    testWidgets('and the retry works', (tester) async {
      final backend = FakeBackend.unreachable()
        ..endpoint('budgets/summary', aBoard())
        ..endpoint('budgets', aBoard())
        ..page(wirePage(results: const []));

      await LiveHarness.pump(tester, backend: backend, route: Routes.budgets);
      backend.recover();

      await tester.tap(find.text('Try again').first);
      await tester.pumpAndSettle();

      expect(find.text('Food'), findsWidgets);
    });

    testWidgets('moving to the previous month asks for it', (tester) async {
      final backend = backendWith(aBoard());

      await LiveHarness.pump(tester, backend: backend, route: Routes.budgets);
      await tester.tap(find.byTooltip('Previous month'));
      await tester.pumpAndSettle();

      expect(
        backend.requestsTo('budgets/summary').map(
          (r) => r.url.queryParameters['month'],
        ),
        contains('2026-10'),
      );
    });
  });

  group('creating a budget', () {
    testWidgets('posts it and shows it', (tester) async {
      final backend = FakeBackend()
        ..endpoint('budgets/summary', wireBudgetBoard())
        ..endpoint('budgets', wireBudgetBoard())
        ..page(wirePage(results: const []))
        ..write(wireBudget(id: 9, amount: 250000), status: 201);

      await LiveHarness.pump(tester, backend: backend, route: Routes.budgetNew);

      await tester.enterText(find.byType(TextField).first, '250000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food').first);
      await tester.pumpAndSettle();

      backend
        ..endpoint(
          'budgets/summary',
          wireBudgetBoard(results: [wireBudget(id: 9, amount: 250000)]),
        )
        ..endpoint(
          'budgets',
          wireBudgetBoard(results: [wireBudget(id: 9, amount: 250000)]),
        );

      await tester.tap(find.text('Create budget'));
      await tester.pumpAndSettle();

      final posted = backend.requests.firstWhere((r) => r.method == 'POST');
      expect(posted.url.path, '/api/v1/budgets/');
      expect(backend.lastWriteBody['amount_minor'], 250000);
      expect(backend.lastWriteBody['category'], 'food');
    });

    testWidgets('a refused save keeps the form and says why', (tester) async {
      final backend = FakeBackend()
        ..endpoint('budgets/summary', wireBudgetBoard())
        ..endpoint('budgets', wireBudgetBoard())
        ..page(wirePage(results: const []))
        ..write({
          'category': ['There is already a Food budget for 2026-11.'],
        }, status: 400);

      await LiveHarness.pump(tester, backend: backend, route: Routes.budgetNew);

      await tester.enterText(find.byType(TextField).first, '250000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create budget'));
      await tester.pumpAndSettle();

      expect(find.text('Create budget'), findsOneWidget);
      expect(
        find.textContaining('already a Food budget'),
        findsWidgets,
      );
    });
  });

  group('the dashboard card', () {
    testWidgets('shows the budget the server measured', (tester) async {
      final backend = FakeBackend()
        ..endpoint(
          'dashboard/summary',
          wireReport(
            totals: wireTotals(income: 2150000, expense: 668000, count: 10),
            recent: const [],
          ),
        )
        ..endpoint('reports/summary', wireReport())
        ..endpoint(
          'budgets/summary',
          aBoard(
            overall: wireBudget(
              id: 9,
              type: 'overall',
              amount: 800000,
              spent: 668000,
              status: 'approaching',
            ),
          ),
        )
        ..endpoint('budgets', aBoard())
        ..page(wirePage(results: const []));

      await LiveHarness.pump(tester, backend: backend, route: Routes.home);
      await LiveHarness.scrollToEnd(tester);

      expect(find.textContaining('800,000'), findsWidgets);
      // The card no longer says the limit is kept on the phone, because
      // it is not: the server stores it and measures against it.
      expect(
        find.text('Kept on this phone, not in your account yet.'),
        findsOneWidget,
      );
    });
  });
}

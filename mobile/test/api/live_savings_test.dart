import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_backend.dart';
import 'live_harness.dart';

/// The Goals screens, driven by a server.
void main() {
  Map<String, Object?> aBoard({
    List<Map<String, Object?>>? active,
    List<Map<String, Object?>>? completed,
  }) => wireSavingsBoard(
    active: active ??
        [
          wireGoal(
            id: 1,
            name: 'Emergency fund',
            target: 2000000,
            saved: 850000,
            withdrawn: 50000,
            movementCount: 5,
            lastMovementOn: '2026-11-25',
          ),
          wireGoal(
            id: 2,
            name: 'New laptop',
            target: 1500000,
            saved: 300000,
            movementCount: 2,
          ),
        ],
    completed: completed,
    totalSaved: 1150000,
    totalTarget: 3500000,
  );

  /// Goals share a shell with the transaction list, so a screen that
  /// shows them needs both described.
  FakeBackend backendWith(Map<String, Object?> board) => FakeBackend()
    ..endpoint('savings-goals/summary', board)
    ..endpoint('savings-goals', board)
    ..page(wirePage(results: const []));

  group('the goals screen', () {
    testWidgets('shows the goals the server measured', (tester) async {
      final backend = backendWith(aBoard());

      await LiveHarness.pump(tester, backend: backend, route: Routes.goals);

      expect(find.text('Emergency fund'), findsWidgets);
      expect(find.text('New laptop'), findsWidgets);
      expect(find.textContaining('850,000'), findsWidgets);
    });

    testWidgets('the headline is the server total', (tester) async {
      final backend = backendWith(aBoard());

      await LiveHarness.pump(tester, backend: backend, route: Routes.goals);

      expect(find.text('Set aside'), findsOneWidget);
      expect(find.textContaining('1,150,000'), findsWidgets);
    });

    testWidgets('keeps the order the server sent', (tester) async {
      final backend = backendWith(
        aBoard(
          active: [
            wireGoal(id: 1, name: 'Near', target: 100000, saved: 90000),
            wireGoal(id: 2, name: 'Far', target: 1000000, saved: 50000),
          ],
        ),
      );

      await LiveHarness.pump(tester, backend: backend, route: Routes.goals);

      final near = tester.getTopLeft(find.text('Near').first);
      final far = tester.getTopLeft(find.text('Far').first);
      expect(near.dy, lessThan(far.dy));
    });

    testWidgets('a finished goal is shown as reached', (tester) async {
      final backend = backendWith(
        aBoard(
          completed: [
            wireGoal(
              id: 3,
              name: 'School fees',
              target: 900000,
              saved: 900000,
              movementCount: 3,
              completedOn: '2026-08-08',
            ),
          ],
        ),
      );

      await LiveHarness.pump(tester, backend: backend, route: Routes.goals);
      await LiveHarness.scrollToEnd(tester);

      expect(find.text('Reached'), findsOneWidget);
      expect(find.text('School fees'), findsWidgets);
    });

    testWidgets('an account with no goals invites one', (tester) async {
      final backend = backendWith(wireSavingsBoard());

      await LiveHarness.pump(tester, backend: backend, route: Routes.goals);

      expect(find.byType(EmptyState), findsWidgets);
      expect(find.text('Create goal'), findsWidgets);
    });

    testWidgets('an unreachable server leaves a retry', (tester) async {
      final backend = FakeBackend.unreachable();

      await LiveHarness.pump(tester, backend: backend, route: Routes.goals);

      expect(find.byType(ErrorState), findsWidgets);
    });

    testWidgets('and the retry works', (tester) async {
      final backend = FakeBackend.unreachable()
        ..endpoint('savings-goals/summary', aBoard())
        ..endpoint('savings-goals', aBoard())
        ..page(wirePage(results: const []));

      await LiveHarness.pump(tester, backend: backend, route: Routes.goals);
      backend.recover();

      await tester.tap(find.text('Try again').first);
      await tester.pumpAndSettle();

      expect(find.text('Emergency fund'), findsWidgets);
    });
  });

  group('one goal', () {
    testWidgets('opens with its figures and its history', (tester) async {
      // No generic `savings-goals` route here: the detail path would
      // match it, and the board would answer a question about one goal.
      final backend = FakeBackend()
        ..endpoint('savings-goals/summary', aBoard())
        ..page(wirePage(results: const []))
        ..detail(
          wireGoal(
            id: 1,
            name: 'Emergency fund',
            target: 2000000,
            saved: 850000,
            withdrawn: 50000,
            movementCount: 5,
          ),
        )
        ..endpoint(
          'savings-goals/1/movements',
          wireMovementPage(
            results: [
              wireMovement(id: 5, date: '2026-11-25', note: 'Payday'),
              wireMovement(
                id: 3,
                date: '2026-09-14',
                type: 'withdrawal',
                amount: 50000,
                note: 'Hospital deposit',
              ),
            ],
          ),
        );

      await LiveHarness.pump(
        tester,
        backend: backend,
        route: Routes.goalDetail('1'),
      );

      expect(find.textContaining('850,000'), findsWidgets);
      await LiveHarness.scrollToEnd(tester);
      expect(find.text('Payday'), findsWidgets);
      expect(find.text('Hospital deposit'), findsWidgets);
    });

    testWidgets('a goal that is gone says so rather than blanking', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..endpoint('savings-goals/summary', aBoard())
        ..page(wirePage(results: const []));

      await LiveHarness.pump(
        tester,
        backend: backend,
        route: Routes.goalDetail('404'),
      );

      expect(find.text('That goal is gone'), findsOneWidget);
    });
  });

  group('creating a goal', () {
    testWidgets('posts it and comes back', (tester) async {
      final backend = FakeBackend()
        ..endpoint('savings-goals/summary', wireSavingsBoard())
        ..endpoint('savings-goals', wireSavingsBoard())
        ..page(wirePage(results: const []))
        ..write(wireGoal(id: 9, name: 'New phone', target: 450000), status: 201);

      await LiveHarness.pump(tester, backend: backend, route: Routes.goalNew);

      await tester.enterText(find.byType(TextField).first, 'New phone');
      await tester.enterText(find.byType(TextField).at(1), '450000');
      await tester.pumpAndSettle();

      backend
        ..endpoint(
          'savings-goals/summary',
          wireSavingsBoard(
            active: [wireGoal(id: 9, name: 'New phone', target: 450000)],
          ),
        )
        ..endpoint(
          'savings-goals',
          wireSavingsBoard(
            active: [wireGoal(id: 9, name: 'New phone', target: 450000)],
          ),
        );

      await tester.tap(find.text('Create goal').last);
      await tester.pumpAndSettle();

      final posted = backend.requests.firstWhere((r) => r.method == 'POST');
      expect(posted.url.path, '/api/v1/savings-goals/');
      expect(backend.lastWriteBody['name'], 'New phone');
      expect(backend.lastWriteBody['target_minor'], 450000);
    });

    testWidgets('a refused save keeps the form and says why', (tester) async {
      final backend = FakeBackend()
        ..endpoint('savings-goals/summary', wireSavingsBoard())
        ..endpoint('savings-goals', wireSavingsBoard())
        ..page(wirePage(results: const []))
        ..write({
          'name': ['You already have a goal called "New phone".'],
        }, status: 400);

      await LiveHarness.pump(tester, backend: backend, route: Routes.goalNew);

      await tester.enterText(find.byType(TextField).first, 'New phone');
      await tester.enterText(find.byType(TextField).at(1), '450000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create goal').last);
      await tester.pumpAndSettle();

      expect(find.text('Create goal'), findsWidgets);
      expect(find.textContaining('already have a goal'), findsWidgets);
    });
  });

  group('moving money', () {
    FakeBackend backendForGoal() => FakeBackend()
      ..endpoint('savings-goals/summary', wireSavingsBoard())
      ..page(wirePage(results: const []))
      ..detail(
        wireGoal(id: 1, name: 'Emergency fund', target: 2000000, saved: 850000),
      )
      ..endpoint('savings-goals/1/movements', wireMovementPage());

    testWidgets('a contribution posts to the contributions endpoint', (
      tester,
    ) async {
      final backend = backendForGoal()
        ..write(
          wireMovementResult(
            movement: wireMovement(id: 6, amount: 100000),
            goal: wireGoal(id: 1, target: 2000000, saved: 950000),
          ),
          status: 201,
        );

      await LiveHarness.pump(
        tester,
        backend: backend,
        route: Routes.goalContribute('1'),
      );

      await tester.enterText(find.byType(TextField).first, '100000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to goal'));
      await tester.pumpAndSettle();

      expect(
        backend.lastWrite.url.path,
        '/api/v1/savings-goals/1/contributions/',
      );
      expect(backend.lastWriteBody['amount_minor'], 100000);
    });

    testWidgets('a withdrawal posts to the withdrawals endpoint', (
      tester,
    ) async {
      final backend = backendForGoal()
        ..write(
          wireMovementResult(
            movement: wireMovement(id: 7, type: 'withdrawal', amount: 50000),
            goal: wireGoal(id: 1, target: 2000000, saved: 800000),
          ),
          status: 201,
        );

      await LiveHarness.pump(
        tester,
        backend: backend,
        route: Routes.goalWithdraw('1'),
      );

      await tester.enterText(find.byType(TextField).first, '50000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take out'));
      await tester.pumpAndSettle();

      expect(
        backend.lastWrite.url.path,
        '/api/v1/savings-goals/1/withdrawals/',
      );
      expect(backend.lastWriteBody['amount_minor'], 50000);
    });

    testWidgets('the form refuses more than the goal holds', (tester) async {
      final backend = backendForGoal();

      await LiveHarness.pump(
        tester,
        backend: backend,
        route: Routes.goalWithdraw('1'),
      );

      await tester.enterText(find.byType(TextField).first, '9000000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take out'));
      await tester.pumpAndSettle();

      // Caught before it leaves the device, with the same sentence the
      // server would have sent back.
      expect(find.textContaining('more than this goal holds'), findsWidgets);
      expect(backend.requests.where((r) => r.method == 'POST'), isEmpty);
    });

    testWidgets('a server refusal is shown rather than swallowed', (
      tester,
    ) async {
      final backend = backendForGoal()
        ..write({
          'amount_minor': ['That is more than this goal holds.'],
        }, status: 400);

      await LiveHarness.pump(
        tester,
        backend: backend,
        route: Routes.goalContribute('1'),
      );

      await tester.enterText(find.byType(TextField).first, '100000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to goal'));
      await tester.pumpAndSettle();

      // The server's own sentence, not a generic one wrapped around
      // it: the server knows which field was wrong and says so, and it
      // answers in the language the request asked for.
      expect(
        find.textContaining('more than this goal holds'),
        findsWidgets,
      );
    });
  });

  group('the dashboard card', () {
    testWidgets('shows the savings the server measured', (tester) async {
      final backend = FakeBackend()
        ..endpoint(
          'dashboard/summary',
          wireReport(
            totals: wireTotals(income: 2150000, expense: 668000, count: 10),
            recent: const [],
          ),
        )
        ..endpoint('reports/summary', wireReport())
        ..endpoint('budgets/summary', wireBudgetBoard())
        ..endpoint('budgets', wireBudgetBoard())
        ..endpoint('savings-goals/summary', aBoard())
        ..endpoint('savings-goals', aBoard())
        ..page(wirePage(results: const []));

      await LiveHarness.pump(tester, backend: backend, route: Routes.home);
      await LiveHarness.scrollToEnd(tester);

      expect(find.text('Savings goals'), findsWidgets);
      expect(find.textContaining('1,150,000'), findsWidgets);
      // The card no longer says the goals are kept on the phone,
      // because they are not: the server holds them and measures them.
      expect(
        find.text('Kept on this phone, not in your account yet.'),
        findsNothing,
      );
    });
  });
}

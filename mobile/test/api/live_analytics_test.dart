import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/router/routes.dart';

import 'fake_backend.dart';
import 'live_harness.dart';

/// The dashboard and the reports, driven by a server.
///
/// The screens are the approved ones; what these check is that the
/// figures on them are the server's, that the app asks for the right
/// window, and that the two sections with no backend behind them say so.
void main() {
  Map<String, Object?> novemberReport({
    List<Map<String, Object?>>? recent,
    List<Map<String, Object?>>? points,
  }) => wireReport(
    totals: wireTotals(income: 2150000, expense: 637000, count: 10),
    points: points ??
        [
          wirePoint(from: '2026-11-01', to: '2026-11-05', income: 2150000, expense: 100000),
          wirePoint(from: '2026-11-06', to: '2026-11-10', income: 0, expense: 537000),
          wirePoint(from: '2026-11-11', to: '2026-11-15'),
        ],
    categories: [
      wireSlice(category: 'housing', label: 'Housing', amount: 450000, share: 0.71, rank: 1),
      wireSlice(category: 'food', label: 'Food', amount: 187000, share: 0.29, rank: 2, count: 4),
    ],
    recent: recent,
  );

  group('the dashboard', () {
    testWidgets('shows the figures the server computed', (tester) async {
      final backend = FakeBackend()
        ..endpoint('dashboard/summary', novemberReport(recent: const []))
        // The budget card derives its spending from the reporting
        // repository, which is another request on a connected build.
        ..endpoint('reports/summary', novemberReport());

      await LiveHarness.pump(tester, backend: backend, route: Routes.home);

      expect(find.textContaining('2,150,000'), findsWidgets);
      expect(find.textContaining('637,000'), findsWidgets);
      expect(find.textContaining('1,513,000'), findsWidgets);
    });

    testWidgets('asks for this month, on the device clock', (tester) async {
      final backend = FakeBackend()
        ..endpoint('dashboard/summary', novemberReport(recent: const []))
        // The budget card derives its spending from the reporting
        // repository, which is another request on a connected build.
        ..endpoint('reports/summary', novemberReport());

      await LiveHarness.pump(tester, backend: backend, route: Routes.home);

      final params =
          backend.requestsTo('dashboard/summary').first.url.queryParameters;
      expect(params['period'], 'month');
      expect(params['today'], '2026-11-26');
    });

    testWidgets('switching to the year asks the server again', (tester) async {
      final backend = FakeBackend()
        ..endpoint('dashboard/summary', novemberReport(recent: const []))
        // The budget card derives its spending from the reporting
        // repository, which is another request on a connected build.
        ..endpoint('reports/summary', novemberReport());

      await LiveHarness.pump(tester, backend: backend, route: Routes.home);
      await tester.tap(find.text('This year'));
      await tester.pumpAndSettle();

      expect(
        backend.requestsTo('dashboard/summary').map(
          (r) => r.url.queryParameters['period'],
        ),
        contains('year'),
      );
    });

    testWidgets('shows the recent activity the server sent', (tester) async {
      final backend = FakeBackend()
        ..endpoint(
          'dashboard/summary',
          novemberReport(
            recent: [
              wireTransaction(id: 1, description: 'Lunch at Mamboz', date: '2026-11-26'),
            ],
          ),
        )
        ..endpoint('reports/summary', novemberReport());

      await LiveHarness.pump(tester, backend: backend, route: Routes.home);

      expect(find.text('Lunch at Mamboz'), findsOneWidget);
    });

    testWidgets('no longer claims anything is kept on the phone', (
      tester,
    ) async {
      // The note was there for a real trap: spending measured from the
      // server beside a limit stored on the device looks exactly like a
      // real budget. Both cards are now served, so the note would be
      // the fiction instead.
      final backend = FakeBackend()
        ..endpoint('dashboard/summary', novemberReport(recent: const []))
        // The budget card derives its spending from the reporting
        // repository, which is another request on a connected build.
        ..endpoint('reports/summary', novemberReport());

      await LiveHarness.pump(tester, backend: backend, route: Routes.home);

      expect(
        find.text('Kept on this phone, not in your account yet.'),
        findsNothing,
      );
    });

    testWidgets('an unreachable server leaves a retry, not a blank', (
      tester,
    ) async {
      final backend = FakeBackend.unreachable();

      await LiveHarness.pump(tester, backend: backend, route: Routes.home);

      expect(find.byType(ErrorState), findsOneWidget);
      // The heading says what failed, the sentence says why. Neither
      // says "ApiUnreachable", which is what the screen used to print.
      expect(find.text('We could not load your overview'), findsOneWidget);
      expect(find.textContaining('could not reach LifePilot'), findsOneWidget);
    });

    testWidgets('and the retry works', (tester) async {
      final backend = FakeBackend.unreachable()
        ..endpoint('dashboard/summary', novemberReport(recent: const []))
        ..endpoint('reports/summary', novemberReport());

      await LiveHarness.pump(tester, backend: backend, route: Routes.home);
      backend.recover();

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(find.textContaining('1,513,000'), findsWidgets);
    });

    testWidgets('an expired sign-in says so here too', (tester) async {
      final backend = FakeBackend()
        ..endpoint(
          'dashboard/summary',
          {'detail': 'Invalid or expired Google token.'},
          status: 401,
        )
        ..endpoint('reports/summary', novemberReport());

      await LiveHarness.pump(tester, backend: backend, route: Routes.home);

      expect(find.textContaining('session has expired'), findsOneWidget);
    });

    testWidgets('an account with nothing in it is not an error', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..endpoint(
          'dashboard/summary',
          wireReport(
            totals: wireTotals(),
            categories: const [],
            points: const [],
            recent: const [],
          ),
        )
        ..endpoint('reports/summary', wireReport(totals: wireTotals()));

      await LiveHarness.pump(tester, backend: backend, route: Routes.home);

      expect(find.byType(ErrorState), findsNothing);
    });
  });

  group('the reports screen', () {
    testWidgets('shows the totals and the breakdown from the server', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..endpoint('reports/summary', novemberReport());

      await LiveHarness.pump(tester, backend: backend, route: Routes.reports);

      expect(find.textContaining('2,150,000'), findsWidgets);
      expect(find.text('Housing'), findsWidgets);

      // The second slice is below the fold on a phone.
      await LiveHarness.scrollToEnd(tester);
      expect(find.text('Food'), findsWidgets);
    });

    testWidgets('asks for a month by default', (tester) async {
      final backend = FakeBackend()
        ..endpoint('reports/summary', novemberReport());

      await LiveHarness.pump(tester, backend: backend, route: Routes.reports);

      final params =
          backend.requestsTo('reports/summary').first.url.queryParameters;
      expect(params['period'], 'month');
      expect(params['anchor'], isNotNull);
    });

    testWidgets('choosing a different period asks for that one', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..endpoint('reports/summary', novemberReport());

      await LiveHarness.pump(tester, backend: backend, route: Routes.reports);
      await tester.tap(find.text('Week'));
      await tester.pumpAndSettle();

      expect(
        backend.requestsTo('reports/summary').map(
          (r) => r.url.queryParameters['period'],
        ),
        contains('week'),
      );
    });

    testWidgets('the year view asks for a year', (tester) async {
      final backend = FakeBackend()
        ..endpoint('reports/summary', novemberReport());

      await LiveHarness.pump(tester, backend: backend, route: Routes.reports);
      await tester.tap(find.text('Year'));
      await tester.pumpAndSettle();

      expect(
        backend.requestsTo('reports/summary').map(
          (r) => r.url.queryParameters['period'],
        ),
        contains('year'),
      );
    });

    testWidgets('a period with nothing in it says so rather than erroring', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..endpoint(
          'reports/summary',
          wireReport(
            totals: wireTotals(),
            categories: const [],
            points: const [],
          ),
        );

      await LiveHarness.pump(tester, backend: backend, route: Routes.reports);

      expect(find.byType(ErrorState), findsNothing);
      expect(find.byType(EmptyState), findsWidgets);
    });

    testWidgets('an unreachable server offers a retry', (tester) async {
      final backend = FakeBackend.unreachable();

      await LiveHarness.pump(tester, backend: backend, route: Routes.reports);

      expect(find.byType(ErrorState), findsOneWidget);
    });

    testWidgets('the figures are the server sums, not a local recount', (
      tester,
    ) async {
      // The screen draws whatever arrives. If the client were adding up
      // its own rows, a deliberately odd total like this would not
      // survive.
      final backend = FakeBackend()
        ..endpoint(
          'reports/summary',
          wireReport(
            totals: wireTotals(income: 777777, expense: 111111, count: 3),
            categories: const [],
            points: const [],
          ),
        );

      await LiveHarness.pump(tester, backend: backend, route: Routes.reports);

      expect(find.textContaining('777,777'), findsWidgets);
      expect(find.textContaining('666,666'), findsWidgets);
    });
  });
}

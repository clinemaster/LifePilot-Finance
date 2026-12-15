import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_backend.dart';
import 'live_harness.dart';

/// The transactions screen, driven by a server instead of a mock.
///
/// These go through the real app: the real router, the real provider that
/// chooses a repository, the real HTTP client. What is fake is the socket.
void main() {
  group('the list', () {
    testWidgets('shows what the server sent', (tester) async {
      final backend = FakeBackend()
        ..page(wirePage(results: [
          wireTransaction(
            id: 1,
            description: 'Lunch at Mamboz',
            date: '2026-11-26',
          ),
          wireTransaction(
            id: 2,
            description: 'Daladala to town',
            category: 'transport',
            categoryLabel: 'Transport',
            amountMinor: -1500,
            date: '2026-11-25',
          ),
        ]));

      await LiveHarness.pump(tester, backend: backend);

      expect(find.text('Lunch at Mamboz'), findsOneWidget);
      expect(find.text('Daladala to town'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Yesterday'), findsOneWidget);
    });

    testWidgets('shows the totals the server computed', (tester) async {
      final backend = FakeBackend()
        ..page(wirePage(totals: [
          {
            'currency': 'TZS',
            'currency_digits': 0,
            'income_minor': 1900000,
            'expense_minor': 83500,
            'net_minor': 1816500,
            'count': 12,
          },
        ]));

      await LiveHarness.pump(tester, backend: backend);

      // The strip abbreviates, and in whole shillings: TZS has no subunit,
      // so there is no ".00" anywhere in it.
      expect(find.textContaining('1.9M'), findsWidgets);
      expect(find.textContaining('.00'), findsNothing);
    });

    testWidgets('asks the server, rather than reading anything local', (
      tester,
    ) async {
      final backend = FakeBackend()..page(wirePage());

      await LiveHarness.pump(tester, backend: backend);

      expect(backend.requests, isNotEmpty);
      expect(backend.listRequests.first.url.path, '/api/v1/transactions/');
    });

    testWidgets('an empty account says so', (tester) async {
      final backend = FakeBackend()
        ..page(wirePage(results: [], count: 0, totalCount: 0, totals: []));

      await LiveHarness.pump(tester, backend: backend);

      expect(find.text('No transactions yet'), findsOneWidget);
    });

    testWidgets('a search with no matches is a different state', (
      tester,
    ) async {
      // The records exist; the question was too narrow. Different words,
      // and a different way out.
      final backend = FakeBackend()..page(wirePage());

      await LiveHarness.pump(tester, backend: backend);

      backend.page(wirePage(results: [], count: 0, totalCount: 40, totals: []));
      await tester.enterText(find.byType(TextField).first, 'yachts');
      await tester.pumpAndSettle();

      expect(find.text('Nothing matches'), findsOneWidget);
      expect(find.text('No transactions yet'), findsNothing);
    });
  });

  group('when the server cannot be reached', () {
    testWidgets('the screen says so and offers a retry', (tester) async {
      final backend = FakeBackend.unreachable();

      await LiveHarness.pump(tester, backend: backend);

      expect(find.byType(ErrorState), findsOneWidget);
      // The translated sentence, not the `ApiFailure` default: this
      // asserted the default until Phase 19's audit found that the
      // transactions list was the one screen still reading it, through
      // a `messageFor` helper that had no language.
      expect(
        find.textContaining('We could not reach LifePilot'),
        findsOneWidget,
      );
    });

    testWidgets('retrying asks again and recovers', (tester) async {
      final backend = FakeBackend.unreachable()
        ..page(wirePage(results: [wireTransaction(description: 'Recovered')]));

      await LiveHarness.pump(tester, backend: backend);
      expect(find.byType(ErrorState), findsOneWidget);

      backend.recover();
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(find.text('Recovered'), findsOneWidget);
    });

    testWidgets('an expired sign-in says what to do about it', (tester) async {
      final backend = FakeBackend()
        ..listFails({'detail': 'Invalid or expired Google token.'}, status: 401);

      await LiveHarness.pump(tester, backend: backend);

      expect(find.textContaining('session has expired'), findsOneWidget);
    });

    testWidgets('a server error does not show the status code', (
      tester,
    ) async {
      final backend = FakeBackend()..listFails({'detail': 'boom'});

      await LiveHarness.pump(tester, backend: backend);

      expect(find.textContaining('500'), findsNothing);
      expect(find.textContaining('went wrong on the server'), findsOneWidget);
    });
  });

  group('paging', () {
    List<Map<String, Object?>> rows(int from, int to) => [
      for (var i = from; i <= to; i++)
        wireTransaction(
          id: i,
          description: 'Record $i',
          date: '2026-11-${(i % 28 + 1).toString().padLeft(2, '0')}',
        ),
    ];

    FakeBackend twoPages() => FakeBackend()
      ..page(wirePage(results: rows(1, 12), count: 24, nextOffset: 12))
      ..page(wirePage(results: rows(13, 24), count: 24), offset: 12);

    testWidgets('asks for the next page at the bottom of the list', (
      tester,
    ) async {
      final backend = twoPages();

      await LiveHarness.pump(tester, backend: backend);
      expect(find.text('Record 20'), findsNothing);

      await LiveHarness.scrollToEnd(tester);

      expect(
        backend.listRequests.map((r) => r.url.queryParameters['offset']),
        contains('12'),
      );
    });

    testWidgets('appends rather than replacing', (tester) async {
      final backend = twoPages();

      await LiveHarness.pump(tester, backend: backend);
      // The first reaches the bottom and asks; the second scrolls onto
      // the rows that arrived.
      await LiveHarness.scrollToEnd(tester);
      await LiveHarness.scrollToEnd(tester);

      // The second page is on screen and the first has not been thrown
      // away — scrolling back up still finds it.
      expect(find.text('Record 24'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, 4000));
      await tester.pumpAndSettle();
      expect(find.text('Record 1'), findsOneWidget);
    });

    testWidgets('stops asking once the server says there is no more', (
      tester,
    ) async {
      final backend = twoPages();

      await LiveHarness.pump(tester, backend: backend);
      await LiveHarness.scrollToEnd(tester);
      final afterSecondPage = backend.requests.length;

      await LiveHarness.scrollToEnd(tester);

      expect(backend.requests.length, afterSecondPage);
    });

    testWidgets('a page that fails leaves the rows on screen', (tester) async {
      // Blanking a list somebody is reading because the *next* page
      // failed would be a far worse failure than the one that happened.
      final backend = twoPages();

      await LiveHarness.pump(tester, backend: backend);
      backend.breakConnection();
      await LiveHarness.scrollToEnd(tester);

      expect(find.text('Record 12'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('and can be asked for again', (tester) async {
      final backend = twoPages();

      final harness = await LiveHarness.pump(tester, backend: backend);
      backend.breakConnection();
      await LiveHarness.scrollToEnd(tester);
      expect(find.text('Try again'), findsOneWidget);

      backend.recover();
      // Driven through the controller rather than by tapping the footer:
      // the button is at the bottom of a list this test has just
      // scrolled, and where it lands on screen is not what is being
      // tested. What is, is that asking again after a failure works.
      await harness.container
          .read(transactionListProvider.notifier)
          .loadMore();
      await tester.pumpAndSettle();

      expect(find.text('Try again'), findsNothing);
      expect(
        backend.listRequests
            .where((r) => r.url.queryParameters['offset'] == '12')
            .length,
        2,
      );
    });
  });

  group('writing', () {
    testWidgets('a new transaction is posted and the list refreshed', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..page(wirePage(results: [], count: 0, totalCount: 0, totals: []))
        ..write(wireTransaction(id: 9, description: 'Chai'), status: 201);

      await LiveHarness.pump(tester, backend: backend);

      // Release 2 Phase G: the empty state's action opens the microphone,
      // so the form is one more tap away -- the voice screen's own
      // keyboard fallback. These three tests are about what reaches the
      // wire from the form, so they go to the form the way a person who
      // wants to type now does.
      await tester.tap(find.text('Add your first one'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enter transaction manually'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '2500');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food'));
      await tester.pumpAndSettle();

      backend.page(
        wirePage(results: [wireTransaction(id: 9, description: 'Chai')]),
      );
      await tester.tap(find.text('Save transaction'));
      await tester.pumpAndSettle();

      final posted = backend.requests.firstWhere((r) => r.method == 'POST');
      expect(posted.url.path, '/api/v1/transactions/');
      expect(find.text('Chai'), findsOneWidget);
    });

    testWidgets('the amount is sent as a magnitude with a type', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..page(wirePage(results: [], count: 0, totalCount: 0, totals: []))
        ..write(wireTransaction(id: 9), status: 201);

      await LiveHarness.pump(tester, backend: backend);

      // Release 2 Phase G: the empty state's action opens the microphone,
      // so the form is one more tap away -- the voice screen's own
      // keyboard fallback. These three tests are about what reaches the
      // wire from the form, so they go to the form the way a person who
      // wants to type now does.
      await tester.tap(find.text('Add your first one'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enter transaction manually'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '2500');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save transaction'));
      await tester.pumpAndSettle();

      // 2,500 whole shillings, not 250000 cents: TZS has no subunit.
      expect(backend.lastWriteBody['amount_minor'], 2500);
      expect(backend.lastWriteBody['type'], 'expense');
      expect(backend.lastWriteBody['currency'], 'TZS');
      expect(backend.lastWriteBody['idempotency_key'], isNotNull);
    });

    testWidgets('a rejected save keeps the form and says why', (tester) async {
      final backend = FakeBackend()
        ..page(wirePage(results: [], count: 0, totalCount: 0, totals: []))
        ..write({
          'amount_minor': ['Amount must be greater than zero.'],
        }, status: 400);

      await LiveHarness.pump(tester, backend: backend);

      // Release 2 Phase G: the empty state's action opens the microphone,
      // so the form is one more tap away -- the voice screen's own
      // keyboard fallback. These three tests are about what reaches the
      // wire from the form, so they go to the form the way a person who
      // wants to type now does.
      await tester.tap(find.text('Add your first one'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enter transaction manually'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '2500');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save transaction'));
      await tester.pumpAndSettle();

      // Still on the form, with the message where the user typed.
      expect(find.text('Amount must be greater than zero.'), findsWidgets);
      expect(find.text('Save transaction'), findsOneWidget);
    });
  });
}

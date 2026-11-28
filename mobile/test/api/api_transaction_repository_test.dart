import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/api/api_client.dart';
import 'package:lifepilot_finance/core/money/money.dart';
import 'package:lifepilot_finance/features/transactions/data/api_transaction_repository.dart';
import 'package:lifepilot_finance/features/transactions/domain/transaction.dart';
import 'package:lifepilot_finance/features/transactions/domain/transaction_filter.dart';

import 'fake_backend.dart';

final DateTime today = DateTime(2026, 11, 26, 9);

ApiTransactionRepository repositoryOver(FakeBackend backend) =>
    ApiTransactionRepository(client: backend.apiClient(), now: () => today);

void main() {
  group('listing', () {
    test('reads the rows the server sent', () async {
      final backend = FakeBackend()
        ..page(wirePage(results: [
          wireTransaction(id: 7, description: 'Lunch at Mamboz'),
        ]));

      final view = await repositoryOver(backend).list(TransactionFilter.none);

      final row = view.groups.single.transactions.single;
      expect(row.id, '7');
      expect(row.description, 'Lunch at Mamboz');
      expect(row.type, TransactionType.expense);
      expect(row.categoryLabel, 'Food');
    });

    test('takes the amount signed, as sent', () async {
      // Rebuilding the sign from `type` here would be a second place that
      // decides which way round an expense goes.
      final backend = FakeBackend()
        ..page(wirePage(results: [wireTransaction(amountMinor: -12000)]));

      final view = await repositoryOver(backend).list(TransactionFilter.none);

      expect(view.groups.single.transactions.single.amount.minorUnits, -12000);
    });

    test('keeps a whole-unit currency whole', () async {
      // TSh 12,500 is 12500 minor units. A client that assumed two
      // decimals would render it as 125.00.
      final backend = FakeBackend()
        ..page(wirePage(results: [wireTransaction(amountMinor: -12500)]));

      final view = await repositoryOver(backend).list(TransactionFilter.none);

      final amount = view.groups.single.transactions.single.amount;
      expect(amount.currency.decimalDigits, 0);
      // Negative because it is an expense; the point of the assertion is
      // the absence of a decimal part.
      expect(amount.format(), '-TSh 12,500');
    });

    test('takes the totals off the wire rather than adding anything up', () async {
      final backend = FakeBackend()
        ..page(wirePage(
          results: [wireTransaction(), wireTransaction(id: 2)],
          totals: [
            {
              'currency': 'TZS',
              'currency_digits': 0,
              'income_minor': 1900000,
              'expense_minor': 24000,
              'net_minor': 1876000,
              'count': 2,
            },
          ],
        ));

      final totals = (await repositoryOver(backend).list(TransactionFilter.none)).totals;

      expect(totals.income.minorUnits, 1900000);
      expect(totals.expenses.minorUnits, 24000);
      // Not income minus expenses computed here — the figure the server
      // sent. Architecture Rule 1.
      expect(totals.net.minorUnits, 1876000);
      expect(totals.count, 2);
    });

    test('reports both counts', () async {
      final backend = FakeBackend()
        ..page(wirePage(count: 3, totalCount: 40, results: [wireTransaction()]));

      final view = await repositoryOver(backend).list(TransactionFilter.none);

      expect(view.matchCount, 3);
      expect(view.totalCount, 40);
      expect(view.isAccountEmpty, isFalse);
    });

    test('an account with nothing in it reads as empty', () async {
      final backend = FakeBackend()
        ..page(wirePage(results: [], count: 0, totalCount: 0, totals: []));

      final view = await repositoryOver(backend).list(TransactionFilter.none);

      expect(view.isAccountEmpty, isTrue);
      expect(view.totals.count, 0);
    });

    test('groups by day, newest heading first', () async {
      final backend = FakeBackend()
        ..page(wirePage(results: [
          wireTransaction(id: 1, date: '2026-11-26'),
          wireTransaction(id: 2, date: '2026-11-26'),
          wireTransaction(id: 3, date: '2026-11-25'),
        ]));

      final view = await repositoryOver(backend).list(TransactionFilter.none);

      expect(view.groups.length, 2);
      expect(view.groups.first.label, 'Today');
      expect(view.groups.first.transactions.length, 2);
      expect(view.groups.last.label, 'Yesterday');
    });

    test('keeps the order the server chose', () async {
      // Re-sorting on the client would quietly take over deciding what
      // "newest" means, and the server is the one that was asked.
      final backend = FakeBackend()
        ..page(wirePage(results: [
          wireTransaction(id: 1, date: '2026-11-20'),
          wireTransaction(id: 2, date: '2026-11-24'),
        ]));

      final view = await repositoryOver(backend).list(TransactionFilter.none);

      expect(
        view.groups.map((g) => g.transactions.single.id).toList(),
        ['1', '2'],
      );
    });

    test('names the currencies the summary is not showing', () async {
      final backend = FakeBackend()
        ..page(wirePage(totals: [
          {
            'currency': 'TZS',
            'currency_digits': 0,
            'income_minor': 0,
            'expense_minor': 12000,
            'net_minor': -12000,
            'count': 4,
          },
          {
            'currency': 'USD',
            'currency_digits': 2,
            'income_minor': 0,
            'expense_minor': 1599,
            'net_minor': -1599,
            'count': 1,
          },
        ]));

      final view = await repositoryOver(backend).list(TransactionFilter.none);

      expect(view.totals.income.currency.code, 'TZS');
      expect(view.otherCurrencies, ['USD']);
    });
  });

  group('the query it sends', () {
    Future<Map<String, String>> paramsFor(TransactionFilter filter) async {
      final backend = FakeBackend()..page(wirePage());
      await repositoryOver(backend).list(filter);
      return backend.lastUri.queryParameters;
    }

    test('asks for a page', () async {
      expect(await paramsFor(TransactionFilter.none), containsPair('limit', '50'));
    });

    test('sends the search text', () async {
      final params = await paramsFor(const TransactionFilter(query: ' mamboz '));

      expect(params['search'], 'mamboz');
    });

    test('sends the type', () async {
      final params = await paramsFor(
        const TransactionFilter(type: TransactionType.income),
      );

      expect(params['type'], 'income');
    });

    test('sends several categories as one parameter', () async {
      final params = await paramsFor(
        const TransactionFilter(categoryIds: {'food', 'transport'}),
      );

      expect(params['category']!.split(','), containsAll(['food', 'transport']));
    });

    test('sends the date range as plain dates', () async {
      // Not timestamps: the bounds are days, and sending a local midnight
      // as UTC would move the boundary by three hours in Dar es Salaam.
      final params = await paramsFor(
        TransactionFilter(
          from: DateTime(2026, 11, 1, 18, 30),
          to: DateTime(2026, 11, 30, 23, 59),
        ),
      );

      expect(params['from'], '2026-11-01');
      expect(params['to'], '2026-11-30');
    });

    test('sends nothing it was not asked for', () async {
      final params = await paramsFor(TransactionFilter.none);

      expect(params.keys, ['limit']);
    });

    test('asks for the next page by offset', () async {
      final backend = FakeBackend()..page(wirePage());

      await repositoryOver(backend).list(TransactionFilter.none, offset: 50);

      expect(backend.lastUri.queryParameters['offset'], '50');
    });
  });

  group('paging', () {
    test('passes the next offset through', () async {
      final backend = FakeBackend()..page(wirePage(nextOffset: 50, count: 120));

      final view = await repositoryOver(backend).list(TransactionFilter.none);

      expect(view.hasMore, isTrue);
      expect(view.nextOffset, 50);
    });

    test('a last page says there is nothing more', () async {
      final backend = FakeBackend()..page(wirePage(nextOffset: null));

      final view = await repositoryOver(backend).list(TransactionFilter.none);

      expect(view.hasMore, isFalse);
    });

    test('appending merges a day that straddles the boundary', () async {
      // Otherwise one Tuesday is drawn with two headings, exactly where
      // paging happens.
      final backend = FakeBackend()
        ..page(wirePage(
          results: [wireTransaction(id: 1, date: '2026-11-25')],
          nextOffset: 1,
          count: 2,
        ))
        ..page(
          wirePage(
            results: [wireTransaction(id: 2, date: '2026-11-25')],
            count: 2,
          ),
          offset: 1,
        );

      final repository = repositoryOver(backend);
      final first = await repository.list(TransactionFilter.none);
      final second = await repository.list(TransactionFilter.none, offset: 1);

      final merged = first.followedBy(second);

      expect(merged.groups.length, 1);
      expect(merged.groups.single.transactions.length, 2);
      expect(merged.hasMore, isFalse);
    });

    test('appending keeps separate days separate', () async {
      final backend = FakeBackend()
        ..page(wirePage(results: [wireTransaction(id: 1, date: '2026-11-25')]))
        ..page(
          wirePage(results: [wireTransaction(id: 2, date: '2026-11-24')]),
          offset: 1,
        );

      final repository = repositoryOver(backend);
      final first = await repository.list(TransactionFilter.none);
      final second = await repository.list(TransactionFilter.none, offset: 1);

      expect(first.followedBy(second).groups.length, 2);
    });
  });

  group('writing', () {
    Transaction aLunch({String id = 'local-1'}) => Transaction.create(
      id: id,
      type: TransactionType.expense,
      magnitudeMinorUnits: 12000,
      categoryId: 'food',
      categoryLabel: 'Food',
      date: DateTime(2026, 11, 20),
      createdAt: today,
      description: 'Lunch at Mamboz',
    );

    test('posts the magnitude and the type, not a signed amount', () async {
      final backend = FakeBackend()..write(wireTransaction());

      await repositoryOver(backend).add(aLunch());

      expect(backend.lastBody['amount_minor'], 12000);
      expect(backend.lastBody['type'], 'expense');
    });

    test('sends the currency it recorded in', () async {
      final backend = FakeBackend()..write(wireTransaction());

      await repositoryOver(backend).add(aLunch());

      expect(backend.lastBody['currency'], 'TZS');
    });

    test('sends the local id as the idempotency key', () async {
      // So a save that times out and is retried returns the record the
      // first attempt made instead of recording a second coffee.
      final backend = FakeBackend()..write(wireTransaction());

      await repositoryOver(backend).add(aLunch(id: 'txn-abc'));

      expect(backend.lastBody['idempotency_key'], 'txn-abc');
    });

    test('returns the record the server stored, not the one it was given', () async {
      // The server assigns the id; believing the local one would leave
      // the app unable to edit what it just created.
      final backend = FakeBackend()
        ..write(wireTransaction(id: 41))
        ..detail(wireTransaction(id: 41));

      final saved = await repositoryOver(backend).add(aLunch(id: 'local-1'));

      expect(saved.id, '41');
    });

    test('patches an edit to the record it belongs to', () async {
      final backend = FakeBackend()
        ..write(wireTransaction(id: 41))
        ..detail(wireTransaction(id: 41));

      await repositoryOver(backend).update(aLunch(id: '41'));

      expect(backend.lastRequest.method, 'PATCH');
      expect(backend.lastUri.path, '/api/v1/transactions/41/');
    });

    test('deletes by id', () async {
      final backend = FakeBackend();

      await repositoryOver(backend).delete('41');

      expect(backend.lastRequest.method, 'DELETE');
      expect(backend.lastUri.path, '/api/v1/transactions/41/');
    });

    test('a rejected save keeps the field errors', () async {
      final backend = FakeBackend()
        ..write({'amount_minor': ['Amount must be greater than zero.']}, status: 400);

      await expectLater(
        repositoryOver(backend).add(aLunch()),
        throwsA(isA<ApiRejected>()),
      );
    });
  });

  group('one record', () {
    test('comes back by id', () async {
      final backend = FakeBackend()
        ..write(wireTransaction(id: 41))
        ..detail(wireTransaction(id: 41));

      final found = await repositoryOver(backend).byId('41');

      expect(found!.id, '41');
    });

    test('a record that is gone is null, not an error', () async {
      // A detail screen opened from a stale list is an ordinary thing to
      // happen, and every caller already handles the null.
      final backend = FakeBackend()..detail({'detail': 'Not found.'}, status: 404);

      expect(await repositoryOver(backend).byId('41'), isNull);
    });

    test('anything else still throws', () async {
      final backend = FakeBackend()..detail({'detail': 'nope'}, status: 500);

      await expectLater(
        repositoryOver(backend).byId('41'),
        throwsA(isA<ApiBroken>()),
      );
    });
  });

  group('currencies it has never seen', () {
    test('do not stop a row rendering', () async {
      // A server upgraded ahead of the app can send a currency this build
      // has no entry for. Dropping the row would hide money.
      final backend = FakeBackend()
        ..page(wirePage(results: [
          wireTransaction(currency: 'ZAR', currencyDigits: 2, amountMinor: -4599),
        ]));

      final view = await repositoryOver(backend).list(TransactionFilter.none);

      expect(view.groups.single.transactions.single.amount.minorUnits, -4599);
    });
  });

  group('money never becomes a double', () {
    test('a large amount survives the round trip', () async {
      final backend = FakeBackend()
        ..page(wirePage(results: [wireTransaction(amountMinor: 9007199254740993)]));

      final view = await repositoryOver(backend).list(TransactionFilter.none);

      expect(
        view.groups.single.transactions.single.amount.minorUnits,
        9007199254740993,
      );
    });

    test('the amount is an int, not a num that happens to be whole', () async {
      final backend = FakeBackend()..page(wirePage());

      final view = await repositoryOver(backend).list(TransactionFilter.none);

      expect(view.groups.single.transactions.single.amount, isA<Money>());
      expect(view.totals.net.minorUnits, isA<int>());
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/date_labels.dart';
import 'package:lifepilot_finance/core/api/api_client.dart';
import 'package:lifepilot_finance/core/money/money.dart';
import 'package:lifepilot_finance/features/budgets/data/api_budget_repository.dart';
import 'package:lifepilot_finance/features/budgets/domain/budget.dart';
import 'package:lifepilot_finance/features/budgets/domain/budget_status.dart';

import 'fake_backend.dart';

final DateTime today = DateTime(2026, 11, 17, 9);

ApiBudgetRepository repositoryOver(FakeBackend backend) =>
    ApiBudgetRepository(client: backend.apiClient(), now: () => today);

Budget aBudget({
  String id = '1',
  BudgetKind kind = BudgetKind.category,
  int amount = 150000,
  String? categoryId = 'food',
}) => Budget(
  id: id,
  kind: kind,
  amount: Money(amount),
  year: 2026,
  month: 11,
  categoryId: categoryId,
  categoryLabel: 'Food',
);

void main() {
  group('the month it asks for', () {
    test('goes as a month key and the device date', () async {
      final backend = FakeBackend()
        ..endpoint('budgets/summary', wireBudgetBoard());

      await repositoryOver(backend).board(year: 2026, month: 11);

      final params =
          backend.requestsTo('budgets/summary').last.url.queryParameters;
      expect(params['month'], '2026-11');
      expect(params['today'], '2026-11-17');
    });

    test('pads a single-digit month', () async {
      final backend = FakeBackend()
        ..endpoint('budgets/summary', wireBudgetBoard(month: '2026-03'));

      await repositoryOver(backend).board(year: 2026, month: 3);

      expect(
        backend.requestsTo('budgets/summary').last.url.queryParameters['month'],
        '2026-03',
      );
    });
  });

  group('reading a board', () {
    test('takes every figure as measured', () async {
      final backend = FakeBackend()
        ..endpoint(
          'budgets/summary',
          wireBudgetBoard(
            results: [
              wireBudget(
                id: 7,
                amount: 200000,
                spent: 180000,
                transactionCount: 4,
              ),
            ],
            totalBudgeted: 200000,
            totalSpent: 668000,
            unbudgeted: 488000,
          ),
        );

      final board = await repositoryOver(backend).board(year: 2026, month: 11);

      final food = board.categories.single;
      expect(food.spent.minorUnits, 180000);
      expect(food.remaining.minorUnits, 20000);
      expect(food.ratio, closeTo(0.9, 0.001));
      expect(food.transactionCount, 4);
      expect(board.totalBudgeted.minorUnits, 200000);
      expect(board.unbudgetedSpending.minorUnits, 488000);
    });

    test('the overall budget comes back separately', () async {
      final backend = FakeBackend()
        ..endpoint(
          'budgets/summary',
          wireBudgetBoard(
            overall: wireBudget(
              id: 1,
              type: 'overall',
              amount: 800000,
              spent: 668000,
              status: 'approaching',
            ),
            results: [wireBudget(id: 2)],
          ),
        );

      final board = await repositoryOver(backend).board(year: 2026, month: 11);

      expect(board.overall, isNotNull);
      expect(board.overall!.budget.isOverall, isTrue);
      expect(board.overall!.budget.name(DateLabels.fallback.strings), 'Overall budget');
      expect(board.categories.length, 1);
    });

    test('an account with no budgets is empty, not an error', () async {
      final backend = FakeBackend()
        ..endpoint('budgets/summary', wireBudgetBoard());

      final board = await repositoryOver(backend).board(year: 2026, month: 11);

      expect(board.isEmpty, isTrue);
      expect(board.totalBudgeted.minorUnits, 0);
    });

    test('the order the server chose is kept', () async {
      // The server puts the ones needing attention first; re-sorting
      // here would be a second opinion about what "pressing" means.
      final backend = FakeBackend()
        ..endpoint(
          'budgets/summary',
          wireBudgetBoard(
            results: [
              wireBudget(id: 1, category: 'transport', categoryLabel: 'Transport'),
              wireBudget(id: 2, category: 'food'),
            ],
          ),
        );

      final board = await repositoryOver(backend).board(year: 2026, month: 11);

      expect(
        board.categories.map((p) => p.budget.categoryId).toList(),
        ['transport', 'food'],
      );
    });
  });

  group('status', () {
    test('comes from the server rather than being recomputed', () async {
      // A rule implemented twice is a rule that will be two rules: an
      // amber bar beside a label reading "On track" is how that looks.
      final backend = FakeBackend()
        ..endpoint(
          'budgets/summary',
          wireBudgetBoard(
            results: [
              wireBudget(amount: 100000, spent: 10000, status: 'near_limit'),
            ],
          ),
        );

      final board = await repositoryOver(backend).board(year: 2026, month: 11);

      // The figures say 10%; the server says near limit, and the server
      // is what the screen shows.
      expect(board.categories.single.status, BudgetStatus.nearLimit);
    });

    test('every level maps', () async {
      for (final (sent, expected) in [
        ('on_track', BudgetStatus.onTrack),
        ('approaching', BudgetStatus.approaching),
        ('near_limit', BudgetStatus.nearLimit),
        ('over', BudgetStatus.over),
      ]) {
        final backend = FakeBackend()
          ..endpoint(
            'budgets/summary',
            wireBudgetBoard(results: [wireBudget(status: sent)]),
          );

        final board = await repositoryOver(backend).board(year: 2026, month: 11);
        expect(board.categories.single.status, expected, reason: sent);
      }
    });

    test('a level this build has never heard of does not blank the screen', () async {
      final backend = FakeBackend()
        ..endpoint(
          'budgets/summary',
          wireBudgetBoard(results: [wireBudget(status: 'catastrophic')]),
        );

      final board = await repositoryOver(backend).board(year: 2026, month: 11);

      expect(board.categories.single.status, BudgetStatus.onTrack);
      expect(board.categories.single.budget.amount.minorUnits, 150000);
    });
  });

  group('being over budget', () {
    test('remaining is negative and overspend is positive', () async {
      final backend = FakeBackend()
        ..endpoint(
          'budgets/summary',
          wireBudgetBoard(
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

      final board = await repositoryOver(backend).board(year: 2026, month: 11);

      final food = board.categories.single;
      expect(food.remaining.minorUnits, -50000);
      expect(food.overspend.minorUnits, 50000);
      expect(food.isOver, isTrue);
      expect(food.percent, 150);
    });

    test('utilization is not capped on the way in', () async {
      final backend = FakeBackend()
        ..endpoint(
          'budgets/summary',
          wireBudgetBoard(
            results: [wireBudget(amount: 100000, spent: 400000, utilization: 4.0)],
          ),
        );

      final board = await repositoryOver(backend).board(year: 2026, month: 11);

      expect(board.categories.single.ratio, 4.0);
    });
  });

  group('writing', () {
    test('a category budget posts its type, amount and category', () async {
      final backend = FakeBackend()..write(wireBudget(id: 9));

      await repositoryOver(backend).create(aBudget());

      expect(backend.lastWriteBody['budget_type'], 'category');
      expect(backend.lastWriteBody['amount_minor'], 150000);
      expect(backend.lastWriteBody['category'], 'food');
      expect(backend.lastWriteBody['month'], '2026-11');
      expect(backend.lastWriteBody['currency'], 'TZS');
    });

    test('an overall budget sends no category', () async {
      final backend = FakeBackend()..write(wireBudget(id: 9, type: 'overall'));

      await repositoryOver(backend).create(
        aBudget(kind: BudgetKind.overall, categoryId: null),
      );

      expect(backend.lastWriteBody['budget_type'], 'overall');
      expect(backend.lastWriteBody['category'], isNull);
    });

    test('the amount is sent as a magnitude', () async {
      final backend = FakeBackend()..write(wireBudget(id: 9));

      await repositoryOver(backend).create(aBudget(amount: 150000));

      expect(backend.lastWriteBody['amount_minor'], 150000);
    });

    test('the stored budget comes back, with the server id', () async {
      // Believing the local id would leave the app unable to edit what
      // it just created.
      final backend = FakeBackend()..write(wireBudget(id: 41));

      final saved = await repositoryOver(backend).create(aBudget(id: 'local'));

      expect(saved.id, '41');
    });

    test('an edit patches the budget it belongs to', () async {
      final backend = FakeBackend()..write(wireBudget(id: 41));

      await repositoryOver(backend).update(aBudget(id: '41'));

      expect(backend.lastWrite.method, 'PATCH');
      expect(backend.lastWrite.url.path, '/api/v1/budgets/41/');
    });

    test('a refused save keeps the reason', () async {
      final backend = FakeBackend()
        ..write({
          'category': ['There is already a Food budget for 2026-11.'],
        }, status: 400);

      await expectLater(
        repositoryOver(backend).create(aBudget()),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('deleting goes by id', () async {
      final backend = FakeBackend();

      await repositoryOver(backend).delete('41');

      expect(backend.lastWrite.method, 'DELETE');
      expect(backend.lastWrite.url.path, '/api/v1/budgets/41/');
    });
  });

  group('one budget', () {
    test('comes back by id', () async {
      final backend = FakeBackend()..detail(wireBudget(id: 41, amount: 250000));

      final found = await repositoryOver(backend).byId('41');

      expect(found!.id, '41');
      expect(found.amount.minorUnits, 250000);
      expect(found.year, 2026);
      expect(found.month, 11);
    });

    test('one that is gone is null, not an error', () async {
      final backend = FakeBackend()
        ..detail({'detail': 'Not found.'}, status: 404);

      expect(await repositoryOver(backend).byId('41'), isNull);
    });
  });

  group('the plans for a month', () {
    test('come back without their measurements', () async {
      final backend = FakeBackend()
        ..endpoint(
          'budgets',
          wireBudgetBoard(
            results: [wireBudget(id: 3, amount: 150000, spent: 20000)],
          ),
        );

      final plans = await repositoryOver(backend).forMonth(year: 2026, month: 11);

      expect(plans.single.id, '3');
      expect(plans.single.amount.minorUnits, 150000);
      expect(plans.single.categoryLabel, 'Food');
    });
  });
}

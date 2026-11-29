import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/money/money.dart';
import 'package:lifepilot_finance/features/savings/data/api_savings_repository.dart';
import 'package:lifepilot_finance/features/savings/domain/goal_movement.dart';
import 'package:lifepilot_finance/features/savings/domain/savings_goal.dart';

import 'fake_backend.dart';

/// The contract between the Goals screens and the server: figures out,
/// measurements in, and no arithmetic on either side of the line.
final DateTime today = DateTime(2026, 11, 29, 9);

ApiSavingsRepository repositoryOver(FakeBackend backend) =>
    ApiSavingsRepository(client: backend.apiClient(), now: () => today);

SavingsGoal aGoal({
  String id = '1',
  String name = 'Emergency fund',
  int target = 2000000,
  DateTime? targetDate,
  String icon = 'savings',
  String description = '',
}) => SavingsGoal(
  id: id,
  name: name,
  target: Money(target),
  createdAt: DateTime(2026, 6, 12),
  iconKey: icon,
  targetDate: targetDate,
  description: description,
);

void main() {
  group('reading the board', () {
    test('takes every figure as measured', () async {
      final backend = FakeBackend()
        ..endpoint(
          'savings-goals/summary',
          wireSavingsBoard(
            active: [
              wireGoal(
                id: 1,
                name: 'Emergency fund',
                target: 2000000,
                saved: 850000,
                withdrawn: 50000,
                movementCount: 5,
                lastMovementOn: '2026-11-25',
              ),
            ],
            totalSaved: 850000,
            totalTarget: 2000000,
          ),
        );

      final board = await repositoryOver(backend).board();

      final goal = board.active.single;
      expect(goal.goal.name, 'Emergency fund');
      expect(goal.saved.minorUnits, 850000);
      expect(goal.remaining.minorUnits, 1150000);
      expect(goal.contributed.minorUnits, 900000);
      expect(goal.withdrawn.minorUnits, 50000);
      expect(goal.movementCount, 5);
      expect(goal.ratio, closeTo(0.425, 0.0001));
      expect(board.totalSaved.minorUnits, 850000);
      expect(board.totalTarget.minorUnits, 2000000);
    });

    test('keeps the order the server sent', () async {
      final backend = FakeBackend()
        ..endpoint(
          'savings-goals/summary',
          wireSavingsBoard(
            active: [
              wireGoal(id: 1, name: 'Near', target: 100000, saved: 90000),
              wireGoal(id: 2, name: 'Middle', target: 200000, saved: 100000),
              wireGoal(id: 3, name: 'Far', target: 1000000, saved: 100000),
            ],
          ),
        );

      final board = await repositoryOver(backend).board();

      // Re-sorting here would be a second opinion about which goal
      // matters most, and the server already decided.
      expect(
        board.active.map((p) => p.goal.name),
        ['Near', 'Middle', 'Far'],
      );
    });

    test('separates the finished ones', () async {
      final backend = FakeBackend()
        ..endpoint(
          'savings-goals/summary',
          wireSavingsBoard(
            active: [wireGoal(id: 1, target: 200000, saved: 50000)],
            completed: [
              wireGoal(id: 2, name: 'School fees', target: 100000, saved: 100000),
            ],
          ),
        );

      final board = await repositoryOver(backend).board();

      expect(board.active, hasLength(1));
      expect(board.completed.single.goal.name, 'School fees');
      expect(board.completed.single.isComplete, isTrue);
    });

    test('an account with no goals comes back empty, not zeroed', () async {
      final backend = FakeBackend()
        ..endpoint('savings-goals/summary', wireSavingsBoard());

      final board = await repositoryOver(backend).board();

      expect(board.isEmpty, isTrue);
      expect(board.activeCount, 0);
    });

    test('over-saving is taken as sent, uncapped', () async {
      final backend = FakeBackend()
        ..endpoint(
          'savings-goals/summary',
          wireSavingsBoard(
            active: [
              wireGoal(
                target: 100000,
                saved: 150000,
                remaining: 0,
                progress: 1.5,
                isComplete: false,
              ),
            ],
          ),
        );

      final goal = (await repositoryOver(backend).board()).active.single;

      expect(goal.ratio, 1.5);
      expect(goal.percent, 150);
      // The bar stops at full; the figure behind it does not.
      expect(goal.barValue, 1);
      // Never a misleading negative target.
      expect(goal.remaining.minorUnits, 0);
    });

    test('completion is the server verdict, not a comparison here', () async {
      final backend = FakeBackend()
        ..endpoint(
          'savings-goals/summary',
          wireSavingsBoard(
            // Saved past the target, yet flagged active. A repository
            // that re-derived completion would disagree with the
            // server; this one reports what it was told.
            active: [
              wireGoal(target: 100000, saved: 120000, isComplete: false),
            ],
          ),
        );

      expect(
        (await repositoryOver(backend).board()).active.single.isComplete,
        isFalse,
      );
    });

    test('it sends the device date', () async {
      final backend = FakeBackend()
        ..endpoint('savings-goals/summary', wireSavingsBoard());

      await repositoryOver(backend).board();

      expect(
        backend
            .requestsTo('savings-goals/summary')
            .last
            .url
            .queryParameters['today'],
        '2026-11-29',
      );
    });
  });

  group('reading one goal', () {
    test('comes back measured', () async {
      final backend = FakeBackend()
        ..detail(wireGoal(id: 7, name: 'New laptop', target: 1500000, saved: 300000));

      final progress = await repositoryOver(backend).progressFor('7');

      expect(progress!.goal.name, 'New laptop');
      expect(progress.saved.minorUnits, 300000);
      expect(progress.remaining.minorUnits, 1200000);
    });

    test('a goal that is gone is null, not a crash', () async {
      final backend = FakeBackend();

      expect(await repositoryOver(backend).progressFor('404'), isNull);
      expect(await repositoryOver(backend).byId('404'), isNull);
    });

    test('a target date and a picture survive the trip', () async {
      final backend = FakeBackend()
        ..detail(
          wireGoal(
            targetDate: '2027-03-31',
            icon: 'travel',
            description: 'Four days, off season',
          ),
        );

      final goal = await repositoryOver(backend).byId('1');

      expect(goal!.targetDate, DateTime(2027, 3, 31));
      expect(goal.iconKey, 'travel');
      expect(goal.description, 'Four days, off season');
    });

    test('a picture this build does not know falls back', () async {
      final backend = FakeBackend()..detail(wireGoal(icon: 'spaceship'));

      // A server that grows a ninth picture should not blank a card.
      expect((await repositoryOver(backend).byId('1'))!.iconKey, 'savings');
    });

    test('a goal with no date keeps none', () async {
      final backend = FakeBackend()..detail(wireGoal());

      expect((await repositoryOver(backend).byId('1'))!.targetDate, isNull);
    });
  });

  group('the history', () {
    test('arrives as the server ordered it', () async {
      final backend = FakeBackend()
        ..endpoint(
          'savings-goals/1/movements',
          wireMovementPage(
            results: [
              wireMovement(id: 3, date: '2026-11-25', note: 'Payday'),
              wireMovement(
                id: 2,
                date: '2026-09-14',
                type: 'withdrawal',
                amount: 50000,
                note: 'Hospital deposit',
              ),
              wireMovement(id: 1, date: '2026-06-28', amount: 300000),
            ],
          ),
        );

      final rows = await repositoryOver(backend).movements('1');

      expect(rows.map((m) => m.id), ['3', '2', '1']);
      expect(rows[1].kind, MovementKind.withdrawal);
      // A magnitude, with the direction in the kind.
      expect(rows[1].amount.minorUnits, 50000);
      expect(rows[1].description, 'Hospital deposit');
    });

    test('an empty history is an empty list', () async {
      final backend = FakeBackend()
        ..endpoint('savings-goals/1/movements', wireMovementPage());

      expect(await repositoryOver(backend).movements('1'), isEmpty);
    });
  });

  group('writing a goal', () {
    test('a create posts what the form holds', () async {
      final backend = FakeBackend()..write(wireGoal(id: 9), status: 201);

      await repositoryOver(backend).create(
        aGoal(name: 'Trip to Zanzibar', target: 600000, icon: 'travel'),
      );

      final posted = backend.requests.firstWhere((r) => r.method == 'POST');
      expect(posted.url.path, '/api/v1/savings-goals/');
      expect(backend.lastWriteBody['name'], 'Trip to Zanzibar');
      expect(backend.lastWriteBody['target_minor'], 600000);
      expect(backend.lastWriteBody['icon'], 'travel');
      expect(backend.lastWriteBody['currency'], 'TZS');
    });

    test('an opening amount goes with it', () async {
      final backend = FakeBackend()
        ..write(wireGoal(id: 9, saved: 200000, movementCount: 1), status: 201);

      await repositoryOver(backend).create(aGoal(), initialMinorUnits: 200000);

      expect(backend.lastWriteBody['initial_minor'], 200000);
    });

    test('no opening amount sends no field at all', () async {
      final backend = FakeBackend()..write(wireGoal(id: 9), status: 201);

      await repositoryOver(backend).create(aGoal());

      expect(backend.lastWriteBody.containsKey('initial_minor'), isFalse);
    });

    test('the server assigns the id', () async {
      final backend = FakeBackend()..write(wireGoal(id: 42), status: 201);

      final saved = await repositoryOver(backend).create(aGoal(id: 'local-1'));

      expect(saved.id, '42');
    });

    test('an edit patches the goal', () async {
      final backend = FakeBackend()..write(wireGoal(id: 3, name: 'Rainy day'));

      await repositoryOver(
        backend,
      ).update(aGoal(id: '3', name: 'Rainy day'));

      final sent = backend.lastWrite;
      expect(sent.method, 'PATCH');
      expect(sent.url.path, '/api/v1/savings-goals/3/');
      expect(backend.lastWriteBody['name'], 'Rainy day');
    });

    test('clearing a date sends an explicit null', () async {
      final backend = FakeBackend()..write(wireGoal(id: 3));

      await repositoryOver(backend).update(aGoal(id: '3'));

      // An absent key means "leave it"; a null means "there is no date
      // any more". The difference has to survive the wire.
      expect(backend.lastWriteBody.containsKey('target_date'), isTrue);
      expect(backend.lastWriteBody['target_date'], isNull);
    });

    test('a date goes as a plain day', () async {
      final backend = FakeBackend()..write(wireGoal(id: 3));

      await repositoryOver(
        backend,
      ).update(aGoal(id: '3', targetDate: DateTime(2027, 3, 31, 14, 30)));

      expect(backend.lastWriteBody['target_date'], '2027-03-31');
    });

    test('a delete goes to the goal', () async {
      final backend = FakeBackend();

      await repositoryOver(backend).delete('5');

      expect(backend.lastWrite.method, 'DELETE');
      expect(backend.lastWrite.url.path, '/api/v1/savings-goals/5/');
    });
  });

  group('moving money', () {
    GoalMovement aMovement({
      MovementKind kind = MovementKind.contribution,
      int amount = 150000,
      String note = '',
    }) => GoalMovement(
      id: 'local-1',
      goalId: '4',
      kind: kind,
      amount: Money(amount),
      date: DateTime(2026, 11, 25),
      recordedAt: today,
      description: note,
    );

    test('a contribution posts to its own endpoint', () async {
      final backend = FakeBackend()
        ..write(wireMovementResult(), status: 201);

      await repositoryOver(backend).addMovement(aMovement(note: 'Payday'));

      final posted = backend.lastWrite;
      expect(posted.url.path, '/api/v1/savings-goals/4/contributions/');
      expect(backend.lastWriteBody['amount_minor'], 150000);
      expect(backend.lastWriteBody['date'], '2026-11-25');
      expect(backend.lastWriteBody['note'], 'Payday');
    });

    test('a withdrawal posts to the other one', () async {
      final backend = FakeBackend()
        ..write(
          wireMovementResult(
            movement: wireMovement(type: 'withdrawal', amount: 50000),
          ),
          status: 201,
        );

      await repositoryOver(
        backend,
      ).addMovement(aMovement(kind: MovementKind.withdrawal, amount: 50000));

      // Two endpoints, not a direction in the body: a mistyped field
      // must not be able to turn one into the other.
      expect(
        backend.lastWrite.url.path,
        '/api/v1/savings-goals/4/withdrawals/',
      );
      expect(backend.lastWriteBody['amount_minor'], 50000);
    });

    test('the recorded movement comes back with the server id', () async {
      final backend = FakeBackend()
        ..write(
          wireMovementResult(movement: wireMovement(id: 77, goalId: 4)),
          status: 201,
        );

      final saved = await repositoryOver(backend).addMovement(aMovement());

      expect(saved.id, '77');
      expect(saved.goalId, '4');
      expect(saved.kind, MovementKind.contribution);
    });
  });

  group('failures', () {
    test('an unreachable server throws rather than inventing a board', () async {
      final backend = FakeBackend.unreachable();

      expect(repositoryOver(backend).board(), throwsA(isA<Exception>()));
    });

    test('a refused withdrawal surfaces the message', () async {
      final backend = FakeBackend()
        ..write({
          'amount_minor': ['That is more than this goal holds.'],
        }, status: 400);

      await expectLater(
        repositoryOver(backend).addMovement(
          GoalMovement(
            id: 'local-1',
            goalId: '4',
            kind: MovementKind.withdrawal,
            amount: const Money(999999),
            date: DateTime(2026, 11, 25),
            recordedAt: today,
          ),
        ),
        throwsA(
          predicate(
            (e) => '$e'.contains('more than this goal holds'),
            'carries the reason the user can act on',
          ),
        ),
      );
    });
  });
}

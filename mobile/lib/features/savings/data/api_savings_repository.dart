import '../../../core/api/api_client.dart';
import '../../../core/money/money.dart';
import '../domain/goal_movement.dart';
import '../domain/goal_progress.dart';
import '../domain/savings_goal.dart';
import '../domain/savings_repository.dart';

/// Savings goals, from the server.
///
/// ## What arrives measured
///
/// Saved, remaining, the share of the target reached, whether a goal is
/// finished, how much has ever gone in and how much has come back out —
/// all off the wire. A goal stores no balance anywhere: it is the sum of
/// its movements, measured on every read, which is why the figure on a
/// card and the history behind it cannot disagree.
///
/// Architecture Rule 1 holds here with no exemption. Unlike the mock,
/// which plays the server and is allowed to add up, this class does no
/// arithmetic on money at all — not even negating a figure, because that
/// is still a second opinion about what the number is.
///
/// ## Movements are not transactions
///
/// A contribution goes to `/savings-goals/{id}/contributions/` and
/// nowhere near the ledger. Setting money aside is not spending it, so
/// it cannot show up as an expense, move the month's net, or fill a
/// budget bar — and a withdrawal is not income for the same reason.
///
/// ## A goal balance is not a bank balance
///
/// Nothing here knows where the money physically is. "Saved" means what
/// the user says they have put aside toward this, and no label in this
/// feature suggests otherwise.
class ApiSavingsRepository implements SavingsRepository {
  ApiSavingsRepository({required this.client, required this.now});

  final ApiClient client;
  final DateTime Function() now;

  static const String _path = '/savings-goals/';

  // -------------------------------------------------------------- reading

  @override
  Future<SavingsBoard> board() async {
    final body = await client.get('${_path}summary/', query: _today());

    final currency = _currencyFor('${body['currency']}');

    return SavingsBoard(
      // Already ordered by the server — closest to done first, and
      // most recently finished first. Re-sorting here would be a
      // second opinion about which goal matters most.
      active: _progressList(body['active'], currency),
      completed: _progressList(body['completed'], currency),
      totalSaved: Money(_int(body['total_saved_minor']), currency: currency),
      totalTarget: Money(_int(body['total_target_minor']), currency: currency),
      ratio: _double(body['progress']),
    );
  }

  @override
  Future<GoalProgress?> progressFor(String id) async {
    try {
      final body = await client.get('$_path$id/');
      return _progressFrom(body, _currencyFor('${body['currency']}'));
    } on ApiNotFound {
      // A detail screen opened from a stale list is ordinary, and every
      // caller already handles the null.
      return null;
    }
  }

  @override
  Future<SavingsGoal?> byId(String id) async {
    try {
      final body = await client.get('$_path$id/');
      return _goalFrom(body, _currencyFor('${body['currency']}'));
    } on ApiNotFound {
      return null;
    }
  }

  @override
  Future<List<GoalMovement>> movements(String goalId) async {
    final body = await client.get('$_path$goalId/movements/');

    return [
      for (final row in (body['results'] as List<Object?>? ?? const [])
          .whereType<Map<String, dynamic>>())
        _movementFrom(row),
    ];
  }

  // -------------------------------------------------------------- writing

  @override
  Future<SavingsGoal> create(
    SavingsGoal goal, {
    int initialMinorUnits = 0,
  }) async {
    final body = await client.post(_path, {
      ..._writeBody(goal),
      // Recorded by the server as a contribution rather than stored on
      // the goal, so a goal that starts at 200,000 has the same shape
      // as one that got there by saving.
      if (initialMinorUnits > 0) 'initial_minor': initialMinorUnits,
    });

    return _goalFrom(body, _currencyFor('${body['currency']}'));
  }

  @override
  Future<SavingsGoal> update(SavingsGoal goal) async {
    final body = await client.patch('$_path${goal.id}/', _writeBody(goal));

    return _goalFrom(body, _currencyFor('${body['currency']}'));
  }

  @override
  Future<void> delete(String id) => client.delete('$_path$id/');

  @override
  Future<GoalMovement> addMovement(GoalMovement movement) async {
    // Two endpoints rather than one with a direction in the body:
    // "add money" and "take money out" are different actions to the
    // person doing them, and a mistyped field should not be able to
    // turn one into the other.
    final leg = movement.isContribution ? 'contributions' : 'withdrawals';

    final body = await client.post('$_path${movement.goalId}/$leg/', {
      'amount_minor': movement.amount.minorUnits,
      'date': _dateOnly(movement.date),
      'note': movement.description,
    });

    final recorded = body['movement'];
    return _movementFrom(
      recorded is Map<String, dynamic> ? recorded : const {},
    );
  }

  // ------------------------------------------------------------- requests

  /// The device's date, so "choose a date in the future" means the
  /// user's future rather than the server's.
  Map<String, String?> _today() => {'today': _dateOnly(now())};

  Map<String, Object?> _writeBody(SavingsGoal goal) => {
    'name': goal.name,
    'target_minor': goal.target.minorUnits,
    'currency': goal.target.currency.code,
    'icon': goal.iconKey,
    'description': goal.description,
    // Sent even when null: on an edit, an absent key means "leave it"
    // and an explicit null means "this goal no longer has a date".
    'target_date': goal.targetDate == null
        ? null
        : _dateOnly(goal.targetDate!),
  };

  static String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  // --------------------------------------------------------------- shapes

  List<GoalProgress> _progressList(Object? rows, Currency currency) => [
    for (final row in (rows as List<Object?>? ?? const [])
        .whereType<Map<String, dynamic>>())
      _progressFrom(row, currency),
  ];

  GoalProgress _progressFrom(Map<String, dynamic> row, Currency fallback) {
    final currency = _currencyFor('${row['currency']}', fallback);

    return GoalProgress(
      goal: _goalFrom(row, currency),
      saved: Money(_int(row['saved_minor']), currency: currency),
      remaining: Money(_int(row['remaining_minor']), currency: currency),
      ratio: _double(row['progress']),
      // The server's verdict, not a comparison made here. Comparing two
      // amounts is the kind of reasoning about money this layer does
      // not do, and a second implementation of "finished" is how a
      // full bar ends up beside the word "Active".
      isComplete: row['is_complete'] == true,
      contributed: Money(_int(row['contributed_minor']), currency: currency),
      withdrawn: Money(_int(row['withdrawn_minor']), currency: currency),
      movementCount: _int(row['movement_count']),
      lastMovement: _dateFrom(row['last_movement_on']),
    );
  }

  SavingsGoal _goalFrom(Map<String, dynamic> row, Currency currency) =>
      SavingsGoal(
        id: '${row['id']}',
        name: '${row['name'] ?? ''}',
        target: Money(_int(row['target_minor']), currency: currency),
        createdAt: _dateFrom(row['created_at']) ?? now(),
        iconKey: _iconFrom(row['icon']),
        targetDate: _dateFrom(row['target_date']),
        description: '${row['description'] ?? ''}',
      );

  GoalMovement _movementFrom(Map<String, dynamic> row) {
    final currency = _currencyFor('${row['currency']}');
    final date = _dateFrom(row['date']) ?? now();

    return GoalMovement(
      id: '${row['id']}',
      goalId: '${row['goal_id']}',
      kind: '${row['movement_type']}' == 'withdrawal'
          ? MovementKind.withdrawal
          : MovementKind.contribution,
      amount: Money(_int(row['amount_minor']), currency: currency),
      date: date,
      recordedAt: _dateFrom(row['created_at']) ?? date,
      description: '${row['note'] ?? ''}',
    );
  }

  /// A picture key the app knows, or the fallback.
  ///
  /// A server that grows a ninth picture should not blank a card on an
  /// older build; the goal is still the goal.
  static String _iconFrom(Object? value) {
    final key = '${value ?? ''}';
    for (final icon in GoalIcon.all) {
      if (icon.key == key) return key;
    }
    return GoalIcon.fallback;
  }

  static DateTime? _dateFrom(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value)?.toLocal();
  }

  /// The currency for [code], or [fallback] where the code is absent.
  ///
  /// The optional fallback is this file's own: a goal's movements carry no
  /// currency of their own and take the goal's. It applies to an **empty**
  /// code rather than to an unknown one — `Currency.byCode` answers an
  /// unrecognised code with itself, which since Release 2 Phase L is the
  /// honest reading. Falling back to the goal's currency there would have
  /// relabelled somebody's money.
  static Currency _currencyFor(String code, [Currency? fallback]) {
    if (code.isEmpty) return fallback ?? Currency.tzs;
    return Currency.byCode(code);
  }

  static int _int(Object? value) => switch (value) {
    final int number => number,
    final String text => int.tryParse(text) ?? 0,
    _ => 0,
  };

  static double _double(Object? value) => switch (value) {
    final double number => number,
    final int number => number.toDouble(),
    final String text => double.tryParse(text) ?? 0,
    _ => 0,
  };
}

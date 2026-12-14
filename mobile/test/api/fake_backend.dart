import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lifepilot_finance/core/api/api_client.dart';
import 'package:lifepilot_finance/core/config/api_config.dart';
import 'package:lifepilot_finance/core/storage/credential_store.dart';
import 'package:lifepilot_finance/features/onboarding/data/credential_vault.dart';

/// A server that answers whatever the test said, and records what it was
/// asked.
///
/// `MockClient` comes with `package:http`, so the fake sits at the socket
/// boundary: every request goes through the real `ApiClient` — real URL
/// building, real headers, real status handling — and only the wire is
/// simulated. A hand-written stub of `ApiClient` would pass whatever the
/// repository did.
///
/// ## Why answers are keyed, not queued
///
/// The transactions screen is not the only thing that reads transactions:
/// the dashboard and the reports repositories read the same repository, so
/// a widget test booting the whole app makes requests from screens the test
/// is not about. A queue would hand those the answers meant for the screen
/// under test, and the failure would look like a bug in the app.
///
/// So a canned answer is matched on what was asked — the path, and for a
/// list the offset — and can be returned any number of times. Where a test
/// genuinely needs the second request to behave differently from the first,
/// it says so explicitly with [breakConnection] and [recover].
class FakeBackend {
  FakeBackend({this.baseUrl = 'https://ledger.example'});

  final String baseUrl;

  /// Every request the app made, oldest first.
  final List<http.Request> requests = [];

  final Map<int, _Reply> _pages = {};
  final List<_Reply> _writes = [];
  final Map<String, _Reply> _analytics = {};
  _Reply? _detail;

  /// While true, every request fails the way an unreachable host does.
  bool _unreachable = false;

  http.Request get lastRequest => requests.last;

  Uri get lastUri => lastRequest.url;

  Map<String, Object?> get lastBody =>
      jsonDecode(lastRequest.body) as Map<String, Object?>;

  /// Every request to one of the analytics paths.
  List<http.Request> requestsTo(String path) =>
      requests.where((r) => r.url.path.contains(path)).toList();

  List<http.Request> get listRequests => requests
      .where((r) => r.method == 'GET' && r.url.path.endsWith('/transactions/'))
      .toList();

  http.Request get lastWrite => requests.lastWhere((r) => r.method != 'GET');

  /// The body of the last write. Not [lastBody]: a save is followed by the
  /// list refreshing, so the last request is a GET with no body at all.
  Map<String, Object?> get lastWriteBody =>
      jsonDecode(lastWrite.body) as Map<String, Object?>;

  /// What `GET /transactions/?offset=<offset>` answers. Repeatable.
  void page(Map<String, Object?> body, {int offset = 0}) =>
      _pages[offset] = _Reply(body: jsonEncode(body));

  /// What a list request answers instead of a page — an error, usually.
  void listFails(Object body, {int status = 500}) =>
      _pages[0] = _Reply(status: status, body: jsonEncode(body));

  /// What the next write answers. Queued: a test that writes twice means
  /// two different outcomes.
  void write(Object body, {int status = 200}) =>
      _writes.add(_Reply(status: status, body: jsonEncode(body)));

  /// What `GET /transactions/{id}/` answers.
  void detail(Object body, {int status = 200}) =>
      _detail = _Reply(status: status, body: jsonEncode(body));

  /// What one of the analytics paths answers. Keyed by the path's last
  /// two segments — "dashboard/summary", "reports/annual" — so a test
  /// says which endpoint it is describing and can describe several.
  void endpoint(String path, Object body, {int status = 200}) =>
      _analytics[path] = _Reply(status: status, body: jsonEncode(body));

  /// Everything from here on fails as if the host were unreachable.
  void breakConnection() => _unreachable = true;

  /// And everything from here on works again.
  void recover() => _unreachable = false;

  /// Convenience for a test whose first request must fail.
  static FakeBackend unreachable() => FakeBackend()..breakConnection();

  http.Client get client => MockClient((request) async {
    requests.add(request);

    if (_unreachable) throw const SocketLikeException();

    final reply = _replyFor(request);

    return http.Response(
      reply.body,
      reply.status,
      headers: {'content-type': 'application/json'},
    );
  });

  _Reply _replyFor(http.Request request) {
    final path = request.url.path;
    final isCollection = path.endsWith('/transactions/');

    if (request.method == 'DELETE') {
      // 204 and nothing, which is what every delete in this product
      // answers — **except** `DELETE /account/`, whose answer is the
      // account and the date its grace window closes (Stage 13). So a
      // described endpoint wins, and the empty 204 is the fallback.
      return _keyed(path) ?? const _Reply(status: 204, body: '');
    }

    if (request.method != 'GET') {
      if (_writes.isNotEmpty) {
        return _writes.length > 1 ? _writes.removeAt(0) : _writes.first;
      }
      // A POST or PATCH to a described endpoint answers from that
      // description. Writing a transaction is a queued outcome — the
      // test cares which save succeeded — but `POST /notifications/
      // sync/` is a read dressed as a write, and a test that has said
      // what the server holds should not also have to queue it.
      return _keyed(path) ?? const _Reply(status: 500, body: '{}');
    }

    final keyed = _keyed(path);
    if (keyed != null) return keyed;

    if (!isCollection) {
      return _detail ?? const _Reply(status: 404, body: '{"detail":"Not found."}');
    }

    final offset = int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    return _pages[offset] ?? _Reply(body: jsonEncode(wirePage(results: const [])));
  }

  /// The answer described for this path, if any.
  ///
  /// Longest match wins, so a test that describes both "budgets" and
  /// "budgets/summary" gets the specific one for the specific path
  /// rather than whichever it happened to register first.
  _Reply? _keyed(String path) {
    final matches = _analytics.keys.where(path.contains).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    return matches.isEmpty ? null : _analytics[matches.first];
  }

  ApiClient apiClient({
    String token = 'id-token-1',
    Duration timeout = const Duration(seconds: 15),
    Future<bool> Function()? reissueCredential,
  }) {
    final store = InMemoryCredentialStore();
    if (token.isNotEmpty) store.write(CredentialVault.idTokenKey, token);

    return ApiClient(
      config: ApiConfig(baseUrl: baseUrl),
      vault: CredentialVault(store),
      client: client,
      timeout: timeout,
      reissueCredential: reissueCredential,
    );
  }
}

class _Reply {
  const _Reply({this.status = 200, this.body = ''});

  final int status;
  final String body;
}

/// The decoded body of one recorded request.
///
/// [FakeBackend.lastWriteBody] answers for the most recent write, which
/// is the usual question. This one is for a test that writes twice and
/// cares about a particular one.
Map<String, Object?> jsonBody(http.Request request) =>
    jsonDecode(request.body) as Map<String, Object?>;

/// Stands in for the socket errors `dart:io` raises, which a widget test
/// cannot produce for real.
class SocketLikeException implements Exception {
  const SocketLikeException();
}

/// One transaction as the server sends it.
Map<String, Object?> wireTransaction({
  int id = 1,
  String type = 'expense',
  int amountMinor = -12000,
  String currency = 'TZS',
  int currencyDigits = 0,
  String category = 'food',
  String categoryLabel = 'Food',
  String description = 'Lunch at Mamboz',
  String date = '2026-11-20',
  String? createdAt,
}) => {
  'id': id,
  'type': type,
  'amount_minor': amountMinor,
  'currency': currency,
  'currency_digits': currencyDigits,
  'category': category,
  'category_label': categoryLabel,
  'description': description,
  'notes': '',
  'account': 'default',
  'date': date,
  'created_at': createdAt ?? '${date}T09:00:00+00:00',
  'updated_at': createdAt ?? '${date}T09:00:00+00:00',
};

/// One page as the server sends it.
Map<String, Object?> wirePage({
  List<Map<String, Object?>>? results,
  int? count,
  int? totalCount,
  int? nextOffset,
  List<Map<String, Object?>>? totals,
}) {
  final rows = results ?? [wireTransaction()];

  return {
    'count': count ?? rows.length,
    'total_count': totalCount ?? count ?? rows.length,
    'limit': 50,
    'offset': 0,
    'next_offset': nextOffset,
    'totals': totals ??
        (rows.isEmpty
            ? const <Map<String, Object?>>[]
            : [
                {
                  'currency': 'TZS',
                  'currency_digits': 0,
                  'income_minor': 0,
                  'expense_minor': 12000,
                  'net_minor': -12000,
                  'count': rows.length,
                },
              ]),
    'results': rows,
  };
}

/// A server for the client's own tests: one canned answer, whatever is
/// asked.
///
/// `FakeBackend` above knows what a transaction looks like, which is what
/// the repository tests need and what the client tests would have to work
/// around. This one knows nothing — a status, a body, and whether to fail
/// at the socket — because the client's job is exactly to deal with those
/// three things whatever the path.
class StubServer {
  StubServer({
    this.status = 200,
    this.body = '{}',
    this.throws = false,
    this.baseUrl = 'https://ledger.example',
  });

  int status;
  String body;
  bool throws;
  final String baseUrl;

  final List<http.Request> requests = [];

  http.Request get lastRequest => requests.last;

  Uri get lastUri => lastRequest.url;

  Map<String, Object?> get lastBody =>
      jsonDecode(lastRequest.body) as Map<String, Object?>;

  void answers(Object json, {int status = 200}) {
    this.status = status;
    body = jsonEncode(json);
  }

  void answersRaw(String raw, {int status = 200}) {
    this.status = status;
    body = raw;
  }

  void answersNothing({int status = 204}) {
    this.status = status;
    body = '';
  }

  void unreachable() => throws = true;

  http.Client get client => MockClient((request) async {
    requests.add(request);
    if (throws) throw const SocketLikeException();
    return http.Response(
      body,
      status,
      headers: {'content-type': 'application/json'},
    );
  });

  /// A client pointed at this stub.
  ///
  /// [reissueCredential] is what the client does about a 401. Left null by
  /// default, because most of these tests are about one request and a
  /// client that silently retried would make them describe two.
  ApiClient apiClient({
    String token = 'id-token-1',
    Duration timeout = const Duration(seconds: 15),
    Future<bool> Function()? reissueCredential,
  }) {
    final store = InMemoryCredentialStore();
    if (token.isNotEmpty) store.write(CredentialVault.idTokenKey, token);

    return ApiClient(
      config: ApiConfig(baseUrl: baseUrl),
      vault: CredentialVault(store),
      client: client,
      timeout: timeout,
      reissueCredential: reissueCredential,
    );
  }
}

/// A totals block as the server sends it.
Map<String, Object?> wireTotals({
  String currency = 'TZS',
  int income = 0,
  int expense = 0,
  int? net,
  int count = 0,
}) => {
  'currency': currency,
  'income_minor': income,
  'expense_minor': expense,
  'net_minor': net ?? income - expense,
  'count': count,
};

/// One trend column.
Map<String, Object?> wirePoint({
  required String from,
  String? to,
  int? month,
  int? income,
  int? expense,
  int? count,
}) => {
  'from': from,
  'to': to ?? from,
  'month': month,
  'income_minor': income,
  'expense_minor': expense,
  'count': count,
};

/// One category slice.
Map<String, Object?> wireSlice({
  String category = 'food',
  String label = 'Food',
  int amount = 12000,
  double share = 1.0,
  int count = 1,
  int rank = 1,
}) => {
  'category': category,
  'label': label,
  'amount_minor': amount,
  'share': share,
  'count': count,
  'rank': rank,
};

/// A period report, as `/reports/summary/` and `/dashboard/summary/` send it.
Map<String, Object?> wireReport({
  String kind = 'month',
  String from = '2026-11-01',
  String to = '2026-11-30',
  String currency = 'TZS',
  int currencyDigits = 0,
  List<String> otherCurrencies = const [],
  bool isInProgress = true,
  Map<String, Object?>? totals,
  Map<String, Object?>? previous,
  List<Map<String, Object?>>? categories,
  List<Map<String, Object?>>? points,
  Map<String, Object?>? metrics,
  List<Map<String, Object?>>? recent,
}) => {
  'period': {
    'kind': kind,
    'from': from,
    'to': to,
    'days': DateTime.parse(to).difference(DateTime.parse(from)).inDays + 1,
  },
  'currency': currency,
  'currency_digits': currencyDigits,
  'other_currencies': otherCurrencies,
  'is_in_progress': isInProgress,
  'totals': totals ?? wireTotals(income: 1900000, expense: 501500, count: 5),
  'previous': previous,
  'categories': categories ?? [wireSlice()],
  'points': points ?? [],
  'metrics': metrics ??
      {
        'transaction_count': 5,
        'daily_average_expense_minor': 16717,
        'daily_average_income_minor': 63333,
        'largest_category': 'food',
        'largest_category_share': 1.0,
      },
  'recent': ?recent,
};

/// One budget, measured, as the server sends it.
/// What `/reports/summary/` sends, which is not what the dashboard sends.
///
/// Phase 2 Stage 24's contract gate found `wireReport` standing in for
/// **two payloads**: the dashboard's, which carries `recent`, and the
/// report's, which carries `previous_period` and no `recent`. One fixture
/// could not be both. The app reads neither field, so nothing was broken
/// — and nothing was checkable either, which is the part worth fixing.
///
/// Spelled out rather than computed from `wireReport`. A fixture's whole
/// value is that somebody wrote down what the screen expects; one that
/// derives itself from another is how two payloads came to share one
/// shape in the first place, and `tests/test_app_contract.py` cannot read
/// a shape that is assembled at runtime.
Map<String, Object?> wireReportSummary({
  String kind = 'month',
  String from = '2026-11-01',
  String to = '2026-11-30',
  String currency = 'TZS',
  int currencyDigits = 0,
  List<String> otherCurrencies = const [],
  bool isInProgress = true,
  Map<String, Object?>? totals,
  Map<String, Object?>? previous,
  List<Map<String, Object?>>? categories,
  List<Map<String, Object?>>? points,
  Map<String, Object?>? metrics,
  Map<String, Object?>? previousPeriod,
}) => {
  'period': {
    'kind': kind,
    'from': from,
    'to': to,
    'days': DateTime.parse(to).difference(DateTime.parse(from)).inDays + 1,
  },
  'currency': currency,
  'currency_digits': currencyDigits,
  'other_currencies': otherCurrencies,
  'is_in_progress': isInProgress,
  'totals': totals ?? wireTotals(income: 1900000, expense: 501500, count: 5),
  'previous': previous,
  'categories': categories ?? [wireSlice()],
  'points': points ?? [],
  'metrics': metrics ??
      {
        'transaction_count': 5,
        'daily_average_expense_minor': 16717,
        'daily_average_income_minor': 63333,
        'largest_category': 'food',
        'largest_category_share': 1.0,
      },
  // The one key the dashboard does not send:
  // `periods.previous(window).as_dict()` on the server.
  'previous_period': previousPeriod ??
      const {
        'kind': 'month',
        'from': '2026-10-01',
        'to': '2026-10-31',
        'days': 31,
      },
};

Map<String, Object?> wireBudget({
  int id = 1,
  String type = 'category',
  String? category = 'food',
  String? categoryLabel = 'Food',
  int amount = 150000,
  int spent = 0,
  int? remaining,
  int overspend = 0,
  double? utilization,
  String status = 'on_track',
  String currency = 'TZS',
  int currencyDigits = 0,
  String month = '2026-11',
  int transactionCount = 0,
  bool isRecurring = false,
  String note = '',
}) => {
  'id': id,
  'budget_type': type,
  'category': type == 'overall' ? null : category,
  'category_label': type == 'overall' ? null : categoryLabel,
  'name': type == 'overall' ? 'Overall budget' : (categoryLabel ?? 'Budget'),
  'amount_minor': amount,
  'spent_minor': spent,
  'remaining_minor': remaining ?? amount - spent,
  'overspend_minor': overspend,
  'utilization': utilization ?? (amount == 0 ? 0.0 : spent / amount),
  'utilization_percent':
      ((utilization ?? (amount == 0 ? 0.0 : spent / amount)) * 100).round(),
  'status': status,
  'currency': currency,
  'currency_digits': currencyDigits,
  'period_type': 'monthly',
  'month': month,
  'period_start': '$month-01',
  'period_end': '$month-30',
  'is_recurring': isRecurring,
  'transaction_count': transactionCount,
  'note': note,
  'created_at': '$month-01T08:00:00+00:00',
  'updated_at': '$month-01T08:00:00+00:00',
};

/// A month of budgets, as `/budgets/summary/` sends it.
Map<String, Object?> wireBudgetBoard({
  Map<String, Object?>? overall,
  List<Map<String, Object?>>? results,
  int totalBudgeted = 0,
  int totalSpent = 0,
  int unbudgeted = 0,
  Map<String, Object?>? counts,
  String month = '2026-11',
  String currency = 'TZS',
}) {
  final rows = results ?? const <Map<String, Object?>>[];

  return {
    'period': {'month': month, 'from': '$month-01', 'to': '$month-30'},
    'currency': currency,
    'currency_digits': currency == 'TZS' ? 0 : 2,
    'overall': overall,
    'results': rows,
    'total_budgeted_minor': totalBudgeted,
    'total_spent_minor': totalSpent,
    'unbudgeted_spending_minor': unbudgeted,
    'budget_count': rows.length + (overall == null ? 0 : 1),
    'counts': counts ??
        {'on_track': 0, 'approaching': 0, 'near_limit': 0, 'over': 0},
  };
}

/// One savings goal, as the server measures it.
Map<String, Object?> wireGoal({
  int id = 1,
  String name = 'Emergency fund',
  String description = '',
  String icon = 'savings',
  int target = 2000000,
  int saved = 0,
  int? remaining,
  int? contributed,
  int withdrawn = 0,
  double? progress,
  String? status,
  bool? isComplete,
  String currency = 'TZS',
  int currencyDigits = 0,
  String? targetDate,
  String? completedOn,
  int movementCount = 0,
  String? lastMovementOn,
}) {
  final ratio = progress ?? (target == 0 ? 0.0 : saved / target);
  final done = isComplete ?? (target > 0 && saved >= target);

  return {
    'id': id,
    'name': name,
    'description': description,
    'icon': icon,
    'target_minor': target,
    'saved_minor': saved,
    'remaining_minor': remaining ?? (saved >= target ? 0 : target - saved),
    'contributed_minor': contributed ?? saved + withdrawn,
    'withdrawn_minor': withdrawn,
    'progress': ratio,
    'progress_percent': (ratio * 100).round(),
    'status': status ?? (done ? 'completed' : 'active'),
    'is_complete': done,
    'currency': currency,
    'currency_digits': currencyDigits,
    'target_date': targetDate,
    'completed_on': completedOn,
    'movement_count': movementCount,
    'last_movement_on': lastMovementOn,
    'created_at': '2026-06-12T08:00:00+00:00',
    'updated_at': '2026-11-25T08:00:00+00:00',
  };
}

/// Every goal, as `/savings-goals/summary/` sends it.
Map<String, Object?> wireSavingsBoard({
  List<Map<String, Object?>>? active,
  List<Map<String, Object?>>? completed,
  int totalSaved = 0,
  int totalTarget = 0,
  double? progress,
  String currency = 'TZS',
  List<Map<String, Object?>>? otherCurrencies,
}) {
  final open = active ?? const <Map<String, Object?>>[];
  final done = completed ?? const <Map<String, Object?>>[];
  final ratio =
      progress ?? (totalTarget == 0 ? 0.0 : totalSaved / totalTarget);

  return {
    'currency': currency,
    'currency_digits': currency == 'TZS' ? 0 : 2,
    'active': open,
    'completed': done,
    'results': [...open, ...done],
    'total_target_minor': totalTarget,
    'total_saved_minor': totalSaved,
    'total_remaining_minor':
        totalSaved >= totalTarget ? 0 : totalTarget - totalSaved,
    'progress': ratio,
    'progress_percent': (ratio * 100).round(),
    'active_count': open.length,
    'completed_count': done.length,
    'goal_count': open.length + done.length,
    'other_currencies': otherCurrencies ?? const <Map<String, Object?>>[],
    'counts': {'active': open.length, 'completed': done.length},
  };
}

/// One movement in a goal's history.
Map<String, Object?> wireMovement({
  int id = 1,
  int goalId = 1,
  String type = 'contribution',
  int amount = 150000,
  String currency = 'TZS',
  String date = '2026-11-25',
  String note = '',
}) => {
  'id': id,
  'goal_id': goalId,
  'movement_type': type,
  'amount_minor': amount,
  'currency': currency,
  'currency_digits': currency == 'TZS' ? 0 : 2,
  'date': date,
  'note': note,
  'created_at': '${date}T09:00:00+00:00',
};

/// A page of movements, as `/savings-goals/{id}/movements/` sends it.
Map<String, Object?> wireMovementPage({
  List<Map<String, Object?>>? results,
  int? count,
  int limit = 50,
  int offset = 0,
  int? nextOffset,
}) {
  final rows = results ?? const <Map<String, Object?>>[];

  return {
    'count': count ?? rows.length,
    'limit': limit,
    'offset': offset,
    'next_offset': nextOffset,
    'results': rows,
  };
}

/// What a contribution or withdrawal answers: the movement, and the
/// goal as it now stands.
Map<String, Object?> wireMovementResult({
  Map<String, Object?>? movement,
  Map<String, Object?>? goal,
}) => {
  'movement': movement ?? wireMovement(),
  'goal': goal ?? wireGoal(saved: 150000, movementCount: 1),
};

/// A read transcript, as `/voice/transactions/extract/` sends it.
Map<String, Object?> wireExtraction({
  String transcription = 'I spent ten thousand shillings on food',
  String language = 'en',
  String? type = 'expense',
  int? amount = 10000,
  String currency = 'TZS',
  String? category = 'food',
  String? categoryLabel = 'Food',
  String date = '2026-11-26',
  String description = 'Food',
  List<String>? uncertain,
  Map<String, Object?>? questions,
  List<String>? warnings,
  String engine = 'rules',
  bool textLeftServer = false,
}) {
  final unsure = uncertain ?? const <String>[];

  return {
    'transcription': transcription,
    'language': language,
    'transaction': {
      'type': type,
      'amount_minor': amount,
      'currency': currency,
      'currency_digits': currency == 'TZS' ? 0 : 2,
      'category': category,
      'category_label': categoryLabel,
      'date': date,
      'description': description,
    },
    'uncertain': unsure,
    'questions': questions ?? const <String, Object?>{},
    'confidence': {
      'overall': unsure.isEmpty ? 'high' : 'low',
      'type': unsure.contains('type') ? 'low' : 'high',
      'amount': unsure.contains('amount') ? 'low' : 'high',
      'category': unsure.contains('category') ? 'low' : 'high',
      'date': unsure.contains('date') ? 'low' : 'high',
    },
    // Always true. There is no extraction good enough to skip the user.
    'requires_review': true,
    'warnings': warnings ?? const <String>[],
    'engine': engine,
    'text_left_server': textLeftServer,
  };
}

/// One suggested budget, as `/voice/budgets/extract/` sends it.
///
/// Spelled out rather than assembled from [wireExtraction]: a fixture
/// that builds itself from another cannot be read, and two payloads
/// sharing one fixture is how `wireReport` came to describe two
/// endpoints that differ by two keys.
Map<String, Object?> wireSpokenBudget({
  String transcription = 'Bajeti ya chakula laki tatu kwa mwezi',
  String language = 'sw',
  String budgetType = 'category',
  int? amount = 300000,
  String currency = 'TZS',
  String? category = 'food',
  String? categoryLabel = 'Food',
  // A month-specific budget by default, so the field carries a string a
  // type gate can read. **Null is the server's commoner answer** — it
  // means a budget that stands every month — and that case is held by
  // `test/api/api_spoken_plan_repository_test.dart`, which passes
  // `month: null` explicitly.
  String? month = '2026-12',
  List<String>? uncertain,
  Map<String, Object?>? questions,
  List<String>? warnings,
  String engine = 'rules',
  bool textLeftServer = false,
}) {
  final unsure = uncertain ?? const <String>[];

  return {
    'transcription': transcription,
    'language': language,
    'budget': {
      'budget_type': budgetType,
      'amount_minor': amount,
      'currency': currency,
      'currency_digits': currency == 'TZS' ? 0 : 2,
      'category': category,
      'category_label': categoryLabel,
      'month': month,
    },
    'uncertain': unsure,
    'questions': questions ?? const <String, Object?>{},
    'confidence': {
      'overall': unsure.isEmpty ? 'high' : 'low',
      'amount': unsure.contains('amount') ? 'low' : 'high',
      'category': unsure.contains('category') ? 'low' : 'high',
      'month': unsure.contains('month') ? 'low' : 'high',
    },
    'requires_review': true,
    'warnings': warnings ?? const <String>[],
    'engine': engine,
    'text_left_server': textLeftServer,
  };
}

/// One suggested savings goal, as `/voice/goals/extract/` sends it.
///
/// `confidence.overall` is **never** `high` here, and that is the
/// contract rather than this fixture's choice: a goal's name is read out
/// of free speech every time, so the server reports a found one as
/// *placed* (`medium`) and never as certain.
Map<String, Object?> wireSpokenGoal({
  String transcription = 'Save two million for a car within 12 months',
  String language = 'en',
  String name = 'a car',
  int? target = 2000000,
  String currency = 'TZS',
  String? targetDate = '2027-12-14',
  List<String>? uncertain,
  Map<String, Object?>? questions,
  List<String>? warnings,
  String engine = 'rules',
  bool textLeftServer = false,
}) {
  final unsure = uncertain ?? const <String>[];

  return {
    'transcription': transcription,
    'language': language,
    'goal': {
      'name': name,
      'target_minor': target,
      'currency': currency,
      'currency_digits': currency == 'TZS' ? 0 : 2,
      // Null is not a gap: a goal with no date is a goal all the same.
      'target_date': targetDate,
    },
    'uncertain': unsure,
    'questions': questions ?? const <String, Object?>{},
    'confidence': {
      'overall': unsure.isEmpty ? 'medium' : 'low',
      'name': unsure.contains('name') ? 'low' : 'medium',
      'target': unsure.contains('target') ? 'low' : 'high',
      'deadline': unsure.contains('deadline') ? 'low' : 'high',
    },
    'requires_review': true,
    'warnings': warnings ?? const <String>[],
    'engine': engine,
    'text_left_server': textLeftServer,
  };
}

/// One answer, as `/assistant/chat/` sends it.
Map<String, Object?> wireAnswer({
  int conversationId = 1,
  int messageId = 2,
  String response = 'You have spent TSh 508,000 this month.',
  String title = 'How much did I spend this month?',
  List<Map<String, Object?>>? insights,
  List<String>? suggestions,
  bool usedFinancialData = true,
  String topic = 'spending_total',
  List<String>? toolsUsed,
  String engine = 'rules',
  bool dataLeftServer = false,
  int used = 1,
  int dailyLimit = 50,
}) => {
  'conversation_id': conversationId,
  'message_id': messageId,
  'response': response,
  'created_at': '2026-11-26T15:30:00+00:00',
  'title': title,
  'insights': insights ?? const <Map<String, Object?>>[],
  'suggested_questions':
      suggestions ??
      const [
        'What is my biggest spending category?',
        'Compare this month with last month.',
      ],
  'used_financial_data': usedFinancialData,
  'topic': topic,
  'tools_used': toolsUsed ?? const ['financial_summary'],
  'engine': engine,
  'data_left_server': dataLeftServer,
  'usage': {
    'used': used,
    'daily_limit': dailyLimit,
    'remaining': dailyLimit - used,
    'resets_at': '2026-11-27T00:00:00+00:00',
  },
};

/// One insight card inside an answer.
Map<String, Object?> wireInsight({
  String title = 'Spent this month',
  int? amount = 508000,
  String currency = 'TZS',
  String? caption = 'Income TSh 1,900,000',
  double? ratio,
  String tone = 'neutral',
  List<Map<String, Object?>>? rows,
}) => {
  'title': title,
  'amount_minor': amount,
  'currency': currency,
  'currency_digits': currency == 'TZS' ? 0 : 2,
  'caption': caption,
  'ratio': ratio,
  'tone': tone,
  'rows': rows ?? const <Map<String, Object?>>[],
};

/// One row inside a card.
Map<String, Object?> wireInsightRow({
  String label = 'Housing',
  String value = 'TSh 450,000',
  double? share = 0.89,
}) => {'label': label, 'value': value, 'share': share};

/// The conversation history, as `/assistant/conversations/` sends it.
Map<String, Object?> wireConversations({
  List<Map<String, Object?>>? results,
}) {
  final rows = results ?? const <Map<String, Object?>>[];
  return {'count': rows.length, 'results': rows};
}

/// One row of the history.
Map<String, Object?> wireConversation({
  int id = 1,
  String title = 'How much did I spend this month?',
  int messageCount = 2,
  List<Map<String, Object?>>? messages,
}) {
  final payload = <String, Object?>{
    'id': id,
    'title': title,
    'created_at': '2026-11-26T15:00:00+00:00',
    'updated_at': '2026-11-26T15:30:00+00:00',
    'message_count': messageCount,
  };
  if (messages != null) payload['messages'] = messages;
  return payload;
}

/// One stored message.
Map<String, Object?> wireChatMessage({
  int id = 1,
  String role = 'user',
  String content = 'How much did I spend this month?',
}) => {
  'id': id,
  'role': role,
  'content': content,
  'created_at': '2026-11-26T15:30:00+00:00',
};

/// Today's allowance, as `/assistant/usage/` sends it.
Map<String, Object?> wireAssistantUsage({
  int used = 0,
  int dailyLimit = 50,
  List<String>? suggestions,
  String engine = 'rules',
  bool isConfigured = true,
}) => {
  'used': used,
  'daily_limit': dailyLimit,
  'remaining': dailyLimit - used,
  'resets_at': '2026-11-27T00:00:00+00:00',
  'suggested_questions':
      suggestions ??
      const ['How much did I spend this month?', 'Am I within my budget?'],
  'engine': engine,
  'data_left_server': false,
  'is_configured': isConfigured,
};

/// One notice, as `/notifications/` sends it.
Map<String, Object?> wireNotice({
  int id = 1,
  String kind = 'budget',
  String title = 'Food budget nearly used',
  String body = 'You have used 90% of your TSh 150,000 Food budget.',
  String? quietTitle,
  String? quietBody,
  String target = 'budgets',
  String targetId = '1',
  String template = 'budget_near',
  Map<String, Object?>? params,
  bool isRead = false,
  String createdAt = '2026-11-26T09:00:00+00:00',
}) => {
  'id': id,
  'kind': kind,
  'title': title,
  'body': body,
  // The same message with the figures taken out. The server always
  // sends both, so a test that forgets the quiet pair would be testing
  // a server that does not exist.
  'quiet_title': quietTitle ?? 'Budget update',
  'quiet_body': quietBody ?? 'Open LifePilot to see where this budget stands.',
  'target': target,
  'target_id': targetId,
  // What the sentence is about. The app writes the words from these, so
  // a test that leaves them out would be testing a server that does not
  // exist.
  'template': template,
  'params': params ?? const {'category': 'food', 'percent': 90},
  'is_read': isRead,
  'created_at': createdAt,
};

/// The inbox, as `GET /notifications/` sends it.
Map<String, Object?> wireInbox({
  List<Map<String, Object?>>? results,
  int? unread,
  int? count,
  int? nextOffset,
}) {
  final rows = results ?? const <Map<String, Object?>>[];

  return {
    'count': count ?? rows.length,
    // Counted by the server, not from the page: the badge must not
    // under-report once the list is longer than one request.
    'unread_count': unread ?? rows.where((r) => r['is_read'] != true).length,
    'limit': 50,
    'offset': 0,
    'next_offset': nextOffset,
    'results': rows,
  };
}

/// What a sync answers: only what was newly written, plus the settings.
///
/// The `new` list is deliberately not the inbox. A week away from the
/// app must not arrive as a week of buzzing, so the device raises what
/// this call reports as new and nothing else.
Map<String, Object?> wireSyncResult({
  List<Map<String, Object?>>? fresh,
  int? unread,
  Map<String, Object?>? preferences,
}) {
  final rows = fresh ?? const <Map<String, Object?>>[];

  return {
    'new': rows,
    'new_count': rows.length,
    'unread_count': unread ?? rows.length,
    'preferences': preferences ?? wireNoticeSettings(),
  };
}

/// A document-expiry notice, as the sweep writes it (Phase 2 Stage 8).
Map<String, Object?> wireExpiryNotice({
  int id = 10,
  int documentId = 7,
  String title = 'Passport',
  String kind = 'passport',
  int days = 14,
}) => wireNotice(
  id: id,
  kind: 'document_expiry',
  title: '$title expires soon',
  body: 'Your $title expires in $days days.',
  quietTitle: 'A document needs renewing',
  quietBody: 'Open LifePilot to see which one.',
  target: 'documents',
  targetId: '$documentId',
  template: days < 0 ? 'document_expired' : 'document_expiring',
  params: {'title': title, 'kind': kind, 'days': days.abs()},
);

/// A note reminder, as the sweep writes it.
///
/// The one notice the app records without raising: the phone has already
/// rung for it (decision D138, risk R45).
Map<String, Object?> wireNoteReminderNotice({
  int id = 11,
  int noteId = 3,
  String title = 'Call the clinic',
}) => wireNotice(
  id: id,
  kind: 'note_reminder',
  title: title,
  body: 'You asked to be reminded about this note.',
  quietTitle: 'A note is waiting',
  quietBody: 'Open LifePilot to read it.',
  target: 'notes',
  targetId: '$noteId',
  template: 'note_reminder_due',
  params: {'title': title},
);

/// One row of `/account/activity/`, as the server sends it.
///
/// Stage 31. `label` is the server's **English** — a `audit.Event` label,
/// with no `Accept-Language` near it — and the app writes the words from
/// `event`, which is what that endpoint's documentation asks for and what
/// the wallet's activity list failed to do for seven stages (R78).
Map<String, Object?> wireActivityEntry({
  String event = 'share_resolved',
  String label = 'Share link opened',
  String targetKind = 'share',
  String targetId = '2',
  String? sourceAddress = '41.86.182.3',
}) => {
  'event': event,
  'label': label,
  'target_kind': targetKind,
  'target_id': targetId,
  'source_address': sourceAddress,
  'at': '2026-12-09T06:40:00+00:00',
};

/// The notification preferences, as `/notifications/preferences/` sends
/// them.
Map<String, Object?> wireNoticeSettings({
  bool enabled = true,
  Map<String, bool>? channels,
  bool quietContent = false,
  int reminderMinute = 20 * 60,
  List<int>? reminderDays,
}) => {
  'enabled': enabled,
  'channels': {
    'budget_alerts': true,
    'savings_milestones': true,
    'savings_reminders': false,
    'transaction_reminders': false,
    'monthly_summary': false,
    // Phase 2 Stage 8, and on by default on the server too.
    'document_expiry': true,
    'note_reminders': true,
    ...?channels,
  },
  'quiet_content': quietContent,
  'reminder_minute': reminderMinute,
  'reminder_days': reminderDays ?? const <int>[],
};

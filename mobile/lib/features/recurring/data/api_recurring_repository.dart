import '../../../core/api/api_client.dart';
import '../../../core/money/money.dart';
import '../../transactions/domain/transaction.dart';
import '../domain/recurring_repository.dart';
import '../domain/recurring_schedule.dart';

/// Repeating income and expenses, from the server.
///
/// ## What arrives measured
///
/// `next_occurrence`, `last_generated_date` and `transaction_count` all
/// come off the wire. The first of those is the one worth naming: the
/// server computes it on every read because a stored next date is wrong
/// the moment the clock passes it, and a Dart file that worked it out
/// from a frequency and a day-of-month would be re-implementing
/// `recurrence.py` — month-end clamping, leap years and all.
///
/// ## What is made here
///
/// The label on a category, and nothing else. The server sends one too;
/// the app's own catalogue wins, so a build whose wording has moved on
/// does not show two vocabularies at once. Same rule as the budget and
/// transaction repositories.
///
/// ## `today` goes in the body
///
/// Every POST here carries the day the device is showing, because the
/// server's answer depends on it and the server's own day may differ by
/// hours. It matters more than anywhere else in this API: generation run
/// against the wrong day writes a transaction into the wrong month, and a
/// month is the unit every budget is keyed by.
class ApiRecurringRepository implements RecurringRepository {
  ApiRecurringRepository({required this.client, required this.now});

  final ApiClient client;
  final DateTime Function() now;

  static const String _path = '/recurring/';

  @override
  Future<List<RecurringSchedule>> all() async {
    final body = await client.get(_path, query: {'today': _today()});

    return [
      for (final row in (body['results'] as List<Object?>? ?? const [])
          .whereType<Map<String, dynamic>>())
        _scheduleFrom(row),
    ];
  }

  @override
  Future<RecurringSchedule?> byId(String id) async {
    final body = await client.get('$_path$id/', query: {'today': _today()});
    if (body.isEmpty) return null;
    return _scheduleFrom(body);
  }

  @override
  Future<RecurringSchedule> create(RecurringSchedule schedule) async {
    final body = await client.post(_path, _writeBody(schedule));
    return _scheduleFrom(body);
  }

  @override
  Future<RecurringSchedule> update(RecurringSchedule schedule) async {
    final body = await client.patch(
      '$_path${schedule.id}/',
      _writeBody(schedule),
    );
    return _scheduleFrom(body);
  }

  @override
  Future<RecurringSchedule> pause(String id) async =>
      _scheduleFrom(await client.post('$_path$id/pause/', {'today': _today()}));

  @override
  Future<RecurringSchedule> resume(String id) async =>
      _scheduleFrom(await client.post('$_path$id/resume/', {'today': _today()}));

  @override
  Future<RecurringSchedule> cancel(String id) async {
    // `deleteJson` rather than `delete`: cancelling returns the schedule,
    // because nothing is deleted. A client that threw the body away would
    // have to re-read to find out what state the row ended in.
    final body = await client.deleteJson('$_path$id/');
    return _scheduleFrom(body);
  }

  @override
  Future<Generation> generate() async {
    final body = await client.post('${_path}generate/', {'today': _today()});

    return Generation(
      results: [
        for (final row in (body['results'] as List<Object?>? ?? const [])
            .whereType<Map<String, dynamic>>())
          GeneratedForSchedule(
            scheduleId: '${row['schedule_id']}',
            name: '${row['name'] ?? ''}',
            type: '${row['type']}' == 'income'
                ? TransactionType.income
                : TransactionType.expense,
            createdCount: _int(row['created_count']),
            more: row['more'] == true,
          ),
      ],
      createdCount: _int(body['created_count']),
      more: body['more'] == true,
    );
  }

  Map<String, Object?> _writeBody(RecurringSchedule schedule) => {
    'type': schedule.isIncome ? 'income' : 'expense',
    'name': schedule.name,
    'category': schedule.categoryId,
    'amount_minor': schedule.amount.minorUnits,
    'currency': schedule.amount.currency.code,
    'frequency': schedule.frequency.id,
    'start_date': _asDate(schedule.startDate),
    // Sent only where the frequency takes them. The server refuses an
    // interval on a monthly schedule by name rather than dropping it, so
    // sending one everywhere would turn a form into a refusal.
    if (schedule.frequency.usesInterval) 'interval_days': schedule.intervalDays,
    if (schedule.frequency.usesDayOfMonth && schedule.dayOfMonth > 0)
      'day_of_month': schedule.dayOfMonth,
    if (schedule.frequency.usesDayOfWeek && schedule.dayOfWeek > 0)
      'day_of_week': schedule.dayOfWeek,
    if (schedule.frequency == Frequency.annually && schedule.monthOfYear > 0)
      'month_of_year': schedule.monthOfYear,
    'end_date': schedule.endDate == null ? null : _asDate(schedule.endDate!),
    'autoconfirm': schedule.autoconfirm,
    'note': schedule.note,
    'today': _today(),
  };

  RecurringSchedule _scheduleFrom(Map<String, dynamic> row) {
    final currency = _currencyFor('${row['currency']}');

    return RecurringSchedule(
      id: '${row['id']}',
      type: '${row['type']}' == 'income'
          ? TransactionType.income
          : TransactionType.expense,
      name: '${row['name'] ?? ''}',
      amount: Money(_int(row['amount_minor']), currency: currency),
      frequency: Frequency.of('${row['frequency']}'),
      startDate: _date(row['start_date']) ?? now(),
      status: ScheduleStatus.of('${row['status']}'),
      categoryId: '${row['category'] ?? ''}',
      categoryLabel: row['category_label'] as String?,
      intervalDays: _int(row['interval_days']),
      dayOfMonth: _int(row['day_of_month']),
      dayOfWeek: _int(row['day_of_week']),
      monthOfYear: _int(row['month_of_year']),
      endDate: _date(row['end_date']),
      autoconfirm: row['autoconfirm'] == true,
      nextOccurrence: _date(row['next_occurrence']),
      lastGeneratedDate: _date(row['last_generated_date']),
      transactionCount: _int(row['transaction_count']),
      note: '${row['note'] ?? ''}',
    );
  }

  String _today() => _asDate(now());

  static String _asDate(DateTime moment) =>
      '${moment.year.toString().padLeft(4, '0')}-'
      '${moment.month.toString().padLeft(2, '0')}-'
      '${moment.day.toString().padLeft(2, '0')}';

  /// A date the server sent, or null.
  ///
  /// Null is a real answer for three of the four date fields here — an
  /// open-ended schedule, one that has generated nothing, one that will
  /// never fire again — so a parse failure and an absence have to read the
  /// same way rather than one of them becoming today.
  static DateTime? _date(Object? value) {
    if (value == null) return null;
    final text = '$value';
    if (text.isEmpty) return null;
    return DateTime.tryParse(text);
  }

  static int _int(Object? value) => switch (value) {
    final int whole => whole,
    final num other => other.round(),
    final String text => int.tryParse(text) ?? 0,
    _ => 0,
  };

  /// The currency for [code].
  ///
  /// `Currency.byCode` rather than a loop of its own: this walked
  /// `Currency.supported` and fell back to `Currency.tzs` until
  /// Release 2 Phase L, which was one of fifteen copies of the same
  /// six lines — and a mislabelling bug once the catalogue grew to
  /// 155, because an unrecognised code came back as shillings.
  static Currency _currencyFor(String? code) =>
      Currency.byCode(code ?? '');
}

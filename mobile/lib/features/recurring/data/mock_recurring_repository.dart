import '../../../core/mock/mock_delay.dart';
import '../../../core/money/money.dart';
import '../../../core/review/broken_reads.dart';
import '../../transactions/domain/transaction.dart';
import '../../transactions/domain/transaction_repository.dart';
import '../domain/recurring_repository.dart';
import '../domain/recurring_schedule.dart';

/// Which unusual state the mock is in.
///
/// Per-module, for states only this module has — the switch under Review
/// controls covers "every read fails" for all of them at once, so what is
/// left here is what nothing else can produce.
enum RecurringScenario {
  /// Two schedules, one of them already paused.
  seeded,

  /// Nothing set up yet. What a new account sees.
  empty,

  /// A schedule owing more than one run can write, so the screen has to
  /// say a remainder is coming. Unreachable with a working server unless
  /// somebody backdates a start by months, which is exactly why it needs
  /// a scenario.
  remainderOwed,

  /// Creating or editing fails. Separate from the read switch because the
  /// screen a user is looking at is different: a form they are holding,
  /// not a list.
  savingFails,
}

/// Repeating income and expenses, played locally.
///
/// ## It generates into the real transaction mock
///
/// `generate` writes through [TransactionRepository], the same one the
/// list, the dashboard and the reports read. Not a parallel set of
/// figures: a recurring screen claiming three rents while Activity shows
/// none is exactly the inconsistency `MockBudgetRepository` has a
/// paragraph about.
///
/// ## The fourth file allowed to do the server's arithmetic
///
/// Architecture Rule 1 keeps financial and date reasoning out of the app,
/// and `recurrence.py` is where a schedule's dates are decided. This class
/// plays the server while the data is mocked, so [_occurrencesDueFor] and
/// [_nextAfter] do month-end clamping here — and they are **the only**
/// place in `lib/` that does. Everything above [RecurringRepository]
/// receives `nextOccurrence` already computed, exactly as it arrives from
/// the wire. `test/recurring/architecture_test.dart` fails the build if
/// that leaks upward.
///
/// The arithmetic is deliberately the same two rules the engine states,
/// because a mock that drifted from them would make every screen
/// reviewable against behaviour that does not ship:
///
/// - an occurrence is derived from the anchor, never from the one before
///   it, so a monthly schedule on the 31st does not become a 28th one;
/// - a date that does not exist is clamped into its month and never
///   spilled out of it, so the 31st of February is the 28th.
class MockRecurringRepository implements RecurringRepository {
  MockRecurringRepository({
    required this.transactions,
    required this.now,
    this.scenario = RecurringScenario.seeded,
    List<RecurringSchedule>? seed,
    this.delay = MockDelay.read,
    this.readsFail = readsWork,
  }) : _schedules = [...(seed ?? _initial(now: now, scenario: scenario))];

  /// Whether a read should fail, asked **at the moment of the read**.
  ///
  /// Review controls' one switch (Stage 23, risk R72), so the error state
  /// this list has is reachable in a build with no backend. A callback
  /// rather than a flag for the reason `now` is one: the answer can change
  /// without this object being rebuilt, and rebuilding it would throw away
  /// the seeded data somebody is looking at.
  final bool Function() readsFail;

  final TransactionRepository transactions;
  final DateTime Function() now;
  final RecurringScenario scenario;

  /// Long enough that the loading state is real. Tests pass zero.
  final Duration delay;

  final List<RecurringSchedule> _schedules;

  int _nextId = 0;

  /// Everything held, unmeasured, for tests to assert on stored state.
  ///
  /// Named `stored` rather than `all` because [RecurringRepository.all] is
  /// the asynchronous read every caller uses, and a field with that name
  /// would shadow it. The two answer different questions anyway: this one
  /// is what is in the box, and `all()` is what the server would say.
  List<RecurringSchedule> get stored => List.unmodifiable(_schedules);

  /// What one run may write for one schedule. The server's own cap.
  static const int maxCatchUp = 60;

  static List<RecurringSchedule> _initial({
    required DateTime Function() now,
    required RecurringScenario scenario,
  }) {
    if (scenario == RecurringScenario.empty) return const [];

    final today = now();

    if (scenario == RecurringScenario.remainderOwed) {
      return [
        RecurringSchedule(
          id: 'sched-daily',
          type: TransactionType.expense,
          name: 'Daladala',
          amount: const Money(2000),
          frequency: Frequency.daily,
          // Far enough back that one run cannot finish it.
          startDate: DateTime(today.year - 1, 1, 1),
          status: ScheduleStatus.active,
          categoryId: 'transport',
        ),
      ];
    }

    return [
      RecurringSchedule(
        id: 'sched-salary',
        type: TransactionType.income,
        name: 'Salary',
        amount: const Money(1_500_000),
        frequency: Frequency.monthly,
        startDate: DateTime(today.year, today.month - 2, 25),
        status: ScheduleStatus.active,
        categoryId: 'salary',
        dayOfMonth: 25,
        // The owner called this one reliable, so its entries are a record
        // of money that moved rather than a forecast. The two seeds differ on
        // purpose: both halves of decision Q6 are on screen at once.
        autoconfirm: true,
      ),
      RecurringSchedule(
        id: 'sched-rent',
        type: TransactionType.expense,
        name: 'House rent',
        amount: const Money(400_000),
        frequency: Frequency.monthly,
        startDate: DateTime(today.year, today.month - 2, 1),
        status: ScheduleStatus.active,
        categoryId: 'housing',
        dayOfMonth: 1,
      ),
      RecurringSchedule(
        id: 'sched-internet',
        type: TransactionType.expense,
        name: 'Internet',
        amount: const Money(80_000),
        frequency: Frequency.monthly,
        startDate: DateTime(today.year, today.month - 1, 15),
        status: ScheduleStatus.paused,
        categoryId: 'bills',
        dayOfMonth: 15,
      ),
    ];
  }

  @override
  Future<List<RecurringSchedule>> all() async {
    await Future<void>.delayed(delay);
    if (readsFail()) throw Exception('recurring schedules could not be read');

    final measured = [for (final one in _schedules) _measured(one)];
    measured.sort(_soonestFirst);
    return List.unmodifiable(measured);
  }

  @override
  Future<RecurringSchedule?> byId(String id) async {
    await Future<void>.delayed(delay);
    if (readsFail()) throw Exception('that schedule could not be read');

    for (final one in _schedules) {
      if (one.id == id) return _measured(one);
    }
    return null;
  }

  @override
  Future<RecurringSchedule> create(RecurringSchedule schedule) async {
    await Future<void>.delayed(delay);
    if (scenario == RecurringScenario.savingFails) {
      throw Exception('that schedule could not be saved');
    }

    _nextId++;
    final stored = RecurringSchedule(
      id: 'sched-$_nextId-${now().microsecondsSinceEpoch}',
      type: schedule.type,
      name: schedule.name,
      amount: schedule.amount,
      frequency: schedule.frequency,
      startDate: schedule.startDate,
      status: ScheduleStatus.active,
      categoryId: schedule.categoryId,
      intervalDays: schedule.intervalDays,
      dayOfMonth: schedule.dayOfMonth,
      dayOfWeek: schedule.dayOfWeek,
      monthOfYear: schedule.monthOfYear,
      endDate: schedule.endDate,
      autoconfirm: schedule.autoconfirm,
      note: schedule.note,
    );
    _schedules.add(stored);
    return _measured(stored);
  }

  @override
  Future<RecurringSchedule> update(RecurringSchedule schedule) async {
    await Future<void>.delayed(delay);
    if (scenario == RecurringScenario.savingFails) {
      throw Exception('that schedule could not be saved');
    }

    final index = _indexOf(schedule.id);
    // The cursor is not editable, which is why the stored row's is
    // carried rather than the incoming one's. An edit that could move it
    // would make "I corrected the amount" re-generate three months.
    final held = _schedules[index];
    _schedules[index] = _carrying(schedule, held.lastGeneratedDate);
    return _measured(_schedules[index]);
  }

  @override
  Future<RecurringSchedule> pause(String id) => _setStatus(id, ScheduleStatus.paused);

  @override
  Future<RecurringSchedule> cancel(String id) =>
      _setStatus(id, ScheduleStatus.cancelled);

  @override
  Future<RecurringSchedule> resume(String id) async {
    await Future<void>.delayed(delay);

    final index = _indexOf(id);
    final held = _schedules[index];
    if (held.status.isCancelled) {
      throw Exception('a cancelled schedule cannot be resumed');
    }

    // The cursor moves to yesterday, so what fell due while it was paused
    // produces nothing and an occurrence falling *today* still does. The
    // server does exactly this, and for the same reason: without it,
    // pausing would mean nothing at all.
    final yesterday = _dayOf(now()).subtract(const Duration(days: 1));
    final carried = held.lastGeneratedDate;
    _schedules[index] = _carrying(
      held.copyWith(status: ScheduleStatus.active),
      carried == null || carried.isBefore(yesterday) ? yesterday : carried,
    );
    return _measured(_schedules[index]);
  }

  @override
  Future<Generation> generate() async {
    await Future<void>.delayed(delay);

    final today = _dayOf(now());
    final produced = <GeneratedForSchedule>[];
    var total = 0;
    var anyMore = false;

    for (var index = 0; index < _schedules.length; index++) {
      final schedule = _schedules[index];
      if (!schedule.status.isActive) continue;

      final due = _occurrencesDueFor(schedule, today);
      if (due.isEmpty) continue;

      final more = due.length == maxCatchUp &&
          _occurrencesDueFor(schedule, today, limit: maxCatchUp + 1).length >
              maxCatchUp;

      for (final when in due) {
        await transactions.add(
          Transaction.create(
            id: 'txn-${schedule.id}-${_asKey(when)}',
            type: schedule.type,
            magnitudeMinorUnits: schedule.amount.minorUnits,
            categoryId: schedule.categoryId,
            categoryLabel: schedule.categoryId,
            date: when,
            createdAt: now(),
            description: schedule.name,
            currency: schedule.amount.currency,
            // Decision Q6, answer C, at the one place that acts on it.
            status: schedule.autoconfirm
                ? TransactionStatus.confirmed
                : TransactionStatus.scheduled,
            scheduleId: schedule.id,
          ),
        );
      }

      // Carried once, at the end, the same order the server uses: the
      // cursor must never stand ahead of an occurrence that was not
      // written.
      _schedules[index] = _carrying(schedule, due.last);
      total += due.length;
      anyMore = anyMore || more;
      produced.add(
        GeneratedForSchedule(
          scheduleId: schedule.id,
          name: schedule.name,
          type: schedule.type,
          createdCount: due.length,
          more: more,
        ),
      );
    }

    return Generation(results: produced, createdCount: total, more: anyMore);
  }

  // --- the server's arithmetic, played locally ---------------------------

  RecurringSchedule _measured(RecurringSchedule schedule) => RecurringSchedule(
    id: schedule.id,
    type: schedule.type,
    name: schedule.name,
    amount: schedule.amount,
    frequency: schedule.frequency,
    startDate: schedule.startDate,
    status: schedule.status,
    categoryId: schedule.categoryId,
    categoryLabel: schedule.categoryLabel,
    intervalDays: schedule.intervalDays,
    dayOfMonth: schedule.dayOfMonth,
    dayOfWeek: schedule.dayOfWeek,
    monthOfYear: schedule.monthOfYear,
    endDate: schedule.endDate,
    autoconfirm: schedule.autoconfirm,
    nextOccurrence: _nextAfter(schedule, _dayOf(now())),
    lastGeneratedDate: schedule.lastGeneratedDate,
    transactionCount: schedule.transactionCount,
    note: schedule.note,
  );

  /// The occurrence index [index] of [schedule], counting the first as
  /// zero.
  ///
  /// Derived from the anchor every time, never from the previous
  /// occurrence: stepping accumulates a permanent error, so a monthly
  /// schedule on the 31st would silently become a 28th-of-the-month one.
  DateTime _occurrence(RecurringSchedule schedule, int index) {
    final start = _dayOf(schedule.startDate);

    switch (schedule.frequency) {
      case Frequency.daily:
        return start.add(Duration(days: index));
      case Frequency.custom:
        final step = schedule.intervalDays > 0 ? schedule.intervalDays : 1;
        return start.add(Duration(days: step * index));
      case Frequency.weekly:
        final wanted = schedule.dayOfWeek > 0 ? schedule.dayOfWeek : start.weekday;
        final ahead = (wanted - start.weekday) % 7;
        return start.add(Duration(days: ahead + 7 * index));
      case Frequency.monthly:
      case Frequency.quarterly:
      case Frequency.annually:
        final step = switch (schedule.frequency) {
          Frequency.quarterly => 3,
          Frequency.annually => 12,
          _ => 1,
        };
        final day = schedule.dayOfMonth > 0 ? schedule.dayOfMonth : start.day;
        var year = start.year;
        var month = schedule.frequency == Frequency.annually &&
                schedule.monthOfYear > 0
            ? schedule.monthOfYear
            : start.month;

        // The first occurrence is on or after the start date: a schedule
        // configured on the 26th for the 25th starts next month.
        var first = _clamped(year, month, day);
        var guard = 0;
        while (first.isBefore(start) && guard < 13) {
          final shifted = year * 12 + (month - 1) + step;
          year = shifted ~/ 12;
          month = shifted % 12 + 1;
          first = _clamped(year, month, day);
          guard++;
        }

        final shifted = year * 12 + (month - 1) + step * index;
        return _clamped(shifted ~/ 12, shifted % 12 + 1, day);
    }
  }

  /// The dates [schedule] owes, up to and including [today].
  List<DateTime> _occurrencesDueFor(
    RecurringSchedule schedule,
    DateTime today, {
    int limit = maxCatchUp,
  }) {
    final cursor = schedule.lastGeneratedDate;
    var ceiling = today;
    final end = schedule.endDate;
    if (end != null && _dayOf(end).isBefore(ceiling)) ceiling = _dayOf(end);

    final found = <DateTime>[];
    for (var index = 0; found.length < limit; index++) {
      // Bounded for the same reason the engine's walk is: a schedule
      // whose arithmetic went wrong must not spin.
      if (index > 20000) break;
      final when = _occurrence(schedule, index);
      if (when.isAfter(ceiling)) break;
      if (cursor != null && !when.isAfter(_dayOf(cursor))) continue;
      found.add(when);
    }
    return found;
  }

  /// The next occurrence strictly after [today], or null if there is none.
  ///
  /// A **paused** schedule still gets one; a cancelled or finished schedule
  /// does not.
  DateTime? _nextAfter(RecurringSchedule schedule, DateTime today) {
    if (schedule.status.isCancelled) return null;
    final end = schedule.endDate;
    if (end != null && _dayOf(end).isBefore(today)) return null;

    for (var index = 0; index < 20000; index++) {
      final when = _occurrence(schedule, index);
      if (when.isAfter(today)) {
        if (end != null && when.isAfter(_dayOf(end))) return null;
        return when;
      }
    }
    return null;
  }

  /// That day of that month, or its last day if the month is shorter.
  ///
  /// The 31st of February is the 28th, never the 3rd of March. Spilling
  /// would move the record into the next calendar month, and a month is
  /// the unit every budget in this product is keyed by.
  static DateTime _clamped(int year, int month, int day) {
    final lastDay = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, day < lastDay ? day : lastDay);
  }

  static DateTime _dayOf(DateTime moment) =>
      DateTime(moment.year, moment.month, moment.day);

  static String _asKey(DateTime when) =>
      '${when.year}-${when.month.toString().padLeft(2, '0')}-'
      '${when.day.toString().padLeft(2, '0')}';

  Future<RecurringSchedule> _setStatus(String id, ScheduleStatus status) async {
    await Future<void>.delayed(delay);
    final index = _indexOf(id);
    _schedules[index] = _carrying(
      _schedules[index].copyWith(status: status),
      _schedules[index].lastGeneratedDate,
    );
    return _measured(_schedules[index]);
  }

  int _indexOf(String id) {
    final index = _schedules.indexWhere((one) => one.id == id);
    if (index == -1) throw StateError('No schedule with id $id');
    return index;
  }

  /// [schedule] with its cursor set, which `copyWith` deliberately cannot
  /// do — for the same reason the server's `update` statement leaves that
  /// column alone.
  static RecurringSchedule _carrying(
    RecurringSchedule schedule,
    DateTime? carried,
  ) => RecurringSchedule(
    id: schedule.id,
    type: schedule.type,
    name: schedule.name,
    amount: schedule.amount,
    frequency: schedule.frequency,
    startDate: schedule.startDate,
    status: schedule.status,
    categoryId: schedule.categoryId,
    categoryLabel: schedule.categoryLabel,
    intervalDays: schedule.intervalDays,
    dayOfMonth: schedule.dayOfMonth,
    dayOfWeek: schedule.dayOfWeek,
    monthOfYear: schedule.monthOfYear,
    endDate: schedule.endDate,
    autoconfirm: schedule.autoconfirm,
    nextOccurrence: schedule.nextOccurrence,
    lastGeneratedDate: carried,
    transactionCount: schedule.transactionCount,
    note: schedule.note,
  );

  /// Soonest first, with what will never fire again at the bottom.
  ///
  /// A cancelled schedule stays on the list rather than being hidden: the
  /// directive asks that it remain visible, and it is the only record of
  /// where its transactions came from.
  static int _soonestFirst(RecurringSchedule a, RecurringSchedule b) {
    final first = a.nextOccurrence;
    final second = b.nextOccurrence;
    if (first == null && second == null) return a.name.compareTo(b.name);
    if (first == null) return 1;
    if (second == null) return -1;
    final byDate = first.compareTo(second);
    return byDate != 0 ? byDate : a.name.compareTo(b.name);
  }
}

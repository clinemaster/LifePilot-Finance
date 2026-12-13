import '../../../core/l10n/category_labels.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/money/money.dart';
import '../../transactions/domain/transaction.dart';

/// How often a schedule fires.
///
/// The ids are the server's — `recurrence.FREQUENCIES` — and the words are
/// this build's. The same arrangement as [TransactionType]: the id travels
/// and the sentence is written where the language is known.
enum Frequency {
  daily('daily'),
  weekly('weekly'),
  monthly('monthly'),
  quarterly('quarterly'),
  annually('annually'),
  custom('custom');

  const Frequency(this.id);

  final String id;

  static Frequency of(String id) => Frequency.values.firstWhere(
    (one) => one.id == id,
    // A frequency a newer server knows and this build does not. Shown as
    // `custom` rather than crashing a list, which is the same posture
    // `CategoryLabels` takes towards an unknown category.
    orElse: () => Frequency.custom,
  );

  String label(AppStrings strings) => switch (this) {
    Frequency.daily => strings.recurringFrequencyDaily,
    Frequency.weekly => strings.recurringFrequencyWeekly,
    Frequency.monthly => strings.recurringFrequencyMonthly,
    Frequency.quarterly => strings.recurringFrequencyQuarterly,
    Frequency.annually => strings.recurringFrequencyAnnually,
    Frequency.custom => strings.recurringFrequencyCustom,
  };

  /// Whether this one takes a day of the month.
  bool get usesDayOfMonth =>
      this == Frequency.monthly ||
      this == Frequency.quarterly ||
      this == Frequency.annually;

  bool get usesDayOfWeek => this == Frequency.weekly;

  bool get usesInterval => this == Frequency.custom;
}

/// Whether a schedule is producing, held, or over.
enum ScheduleStatus {
  active('active'),
  paused('paused'),
  cancelled('cancelled');

  const ScheduleStatus(this.id);

  final String id;

  static ScheduleStatus of(String id) => ScheduleStatus.values.firstWhere(
    (one) => one.id == id,
    orElse: () => ScheduleStatus.active,
  );

  String label(AppStrings strings) => switch (this) {
    ScheduleStatus.active => strings.recurringStatusActive,
    ScheduleStatus.paused => strings.recurringStatusPaused,
    ScheduleStatus.cancelled => strings.recurringStatusCancelled,
  };

  bool get isActive => this == ScheduleStatus.active;
  bool get isCancelled => this == ScheduleStatus.cancelled;
}

/// One repeating income or expense, as the server holds it.
///
/// ## Nothing here is computed
///
/// Not the next occurrence, not how many transactions it has written, not
/// whether it is due. Every one of those arrives measured, because Rule 1
/// says the server produced any figure a screen shows and because the
/// first of them is a date that is wrong the moment the clock passes it.
///
/// `nextOccurrence` is therefore a field and not a getter, and that is the
/// whole of this class's discipline: a Dart file that worked out *when the
/// rent is next due* would be the same defect as one adding two
/// `minorUnits` values together.
class RecurringSchedule {
  const RecurringSchedule({
    required this.id,
    required this.type,
    required this.name,
    required this.amount,
    required this.frequency,
    required this.startDate,
    required this.status,
    this.categoryId = '',
    this.categoryLabel,
    this.intervalDays = 0,
    this.dayOfMonth = 0,
    this.dayOfWeek = 0,
    this.monthOfYear = 0,
    this.endDate,
    this.autoconfirm = false,
    this.nextOccurrence,
    this.lastGeneratedDate,
    this.transactionCount = 0,
    this.note = '',
  });

  final String id;
  final TransactionType type;
  final String name;

  /// The expected amount. Always a positive magnitude — [type] carries the
  /// direction, exactly as it does on a transaction.
  final Money amount;

  final Frequency frequency;
  final DateTime startDate;
  final ScheduleStatus status;

  final String categoryId;

  /// The category's name as the server sent it. A fallback only:
  /// [categoryName] resolves the id through `CategoryLabels`, which is
  /// where the translated wording lives.
  final String? categoryLabel;

  final int intervalDays;
  final int dayOfMonth;
  final int dayOfWeek;
  final int monthOfYear;

  /// Null is open-ended, which is the ordinary case for a salary.
  final DateTime? endDate;

  /// Whether this schedule's entries are already a record of money that
  /// moved, rather than a forecast somebody has to confirm.
  final bool autoconfirm;

  /// When it will next fire. **Computed by the server on every read.**
  ///
  /// Null only when there can never be another one — cancelled, or past
  /// [endDate]. A **paused** schedule still has one, because *paused,
  /// would next be the 30th* is what somebody needs in order to decide
  /// whether to resume it.
  final DateTime? nextOccurrence;

  /// How far it has been carried.
  final DateTime? lastGeneratedDate;

  /// How many transactions it has written.
  final int transactionCount;

  final String note;

  bool get isIncome => type == TransactionType.income;

  /// Whether this will ever fire again.
  bool get isOver => status.isCancelled || nextOccurrence == null;

  /// Whether it has produced anything yet.
  bool get hasGenerated => lastGeneratedDate != null;

  String categoryName(AppStrings strings) => CategoryLabels.of(
    strings,
    categoryId,
    fallback: categoryLabel,
  );

  RecurringSchedule copyWith({
    TransactionType? type,
    String? name,
    Money? amount,
    Frequency? frequency,
    DateTime? startDate,
    ScheduleStatus? status,
    String? categoryId,
    int? intervalDays,
    int? dayOfMonth,
    int? dayOfWeek,
    int? monthOfYear,
    DateTime? endDate,
    bool? clearEndDate,
    bool? autoconfirm,
    String? note,
  }) => RecurringSchedule(
    id: id,
    type: type ?? this.type,
    name: name ?? this.name,
    amount: amount ?? this.amount,
    frequency: frequency ?? this.frequency,
    startDate: startDate ?? this.startDate,
    status: status ?? this.status,
    categoryId: categoryId ?? this.categoryId,
    categoryLabel: categoryLabel,
    intervalDays: intervalDays ?? this.intervalDays,
    dayOfMonth: dayOfMonth ?? this.dayOfMonth,
    dayOfWeek: dayOfWeek ?? this.dayOfWeek,
    monthOfYear: monthOfYear ?? this.monthOfYear,
    endDate: (clearEndDate ?? false) ? null : (endDate ?? this.endDate),
    autoconfirm: autoconfirm ?? this.autoconfirm,
    nextOccurrence: nextOccurrence,
    lastGeneratedDate: lastGeneratedDate,
    transactionCount: transactionCount,
    note: note ?? this.note,
  );

  @override
  bool operator ==(Object other) =>
      other is RecurringSchedule && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// What one catch-up produced for one schedule.
class GeneratedForSchedule {
  const GeneratedForSchedule({
    required this.scheduleId,
    required this.name,
    required this.type,
    required this.createdCount,
    this.more = false,
  });

  final String scheduleId;
  final String name;
  final TransactionType type;

  /// Rows **newly written**. Zero is the ordinary answer on a second run
  /// and is success, not a problem.
  final int createdCount;

  /// The cap stopped this short of what was owed.
  final bool more;
}

/// What a whole catch-up produced.
class Generation {
  const Generation({this.results = const [], this.createdCount = 0, this.more = false});

  final List<GeneratedForSchedule> results;

  /// Across every schedule.
  final int createdCount;

  /// Any schedule is still owed occurrences. Said out loud rather than
  /// swallowed: a remainder nobody is told about is a ledger that is
  /// quietly incomplete.
  final bool more;

  bool get wroteSomething => createdCount > 0;
}

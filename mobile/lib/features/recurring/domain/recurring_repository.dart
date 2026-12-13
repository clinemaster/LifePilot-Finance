import 'recurring_schedule.dart';

/// Where repeating income and expenses live.
///
/// The screen asks for schedules that already know when they next fire
/// and how much they have written, rather than a list it would have to
/// measure itself. That keeps the measuring on the far side of this
/// boundary, which is where the server does it.
///
/// ## Why [generate] is here and not on a timer
///
/// There is no scheduler on the server — the catch-up happens when
/// somebody asks for it, and the app asking as it opens is the normal
/// case. It is idempotent, so calling it on every launch writes nothing
/// twice; the only thing a caller must not do is ignore
/// [Generation.more], which means a remainder is still owed.
abstract interface class RecurringRepository {
  /// Every schedule, soonest first.
  Future<List<RecurringSchedule>> all();

  Future<RecurringSchedule?> byId(String id);

  Future<RecurringSchedule> create(RecurringSchedule schedule);

  Future<RecurringSchedule> update(RecurringSchedule schedule);

  /// Hold a schedule. Its occurrences stop; its transactions stay.
  Future<RecurringSchedule> pause(String id);

  /// Start it again, **without** delivering what fell due while it was
  /// paused. The server moves the cursor; this just asks.
  Future<RecurringSchedule> resume(String id);

  /// Stop it for good. Nothing is deleted — a cancelled schedule is the
  /// only record of where its transactions came from.
  Future<RecurringSchedule> cancel(String id);

  /// Write whatever is owed up to today.
  Future<Generation> generate();
}

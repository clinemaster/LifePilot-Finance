import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'strings.dart';

/// Dates, in words, in the reader's own language.
///
/// ## Why this is not Rule 1
///
/// Rule 1 keeps arithmetic on money in the Python engine. A calendar is
/// not money: "23 Nov" carries no figure anyone can be wrong about, and
/// sending a request to learn the name of a month would be absurd. So
/// dates are formatted here, and amounts never are.
///
/// ## Month names come from `intl`, not from the ARB
///
/// `intl` already knows that November is Novemba, and knows it for
/// every locale, including the short forms. Re-typing twelve month
/// names into a translation file would be a second list to get wrong.
///
/// What *is* in the ARB is the handful of relative words — "Today",
/// "Yesterday", "Any date" — because those are choices about tone, not
/// calendar facts.
///
/// ## The order is ours, the words are the locale's
///
/// The patterns are written out ("d MMM") rather than taken from
/// `intl`'s per-locale skeletons, which would render English as the
/// American "Nov 23". Tanzania reads a date day-first in both
/// languages, so the order is fixed here and only the month's name
/// changes with the locale.
///
/// ## An instance, not a pile of statics
///
/// The words depend on the locale, so every method that produces one
/// needs the locale. Holding it once is cheaper to read than passing it
/// to each call, and it makes the dependency visible: a repository that
/// labels dates has to be given a [DateLabels], which is exactly the
/// honest position for something that builds display text.
class DateLabels {
  const DateLabels(this.strings);

  /// From a widget that is about to show the result.
  factory DateLabels.of(BuildContext context) => DateLabels(context.strings);

  /// English, for code that has not been handed a language.
  ///
  /// Never reached in the running app — every provider that builds a
  /// repository passes the user's own. It exists so a unit test can
  /// construct a repository without wiring up localisation to check
  /// something that has nothing to do with language.
  static final DateLabels fallback = DateLabels(
    lookupAppStrings(const Locale('en')),
  );

  final AppStrings strings;

  String get _locale => strings.localeName;

  /// Midnight on the day [moment] falls in, so two timestamps on the
  /// same day group together regardless of the hour.
  ///
  /// Static, and the only one that is: there are no words in it.
  static DateTime dayOf(DateTime moment) =>
      DateTime(moment.year, moment.month, moment.day);

  /// A group heading: "Today", "Yesterday", or the full date.
  ///
  /// The two relative labels earn their place because almost everything
  /// a user records is recent, and "Today" is read faster than a date
  /// they then have to compare against today's.
  String groupLabel(DateTime date, DateTime today) {
    final day = dayOf(date);
    final reference = dayOf(today);
    final difference = reference.difference(day).inDays;

    if (difference == 0) return strings.dateToday;
    if (difference == 1) return strings.dateYesterday;

    // Same year needs no year; a different one does, or a January entry
    // reads as this January.
    if (day.year == reference.year) {
      return _format('d MMMM', day);
    }
    return _format('d MMMM y', day);
  }

  /// A compact date for a transaction row: "Today", "Yesterday",
  /// "23 Nov".
  String rowLabel(DateTime date, DateTime today) {
    final day = dayOf(date);
    final reference = dayOf(today);
    final difference = reference.difference(day).inDays;

    if (difference == 0) return strings.dateToday;
    if (difference == 1) return strings.dateYesterday;
    if (day.year == reference.year) return short(day);
    return _format('d MMM y', day);
  }

  /// An unambiguous date for the detail sheet and the form, where the
  /// reader wants the actual day rather than a relative one.
  String full(DateTime date) => _format('d MMMM y', date);

  /// Day and short month: "23 Nov".
  String short(DateTime date) => _format('d MMM', date);

  /// Just the month, for a chart axis or a period heading.
  String month(DateTime date) => _format('MMM', date);

  /// Month and year, for a heading that spans one: "November 2026".
  String monthAndYear(DateTime date) => _format('MMMM y', date);

  /// The month's full name on its own: "November".
  String monthName(DateTime date) => _format('MMMM', date);

  /// A date range, for the filter chip.
  String range(DateTime? from, DateTime? to) {
    if (from == null && to == null) return strings.dateAny;
    if (from != null && to == null) return strings.dateFrom(short(from));
    if (from == null && to != null) return strings.dateUntil(short(to));
    return '${short(from!)} – ${short(to!)}';
  }

  /// A clock time, with the day when it was not today: "14:32",
  /// "Yesterday 14:32", "23 Nov 14:32".
  ///
  /// For anything that arrives in sequence — chat messages — where the
  /// hour matters and the date usually does not.
  String timeLabel(DateTime moment, DateTime today) {
    final clock = time(moment);

    final day = dayOf(moment);
    final now = dayOf(today);
    if (day == now) return clock;
    if (day == now.subtract(const Duration(days: 1))) {
      return '${strings.dateYesterday} $clock';
    }
    return '${short(moment)} $clock';
  }

  /// A clock time on its own.
  ///
  /// 24-hour everywhere. Tanzania reads the 24-hour clock, and a
  /// finance app that said "8:00" without saying which eight would be
  /// ambiguous in the one place it must not be.
  String time(DateTime moment) =>
      '${moment.hour.toString().padLeft(2, '0')}:'
      '${moment.minute.toString().padLeft(2, '0')}';

  /// The same, from minutes past midnight — which is how a reminder
  /// time is stored.
  String timeOfDay(int minutesPastMidnight) {
    final hour = (minutesPastMidnight ~/ 60) % 24;
    final minute = minutesPastMidnight % 60;
    return '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}';
  }

  /// Weekday names, Monday first, short form — for a day picker.
  ///
  /// Monday first because that is how a Tanzanian week is read, and
  /// because the stored reminder days are Monday = 0.
  List<String> get shortWeekdays => [
    // 1 January 2024 was a Monday, so this walks a real week and lets
    // `intl` name the days.
    for (var day = 0; day < 7; day++)
      _format('E', DateTime(2024, 1, 1).add(Duration(days: day))),
  ];

  String _format(String pattern, DateTime date) {
    _loadLocaleData();
    return DateFormat(pattern, _locale).format(date);
  }

  static bool _localeDataLoaded = false;

  /// Teaches `intl` the month and day names, once.
  ///
  /// The Material delegate does this for whichever locale the widget
  /// tree is in, but a repository formats dates before any widget has
  /// built — and a date that throws because the locale table was not
  /// loaded yet is a blank screen for a reason nobody could guess.
  static void _loadLocaleData() {
    if (_localeDataLoaded) return;
    initializeDateFormatting();
    _localeDataLoaded = true;
  }
}

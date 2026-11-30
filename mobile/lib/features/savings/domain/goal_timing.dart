import '../../../core/l10n/date_labels.dart';

/// How long a goal has left, in words.
///
/// Dates, not money — Rule 1 is about amounts, and a calendar has to be
/// worked out somewhere. Kept pure and injectable (`today` is passed in,
/// never read from the clock) so the labels can be tested without the
/// suite behaving differently depending on the day it runs.
///
/// An instance, because the words are translated and the month names
/// come from the reader's locale. [daysBetween] stays static: there are
/// no words in a subtraction.
class GoalTiming {
  const GoalTiming(this.labels);

  /// English, for a unit test that is checking the arithmetic rather
  /// than the wording.
  static final GoalTiming fallback = GoalTiming(DateLabels.fallback);

  final DateLabels labels;

  /// Days between two dates, ignoring the time of day.
  static int daysBetween(DateTime from, DateTime to) {
    final a = DateTime(from.year, from.month, from.day);
    final b = DateTime(to.year, to.month, to.day);
    return b.difference(a).inDays;
  }

  /// "12 days to go", "3 months to go", "Date passed".
  ///
  /// Deliberately coarse past a month: nobody saving for a laptop in
  /// March needs to know it is 114 days away, and the rounder number is
  /// the one they can act on.
  String? remaining(DateTime? targetDate, DateTime today) {
    if (targetDate == null) return null;
    final strings = labels.strings;

    final days = daysBetween(today, targetDate);
    if (days < 0) return strings.goalTimingDatePassed;
    if (days == 0) return strings.dateToday;
    if (days == 1) return strings.goalTimingTomorrow;
    if (days < 31) return strings.goalTimingDays(days);

    final months = (days / 30.44).round();
    if (months <= 1) return strings.goalTimingAboutAMonth;
    if (months < 12) return strings.goalTimingMonths(months);

    final years = (days / 365.25).round();
    if (years <= 1) return strings.goalTimingAboutAYear;
    return strings.goalTimingYears(years);
  }

  /// The dashboard's one-line context for a goal.
  ///
  /// A target date is the more useful fact when there is one; otherwise
  /// the month it started says how long this has been going.
  String caption(DateTime? targetDate, DateTime createdAt, DateTime today) {
    if (targetDate != null) {
      return labels.strings.goalTimingTarget(labels.monthAndYear(targetDate));
    }
    return labels.strings.goalTimingStarted(labels.monthName(createdAt));
  }
}

import '../../reports/domain/report_period.dart';

/// Which window a question is about.
///
/// The names and the phrases below mirror `assistant.period_of` on the
/// server, deliberately and exactly. `tests/test_api_assistant.py`
/// reads this file and fails if the two drift, because two readings of
/// one question is the thing this project does not do: a demo build
/// that understood "mwezi uliopita" differently from a connected one
/// would be a second product.
enum QuestionPeriod {
  thisMonth,
  lastMonth,
  thisYear,
  lastYear,
  thisWeek,
  lastWeek,
  today,
  yesterday,
  dayBefore;

  /// The window this names, around [now].
  ReportPeriod window(DateTime now) => switch (this) {
    QuestionPeriod.thisMonth => ReportPeriod.month(now),
    QuestionPeriod.lastMonth => ReportPeriod.month(now).previous(),
    QuestionPeriod.thisYear => ReportPeriod.year(now),
    QuestionPeriod.lastYear => ReportPeriod.year(now).previous(),
    QuestionPeriod.thisWeek => ReportPeriod.week(now),
    QuestionPeriod.lastWeek => ReportPeriod.week(now).previous(),
    QuestionPeriod.today => ReportPeriod.today(now),
    QuestionPeriod.yesterday => ReportPeriod.today(
      now.subtract(const Duration(days: 1)),
    ),
    QuestionPeriod.dayBefore => ReportPeriod.today(
      now.subtract(const Duration(days: 2)),
    ),
  };

  /// Whether the window has not finished yet.
  ///
  /// What lets an answer say "so far" about a month that is still
  /// running and keeps it from saying so about one that has ended.
  bool isRunning(DateTime now) => switch (this) {
    QuestionPeriod.thisMonth ||
    QuestionPeriod.thisYear ||
    QuestionPeriod.thisWeek ||
    QuestionPeriod.today => true,
    _ => false,
  };
}

/// What a question names, longest phrase first.
///
/// Order is behaviour, and the Kiswahili is why: "mwaka jana" is last
/// year and contains "jana", which on its own is yesterday. A shorter
/// phrase matched first would turn a question about last year into a
/// question about one day. The same trap sits in "wiki iliyopita"
/// against "iliyopita", and in "mwezi jana" against "jana".
const periodPhrases = <(String, QuestionPeriod)>[
  // Year
  ('mwaka uliopita', QuestionPeriod.lastYear),
  ('mwaka jana', QuestionPeriod.lastYear),
  ('last year', QuestionPeriod.lastYear),
  ('mwaka huu', QuestionPeriod.thisYear),
  ('this year', QuestionPeriod.thisYear),
  // Month
  ('mwezi uliopita', QuestionPeriod.lastMonth),
  ('mwezi jana', QuestionPeriod.lastMonth),
  ('last month', QuestionPeriod.lastMonth),
  ('mwezi huu', QuestionPeriod.thisMonth),
  ('this month', QuestionPeriod.thisMonth),
  // Week
  ('wiki iliyopita', QuestionPeriod.lastWeek),
  ('wiki jana', QuestionPeriod.lastWeek),
  ('last week', QuestionPeriod.lastWeek),
  ('wiki hii', QuestionPeriod.thisWeek),
  ('this week', QuestionPeriod.thisWeek),
  // Day. "Juzi" is the day before yesterday, not yesterday — the same
  // distinction the voice reader already makes about a date.
  ('day before yesterday', QuestionPeriod.dayBefore),
  ('juzi', QuestionPeriod.dayBefore),
  ('yesterday', QuestionPeriod.yesterday),
  ('jana', QuestionPeriod.yesterday),
  ('today', QuestionPeriod.today),
  ('leo', QuestionPeriod.today),
];

/// The period the question asks about, or null when it names none.
///
/// Null is not an error and not a default: it means the question said
/// nothing about when, and what to do about that belongs to the caller.
/// The demo matcher reads it as this month, which is what somebody who
/// asks "nimetumia kiasi gani?" means.
///
/// Two periods named also reads as null — "compare this year with last
/// year" is a comparison, not a question about either one of them, and
/// taking the first would answer half of it.
QuestionPeriod? periodOf(String question) {
  var text = question.toLowerCase();
  final found = <QuestionPeriod>[];

  for (final (phrase, period) in periodPhrases) {
    // Whole words, because the short ones sit inside longer ones: "leo"
    // in Galileo and Napoleon, "jana" in Ljubljana.
    final pattern = RegExp('\\b${RegExp.escape(phrase)}\\b');
    if (pattern.hasMatch(text)) {
      // Blank what matched so a shorter phrase inside it cannot claim
      // the same words again.
      text = text.replaceAll(pattern, ' ');
      if (!found.contains(period)) found.add(period);
    }
  }

  return found.length == 1 ? found.first : null;
}

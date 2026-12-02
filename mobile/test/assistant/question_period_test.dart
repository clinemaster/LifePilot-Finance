import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/assistant/domain/question_period.dart';

/// A Thursday, so the week boundaries are not the month's.
final DateTime today = DateTime(2026, 11, 26, 15, 30);

void main() {
  group('the period a question names', () {
    const cases = <String, QuestionPeriod>{
      'How much did I spend last month?': QuestionPeriod.lastMonth,
      'Nimetumia kiasi gani mwezi uliopita?': QuestionPeriod.lastMonth,
      'Nimetumia kiasi gani mwezi jana?': QuestionPeriod.lastMonth,
      'How much did I spend this month?': QuestionPeriod.thisMonth,
      'Nimetumia kiasi gani mwezi huu?': QuestionPeriod.thisMonth,
      'What did I earn last year?': QuestionPeriod.lastYear,
      'Nimeingiza kiasi gani mwaka jana?': QuestionPeriod.lastYear,
      'Nimeingiza kiasi gani mwaka uliopita?': QuestionPeriod.lastYear,
      'How much did I spend this year?': QuestionPeriod.thisYear,
      'Nimetumia kiasi gani mwaka huu?': QuestionPeriod.thisYear,
      'What did I spend last week?': QuestionPeriod.lastWeek,
      'Nimetumia kiasi gani wiki iliyopita?': QuestionPeriod.lastWeek,
      'Nimetumia kiasi gani wiki hii?': QuestionPeriod.thisWeek,
      'What did I spend yesterday?': QuestionPeriod.yesterday,
      'Nimetumia kiasi gani jana?': QuestionPeriod.yesterday,
      'Nimetumia kiasi gani juzi?': QuestionPeriod.dayBefore,
      'Nimetumia kiasi gani leo?': QuestionPeriod.today,
    };

    cases.forEach((question, expected) {
      test('reads "$question"', () {
        expect(periodOf(question), expected);
      });
    });

    test('mwaka jana is last year, not the jana inside it', () {
      // Longest phrase first, and the matched words blanked so a
      // shorter one cannot claim them again.
      expect(periodOf('Nimeingiza kiasi gani mwaka jana?'),
          QuestionPeriod.lastYear);
      expect(periodOf('Nimetumia kiasi gani wiki iliyopita?'),
          QuestionPeriod.lastWeek);
    });

    test('a period word inside another word is not a period', () {
      expect(periodOf('Tell me about Napoleon and Ljubljana'), isNull);
      expect(periodOf('What about Galileo?'), isNull);
    });

    test('naming no period reads as null', () {
      expect(periodOf('How much did I spend?'), isNull);
      expect(periodOf('Nimetumia kiasi gani?'), isNull);
      expect(periodOf('Habari za fedha zangu?'), isNull);
    });

    test('naming two periods reads as null', () {
      // A comparison, not a question about either one of them.
      expect(periodOf('Compare my income this year with last year.'), isNull);
      expect(periodOf('Linganisha mwezi huu na mwezi uliopita'), isNull);
    });
  });

  group('the window it resolves to', () {
    void expectWindow(
      QuestionPeriod period,
      DateTime start,
      DateTime end,
    ) {
      final window = period.window(today);
      expect(window.start, start, reason: '$period start');
      expect(window.end, end, reason: '$period end');
    }

    test('months run from the first to the last', () {
      expectWindow(
        QuestionPeriod.thisMonth,
        DateTime(2026, 11, 1),
        DateTime(2026, 11, 30),
      );
      expectWindow(
        QuestionPeriod.lastMonth,
        DateTime(2026, 10, 1),
        DateTime(2026, 10, 31),
      );
    });

    test('weeks run Monday to Sunday', () {
      expectWindow(
        QuestionPeriod.thisWeek,
        DateTime(2026, 11, 23),
        DateTime(2026, 11, 29),
      );
      expectWindow(
        QuestionPeriod.lastWeek,
        DateTime(2026, 11, 16),
        DateTime(2026, 11, 22),
      );
    });

    test('years run from January to December', () {
      expectWindow(
        QuestionPeriod.thisYear,
        DateTime(2026, 1, 1),
        DateTime(2026, 12, 31),
      );
      expectWindow(
        QuestionPeriod.lastYear,
        DateTime(2025, 1, 1),
        DateTime(2025, 12, 31),
      );
    });

    test('days are one day', () {
      expectWindow(
        QuestionPeriod.today,
        DateTime(2026, 11, 26),
        DateTime(2026, 11, 26),
      );
      expectWindow(
        QuestionPeriod.yesterday,
        DateTime(2026, 11, 25),
        DateTime(2026, 11, 25),
      );
      // Juzi is the day before yesterday, not yesterday.
      expectWindow(
        QuestionPeriod.dayBefore,
        DateTime(2026, 11, 24),
        DateTime(2026, 11, 24),
      );
    });
  });

  group('whether the window has finished', () {
    test('the current ones are still running', () {
      for (final period in [
        QuestionPeriod.thisMonth,
        QuestionPeriod.thisYear,
        QuestionPeriod.thisWeek,
        QuestionPeriod.today,
      ]) {
        expect(period.isRunning(today), isTrue, reason: '$period');
      }
    });

    test('the past ones have not', () {
      for (final period in [
        QuestionPeriod.lastMonth,
        QuestionPeriod.lastYear,
        QuestionPeriod.lastWeek,
        QuestionPeriod.yesterday,
        QuestionPeriod.dayBefore,
      ]) {
        expect(period.isRunning(today), isFalse, reason: '$period');
      }
    });
  });
}

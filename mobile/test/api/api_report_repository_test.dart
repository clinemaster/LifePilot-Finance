import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/reports/data/api_report_repository.dart';
import 'package:lifepilot_finance/features/reports/domain/report_period.dart';

import 'fake_backend.dart';

final DateTime today = DateTime(2026, 11, 17, 9);

ApiReportRepository repositoryOver(FakeBackend backend) =>
    ApiReportRepository(client: backend.apiClient(), now: () => today);

void main() {
  group('the window it asks for', () {
    Future<Map<String, String>> paramsFor(ReportPeriod period) async {
      final backend = FakeBackend()
        ..endpoint('reports/summary', wireReportSummary());
      await repositoryOver(backend).report(period);
      return backend.requestsTo('reports/summary').last.url.queryParameters;
    }

    test('a month goes as a kind and an anchor', () async {
      // Not as two dates the app worked out: where a month ends is a
      // decision, and two sides making it independently will disagree.
      final params = await paramsFor(ReportPeriod.monthOf(2026, 11));

      expect(params['period'], 'month');
      expect(params['anchor'], '2026-11-01');
      expect(params.containsKey('from'), isFalse);
    });

    test('a week, a day and a year name themselves', () async {
      expect(
        (await paramsFor(ReportPeriod.week(today)))['period'],
        'week',
      );
      expect((await paramsFor(ReportPeriod.today(today)))['period'], 'day');
      expect((await paramsFor(ReportPeriod.yearOf(2026)))['period'], 'year');
    });

    test('a custom range sends both ends', () async {
      final params = await paramsFor(
        ReportPeriod.custom(
          from: DateTime(2026, 11, 3),
          to: DateTime(2026, 11, 9),
        ),
      );

      expect(params['period'], 'custom');
      expect(params['from'], '2026-11-03');
      expect(params['to'], '2026-11-09');
    });

    test('every request says what day it is on the device', () async {
      // The phone is where the user is; the server has no way to know
      // which day they are in.
      final params = await paramsFor(ReportPeriod.monthOf(2026, 11));

      expect(params['today'], '2026-11-17');
    });
  });

  group('reading a report', () {
    test('takes the totals as computed', () async {
      final backend = FakeBackend()
        ..endpoint(
          'reports/summary',
          wireReportSummary(
            totals: wireTotals(income: 1900000, expense: 501500, count: 5),
          ),
        );

      final report = await repositoryOver(
        backend,
      ).report(ReportPeriod.monthOf(2026, 11));

      expect(report.income.minorUnits, 1900000);
      expect(report.expenses.minorUnits, 501500);
      expect(report.net.minorUnits, 1398500);
      expect(report.transactionCount, 5);
    });

    test('keeps whole-unit currencies whole', () async {
      final backend = FakeBackend()
        ..endpoint('reports/summary', wireReportSummary());

      final report = await repositoryOver(
        backend,
      ).report(ReportPeriod.monthOf(2026, 11));

      expect(report.income.currency.decimalDigits, 0);
      expect(report.income.format(), 'TSh 1,900,000');
    });

    test('takes each category share as sent', () async {
      // The division happened on the server, where an empty period is an
      // empty list rather than a division by zero.
      final backend = FakeBackend()
        ..endpoint(
          'reports/summary',
          wireReportSummary(
            categories: [
              wireSlice(category: 'housing', label: 'Housing', amount: 450000, share: 0.9, rank: 1),
              wireSlice(category: 'food', label: 'Food', amount: 51500, share: 0.1, rank: 2, count: 3),
            ],
          ),
        );

      final report = await repositoryOver(
        backend,
      ).report(ReportPeriod.monthOf(2026, 11));

      expect(report.categories.first.label, 'Housing');
      expect(report.categories.first.share, 0.9);
      expect(report.categories.first.percent, 90);
      expect(report.categories.last.transactionCount, 3);
    });

    test('an empty period has no categories and no crash', () async {
      final backend = FakeBackend()
        ..endpoint(
          'reports/summary',
          wireReportSummary(totals: wireTotals(), categories: [], points: []),
        );

      final report = await repositoryOver(
        backend,
      ).report(ReportPeriod.monthOf(2020, 4));

      expect(report.isEmpty, isTrue);
      expect(report.categories, isEmpty);
    });

    test('says when the window has not finished', () async {
      final backend = FakeBackend()
        ..endpoint('reports/summary', wireReportSummary(isInProgress: true));

      final report = await repositoryOver(
        backend,
      ).report(ReportPeriod.monthOf(2026, 11));

      expect(report.isInProgress, isTrue);
    });
  });

  group('the trend columns', () {
    test('a week is labelled by weekday', () async {
      final backend = FakeBackend()
        ..endpoint(
          'reports/summary',
          wireReportSummary(
            kind: 'week',
            from: '2026-11-16',
            to: '2026-11-22',
            points: [
              for (var day = 16; day <= 22; day++)
                wirePoint(
                  from: '2026-11-${day.toString().padLeft(2, '0')}',
                  expense: day <= 17 ? 1000 : null,
                ),
            ],
          ),
        );

      final report = await repositoryOver(backend).report(
        ReportPeriod.week(DateTime(2026, 11, 17)),
      );

      expect(report.points.map((p) => p.label).toList(), [
        'Mon',
        'Tue',
        'Wed',
        'Thu',
        'Fri',
        'Sat',
        'Sun',
      ]);
    });

    test('a year is labelled by month and keeps its month number', () async {
      // The number is what lets tapping a bar open that month.
      final backend = FakeBackend()
        ..endpoint(
          'reports/summary',
          wireReportSummary(
            kind: 'year',
            from: '2026-01-01',
            to: '2026-12-31',
            points: [
              for (var month = 1; month <= 12; month++)
                wirePoint(
                  from: '2026-${month.toString().padLeft(2, '0')}-01',
                  to: '2026-${month.toString().padLeft(2, '0')}-28',
                  month: month,
                  expense: month == 3 ? 5000 : null,
                ),
            ],
          ),
        );

      final report = await repositoryOver(
        backend,
      ).report(ReportPeriod.yearOf(2026));

      expect(report.points.length, 12);
      expect(report.points.first.label, 'Jan');
      expect(report.points.last.label, 'Dec');
      expect(report.points[2].monthOfYear, 3);
    });

    test('a null column stays null', () async {
      // A gap in the line, not a zero: a day with no records is not a
      // day on which nothing was spent.
      final backend = FakeBackend()
        ..endpoint(
          'reports/summary',
          wireReportSummary(
            points: [
              wirePoint(from: '2026-11-01', to: '2026-11-05', expense: 1000, income: 0),
              wirePoint(from: '2026-11-06', to: '2026-11-10'),
            ],
          ),
        );

      final report = await repositoryOver(
        backend,
      ).report(ReportPeriod.monthOf(2026, 11));

      expect(report.points.first.isEmpty, isFalse);
      expect(report.points.last.isEmpty, isTrue);
    });

    test('a month column is labelled by its day range', () async {
      final backend = FakeBackend()
        ..endpoint(
          'reports/summary',
          wireReportSummary(
            points: [wirePoint(from: '2026-11-01', to: '2026-11-05', expense: 1)],
          ),
        );

      final report = await repositoryOver(
        backend,
      ).report(ReportPeriod.monthOf(2026, 11));

      // No month name: the title above the chart already says November,
      // and six labels with "Nov" on each collide on a phone.
      expect(report.points.single.label, '1–5');
    });
  });

  group('the metrics', () {
    test('are formatted from the figures the server sent', () async {
      final backend = FakeBackend()
        ..endpoint(
          'reports/summary',
          wireReportSummary(
            metrics: {
              'transaction_count': 7,
              'daily_average_expense_minor': 16717,
              'daily_average_income_minor': 0,
              'largest_category': 'food',
              'largest_category_share': 0.42,
            },
          ),
        );

      final report = await repositoryOver(
        backend,
      ).report(ReportPeriod.monthOf(2026, 11));

      final labels = report.metrics.map((m) => m.label).toList();
      expect(labels, contains('Transactions'));
      expect(labels, contains('Average day'));

      final average = report.metrics.firstWhere((m) => m.label == 'Average day');
      expect(average.value, 'TSh 16,717');
    });

    test('a year gets monthly averages instead of a daily one', () async {
      final backend = FakeBackend()
        ..endpoint(
          'reports/summary',
          wireReportSummary(
            kind: 'year',
            from: '2026-01-01',
            to: '2026-12-31',
            metrics: {
              'transaction_count': 40,
              'monthly_average_expense_minor': 275000,
              'monthly_average_income_minor': 850000,
              'largest_category': 'food',
              'largest_category_share': 0.5,
            },
          ),
        );

      final report = await repositoryOver(
        backend,
      ).report(ReportPeriod.yearOf(2026));

      final labels = report.metrics.map((m) => m.label).toList();
      expect(labels.where((l) => l == 'Average month').length, 2);
      expect(labels, isNot(contains('Average day')));
    });
  });

  group('comparing years', () {
    FakeBackend twoYears() => FakeBackend()
      ..endpoint('reports/comparison', {
        'currency': 'TZS',
        'currency_digits': 0,
        'earlier': {
          'period': {'kind': 'year', 'from': '2025-01-01', 'to': '2025-12-31', 'days': 365},
          'totals': wireTotals(income: 1000000, expense: 500000, count: 10),
          'is_complete': true,
        },
        'later': {
          'period': {'kind': 'year', 'from': '2026-01-01', 'to': '2026-12-31', 'days': 365},
          'totals': wireTotals(income: 1500000, expense: 400000, count: 12),
          'is_complete': false,
        },
        'lines': [
          {
            'key': 'income',
            'earlier_minor': 1000000,
            'later_minor': 1500000,
            'delta_minor': 500000,
            'percent_change': 0.5,
          },
          {
            'key': 'expense',
            'earlier_minor': 500000,
            'later_minor': 400000,
            'delta_minor': -100000,
            'percent_change': -0.2,
          },
          {
            'key': 'net',
            'earlier_minor': 500000,
            'later_minor': 1100000,
            'delta_minor': 600000,
            'percent_change': 1.2,
          },
        ],
        'categories': [
          {
            'category': 'housing',
            'label': 'Housing',
            'earlier_minor': 400000,
            'later_minor': 0,
            'delta_minor': -400000,
            'percent_change': -1.0,
          },
        ],
      });

    test('reads both sides and the movement', () async {
      final comparison = await repositoryOver(twoYears()).compareYears(2025, 2026);

      final income = comparison.lines.first;
      expect(income.label, 'Income');
      expect(income.earlier.minorUnits, 1000000);
      expect(income.later.minorUnits, 1500000);
      expect(income.delta.minorUnits, 500000);
      expect(income.percentChange, 0.5);
    });

    test('knows that spending up is not good news', () async {
      // Income up and spending up must not wear the same colour.
      final comparison = await repositoryOver(twoYears()).compareYears(2025, 2026);

      final income = comparison.lines.firstWhere((l) => l.label == 'Income');
      final spending = comparison.lines.firstWhere((l) => l.label == 'Spending');

      expect(income.higherIsBetter, isTrue);
      expect(spending.higherIsBetter, isFalse);
      // Spending fell, which is favourable.
      expect(spending.isFavourable, isTrue);
    });

    test('carries whether each year is comparable', () async {
      final comparison = await repositoryOver(twoYears()).compareYears(2025, 2026);

      expect(comparison.earlierIsComplete, isTrue);
      expect(comparison.laterIsComplete, isFalse);
      expect(comparison.isTrustworthy, isFalse);
    });

    test('a null percentage stays null', () async {
      final backend = FakeBackend()
        ..endpoint('reports/comparison', {
          'currency': 'TZS',
          'earlier': {'totals': wireTotals(), 'is_complete': false},
          'later': {'totals': wireTotals(income: 100), 'is_complete': true},
          'lines': [
            {
              'key': 'income',
              'earlier_minor': 0,
              'later_minor': 100,
              'delta_minor': 100,
              'percent_change': null,
            },
          ],
          'categories': [],
        });

      final comparison = await repositoryOver(backend).compareYears(2025, 2026);

      expect(comparison.lines.single.percentChange, isNull);
    });

    test('compares categories too', () async {
      final comparison = await repositoryOver(twoYears()).compareYears(2025, 2026);

      expect(comparison.categories.single.label, 'Housing');
      expect(comparison.categories.single.later.minorUnits, 0);
    });
  });

  group('the years that hold records', () {
    test('come from the server', () async {
      final backend = FakeBackend()
        ..endpoint('reports/years', {
          'results': [2026, 2025, 2023],
        });

      expect(await repositoryOver(backend).yearsWithData(), [2026, 2025, 2023]);
    });

    test('an empty ledger has none', () async {
      final backend = FakeBackend()..endpoint('reports/years', {'results': []});

      expect(await repositoryOver(backend).yearsWithData(), isEmpty);
    });
  });
}

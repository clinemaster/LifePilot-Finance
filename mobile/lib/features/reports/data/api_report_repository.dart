import '../../../core/api/api_client.dart';
import '../../../core/money/money.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/l10n/category_labels.dart';
import '../../../core/l10n/date_labels.dart';
import '../domain/report_data.dart';
import '../domain/report_period.dart';
import '../domain/report_repository.dart';

/// Reports, from the server.
///
/// ## What arrives and what is made here
///
/// Every figure arrives: the totals, the per-category amounts and their
/// shares, the ranking, the trend buckets and the averages were all
/// computed by `lifepilot.services` in Python. Architecture Rule 1, and
/// `test/transactions/architecture_test.dart` fails the build if this file
/// starts dividing anything.
///
/// What is made here is wording. "Mon", "Nov", "1–5", "Average day" and
/// the captions under each metric are language, and language belongs on
/// the side that knows which language the user reads. The server sends
/// dates and numbers; this turns them into labels.
///
/// ## Why the period is sent as a kind and an anchor
///
/// Rather than as two dates the app worked out itself. Where a week starts
/// and where a month ends are decisions, and if both sides make them
/// independently they will disagree one day — in the last hour of a month,
/// in a timezone nobody tested. The server decides and says what it
/// decided; `today` goes with the request because the device is where the
/// user actually is.
class ApiReportRepository implements ReportRepository {
  ApiReportRepository({
    required this.client,
    required this.now,
    DateLabels? labels,
  }) : labels = labels ?? DateLabels.fallback;

  final ApiClient client;
  final DateTime Function() now;

  /// How dates become words. Optional so a unit test can build the
  /// repository without wiring up localisation; every provider in the
  /// app passes the user's own language.
  final DateLabels labels;

  /// The words the metric labels are written in.
  AppStrings get strings => labels.strings;

  @override
  Future<ReportData> report(ReportPeriod period) async {
    final body = await client.get('/reports/summary/', query: _windowFor(period));

    return _reportFrom(body, period);
  }

  @override
  Future<List<int>> yearsWithData() async {
    final body = await client.get('/reports/years/');

    return (body['results'] as List<Object?>? ?? const [])
        .whereType<int>()
        .toList();
  }

  @override
  Future<YearComparison> compareYears(int earlier, int later) async {
    final body = await client.get(
      '/reports/comparison/',
      query: {
        'period': 'year',
        'earlier': '$earlier',
        'later': '$later',
        'today': _dateOnly(now()),
      },
    );

    return _comparisonFrom(body, earlier, later);
  }

  // ------------------------------------------------------------- requests

  Map<String, String?> _windowFor(ReportPeriod period) => {
    'period': switch (period.kind) {
      ReportPeriodKind.today => 'day',
      ReportPeriodKind.week => 'week',
      ReportPeriodKind.month => 'month',
      ReportPeriodKind.year => 'year',
      ReportPeriodKind.custom => 'custom',
    },
    if (period.kind == ReportPeriodKind.custom) ...{
      'from': _dateOnly(period.start),
      'to': _dateOnly(period.end),
    } else
      'anchor': _dateOnly(period.anchor),
    'today': _dateOnly(now()),
  };

  static String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  // -------------------------------------------------------------- reading

  ReportData _reportFrom(Map<String, dynamic> body, ReportPeriod period) {
    final currency = _currencyFor('${body['currency']}');
    final totals = body['totals'] as Map<String, dynamic>? ?? const {};

    final categories = (body['categories'] as List<Object?>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((entry) => _sliceFrom(entry, currency))
        .toList();

    return ReportData(
      income: Money(_int(totals['income_minor']), currency: currency),
      expenses: Money(_int(totals['expense_minor']), currency: currency),
      net: Money(_int(totals['net_minor']), currency: currency),
      transactionCount: _int(totals['count']),
      categories: categories,
      points: _pointsFrom(body, period),
      metrics: _metricsFrom(body, period, categories, currency),
      isInProgress: body['is_in_progress'] == true,
    );
  }

  CategorySlice _sliceFrom(Map<String, dynamic> entry, Currency currency) =>
      CategorySlice(
        categoryId: '${entry['category']}',
        label: '${entry['label']}',
        amount: Money(_int(entry['amount_minor']), currency: currency),
        // The share was divided on the server, where a period with no
        // spending is an empty list rather than a division by zero.
        share: _double(entry['share']),
        rank: _int(entry['rank']),
        transactionCount: _int(entry['count']),
      );

  /// The trend columns, labelled for the window they belong to.
  ///
  /// The server says which days each column covers and what fell in it;
  /// the labels are built here because "Mon" and "Nov" are words.
  List<ReportPoint> _pointsFrom(
    Map<String, dynamic> body,
    ReportPeriod period,
  ) {
    final raw = (body['points'] as List<Object?>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();

    final spansMonths =
        period.start.month != period.end.month ||
        period.start.year != period.end.year;

    return [
      for (final entry in raw)
        () {
          final from = DateTime.parse('${entry['from']}');
          final to = DateTime.parse('${entry['to']}');
          final month = entry['month'] as int?;

          return ReportPoint(
            label: switch (period.kind) {
              ReportPeriodKind.year => ReportPeriod.shortMonthName(month ?? 1),
              ReportPeriodKind.week => ReportPeriod.weekdayName(from),
              _ when from == to =>
                spansMonths ? labels.short(from) : '${from.day}',
              _ =>
                '${from.day}–${to.day}'
                    '${spansMonths ? ' ${ReportPeriod.shortMonthName(to.month)}' : ''}',
            },
            income: entry['income_minor'] as int?,
            expenses: entry['expense_minor'] as int?,
            monthOfYear: month,
          );
        }(),
    ];
  }

  /// The secondary figures, worded.
  ///
  /// The same four the screen has always shown, in the same order. Every
  /// number in them came off the wire; what happens here is `Money.format`
  /// and a caption.
  List<ReportMetric> _metricsFrom(
    Map<String, dynamic> body,
    ReportPeriod period,
    List<CategorySlice> categories,
    Currency currency,
  ) {
    final metrics = body['metrics'] as Map<String, dynamic>? ?? const {};

    final out = <ReportMetric>[
      ReportMetric(
        label: strings.metricTransactions,
        value: '${_int(metrics['transaction_count'])}',
        caption: strings.metricInThisPeriod,
      ),
    ];

    if (period.kind == ReportPeriodKind.year) {
      out
        ..add(
          ReportMetric(
            label: strings.metricAverageMonth,
            value: Money(
              _int(metrics['monthly_average_expense_minor']),
              currency: currency,
            ).format(),
            caption: strings.metricSpending,
          ),
        )
        ..add(
          ReportMetric(
            label: strings.metricAverageMonth,
            value: Money(
              _int(metrics['monthly_average_income_minor']),
              currency: currency,
            ).format(),
            caption: strings.metricIncome,
          ),
        );
    } else {
      out.add(
        ReportMetric(
          label: strings.metricAverageDay,
          value: Money(
            _int(metrics['daily_average_expense_minor']),
            currency: currency,
          ).format(),
          caption: strings.metricSpending,
        ),
      );
    }

    if (categories.isNotEmpty) {
      out.add(
        ReportMetric(
          label: strings.metricBiggestCategory,
          value: CategoryLabels.of(
            strings,
            categories.first.categoryId,
            fallback: categories.first.label,
          ),
          caption: strings.metricShareOfSpending(categories.first.percent),
        ),
      );
    }

    return out;
  }

  YearComparison _comparisonFrom(
    Map<String, dynamic> body,
    int earlier,
    int later,
  ) {
    final currency = _currencyFor('${body['currency']}');

    const labels = {'income': 'Income', 'expense': 'Spending', 'net': 'Net'};

    final lines = [
      for (final entry in (body['lines'] as List<Object?>? ?? const [])
          .whereType<Map<String, dynamic>>())
        _lineFrom(
          entry,
          currency,
          label: labels['${entry['key']}'] ?? '${entry['key']}',
          // Income up is good news; spending up is not, and the two must
          // not wear the same colour. Net follows income.
          higherIsBetter: entry['key'] != 'expense',
        ),
    ];

    final categories = [
      for (final entry in (body['categories'] as List<Object?>? ?? const [])
          .whereType<Map<String, dynamic>>())
        _lineFrom(
          entry,
          currency,
          label: '${entry['label']}',
          higherIsBetter: false,
        ),
    ];

    final earlierSide = body['earlier'] as Map<String, dynamic>? ?? const {};
    final laterSide = body['later'] as Map<String, dynamic>? ?? const {};

    return YearComparison(
      earlierYear: earlier,
      laterYear: later,
      lines: lines,
      categories: categories,
      earlierIsComplete: earlierSide['is_complete'] == true,
      laterIsComplete: laterSide['is_complete'] == true,
    );
  }

  ComparisonLine _lineFrom(
    Map<String, dynamic> entry,
    Currency currency, {
    required String label,
    required bool higherIsBetter,
  }) => ComparisonLine(
    label: label,
    earlier: Money(_int(entry['earlier_minor']), currency: currency),
    later: Money(_int(entry['later_minor']), currency: currency),
    delta: Money(_int(entry['delta_minor']), currency: currency),
    // Null where the server said a percentage would mislead: a zero
    // baseline has no "up 100%".
    percentChange: entry['percent_change'] == null
        ? null
        : _double(entry['percent_change']),
    higherIsBetter: higherIsBetter,
  );

  /// The currency for [code].
  ///
  /// `Currency.byCode` rather than a loop of its own: this walked
  /// `Currency.supported` and fell back to `Currency.tzs` until
  /// Release 2 Phase L, which was one of fifteen copies of the same
  /// six lines — and a mislabelling bug once the catalogue grew to
  /// 155, because an unrecognised code came back as shillings.
  static Currency _currencyFor(String? code) =>
      Currency.byCode(code ?? '');

  static int _int(Object? value) => switch (value) {
    final int number => number,
    final String text => int.tryParse(text) ?? 0,
    _ => 0,
  };

  static double _double(Object? value) => switch (value) {
    final double number => number,
    final int number => number.toDouble(),
    final String text => double.tryParse(text) ?? 0,
    _ => 0,
  };
}

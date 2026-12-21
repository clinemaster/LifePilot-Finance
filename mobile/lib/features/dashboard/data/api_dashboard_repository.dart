import '../../../core/api/api_client.dart';
import '../../../core/money/money.dart';
import '../../budgets/domain/budget_repository.dart';
import '../../reports/domain/report_period.dart';
import '../../savings/domain/goal_timing.dart';
import '../../savings/domain/savings_repository.dart';
import '../../../core/l10n/date_labels.dart';
import '../domain/dashboard_data.dart';
import '../domain/dashboard_period.dart';
import '../domain/dashboard_repository.dart';
import 'dashboard_previews.dart' as previews;

/// The dashboard, from the server.
///
/// ## One request, not six
///
/// Everything the screen renders for the selected period arrives in a
/// single answer: the totals, the trend and the recent list. Six parallel
/// fetches would be six chances to fail and six spinners to coordinate on
/// a screen whose whole job is to be glanceable.
///
/// ## Real money and local plans, kept apart
///
/// The income, expenses, net, trend and recent activity are real: they
/// come from the ledger on the server. The budget and savings previews do
/// not — there is no backend for either yet, so they come from the same
/// on-device repositories they always did.
///
/// Mixing the two silently is the trap: a budget card showing real
/// spending against a limit stored on the phone looks exactly like a real
/// budget. So the two sections say where their figures come from whenever
/// the transactions beside them are live — see the dashboard screen. When
/// budgets and goals get endpoints of their own, those lines go with the
/// `budgets` and `savings` parameters here.
class ApiDashboardRepository implements DashboardRepository {
  ApiDashboardRepository({
    required this.client,
    required this.now,
    required this.budgets,
    required this.savings,
    DateLabels? labels,
  }) : labels = labels ?? DateLabels.fallback;

  final ApiClient client;
  final DateTime Function() now;

  /// How dates become words. Optional so a unit test can build the
  /// repository without wiring up localisation; every provider in the
  /// app passes the user's own language.
  final DateLabels labels;

  /// Still on-device. See the class comment.
  final BudgetRepository budgets;
  final SavingsRepository savings;

  @override
  Future<DashboardData> load(DashboardPeriod period) async {
    final body = await client.get(
      '/dashboard/summary/',
      query: {
        'period': switch (period.kind) {
          PeriodKind.thisMonth => 'month',
          PeriodKind.thisYear => 'year',
          PeriodKind.custom => 'custom',
        },
        // The two presets are relative to the device's today, which is
        // also what the server is told, so "this month" means the month
        // the user is actually in rather than the server's.
        if (period.kind == PeriodKind.custom) ...{
          'from': _dateOnly(period.start ?? now()),
          'to': _dateOnly(period.end ?? now()),
        } else
          'anchor': _dateOnly(now()),
        'today': _dateOnly(now()),
      },
    );

    final currency = _currencyFor('${body['currency']}');
    final totals = body['totals'] as Map<String, dynamic>? ?? const {};

    // The two previews are fetched alongside rather than after: they are
    // independent, and waiting for one before starting the other would
    // add a round trip to a screen that is meant to appear at once.
    final overviews = await Future.wait([
      _budgetOverview(period),
      _savingsOverview(),
    ]);

    return DashboardData(
      income: Money(_int(totals['income_minor']), currency: currency),
      expenses: Money(_int(totals['expense_minor']), currency: currency),
      net: Money(_int(totals['net_minor']), currency: currency),
      trend: _trendFrom(body, period, currency),
      budget: overviews[0] as BudgetOverview?,
      savings: overviews[1] as SavingsOverview?,
      recentTransactions: _recentFrom(body, currency),
    );
  }

  /// The chart.
  ///
  /// The server decided the columns and what fell in each; the labels are
  /// built here, because "Nov" and "1–5" are words. A null stays null:
  /// a month that has not happened is a gap in the line, not a zero.
  TrendSeries _trendFrom(
    Map<String, dynamic> body,
    DashboardPeriod period,
    Currency currency,
  ) {
    final points = (body['points'] as List<Object?>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();

    // Whether the window crosses a month, read from the columns the
    // server sent rather than from the period: the two presets carry no
    // dates of their own, and a label reading "1–5 Nov" six times over
    // one month is noise the title above already covers.
    final first = points.isEmpty
        ? null
        : DateTime.parse('${points.first['from']}');
    final last = points.isEmpty ? null : DateTime.parse('${points.last['to']}');
    final spansMonths =
        first == null ||
        last == null ||
        first.month != last.month ||
        first.year != last.year;

    return TrendSeries(
      labels: [
        for (final point in points)
          () {
            final from = DateTime.parse('${point['from']}');
            final to = DateTime.parse('${point['to']}');
            final month = point['month'] as int?;

            if (month != null) return ReportPeriod.shortMonthName(month);
            if (from == to) {
              return spansMonths ? labels.short(from) : '${from.day}';
            }
            return '${from.day}–${to.day}'
                '${spansMonths ? ' ${ReportPeriod.shortMonthName(to.month)}' : ''}';
          }(),
      ],
      income: [for (final point in points) point['income_minor'] as int?],
      expenses: [for (final point in points) point['expense_minor'] as int?],
    );
  }

  List<TransactionSummary> _recentFrom(
    Map<String, dynamic> body,
    Currency fallback,
  ) {
    final today = now();

    return [
      for (final row in (body['recent'] as List<Object?>? ?? const [])
          .whereType<Map<String, dynamic>>())
        TransactionSummary(
          id: '${row['id']}',
          description: '${row['description'] ?? ''}'.isEmpty
              ? '${row['category_label']}'
              : '${row['description']}',
          category: '${row['category_label']}',
          amount: Money(
            _int(row['amount_minor']),
            currency: _currencyFor('${row['currency']}'),
          ),
          date: labels.rowLabel(
            DateTime.parse('${row['date']}'),
            today,
          ),
        ),
    ];
  }

  // ------------------------------------------------- still on this phone

  /// The budget card, or nothing.
  ///
  /// Two ways it comes back null, and both are ordinary. The user has no
  /// budget for the month — the section invites them to set one. Or the
  /// preview could not be built: the budgets repository derives its
  /// spending from the reporting repository, which on a connected build
  /// means another request, and that request can fail on its own.
  ///
  /// A secondary card must not take the screen down with it. The income,
  /// expenses and net are the dashboard; losing the budget preview costs
  /// a card, and losing the whole screen because of it would cost the
  /// figures the user actually opened the app for.
  Future<BudgetOverview?> _budgetOverview(DashboardPeriod period) async {
    // The same rule the on-device dashboard uses: a monthly limit means
    // nothing against a year, so the card is only offered for a month.
    if (period.kind != PeriodKind.thisMonth) return null;

    try {
      return await previews.budgetOverview(budgets: budgets, today: now());
    } on Object {
      return null;
    }
  }

  Future<SavingsOverview?> _savingsOverview() async {
    try {
      return await previews.savingsOverview(
        savings: savings,
        today: now(),
        timing: GoalTiming(labels),
      );
    } on Object {
      return null;
    }
  }

  static String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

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
}

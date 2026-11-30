import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/category_labels.dart';
import '../../../core/l10n/date_labels.dart';
import '../../../core/l10n/strings.dart';
import 'app_notification.dart';

/// A notice's words, written in the language the reader is in *now*.
///
/// ## Why the server does not just send the sentence
///
/// It does send one — in English, for the CLI and the web dashboard,
/// which have no translation files. But a notice is written once and
/// read later, and the language in force when it was written is not
/// necessarily the one in force when it is read. Someone who switches
/// to Kiswahili should not be left with an inbox of English history.
///
/// So the server sends a [AppNotification.template] naming the shape of
/// the sentence and [AppNotification.params] carrying its parts — a
/// category id, a percentage, a month — and this writes the words.
///
/// ## And when it cannot
///
/// A template this build has never heard of falls back to the server's
/// own sentence. A newer backend that grows a tenth notice shape should
/// show its words in English rather than show nothing, and the figures
/// in it are the server's either way.
class NoticeWording {
  const NoticeWording(this.strings, this.labels);

  factory NoticeWording.of(BuildContext context) =>
      NoticeWording(context.strings, DateLabels.of(context));

  final AppStrings strings;
  final DateLabels labels;

  /// The headline.
  String title(AppNotification notice) =>
      _title(notice) ?? notice.title;

  /// The sentence under it.
  String body(AppNotification notice) => _body(notice) ?? notice.body;

  /// The headline with no figures in it, for a lock screen.
  String quietTitle(AppNotification notice) => switch (notice.kind) {
    NoticeKind.budget || NoticeKind.budgetPeriod when _isBudgetAlert(notice) =>
      strings.noticeQuietBudgetTitle,
    NoticeKind.savingsMilestone => strings.noticeQuietSavingsTitle,
    // These two name a month and nothing else, so the plain title is
    // already quiet: hiding it would hide information that costs the
    // user nothing to have on a lock screen.
    NoticeKind.monthlySummary ||
    NoticeKind.budgetPeriod => title(notice),
    _ => notice.quietTitle.isEmpty
        ? strings.noticeQuietGenericTitle
        : notice.quietTitle,
  };

  /// The sentence with no figures in it.
  String quietBody(AppNotification notice) => switch (notice.kind) {
    NoticeKind.budget => strings.noticeQuietBudgetBody,
    NoticeKind.savingsMilestone => strings.noticeQuietSavingsBody,
    NoticeKind.monthlySummary => strings.noticeQuietSummaryBody,
    NoticeKind.budgetPeriod => strings.noticeQuietPeriodBody,
    _ => notice.quietBody.isEmpty
        ? strings.noticeQuietGenericBody
        : notice.quietBody,
  };

  /// True for the kinds whose quiet title is the generic one.
  bool _isBudgetAlert(AppNotification notice) =>
      notice.kind == NoticeKind.budget;

  String? _title(AppNotification notice) {
    final params = notice.params;

    return switch (notice.template) {
      'budget_over' || 'budget_past' => strings.noticeBudgetOverTitle(
        _budgetName(params),
      ),
      'budget_near' => strings.noticeBudgetNearTitle(_budgetName(params)),
      'budget_approaching' => strings.noticeBudgetApproachingTitle(
        _budgetName(params),
        _int(params['percent']),
      ),
      'savings_complete' => strings.noticeSavingsCompleteTitle(
        _text(params['goal']),
      ),
      'savings_progress' => strings.noticeSavingsProgressTitle(
        _text(params['goal']),
        _int(params['percent']),
      ),
      'summary_plain' || 'summary_with_top' => strings.noticeSummaryTitle(
        _monthName(params['month']),
      ),
      'period_budgets' => strings.noticePeriodBudgetsTitle(
        _monthName(params['month']),
      ),
      _ => null,
    };
  }

  String? _body(AppNotification notice) {
    final params = notice.params;

    return switch (notice.template) {
      'budget_over' => strings.noticeBudgetOverBody(_budgetName(params)),
      'budget_past' => strings.noticeBudgetPastBody(_budgetName(params)),
      'budget_near' || 'budget_approaching' => strings.noticeBudgetUsedBody(
        _int(params['percent']),
        _budgetName(params),
      ),
      'savings_complete' => strings.noticeSavingsCompleteBody(
        _text(params['goal']),
      ),
      'savings_progress' => strings.noticeSavingsProgressBody(
        _int(params['percent']),
        _text(params['goal']),
      ),
      'summary_plain' => _summaryBody(params),
      'summary_with_top' =>
        _summaryBody(params) +
            strings.noticeSummaryTopSuffix(
              CategoryLabels.of(strings, _text(params['top'])),
            ),
      'period_budgets' => strings.noticePeriodBudgetsBody(
        _int(params['count']),
      ),
      _ => null,
    };
  }

  String _summaryBody(Map<String, Object?> params) => strings.noticeSummaryBody(
    _text(params['income']),
    _text(params['expense']),
  );

  /// The budget's name: a category, or the word for the whole month.
  String _budgetName(Map<String, Object?> params) {
    final id = _text(params['category']);
    if (id.isEmpty) return strings.noticeBudgetOverallName;
    return CategoryLabels.of(strings, id);
  }

  /// "2026-11" as a month name, or whatever came through if it is not a
  /// month key — a server that sends something else should not blank
  /// the card.
  String _monthName(Object? value) {
    final text = _text(value);
    final parts = text.split('-');
    if (parts.length < 2) return text;

    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    if (year == null || month == null || month < 1 || month > 12) return text;

    return labels.monthAndYear(DateTime(year, month));
  }

  static String _text(Object? value) => value == null ? '' : '$value';

  static int _int(Object? value) => switch (value) {
    final int number => number,
    final num number => number.round(),
    final String text => int.tryParse(text) ?? 0,
    _ => 0,
  };
}

import '../../../core/l10n/strings.dart';

/// Questions worth asking, grouped the way a user thinks about money.
///
/// ## Why the suggestions are the product
///
/// Nobody knows what a financial assistant can answer until they see a
/// question it handles. An empty box with a cursor in it gets one
/// hesitant question and then abandonment; four groups of real questions
/// teach the shape of what this thing is for in a glance — and every one
/// of these is answered from what the user has actually recorded.
class SuggestionGroup {
  const SuggestionGroup({required this.title, required this.questions});

  final String title;
  final List<String> questions;

  /// The questions this group adds beyond the quick picks, so the
  /// welcome screen never shows the same chip twice.
  List<String> remaining(AppStrings strings) => [
    for (final question in questions)
      if (!opening(strings).contains(question)) question,
  ];

  /// The full set, in the order the screen shows them.
  ///
  /// Written in the reader's own language, and sent that way: the
  /// server reads both, so a Kiswahili chip asks a Kiswahili question
  /// and gets a Kiswahili answer. A chip someone cannot read is not a
  /// suggestion, it is decoration.
  static List<SuggestionGroup> all(AppStrings strings) => [
    SuggestionGroup(
      title: strings.asstGroupSpending,
      questions: [
        strings.askSpendThisMonth,
        strings.askBiggestCategory,
        strings.askReduceExpenses,
      ],
    ),
    SuggestionGroup(
      title: strings.asstGroupIncome,
      questions: [strings.askEarnThisMonth, strings.askCompareIncome],
    ),
    SuggestionGroup(
      title: strings.asstGroupBudgets,
      questions: [strings.askWithinBudget, strings.askBudgetNearLimit],
    ),
    SuggestionGroup(
      title: strings.asstGroupSavings,
      questions: [strings.askSavedThisYear, strings.askReachGoalFaster],
    ),
    SuggestionGroup(
      title: strings.asstGroupOverview,
      questions: [strings.askSummary, strings.askWhatChanged],
    ),
  ];

  /// The handful shown on the welcome screen, one from each area so the
  /// range is visible without a wall of chips.
  static List<String> opening(AppStrings strings) => [
    strings.askSpendThisMonth,
    strings.askWithinBudget,
    strings.askSavedThisYear,
    strings.askSummary,
  ];
}

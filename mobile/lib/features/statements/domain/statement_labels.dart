import '../../../core/l10n/strings.dart';
import 'statement.dart';

/// What a statement's sections and notes are called.
///
/// ## Why the app has these at all, when the server already translates
///
/// Because the **mock** has no reader to translate for. The server words
/// a section in the language that asked — `statements.label_for` with the
/// request's tongue — so unlike an audit event this is not R78's shape,
/// and an API build could have shown `section.label` and stopped. A build
/// with no backend could not: a mock that wrote English would make the
/// Kiswahili review build a build nobody can read, and the review build
/// is the one every screen in this product is designed in.
///
/// That is the inbox's lesson exactly. `mock_notification_repository`
/// sends **templates and params, not sentences**, so a notice is
/// reviewable in Kiswahili without a translated string in the mock, and
/// `notice_wording.dart` writes the words. This is the same pair.
///
/// ## Which wins
///
/// **This build's word, when it has one** — `EventLabels`' rule, reached
/// by a different road. The server's label is the fallback, which is what
/// makes a **newer server's** section readable rather than blank: a
/// section this build has never heard of arrives as the server's own
/// sentence rather than as a key.
///
/// `tests/test_api_statements.py` holds the other side — every key
/// `statements.LABELS` declares for a section has a sentence here, so the
/// fallback is for a server ahead of the app and never for this one.
abstract final class StatementLabels {
  const StatementLabels._();

  /// The name of a section, preferring this build's own words.
  static String section(
    AppStrings strings,
    String key, {
    String fallback = '',
  }) {
    final known = StatementLabels.known(strings, key);
    if (known != null) return known;

    final sent = fallback.trim();
    if (sent.isNotEmpty) return sent;

    // Neither side has words for it. The key is poor reading and it is
    // honest, and §10's rule is that a figure must never go missing from
    // a total for want of a label.
    return key;
  }

  /// This build's own name for a section, or null for one it does not know.
  static String? known(AppStrings strings, String key) =>
      switch (key.trim().toLowerCase()) {
        // Income (§3). `statements.INCOME_GROUPS`.
        'earned' => strings.stmtSectionEarned,
        'assets' => strings.stmtSectionAssetIncome,
        'support' => strings.stmtSectionSupport,
        // Expenses (§3). `statements.EXPENSE_GROUPS`.
        'everyday' => strings.stmtSectionEveryday,
        'home' => strings.stmtSectionHome,
        'people' => strings.stmtSectionPeople,
        'obligations' => strings.stmtSectionObligations,
        // Shared by both sides of the income statement, which is why it
        // is one key rather than two: the server has one too.
        'other' => strings.stmtSectionOther,
        // What is held (§4). `statements.ASSET_SECTIONS`.
        'cash' => strings.stmtSectionCash,
        'bank' => strings.stmtSectionBank,
        'savings' => strings.stmtSectionSavings,
        'property' => strings.stmtSectionProperty,
        'vehicles' => strings.stmtSectionVehicles,
        'other_assets' => strings.stmtSectionOtherAssets,
        // What is owed (§4). `statements.LIABILITY_SECTIONS`.
        'loans' => strings.stmtSectionLoans,
        'mortgages' => strings.stmtSectionMortgages,
        'cards' => strings.stmtSectionCards,
        'other_debts' => strings.stmtSectionOtherDebts,
        _ => null,
      };

  /// §10's note, preferring this build's own sentence.
  ///
  /// The counts are the server's and the sentences are the app's, which
  /// is the only division that works: a count is a fact about somebody's
  /// ledger and a sentence is a fact about their language.
  static String note(AppStrings strings, StatementNote found) {
    final known = switch (found.kind) {
      StatementNote.unposted => strings.stmtNoteUnposted(found.count),
      StatementNote.staleValuation => strings.stmtNoteStaleValuation(
        found.count,
      ),
      StatementNote.unconverted => strings.stmtNoteUnconverted(found.code),
      StatementNote.outOfBalance => strings.stmtNoteOutOfBalance,
      _ => null,
    };
    if (known != null) return known;

    final sent = found.note.trim();
    return sent.isNotEmpty ? sent : found.kind;
  }

  /// What to call a kind of window, for the picker and the heading.
  static String period(AppStrings strings, String kind) =>
      switch (kind.trim().toLowerCase()) {
        StatementPeriods.month => strings.stmtPeriodMonth,
        StatementPeriods.quarter => strings.stmtPeriodQuarter,
        StatementPeriods.half => strings.stmtPeriodHalf,
        StatementPeriods.year => strings.stmtPeriodYear,
        StatementPeriods.months => strings.stmtPeriodMonths,
        StatementPeriods.custom => strings.stmtPeriodCustom,
        _ => kind,
      };

  /// What a figure in a saved copy is called (§9).
  ///
  /// The server decides which figures a kind of statement has and sends
  /// them as a map, so these are read by name rather than by position —
  /// and a name this build does not know still shows, as itself.
  static String figure(AppStrings strings, String name) =>
      switch (name.trim().toLowerCase()) {
        'total_income_minor' => strings.stmtTotalIncome,
        'total_expenses_minor' => strings.stmtTotalExpenses,
        'net_minor' => strings.stmtNet,
        'total_assets_minor' => strings.stmtTotalAssets,
        'total_liabilities_minor' => strings.stmtTotalLiabilities,
        'net_worth_minor' => strings.stmtNetWorth,
        _ => name,
      };
}

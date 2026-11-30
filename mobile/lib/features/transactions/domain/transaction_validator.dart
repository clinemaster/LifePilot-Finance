import '../../../core/l10n/strings.dart';
import '../../../core/money/money.dart';

/// Validation for the transaction form.
///
/// Pure functions returning a user-facing message, or `null` when the value
/// is acceptable — the same shape the design system's fields take for their
/// `error` parameter, so a screen passes the result straight through.
///
/// Frontend validation only: it catches mistakes before the user moves
/// on. The server will validate again when there is one.
///
/// Every message-producing function takes the string table. A validator
/// that held its own English would be the one part of a form that did
/// not change language with the rest of it.
abstract final class TransactionValidator {
  /// A hard ceiling, so a mistyped amount is caught rather than stored.
  ///
  /// Ten billion shillings is roughly four million US dollars — far beyond
  /// any personal transaction, and low enough to catch the common slip of
  /// holding a key down.
  static const int maxMinorUnits = 10000000000;

  static const int maxDescriptionLength = 120;

  /// The amount. Required, positive, and within reason.
  ///
  /// [minorUnits] is null when the field is empty or unparseable, which the
  /// amount field reports for us — so this does not re-parse text.
  static String? amount(
    AppStrings strings,
    int? minorUnits, {
    Currency currency = Currency.tzs,
  }) {
    if (minorUnits == null) return strings.validateAmountRequired;
    if (minorUnits <= 0) return strings.validateAmountPositive;
    if (minorUnits > maxMinorUnits) return strings.validateAmountTooLarge;
    return null;
  }

  /// The category. Required, because an uncategorised transaction makes
  /// every later screen that groups by category quietly wrong.
  static String? category(AppStrings strings, String? categoryId) =>
      (categoryId ?? '').isEmpty ? strings.validateCategoryRequired : null;

  /// The date. Required, and not in the future.
  ///
  /// A future date is almost always a typo in the year, and allowing it
  /// would put entries above "Today" in a list sorted newest first, where
  /// they look like a rendering fault.
  static String? date(
    AppStrings strings,
    DateTime? value, {
    required DateTime today,
  }) {
    if (value == null) return strings.validateDateRequired;

    final day = DateTime(value.year, value.month, value.day);
    final reference = DateTime(today.year, today.month, today.day);
    if (day.isAfter(reference)) return strings.validateDateNotFuture;

    return null;
  }

  /// The note. Optional, but bounded so one long paste cannot break the
  /// row layout everywhere the description is shown.
  static String? description(AppStrings strings, String? value) {
    final text = (value ?? '').trim();
    if (text.length > maxDescriptionLength) {
      return strings.validateTooLong(maxDescriptionLength);
    }
    return null;
  }

  /// Whether the form as a whole may be saved.
  ///
  /// Expressed through the field validators rather than repeating their
  /// rules, so the Save button cannot fall out of step with the errors
  /// shown under the fields.
  static bool canSave({
    required AppStrings strings,
    required int? minorUnits,
    required String? categoryId,
    required DateTime? date,
    required String? description,
    required DateTime today,
  }) =>
      amount(strings, minorUnits) == null &&
      category(strings, categoryId) == null &&
      date_(strings, date, today) == null &&
      TransactionValidator.description(strings, description) == null;

  /// `date` is shadowed by the parameter above, so [canSave] reaches it
  /// through this.
  static String? date_(AppStrings strings, DateTime? value, DateTime today) =>
      date(strings, value, today: today);
}

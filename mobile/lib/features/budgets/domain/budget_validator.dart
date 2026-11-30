import '../../../core/l10n/category_labels.dart';
import '../../../core/l10n/strings.dart';
import 'budget.dart';

/// Validation for the budget form.
///
/// Pure functions returning a user-facing message, or `null` when the
/// value is acceptable — the shape the design system's fields take, so a
/// screen passes the result straight through.
abstract final class BudgetValidator {
  /// A hard ceiling, catching a held-down key rather than a real plan.
  static const int maxMinorUnits = 10000000000;

  static const int maxDescriptionLength = 80;

  /// The limit. Required and positive.
  ///
  /// Zero is rejected rather than treated as "no spending allowed": a
  /// budget of nothing is almost always a half-typed number, and the way
  /// to plan for no spending in a category is not to budget it.
  static String? amount(AppStrings strings, int? minorUnits) {
    if (minorUnits == null) return strings.validateAmountRequired;
    if (minorUnits <= 0) return strings.validateAmountPositive;
    if (minorUnits > maxMinorUnits) return strings.validateAmountTooLarge;
    return null;
  }

  /// The category. Required for a category budget, meaningless otherwise.
  static String? category(
    AppStrings strings,
    BudgetKind kind,
    String? categoryId,
  ) {
    if (kind == BudgetKind.overall) return null;
    return (categoryId ?? '').isEmpty
        ? strings.validateCategoryRequired
        : null;
  }

  static String? description(AppStrings strings, String? value) {
    final text = (value ?? '').trim();
    if (text.length > maxDescriptionLength) {
      return strings.validateTooLong(maxDescriptionLength);
    }
    return null;
  }

  /// Whether the month already has a budget this one would duplicate.
  ///
  /// Two budgets for the same category in the same month cannot both be
  /// the plan, and the arithmetic below them would double-count. Caught
  /// here, where it can be explained, rather than by letting the list
  /// show two bars for Food.
  static String? duplicate({
    required AppStrings strings,
    required BudgetKind kind,
    required String? categoryId,
    required List<Budget> existing,
    String? editingId,
  }) {
    for (final budget in existing) {
      if (budget.id == editingId) continue;
      if (budget.kind != kind) continue;

      if (kind == BudgetKind.overall) {
        return strings.budgetDuplicateOverall;
      }
      if (budget.categoryId == categoryId) {
        return strings.budgetDuplicateCategory(
          CategoryLabels.of(
            strings,
            budget.categoryId ?? '',
            fallback: budget.categoryLabel,
          ),
        );
      }
    }
    return null;
  }

  /// Whether the form as a whole may be saved.
  static bool canSave({
    required AppStrings strings,
    required BudgetKind kind,
    required int? minorUnits,
    required String? categoryId,
    required String? description,
    required List<Budget> existing,
    String? editingId,
  }) =>
      amount(strings, minorUnits) == null &&
      category(strings, kind, categoryId) == null &&
      BudgetValidator.description(strings, description) == null &&
      duplicate(
            strings: strings,
            kind: kind,
            categoryId: categoryId,
            existing: existing,
            editingId: editingId,
          ) ==
          null;
}

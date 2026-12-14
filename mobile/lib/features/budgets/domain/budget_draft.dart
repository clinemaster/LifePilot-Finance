import 'budget.dart';

/// A budget that is not finished yet.
///
/// The same idea as `TransactionDraft` and here for the same reason: a
/// draft comes from somewhere that may not know every field — a spoken
/// sentence today — and the form fills in the rest. A [Budget] is a limit
/// somebody set; this is what is known so far.
class BudgetDraft {
  const BudgetDraft({
    this.kind = BudgetKind.category,
    this.limitMinorUnits,
    this.currency,
    this.categoryId,
    this.categoryLabel,
    this.month,
  });

  /// A limit on one category, or a limit on everything.
  ///
  /// Never null, because the honest reading of a sentence that named no
  /// category is a category budget whose category has still to be chosen
  /// — which is a marked field and a picker, not a third kind of budget.
  /// That is the server's **D403**, and the app agrees with it rather
  /// than modelling its own answer.
  final BudgetKind kind;

  /// Integer minor units, always a positive magnitude. A budget has no
  /// side of the ledger: it covers expenses only.
  final int? limitMinorUnits;

  final String? currency;

  final String? categoryId;
  final String? categoryLabel;

  /// "YYYY-MM", or null for a budget the sentence said stands every
  /// month.
  ///
  /// **Null is what the server said, not what this app can keep.** F2a's
  /// first version of this comment claimed `Budget.isRecurring` already
  /// treated a monthless plan that way; that property is the *engine's*
  /// `BudgetPlan.isRecurring`, and the app's [Budget] has no standing
  /// idea at all — `year` and `month` are required and
  /// `ApiBudgetRepository.create` always sends one.
  ///
  /// So a null here is carried faithfully and resolved by the screen
  /// that saves, which shows the month it will actually use and says
  /// why. Risk **R111** is the gap; `SpokenBudgetScreen` is where it is
  /// made visible rather than silent.
  final String? month;

  bool get isOverall => kind == BudgetKind.overall;

  bool get hasLimit => limitMinorUnits != null;

  bool get hasCategory => (categoryId ?? '').isNotEmpty;

  /// Whether this could be saved without anyone filling anything in.
  bool get isComplete => hasLimit && (isOverall || hasCategory);

  BudgetDraft copyWith({
    BudgetKind? kind,
    int? limitMinorUnits,
    bool clearLimit = false,
    String? currency,
    String? categoryId,
    String? categoryLabel,
    bool clearCategory = false,
    String? month,
    bool clearMonth = false,
  }) => BudgetDraft(
    kind: kind ?? this.kind,
    limitMinorUnits: clearLimit
        ? null
        : (limitMinorUnits ?? this.limitMinorUnits),
    currency: currency ?? this.currency,
    categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
    categoryLabel: clearCategory ? null : (categoryLabel ?? this.categoryLabel),
    month: clearMonth ? null : (month ?? this.month),
  );

  @override
  bool operator ==(Object other) =>
      other is BudgetDraft &&
      other.kind == kind &&
      other.limitMinorUnits == limitMinorUnits &&
      other.currency == currency &&
      other.categoryId == categoryId &&
      other.categoryLabel == categoryLabel &&
      other.month == month;

  @override
  int get hashCode => Object.hash(
    kind,
    limitMinorUnits,
    currency,
    categoryId,
    categoryLabel,
    month,
  );
}

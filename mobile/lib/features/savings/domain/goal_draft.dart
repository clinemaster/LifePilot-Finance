/// A savings goal that is not finished yet.
///
/// The same idea as `TransactionDraft` and `BudgetDraft`: what is known
/// so far, from somewhere that may not know everything. A [SavingsGoal]
/// is something somebody is saving towards; this is the start of one.
class GoalDraft {
  const GoalDraft({
    this.name = '',
    this.targetMinorUnits,
    this.currency,
    this.targetDate,
  });

  /// What the money is for, in the user's own words.
  ///
  /// Never invented — empty when the sentence did not say. A name that
  /// *was* found is reported as **placed** rather than certain, which is
  /// the server's **D402**: pulling a noun phrase out of free speech is
  /// not something a rule reader can do the way it reads an amount, so
  /// the user is asked to look at this field every time.
  final String name;

  /// Integer minor units, always positive.
  final int? targetMinorUnits;

  final String? currency;

  /// When they want it by, or null.
  ///
  /// **Null is not a gap.** A goal with no date is a goal all the same —
  /// "when I can" is how most emergency funds are actually saved — so
  /// silence about a deadline is not uncertainty. Only a deadline that
  /// was *spoken* and could not be placed is.
  final DateTime? targetDate;

  bool get hasName => name.trim().isNotEmpty;

  bool get hasTarget => targetMinorUnits != null;

  /// Whether this could be saved without anyone filling anything in.
  ///
  /// The two fields the engine requires. A date is optional and the
  /// currency has a default, so neither can block it.
  bool get isComplete => hasName && hasTarget;

  GoalDraft copyWith({
    String? name,
    int? targetMinorUnits,
    bool clearTarget = false,
    String? currency,
    DateTime? targetDate,
    bool clearTargetDate = false,
  }) => GoalDraft(
    name: name ?? this.name,
    targetMinorUnits: clearTarget
        ? null
        : (targetMinorUnits ?? this.targetMinorUnits),
    currency: currency ?? this.currency,
    targetDate: clearTargetDate ? null : (targetDate ?? this.targetDate),
  );

  @override
  bool operator ==(Object other) =>
      other is GoalDraft &&
      other.name == name &&
      other.targetMinorUnits == targetMinorUnits &&
      other.currency == currency &&
      other.targetDate == targetDate;

  @override
  int get hashCode =>
      Object.hash(name, targetMinorUnits, currency, targetDate);
}

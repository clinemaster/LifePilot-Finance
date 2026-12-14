import '../../../core/l10n/strings.dart';
import '../../budgets/domain/budget_draft.dart';
import '../../savings/domain/goal_draft.dart';
import 'spoken_draft.dart';
import 'voice_extraction.dart';

/// What was understood from a sentence about a limit.
///
/// Nothing here is saved on its own. The screen presents it as a
/// suggestion, the user confirms it, and only then does a budget exist —
/// which matters more than it looks: a budget nobody set changes what
/// this app calls overspending.
class SpokenBudget implements SpokenDraft {
  const SpokenBudget({
    required this.transcript,
    required this.draft,
    this.uncertain = const {},
    this.questions = const {},
    this.warnings = const [],
    this.textLeftServer = false,
  });

  @override
  final VoiceTranscript transcript;

  /// What was understood, as far as it went.
  final BudgetDraft draft;

  @override
  final Set<VoiceField> uncertain;

  @override
  final Map<VoiceField, String> questions;

  @override
  final List<String> warnings;

  @override
  final bool textLeftServer;

  @override
  String questionFor(VoiceField field, AppStrings strings) =>
      questions[field] ?? field.question(strings);

  bool isUncertainAbout(VoiceField field) => uncertain.contains(field);

  /// Whether this could go straight to saving.
  ///
  /// The limit, and the category when there is one to have. The month is
  /// never required — null means a budget that stands every month, which
  /// is the default rather than an unanswered question.
  @override
  bool get isReadyToSave =>
      draft.isComplete &&
      !uncertain.contains(VoiceField.amount) &&
      (draft.isOverall || !uncertain.contains(VoiceField.category));

  /// The fields worth putting in front of the user, in reading order.
  @override
  List<VoiceField> get needsReview => [
    for (final field in _order)
      if (uncertain.contains(field)) field,
  ];

  /// Reading order for a budget's card, which is not the enum's order.
  static const List<VoiceField> _order = [
    VoiceField.amount,
    VoiceField.category,
    VoiceField.month,
    VoiceField.currency,
  ];

  SpokenBudget copyWith({
    VoiceTranscript? transcript,
    BudgetDraft? draft,
    Set<VoiceField>? uncertain,
    Map<VoiceField, String>? questions,
    List<String>? warnings,
    bool? textLeftServer,
  }) => SpokenBudget(
    transcript: transcript ?? this.transcript,
    draft: draft ?? this.draft,
    uncertain: uncertain ?? this.uncertain,
    questions: questions ?? this.questions,
    warnings: warnings ?? this.warnings,
    textLeftServer: textLeftServer ?? this.textLeftServer,
  );
}

/// What was understood from a sentence about something being saved for.
///
/// Nothing here is saved on its own either, and the reason is different
/// from the budget's: a goal nobody set is a promise somebody did not
/// make.
class SpokenGoal implements SpokenDraft {
  const SpokenGoal({
    required this.transcript,
    required this.draft,
    this.uncertain = const {},
    this.questions = const {},
    this.warnings = const [],
    this.textLeftServer = false,
    this.nameWasPlaced = false,
  });

  @override
  final VoiceTranscript transcript;

  final GoalDraft draft;

  @override
  final Set<VoiceField> uncertain;

  @override
  final Map<VoiceField, String> questions;

  @override
  final List<String> warnings;

  @override
  final bool textLeftServer;

  /// Whether the name is a phrase the reader lifted out of the sentence.
  ///
  /// **Not the same as uncertain, and that distinction is the feature.**
  /// The server reports a found name at `medium` confidence — *placed*,
  /// the level a transaction's `other` category has used since Phase 1:
  /// put somewhere, but only because nothing else fitted. Marking it
  /// uncertain instead would make [isReadyToSave] false for every goal
  /// there could ever be.
  ///
  /// So the screen highlights it and the save button still works. The
  /// user looks at one field rather than being blocked on it.
  final bool nameWasPlaced;

  @override
  String questionFor(VoiceField field, AppStrings strings) =>
      questions[field] ?? field.question(strings);

  bool isUncertainAbout(VoiceField field) => uncertain.contains(field);

  @override
  bool get isReadyToSave =>
      draft.isComplete &&
      !uncertain.contains(VoiceField.name) &&
      !uncertain.contains(VoiceField.target);

  @override
  List<VoiceField> get needsReview => [
    for (final field in _order)
      if (uncertain.contains(field)) field,
  ];

  static const List<VoiceField> _order = [
    VoiceField.name,
    VoiceField.target,
    VoiceField.deadline,
    VoiceField.currency,
  ];

  SpokenGoal copyWith({
    VoiceTranscript? transcript,
    GoalDraft? draft,
    Set<VoiceField>? uncertain,
    Map<VoiceField, String>? questions,
    List<String>? warnings,
    bool? textLeftServer,
    bool? nameWasPlaced,
  }) => SpokenGoal(
    transcript: transcript ?? this.transcript,
    draft: draft ?? this.draft,
    uncertain: uncertain ?? this.uncertain,
    questions: questions ?? this.questions,
    warnings: warnings ?? this.warnings,
    textLeftServer: textLeftServer ?? this.textLeftServer,
    nameWasPlaced: nameWasPlaced ?? this.nameWasPlaced,
  );
}

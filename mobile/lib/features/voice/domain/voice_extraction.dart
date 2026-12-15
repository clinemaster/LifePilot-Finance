import '../../../core/l10n/strings.dart';
import '../../transactions/domain/transaction_draft.dart';
import 'spoken_draft.dart';
import 'voice_language.dart';

/// What the speech service heard.
class VoiceTranscript {
  const VoiceTranscript({
    required this.text,
    required this.language,
    this.isEdited = false,
  });

  final String text;

  /// The language the service believes it heard, which with
  /// [VoiceLanguage.automatic] is the part it had to work out.
  final VoiceLanguage language;

  /// True once the user has corrected it by hand. Carried so the screen
  /// can stop calling it "what we heard" after the user has rewritten it.
  final bool isEdited;

  bool get isEmpty => text.trim().isEmpty;

  VoiceTranscript copyWith({
    String? text,
    bool? isEdited,
    VoiceLanguage? language,
  }) => VoiceTranscript(
    text: text ?? this.text,
    language: language ?? this.language,
    isEdited: isEdited ?? this.isEdited,
  );
}

/// A field the extraction could not fill confidently.
///
/// One enum across all three kinds of sentence, matching the server's
/// one `_ASKED` catalogue. A budget's limit and a transaction's payment
/// are both [amount] because that is the field each form posts, and a
/// goal's [target] is its own because `target_minor` is what the goals
/// endpoint takes — a review screen marks the field it is about to send.
enum VoiceField {
  type,
  amount,
  category,
  date,
  currency,
  description,

  /// A savings goal's own three.
  name,
  target,
  deadline,

  /// A budget's month, which is null for one that stands every month.
  month;

  String label(AppStrings strings) => switch (this) {
    VoiceField.type => strings.voiceFieldType,
    VoiceField.amount => strings.txnAmount,
    VoiceField.category => strings.txnCategory,
    VoiceField.date => strings.txnDate,
    VoiceField.currency => strings.currencyLabel,
    VoiceField.description => strings.txnDescription,
    VoiceField.name => strings.goalName,
    VoiceField.target => strings.goalTargetAmount,
    VoiceField.deadline => strings.goalTargetDate,
    VoiceField.month => strings.reportKindMonth,
  };

  /// What the user is asked, in their terms.
  ///
  /// Never "low confidence" or "parse failure": the user did nothing
  /// wrong, and the app is the one that did not understand.
  String question(AppStrings strings) => switch (this) {
    VoiceField.type => strings.voiceQuestionType,
    VoiceField.amount => strings.voiceQuestionAmount,
    VoiceField.category => strings.voiceQuestionCategory,
    VoiceField.date => strings.voiceQuestionDate,
    VoiceField.currency => strings.voiceQuestionCurrency,
    VoiceField.description => strings.voiceQuestionDescription,
    VoiceField.name => strings.voiceQuestionName,
    VoiceField.target => strings.voiceQuestionTarget,
    VoiceField.deadline => strings.voiceQuestionDeadline,
    VoiceField.month => strings.voiceQuestionMonth,
  };
}

/// What was understood from a transcript, and what was not.
///
/// ## Nothing here is saved on its own
///
/// Every field is a suggestion. The screen presents it as one, the user
/// confirms it, and only then does a transaction exist — a voice feature
/// that files money on its own is one people stop trusting the first time
/// it mishears.
class VoiceExtraction implements SpokenDraft {
  const VoiceExtraction({
    required this.transcript,
    required this.draft,
    this.uncertain = const {},
    this.questions = const {},
    this.warnings = const [],
    this.textLeftServer = false,
    this.isConfident = false,
  });

  @override
  final VoiceTranscript transcript;

  /// What was understood, as far as it went.
  final TransactionDraft draft;

  /// The fields the service is not sure about. The screen marks these and
  /// refuses to treat the draft as ready while any of them matter.
  @override
  final Set<VoiceField> uncertain;

  /// What to ask the user about each of them, as the server worded it.
  ///
  /// Taken from the response rather than built here so the wording lives
  /// in one place; [VoiceField.question] is the fallback for a field the
  /// server did not write a sentence for.
  @override
  final Map<VoiceField, String> questions;

  /// Anything worth saying that is not about one field — two currencies
  /// in one sentence, an amount that made no sense.
  @override
  final List<String> warnings;

  /// Whether the transcription left the server that read it.
  ///
  /// False with the rule reader, which runs in-process. Surfaced so a
  /// build configured with a third-party model can say so plainly
  /// instead of leaving the user to assume.
  @override
  final bool textLeftServer;

  /// Whether the **server** called its own reading high confidence.
  ///
  /// Release 2 Phase G, and the one thing the trusted-save setting is
  /// allowed to consult. Read from `confidence.overall` rather than
  /// worked out here, for the reason the rest of this class gives: the
  /// app does no reasoning about an extraction, and a second opinion
  /// formed with less information is worse than none.
  ///
  /// Not the same question as [isReadyToSave], which asks whether there
  /// is enough to save at all. A draft can be ready and still carry a
  /// category that was *placed* rather than recognised, and that is
  /// exactly the case a person should look at.
  final bool isConfident;

  /// What to ask about [field], preferring the server's wording.
  @override
  String questionFor(VoiceField field, AppStrings strings) =>
      questions[field] ?? field.question(strings);

  bool isUncertainAbout(VoiceField field) => uncertain.contains(field);

  /// Whether this could go straight to saving.
  ///
  /// A note is never required and a date always has a default, so only
  /// the three fields that decide what the record actually says can block
  /// it.
  @override
  bool get isReadyToSave =>
      draft.isComplete &&
      !uncertain.contains(VoiceField.amount) &&
      !uncertain.contains(VoiceField.category) &&
      !uncertain.contains(VoiceField.type);

  /// The fields worth putting in front of the user, in reading order.
  @override
  List<VoiceField> get needsReview => [
    for (final field in VoiceField.values)
      if (uncertain.contains(field)) field,
  ];

  VoiceExtraction copyWith({
    VoiceTranscript? transcript,
    TransactionDraft? draft,
    Set<VoiceField>? uncertain,
    Map<VoiceField, String>? questions,
    List<String>? warnings,
    bool? textLeftServer,
    bool? isConfident,
  }) => VoiceExtraction(
    transcript: transcript ?? this.transcript,
    draft: draft ?? this.draft,
    uncertain: uncertain ?? this.uncertain,
    questions: questions ?? this.questions,
    warnings: warnings ?? this.warnings,
    textLeftServer: textLeftServer ?? this.textLeftServer,
    isConfident: isConfident ?? this.isConfident,
  );
}

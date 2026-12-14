import '../../../core/l10n/strings.dart';
import 'voice_extraction.dart';

/// What any spoken sentence comes back as, whatever it was about.
///
/// ## Why there is an interface here at all
///
/// A transaction, a budget and a savings goal differ in what they
/// describe and not at all in how they were heard. Everything
/// [VoiceSession] and [SpokenEntryController] do — opening the
/// microphone, showing what was heard, letting the user correct it,
/// re-reading the correction, holding the review, refusing to save
/// twice — is identical for all three, and none of it needs to know
/// which one it is holding.
///
/// So the session holds this, the controller is written once, and only
/// the review card knows what it is looking at. The alternative was
/// three controllers with three copies of the microphone life cycle,
/// which is the one part of this feature that must not be written twice:
/// a second copy is a second place a microphone can be left open.
///
/// ## What is deliberately not here
///
/// No `draft`. The three carry different records and there is nothing
/// useful to say about them in common — a screen that has one of these
/// knows which kind it asked for, because it built the controller that
/// read it.
abstract interface class SpokenDraft {
  /// What was heard, and in which language.
  VoiceTranscript get transcript;

  /// The fields the server could not place.
  Set<VoiceField> get uncertain;

  /// What to ask about each of them, as the server worded it.
  Map<VoiceField, String> get questions;

  /// Anything worth saying that is not about one field.
  List<String> get warnings;

  /// Whether the sentence left the server that read it.
  bool get textLeftServer;

  /// Whether this could go straight to saving.
  bool get isReadyToSave;

  /// What to ask about [field], preferring the server's wording.
  String questionFor(VoiceField field, AppStrings strings);

  /// The fields worth putting in front of the user, in reading order.
  List<VoiceField> get needsReview;
}

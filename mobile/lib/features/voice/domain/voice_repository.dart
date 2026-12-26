import 'interpreted.dart';
import 'spoken_plan.dart';
import 'voice_extraction.dart';

/// Reading a transcript, and saying what it seems to describe.
///
/// ## Hearing and reading are two different jobs
///
/// [SpeechService] turns speech into words on the device; this turns
/// those words into a suggested transaction, on the server. They are
/// separate because the user sits between them: they see what was heard,
/// correct it if it is wrong, and only then is anything worked out from
/// it. One combined `speechToTransaction` call would make that
/// correction impossible, and correcting a misheard word is far easier
/// than correcting four fields derived from it.
///
/// ## And neither of them saves anything
///
/// What comes back is a suggestion. The user confirms it, and the save
/// is an ordinary request they make themselves.
///
/// ## Three readings, one repository
///
/// Release 2 Phase F. A budget sentence and a transaction sentence
/// differ in what they describe and not at all in how they are heard, so
/// the server put three readers behind one provider seam and this is the
/// same decision on this side of the wire. Three repositories would have
/// meant three copies of the refusal mapping, the device's date and the
/// unreachable sentence.
abstract interface class VoiceRepository {
  /// What [transcript] appears to describe, with the parts it is unsure
  /// of marked rather than guessed.
  Future<VoiceExtraction> extract(VoiceTranscript transcript);

  /// The same, for a sentence about a spending limit.
  Future<SpokenBudget> extractBudget(VoiceTranscript transcript);

  /// The same, for a sentence about something being saved for.
  Future<SpokenGoal> extractGoal(VoiceTranscript transcript);

  /// **Which** of the above a sentence is, and the reading for it.
  ///
  /// Phase 3, §2's Stage B. The three readers above each answer *read this
  /// as a transaction / a budget / a goal* — the screen chose which,
  /// because until this phase the user chose by tapping *Add expense* or
  /// *Create goal*. This asks the sentence itself, and then the server
  /// delegates to whichever of them belongs.
  ///
  /// A fourth method rather than a fourth reader: the question it answers
  /// is a different one, and a client that only ever opens the goal screen
  /// has no use for it.
  Future<Interpreted> interpret(VoiceTranscript transcript);
}

/// Thrown when a transcript could not be read at all.
///
/// Carries a sentence meant for the user, not a code: the screen shows
/// [message] as written.
class VoiceFailure implements Exception {
  const VoiceFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

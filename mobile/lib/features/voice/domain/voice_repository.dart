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
/// is an ordinary transaction request they make themselves.
abstract interface class VoiceRepository {
  /// What [transcript] appears to describe, with the parts it is unsure
  /// of marked rather than guessed.
  Future<VoiceExtraction> extract(VoiceTranscript transcript);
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

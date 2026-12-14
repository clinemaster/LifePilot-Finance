import 'speech_service.dart';
import 'spoken_draft.dart';
import 'voice_extraction.dart';
import 'voice_language.dart';

/// Where the user is in one attempt at speaking a record.
enum VoiceStage {
  /// Nothing has happened yet. The microphone is offered, not open.
  idle,

  /// Asking for permission, or asking the device what it can hear.
  /// Brief, but it is the one moment a system dialog can appear.
  preparing,

  /// The microphone is open.
  recording,

  /// Working out what was said.
  processing,

  /// There is a transcript, and the user can correct it before going on.
  transcribed,

  /// There is an extraction to review.
  review,

  /// Saving the confirmed transaction.
  saving,

  /// The microphone cannot be used: no permission, or no recogniser, or
  /// not this language. Different from [error] because the user's way
  /// out is different — Settings, or another language, or the keyboard.
  blocked,

  /// Something went wrong, said plainly.
  error;

  bool get isRecording => this == VoiceStage.recording;

  bool get isBusy =>
      this == VoiceStage.processing ||
      this == VoiceStage.saving ||
      this == VoiceStage.preparing;
}

/// One attempt at speaking a record, start to finish.
///
/// Held as a single immutable value rather than a handful of booleans, so
/// the screen renders one state and cannot show a spinner over a
/// transcript or a stop button when nothing is recording.
///
/// **The same nine stages serve a transaction, a budget and a goal.**
/// Release 2 Phase F added two more things somebody can speak and not one
/// new state, because none of hearing, correcting or reviewing depends on
/// what the sentence was about. [extraction] is a [SpokenDraft] for that
/// reason; the screen that built the controller knows which kind it asked
/// for.
class VoiceSession {
  const VoiceSession({
    this.stage = VoiceStage.idle,
    this.language = VoiceLanguage.automatic,
    this.elapsed = Duration.zero,
    this.heard = '',
    this.extraction,
    this.availability,
    this.blocker = SpeechBlocker.none,
    this.errorMessage,
  });

  final VoiceStage stage;
  final VoiceLanguage language;

  /// How long the microphone has been open. Shown so the user can see
  /// that something is happening even in silence.
  final Duration elapsed;

  /// What the recogniser has heard so far, revised as it listens.
  ///
  /// Shown while recording so the user can tell they are being picked
  /// up — the difference between a microphone that is working and one
  /// that is not is otherwise invisible until the end.
  final String heard;

  /// Present from [VoiceStage.transcribed] onward.
  final SpokenDraft? extraction;

  /// What the device said it can do, once asked.
  final SpeechAvailability? availability;

  /// Why the microphone cannot be used, when it cannot.
  final SpeechBlocker blocker;

  final String? errorMessage;

  VoiceTranscript? get transcript => extraction?.transcript;

  bool get hasHeardSomething => heard.trim().isNotEmpty;

  /// Whether the picker should offer this language.
  ///
  /// Automatic always; the other two only when the device actually has
  /// them. Offering Kiswahili on a phone that cannot hear it means a
  /// user speaking Kiswahili and getting English words back.
  bool canSpeak(VoiceLanguage candidate) =>
      availability?.supports(candidate) ?? true;

  /// mm:ss, which is all a recording this short ever needs.
  String get elapsedLabel {
    final minutes = elapsed.inMinutes;
    final seconds = elapsed.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  VoiceSession copyWith({
    VoiceStage? stage,
    VoiceLanguage? language,
    Duration? elapsed,
    String? heard,
    SpokenDraft? extraction,
    bool clearExtraction = false,
    SpeechAvailability? availability,
    SpeechBlocker? blocker,
    String? errorMessage,
    bool clearError = false,
  }) => VoiceSession(
    stage: stage ?? this.stage,
    language: language ?? this.language,
    elapsed: elapsed ?? this.elapsed,
    heard: heard ?? this.heard,
    extraction: clearExtraction ? null : (extraction ?? this.extraction),
    availability: availability ?? this.availability,
    blocker: blocker ?? this.blocker,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
  );
}

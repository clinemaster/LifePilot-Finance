import 'voice_language.dart';

/// The shared speech engine's session, as this app sees it.
///
/// Phase 2, over the endpoints Phase 1 built. Three small models and no
/// behaviour: `docs/SPEECH_ENGINE.md` is the contract and
/// `docs/API_REFERENCE.md` the payloads.
///
/// ## Why there is no stream model here
///
/// `POST /speech/sessions/{id}/start/` answers with the same `stream` shape
/// as `POST /recordings/{id}/live/` — by design, because Phase 1 built it
/// from the recorder's — so `LiveStream` in `features/meetings/domain/live.dart`
/// already reads it, credential rules and all. A second class for the same
/// JSON would be a second place to get the *key never goes in the start
/// message* rule right, and that rule has a date on it.

/// What a session is for.
///
/// The server's `session_type`, and the distinction it exists to enforce:
/// §6 of Phase 1 says a short dictation and a continuous meeting must not
/// be mixed, and they are charged, capped and configured apart.
enum SpeechSessionKind {
  /// Seconds of somebody dictating into a field.
  voiceInput,

  /// A meeting being recorded.
  meetingRecording;

  String get wire => switch (this) {
    SpeechSessionKind.voiceInput => 'voice_input',
    SpeechSessionKind.meetingRecording => 'meeting_recording',
  };
}

/// A session, as the server reports it.
///
/// Only the fields this app acts on. The server sends more — counts,
/// timestamps, a provider reference for reconciling a bill — and a model
/// that carried everything would be a model somebody has to keep in step
/// with a payload it does not read.
class SpeechSessionRecord {
  const SpeechSessionRecord({
    required this.id,
    required this.state,
    required this.transcriptionState,
    this.detectedLanguage = '',
    this.eventCount = 0,
    this.finalEventCount = 0,
    this.failureCode,
  });

  final String id;

  /// One of the server's eight. Held as the string it is rather than as an
  /// enum of this app's own, because what the app does with it is show a
  /// status and decide whether the session is over — and an enum would be
  /// a second vocabulary to keep in step for no gain. `isOpen` below is
  /// the only question asked of it.
  final String state;

  final String transcriptionState;

  /// What the engine found, where it says. Empty where it did not.
  final String detectedLanguage;

  final int eventCount;
  final int finalEventCount;

  /// A refusal code where it failed. Never shown — the sentence beside it
  /// is what a reader gets — but kept so a diagnostic line can name it.
  final String? failureCode;

  static const Set<String> _settled = {'completed', 'failed', 'cancelled'};

  bool get isOpen => !_settled.contains(state);

  /// Whether the session produced nothing at all, which is a real outcome
  /// rather than a failure: a microphone in a bag streams perfectly and
  /// says nothing.
  bool get heardNothing => transcriptionState == 'empty';
}

/// What came back when a session ended.
class DictationResult {
  const DictationResult({
    required this.text,
    this.nothingSpoken = false,
    this.detectedLanguage = '',
  });

  /// The finalised text, and nothing provisional.
  final String text;

  /// Said by the server rather than inferred from an empty string, so a
  /// screen can tell *nobody spoke* from *something went wrong*.
  final bool nothingSpoken;

  /// What the engine reported hearing, where it reported anything.
  ///
  /// Read off the session the finish answers with, rather than asked for in
  /// a second request: §4 asks that the detected language be shown, and the
  /// server already says it.
  final String detectedLanguage;
}

/// What this server can do, asked before a microphone is offered.
///
/// `GET /speech/usage/`. Named for the capability rather than `Speech-
/// Availability`, which is taken: that one is the **device's** recogniser
/// in `speech_service.dart`, and two types with one name in one feature is
/// how somebody reads the wrong docstring — the lesson `CapturePhase` cost
/// the recorder.
class SpeechCapability {
  const SpeechCapability({
    required this.isAvailable,
    this.provider = '',
    this.sendsAudioOffsite = false,
    this.detectsLanguage = false,
    this.languages = const [],
    this.remainingToday = 0,
    this.dailyLimit = 0,
    this.ceilingSeconds = 0,
  });

  /// A server with nothing configured, which answers 200 and says so.
  const SpeechCapability.none()
    : isAvailable = false,
      provider = '',
      sendsAudioOffsite = false,
      detectsLanguage = false,
      languages = const [],
      remainingToday = 0,
      dailyLimit = 0,
      ceilingSeconds = 0;

  final bool isAvailable;
  final String provider;

  /// Whether the audio leaves the deployment. Shown, because somebody is
  /// entitled to know that before they speak — the reason the field exists
  /// on the server's Protocol at all.
  final bool sendsAudioOffsite;

  /// Whether automatic detection is offered. §4's third option is hidden
  /// where this is false rather than offered and ignored.
  final bool detectsLanguage;

  /// The hints the server accepts: `en`, `sw`, `mixed`, `unknown`.
  final List<String> languages;

  final int remainingToday;
  final int dailyLimit;

  /// The longest one dictation may run, which the server caps.
  final int ceilingSeconds;

  bool get hasAllowanceLeft => remainingToday > 0;

  /// Whether [language] is one this server will take.
  ///
  /// An empty list is *this server did not say*, which is permissive on
  /// purpose: a build older than its server must not hide a language the
  /// server would have accepted.
  bool offers(VoiceLanguage language) =>
      languages.isEmpty || languages.contains(language.speechHint);
}

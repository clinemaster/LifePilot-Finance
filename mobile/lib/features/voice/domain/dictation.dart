import '../../meetings/domain/transcription_stream.dart';
import 'voice_language.dart';

/// Dictating into a field, as a state a screen can draw.
///
/// Phase 2 of the shared speech engine, §3. This is the **global** voice
/// input — somebody speaking into a note, a description, a question to the
/// assistant — and it is deliberately a different thing from
/// `VoiceSession`, which is the three-record spoken-entry flow that reads a
/// sentence and suggests a transaction from it. Two states with one
/// purpose would have been one state doing neither job well: that one ends
/// in a review of extracted fields, and this one ends in **text going into
/// a field the user was already filling in**.
///
/// ## Why this is not `VoiceSession` with a flag
///
/// `VoiceSession` carries a `SpokenDraft` — an extraction, something read
/// *out of* what was said. This carries no extraction and must not: §5's
/// whole instruction is that transcription and interpretation are separate
/// steps, and a dictation state that could hold a draft is a dictation that
/// somebody will eventually wire straight into a save.
///
/// ## Why the text is two strings
///
/// §3 asks that provisional words be visually distinguishable from
/// finalised ones, and the honest way to draw that is to keep them apart in
/// the state rather than to mark up one string. [settled] is what the
/// engine says will not change; [provisional] is the tail it may still
/// revise. A widget renders them as two spans and nothing has to parse
/// anything.

/// Where the user is in one attempt at dictating.
enum DictationPhase {
  /// Nothing has happened. The microphone is offered, not open.
  idle,

  /// Asking for permission, and asking the server for a session.
  ///
  /// Brief, and the one moment a system dialogue can appear. Separate
  /// from [connecting] because what the user can do about a failure here
  /// is different: a refused microphone is Settings, a refused session is
  /// try again later.
  preparing,

  /// The session exists, the socket is opening.
  connecting,

  /// Live. Audio is going out and words are coming back.
  listening,

  /// Stopped, and the words are being settled with the server.
  settling,

  /// There is a transcript and the user is reading it.
  ///
  /// The state §3's steps 8 and 9 happen in: review, edit, then insert.
  /// Reached from [listening] by stopping, and the only state from which
  /// text may be inserted.
  ready,

  /// The microphone cannot be used: no permission, or none on this
  /// device. Different from [failed] because the way out is Settings
  /// rather than *try again*.
  blocked,

  /// Something went wrong, said plainly. Whatever was heard is kept.
  failed;

  /// Whether audio is being captured at all.
  ///
  /// **The gate.** A listening indicator is drawn from this and from
  /// nothing else, which is §3's *do not claim recording is active when
  /// microphone access has failed*: no other phase can make it true.
  bool get isCapturing => this == DictationPhase.listening;

  bool get isBusy =>
      this == DictationPhase.preparing ||
      this == DictationPhase.connecting ||
      this == DictationPhase.settling;

  /// Whether there is anything worth keeping if the user stops now.
  bool get mayInsert => this == DictationPhase.ready;
}

/// Whether the words are getting through.
///
/// The same three values as a live meeting's `LiveLink`, and for the same
/// reason: these are the three things the app actually **knows** — a socket
/// it opened, a frame it received, and a stream that ended. A *reconnecting*
/// value would be a fourth this app cannot honestly report, because a
/// provider session cannot be resumed.
enum DictationLink {
  /// The socket is open and nothing has come back yet.
  opening,

  /// Words have arrived. The only value that means it is working.
  open,

  /// The stream ended before anybody asked it to.
  lost,
}

/// How dictated text joins what is already in the field.
///
/// §3 asks for both, and for one thing above either: *do not erase existing
/// text when a user starts dictation.* So [append] is the default
/// everywhere, and [replace] is a choice somebody makes **after** reading
/// what was heard — never a mode the component starts in.
enum InsertMode {
  /// Added to the end of what is there, with a space if needed.
  append,

  /// Puts the dictation in place of what is there.
  replace,
}

/// One attempt at dictating, start to finish.
///
/// Immutable, like `VoiceSession` and `LiveProgress` beside it, so a screen
/// renders one state and cannot show a stop button over a finished
/// transcript or a listening indicator with no microphone open.
class DictationState {
  const DictationState({
    this.phase = DictationPhase.idle,
    this.link = DictationLink.opening,
    this.language = VoiceLanguage.automatic,
    this.detected = '',
    this.settled = '',
    this.provisional = '',
    this.edited,
    this.isPaused = false,
    this.elapsedMs = 0,
    this.sessionId,
    this.error,
    this.mayRetry = false,
  });

  final DictationPhase phase;
  final DictationLink link;

  /// What the user asked for. §4's per-session override starts from the
  /// app-level preference and may differ from it.
  final VoiceLanguage language;

  /// What the engine reported finding, where it reports one: `en`, `sw`
  /// or empty. Shown beside the choice rather than replacing it, because
  /// §4 asks that a user be able to **correct** a detection — which they
  /// cannot do if the app silently overwrites what they picked.
  final String detected;

  /// Words the engine says will not change.
  final String settled;

  /// The tail it may still revise. Drawn faintly, and never the thing
  /// that gets inserted on its own.
  final String provisional;

  /// What the user has typed over the transcript, once they have.
  ///
  /// Null until they touch it, which is the difference between *they
  /// accepted what was heard* and *they cleared it to nothing*: an empty
  /// string here is a deliberate clearing and must not fall back to the
  /// transcript.
  final String? edited;

  /// Whether the microphone's audio is being withheld.
  ///
  /// **The socket stays open while this is true**, which is the live
  /// meeting's rule and the honest one: a provider session cannot be
  /// resumed, so a pause that closed the socket would be a stop wearing
  /// another name.
  final bool isPaused;

  /// How much audio the engine says it has processed. The provider's
  /// figure rather than a wall clock, so a slow network does not read as
  /// speech.
  final int elapsedMs;

  /// The server's session, once there is one. Null before [preparing]
  /// finishes and after a failure that never got one.
  final String? sessionId;

  /// A sentence to show, already in the reader's language.
  final String? error;

  /// Whether starting again is worth a tap.
  final bool mayRetry;

  /// What would go into the field if the user confirmed now.
  ///
  /// The settled words, or whatever the user has edited them into.
  /// **Provisional words are not in it**: §7 of Phase 1 and §3 of this one
  /// both say a guess the next second may revise must not be treated as
  /// settled, and inserting one into somebody's note is exactly that.
  String get text => (edited ?? settled).trim();

  bool get hasWords => settled.isNotEmpty || provisional.isNotEmpty;

  /// Whether anything would be lost by cancelling now.
  bool get hasSomethingToLose => text.isNotEmpty || provisional.isNotEmpty;

  DictationState copyWith({
    DictationPhase? phase,
    DictationLink? link,
    VoiceLanguage? language,
    String? detected,
    String? settled,
    String? provisional,
    String? edited,
    bool clearEdited = false,
    bool? isPaused,
    int? elapsedMs,
    String? sessionId,
    String? error,
    bool clearError = false,
    bool? mayRetry,
  }) {
    return DictationState(
      phase: phase ?? this.phase,
      link: link ?? this.link,
      language: language ?? this.language,
      detected: detected ?? this.detected,
      settled: settled ?? this.settled,
      provisional: provisional ?? this.provisional,
      edited: clearEdited ? null : (edited ?? this.edited),
      isPaused: isPaused ?? this.isPaused,
      elapsedMs: elapsedMs ?? this.elapsedMs,
      sessionId: sessionId ?? this.sessionId,
      error: clearError ? null : (error ?? this.error),
      mayRetry: mayRetry ?? this.mayRetry,
    );
  }
}

/// What a frame of the engine's output means for the text on screen.
///
/// Pure, and separate from the controller for the reason
/// `transcription_stream.dart`'s `heardFrom` is separate from the socket:
/// every awkward thing a provider can emit — a revised tail, an empty
/// frame, a settled word arriving twice — is then testable without a
/// microphone or a socket anywhere near it.
///
/// ## Lines become a sentence, deliberately
///
/// `HeardSoFar` carries segments, because a meeting is read as lines with
/// speakers and timestamps. A field is not: what goes into a note is a
/// paragraph, so the segments are joined with a space. The grouping is
/// still worth having — it is what puts a space between *"habari"* and
/// *"yako"* when the provider sent them as separate subword tokens.
class DictationHeard {
  const DictationHeard({required this.settled, required this.provisional});

  /// Read one frame, given what has already settled.
  factory DictationHeard.from(HeardSoFar heard) {
    return DictationHeard(
      settled: _joined(heard.settled.map((one) => one.text)),
      provisional: _joined(heard.provisional.map((one) => one.text)),
    );
  }

  final String settled;
  final String provisional;

  static String _joined(Iterable<String> parts) {
    final kept = parts.map((one) => one.trim()).where((one) => one.isNotEmpty);
    return kept.join(' ');
  }
}

/// [text] joined onto [existing] the way [mode] asks.
///
/// A function rather than a method on the state, because the field's
/// current contents belong to the screen and not to the dictation — the
/// user may have typed something while the sheet was open, and the state
/// that knew about it would be a second copy of the field.
String joinDictation(String existing, String text, InsertMode mode) {
  final dictated = text.trim();
  if (dictated.isEmpty) return existing;
  if (mode == InsertMode.replace) return dictated;

  final kept = existing.trimRight();
  if (kept.isEmpty) return dictated;

  // A space unless the field already ends in one, and never a newline: a
  // dictation is a continuation of the sentence somebody was writing, and
  // deciding it deserves a paragraph break is a decision this cannot make
  // for them.
  return '$kept $dictated';
}

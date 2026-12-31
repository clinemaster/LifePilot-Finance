/// Continuous, on-device speech recognition, as an interface.
///
/// ## Why this is in `core/` and not in a feature
///
/// Three features need it: the Smart Meeting Recorder, Notepad
/// dictation, and global voice input. `lifepilot_api/quota.py` wrote the
/// rule this follows — *a read that needs two features moves to where
/// both can see it* — and this project has twice paid for ignoring it:
/// `wallet/quota.py` counted one feature's bytes while another stored
/// past the allowance (R51), and `StorageUsage` sat on
/// `WalletRepository` so the recorder had to reach into another feature
/// to ask about its own uploads (R63). `LinkOpener` moved to `core/` the
/// day a second feature needed it. This starts there.
///
/// ## Why it is not [SpeechService]
///
/// `features/voice/domain/speech_service.dart` is **one turn**: open the
/// microphone, hear a sentence about money, close it. Every word of its
/// contract assumes a turn that ends — `listenFor` is thirty seconds and
/// `stop()` keeps what was heard.
///
/// A meeting is ninety minutes (D72) and a dictation runs until somebody
/// taps stop. Those are not a longer turn, they are a different shape:
/// text accumulates across many recogniser sessions, a silence in the
/// middle is normal rather than the end, and what has already been
/// settled must survive the recogniser restarting. Widening
/// `SpeechService` to cover both would have made every caller of the
/// simple thing carry the complicated thing's state.
///
/// So there are two interfaces over one platform capability, and the
/// division is *how long the user is talking for*.
///
/// ## What "on-device" means here, exactly
///
/// Android has two recognisers. `createSpeechRecognizer` may send audio
/// to Google; `createOnDeviceSpeechRecognizer` does not, and exists only
/// from **API 31**. Below that there is `EXTRA_PREFER_OFFLINE`, which is
/// a *hint* the platform is free to ignore — so on Android 7 to 11 there
/// is no way to promise that audio stays on the phone.
///
/// This product promises it, so below API 31 live recognition reports
/// [RecognitionBlocker.belowMinimumPlatform] and is not offered. That is
/// the owner's decision, taken on 2026-12-30: `minSdk` stays at 24 so no
/// device loses the app, and the one feature that cannot be delivered
/// honestly says so instead of quietly using the network.
library;

import 'dart:typed_data';

import 'voice_language_support.dart';

/// Where a recognition session is, as the user would describe it.
///
/// Eight values because the screen says eight different things and each
/// one leads somewhere different. A single `isListening` boolean would
/// collapse *the microphone is open*, *we are waiting for the engine to
/// settle the last few words*, and *you paused it* into one — and those
/// are three different buttons.
enum RecognitionPhase {
  /// Nothing has started. The microphone is closed.
  idle,

  /// Permission and capability are being checked. No audio yet.
  preparing,

  /// The microphone is open and audio is being recognised.
  listening,

  /// The microphone is closed and the engine is settling the last words.
  /// Brief, and worth its own value because text can still change.
  processing,

  /// The user paused. The microphone is closed and nothing is lost.
  paused,

  /// The session ended and the transcript is final.
  completed,

  /// This device cannot recognise speech locally. See the blocker.
  unavailable,

  /// The microphone was refused. See the blocker for whether asking
  /// again would do anything.
  blocked;

  /// Whether audio is being captured **right now**.
  ///
  /// The listening indicator reads this and nothing else, so no screen
  /// can draw one while the microphone is shut. `dictation_test.dart`
  /// asserts the same property of its own phase for the same reason.
  bool get isCapturing => this == RecognitionPhase.listening;

  /// Whether the session still exists and can be resumed.
  bool get isLive =>
      this == RecognitionPhase.listening ||
      this == RecognitionPhase.processing ||
      this == RecognitionPhase.paused;
}

/// Why recognition could not run.
///
/// Separate values rather than one boolean, the same reasoning
/// `StreamBlocker` and `SpeechBlocker` already use here: each is a
/// different sentence and a different next step.
enum RecognitionBlocker {
  none,

  /// Asked, and refused. Asking again is allowed.
  permissionDenied,

  /// Refused with *do not ask again*. Only Settings can undo it, so the
  /// screen offers that rather than a button that would do nothing.
  permissionPermanentlyDenied,

  /// The device has no speech recogniser at all.
  noRecogniser,

  /// The platform is too old to guarantee recognition stays on the
  /// device — Android below API 31. There is a recogniser; what there is
  /// not is a way to promise it does not use the network, and this
  /// product does not make promises it cannot keep.
  belowMinimumPlatform,

  /// There is an on-device recogniser, but no installed language pack
  /// for the language asked for. The fix is in the system's settings,
  /// not in this app, which is why the sentence says so.
  languageUnavailable,

  /// The engine stopped and would not start again.
  engineFailure,

  /// The embedded engine's model is not on this device.
  ///
  /// Its own value rather than [noRecogniser], because the way out is
  /// entirely different: there is nothing wrong with the phone, somebody
  /// just has to download a model. It is the one blocker this app can
  /// clear by itself, which is why the screen offers a download rather
  /// than an apology.
  modelMissing;

  /// Whether tapping the microphone again is worth anything.
  bool get mayBeRetried =>
      this == RecognitionBlocker.permissionDenied ||
      this == RecognitionBlocker.engineFailure ||
      this == RecognitionBlocker.modelMissing;
}

/// What this device can actually do, asked rather than assumed.
///
/// Every field is measured. `isOnDevice` is not a preference that was
/// requested, it is what the platform reported — which matters because
/// §2 of the directive forbids claiming offline recognition that is not
/// offline, and because the field it replaces
/// (`SpeechAvailability.isOnDevice`) returned `hasPermission &&
/// isAvailable` and therefore meant nothing at all.
class RecognitionCapability {
  const RecognitionCapability({
    required this.isOnDevice,
    required this.platformVersion,
    this.languages = const LanguageSupport.unknown(),
    this.blocker = RecognitionBlocker.none,
  });

  /// Nothing works, and here is why.
  const RecognitionCapability.blocked(this.blocker, {this.platformVersion = 0})
    : isOnDevice = false,
      languages = const LanguageSupport.unknown();

  /// Whether recognition provably runs without a network.
  ///
  /// True only when the platform handed back an on-device recogniser.
  /// Never set from a *request* for one.
  final bool isOnDevice;

  /// The Android SDK level, or 0 where it is not known. Kept because the
  /// one thing a user can do about [RecognitionBlocker.belowMinimumPlatform]
  /// is know which phone it is about.
  final int platformVersion;

  /// Which of this product's languages the device has **installed
  /// locally**. Not which the engine knows about in the abstract.
  final LanguageSupport languages;

  final RecognitionBlocker blocker;

  bool get isUsable => blocker == RecognitionBlocker.none && isOnDevice;
}

/// One thing the engine said.
///
/// A recogniser revises its guess as somebody keeps talking, so most of
/// these are provisional and are replaced by the next. Exactly one per
/// utterance is [isFinal], and that is the one that is kept.
class RecognitionEvent {
  const RecognitionEvent({
    required this.text,
    required this.isFinal,
    this.language,
  }) : endsSession = false;

  /// The engine's own session ended and another is starting.
  ///
  /// Carries no words. It exists because Android's recogniser stops on
  /// silence, and the listener has to know the difference between *a gap
  /// in the events* and *that session will never settle its last guess*.
  /// Only the engine wrapper knows which, so only it may send this.
  ///
  /// It is sent **only when no settled result arrived** in that session.
  /// Sending it after one would promote a guess the engine had already
  /// improved on, and the transcript would carry both the draft and the
  /// finished sentence — the exact duplication §5 forbids, arriving by
  /// the one route the simple guard cannot catch, because the two
  /// strings differ.
  const RecognitionEvent.sessionEnded()
    : text = '',
      isFinal = false,
      language = null,
      endsSession = true;

  final String text;

  /// Whether this marks a restart rather than something that was heard.
  final bool endsSession;

  /// Whether the engine has settled on these words.
  ///
  /// The whole of [TranscriptAccumulator] turns on this flag: a final
  /// result is appended and never rewritten, a provisional one is held
  /// separately and overwritten by whatever comes next. Treating them
  /// alike is how a transcript ends up saying everything twice.
  final bool isFinal;

  /// Which language the engine reports it heard, where it reports one.
  ///
  /// Null is the honest answer and the common one: Android's recogniser
  /// is given a locale and does not say what it detected. Nothing infers
  /// a language from the words — §6 forbids translating, and guessing
  /// the language is the first step towards it.
  final VoiceLanguage? language;
}

/// A recognition session that outlives any one utterance.
///
/// ## Lifecycle
///
/// `probe` → `start` → (`pause` ⇄ `resume`)* → `stop` → `dispose`.
///
/// [start] may be called once per instance. A second concurrent session
/// is not a state this has: the microphone is one device, and two
/// recognisers reading it is how a transcript gets every word twice.
/// `RecorderController.consentGiven` is held to the same rule by
/// `test/meetings/architecture_test.dart`, for the directive's reason.
abstract interface class LiveRecognizer {
  /// What the device can do, asking for microphone permission if it has
  /// not been asked yet.
  ///
  /// Called when somebody taps the microphone and never at launch, which
  /// is the rule the manifest comments already state: a permission
  /// prompt before anyone has asked for the feature is how people learn
  /// to tap Deny by reflex.
  Future<RecognitionCapability> probe({required VoiceLanguage language});

  /// Starts recognising.
  ///
  /// Events arrive on [events]. Where the platform's recogniser ends its
  /// own session — Android's stops on silence — the implementation
  /// starts another without the caller knowing, because a pause for
  /// breath is not the end of a meeting.
  ///
  /// ## Who owns the microphone
  ///
  /// [audio] is the difference between the two engines, and it is the
  /// reason this product needs both.
  ///
  /// Android's own recogniser **owns** the microphone and hands back text
  /// only — it never gives up the audio. That is fine for dictating into
  /// a field, where nobody wants the recording, and impossible for the
  /// Smart Meeting Recorder, which must keep the audio (§7) *and* show
  /// live text (§5) from one microphone. Two concurrent captures in one
  /// app is not something Android does reliably.
  ///
  /// An embedded engine is fed instead of listening, so the recorder can
  /// own the microphone, tee the PCM into the vault, and pass the same
  /// chunks here. One capture, both outputs.
  ///
  /// So: pass [audio] to an engine that needs feeding, omit it for one
  /// that listens for itself. [needsAudio] says which this is, and
  /// passing the wrong thing is a programming error rather than a state.
  Future<void> start({
    required VoiceLanguage language,
    Stream<Uint8List>? audio,
  });

  /// Whether [start] must be given an [audio] stream.
  ///
  /// True for an embedded engine, false for the platform's own. A caller
  /// that can supply audio should still check, because the answer decides
  /// whether the microphone belongs to the caller or to the engine — and
  /// two owners is the bug this flag exists to make impossible.
  bool get needsAudio;

  /// Closes the microphone, keeping everything settled so far.
  Future<void> pause();

  /// Opens it again and continues the same transcript.
  Future<void> resume();

  /// Ends the session. What was settled is kept.
  Future<void> stop();

  /// Everything the engine says, in order.
  Stream<RecognitionEvent> get events;

  /// The current phase, for a screen that wants it without listening.
  RecognitionPhase get phase;

  /// Releases the platform's hold on the microphone.
  ///
  /// Never awaited by callers that can be reached from more than one
  /// path. `DictationController._release` deadlocked `stop()` by
  /// awaiting the platform's discard, because disposal and a stream
  /// error can run at once — the sheet sat on *Finishing…* for ever with
  /// the transcript already in hand.
  Future<void> dispose();
}

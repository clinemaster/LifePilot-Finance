import 'dart:async';
import 'dart:typed_data';

import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../../platform/forget.dart';
import '../domain/live_recognition.dart';
import '../domain/voice_language_support.dart';
import 'speech_capability_channel.dart';

/// Continuous recognition on the phone's own hardware.
///
/// ## The restart loop, which is most of this class
///
/// Android's recogniser is not continuous and cannot be made so. It ends
/// its session when somebody stops speaking, and a ninety-minute meeting
/// (D72) is therefore dozens of sessions stitched end to end. So this
/// starts another one every time the platform finishes, and the caller
/// sees one unbroken stream.
///
/// Two things make that safe, and both were decided deliberately:
///
/// * **A restart is announced.** [RecognitionEvent.sessionEnded] goes out
///   when a session ends having settled nothing, so the listener can keep
///   the guess that session was still holding. Without it, every word
///   spoken into a session that timed out is lost.
/// * **It is announced only then.** A session that *did* settle something
///   sends no marker, because promoting its last guess would add the
///   draft beside the finished sentence.
///
/// ## What it refuses to do
///
/// `onDevice: true`, always, with no fallback. On API 31 and up that
/// routes to Android's `createOnDeviceSpeechRecognizer`, which does not
/// use the network. Below 31 there is no such recogniser and
/// `EXTRA_PREFER_OFFLINE` is a hint the platform may ignore — so [probe]
/// refuses with [RecognitionBlocker.belowMinimumPlatform] rather than
/// listening and hoping. §2 of the directive forbids a hidden cloud
/// fallback, and a hint is a hidden cloud fallback.
///
/// That is a reversal of what `DeviceSpeechService` does one folder over,
/// where `onDevice: false` is set on purpose so that a phone without the
/// pack can still be heard. Both are defensible and they answer different
/// questions: that one asks *can we hear this sentence about money*, this
/// one asks *can we promise the audio never leaves*. Only one of them is
/// allowed to say yes on a guess.
class OnDeviceRecognizer implements LiveRecognizer {
  OnDeviceRecognizer({
    stt.SpeechToText? speech,
    SpeechCapabilityChannel? capability,
    this.listenFor = const Duration(minutes: 4),
    this.pauseFor = const Duration(seconds: 5),
  }) : _speech = speech ?? stt.SpeechToText(),
       _capability = capability ?? const SpeechCapabilityChannel();

  final stt.SpeechToText _speech;
  final SpeechCapabilityChannel _capability;

  /// How long one platform session may run before this restarts it.
  ///
  /// Not a limit on the meeting — the loop makes it invisible — but a
  /// ceiling on how much a single session can be holding when something
  /// goes wrong with it.
  final Duration listenFor;

  /// How much silence ends a session. Five seconds because a speaker
  /// pausing to think is not the end of a meeting, and because every
  /// restart is a place words can be lost.
  final Duration pauseFor;

  final StreamController<RecognitionEvent> _events =
      StreamController<RecognitionEvent>.broadcast();

  RecognitionPhase _phase = RecognitionPhase.idle;
  VoiceLanguage _language = VoiceLanguage.automatic;
  LanguageSupport _support = const LanguageSupport.unknown();

  /// Whether the microphone *should* be open. The restart loop reads
  /// this and nothing else: a session ending while this is false is a
  /// stop or a pause, not something to recover from.
  bool _wanted = false;

  bool _settledThisSession = false;
  bool _initialised = false;
  int _consecutiveFailures = 0;

  /// How many restarts in a row may fail before this gives up.
  ///
  /// Three, because one is noise and a loop that retries for ever on a
  /// broken engine is a microphone held open doing nothing.
  static const int _failureCeiling = 3;

  @override
  Stream<RecognitionEvent> get events => _events.stream;

  @override
  RecognitionPhase get phase => _phase;

  // -------------------------------------------------------------- capability

  @override
  Future<RecognitionCapability> probe({required VoiceLanguage language}) async {
    _phase = RecognitionPhase.preparing;
    _language = language;

    final permission = await _askForMicrophone();
    if (permission != RecognitionBlocker.none) {
      _phase = RecognitionPhase.blocked;
      return RecognitionCapability.blocked(permission);
    }

    final reported = await _capability.probe();

    if (!reported.isOnDevice) {
      // Either the platform is too old for an on-device recogniser, or
      // this build of Android has none. Different sentences, because the
      // first is about the phone's age and the second about its software.
      _phase = RecognitionPhase.unavailable;
      return RecognitionCapability.blocked(
        reported.platformVersion < SpeechCapabilityChannel.onDeviceFrom
            ? RecognitionBlocker.belowMinimumPlatform
            : RecognitionBlocker.noRecogniser,
        platformVersion: reported.platformVersion,
      );
    }

    if (!_initialised) {
      _initialised = await _speech.initialize(
        onError: _onPlatformError,
        onStatus: _onPlatformStatus,
      );
    }

    if (!_initialised) {
      _phase = RecognitionPhase.unavailable;
      return RecognitionCapability.blocked(
        RecognitionBlocker.noRecogniser,
        platformVersion: reported.platformVersion,
      );
    }

    _support = reported.support;

    if (!_support.answerFor(language).isWorthOffering) {
      _phase = RecognitionPhase.unavailable;
      return RecognitionCapability(
        isOnDevice: true,
        platformVersion: reported.platformVersion,
        languages: _support,
        blocker: RecognitionBlocker.languageUnavailable,
      );
    }

    _phase = RecognitionPhase.idle;
    return RecognitionCapability(
      isOnDevice: true,
      platformVersion: reported.platformVersion,
      languages: _support,
    );
  }

  Future<RecognitionBlocker> _askForMicrophone() async {
    var status = await Permission.microphone.status;
    if (status.isGranted) return RecognitionBlocker.none;
    if (status.isPermanentlyDenied) {
      return RecognitionBlocker.permissionPermanentlyDenied;
    }

    status = await Permission.microphone.request();

    if (status.isGranted) return RecognitionBlocker.none;
    if (status.isPermanentlyDenied) {
      return RecognitionBlocker.permissionPermanentlyDenied;
    }
    return RecognitionBlocker.permissionDenied;
  }

  // ----------------------------------------------------------- the session

  /// False: this engine opens the microphone itself and never yields the
  /// audio, which is why the recorder cannot use it.
  @override
  bool get needsAudio => false;

  @override
  Future<void> start({
    required VoiceLanguage language,
    Stream<Uint8List>? audio,
  }) async {
    assert(
      audio == null,
      'DeviceSpeechRecognizer listens for itself; feeding it audio would '
      'mean two captures of one microphone.',
    );
    if (_phase.isLive) return;
    _language = language;
    _wanted = true;
    _consecutiveFailures = 0;
    await _openOneSession();
  }

  @override
  Future<void> pause() async {
    if (_phase != RecognitionPhase.listening) return;
    _wanted = false;
    _phase = RecognitionPhase.paused;
    await _speech.stop();
  }

  @override
  Future<void> resume() async {
    if (_phase != RecognitionPhase.paused) return;
    _wanted = true;
    _consecutiveFailures = 0;
    await _openOneSession();
  }

  @override
  Future<void> stop() async {
    _wanted = false;
    _phase = RecognitionPhase.processing;
    await _speech.stop();
    _phase = RecognitionPhase.completed;
  }

  @override
  Future<void> dispose() async {
    _wanted = false;
    _phase = RecognitionPhase.idle;

    // Deliberately not awaited. `DictationController._release` deadlocked
    // `stop()` by awaiting the platform's discard — disposal and a stream
    // error can both reach here, and two of those can run at once. The
    // sheet sat on *Finishing…* for ever with the transcript in hand.
    forget(_speech.cancel(), what: 'letting go of the recognition microphone');

    if (!_events.isClosed) await _events.close();
  }

  Future<void> _openOneSession() async {
    _settledThisSession = false;

    try {
      await _speech.listen(
        onResult: _onResult,
        listenOptions: stt.SpeechListenOptions(
          localeId: _localeFor(_language),
          partialResults: true,
          // The whole point. See the class comment: never false, never a
          // fallback, and `probe` has already refused a platform that
          // cannot honour it.
          onDevice: true,
          // A session that errors is restarted by the loop rather than
          // torn down, so the engine is not asked to cancel itself first.
          cancelOnError: false,
          listenMode: stt.ListenMode.dictation,
          listenFor: listenFor,
          pauseFor: pauseFor,
        ),
      );
      _phase = RecognitionPhase.listening;
      _consecutiveFailures = 0;
    } on Object {
      _afterFailedStart();
    }
  }

  void _afterFailedStart() {
    _consecutiveFailures++;

    if (_consecutiveFailures >= _failureCeiling || !_wanted) {
      _wanted = false;
      _phase = RecognitionPhase.unavailable;
      return;
    }

    // One more go. The delay is what stops a broken engine becoming a
    // tight loop holding the microphone.
    forget(
      Future<void>.delayed(const Duration(milliseconds: 400), () {
        if (_wanted) return _openOneSession();
        return null;
      }),
      what: 'restarting recognition after a failed start',
    );
  }

  void _onResult(SpeechRecognitionResult result) {
    if (_events.isClosed) return;

    if (result.finalResult) _settledThisSession = true;

    _events.add(
      RecognitionEvent(
        text: result.recognizedWords,
        isFinal: result.finalResult,
        // Null rather than echoing what was asked for. The engine does
        // not report what it detected, and §6 forbids inventing it:
        // guessing the language is the first step towards translating.
        language: null,
      ),
    );
  }

  void _onPlatformStatus(String status) {
    final ended = status == 'done' || status == 'notListening';
    if (!ended || !_wanted || _events.isClosed) return;

    // The session is over. If it never settled anything, whatever it was
    // holding is about to be lost unless the listener is told.
    if (!_settledThisSession) {
      _events.add(const RecognitionEvent.sessionEnded());
    }

    forget(_openOneSession(), what: 'restarting recognition after a pause');
  }

  void _onPlatformError(SpeechRecognitionError error) {
    if (!_wanted || _events.isClosed) return;

    // `error_no_match` and `error_speech_timeout` are the ordinary sound
    // of a quiet room, not a fault. The status callback restarts the
    // session; this only has to stop them being counted as failures.
    final ordinary =
        error.errorMsg == 'error_no_match' ||
        error.errorMsg == 'error_speech_timeout';

    if (!ordinary) _consecutiveFailures++;

    if (_consecutiveFailures >= _failureCeiling) {
      _wanted = false;
      _phase = RecognitionPhase.unavailable;
    }
  }

  String? _localeFor(VoiceLanguage language) {
    if (language.isAutomatic) return null;
    return language.preferredLocale.replaceAll('-', '_');
  }
}

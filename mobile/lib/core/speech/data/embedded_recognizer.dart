import 'dart:async';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../../platform/diagnostics.dart';
import '../domain/live_recognition.dart';
import '../domain/pcm.dart';
import '../domain/voice_language_support.dart';
import 'speech_model_store.dart';

/// Recognition by a model this app carries, fed by a microphone it does
/// not own.
///
/// ## Why this exists beside [OnDeviceRecognizer]
///
/// Android's own recogniser takes the microphone and returns text. That
/// is right for dictating into a field and impossible for the Smart
/// Meeting Recorder, which has to keep the audio (§7) **and** show live
/// text (§5) from one capture — and two concurrent captures in one app is
/// not something Android does reliably.
///
/// An embedded engine is *fed*. The recorder keeps owning the microphone,
/// tees the PCM into the vault exactly as it does today, and passes the
/// same chunks here. One capture, both outputs, and a transcription
/// failure cannot cost somebody their recording because the two paths are
/// independent by construction.
///
/// ## Endpointing replaces the restart loop
///
/// [OnDeviceRecognizer] stitches sessions together because Android's
/// recogniser stops on silence, and every stitch is a place words can be
/// lost. This has no sessions: sherpa-onnx reports an endpoint, the text
/// settles, the stream resets, and the audio keeps flowing. So
/// [RecognitionEvent.sessionEnded] is never sent from here — there is no
/// boundary to announce.
///
/// ## English only, deliberately
///
/// The owner's decision on 2026-12-30. The only published Kiswahili
/// streaming model for this engine is **650 MB** and needs roughly its
/// own size in RAM, which a mid-range phone in the launch market does not
/// have. Shipping it untested would have been the kind of claim §6
/// forbids. Kiswahili meetings keep their audio and are transcribed
/// afterwards; Kiswahili dictation still works, through the platform's
/// recogniser, which has nothing to download.
class EmbeddedRecognizer implements LiveRecognizer {
  EmbeddedRecognizer({SpeechModelStore? models})
    : _models = models ?? const SpeechModelStore();

  final SpeechModelStore _models;

  final StreamController<RecognitionEvent> _events =
      StreamController<RecognitionEvent>.broadcast();

  final Pcm16Reader _reader = Pcm16Reader();

  sherpa.OnlineRecognizer? _engine;
  sherpa.OnlineStream? _stream;
  StreamSubscription<Uint8List>? _feeding;

  RecognitionPhase _phase = RecognitionPhase.idle;
  bool _withholding = false;
  String _lastEmitted = '';

  @override
  Stream<RecognitionEvent> get events => _events.stream;

  @override
  RecognitionPhase get phase => _phase;

  /// True. The recorder owns the microphone; this is fed by it.
  @override
  bool get needsAudio => true;

  // -------------------------------------------------------------- capability

  /// Whether the model is here, and nothing about the microphone.
  ///
  /// Deliberately asks for no permission: the caller already owns the
  /// capture, and a second permission prompt from the thing being fed
  /// would be the two-owners confusion [needsAudio] exists to prevent.
  @override
  Future<RecognitionCapability> probe({required VoiceLanguage language}) async {
    _phase = RecognitionPhase.preparing;

    if (language == VoiceLanguage.swahili) {
      // Not "no model" — the model exists and was judged too large to
      // ship. Reported as unavailable for this language so the recorder
      // falls back to keeping the audio, which is the honest outcome.
      _phase = RecognitionPhase.unavailable;
      return const RecognitionCapability(
        isOnDevice: true,
        platformVersion: 0,
        languages: LanguageSupport({VoiceLanguage.english}),
        blocker: RecognitionBlocker.languageUnavailable,
      );
    }

    final files = await _models.englishStreaming();

    if (files == null) {
      _phase = RecognitionPhase.unavailable;
      return const RecognitionCapability(
        isOnDevice: true,
        platformVersion: 0,
        blocker: RecognitionBlocker.modelMissing,
      );
    }

    _phase = RecognitionPhase.idle;
    return const RecognitionCapability(
      isOnDevice: true,
      platformVersion: 0,
      languages: LanguageSupport({VoiceLanguage.english}),
    );
  }

  // ----------------------------------------------------------- the session

  @override
  Future<void> start({
    required VoiceLanguage language,
    Stream<Uint8List>? audio,
  }) async {
    assert(
      audio != null,
      'EmbeddedRecognizer is fed rather than listening. Pass the recorder\'s '
      'PCM stream, or use the platform recogniser instead.',
    );
    if (_phase.isLive || audio == null) return;

    final files = await _models.englishStreaming();
    if (files == null) {
      _phase = RecognitionPhase.unavailable;
      return;
    }

    try {
      sherpa.initBindings();

      _engine = sherpa.OnlineRecognizer(
        sherpa.OnlineRecognizerConfig(
          model: sherpa.OnlineModelConfig(
            transducer: sherpa.OnlineTransducerModelConfig(
              encoder: files.encoder,
              decoder: files.decoder,
              joiner: files.joiner,
            ),
            tokens: files.tokens,
            // One thread. A meeting runs for ninety minutes beside a
            // recorder that is also writing to disk, and spending every
            // core on recognition is how a phone gets hot and the battery
            // goes — §13's battery line, taken as a design input rather
            // than measured afterwards.
            numThreads: 1,
            debug: false,
          ),
          // The engine says when an utterance ended, which is what makes
          // this seamless where the platform recogniser is stitched.
          enableEndpoint: true,
          rule1MinTrailingSilence: 2.4,
          rule2MinTrailingSilence: 1.2,
          rule3MinUtteranceLength: 20,
        ),
      );
      _stream = _engine!.createStream();
    } on Object catch (error) {
      noteFailure('embedded recogniser could not load ', error);
      _phase = RecognitionPhase.unavailable;
      return;
    }

    _reader.reset();
    _lastEmitted = '';
    _withholding = false;
    _phase = RecognitionPhase.listening;

    _feeding = audio.listen(
      _onChunk,
      onError: _onFeedError,
      cancelOnError: false,
    );
  }

  /// One chunk of the recorder's PCM.
  ///
  /// **Withheld rather than unsubscribed** while paused, which is the rule
  /// the live meeting already follows: pausing a `StreamSubscription`
  /// buffers what arrives meanwhile, so resuming would feed the paused
  /// minutes in a burst and transcribe exactly what somebody asked it not
  /// to hear.
  void _onChunk(Uint8List chunk) {
    if (_withholding || _events.isClosed) return;

    final engine = _engine;
    final stream = _stream;
    if (engine == null || stream == null) return;

    try {
      stream.acceptWaveform(
        samples: _reader.add(chunk),
        sampleRate: kSampleRate,
      );

      while (engine.isReady(stream)) {
        engine.decode(stream);
      }

      final text = engine.getResult(stream).text.trim();

      if (engine.isEndpoint(stream)) {
        // Settled. Emitted even when it repeats the last guess, because
        // `LiveTranscript` is what decides whether that is a duplicate —
        // one rule, in one place.
        if (text.isNotEmpty) {
          _events.add(RecognitionEvent(text: text, isFinal: true));
        }
        engine.reset(stream);
        _lastEmitted = '';
        return;
      }

      // A guess, and only when it changed. The engine is asked on every
      // chunk — sixteen times a second — and re-emitting an unchanged
      // string would rebuild the transcript widget for nothing.
      if (text.isNotEmpty && text != _lastEmitted) {
        _lastEmitted = text;
        _events.add(RecognitionEvent(text: text, isFinal: false));
      }
    } on Object catch (error) {
      _onFeedError(error);
    }
  }

  void _onFeedError(Object error) {
    noteFailure('embedded recognition stopped ', error);
    // The recording is unaffected: the recorder owns the microphone and
    // this is only a consumer of it. §7's *must not lose the audio*
    // holds structurally rather than by being handled here.
    if (!_events.isClosed) _events.addError(error);
    _phase = RecognitionPhase.unavailable;
  }

  @override
  Future<void> pause() async {
    if (_phase != RecognitionPhase.listening) return;
    _withholding = true;
    _phase = RecognitionPhase.paused;
  }

  @override
  Future<void> resume() async {
    if (_phase != RecognitionPhase.paused) return;
    // The held byte is dropped: the audio either side of a pause is not
    // contiguous, and pairing the last byte before it with the first byte
    // after would make one sample out of two different moments.
    _reader.reset();
    _withholding = false;
    _phase = RecognitionPhase.listening;
  }

  @override
  Future<void> stop() async {
    if (!_phase.isLive) return;
    _phase = RecognitionPhase.processing;

    await _feeding?.cancel();
    _feeding = null;

    final engine = _engine;
    final stream = _stream;

    if (engine != null && stream != null) {
      try {
        // Tells the engine no more audio is coming, so it decodes the
        // tail rather than waiting for a silence that will never arrive.
        stream.inputFinished();
        while (engine.isReady(stream)) {
          engine.decode(stream);
        }

        final text = engine.getResult(stream).text.trim();
        if (text.isNotEmpty && !_events.isClosed) {
          _events.add(RecognitionEvent(text: text, isFinal: true));
        }
      } on Object catch (error) {
        noteFailure('embedded recogniser could not finish ', error);
      }
    }

    _phase = RecognitionPhase.completed;
  }

  @override
  Future<void> dispose() async {
    _phase = RecognitionPhase.idle;

    await _feeding?.cancel();
    _feeding = null;

    // Native memory, freed explicitly. Nothing else in this app has to do
    // this, which is exactly why it is easy to forget: a meeting a day
    // leaking an encoder is a phone that stops working by the afternoon.
    _stream?.free();
    _stream = null;
    _engine?.free();
    _engine = null;

    if (!_events.isClosed) await _events.close();
  }
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/platform/diagnostics.dart';
import '../../../../core/platform/forget.dart';
import '../../../../core/speech/domain/live_recognition.dart';
import '../../../../core/speech/domain/live_transcript.dart';
import '../../../../core/speech/presentation/live_recognition_providers.dart';
import '../../domain/dictation.dart';
import '../../domain/voice_language.dart';
import 'voice_providers.dart';

/// Dictating into a field: the microphone, the engine, and the words.
///
/// ## What changed, and why the order got shorter
///
/// This used to mint a session on the server, fetch a temporary key, open
/// a socket to a paid provider and stream the microphone into it. Four
/// steps had to happen in a careful order because each could fail with
/// somebody's voice already in flight.
///
/// None of that exists now. Recognition happens on the phone, so there is
/// no session, no key, no socket, and nothing to bill — and the order
/// collapses to two steps that cannot be got wrong:
///
/// 1. **Ask the device what it can do**, which asks for the microphone
///    permission on the way. A phone that cannot recognise speech locally
///    is told to the user before anything opens.
/// 2. **Start listening.** The engine owns the microphone; this does not
///    open one of its own, which is why `AudioRecorder` is gone from here
///    entirely.
///
/// ## What is deliberately absent
///
/// **No cloud fallback.** [OnDeviceRecognizer] refuses a platform that
/// cannot guarantee local recognition, and this shows the refusal rather
/// than quietly listening over the network. §2 of the on-device directive
/// asks for exactly that, and the honest cost is that Android 11 and
/// older get no dictation at all.
///
/// **No interpretation.** This produces text and hands it to a field. What
/// anything makes *of* that text is the assistant's business, through its
/// own endpoint and its own allowance — §8's separation, and the reason
/// `DictationState` carries no draft and must never carry one.
class DictationController extends Notifier<DictationState> {
  StreamSubscription<RecognitionEvent>? _listening;
  LiveRecognizer? _recognizer;
  LiveTranscript _transcript = LiveTranscript.empty;

  /// Wall-clock time spent listening.
  ///
  /// **Not the engine's figure**, and that is a change worth naming: the
  /// provider used to report how much audio it had processed, which was
  /// the honest number because a slow network could make the two differ.
  /// There is no network now and no provider to ask, so this is a clock —
  /// and it means *how long the microphone has been open*, which is what
  /// the screen was showing it as anyway.
  final Stopwatch _elapsed = Stopwatch();
  Timer? _ticking;

  /// Whether the microphone is already being let go of. See [_release].
  bool _releasing = false;

  @override
  DictationState build() {
    ref.onDispose(() {
      // The microphone is released when the provider goes, so a sheet
      // dismissed by a route change cannot leave one open. Here rather
      // than in the widget because a widget that is gone cannot run
      // anything.
      forget(_settle(), what: 'closing a dictation');
    });

    return DictationState(language: ref.read(preferredVoiceLanguageProvider));
  }

  /// Which language this attempt will listen for.
  ///
  /// §4's per-session override. Starts from the app-level preference and
  /// changes only this attempt — the preference itself is changed in
  /// settings, deliberately, so that correcting one misheard sentence does
  /// not quietly re-aim every future dictation.
  void chooseLanguage(VoiceLanguage language) {
    if (state.phase.isCapturing || state.phase.isBusy) return;
    state = state.copyWith(language: language, clearError: true);
  }

  /// Open the microphone and start listening.
  Future<void> start() async {
    if (state.phase.isCapturing || state.phase.isBusy) return;

    final strings = ref.read(appStringsProvider);

    _releasing = false;
    _transcript = LiveTranscript.empty;
    state = state.copyWith(
      phase: DictationPhase.preparing,
      link: DictationLink.opening,
      settled: '',
      provisional: '',
      clearEdited: true,
      clearError: true,
      elapsedMs: 0,
      isPaused: false,
      mayRetry: false,
    );

    // 1. What this *device* can do. The permission prompt happens inside,
    //    at the moment somebody asked for the feature and not at launch.
    final recognizer = ref.read(liveRecognizerProvider)();
    _recognizer = recognizer;

    final capability = await recognizer.probe(language: state.language);

    if (!capability.isUsable) {
      await _refuse(capability, strings);
      return;
    }

    // 2. The engine. There is nothing between this and the microphone,
    //    because the engine *is* the microphone now.
    state = state.copyWith(phase: DictationPhase.connecting);

    _listening = recognizer.events.listen(
      _onHeard,
      onError: _onEngineError,
      cancelOnError: false,
    );

    await recognizer.start(language: state.language);

    if (recognizer.phase == RecognitionPhase.unavailable) {
      await _giveUp(strings.dictateNoLocalRecogniser);
      return;
    }

    _elapsed
      ..reset()
      ..start();
    _ticking = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (state.phase == DictationPhase.listening) {
        state = state.copyWith(elapsedMs: _elapsed.elapsedMilliseconds);
      }
    });

    state = state.copyWith(phase: DictationPhase.listening);
  }

  /// Says why, in the reader's language, and stops.
  ///
  /// One sentence per blocker rather than one for all of them, because
  /// what somebody does next differs: Settings for a refused microphone,
  /// the system's language settings for a missing pack, and nothing at
  /// all for a phone too old to recognise speech without a network.
  Future<void> _refuse(
    RecognitionCapability capability,
    AppStrings strings,
  ) async {
    final (sentence, phase) = switch (capability.blocker) {
      RecognitionBlocker.permissionDenied ||
      RecognitionBlocker.permissionPermanentlyDenied => (
        strings.dictateMicBlocked,
        DictationPhase.blocked,
      ),
      RecognitionBlocker.belowMinimumPlatform => (
        strings.dictateTooOldForLocal,
        DictationPhase.failed,
      ),
      RecognitionBlocker.languageUnavailable => (
        strings.dictateLanguageNotInstalled,
        DictationPhase.failed,
      ),
      _ => (strings.dictateNoLocalRecogniser, DictationPhase.failed),
    };

    await _giveUp(
      sentence,
      phase: phase,
      mayRetry: capability.blocker.mayBeRetried,
    );
  }

  /// The engine said something.
  ///
  /// §9 asks that the UI not be rebuilt for every token, and the shape
  /// that delivers it is unchanged: one immutable state, one assignment,
  /// and a `select` on the widget side — so an event that changes only the
  /// provisional tail rebuilds the tail and not the sheet.
  void _onHeard(RecognitionEvent event) {
    _transcript = _transcript.absorb(event);

    state = state.copyWith(
      // An event proves the engine is working, which nothing else does.
      link: DictationLink.open,
      settled: _transcript.settledText,
      provisional: _transcript.partial,
      // What the user typed stands: an event arriving after somebody began
      // correcting must not overwrite their correction. This is why
      // `edited` is kept apart from `settled` rather than both being one
      // string.
    );
  }

  void _onEngineError(Object error) {
    final strings = ref.read(appStringsProvider);
    noteFailure('dictation.engine', error);

    // Whatever was heard is kept, which is §5's *do not allow a temporary
    // interruption to erase previously finalized transcript content*. The
    // phase says it stopped; the words are still on screen and still
    // insertable.
    state = state.copyWith(
      phase: state.hasWords ? DictationPhase.ready : DictationPhase.failed,
      link: DictationLink.lost,
      error: strings.dictateNoLocalRecogniser,
      mayRetry: true,
    );
    forget(_release(), what: 'releasing the dictation microphone');
  }

  /// Stop capturing without ending the attempt.
  ///
  /// The microphone genuinely closes now, which it could not before. A
  /// provider session could not be resumed, so the old pause kept the
  /// socket open and threw the audio away — paying to hold a connection
  /// open for silence. A local engine has no such constraint: pause shuts
  /// the microphone, resume opens it again, and the transcript continues.
  void pause() {
    if (state.phase != DictationPhase.listening || state.isPaused) return;
    final recognizer = _recognizer;
    _elapsed.stop();
    state = state.copyWith(isPaused: true);
    if (recognizer != null) {
      forget(recognizer.pause(), what: 'pausing a dictation');
    }
  }

  void resume() {
    if (state.phase != DictationPhase.listening || !state.isPaused) return;
    final recognizer = _recognizer;
    _elapsed.start();
    state = state.copyWith(isPaused: false);
    if (recognizer != null) {
      forget(recognizer.resume(), what: 'resuming a dictation');
    }
  }

  /// Stop listening and keep the words.
  Future<void> stop() async {
    if (state.phase != DictationPhase.listening) return;

    final strings = ref.read(appStringsProvider);
    state = state.copyWith(phase: DictationPhase.settling, isPaused: false);

    await _recognizer?.stop();

    // The last guess is promoted rather than waited for.
    //
    // The engine may settle its final utterance a moment after being told
    // to stop, and the first version of this slept 120ms hoping to catch
    // it. That was wrong twice: a sleep is a guess about somebody else's
    // timing, and under a widget test's fake clock it never fires at all —
    // the sheet sat on *Finishing…* with the transcript already in hand,
    // which is the same symptom `_release` was once written to avoid.
    //
    // `endSession` is deterministic and loses nothing: whatever was
    // provisional becomes settled here, and a late final arriving after
    // `_release` has cancelled the subscription is ignored rather than
    // appended, so it cannot duplicate what was just promoted.
    _transcript = _transcript.endSession();
    await _release();

    state = state.copyWith(
      phase: DictationPhase.ready,
      settled: _transcript.settledText,
      provisional: '',
      error: _transcript.isEmpty ? strings.dictateNothingHeard : null,
    );
  }

  /// Throw the attempt away.
  ///
  /// §3's cancel. Nothing is told about it, because nothing else knew:
  /// there is no session row and no allowance to credit back.
  Future<void> cancel() async {
    await _settle();
    state = DictationState(language: state.language);
  }

  /// Empty the transcript without ending the attempt.
  ///
  /// §3's *clear transcript*, and it clears the **edit** as well: an empty
  /// `edited` is a deliberate clearing, which is exactly what this is.
  void clear() {
    _transcript = _transcript.cleared();
    state = state.copyWith(settled: '', provisional: '', edited: '');
  }

  /// What the user has typed over the transcript.
  void edit(String text) {
    state = state.copyWith(edited: text);
  }

  /// What would go into a field holding [existing].
  ///
  /// Here rather than in the widget so the joining rule is in one place and
  /// is testable without a tree — and it takes the field's text as an
  /// argument rather than reading it, because the field belongs to the
  /// screen.
  String textFor(String existing, InsertMode mode) =>
      joinDictation(existing, state.text, mode);

  /// Reset after the text has been taken.
  void done() {
    forget(_settle(), what: 'closing a finished dictation');
    state = DictationState(language: state.language);
  }

  Future<void> _giveUp(
    String sentence, {
    DictationPhase phase = DictationPhase.failed,
    bool mayRetry = true,
  }) async {
    await _settle();

    state = state.copyWith(
      phase: phase,
      error: sentence,
      mayRetry: mayRetry,
      isPaused: false,
    );
  }

  Future<void> _settle() async {
    await _release();
  }

  /// Lets go of the engine, once.
  ///
  /// [_releasing] guards re-entry because this is reachable from stopping,
  /// an engine error and disposal, and two of those can run at once. The
  /// platform's discard is **not awaited** inside the recogniser for the
  /// same reason — awaiting it deadlocked `stop()` once already, and the
  /// sheet sat on *Finishing…* for ever with the transcript in hand.
  Future<void> _release() async {
    if (_releasing) return;
    _releasing = true;

    _ticking?.cancel();
    _ticking = null;
    _elapsed.stop();

    await _listening?.cancel();
    _listening = null;

    final recognizer = _recognizer;
    _recognizer = null;
    await recognizer?.dispose();
  }
}

final dictationProvider =
    NotifierProvider<DictationController, DictationState>(
      DictationController.new,
    );

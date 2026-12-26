import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/platform/diagnostics.dart';
import '../../../../core/platform/forget.dart';
import '../../../meetings/domain/audio_recorder.dart';
import '../../../meetings/domain/live.dart';
import '../../../meetings/domain/transcription_stream.dart';
import '../../../meetings/presentation/providers/meetings_providers.dart';
import '../../domain/dictation.dart';
import '../../domain/speech_session.dart';
import '../../domain/voice_language.dart';
import 'voice_providers.dart';

/// Dictating into a field: the microphone, the socket, and the words.
///
/// Phase 2, §3. The order of operations in [start] is the whole class, and
/// it is `LiveTranscriptionController`'s order for the same reasons — this
/// is the second thing in the app that streams a microphone to a provider,
/// and the sequence was paid for once already:
///
/// 1. **Ask what this server can do**, before anything opens. A server with
///    no engine configured, or an allowance already spent, is told to the
///    user instead of being discovered by a microphone with nowhere to send
///    audio.
/// 2. **The session, then the credential.** Both before the microphone, so
///    a refusal happens while nothing is listening.
/// 3. **The socket, then the microphone.** A microphone opened first is a
///    recording with nowhere to go.
/// 4. **On stop, the words before anything else.** They exist only on the
///    device until the finish lands.
///
/// ## Pause withholds audio and keeps the socket
///
/// §3 asks for pause *where supported*, and this is what supported honestly
/// means here: a provider session cannot be resumed, so a pause that closed
/// the socket would be a stop wearing another name. The chunks are
/// **dropped** rather than the subscription paused — pausing a
/// `StreamSubscription` buffers what arrives meanwhile, so resuming would
/// send the paused seconds in a burst and the provider would transcribe
/// exactly what the user asked it not to hear, and bill for it.
///
/// ## One controller, one sheet
///
/// A single provider rather than a family keyed on the field, because the
/// state is a **microphone**: two instances would be two live sessions, and
/// a field that forgot about its sheet would leave one open. The screen
/// passes the field's current text to [textFor] rather than the controller
/// holding it, so nothing here is a second copy of what somebody is typing.
class DictationController extends Notifier<DictationState> {
  StreamSubscription<HeardSoFar>? _listening;
  StreamSubscription<Object>? _sending;
  TranscriptionStream? _stream;
  String? _sessionId;
  List<Map<String, Object?>> _tokens = const [];

  /// Held rather than read when it is needed.
  ///
  /// Riverpod forbids touching a `Ref` from a life-cycle hook, and the
  /// microphone still has to be closed when this is torn down —
  /// `SpokenEntryController` beside it records the same constraint and the
  /// same remedy. Found by a test: every case in
  /// `dictation_controller_test.dart` failed on *"Cannot use the Ref ...
  /// after it has been disposed"* raised from the dispose path.
  late final AudioRecorder _recorder;

  /// Whether the microphone is already being let go of. See [_release].
  bool _releasing = false;

  @override
  DictationState build() {
    _recorder = ref.read(audioRecorderProvider);

    ref.onDispose(() {
      // The microphone and the socket are released when the provider goes,
      // so a sheet dismissed by a route change cannot leave either open.
      // §9's *microphone resource cleanup*, and it is here rather than in
      // the widget because a widget that is gone cannot run anything.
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

    final repository = ref.read(speechRepositoryProvider);
    final strings = ref.read(appStringsProvider);

    _releasing = false;
    state = state.copyWith(
      phase: DictationPhase.preparing,
      settled: '',
      provisional: '',
      clearEdited: true,
      clearError: true,
      elapsedMs: 0,
      isPaused: false,
      mayRetry: false,
    );
    _tokens = const [];

    // 1. What this server can do. Asked first because the answer changes
    //    what the user should be told rather than what they should try.
    final capability = await repository.capability();
    if (!capability.isAvailable) {
      state = state.copyWith(
        phase: DictationPhase.failed,
        error: strings.dictateUnavailable,
      );
      return;
    }
    if (!capability.hasAllowanceLeft) {
      state = state.copyWith(
        phase: DictationPhase.failed,
        error: strings.dictateUnavailable,
      );
      return;
    }

    // 2. The microphone's permission, asked before a session is created so
    //    a refusal does not spend one.
    final status = await _recorder.prepare();
    if (!status.canRecord) {
      state = state.copyWith(
        phase: DictationPhase.blocked,
        error: strings.dictateMicBlocked,
      );
      return;
    }

    try {
      final session = await repository.create(
        kind: SpeechSessionKind.voiceInput,
        language: state.language,
      );
      _sessionId = session.id;
      state = state.copyWith(
        sessionId: session.id,
        phase: DictationPhase.connecting,
      );

      final how = await repository.start(session.id);
      await _open(how);

      // 3. The microphone **last**, once there is somewhere for the audio
      //    to go.
      final chunks = await _recorder.startStreaming();
      _sending = chunks.listen(
        (chunk) {
          if (!state.isPaused) _stream?.send(chunk);
        },
        onError: _onStreamError,
      );

      state = state.copyWith(phase: DictationPhase.listening);
    } on RecordFailed catch (failure) {
      noteFailure('dictation.microphone', failure);
      await _giveUp(
        strings.dictateMicBlocked,
        phase: DictationPhase.blocked,
        failureCode: 'speech.unavailable',
      );
    } on StreamFailed catch (failure) {
      noteFailure('dictation.stream', failure);
      await _giveUp(
        _wordFor(failure, strings),
        failureCode: 'speech.unavailable',
        mayRetry: failure.mayBeRetried,
      );
    } on ApiFailure catch (failure) {
      noteFailure('dictation.session', failure);
      await _giveUp(
        failure is ApiRejected ? failure.message : strings.dictateOffline,
        mayRetry: failure is ApiUnreachable,
      );
    }
  }

  Future<void> _open(LiveStream how) async {
    final stream = ref.read(transcriptionStreamProvider)();
    _stream = stream;

    await stream.open(
      url: how.websocketUrl,
      apiKey: how.apiKey,
      config: how.config,
      authHeader: how.authHeader,
      protocols: how.protocols,
    );

    _listening = stream.heard.listen(
      _onHeard,
      onError: _onStreamError,
      cancelOnError: false,
    );
  }

  /// A frame arrived.
  ///
  /// §9 asks that the UI not be rebuilt for every token, and the shape that
  /// delivers it is this: one immutable state, one assignment, and a
  /// `select` on the widget side — so a frame that changes only the
  /// provisional tail rebuilds the tail and not the sheet.
  void _onHeard(HeardSoFar heard) {
    final read = DictationHeard.from(heard);
    _tokens = heard.settledTokens;

    state = state.copyWith(
      // A frame proves the link works, which nothing else does: a socket
      // that opened is not a socket that is being listened to.
      link: DictationLink.open,
      settled: read.settled,
      provisional: read.provisional,
      elapsedMs: heard.totalAudioMs,
      // What the user typed stands: a frame arriving after somebody began
      // correcting must not overwrite their correction. This is why
      // `edited` is kept apart from `settled` rather than both being one
      // string.
    );
  }

  void _onStreamError(Object error) {
    final strings = ref.read(appStringsProvider);
    final failure = error is StreamFailed
        ? error
        : const StreamFailed(StreamBlocker.unknown);

    noteFailure('dictation.frame', error);

    // Whatever was heard is kept, which is §8's *do not silently discard
    // captured transcript text*. The phase says it stopped; the words are
    // still on screen and still insertable.
    state = state.copyWith(
      phase: state.hasWords ? DictationPhase.ready : DictationPhase.failed,
      link: DictationLink.lost,
      error: _wordFor(failure, strings),
      mayRetry: failure.mayBeRetried,
    );
    forget(_release(), what: 'releasing the dictation microphone');
  }

  void pause() {
    if (state.phase != DictationPhase.listening || state.isPaused) return;
    state = state.copyWith(isPaused: true);
  }

  void resume() {
    if (state.phase != DictationPhase.listening || !state.isPaused) return;
    state = state.copyWith(isPaused: false);
  }

  /// Stop listening and settle the words with the server.
  Future<void> stop() async {
    if (state.phase != DictationPhase.listening) return;

    final repository = ref.read(speechRepositoryProvider);
    final strings = ref.read(appStringsProvider);
    final sessionId = _sessionId;

    state = state.copyWith(phase: DictationPhase.settling, isPaused: false);

    try {
      // The provider is told there is no more audio and answers with a last
      // frame, which `_onHeard` takes like any other. Then the microphone,
      // because a microphone closed first would cut the last word off.
      await _stream?.finish();
      await _release();

      if (sessionId == null) {
        state = state.copyWith(phase: DictationPhase.ready);
        return;
      }

      final result = await repository.finish(
        sessionId,
        tokens: _tokens,
        claimedAudioMs: state.elapsedMs,
      );

      state = state.copyWith(
        phase: DictationPhase.ready,
        // The **server's** text, not the preview: it is the authority on
        // where sentences break, because it applied the same parser an
        // uploaded recording goes through. The preview was only ever a
        // preview — `HeardSoFar.settled`'s own rule.
        settled: result.text.isEmpty ? state.settled : result.text,
        provisional: '',
        detected: result.detectedLanguage,
        error: result.nothingSpoken && state.settled.isEmpty
            ? strings.dictateNothingHeard
            : null,
      );
    } on ApiFailure catch (failure) {
      noteFailure('dictation.finish', failure);

      // The words are still here. A failure to *store* a dictation is not
      // a failure to have heard it, and refusing to let somebody paste
      // what is on their screen would be the app discarding it for them.
      state = state.copyWith(
        phase: state.hasWords ? DictationPhase.ready : DictationPhase.failed,
        error: failure is ApiRejected ? failure.message : strings.dictateOffline,
        mayRetry: true,
      );
    }
  }

  /// Throw the attempt away.
  ///
  /// §3's cancel. The session is told, because the daily allowance is
  /// counted from these rows and a cancelled dictation is not a failed one.
  Future<void> cancel() async {
    final repository = ref.read(speechRepositoryProvider);
    final sessionId = _sessionId;

    await _settle();
    if (sessionId != null) {
      try {
        await repository.abandon(sessionId);
      } on ApiFailure catch (failure) {
        // Logged and swallowed: the user asked for this to go away, and a
        // sentence about the server's bookkeeping is not what they need.
        noteFailure('dictation.abandon', failure);
      }
    }

    state = DictationState(language: state.language);
  }

  /// Empty the transcript without ending the attempt.
  ///
  /// §3's *clear transcript*, and it clears the **edit** as well: an empty
  /// `edited` is a deliberate clearing, which is exactly what this is.
  void clear() {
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
    String failureCode = '',
    bool mayRetry = true,
  }) async {
    final sessionId = _sessionId;
    await _settle();

    if (sessionId != null && failureCode.isNotEmpty) {
      try {
        await ref
            .read(speechRepositoryProvider)
            .abandon(sessionId, failed: true, failureCode: failureCode);
      } on ApiFailure catch (failure) {
        noteFailure('dictation.abandon', failure);
      }
    }

    state = state.copyWith(
      phase: phase,
      error: sentence,
      mayRetry: mayRetry,
      isPaused: false,
    );
  }

  /// Close the microphone and the socket, keeping the state.
  /// ## Nothing waits on the microphone handle
  ///
  /// The subscription is cancelled and awaited — it has to stop before the
  /// socket is told there is no more audio — but the **discard** is let go
  /// of. Two reasons, and the second was measured:
  ///
  /// - somebody's words must not wait on a platform call that releases a
  ///   microphone, which is cleanup rather than part of the transcript;
  /// - awaiting it **deadlocked `stop()`**. `_release` is reachable from
  ///   three places — stopping, a stream error, and the provider being
  ///   disposed — and two of them can run at once: a probe showed the
  ///   discard entered twice with the *first* continuation never resuming,
  ///   so the sheet sat on *Finishing…* for ever. Found by a widget test
  ///   and invisible to the unit tests, which stop a session nothing else
  ///   is tearing down.
  ///
  /// `_releasing` makes a second call a no-op rather than trusting the
  /// platform to tolerate two discards.
  Future<void> _release() async {
    if (_releasing) return;
    _releasing = true;

    await _sending?.cancel();
    _sending = null;

    // `discard`, never `stop`: a dictation keeps no audio, so there is
    // nothing to collect and nothing to write down. D123's posture for the
    // one capture in this app that genuinely does not need the bytes.
    forget(_recorder.discard(), what: 'releasing the microphone');
  }

  /// The same, plus the socket and the listener.
  Future<void> _settle() async {
    await _release();
    await _listening?.cancel();
    _listening = null;
    await _stream?.close();
    _stream = null;
    _sessionId = null;
    _tokens = const [];
  }

  String _wordFor(StreamFailed failure, AppStrings strings) =>
      switch (failure.blocker) {
        StreamBlocker.unreachable => strings.dictateOffline,
        StreamBlocker.refused => strings.dictateFailed,
        StreamBlocker.dropped => strings.dictateLinkLost,
        StreamBlocker.providerError => strings.dictateFailed,
        StreamBlocker.unknown => strings.dictateFailed,
      };
}

final dictationProvider =
    NotifierProvider<DictationController, DictationState>(
      DictationController.new,
    );

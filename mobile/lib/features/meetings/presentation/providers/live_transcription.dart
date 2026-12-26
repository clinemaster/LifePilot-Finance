import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/platform/diagnostics.dart';
import '../../../../core/time/clock.dart';
import '../../domain/audio_recorder.dart';
import '../../domain/language_hint.dart';
import '../../domain/live.dart';
import '../../domain/meetings_repository.dart';
import '../../domain/recording.dart';
import '../../domain/transcript.dart';
import '../../domain/transcription_stream.dart';
import 'meeting_uploads.dart';
import 'meetings_providers.dart';

/// How far a live meeting has got.
enum LivePhase {
  /// Nothing has happened. The only state anything starts from.
  idle,

  /// The consent notice is up and **nothing is recording**. A real state
  /// rather than a dialogue's return value, for `RecorderController`'s
  /// reason: the indicator must not be showing yet and the button must
  /// not look armed.
  askingConsent,

  /// Asking the server for a key, and opening the socket.
  connecting,

  /// Live. Audio is going out and words are coming back.
  listening,

  /// Stopped, and on its way to the server: finalise, then the audio.
  saving,

  /// Stopped, and something did not finish. What was heard is still here.
  failed,

  /// Finished and stored.
  done;

  /// Whether a recording is in progress at all.
  ///
  /// **The gate.** The directive's *a recording is visibly in progress at
  /// all times* is drawn from this and from nothing else.
  bool get isCapturing => this == LivePhase.listening;

  bool get isBusy =>
      this == LivePhase.connecting || this == LivePhase.saving;
}

/// What the live screen draws.
/// Whether the words are getting through.
///
/// Release 2 Phase P, §6: *show connection status.* Three values and not
/// five, because these are the three things the app actually **knows** —
/// a socket it has opened, a frame it has received, and a stream that
/// ended. A *reconnecting* state would be a fourth that this app cannot
/// honestly report: nothing reconnects a live transcription, because a
/// provider session cannot be resumed and what was heard is kept instead.
enum LiveLink {
  /// The socket is open and nothing has come back yet. Where a live
  /// meeting in a bad signal sits.
  opening,

  /// Words have arrived. The only state that means it is working.
  open,

  /// The stream ended before anybody asked it to.
  lost;

  String label(AppStrings strings) => switch (this) {
    LiveLink.opening => strings.liveLinkOpening,
    LiveLink.open => strings.liveLinkOpen,
    LiveLink.lost => strings.liveLinkLost,
  };
}

class LiveProgress {
  const LiveProgress({
    this.phase = LivePhase.idle,
    this.link = LiveLink.opening,
    this.isPaused = false,
    this.settled = const [],
    this.provisional = const [],
    this.elapsedMs = 0,
    this.title = '',
    this.hint = LanguageHint.initial,
    this.recordingId,
    this.error,
    this.audioKept = true,
    this.mayRetry = false,
    this.amplitude,
  });

  final LivePhase phase;

  /// Whether the words are getting through. Release 2 Phase P, §6.
  final LiveLink link;

  /// Whether the microphone's audio is being withheld. Release 2 Phase
  /// P, §5.
  ///
  /// **The socket stays open while this is true**, and the indicator
  /// stays on screen: a paused live meeting is still a recorder in the
  /// room, which is `CaptureState.paused`'s rule in the recorder and the
  /// same rule here.
  final bool isPaused;

  /// Words that will not change.
  final List<TranscriptSegment> settled;

  /// Words the next second may revise. Drawn faintly, and never stored.
  final List<TranscriptSegment> provisional;

  /// How much audio the provider says it has processed.
  ///
  /// The **provider's** figure and not a wall clock, deliberately: a
  /// clock counts the seconds a socket spent waiting as audio, and what
  /// a bill is measured in is audio.
  final int elapsedMs;

  final String title;
  final LanguageHint hint;

  /// The meeting this became, once there is one.
  final String? recordingId;

  /// A sentence to show. Already in the reader's language — from the
  /// refusal catalogue, or from this app's own strings for a device
  /// problem.
  final String? error;

  /// Whether the audio was kept as well as the words.
  ///
  /// False past `pcmCeilingBytes`, which is about 78 minutes. The
  /// transcript is unaffected.
  final bool audioKept;

  /// Whether starting again is worth a tap.
  final bool mayRetry;

  /// How loud the room is, 0..1, or null where the platform does not say.
  ///
  /// Phase 2 of the shared speech engine, §6's *audio level or waveform*.
  /// The device-recording screen has had one since Phase 2 Stage 11 and
  /// the **live** screen did not, which is the gap: a live meeting showed
  /// a steady dot whether the microphone was hearing a room or nothing at
  /// all. Decoration rather than a figure — it is sampled slowly and
  /// `RecordingIndicator` draws it as a size.
  final double? amplitude;

  bool get hasWords => settled.isNotEmpty || provisional.isNotEmpty;

  LiveProgress copyWith({
    LivePhase? phase,
    LiveLink? link,
    bool? isPaused,
    List<TranscriptSegment>? settled,
    List<TranscriptSegment>? provisional,
    int? elapsedMs,
    String? title,
    LanguageHint? hint,
    String? recordingId,
    String? error,
    bool clearError = false,
    bool? audioKept,
    bool? mayRetry,
    double? amplitude,
    bool clearAmplitude = false,
  }) => LiveProgress(
    phase: phase ?? this.phase,
    link: link ?? this.link,
    isPaused: isPaused ?? this.isPaused,
    settled: settled ?? this.settled,
    provisional: provisional ?? this.provisional,
    elapsedMs: elapsedMs ?? this.elapsedMs,
    title: title ?? this.title,
    hint: hint ?? this.hint,
    recordingId: recordingId ?? this.recordingId,
    error: clearError ? null : (error ?? this.error),
    audioKept: audioKept ?? this.audioKept,
    mayRetry: mayRetry ?? this.mayRetry,
    amplitude: clearAmplitude ? null : (amplitude ?? this.amplitude),
  );
}

/// Transcribing a meeting while it happens.
///
/// Release 2 Phase N. The order of operations is the whole of this class
/// and it is not arbitrary:
///
/// 1. **Consent**, before anything. A recording that was going to be
///    refused for want of it must not be refused for anything else first.
/// 2. **Register the meeting**, because the row carries the consent stamp
///    and a live session needs a recording to belong to.
/// 3. **Ask for a key.** This is where *live transcription is not set up*
///    is found out, and it is found out **before** the microphone opens —
///    so somebody who cannot use the feature is told so rather than being
///    recorded pointlessly.
/// 4. **Open the socket**, then start the microphone. In that order: a
///    microphone open with nowhere to send the audio is a recording
///    nobody asked for.
/// 5. On stop: finish the stream, wait for the provider's last word,
///    **finalise the transcript**, then upload the audio.
///
/// The transcript goes first on the way out because it is the thing that
/// cannot be reconstructed: the words exist only on this device until the
/// finalise lands, and the audio can be uploaded on a later tap. Doing it
/// the other way round would risk a long upload failing and taking the
/// only copy of the meeting with it.
class LiveTranscriptionController extends Notifier<LiveProgress> {
  /// Samples the room's level while the meeting runs.
  ///
  /// Phase 2, §6. Slower than anything else here because it is decoration:
  /// a platform call four times a second to animate a dot is a platform
  /// call three too many — `RecorderController.levelTick`'s reasoning, and
  /// the same figure.
  Timer? _level;

  /// How often the indicator's level is sampled.
  static const Duration levelTick = Duration(milliseconds: 500);

  StreamSubscription<HeardSoFar>? _listening;
  StreamSubscription<void>? _sending;
  TranscriptionStream? _stream;
  LiveSession? _session;

  /// The settled tokens, as the provider sent them. What the finalise is
  /// given — see `HeardSoFar.settled` on why not the display lines.
  List<Map<String, Object?>> _tokens = const [];

  var _finished = false;

  @override
  LiveProgress build() {
    ref.onDispose(() {
      // A socket and a microphone must not outlive the screen that owns
      // them. `close` is safe when nothing is open.
      _level?.cancel();
      _listening?.cancel();
      _sending?.cancel();
      _stream?.close();
    });
    return const LiveProgress();
  }

  // --- before anything ----------------------------------------------------

  void askForConsent({required String title, required LanguageHint hint}) {
    if (state.phase != LivePhase.idle && state.phase != LivePhase.failed) {
      return;
    }
    state = state.copyWith(
      phase: LivePhase.askingConsent,
      title: title,
      hint: hint,
      clearError: true,
    );
  }

  void consentDeclined() {
    // A declined recording is one that does not exist. Nothing is
    // registered, nothing is asked for, and no key is minted.
    state = const LiveProgress();
  }

  /// **The one caller** of `AudioRecorder.startStreaming` in this app.
  ///
  /// Held by `test/meetings/architecture_test.dart`, for the reason the
  /// recorder's single caller is: the prohibition on covert recording is
  /// an absence, and an absence needs guarding rather than implementing.
  Future<void> consentGiven() async {
    if (state.phase != LivePhase.askingConsent) return;

    final repository = ref.read(meetingsRepositoryProvider);
    final recorder = ref.read(audioRecorderProvider);
    final strings = ref.read(appStringsProvider);
    final clock = ref.read(clockProvider);

    state = state.copyWith(phase: LivePhase.connecting, clearError: true);

    Recording? meeting;
    try {
      meeting = await repository.register(
        consentAcknowledged: true,
        title: state.title,
        durationMs: 0,
        languageHint: state.hint,
        source: RecordingSource.device,
        startedAt: clock(),
      );

      // The device says what it is doing, because the server cannot tell
      // a meeting being talked into from one registered and abandoned.
      await repository.describe(
        meeting.id,
        capturePhase: CapturePhase.recording,
      );

      state = state.copyWith(recordingId: meeting.id);

      final (session, how) = await repository.startLive(meeting.id);
      _session = session;

      // Built here, owned here, closed here. See the provider on why it
      // is a factory.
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

      // The microphone **last**, once there is somewhere for the audio to
      // go. Opening it first would be recording with nowhere to send it.
      final chunks = await recorder.startStreaming();
      _sending = chunks.listen(
        // **Pause withholds the audio rather than pausing the
        // subscription.** Release 2 Phase P, §5. Pausing a
        // `StreamSubscription` *buffers* what arrives meanwhile, so
        // resuming would send the paused minutes in a burst — the
        // provider would transcribe exactly what the owner asked it not
        // to hear, and bill for it. Dropping the chunks is what pause
        // means.
        (chunk) {
          if (!state.isPaused) stream.send(chunk);
        },
        onError: (Object error) => _onStreamError(error),
      );

      await repository.markLive(
        session.id,
        state: LiveSessionState.streaming,
      );

      state = state.copyWith(
        phase: LivePhase.listening,
        link: LiveLink.opening,
        isPaused: false,
      );
    } on MeetingsUnavailable catch (refused) {
      await _abandon(reason: refused.code);
      state = state.copyWith(
        phase: LivePhase.failed,
        error: refused.code == MeetingCode.liveUnavailable
            ? strings.liveUnavailable
            : refused.message,
        mayRetry: refused.code != MeetingCode.liveUnavailable,
      );
    } on StreamFailed catch (failure) {
      await _abandon(reason: failure.blocker.name);
      state = state.copyWith(
        phase: LivePhase.failed,
        error: _wordFor(failure, strings),
        mayRetry: failure.mayBeRetried,
      );
    } on RecordFailed catch (failure) {
      await _abandon(reason: failure.blocker.name);
      state = state.copyWith(
        phase: LivePhase.failed,
        error: strings.meetMicBlocked,
        mayRetry: true,
      );
    } on Object catch (error) {
      noteFailure('A live meeting could not start ', error);
      await _abandon(reason: 'unknown');
      state = state.copyWith(
        phase: LivePhase.failed,
        error: strings.meetSaveFailed,
        mayRetry: true,
      );
    }
  }

  // --- while it runs ------------------------------------------------------

  void _onHeard(HeardSoFar heard) {
    _tokens = heard.settledTokens;
    if (heard.isFinished) _finished = true;

    state = state.copyWith(
      // A frame came back, which is the only evidence this app has that
      // the words are getting through. Set on every frame rather than
      // once: it is one assignment, and a `link` that could only move
      // forwards would need a reason to.
      link: LiveLink.open,
      settled: heard.settled,
      provisional: heard.provisional,
      elapsedMs: heard.totalAudioMs,
    );
  }

  /// Stop sending audio, without closing anything.
  ///
  /// Release 2 Phase P, §5. The recorder's `pause` is the same promise
  /// made to the room: the indicator stays, and the meeting is still in
  /// progress.
  void pause() {
    if (state.phase != LivePhase.listening || state.isPaused) return;
    // The level stops with the audio, which is what makes the dot stop
    // moving: a paused meeting that kept animating would be claiming to
    // hear a room it is deliberately not listening to.
    _level?.cancel();
    state = state.copyWith(isPaused: true, clearAmplitude: true);
  }

  void resume() {
    if (state.phase != LivePhase.listening || !state.isPaused) return;
    state = state.copyWith(isPaused: false);
    _startLevels();
  }

  /// Poll the microphone for how loud the room is.
  void _startLevels() {
    _level?.cancel();
    _level = Timer.periodic(levelTick, (_) async {
      if (!state.phase.isCapturing || state.isPaused) return;
      final level = await ref.read(audioRecorderProvider).amplitude();
      // Asked again after the await: a sample that lands after the meeting
      // stopped would put a level on a finished transcript.
      if (!state.phase.isCapturing || state.isPaused) return;
      state = level == null
          ? state.copyWith(clearAmplitude: true)
          : state.copyWith(amplitude: level);
    });
  }

  void _onStreamError(Object error) {
    final strings = ref.read(appStringsProvider);
    final failure = error is StreamFailed
        ? error
        : const StreamFailed(StreamBlocker.unknown);

    // **What was heard is kept.** A stream cut after twenty minutes has
    // twenty minutes of somebody's meeting in it, and throwing that away
    // because the connection dropped would be the worst of both.
    state = state.copyWith(
      phase: LivePhase.failed,
      link: LiveLink.lost,
      error: _wordFor(failure, strings),
      mayRetry: false,
    );
  }

  // --- stopping -----------------------------------------------------------

  /// Stop, store the transcript, and then the audio.
  Future<void> stopAndSave() async {
    if (!state.phase.isCapturing && state.phase != LivePhase.failed) return;
    if (!state.hasWords && state.phase == LivePhase.failed) {
      await discard();
      return;
    }

    final repository = ref.read(meetingsRepositoryProvider);
    final recorder = ref.read(audioRecorderProvider);
    final strings = ref.read(appStringsProvider);
    final session = _session;
    final id = state.recordingId;

    state = state.copyWith(phase: LivePhase.saving, clearError: true);

    CapturedAudio? captured;
    try {
      await _stream?.finish();
      // A short wait for the provider's last frame. Bounded, because a
      // provider that never answers must not hold a meeting open: what is
      // already settled is what gets stored.
      await _settle();

      await _sending?.cancel();
      _sending = null;
      captured = await recorder.stop();
    } on Object catch (error) {
      noteFailure('A live meeting could not be stopped cleanly ', error);
    }

    if (session == null || id == null) {
      state = state.copyWith(phase: LivePhase.failed, mayRetry: false);
      return;
    }

    try {
      await repository.finaliseLive(
        session.id,
        tokens: _tokens,
        claimedAudioMs: state.elapsedMs,
      );
    } on MeetingsUnavailable catch (refused) {
      state = state.copyWith(
        phase: LivePhase.failed,
        error: refused.code == MeetingCode.liveNothing
            ? strings.liveNothingHeard
            : refused.message,
        mayRetry: false,
      );
      return;
    }

    // The transcript is safe from here. The audio is a second, optional
    // step and its failure is reported without losing anything.
    //
    // Release 2 Phase P: through the **queue**, which already holds the
    // one copy, the retries and the rule about not deleting until the
    // server confirms. The row exists here — it was registered before the
    // first word — so its id goes in with the entry and the queue skips
    // the registration step.
    var kept = true;
    if (captured != null && !captured.isEmpty) {
      final queue = ref.read(meetingUploadsProvider.notifier);
      final localId = await queue.add(
        bytes: captured.bytes,
        contentType: captured.contentType,
        durationMs: captured.durationMs,
        title: state.title,
        // The row is already there, so nothing in the note will ever
        // be sent to `register`. It is kept anyway: a reader of the
        // queue should not have to know which entries were registered
        // early to know what is waiting.
        recordingId: id,
      );

      if (localId == null) {
        kept = false;
      } else {
        await queue.pump();
        // *Kept* means the owner will not lose it, not that the server
        // has it: a meeting still in the queue is reported as waiting by
        // the sync row rather than as a failure here.
        kept = queue.entry(localId)?.state != UploadState.failed;
      }
    } else {
      kept = false;
    }

    // Release 2 Phase O. **The length, written back.** A live meeting's
    // row is registered before the first word, so it is created with
    // `durationMs: 0` and nothing else ever corrects it — a four-part
    // transcript sat beside "0 sec" until this line existed.
    //
    // The audio's own figure where there is audio, because that one is
    // measured from the bytes; the provider's processed total otherwise,
    // which is what a bill is counted in and the best thing available
    // when nothing was kept.
    await repository.describe(
      id,
      capturePhase: CapturePhase.captured,
      durationMs: captured?.durationMs ?? state.elapsedMs,
    );

    _stream = null;
    _session = null;
    _tokens = const [];

    state = state.copyWith(
      phase: LivePhase.done,
      audioKept: kept,
      error: kept ? null : strings.liveAudioFailed,
      clearError: kept,
    );
    ref.read(recordingListProvider.notifier).refresh();
  }

  /// Give up without storing anything.
  Future<void> discard() async {
    await _abandon(reason: 'discarded');
    state = const LiveProgress();
  }

  /// Start over after a failure.
  void retry() {
    if (state.phase != LivePhase.failed) return;
    state = LiveProgress(title: state.title, hint: state.hint);
  }

  // --- the small shared pieces --------------------------------------------

  /// Wait for the provider to say it has finished, or give up waiting.
  ///
  /// Two seconds. Long enough for a last frame on a working connection,
  /// short enough that somebody who has pressed Stop is not watching a
  /// spinner while a dead socket is hoped for.
  Future<void> _settle() async {
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (!_finished && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// Close everything, and tell the server why where there is a session.
  Future<void> _abandon({required String reason}) async {
    _level?.cancel();
    await _sending?.cancel();
    _sending = null;
    await _listening?.cancel();
    _listening = null;

    try {
      await ref.read(audioRecorderProvider).discard();
    } on Object {
      // Nothing to do about a microphone that will not let go, and
      // nothing a reader could act on.
    }

    await _stream?.close();
    _stream = null;

    final session = _session;
    _session = null;
    if (session == null) return;

    try {
      await ref.read(meetingsRepositoryProvider).markLive(
        session.id,
        state: LiveSessionState.failed,
        failureCode: reason,
      );
    } on Object {
      // The server's sweep closes a session nobody closed. Failing to
      // report is not worth a sentence to the owner.
    }
  }

  String _wordFor(StreamFailed failure, AppStrings strings) =>
      switch (failure.blocker) {
        StreamBlocker.refused => strings.liveKeyRefused,
        StreamBlocker.unreachable => strings.liveNoNetwork,
        StreamBlocker.dropped => strings.liveDropped,
        StreamBlocker.providerError => strings.liveKeyRefused,
        StreamBlocker.unknown => strings.meetSaveFailed,
      };
}

final liveTranscriptionProvider =
    NotifierProvider<LiveTranscriptionController, LiveProgress>(
      LiveTranscriptionController.new,
    );

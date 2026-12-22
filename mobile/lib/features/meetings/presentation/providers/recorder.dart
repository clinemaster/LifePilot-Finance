import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/time/clock.dart';
import '../../domain/audio_recorder.dart';
import '../../domain/language_hint.dart';
import '../../domain/meetings_repository.dart';
import '../../domain/recording.dart';
import 'meeting_uploads.dart';
import 'meetings_providers.dart';

/// Where a capture is.
///
/// Six, and the names are the user's rather than the platform's: what
/// matters to somebody holding the phone is whether it is listening, not
/// which plugin method last returned.
enum CaptureState {
  /// Nothing is happening. The only state from which [RecorderController]
  /// will start anything.
  idle,

  /// The consent notice is on screen and nothing is recording. A real
  /// state rather than a dialog's return value, because the indicator must
  /// not be showing yet and the button must not look armed.
  askingConsent,

  /// Live. The indicator is on screen and the clock is running.
  recording,

  /// Live but not listening. The indicator stays — paused is still a
  /// recording in progress as far as the people in the room are
  /// concerned — and the clock stops.
  paused,

  /// Stopped, and on its way to the server: register, ticket, bytes,
  /// confirm.
  saving,

  /// Stopped, and the upload did not finish. The bytes are still in
  /// memory and the only two honest offers are *try again* and *discard*.
  failed;

  /// Whether a recording is in progress at all.
  ///
  /// **The gate.** *A recording is visibly in progress at all times*, so
  /// the indicator is drawn from this and from nothing else — and `paused`
  /// is in it deliberately, because a paused recorder is still a recorder
  /// in the room.
  bool get isLive =>
      this == CaptureState.recording || this == CaptureState.paused;

  /// Whether the elapsed clock should be running.
  bool get isTicking => this == CaptureState.recording;

  /// Whether this state holds bytes that have not reached the server.
  bool get holdsAudio =>
      this == CaptureState.saving || this == CaptureState.failed;
}

/// What the recorder screen draws.
class CaptureProgress {
  const CaptureProgress({
    this.state = CaptureState.idle,
    this.elapsedMs = 0,
    this.amplitude,
    this.hint = LanguageHint.initial,
    this.title = '',
    this.description = '',
    this.blocker,
    this.error,
    this.savedRecordingId,
    this.queuedLocalId,
    this.capturedNothing = false,
  });

  final CaptureState state;

  /// How long it has been recording, counted by the app.
  ///
  /// The one figure in this feature the app produces, and legitimately:
  /// nothing but the phone can report a length while capture is still
  /// running. It is a *claim*, not an authority — since backend Stage 16
  /// the server reads the real length out of the container when the bytes
  /// land, and the row keeps whichever it got. Everything *else* — a
  /// stored recording's duration, a segment's length — comes down the
  /// wire, and `test/meetings/architecture_test.dart` keeps that true.
  final int elapsedMs;

  /// 0..1, for the indicator's animation. Null where the platform does
  /// not report it, which is drawn as a steady indicator — one that
  /// stopped moving would read as a recording that had stopped.
  final double? amplitude;

  final LanguageHint hint;
  final String title;

  /// Release 2 Phase N. What the meeting was for, carried from the form
  /// to the row the save writes.
  final String description;

  /// Why the microphone is unavailable, when it is.
  final RecorderBlocker? blocker;

  /// The server's sentence, when saving failed.
  final String? error;

  /// Set once the upload finished, so the screen can open what it made.
  final String? savedRecordingId;

  /// Set when the meeting is **kept but not sent** — Release 2 Phase P,
  /// §7.
  ///
  /// A different outcome from both of the two this screen used to have.
  /// The audio is sealed on the device and the queue will send it, so
  /// nothing failed and there is nothing to retry; but there is also no
  /// row to open yet, because registering needs the network that is
  /// missing. The screen says so and goes back to the list.
  final String? queuedLocalId;

  /// Set when a capture was thrown away for being empty (Stage 22,
  /// risk R57).
  ///
  /// **Not** `error`: nothing failed. Somebody tapped record and stop
  /// inside the same second, there is no row and no file, and the only
  /// thing wrong was the silence — the clock showed 0:00 and the screen
  /// went back to the start as though the tap had not happened.
  ///
  /// A flag rather than a sentence, because a domain object that held
  /// English would be a second copy of the catalogue: the screen words
  /// it.
  final bool capturedNothing;

  bool get isLive => state.isLive;

  bool get hasFailed => state == CaptureState.failed;

  CaptureProgress copyWith({
    CaptureState? state,
    int? elapsedMs,
    double? amplitude,
    bool clearAmplitude = false,
    LanguageHint? hint,
    String? title,
    String? description,
    RecorderBlocker? blocker,
    bool clearBlocker = false,
    String? error,
    bool clearError = false,
    String? savedRecordingId,
    String? queuedLocalId,
    bool? capturedNothing,
  }) => CaptureProgress(
    state: state ?? this.state,
    elapsedMs: elapsedMs ?? this.elapsedMs,
    amplitude: clearAmplitude ? null : (amplitude ?? this.amplitude),
    hint: hint ?? this.hint,
    title: title ?? this.title,
    description: description ?? this.description,
    blocker: clearBlocker ? null : (blocker ?? this.blocker),
    error: clearError ? null : (error ?? this.error),
    savedRecordingId: savedRecordingId ?? this.savedRecordingId,
    queuedLocalId: queuedLocalId ?? this.queuedLocalId,
    capturedNothing: capturedNothing ?? this.capturedNothing,
  );
}

/// Recording a meeting, from the tap that starts it to the row on the
/// server.
///
/// ## The one rule this class exists to keep
///
/// *A recording is visibly in progress at all times.* Every path that
/// starts capture sets [CaptureState.recording] **before** awaiting
/// anything else, and every path that ends it leaves `idle`, `saving` or
/// `failed`. There is no state in which the platform is listening and this
/// says `idle`, which is what the indicator is drawn from.
///
/// The clock is a `Timer.periodic` rather than a stopwatch read on build,
/// so the number on screen moves without the screen having to rebuild
/// itself for another reason.
///
/// ## Consent comes first, and it is a state
///
/// [askForConsent] moves to [CaptureState.askingConsent] and records
/// nothing. The screen draws the notice from that state; [consentGiven]
/// is the only thing that calls [AudioRecorder.start].
///
/// Nothing here can be reached without going through that: [start] is
/// private, and the public entry point is the one that asks.
///
/// ## Why stopping does four things
///
/// Register, ticket, upload, confirm — the two-step upload with the row
/// created first, because the row is what carries the consent stamp and
/// has to exist before any bytes do. Since Phase P that sequence belongs
/// to the upload queue; what is left here is the fallback for a device
/// that cannot keep the bytes at all.
///
/// ## Where the bytes go, and why that changed
///
/// Until Release 2 Phase P this paragraph said *the audio is never
/// persisted* — D123 — and that **a killed process loses the recording,
/// which is the honest trade**. §7 of the recorder directive does not
/// accept that trade: *a user must not lose a meeting because of internet
/// interruptions.*
///
/// So a finished capture is handed to `MeetingUploadsController`, which
/// seals it into `AudioVault` before a single request is made. This
/// controller holds the bytes between stopping and that hand-off and
/// nowhere else, and it no longer uploads anything itself — **except**
/// where the vault refuses to keep them, which is the one path that still
/// works exactly as it did. See `_save`.
class RecorderController extends Notifier<CaptureProgress> {
  Timer? _clock;
  Timer? _amplitude;

  /// What was captured and has not been uploaded. Memory only.
  CapturedAudio? _held;

  /// Set once the row exists, so a retry does not create a second one.
  String? _rowId;

  /// How often the clock on screen moves.
  static const Duration tick = Duration(seconds: 1);

  /// How often the indicator's level is sampled. Slower than the clock
  /// because it is decoration, and a platform call four times a second
  /// for an animation is a platform call too many.
  static const Duration levelTick = Duration(milliseconds: 500);

  AudioRecorder get _recorder => ref.read(audioRecorderProvider);

  @override
  CaptureProgress build() {
    ref.onDispose(() {
      _clock?.cancel();
      _amplitude?.cancel();
    });
    return const CaptureProgress();
  }

  /// What the microphone can do, asked **without prompting**.
  ///
  /// Safe to call when a screen opens, which is the point: a permission
  /// dialogue raised by opening a screen is a dialogue nobody asked for.
  Future<void> check() async {
    // Caught for the reason `NotificationController.refreshBlocker` is
    // (Stage 46): the recorder screen asks this from a discarded
    // `Future.microtask`, so a throw has no listener. `DeviceAudioRecorder`
    // already answers `blocked(unknown)` rather than throwing, which is
    // why this was never a defect in the shipped path — but a seam is a
    // seam, and the controller should not depend on one implementation's
    // good manners.
    try {
      final status = await _recorder.status();
      state = status.canRecord
          ? state.copyWith(clearBlocker: true)
          : state.copyWith(blocker: status.blocker ?? RecorderBlocker.unknown);
    } catch (_) {
      state = state.copyWith(blocker: RecorderBlocker.unknown);
    }
  }

  /// The user tapped record. Show the notice; record nothing.
  void askForConsent() {
    if (state.isLive || state.state == CaptureState.saving) return;
    state = state.copyWith(
      state: CaptureState.askingConsent,
      clearError: true,
      elapsedMs: 0,
    );
  }

  /// The user backed out of the notice. Nothing was recorded and nothing
  /// is said about it.
  void consentDeclined() {
    if (state.state != CaptureState.askingConsent) return;
    state = state.copyWith(state: CaptureState.idle);
  }

  /// The user confirmed everyone had been told. **The only path to the
  /// microphone.**
  ///
  /// Permission is asked for here, which is the moment the user said yes
  /// and not before.
  Future<void> consentGiven({
    required LanguageHint hint,
    String title = '',
    String description = '',
  }) async {
    if (state.state != CaptureState.askingConsent) return;

    final granted = await _recorder.prepare();
    if (!granted.canRecord) {
      state = state.copyWith(
        state: CaptureState.idle,
        blocker: granted.blocker ?? RecorderBlocker.permissionDenied,
      );
      return;
    }

    try {
      await _recorder.start();
    } on RecordFailed catch (refused) {
      state = state.copyWith(
        state: CaptureState.idle,
        blocker: refused.blocker,
      );
      return;
    }

    // Set **after** the platform confirmed it started, and before
    // anything else is awaited. The indicator is drawn from this.
    state = state.copyWith(
      state: CaptureState.recording,
      elapsedMs: 0,
      hint: hint,
      title: title,
      description: description,
      clearBlocker: true,
      clearError: true,
    );
    _startClock();
  }

  Future<void> pause() async {
    if (state.state != CaptureState.recording) return;

    await _recorder.pause();
    _clock?.cancel();
    _amplitude?.cancel();
    // Still `isLive`: a paused recorder is a recorder in the room, and the
    // indicator stays on screen.
    state = state.copyWith(state: CaptureState.paused, clearAmplitude: true);
  }

  Future<void> resume() async {
    if (state.state != CaptureState.paused) return;

    await _recorder.resume();
    state = state.copyWith(state: CaptureState.recording);
    _startClock();
  }

  /// Stop, and put it on the server.
  Future<void> stopAndSave() async {
    if (!state.isLive) return;

    _clock?.cancel();
    _amplitude?.cancel();
    final elapsed = state.elapsedMs;

    final CapturedAudio? captured;
    try {
      captured = await _recorder.stop();
    } on RecordFailed catch (lost) {
      state = state.copyWith(
        state: CaptureState.idle,
        blocker: lost.blocker,
        elapsedMs: 0,
      );
      return;
    }

    // The recorder does not always report a duration; the clock always
    // does. Taking the recorder's when it has one keeps the two honest.
    final declared = captured == null
        ? 0
        : captured.durationMs > 0
        ? captured.durationMs
        : elapsed;

    if (captured == null || captured.bytes.isEmpty || declared <= 0) {
      // Record and stop in the same second. No row, no error, no trace.
      //
      // The duration is in the test and not only the bytes: a recorder
      // stopped inside the first tick hands back a real container header
      // with no audio behind it, and the figure this would declare is
      // zero — which `storage.check_duration` refuses, correctly. Caught
      // here it costs nothing; caught there the row had already been
      // registered, so the screen offered a **retry that could never
      // succeed** and left a recording behind with no audio.
      //
      // `CapturedAudio.isEmpty` is deliberately not what is asked: it is
      // true whenever the *platform* reported no duration, which is the
      // normal case on a recorder that reports none at all.
      // Said, not swallowed (R57). The state goes back to the start
      // **and** carries the fact, so the screen can explain the one
      // thing that just happened.
      state = const CaptureProgress(capturedNothing: true);
      return;
    }

    _held = CapturedAudio(
      bytes: captured.bytes,
      contentType: captured.contentType,
      durationMs: declared,
    );

    state = state.copyWith(state: CaptureState.saving, elapsedMs: elapsed);
    await _save();
  }

  /// Try the upload again, with the bytes still in memory.
  Future<void> retry() async {
    if (state.state != CaptureState.failed || _held == null) return;
    state = state.copyWith(state: CaptureState.saving, clearError: true);
    await _save();
  }

  /// Throw the recording away.
  ///
  /// Used from two places: the notice somebody backs out of, and the
  /// failed-upload state. Both have to leave **nothing** — no bytes, no
  /// row, no temporary file.
  Future<void> discard() async {
    _clock?.cancel();
    _amplitude?.cancel();
    _held = null;

    final rowId = _rowId;
    _rowId = null;

    if (state.isLive) await _recorder.discard();

    if (rowId != null) {
      // A row was created and its audio never arrived. Deleted rather than
      // left: an empty recording in somebody's list is a recording they
      // have to work out the meaning of.
      try {
        await ref.read(meetingsRepositoryProvider).delete(rowId);
      } on Object {
        // The orphan sweep will deal with it. Not worth an error on a
        // screen somebody is leaving.
      }
    }

    state = const CaptureProgress();
    ref.read(recordingListProvider.notifier).refresh();
  }

  /// Clear a finished capture so the screen is ready for the next one.
  void done() {
    if (state.state == CaptureState.saving) return;
    _held = null;
    _rowId = null;
    state = const CaptureProgress();
  }

  // --- the four requests --------------------------------------------------

  /// Hand the capture to the upload queue, and say what happened.
  ///
  /// Release 2 Phase P. Three outcomes rather than two:
  ///
  /// - **sent** — the queue registered the row and the bytes landed, so
  ///   the screen opens the meeting, which is what it always did;
  /// - **kept** — the bytes are sealed on this device and the queue will
  ///   keep trying. Nothing failed, there is nothing to retry, and there
  ///   is no row to open yet;
  /// - **not kept** — the vault refused, which is a disk this app cannot
  ///   write to. Then and only then this controller uploads the bytes
  ///   itself, exactly as it did before this phase, because a meeting that
  ///   cannot be kept can still be sent.
  Future<void> _save() async {
    final held = _held;
    if (held == null) return;

    final clock = ref.read(clockProvider);
    final queue = ref.read(meetingUploadsProvider.notifier);

    final localId = await queue.add(
      bytes: held.bytes,
      contentType: held.contentType,
      durationMs: held.durationMs,
      title: state.title,
      description: state.description,
      languageHint: state.hint,
      startedAt: clock().subtract(Duration(milliseconds: held.durationMs)),
    );

    if (localId != null) {
      // The vault has them. Letting go here rather than after the upload
      // is deliberate: two copies of a meeting's audio is one more than
      // this product should ever hold.
      _held = null;

      await queue.pump();

      final entry = queue.entry(localId);
      final sent = entry == null || entry.state == UploadState.done;

      state = state.copyWith(
        state: CaptureState.idle,
        elapsedMs: 0,
        savedRecordingId: sent ? entry?.recordingId : null,
        queuedLocalId: sent ? null : localId,
        clearError: true,
      );
      if (sent) ref.read(recordingListProvider.notifier).refresh();
      return;
    }

    await _sendFromMemory(held);
  }

  /// The old path, kept for a device that cannot keep the bytes.
  Future<void> _sendFromMemory(CapturedAudio held) async {
    final repository = ref.read(meetingsRepositoryProvider);
    final clock = ref.read(clockProvider);

    try {
      // The row first, because it carries the consent stamp and has to
      // exist before any bytes do. Reused on a retry rather than created
      // again.
      final row = _rowId == null
          ? await repository.register(
              consentAcknowledged: true,
              title: state.title,
              durationMs: held.durationMs,
              languageHint: state.hint,
              description: state.description,
              source: RecordingSource.device,
              startedAt: clock().subtract(Duration(milliseconds: held.durationMs)),
            )
          : null;
      _rowId ??= row?.id;

      final ticket = await repository.ticketFor(
        _rowId!,
        contentType: held.contentType,
        byteSize: held.byteSize,
        durationMs: held.durationMs,
      );

      await repository.upload(ticket, held.bytes);
      final saved = await repository.confirm(_rowId!);

      // The bytes go the moment they are no longer needed.
      _held = null;
      final id = _rowId;
      _rowId = null;

      state = state.copyWith(
        state: CaptureState.idle,
        elapsedMs: 0,
        savedRecordingId: id ?? saved.id,
        clearError: true,
      );
      ref.read(recordingListProvider.notifier).refresh();
    } on MeetingsUnavailable catch (refused) {
      state = state.copyWith(
        state: CaptureState.failed,
        error: refused.message,
      );
    } on Object {
      state = state.copyWith(state: CaptureState.failed);
    }
  }

  // --- the clocks ---------------------------------------------------------

  void _startClock() {
    _clock?.cancel();
    _amplitude?.cancel();

    _clock = Timer.periodic(tick, (_) {
      if (!state.state.isTicking) return;
      state = state.copyWith(state: state.state, elapsedMs: state.elapsedMs + tick.inMilliseconds);
    });

    _amplitude = Timer.periodic(levelTick, (_) async {
      if (!state.state.isTicking) return;
      final level = await _recorder.amplitude();
      if (!state.state.isTicking) return;
      state = level == null
          ? state.copyWith(clearAmplitude: true)
          : state.copyWith(amplitude: level);
    });
  }
}

final recorderProvider = NotifierProvider<RecorderController, CaptureProgress>(
  RecorderController.new,
);

/// Whether a recording is in progress, for anything that has to show the
/// indicator.
///
/// A narrow provider so that the app shell can watch *this* rather than the
/// whole capture state: the shell redraws when recording starts and stops
/// and not once a second while the clock ticks.
final isRecordingProvider = Provider<bool>(
  (ref) => ref.watch(recorderProvider).isLive,
);

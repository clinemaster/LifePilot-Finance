import 'dart:typed_data';

import '../domain/audio_recorder.dart';

/// A microphone that is never opened.
///
/// Stands in [AudioRecorder] for tests and for a mock build, where there is
/// no reason to ask somebody for microphone access to look at a demo — and
/// no reason to record a room full of people to review a screen.
///
/// Every state above it is reachable from a widget test because of this
/// class: a refused permission, a permanent refusal that only Settings can
/// undo, a phone with no microphone, a recording that captured nothing, a
/// platform that fails on stop. None of those can be produced on a device
/// on demand.
///
/// It hands back a real **ISO-BMFF header** rather than arbitrary bytes, so
/// anything on the way through that sniffs the content type does its actual
/// job. A fake returning `[1, 2, 3]` would have the server's sniff refuse
/// it, and the tests would be exercising that refusal instead of the
/// upload.
class FakeAudioRecorder implements AudioRecorder {
  FakeAudioRecorder({
    this.blocker,
    this.capturesNothing = false,
    this.failsOnStop = false,
    Uint8List? bytes,
    this.contentType = 'audio/mp4',
    this.durationMs = 0,
  }) : bytes = bytes ?? aSmallM4a();

  /// Set to make [start] throw — the permission states a screen has to
  /// explain and a device cannot be put into on demand.
  RecorderBlocker? blocker;

  /// Set to make [stop] return null: somebody tapped record and stop in
  /// the same second. Must leave no row and show no error.
  bool capturesNothing;

  /// Set to make [stop] throw, which is the platform losing a recording
  /// that was running a moment ago.
  bool failsOnStop;

  Uint8List bytes;
  String contentType;

  /// What [stop] reports. Usually zero, because the real recorder does not
  /// know either and the controller is the thing counting.
  int durationMs;

  // --- what it was asked to do, in order ----------------------------------

  /// Every call, named. The assertion a recorder test makes: that a pause
  /// paused rather than stopped, and that nothing started without a tap.
  final List<String> asked = [];

  int startCalls = 0;
  int prepareCalls = 0;
  int statusCalls = 0;
  int discardCalls = 0;

  bool _running = false;
  bool _streaming = false;

  /// Whether a streamed capture may be kept for upload.
  ///
  /// False reaches the case the device hits past `pcmCeilingBytes`: the
  /// transcript completes and the playback copy is gone. A reviewer sees
  /// it through Review controls; a test sets it directly.
  bool keepsTheAudio = true;
  bool _paused = false;

  bool get isPaused => _paused;

  /// What the microphone claims it can do. Settable, because *blocked* is
  /// a state a screen has to draw before anybody taps.
  RecorderStatus? reports;

  @override
  Future<RecorderStatus> status() async {
    statusCalls++;
    asked.add('status');
    return reports ??
        (blocker == null
            ? const RecorderStatus(canRecord: true)
            : RecorderStatus.blocked(blocker!));
  }

  @override
  Future<RecorderStatus> prepare() async {
    prepareCalls++;
    asked.add('prepare');
    return reports ??
        (blocker == null
            ? const RecorderStatus(canRecord: true)
            : RecorderStatus.blocked(blocker!));
  }

  @override
  Future<void> start() async {
    startCalls++;
    asked.add('start');
    if (blocker != null) throw RecordFailed(blocker!);
    _running = true;
    _paused = false;
  }

  /// Release 2 Phase N. Canned PCM, so a live meeting can be reviewed and
  /// tested without a microphone.
  ///
  /// The chunks are **silence**, deliberately: what a test asserts about
  /// them is that they were sent, and the words come from
  /// `FakeTranscriptionStream`, which is the other half of the same
  /// pretence. Putting a tone in here would be inventing audio nobody
  /// listens to.
  @override
  Future<Stream<Uint8List>> startStreaming() async {
    startCalls++;
    asked.add('startStreaming');
    if (blocker != null) throw RecordFailed(blocker!);
    _running = true;
    _paused = false;
    _streaming = true;

    // Twenty chunks of a tenth of a second each — enough that a screen
    // sees several frames and a test does not wait.
    return Stream.periodic(
      const Duration(milliseconds: 100),
      (_) => Uint8List(pcmSampleRate ~/ 10 * 2),
    ).take(20);
  }

  @override
  Future<void> pause() async {
    asked.add('pause');
    _paused = true;
  }

  @override
  Future<void> resume() async {
    asked.add('resume');
    _paused = false;
  }

  @override
  Future<CapturedAudio?> stop() async {
    asked.add('stop');
    _running = false;
    _paused = false;

    if (failsOnStop) throw const RecordFailed(RecorderBlocker.unavailable);
    if (capturesNothing) return null;

    if (_streaming) {
      _streaming = false;
      // A live capture answers with a WAV, like the device does — and
      // `keepsTheAudio` is how a test reaches the case where the ceiling
      // was passed and only the transcript survived.
      if (!keepsTheAudio) return null;
      return CapturedAudio(
        bytes: bytes,
        contentType: 'audio/wav',
        durationMs: durationMs,
      );
    }

    return CapturedAudio(
      bytes: bytes,
      contentType: contentType,
      durationMs: durationMs,
    );
  }

  @override
  Future<void> discard() async {
    discardCalls++;
    asked.add('discard');
    _running = false;
    _paused = false;
  }

  @override
  Future<bool> isRecording() async => _running && !_paused;

  @override
  Future<double?> amplitude() async => 0.4;

  @override
  Future<void> dispose() async {
    asked.add('dispose');
    _running = false;
  }

  /// The first bytes of a real m4a: an ISO-BMFF box with an audio brand.
  ///
  /// `ftyp` at offset 4 and `M4A ` at 8 is exactly what the server's
  /// `storage.sniff` reads to tell a meeting from a photograph — the two
  /// are the same container, so the brand is the only thing separating
  /// them.
  static Uint8List aSmallM4a() {
    final header = <int>[
      0x00, 0x00, 0x00, 0x18, // box size
      0x66, 0x74, 0x79, 0x70, // "ftyp"
      0x4D, 0x34, 0x41, 0x20, // "M4A "
    ];
    return Uint8List.fromList([...header, ...List.filled(512, 0)]);
  }
}

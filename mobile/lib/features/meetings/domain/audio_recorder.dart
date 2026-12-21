import 'dart:typed_data';

/// Why nothing can be recorded.
///
/// Each is a different sentence and a different next step, which is why
/// they are not one boolean — the same reasoning as [SpeechBlocker] and
/// [PickBlocker], and all three stay separate because a microphone refusal
/// and a camera refusal are different grants a user may answer differently.
enum RecorderBlocker {
  /// Asked, and said no. Asking again is allowed.
  permissionDenied,

  /// Said no and asked not to be asked again, so only the system settings
  /// can undo it. The screen offers that rather than a button that would
  /// do nothing.
  permissionPermanentlyDenied,

  /// There is no microphone, which nothing the user does in this app will
  /// change.
  noMicrophone,

  /// The platform refused to start or the file could not be written.
  unavailable,

  /// Anything else the platform did.
  unknown,
}

/// Recording could not start or could not finish, and this is why.
///
/// Thrown rather than returned, because it is the unusual outcome.
/// Stopping a recording the user started is **not** this.
class RecordFailed implements Exception {
  const RecordFailed(this.blocker, {this.detail = ''});

  final RecorderBlocker blocker;

  /// The platform's own words, for a log rather than for a screen.
  final String detail;

  @override
  String toString() =>
      'RecordFailed($blocker)${detail.isEmpty ? '' : ': $detail'}';
}

/// What the microphone can currently do.
///
/// Asked **without prompting**, so a screen can show the right thing
/// before anybody taps. A permission dialogue raised by opening a screen
/// is a dialogue nobody asked for, and is how people learn to tap Deny by
/// reflex.
class RecorderStatus {
  const RecorderStatus({required this.canRecord, this.blocker});

  const RecorderStatus.blocked(RecorderBlocker reason)
    : canRecord = false,
      blocker = reason;

  final bool canRecord;
  final RecorderBlocker? blocker;

  bool get isBlocked => !canRecord;
}

/// A finished recording, in memory.
///
/// ## Why the bytes and not a path
///
/// The upload path this product already has takes bytes: a ticket, a `PUT`,
/// a confirm. Handing a file path to the repository would mean the
/// repository knowing about the filesystem, and the one thing that may know
/// about the filesystem is the implementation below.
///
/// It also means the **fake** can be complete. Every state worth testing —
/// a refused permission, a send that fails, a recording too long to accept
/// — is reachable from a widget test because of that.
///
/// The cost is honest and bounded: ninety minutes of m4a is tens of
/// megabytes, which is held once, briefly, between stopping and uploading.
/// `RecorderController` drops the reference the moment the upload
/// completes, and never writes it anywhere — the same posture the wallet's
/// upload queue takes for a scan, and for the same reason
/// (decision **D123**).
/// How many streamed bytes may be kept for upload.
///
/// `lifepilot_api.storage.MAX_BYTES` for audio, which the store enforces
/// and which this must not exceed — a ticket is refused before any bytes
/// move, so accumulating past it would mean discovering at the end that
/// none of it could be sent.
const int pcmCeilingBytes = 150 * 1024 * 1024;

/// The sample rate and width the streaming mode uses.
///
/// Named so the WAV header and the ceiling arithmetic read from one place
/// rather than three literals that can disagree.
const int pcmSampleRate = 16000;
const int pcmChannels = 1;
const int pcmBitsPerSample = 16;

class CapturedAudio {
  const CapturedAudio({
    required this.bytes,
    required this.contentType,
    required this.durationMs,
  });

  final Uint8List bytes;

  /// `audio/mp4` or `audio/wav` — the only two the store accepts
  /// (decision D72). The recorder is configured for the first.
  final String contentType;

  /// How long it ran, measured by the recorder.
  ///
  /// This is the **device's** figure and that is correct: the server has no
  /// decoder, and the phone is the only thing that knows how long it
  /// recorded for. It is the one duration in this feature the app
  /// produces, which is why `storage.check_duration` checks it twice on
  /// the way in.
  final int durationMs;

  int get byteSize => bytes.length;

  bool get isEmpty => bytes.isEmpty || durationMs <= 0;
}

/// Capturing audio, as something a test can stand in for.
///
/// ## Why this is a seam at all
///
/// The implementation is a platform plugin, so it cannot run in
/// `flutter test` — the same reason `SpeechService` and `DocumentPicker`
/// are seams. Everything worth testing is what the app *does* with what it
/// was handed: that an indicator is on screen whenever this is running,
/// that a pause leaves the elapsed time alone, that a refused permission
/// explains itself.
///
/// ## There is no method here that starts without being asked
///
/// [start] is called from a tap and from nowhere else — no scheduler, no
/// background trigger, no autostart on screen open. That absence is
/// §8.6's fourth requirement and the directive's prohibition on covert
/// recording, and it is a thing to keep absent rather than a feature to
/// add later. `test/meetings/architecture_test.dart` reads this feature's
/// source and fails the build if anything calls [start] outside a
/// user-initiated path.
abstract class AudioRecorder {
  /// What the microphone can do, **without asking for anything**.
  Future<RecorderStatus> status();

  /// Ask for permission, at the moment the user says yes and never before.
  Future<RecorderStatus> prepare();

  /// Begin capturing.
  ///
  /// Throws [RecordFailed] when it cannot. Calling this while already
  /// recording is a programming error rather than a user-reachable state —
  /// `RecorderController` is the only caller and it holds the state that
  /// prevents it.
  Future<void> start();

  /// Start capturing and hand the bytes over as they arrive.
  ///
  /// Release 2 Phase N, for live transcription: something has to be able
  /// to send audio onward while it is still being spoken, and [start]
  /// above writes a file nobody can read until it closes.
  ///
  /// The stream yields **16-bit PCM at 16 kHz, mono** — not the `m4a`
  /// [start] produces. A container cannot be streamed usefully; its
  /// headers are written at the end.
  ///
  /// [stop] still answers with a [CapturedAudio], built from the same
  /// bytes as a WAV, so a live meeting can keep its audio. That has a
  /// ceiling and it is **lower than the product's**, which is the one
  /// thing to know before relying on it:
  ///
  /// > PCM16 at 16 kHz mono is 32,000 bytes a second, so the store's
  /// > 150 MB cap is about **78 minutes** — where D72 permits ninety. Past
  /// > that the transcript still completes and the audio is dropped, with
  /// > the screen saying so. See [pcmCeilingBytes].
  ///
  /// There is **one caller of this**, for the same reason there is one
  /// caller of [start]: `test/meetings/architecture_test.dart` holds it,
  /// because a second way to open a microphone is a second thing to audit.
  Future<Stream<Uint8List>> startStreaming();

  /// Stop the clock without ending the recording.
  ///
  /// Decision **D71**: one file where the platform allows it. Both of the
  /// platforms this ships on do, which is why there is no `recording_part`
  /// table — and why this is `pause` rather than `stopSegment`.
  Future<void> pause();

  Future<void> resume();

  /// Finish, and hand over what was captured.
  ///
  /// Returns null when nothing was captured at all — a recording stopped
  /// in the same instant it started. That is not an error and must not
  /// produce one.
  Future<CapturedAudio?> stop();

  /// Throw it away without keeping it.
  ///
  /// Separate from [stop] because *"discard"* has to be a real operation:
  /// a recording somebody cancelled must leave no file and no row, and
  /// `stop` followed by not-uploading would leave the bytes in memory and
  /// the temporary file on disk.
  Future<void> discard();

  /// Whether capture is live **right now**, as the platform sees it.
  ///
  /// The controller keeps its own state and this is the second opinion:
  /// the indicator must be right even if the two disagree, so it is drawn
  /// from whichever says *recording*.
  Future<bool> isRecording();

  /// How loud it is, 0 to 1, or null where the platform does not say.
  ///
  /// Used only to animate the indicator. **Not** a figure anybody acts on,
  /// and a null is drawn as a steady indicator rather than as silence —
  /// an indicator that stopped moving would read as a recording that had
  /// stopped.
  Future<double?> amplitude();

  /// Release the platform's hold on the microphone.
  Future<void> dispose();
}

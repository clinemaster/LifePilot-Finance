/// Listening to a recording, as something a test can stand in for.
///
/// Phase 2 Stage 19, closing risk **R55**. Until now a recording could be
/// made, uploaded, transcribed, corrected word by word and approved —
/// and never **heard**. What the app offered instead was the signed URL,
/// in a dialogue, for somebody to copy into a browser.
///
/// Stage 11 recorded the reason as *"a player is a platform capability;
/// the signed URL is offered instead"*, which describes a cost rather
/// than an obstacle: this app already had four platform seams, one of
/// them for the microphone. This is the fifth, and it is the same shape
/// as the other four on purpose.
///
/// ## Why it matters more than "nice to have"
///
/// The directive asks for an **editable timestamped transcript** and a
/// **review-and-approve** step. Correcting a word a machine misheard, and
/// then signing your name under the result, is guesswork unless you can
/// listen to the moment it came from. Every segment already carries
/// `startMs`; this is what makes that number worth something.
library;

/// Why nothing can be played.
///
/// Separate cases because each is a different sentence and a different
/// next step — the same reasoning as [RecorderBlocker], and the same
/// refusal to collapse them into a boolean.
enum PlaybackBlocker {
  /// The link expired, or the server would not issue one. Asking again is
  /// the fix, and the controller does it once before giving up.
  linkExpired,

  /// The audio is not on the server: never uploaded, or swept.
  notStored,

  /// The platform refused the file — a codec it cannot open.
  unsupported,

  /// No network, or the transfer failed part way.
  unreachable,

  /// Anything else the platform did.
  unknown,
}

/// Playback could not start or could not continue.
class PlaybackFailed implements Exception {
  const PlaybackFailed(this.blocker, {this.detail = ''});

  final PlaybackBlocker blocker;

  /// The platform's own words, for a log rather than for a screen.
  final String detail;

  @override
  String toString() =>
      'PlaybackFailed($blocker)${detail.isEmpty ? '' : ': $detail'}';
}

/// Where the playhead is, and whether it is moving.
///
/// One object rather than three streams, because a screen that reads them
/// separately can paint a position from one frame against a duration from
/// another — which shows a scrubber past its own end for one frame, and
/// looks like a bug in the recording.
class Playhead {
  const Playhead({
    this.positionMs = 0,
    this.durationMs = 0,
    this.isPlaying = false,
    this.isLoading = false,
    this.hasEnded = false,
  });

  /// How far in, in milliseconds. The unit every timestamp in this
  /// feature uses, so nothing here converts anything.
  final int positionMs;

  /// How long the audio is, as the **player** measures it, or 0 before it
  /// knows.
  ///
  /// Not the same number as `Recording.durationMs`, and deliberately not
  /// reconciled with it: that figure is the server's (measured from the
  /// container since backend Stage 16) and this one is whatever the
  /// platform decoder reports. The scrubber is drawn from this one,
  /// because a scrubber that disagrees with the audio under it is worse
  /// than one that disagrees with a label.
  final int durationMs;

  final bool isPlaying;

  /// Fetching the link, or opening the file. Distinct from [isPlaying]
  /// because a spinner and a pause button are different answers.
  final bool isLoading;

  /// Played to the end. The next tap starts again from the beginning
  /// rather than doing nothing.
  final bool hasEnded;

  bool get isIdle => !isPlaying && !isLoading;

  Playhead copyWith({
    int? positionMs,
    int? durationMs,
    bool? isPlaying,
    bool? isLoading,
    bool? hasEnded,
  }) => Playhead(
    positionMs: positionMs ?? this.positionMs,
    durationMs: durationMs ?? this.durationMs,
    isPlaying: isPlaying ?? this.isPlaying,
    isLoading: isLoading ?? this.isLoading,
    hasEnded: hasEnded ?? this.hasEnded,
  );
}

/// Playing one recording's audio.
///
/// ## It takes a URL, never a path
///
/// Decision **D174** keeps a meeting's audio off this device's
/// filesystem, because a recording holds other people's voices and a
/// file left behind is a file nobody consented to. So this plays from the
/// signed expiring link the server issues, and
/// `test/meetings/architecture_test.dart` still fails the build if
/// anything in this feature touches `File`.
///
/// The honest limit is stated where it belongs — in the Stage 19 report,
/// as risk R71: what a platform player buffers while streaming is the
/// platform's business and not something this app can see.
abstract class AudioPlayer {
  /// Where the playhead is, continuously.
  ///
  /// A broadcast stream, because two widgets watch it: the player bar and
  /// the transcript, which marks the segment being spoken.
  Stream<Playhead> get playhead;

  /// What the player currently thinks, for a first frame with no waiting.
  Playhead get now;

  /// Open [url] and hold it ready. Does **not** start playing.
  ///
  /// Separate from [play] so that opening a screen never makes a sound:
  /// the same instinct that keeps `AudioRecorder.start` to one caller.
  /// Throws [PlaybackFailed].
  Future<void> load(String url);

  /// Start, or carry on from where it was paused.
  Future<void> play();

  Future<void> pause();

  /// Move the playhead. Where a tapped transcript segment goes.
  Future<void> seek(int positionMs);

  /// Stop and let go of the platform's player.
  Future<void> dispose();
}

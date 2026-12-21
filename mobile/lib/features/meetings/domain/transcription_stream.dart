import 'dart:typed_data';

import 'transcript.dart';

/// A live transcription socket, as an interface the app can fake.
///
/// Release 2 Phase N. The **seventh** device seam in this project and
/// shaped like the six before it — `SpeechService`, `DocumentPicker`,
/// `DeviceNotifier`, `AudioRecorder`, `AudioPlayer`, `LinkOpener`: an
/// interface, a device implementation, a fake, and a `--dart-define` that
/// chooses between them.
///
/// It is a seam for the reason all of those are: **a widget test must
/// never reach a device or a network.** `test/core/seam_coverage_test.dart`
/// reads the seams out of `lib/` — a provider whose body constructs a
/// `Device*` class — so this one is covered by that gate the day it is
/// written, and a harness that forgets to override it fails the build
/// rather than opening a socket to a paid service.
///
/// ## What this is not
///
/// It is not the microphone. `AudioRecorder` is the microphone, and it has
/// exactly one caller of `start` for a reason the directive insists on.
/// This takes bytes somebody has already been given permission to capture
/// and sends them somewhere; it asks for no permission of its own and must
/// never be the thing that starts a recording.
///
/// ## The key
///
/// [open] takes a credential. It is used for one connection and held in
/// memory — never written down, never logged. The implementation must not
/// interpolate it into any diagnostic line, which is why `connect`'s
/// failures carry a [StreamBlocker] rather than the platform's own text.

/// Why a live transcription could not run.
///
/// Separate values rather than one boolean, the same reasoning as
/// `RecorderBlocker`: each is a different sentence and a different next
/// step, and *the network is down* and *your key expired* lead somebody
/// to do different things.
enum StreamBlocker {
  /// No network, or the host did not answer.
  unreachable,

  /// The provider refused the credential. For a temporary key this
  /// usually means it expired or had already been used — both of which
  /// are recoverable by asking the server for another.
  refused,

  /// The connection was open and dropped. Distinct from `unreachable`
  /// because a stream that ran for twenty minutes and stopped has words
  /// worth keeping, and a stream that never opened has none.
  dropped,

  /// The provider sent an error frame. Its text goes to a log, never to a
  /// screen.
  providerError,

  /// Anything else the platform did.
  unknown,
}

/// The stream could not start, or could not continue.
class StreamFailed implements Exception {
  const StreamFailed(this.blocker, {this.detail = ''});

  final StreamBlocker blocker;

  /// The platform's own words, **for a log**. Never shown, and never
  /// carrying the key — see the library note above.
  final String detail;

  /// Whether asking the server for another key and trying again is worth
  /// a tap.
  ///
  /// `providerError` is deliberately **not** retryable: the provider has
  /// stated something about the request, and sending the same request
  /// again would spend another session saying the same thing.
  bool get mayBeRetried =>
      blocker == StreamBlocker.unreachable ||
      blocker == StreamBlocker.refused ||
      blocker == StreamBlocker.dropped;

  @override
  String toString() =>
      'StreamFailed($blocker)${detail.isEmpty ? '' : ': $detail'}';
}

/// What arrived on the socket.
///
/// One class rather than a stream of segments, because the provider
/// revises what it has already said: a frame carries **the current state
/// of the tail of the transcript**, not an append. A consumer that treated
/// each frame as new text would print every word two or three times.
class HeardSoFar {
  const HeardSoFar({
    this.settled = const [],
    this.provisional = const [],
    this.settledTokens = const [],
    this.finalAudioMs = 0,
    this.totalAudioMs = 0,
    this.isFinished = false,
  });

  /// Words that have settled and will not change, grouped **for
  /// display**.
  ///
  /// Grouping tokens into readable lines happens twice in this product,
  /// and the division is deliberate rather than duplication:
  ///
  /// - **Here**, so something can be drawn while somebody is talking.
  ///   Nothing is stored from it.
  /// - **On the server**, in `segments.from_soniox`, which is the
  ///   authority: it applies the ceilings, the splitting and the index
  ///   assignment that the rest of the product addresses a segment by.
  ///
  /// So the transcript that gets **kept** is the server's reading of
  /// [settledTokens], never this list. If the two ever disagree about
  /// where a sentence breaks, the stored one is right and this one was
  /// only ever a preview.
  final List<TranscriptSegment> settled;

  /// Words the next second of audio may revise. Shown differently, and
  /// **never** sent to the server as part of a finalise.
  final List<TranscriptSegment> provisional;

  /// How much audio the provider has turned into settled words, and into
  /// settled plus provisional. Both are the provider's figures.
  final int finalAudioMs;
  final int totalAudioMs;

  /// The provider has closed the stream and nothing more is coming.
  final bool isFinished;

  /// The settled tokens exactly as the provider sent them.
  ///
  /// This is what `POST /live/{id}/finalise/` is given, untouched, so the
  /// server reads them with the same parser it uses for an uploaded
  /// recording. Provisional tokens are **not** in here: a guess the next
  /// second may revise must never be stored as settled.
  final List<Map<String, Object?>> settledTokens;

  bool get hasWords => settled.isNotEmpty || provisional.isNotEmpty;
}

/// A socket that turns audio into words as it is spoken.
abstract class TranscriptionStream {
  /// Open the connection and send the configuration.
  ///
  /// [url], [apiKey], [config], [authHeader] and [protocols] come from the
  /// server, unchanged — see `LiveStream`. The key goes **with the
  /// connection**, never in the configuration message.
  ///
  /// Throws [StreamFailed]. Returns once the socket is open and the
  /// configuration has been accepted, so a caller may start sending audio
  /// immediately afterwards.
  Future<void> open({
    required String url,
    required String apiKey,
    required Map<String, Object?> config,
    String authHeader = '',
    List<String> protocols = const [],
  });

  /// Send one chunk of audio.
  ///
  /// Called many times a second, so it must not await a round trip.
  void send(Uint8List chunk);

  /// Tell the provider there is no more audio and let it finish.
  ///
  /// The provider answers with a last frame and closes. [heard] continues
  /// to emit until then, which is why this does not itself return the
  /// transcript — the words arrive the same way every other word did.
  Future<void> finish();

  /// Everything heard so far, revised as it settles.
  ///
  /// Broadcast, because the screen and the controller both listen.
  Stream<HeardSoFar> get heard;

  /// Close the socket without waiting for the provider to finish.
  ///
  /// For a cancelled meeting. Safe to call when nothing is open.
  Future<void> close();
}

/// How long a silence has to be before it ends a displayed line.
///
/// A second and a half, which is the **same number** the server's
/// `segments._GAP_MS` uses. Two constants rather than one because they are
/// in two languages on two sides of a wire, and `tests/test_soniox.py`
/// plus `test/meetings/live_stream_test.dart` each state their own — if
/// they ever drift, the preview breaks lines somewhere the stored
/// transcript does not, which is visible and harmless rather than wrong.
const int kDisplayGapMs = 1500;

/// One provider frame, read into something a screen can draw.
///
/// Pure, and that is the point: every awkward thing a provider can emit —
/// a token with no text, a revised tail, an empty frame, a finish — is
/// testable without a socket.
///
/// [carried] is the settled tokens from previous frames. A frame carries
/// the **current state of the tail**, so settled tokens accumulate across
/// frames while provisional ones are replaced wholesale on every frame.
HeardSoFar heardFrom(
  Object? frame, {
  List<Map<String, Object?>> carried = const [],
}) {
  if (frame is! Map) return HeardSoFar(settledTokens: carried);

  final tokens = frame['tokens'];
  final settledTokens = <Map<String, Object?>>[...carried];
  final provisionalTokens = <Map<String, Object?>>[];

  if (tokens is List) {
    for (final one in tokens) {
      if (one is! Map) continue;
      final token = one.cast<String, Object?>();
      final text = token['text'];
      if (text is! String || text.isEmpty) continue;
      // A missing flag counts as settled: the async transcript carries no
      // `is_final` at all, and reading its absence as provisional would
      // throw away every word of it.
      if (token['is_final'] == false) {
        provisionalTokens.add(token);
      } else {
        settledTokens.add(token);
      }
    }
  }

  return HeardSoFar(
    settled: groupTokens(settledTokens),
    provisional: groupTokens(provisionalTokens, startIndex: 0),
    settledTokens: settledTokens,
    finalAudioMs: _asMs(frame['final_audio_proc_ms']),
    totalAudioMs: _asMs(frame['total_audio_proc_ms']),
    isFinished: frame['finished'] == true,
  );
}

/// Whether a frame is the provider saying something went wrong.
///
/// Their error frames carry `error_code` and `error_type` and arrive on a
/// socket that opened successfully — a bad key does **not** fail the
/// handshake — so this is the only way to notice one.
bool isErrorFrame(Object? frame) =>
    frame is Map && (frame['error_code'] != null || frame['error_type'] != null);

/// Group tokens into readable lines, **for display only**.
///
/// Breaks on a change of speaker, then a gap, then sentence-ending
/// punctuation — the same order the server uses, and for the same reasons.
/// See `HeardSoFar.settled` on why this is a preview and not the
/// transcript.
List<TranscriptSegment> groupTokens(
  List<Map<String, Object?>> tokens, {
  int startIndex = 0,
}) {
  final grouped = <TranscriptSegment>[];
  final buffer = StringBuffer();
  var label = '';
  var start = 0;
  var end = 0;
  var open = false;

  void close() {
    final said = buffer.toString().trim();
    if (said.isNotEmpty) {
      grouped.add(
        TranscriptSegment(
          index: startIndex + grouped.length,
          startMs: start,
          endMs: end,
          durationMs: end - start,
          speakerLabel: label,
          text: said,
        ),
      );
    }
    buffer.clear();
  }

  for (final token in tokens) {
    final text = token['text'];
    if (text is! String || text.isEmpty) continue;

    final speaker = (token['speaker'] ?? '').toString();
    final began = _asMs(token['start_ms']);
    final finished = _asMs(token['end_ms']);

    if (open && (speaker != label || began - end > kDisplayGapMs)) {
      close();
      open = false;
    }
    if (!open) {
      label = speaker;
      start = began;
      end = finished;
      open = true;
    }

    buffer.write(text);
    end = finished > end ? finished : end;

    if (text.trimRight().endsWith('.') ||
        text.trimRight().endsWith('?') ||
        text.trimRight().endsWith('!')) {
      close();
      open = false;
    }
  }
  if (open) close();

  return grouped;
}

int _asMs(Object? value) {
  if (value is int) return value < 0 ? 0 : value;
  if (value is double) return value < 0 ? 0 : value.round();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

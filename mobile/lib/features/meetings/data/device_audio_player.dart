import 'dart:async';

import 'package:just_audio/just_audio.dart' as plugin;

import '../domain/audio_player.dart';
import '../../../core/platform/forget.dart';

/// The phone's own player, through the `just_audio` package.
///
/// ## Why a package at all
///
/// Playing an MP4-contained AAC stream over HTTPS, with a seekable
/// position, is the platform's media stack — ExoPlayer on Android,
/// AVPlayer on iOS — and reaching it needs a plugin the same way the
/// microphone did. `just_audio` is the one that exposes the three things
/// this feature needs and nothing it does not: a position stream, a seek
/// in milliseconds, and a duration the decoder measured.
///
/// It is the first dependency added since `record` in Stage 11, and the
/// justification is in `docs/RELEASE_1_PHASE_2_STAGE_19.md` because §1 of
/// the directive asks for one.
///
/// ## It is handed a URL, and never a path
///
/// Decision **D174**: a meeting's audio is not written to this device.
/// The source here is the server's signed expiring link, so nothing in
/// this feature opens, writes or deletes a file — which
/// `test/meetings/architecture_test.dart` enforces by reading the source.
///
/// What the platform buffers while streaming is the platform's business.
/// That is a real limit rather than a solved problem, and it is written
/// down as risk **R71** rather than implied by silence.
///
/// ## Everything interesting is in the controller
///
/// This class translates and nothing else: a plugin event becomes a
/// [Playhead], a plugin error becomes a [PlaybackFailed] with a blocker
/// the UI can word. Re-fetching an expired link, deciding which segment
/// is being spoken, and what a tap means all live in
/// `PlaybackController`, where a test can reach them.
class DeviceAudioPlayer implements AudioPlayer {
  DeviceAudioPlayer({plugin.AudioPlayer? player})
    : _player = player ?? plugin.AudioPlayer() {
    _subscription = _player.playerStateStream.listen(
      (_) => _publish(),
      onError: (Object _) => _publish(),
    );
    _positions = _player.positionStream.listen((_) => _publish());
  }

  final plugin.AudioPlayer _player;
  StreamSubscription<Object?>? _subscription;
  StreamSubscription<Object?>? _positions;

  final StreamController<Playhead> _playhead =
      StreamController<Playhead>.broadcast();

  Playhead _state = const Playhead();

  @override
  Stream<Playhead> get playhead => _playhead.stream;

  @override
  Playhead get now => _state;

  @override
  Future<void> load(String url) async {
    _set(const Playhead(isLoading: true));
    try {
      final duration = await _player.setUrl(url);
      _set(
        Playhead(durationMs: duration?.inMilliseconds ?? 0, isLoading: false),
      );
    } on plugin.PlayerException catch (refused) {
      // The platform opened the URL and did not like what came back. A
      // 403 is the expired capability — which is the one case worth
      // retrying — and anything else is the file itself.
      _set(const Playhead());
      throw PlaybackFailed(
        refused.code == 403 || refused.code == 401
            ? PlaybackBlocker.linkExpired
            : refused.code == 404
            ? PlaybackBlocker.notStored
            : PlaybackBlocker.unsupported,
        detail: '${refused.code}: ${refused.message}',
      );
    } on plugin.PlayerInterruptedException catch (interrupted) {
      _set(const Playhead());
      throw PlaybackFailed(PlaybackBlocker.unreachable, detail: '$interrupted');
    } catch (unknown) {
      _set(const Playhead());
      throw PlaybackFailed(PlaybackBlocker.unknown, detail: '$unknown');
    }
  }

  @override
  Future<void> play() async {
    // Deliberately not awaited: `play` on this plugin completes when
    // playback *finishes*, and a caller awaiting it would hang until the
    // meeting was over.
    forget(_player.play(), what: 'playing a recording');
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(int positionMs) =>
      _player.seek(Duration(milliseconds: positionMs < 0 ? 0 : positionMs));

  @override
  Future<void> dispose() async {
    await _subscription?.cancel();
    await _positions?.cancel();
    await _player.dispose();
    await _playhead.close();
  }

  void _publish() {
    final state = _player.playerState;
    _set(
      _state.copyWith(
        positionMs: _player.position.inMilliseconds,
        durationMs: _player.duration?.inMilliseconds ?? _state.durationMs,
        isPlaying:
            state.playing &&
            state.processingState != plugin.ProcessingState.completed,
        isLoading:
            state.processingState == plugin.ProcessingState.loading ||
            state.processingState == plugin.ProcessingState.buffering,
        hasEnded: state.processingState == plugin.ProcessingState.completed,
      ),
    );
  }

  void _set(Playhead next) {
    _state = next;
    if (!_playhead.isClosed) _playhead.add(next);
  }
}

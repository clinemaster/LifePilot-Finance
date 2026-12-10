import 'dart:async';

import '../domain/audio_player.dart';

/// A player that makes no sound.
///
/// Stands in [AudioPlayer] for tests and for a mock build, where there is
/// no server to issue a link and nothing to stream from it.
///
/// Every state above it is reachable from a widget test because of this
/// class: a link that expired, audio the server no longer has, a codec the
/// platform refuses, a transfer that dies part way, and the ordinary case
/// of a recording playing while somebody edits the transcript under it.
/// None of those can be produced on a device on demand.
///
/// ## The clock is driven, not simulated
///
/// [advance] moves the playhead by hand, so a test asserting *"the segment
/// being spoken is marked"* does not wait for real seconds to pass. A fake
/// that played in real time would make the transcript tests slow and
/// flaky, which is the shape of fake that gets deleted.
class FakeAudioPlayer implements AudioPlayer {
  FakeAudioPlayer({
    this.blocker,
    this.durationMs = 90 * 1000,
    this.failsOnSecondLoad = false,
  });

  /// Set to make [load] throw — the states a screen has to explain.
  ///
  /// Cleared by the first failed [load] when [failsOnSecondLoad] is
  /// false, which is how *the link expired, so fetch another and try
  /// again* is tested: the retry succeeds, as it would against a server
  /// that issued a fresh capability.
  PlaybackBlocker? blocker;

  /// Set to keep failing, for the case where asking again does not help
  /// and the screen has to stop offering it.
  bool failsOnSecondLoad;

  /// What the "decoder" reports. Deliberately settable and deliberately
  /// not the same number the server holds — see [Playhead.durationMs].
  int durationMs;

  /// Every URL this was asked to open, in order. One entry means the
  /// screen fetched a link once; two means it re-fetched after a refusal.
  final List<String> loaded = <String>[];

  final StreamController<Playhead> _playhead =
      StreamController<Playhead>.broadcast();

  Playhead _state = const Playhead();
  bool _disposed = false;

  @override
  Stream<Playhead> get playhead => _playhead.stream;

  @override
  Playhead get now => _state;

  @override
  Future<void> load(String url) async {
    loaded.add(url);

    final refusing = blocker;
    if (refusing != null) {
      if (!failsOnSecondLoad) blocker = null;
      _set(const Playhead());
      throw PlaybackFailed(refusing, detail: 'fake');
    }

    _set(Playhead(durationMs: durationMs));
  }

  @override
  Future<void> play() async {
    _set(_state.copyWith(isPlaying: true, hasEnded: false));
  }

  @override
  Future<void> pause() async {
    _set(_state.copyWith(isPlaying: false));
  }

  @override
  Future<void> seek(int positionMs) async {
    final at = positionMs < 0
        ? 0
        : (positionMs > durationMs ? durationMs : positionMs);
    _set(_state.copyWith(positionMs: at, hasEnded: false));
  }

  /// Move the playhead as if [by] milliseconds of audio had played.
  ///
  /// Only for tests. It is on the fake rather than on the interface
  /// because nothing in the app may advance a clock the platform owns.
  Future<void> advance(int by) async {
    final at = _state.positionMs + by;
    if (at >= durationMs) {
      _set(
        _state.copyWith(
          positionMs: durationMs,
          isPlaying: false,
          hasEnded: true,
        ),
      );
      return;
    }
    _set(_state.copyWith(positionMs: at));
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _playhead.close();
  }

  bool get isDisposed => _disposed;

  void _set(Playhead next) {
    _state = next;
    if (!_playhead.isClosed) _playhead.add(next);
  }
}

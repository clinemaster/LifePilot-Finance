import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/locale_providers.dart';
import '../../domain/audio_player.dart';
import '../../domain/meetings_repository.dart';
import 'meetings_providers.dart';

/// What the player bar and the transcript are both looking at.
///
/// One object, so a widget cannot read a position from this frame against
/// a duration from the last one — the reason [Playhead] is one object too.
class Playback {
  const Playback({
    this.recordingId = '',
    this.head = const Playhead(),
    this.error = '',
    this.canTryAgain = false,
  });

  /// Whose audio this is. Empty before anything is opened.
  final String recordingId;

  final Playhead head;

  /// A sentence for the screen, or empty. Worded here because the
  /// blockers are the app's own enum and the server's refusals are
  /// already sentences by the time they arrive.
  final String error;

  /// Whether offering *try again* would do anything. False for audio the
  /// server does not have, true for a link that expired twice — the same
  /// distinction the jobs queue drew in backend Stage 18.
  final bool canTryAgain;

  bool get isReady => head.durationMs > 0;
  bool get hasFailed => error.isNotEmpty;

  Playback copyWith({
    String? recordingId,
    Playhead? head,
    String? error,
    bool? canTryAgain,
  }) => Playback(
    recordingId: recordingId ?? this.recordingId,
    head: head ?? this.head,
    error: error ?? this.error,
    canTryAgain: canTryAgain ?? this.canTryAgain,
  );
}

/// Listening to one recording.
///
/// Phase 2 Stage 19, closing risk **R55**.
///
/// ## Nothing here starts on its own
///
/// [open] remembers which recording the screen is showing and **does not
/// fetch a link or make a sound**. The first request happens on a tap:
/// either [toggle] or [seekTo] from a transcript segment. A screen that
/// started streaming a ninety-minute meeting because somebody opened it
/// would spend their data for them — and the recorder's own rule, that
/// audio moves only from a tap, reads the same way from this side.
///
/// ## The link expires, and that is the interesting case
///
/// `audioUrl` hands back a capability that lives five minutes. A
/// ninety-minute meeting outlives it, so a player that opened the stream
/// once will be refused part way through. Rather than pretend otherwise:
/// a refusal that reads *expired* is retried **once**, with a fresh link,
/// because that is a request the server is happy to serve and the user
/// should never learn the word "capability".
///
/// Twice is a different answer, and the screen stops offering.
class PlaybackController extends Notifier<Playback> {
  StreamSubscription<Playhead>? _watching;

  /// Whether the player has a source open. Not derived from the playhead:
  /// a duration of zero is also what an unopened player reports.
  bool _loaded = false;

  @override
  Playback build() {
    ref.onDispose(() => _watching?.cancel());
    return const Playback();
  }

  /// Say which recording this is for. Idempotent, and silent.
  void open(String recordingId) {
    if (state.recordingId == recordingId) return;

    _watching?.cancel();
    _loaded = false;
    state = Playback(recordingId: recordingId);

    _watching = ref
        .read(audioPlayerProvider)
        .playhead
        .listen((head) => state = state.copyWith(head: head));
  }

  /// Play, or pause, or start again from the beginning.
  Future<void> toggle() async {
    final player = ref.read(audioPlayerProvider);

    if (state.head.isPlaying) {
      await player.pause();
      return;
    }

    if (!await _ready()) return;

    // Played to the end: the next tap is *again*, not nothing. A button
    // that does nothing reads as a broken recording.
    if (state.head.hasEnded) await player.seek(0);

    await player.play();
  }

  /// Move the playhead, and keep playing if it already was.
  ///
  /// This is what a tapped transcript segment calls, which is the whole
  /// reason `startMs` is on every segment.
  Future<void> seekTo(int positionMs, {bool thenPlay = false}) async {
    final player = ref.read(audioPlayerProvider);
    final wasPlaying = state.head.isPlaying;

    if (!await _ready()) return;

    await player.seek(positionMs);
    if (thenPlay || wasPlaying) await player.play();
  }

  /// After a failure, with a fresh link.
  Future<void> tryAgain() async {
    _loaded = false;
    state = state.copyWith(error: '', canTryAgain: false);
    await toggle();
  }

  /// Open the audio if it is not open yet. False when it could not be.
  Future<bool> _ready() async {
    if (_loaded) return true;

    final id = state.recordingId;
    if (id.isEmpty) return false;

    state = state.copyWith(
      head: state.head.copyWith(isLoading: true),
      error: '',
      canTryAgain: false,
    );

    // Two attempts, and the second one only for a link that died of age.
    for (var attempt = 0; attempt < 2; attempt++) {
      final String url;
      try {
        url = await ref.read(meetingsRepositoryProvider).audioUrl(id);
      } on MeetingsUnavailable catch (refused) {
        // The server's own sentence, already in the reader's language.
        _fail(refused.message, canTryAgain: true);
        return false;
      }

      try {
        await ref.read(audioPlayerProvider).load(url);
        _loaded = true;
        return true;
      } on PlaybackFailed catch (failed) {
        final isLast = attempt == 1;
        if (failed.blocker == PlaybackBlocker.linkExpired && !isLast) {
          // A fresh capability, and round again. The user is told
          // nothing, because nothing went wrong from where they sit.
          continue;
        }
        _fail(
          _said(failed.blocker),
          canTryAgain: _worthRetrying(failed.blocker),
        );
        return false;
      }
    }

    return false;
  }

  void _fail(String message, {required bool canTryAgain}) {
    state = state.copyWith(
      head: state.head.copyWith(isLoading: false, isPlaying: false),
      error: message,
      canTryAgain: canTryAgain,
    );
  }

  /// Whether *try again* is an honest offer for this blocker.
  bool _worthRetrying(PlaybackBlocker blocker) => switch (blocker) {
    PlaybackBlocker.notStored => false,
    PlaybackBlocker.unsupported => false,
    _ => true,
  };

  String _said(PlaybackBlocker blocker) {
    final strings = ref.read(appStringsProvider);
    return switch (blocker) {
      PlaybackBlocker.linkExpired => strings.meetPlayExpired,
      PlaybackBlocker.notStored => strings.meetPlayNotStored,
      PlaybackBlocker.unsupported => strings.meetPlayUnsupported,
      PlaybackBlocker.unreachable => strings.meetPlayUnreachable,
      PlaybackBlocker.unknown => strings.meetPlayFailed,
    };
  }
}

final playbackProvider =
    NotifierProvider.autoDispose<PlaybackController, Playback>(
      PlaybackController.new,
    );

/// Which segment the playhead is inside, by its start time.
///
/// Takes the starts rather than the segments so the transcript's own
/// model stays out of here: a list of `startMs`, ascending, and the
/// answer is an index or -1. The last segment runs to the end of the
/// audio, because nothing says where it stops.
int segmentAt(List<int> startsMs, int positionMs) {
  var found = -1;
  for (var index = 0; index < startsMs.length; index++) {
    if (startsMs[index] <= positionMs) {
      found = index;
    } else {
      break;
    }
  }
  return found;
}

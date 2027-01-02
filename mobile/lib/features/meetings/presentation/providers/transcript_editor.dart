import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/latest.dart';

import '../../domain/meetings_repository.dart';
import '../../domain/transcript.dart';
import 'meetings_providers.dart';

/// Where a transcript is, and why there is none when there is none.
///
/// Four, because *wait*, *nothing was said*, *it failed* and *nobody has
/// asked* are four different screens and a client that showed one of them
/// for all four would either spin forever or give up on something that is
/// coming.
enum TranscriptStatus {
  loading,
  ready,

  /// Still being transcribed. The screen polls.
  working,

  /// There is no speech in the recording, or the transcription failed, or
  /// nobody asked. The sentence says which; the screen offers nothing
  /// except what [canRetry] allows.
  absent,

  /// Something else went wrong, including a connection that is not there.
  failed,
}

/// What the transcript screen draws.
class TranscriptState {
  const TranscriptState({
    this.status = TranscriptStatus.loading,
    this.page,
    this.message = '',
    this.canRetry = false,
    this.savingIndex,
    this.saveError = '',
  });

  final TranscriptStatus status;
  final TranscriptPage? page;

  /// The server's sentence, when there is one to show.
  final String message;

  /// Whether asking for a transcription again could change the answer.
  ///
  /// False for *nothing was said*: the audio holds no speech, and offering
  /// to try again would spend somebody's allowance on the same answer.
  final bool canRetry;

  /// Which segment is being saved, so one row can show it without the
  /// whole screen going grey.
  final int? savingIndex;

  /// Why the last save failed. Shown next to the segment it was about.
  final String saveError;

  bool get hasSegments => (page?.segments.isNotEmpty ?? false);

  TranscriptState copyWith({
    TranscriptStatus? status,
    TranscriptPage? page,
    String? message,
    bool? canRetry,
    int? savingIndex,
    bool clearSaving = false,
    String? saveError,
  }) => TranscriptState(
    status: status ?? this.status,
    page: page ?? this.page,
    message: message ?? this.message,
    canRetry: canRetry ?? this.canRetry,
    savingIndex: clearSaving ? null : (savingIndex ?? this.savingIndex),
    saveError: saveError ?? this.saveError,
  );
}

/// Reading and correcting one transcript.
///
/// ## An edit persists, which is the gate
///
/// *A transcript edit persists.* So a save goes to the server and the
/// state is replaced with **what came back**, not with what was typed: the
/// server collapses whitespace and marks the segment edited, and a screen
/// showing the typed version would diverge from the stored one on the
/// first double space.
///
/// Nothing is autosaved. A note's body is autosaved because somebody is
/// composing it (Stage 7); a transcript segment is a correction to a
/// sentence, and a correction half-typed and saved would be worse than one
/// not saved at all. The editor saves when the field is submitted or
/// loses focus.
///
/// ## It polls while the server is working
///
/// Every [pollEvery] while the answer is *still being transcribed*, which
/// is the one code that means *ask again*. It stops the moment the answer
/// changes, and it never polls `absent` — a transcript that will not
/// arrive is not worth asking about.
class TranscriptEditorController extends Notifier<TranscriptState> {
  String? _recordingId;
  Timer? _poll;

  /// What the transcript is narrowed to. Release 2 Phase P, §8.
  String _search = '';

  String get search => _search;

  /// How often to ask while the server is working.
  ///
  /// Fifteen seconds, which is what the server's own `Retry-After` says —
  /// transcription is minutes, and polling every three would be four
  /// hundred requests for one answer.
  static const Duration pollEvery = Duration(seconds: 15);

  @override
  TranscriptState build() {
    ref.onDispose(() => _poll?.cancel());
    return const TranscriptState();
  }

  /// Always re-reads. See `RecordingController.open` for why the early
  /// return that was here was aimed at the wrong thing — transcription
  /// is a job, so a transcript that was not ready last visit is exactly
  /// what somebody has come back for.
  Future<void> open(String recordingId) async {
    final reopening = _recordingId == recordingId;
    _recordingId = recordingId;
    // A new transcript is not somebody's old search. Cleared here rather
    // than in the screen, because the screen's field is cleared by being
    // disposed and the controller outlives it — and cleared on a reopen
    // too, for that same reason: the field comes back empty, so a
    // controller still holding the old words would filter a transcript
    // against a search nothing on screen shows.
    _search = '';
    if (!reopening) state = const TranscriptState();
    await _load();
  }

  /// Narrow the transcript to lines holding [words], or widen it again.
  ///
  /// Release 2 Phase P, §8. Goes to the server: a segment is encrypted at
  /// rest, so the only thing in this product that can match the words is
  /// the one thing that can read them.
  Future<void> find(String words) async {
    _search = words;
    await _load();
  }

  Future<void> refresh() => _load();

  /// Orders the reads this controller makes, because [find] runs one per
  /// keystroke. See `core/providers/latest.dart`.
  final Latest _latest = Latest();

  Future<void> _load() async {
    final id = _recordingId;
    if (id == null) return;

    final ticket = _latest.take();

    try {
      final page = await ref
          .read(meetingsRepositoryProvider)
          .transcript(id, search: _search);
      // Somebody typed another letter while this was in flight. Its
      // answer is the answer to a question nobody is asking now.
      if (!_latest.holds(ticket)) return;
      _poll?.cancel();
      state = TranscriptState(status: TranscriptStatus.ready, page: page);
    } on MeetingsUnavailable catch (refused) {
      if (!_latest.holds(ticket)) return;
      if (MeetingCode.meansWaiting(refused.code)) {
        state = TranscriptState(
          status: TranscriptStatus.working,
          message: refused.message,
        );
        _schedulePoll();
        return;
      }

      _poll?.cancel();
      state = TranscriptState(
        status: TranscriptStatus.absent,
        message: refused.message,
        // Not for *nothing was said*: that answer will not change.
        canRetry: !MeetingCode.meansNever(refused.code),
      );
    } on Object {
      if (!_latest.holds(ticket)) return;
      _poll?.cancel();
      state = const TranscriptState(status: TranscriptStatus.failed);
    }
  }

  void _schedulePoll() {
    _poll?.cancel();
    _poll = Timer(pollEvery, _load);
  }

  /// One more page, appended.
  Future<void> more() async {
    final held = state.page;
    final id = _recordingId;
    if (held == null || id == null || !held.hasMore) return;

    final next = await ref
        .read(meetingsRepositoryProvider)
        .transcript(id, offset: held.nextOffset!, search: _search);

    state = state.copyWith(page: held.withMore(next));
  }

  /// Save one corrected segment.
  ///
  /// Returns true when it was stored. The caller needs that to decide
  /// whether to leave the field open: a refused edit must not be dismissed
  /// as though it had been saved.
  Future<bool> saveSegment(int index, String text) async {
    final held = state.page;
    if (held == null) return false;

    // Release 2 Phase P: `firstWhere`'s `orElse` read `segments.first`,
    // which **throws** on an empty list — and a narrowed transcript can
    // legitimately hold none. Reached when a search was typed into what
    // the test believed was the line being edited, which is a mistake a
    // person can make too.
    TranscriptSegment? was;
    for (final one in held.segments) {
      if (one.index == index) was = one;
    }
    if (was == null) return false;
    // Nothing to send, and nothing to say about it: a field that opened
    // and closed is not an edit.
    if (text.trim() == was.text.trim()) return true;

    state = state.copyWith(savingIndex: index, saveError: '');

    try {
      final changed = await ref
          .read(meetingsRepositoryProvider)
          .editSegment(held.transcriptId, index, text);

      // **What came back**, not what was typed.
      state = state.copyWith(
        page: held.withSegment(changed),
        clearSaving: true,
        saveError: '',
      );
      return true;
    } on MeetingsUnavailable catch (refused) {
      state = state.copyWith(clearSaving: true, saveError: refused.message);
      return false;
    } on Object {
      state = state.copyWith(clearSaving: true, saveError: ' ');
      return false;
    }
  }
}

final transcriptEditorProvider =
    NotifierProvider<TranscriptEditorController, TranscriptState>(
      TranscriptEditorController.new,
    );

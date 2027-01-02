import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/meetings_repository.dart';
import '../../domain/minutes.dart';
import 'meetings_providers.dart';

/// Where the minutes are.
enum MinutesStatus {
  loading,
  ready,

  /// Being drafted. The screen polls.
  working,

  /// There are none, and the sentence says why — nothing in the recording
  /// reads as a decision, or there is no transcript yet, or nobody has
  /// asked.
  absent,
  failed,
}

/// What the review screen draws.
class MinutesState {
  const MinutesState({
    this.status = MinutesStatus.loading,
    this.minutes,
    this.message = '',
    this.canDraft = false,
    this.needsTranscript = false,
    this.isSaving = false,
    this.isApproving = false,
    this.error = '',
    this.approvedNoteId,
  });

  final MinutesStatus status;
  final Minutes? minutes;

  /// The server's sentence, when there is one.
  final String message;

  /// Whether asking for a draft could produce one.
  ///
  /// False once there are minutes, and false for *nothing in this reads as
  /// a decision* — that answer will not change, and a button offering to
  /// spend the allowance on it again would be a button that lies.
  final bool canDraft;

  /// Whether the next step is transcribing rather than drafting. A
  /// different button, not a different sentence.
  final bool needsTranscript;

  final bool isSaving;
  final bool isApproving;

  /// Why the last write failed.
  final String error;

  /// Set once approval has happened, so the screen can offer the note.
  final String? approvedNoteId;

  bool get hasMinutes => minutes != null;

  bool get isApproved => minutes?.isApproved ?? false;

  /// Whether the body and items may still be changed.
  bool get isEditable => minutes?.isEditable ?? false;

  MinutesState copyWith({
    MinutesStatus? status,
    Minutes? minutes,
    String? message,
    bool? canDraft,
    bool? needsTranscript,
    bool? isSaving,
    bool? isApproving,
    String? error,
    String? approvedNoteId,
  }) => MinutesState(
    status: status ?? this.status,
    minutes: minutes ?? this.minutes,
    message: message ?? this.message,
    canDraft: canDraft ?? this.canDraft,
    needsTranscript: needsTranscript ?? this.needsTranscript,
    isSaving: isSaving ?? this.isSaving,
    isApproving: isApproving ?? this.isApproving,
    error: error ?? this.error,
    approvedNoteId: approvedNoteId ?? this.approvedNoteId,
  );
}

/// Reviewing, correcting and signing off one meeting's minutes.
///
/// ## Review before approve, and the screen cannot shortcut it
///
/// The directive asks for *review-and-approve*, and the server has no
/// endpoint that does both. Neither does this: [approve] acts on minutes
/// that are already loaded, so there is no path from *draft* to *approved*
/// that does not pass through the screen that shows them.
///
/// ## An approved set is read-only here too
///
/// The server refuses an edit with a 409. This refuses to send one, which
/// is not belt-and-braces: a screen that offered an editable field and
/// then showed a refusal would have invited somebody to type into a
/// document that cannot change.
///
/// ## Approval is idempotent, and the screen says which happened
///
/// A second call returns the same note. [MinutesState.approvedNoteId] is
/// set either way, so a retry whose first answer was lost opens the note
/// that exists rather than reporting a failure.
class MinutesReviewController extends Notifier<MinutesState> {
  String? _recordingId;
  Timer? _poll;

  /// How often to ask while a draft is being written.
  ///
  /// Five seconds, which is the server's own `Retry-After` for this:
  /// drafting is seconds where transcription is minutes.
  static const Duration pollEvery = Duration(seconds: 5);

  @override
  MinutesState build() {
    ref.onDispose(() => _poll?.cancel());
    return const MinutesState();
  }

  /// Always re-reads. See `RecordingController.open` for why the early
  /// return that was here was aimed at the wrong thing.
  ///
  /// It bites hardest on this screen: a draft is written by a job, so the
  /// whole reason somebody comes back to minutes is that they were not
  /// ready last time. Returning early meant the only way to see a
  /// finished draft was to pull to refresh.
  Future<void> open(String recordingId) async {
    final reopening = _recordingId == recordingId;
    _recordingId = recordingId;
    // A different meeting starts blank. The same one keeps what is on
    // screen while it is checked again, so a reopen does not flash.
    if (!reopening) state = const MinutesState();
    await _load();
  }

  Future<void> refresh() => _load();

  Future<void> _load() async {
    final id = _recordingId;
    if (id == null) return;

    try {
      final found = await ref.read(meetingsRepositoryProvider).minutes(id);
      _poll?.cancel();
      state = MinutesState(status: MinutesStatus.ready, minutes: found);
    } on MeetingsUnavailable catch (refused) {
      if (MeetingCode.meansWaiting(refused.code)) {
        state = MinutesState(
          status: MinutesStatus.working,
          message: refused.message,
        );
        _poll?.cancel();
        _poll = Timer(pollEvery, _load);
        return;
      }

      _poll?.cancel();
      state = MinutesState(
        status: MinutesStatus.absent,
        message: refused.message,
        canDraft: !MeetingCode.meansNever(refused.code) &&
            refused.code != MeetingCode.noTranscript,
        needsTranscript: refused.code == MeetingCode.noTranscript,
      );
    } on Object {
      _poll?.cancel();
      state = const MinutesState(status: MinutesStatus.failed);
    }
  }

  /// Ask the server to draft them. Explicit, and costed.
  Future<void> draft() async {
    final id = _recordingId;
    if (id == null) return;

    state = state.copyWith(status: MinutesStatus.working, error: '');

    try {
      final drafted = await ref
          .read(meetingsRepositoryProvider)
          .draftMinutes(id);

      if (drafted != null) {
        _poll?.cancel();
        state = MinutesState(status: MinutesStatus.ready, minutes: drafted);
        ref.read(recordingListProvider.notifier).refresh();
        return;
      }

      // Nothing came back: either the job is still running or it found
      // nothing. Asking settles which, and `_load` knows the difference.
      await _load();
    } on MeetingsUnavailable catch (refused) {
      _poll?.cancel();
      state = MinutesState(
        status: MinutesStatus.absent,
        message: refused.message,
        canDraft: !MeetingCode.meansNever(refused.code) &&
            !MeetingCode.meansOutOfAllowance(refused.code) &&
            refused.code != MeetingCode.noTranscript,
        needsTranscript: refused.code == MeetingCode.noTranscript,
      );
    } on Object {
      state = state.copyWith(status: MinutesStatus.failed);
    }
  }

  /// Save the reviewer's own summary.
  Future<bool> saveBody(String body) async {
    final held = state.minutes;
    if (held == null || !held.isEditable) return false;
    if (body == held.body) return true;

    return _write(() => ref
        .read(meetingsRepositoryProvider)
        .editMinutes(held.id, body: body));
  }

  /// Correct one item.
  Future<bool> saveItem(ItemEdit edit) async {
    final held = state.minutes;
    if (held == null || !held.isEditable) return false;

    return _write(() => ref
        .read(meetingsRepositoryProvider)
        .editMinutes(held.id, items: [edit]));
  }

  /// Mark an action done, or not going to happen.
  Future<bool> setState(String itemId, ItemState to) =>
      saveItem(ItemEdit(id: itemId, state: to));

  /// Say whether an extracted item is right.
  ///
  /// Release 2 Phase Q, §4 and §5 of the Phase 3 directive. **A different
  /// verb from [setState]**, because they answer different questions: that
  /// one says what happened to the thing the item describes, this one says
  /// whether a person has checked that the item is right at all.
  ///
  /// Confirming is **not** editing. The server leaves `is_edited` alone
  /// for a review on its own, because a reader using that flag to decide
  /// whether a human or a model wrote a line would be misled by a
  /// confirmation that claimed authorship.
  Future<bool> review(String itemId, ItemReview to) =>
      saveItem(ItemEdit(id: itemId, review: to));

  /// Say how much an action matters.
  ///
  /// §5's *priority, where supported*. No provider sets this — the server
  /// discards a priority a draft arrives with — so every value here was
  /// chosen by the owner.
  Future<bool> prioritise(String itemId, ItemPriority to) =>
      saveItem(ItemEdit(id: itemId, priority: to));

  Future<bool> _write(Future<Minutes> Function() request) async {
    state = state.copyWith(isSaving: true, error: '');

    try {
      final changed = await request();
      // What came back, not what was typed: the server collapses an
      // item's whitespace and recounts the open actions.
      state = state.copyWith(
        minutes: changed,
        isSaving: false,
        error: '',
      );
      return true;
    } on MeetingsUnavailable catch (refused) {
      state = state.copyWith(isSaving: false, error: refused.message);
      return false;
    } on Object {
      state = state.copyWith(isSaving: false, error: ' ');
      return false;
    }
  }

  /// Sign them off, which writes a note.
  ///
  /// Returns the note's id, or null when it was refused.
  Future<String?> approve() async {
    final held = state.minutes;
    if (held == null) return null;

    // Already approved: the note that exists is the answer, and this is
    // the local half of the server's own idempotence.
    if (held.isApproved) {
      final existing = held.noteId ?? '';
      if (existing.isNotEmpty) {
        state = state.copyWith(approvedNoteId: existing);
        return existing;
      }
    }

    state = state.copyWith(isApproving: true, error: '');

    try {
      final approval = await ref
          .read(meetingsRepositoryProvider)
          .approve(held.id);

      state = state.copyWith(
        minutes: approval.minutes,
        isApproving: false,
        approvedNoteId: approval.noteId,
        error: '',
      );
      ref.read(recordingListProvider.notifier).refresh();
      return approval.noteId;
    } on MeetingsUnavailable catch (refused) {
      state = state.copyWith(isApproving: false, error: refused.message);
      return null;
    } on Object {
      state = state.copyWith(isApproving: false, error: ' ');
      return null;
    }
  }
}

final minutesReviewProvider =
    NotifierProvider<MinutesReviewController, MinutesState>(
      MinutesReviewController.new,
    );

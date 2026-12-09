import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/time/clock.dart';
import '../../domain/note.dart';
import '../../domain/note_draft.dart';
import '../../domain/notes_repository.dart';
import 'notes_providers.dart';

/// Where the editor is, between opening and leaving.
enum EditorState {
  /// Reading the note, or the draft, or both.
  opening,

  /// Nothing has been typed since the last save.
  settled,

  /// Something has been typed and not saved.
  dirty,

  /// A save or an autosave is in flight.
  saving,

  /// The last attempt failed. **What was typed is still here** — that is
  /// the whole point of the state existing.
  failed,

  /// The note is not there any more.
  gone,
}

/// What the editor is holding, and what it has done with it.
class EditorSession {
  const EditorSession({
    required this.state,
    required this.title,
    required this.body,
    this.noteId,
    this.note,
    this.folderId,
    this.tags = const [],
    this.remindAt,
    this.savedAt,
    this.recovered,
    this.failure = '',
  });

  const EditorSession.opening()
    : state = EditorState.opening,
      title = '',
      body = '',
      noteId = null,
      note = null,
      folderId = null,
      tags = const [],
      remindAt = null,
      savedAt = null,
      recovered = null,
      failure = '';

  final EditorState state;

  /// What is in the fields right now, which is not necessarily what is
  /// saved — that is `note`.
  final String title;
  final String body;

  /// Null until the first save of a new note.
  final String? noteId;

  /// The note as the server last confirmed it.
  final Note? note;

  final String? folderId;
  final List<String> tags;
  final DateTime? remindAt;

  /// When the last successful save happened, for the "Saved" line.
  final DateTime? savedAt;

  /// A draft that was found and is being offered back.
  ///
  /// Non-null means a banner is showing and the fields hold the **draft**:
  /// taking it is doing nothing, and declining it puts the saved note
  /// back. Recovery is offered rather than applied silently, because
  /// silently replacing what somebody saved with what they abandoned is
  /// the one way this feature could lose work.
  final NoteDraft? recovered;

  /// Why the last attempt failed, in the words whoever refused it used.
  final String failure;

  bool get isNew => noteId == null;

  bool get isEmpty => title.trim().isEmpty && body.trim().isEmpty;

  bool get isDeleted => note?.isDeleted ?? false;

  bool get hasSomethingToSave =>
      state == EditorState.dirty || state == EditorState.failed;

  EditorSession copyWith({
    EditorState? state,
    String? title,
    String? body,
    String? noteId,
    Note? note,
    String? folderId,
    bool clearFolder = false,
    List<String>? tags,
    DateTime? remindAt,
    bool clearReminder = false,
    DateTime? savedAt,
    NoteDraft? recovered,
    bool clearRecovered = false,
    String? failure,
  }) => EditorSession(
    state: state ?? this.state,
    title: title ?? this.title,
    body: body ?? this.body,
    noteId: noteId ?? this.noteId,
    note: note ?? this.note,
    folderId: clearFolder ? null : folderId ?? this.folderId,
    tags: tags ?? this.tags,
    remindAt: clearReminder ? null : remindAt ?? this.remindAt,
    savedAt: savedAt ?? this.savedAt,
    recovered: clearRecovered ? null : recovered ?? this.recovered,
    failure: failure ?? this.failure,
  );
}

/// One note being written.
///
/// ## What this is for
///
/// Autosave, and the recovery that makes autosave safe. Decision **D74**
/// asked for a local draft and a cheap server one; this is the thing that
/// decides when each is written and what happens when they disagree.
///
/// ## Three timers would be wrong, so there is one
///
/// Typing fires [onTitle] and [onBody] on every keystroke. Writing on
/// every keystroke would mean a disk write per character and a request per
/// word, so a single timer is restarted on each change and does the work
/// once the typing stops:
///
/// - **the local draft** after [localAfter] — cheap, and the one that
///   survives the process being killed;
/// - **the server's draft** after [serverAfter] — a request, so less
///   often, and only for a note that has an id to send it to.
///
/// ## What happens on open, in order
///
/// 1. Read the note, if there is one.
/// 2. Look for a **local** draft. It is the newer of the two by
///    construction, because it is written first and more often.
/// 3. Failing that, look at the **server's** draft.
/// 4. Offer whichever was found, if it says anything the saved note does
///    not. The fields show the draft while the offer stands, so somebody
///    who ignores the banner and carries on typing keeps their work.
///
/// Nothing is applied silently. Replacing what somebody saved with what
/// they abandoned is the one way a feature like this loses work.
///
/// ## Why this is not a family
///
/// There is one editor. Riverpod's `family` would key a controller per
/// note id and keep them all alive, which is three timers and three
/// drafts for somebody flicking between notes — and `VoiceController` has
/// the same shape for the same reason: one microphone, one session.
///
/// So the screen calls [open] with the id it was given, and opening the
/// note that is already open does nothing. That last part is load-bearing:
/// a rebuild must not reset what somebody has typed.
class NoteEditorController extends Notifier<EditorSession> {
  /// How long after the last keystroke the local draft is written.
  ///
  /// Under a second, because the thing it is racing is the system killing
  /// the app — and a write to `shared_preferences` costs nothing.
  static const Duration localAfter = Duration(milliseconds: 600);

  /// And the server's, which is a request.
  static const Duration serverAfter = Duration(seconds: 3);

  Timer? _local;
  Timer? _server;
  bool _disposed = false;

  /// Which note is open, so reopening the same one is a no-op.
  ///
  /// `_opened` is set before the first `await`, because two `open` calls
  /// in the same frame — a rebuild during the first one — would otherwise
  /// both read the draft and the second would win with staler data.
  bool _opened = false;
  String? _openedId;

  @override
  EditorSession build() {
    ref.onDispose(() {
      _disposed = true;
      _local?.cancel();
      _server?.cancel();
    });

    return const EditorSession.opening();
  }

  /// Opens a note, or a blank editor when [noteId] is null.
  ///
  /// Idempotent for the same id. Called from the screen rather than from
  /// `build`, because `build` has no argument to be given one with.
  Future<void> open(String? noteId) async {
    if (_opened && _openedId == noteId) return;

    _opened = true;
    _openedId = noteId;
    _local?.cancel();
    _server?.cancel();
    state = const EditorSession.opening();

    await _open(noteId);
  }

  /// Leaves the editor, so the next `open` starts afresh.
  void close() {
    _opened = false;
    _openedId = null;
  }

  Future<void> _open(String? noteId) async {
    final drafts = ref.read(draftStoreProvider);
    final local = drafts.read(noteId);

    if (noteId == null) {
      // A note that has never been saved. Its local draft is the only
      // copy of what was typed, so it is simply loaded — there is nothing
      // to offer it *against*.
      if (_disposed) return;
      state = EditorSession(
        state: EditorState.settled,
        title: local?.title ?? '',
        body: local?.body ?? '',
        folderId: local?.folderId,
      );
      return;
    }

    Note? note;
    try {
      note = await ref.read(notesRepositoryProvider).byId(noteId);
    } on Object {
      note = null;
    }
    if (_disposed) return;

    if (note == null) {
      state = const EditorSession.opening().copyWith(state: EditorState.gone);
      return;
    }

    final saved = EditorSession(
      state: EditorState.settled,
      title: note.title,
      body: note.body ?? '',
      noteId: noteId,
      note: note,
      folderId: note.folderId,
      tags: note.tags,
      remindAt: note.remindAt,
      savedAt: note.updatedAt,
    );

    // The local draft first: it is written more often than the server's,
    // so it is the newer of the two whenever both exist.
    if (local != null &&
        local.differsFrom(title: note.title, body: note.body ?? '')) {
      state = saved.copyWith(
        state: EditorState.dirty,
        title: local.title,
        body: local.body,
        recovered: local,
      );
      return;
    }

    final server = note.draft;
    if (server != null && server.differsFrom(note)) {
      state = saved.copyWith(
        state: EditorState.dirty,
        title: server.title,
        body: server.body,
        recovered: NoteDraft(
          noteId: noteId,
          title: server.title,
          body: server.body,
          savedAt: server.savedAt,
        ),
      );
      return;
    }

    state = saved;
  }

  // --- typing -------------------------------------------------------------

  void onTitle(String value) => _changed(state.copyWith(title: value));

  void onBody(String value) => _changed(state.copyWith(body: value));

  void onFolder(String? folderId) => _changed(
    folderId == null
        ? state.copyWith(clearFolder: true)
        : state.copyWith(folderId: folderId),
  );

  void onTags(List<String> tags) => _changed(state.copyWith(tags: tags));

  void onReminder(DateTime? when) => _changed(
    when == null
        ? state.copyWith(clearReminder: true)
        : state.copyWith(remindAt: when),
  );

  void _changed(EditorSession next) {
    state = next.copyWith(state: EditorState.dirty, failure: '');
    _scheduleDrafts();
  }

  /// Takes the recovered draft: the banner goes and the typing stays.
  void keepRecovered() => state = state.copyWith(clearRecovered: true);

  /// Declines it: the saved note comes back and both drafts are thrown
  /// away, because keeping one would offer it again on the next open.
  Future<void> discardRecovered() async {
    final note = state.note;
    final noteId = state.noteId;

    state = state.copyWith(
      state: EditorState.settled,
      title: note?.title ?? '',
      body: note?.body ?? '',
      tags: note?.tags ?? const [],
      clearRecovered: true,
    );

    await ref.read(draftStoreProvider).clear(noteId);
    if (noteId != null) {
      try {
        await ref.read(notesRepositoryProvider).discardDraft(noteId);
      } on Object {
        // A draft that could not be discarded on the server will be
        // offered again, and declining it again is cheap. Failing the
        // whole action over it would be worse.
      }
    }
  }

  // --- the timers ---------------------------------------------------------

  void _scheduleDrafts() {
    _local?.cancel();
    _local = Timer(localAfter, _writeLocalDraft);

    final noteId = state.noteId;
    if (noteId == null) return;

    _server?.cancel();
    _server = Timer(serverAfter, () => unawaited(_writeServerDraft(noteId)));
  }

  Future<void> _writeLocalDraft() async {
    if (_disposed) return;

    await ref.read(draftStoreProvider).write(
      NoteDraft(
        noteId: state.noteId,
        title: state.title,
        body: state.body,
        savedAt: ref.read(clockProvider)(),
        folderId: state.folderId,
      ),
    );
  }

  Future<void> _writeServerDraft(String noteId) async {
    if (_disposed || state.state == EditorState.saving) return;

    try {
      await ref
          .read(notesRepositoryProvider)
          .saveDraft(noteId, title: state.title, body: state.body);
    } on Object {
      // An autosave that fails says nothing: the local draft has the
      // typing, the person is still typing, and a message about a
      // background request is a message about something they did not do.
    }
  }

  // --- saving -------------------------------------------------------------

  /// Saves, and returns the note when it worked.
  ///
  /// The one place `title` and `body` leave this controller for the
  /// server as a *save* rather than a draft. A refusal comes back as
  /// [EditorState.failed] with the server's sentence, and **what was
  /// typed stays in the fields** — which is the behaviour the state
  /// exists for.
  Future<Note?> save() async {
    if (state.isEmpty) return null;

    _local?.cancel();
    _server?.cancel();

    final before = state;
    state = state.copyWith(state: EditorState.saving, failure: '');

    final edit = NoteEdit(
      title: before.title,
      body: before.body,
      folderId: before.folderId,
      clearFolder: before.folderId == null,
      tags: before.tags,
      remindAt: before.remindAt,
      clearReminder: before.remindAt == null,
    );

    try {
      final actions = ref.read(noteActionsProvider);
      final saved = before.noteId == null
          ? await actions.create(edit)
          : await actions.update(before.noteId!, edit);

      // The drafts are what the save was of, so both go. The local one
      // first, because it is the one that would be offered back.
      await ref.read(draftStoreProvider).clear(before.noteId);
      if (before.noteId == null) {
        // A new note's draft lived under the "new" key; the note now has
        // an id, and nothing should be left under either.
        await ref.read(draftStoreProvider).clear(saved.id);
      }

      if (_disposed) return saved;
      state = state.copyWith(
        state: EditorState.settled,
        noteId: saved.id,
        note: saved,
        title: saved.title,
        body: saved.body ?? before.body,
        tags: saved.tags,
        savedAt: saved.updatedAt ?? ref.read(clockProvider)(),
        clearRecovered: true,
      );
      return saved;
    } on ApiFailure catch (failure) {
      if (!_disposed) {
        state = before.copyWith(
          state: EditorState.failed,
          failure: failure.message,
        );
      }
      return null;
    } on Object catch (error) {
      if (!_disposed) {
        state = before.copyWith(state: EditorState.failed, failure: '$error');
      }
      return null;
    }
  }

  /// Called when the editor is left.
  ///
  /// Writes the local draft **now** rather than waiting for the timer,
  /// because leaving is exactly when the timer would not fire.
  Future<void> leaving() async {
    _local?.cancel();
    _server?.cancel();

    if (state.hasSomethingToSave && !state.isEmpty) {
      await _writeLocalDraft();
    }
  }
}

final noteEditorProvider =
    NotifierProvider<NoteEditorController, EditorSession>(
      NoteEditorController.new,
    );

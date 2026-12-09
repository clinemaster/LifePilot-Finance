import '../../../core/storage/key_value_store.dart';
import '../domain/note_draft.dart';

/// Keeps what somebody is typing, on this phone, until it is saved.
///
/// ## What this survives that the server's draft does not
///
/// A process kill. Decision **D74** asked for both halves and this is the
/// one that matters on a cheap Android phone: the system reclaims the app
/// while somebody is reading a message, and what they had typed is either
/// here or gone. The server's draft needs a request and an id, and a note
/// that has never been saved has neither.
///
/// ## One key per note, and one for the note that does not exist yet
///
/// `notes.draft.<id>` for an existing note, and `notes.draft.new` for the
/// one being written. The second is deliberately a single key rather than
/// a list: two unsaved new notes at once cannot happen, because there is
/// one editor, and a list would be a thing to trim and get wrong.
///
/// ## Why this is allowed to hold a body in the clear
///
/// `NoteDraft` has the argument in full (decision **D136**). In short: a
/// note's body is stored in the clear on the server too (decision D128,
/// so that search can work), so a local draft is the same posture rather
/// than a worse one — unlike a scan of a NIDA card, which Stage 5 refused
/// to put here for exactly that reason.
class DraftStore {
  const DraftStore(this._store);

  final KeyValueStore _store;

  static const String prefix = 'notes.draft.';

  /// The key for the note being written before it has an id.
  static const String newNoteKey = '${prefix}new';

  static String keyFor(String? noteId) =>
      noteId == null ? newNoteKey : '$prefix$noteId';

  NoteDraft? read(String? noteId) =>
      NoteDraft.decode(_store.getString(keyFor(noteId)));

  Future<void> write(NoteDraft draft) =>
      _store.setString(keyFor(draft.noteId), draft.encode());

  Future<void> clear(String? noteId) => _store.remove(keyFor(noteId));

  /// Everything still held, for the list screen's "unsaved" marker.
  ///
  /// Reads keys rather than notes: a draft for a note that has since been
  /// deleted elsewhere is still a draft, and the editor is where that is
  /// resolved.
  Future<void> clearEverything() =>
      _store.removeWhere((key) => key.startsWith(prefix));
}

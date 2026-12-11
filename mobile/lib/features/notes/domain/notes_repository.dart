import '../../../core/audit/trail_event.dart';
import 'folder.dart';
import 'note.dart';
import 'note_attachment.dart';
import 'note_tag.dart';

/// What a new or edited note carries.
///
/// A draft rather than a [Note]: the fields somebody fills in are not the
/// fields a note has. There is no `excerpt` here and no `reminderState`,
/// because those are answers rather than input — and a payload that
/// carried them would invite a screen to send a figure the server is
/// about to recompute.
class NoteEdit {
  const NoteEdit({
    this.title,
    this.body,
    this.folderId,
    this.clearFolder = false,
    this.tags,
    this.remindAt,
    this.clearReminder = false,
  });

  /// Null means "leave whatever is stored alone"; a value replaces it.
  /// The server reads an absent field the same way, which is why every
  /// one of these is nullable rather than defaulted.
  final String? title;
  final String? body;

  final String? folderId;

  /// `clearFolder` rather than `folderId: null`, because a named argument
  /// left out and one passed as null are the same call — and "leave it
  /// where it is" and "unfile it" are different requests.
  final bool clearFolder;

  /// Replaces the whole set. An empty list clears them, which is what the
  /// server does with `[]`.
  final List<String>? tags;

  final DateTime? remindAt;
  final bool clearReminder;

  bool get hasAnything =>
      title != null ||
      body != null ||
      folderId != null ||
      clearFolder ||
      tags != null ||
      remindAt != null ||
      clearReminder;

  /// The one check worth making before a request.
  ///
  /// Deliberately the only one, and only for a *new* note: the server
  /// refuses an empty note, a body past its ceiling, a folder that is not
  /// yours, a reminder in the past and a tag past the account's ceiling —
  /// each with a sentence already written in the reader's language. A
  /// second copy of those rules here would be a second set of rules, one
  /// of which would eventually be wrong.
  bool get isEmptyForANewNote =>
      (title ?? '').trim().isEmpty && (body ?? '').trim().isEmpty;
}

/// Creating or renaming a folder.
class FolderEdit {
  const FolderEdit({this.name, this.parentId, this.moveToTop = false});

  final String? name;
  final String? parentId;

  /// Moving to the top level, which `parentId: null` cannot express for
  /// the same reason `NoteEdit.clearFolder` exists.
  final bool moveToTop;

  bool get hasName => (name ?? '').trim().isNotEmpty;
}

/// How a list of notes is narrowed.
class NoteQuery {
  const NoteQuery({
    this.folderId,
    this.unfiledOnly = false,
    this.tag,
    this.search = '',
    this.withReminderOnly = false,
    this.includeDeleted = false,
    this.offset = 0,
  });

  final String? folderId;

  /// "What have I not filed" is a question somebody asks on purpose, so
  /// it is a filter of its own rather than the absence of one.
  final bool unfiledOnly;

  final String? tag;
  final String search;
  final bool withReminderOnly;
  final bool includeDeleted;
  final int offset;

  bool get isFiltered =>
      folderId != null ||
      unfiledOnly ||
      (tag ?? '').isNotEmpty ||
      search.trim().isNotEmpty ||
      withReminderOnly;

  NoteQuery copyWith({
    String? folderId,
    bool clearFolder = false,
    bool? unfiledOnly,
    String? tag,
    bool clearTag = false,
    String? search,
    bool? withReminderOnly,
    bool? includeDeleted,
    int? offset,
  }) => NoteQuery(
    folderId: clearFolder ? null : folderId ?? this.folderId,
    unfiledOnly: unfiledOnly ?? this.unfiledOnly,
    tag: clearTag ? null : tag ?? this.tag,
    search: search ?? this.search,
    withReminderOnly: withReminderOnly ?? this.withReminderOnly,
    includeDeleted: includeDeleted ?? this.includeDeleted,
    offset: offset ?? this.offset,
  );

  @override
  bool operator ==(Object other) =>
      other is NoteQuery &&
      other.folderId == folderId &&
      other.unfiledOnly == unfiledOnly &&
      other.tag == tag &&
      other.search == search &&
      other.withReminderOnly == withReminderOnly &&
      other.includeDeleted == includeDeleted &&
      other.offset == offset;

  @override
  int get hashCode => Object.hash(
    folderId,
    unfiledOnly,
    tag,
    search,
    withReminderOnly,
    includeDeleted,
    offset,
  );
}

/// Where notes live.
///
/// ## What this interface deliberately does not offer
///
/// There is no `searchBodies(...)` that returns full text, and no
/// `allNotes()`. A list carries an excerpt because the server sends one,
/// and a method that promised every body would be a method whose first
/// caller downloads somebody's whole notebook to draw two lines per row.
abstract interface class NotesRepository {
  Future<NotePage> notes(NoteQuery query);

  /// One note, with its body, its server draft and its attachments.
  Future<Note?> byId(String id);

  Future<Note> create(NoteEdit edit);

  Future<Note> update(String id, NoteEdit edit);

  /// Soft. The note leaves every list and stays recoverable.
  Future<void> delete(String id);

  /// The other half of a soft delete. Idempotent.
  Future<Note> restore(String id);

  // --- the server's half of autosave --------------------------------------

  /// Saves what is being typed, without touching the note.
  ///
  /// Cheap on purpose (decision D74): no tags, no folder, no reminder, no
  /// audit entry, and the note's `updated_at` is left alone so a list does
  /// not reshuffle while somebody types.
  Future<ServerDraft> saveDraft(String id, {String title, String body});

  /// Throws the server's draft away and keeps the note.
  Future<void> discardDraft(String id);

  // --- folders ------------------------------------------------------------

  Future<List<Folder>> folders({bool includeDeleted = false});

  /// The ceiling the server enforces, so a client can grey out "new
  /// subfolder" rather than holding a copy of the rule.
  Future<int> maxFolderDepth();

  Future<Folder> createFolder(FolderEdit edit);

  Future<Folder> updateFolder(String id, FolderEdit edit);

  /// Soft, and the server moves what was in it up one level first.
  Future<void> deleteFolder(String id);

  // --- tags ---------------------------------------------------------------

  Future<List<NoteTag>> tags();

  // --- attachments --------------------------------------------------------

  Future<List<NoteAttachment>> attachments(String noteId);

  /// What has happened to this note, newest first.
  ///
  /// Stage 36, closing risk R79. `GET /notes/{id}/activity/` has
  /// answered since Stage 6 and nothing asked it — the third of the
  /// server's three activity endpoints, and the last one the app could
  /// not show. A note is the one record in this product a person edits
  /// repeatedly, so *when did I change this* is a question its own
  /// screen should answer.
  Future<List<TrailEvent>> activity(String noteId);

  /// Links a wallet document. Attaching the same one twice is the same
  /// state, so this does not refuse it.
  Future<NoteAttachment> attach(String noteId, String documentId);

  Future<void> detach(String noteId, String documentId);
}

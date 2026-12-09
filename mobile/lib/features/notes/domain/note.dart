import '../../../core/l10n/strings.dart';
import 'note_attachment.dart';
import 'reminder_state.dart';

/// Where a note came from.
///
/// Two values, and the second is the reason this exists: Stage 10's
/// approval of a meeting's minutes **writes a note**, and a reader is
/// entitled to know that what they are looking at was generated from a
/// recording rather than typed.
///
/// A client cannot set it. `source` is absent from everything this app
/// sends, and `tests/test_api_notes.py` holds that from the other side.
enum NoteSource {
  written,
  minutes;

  static NoteSource parse(String? value) =>
      value == 'minutes' ? NoteSource.minutes : NoteSource.written;

  bool get isFromAMeeting => this == NoteSource.minutes;

  String label(AppStrings strings) => switch (this) {
    NoteSource.written => strings.noteSourceWritten,
    NoteSource.minutes => strings.noteSourceMinutes,
  };
}

/// What somebody wrote down.
///
/// ## Two shapes, one class
///
/// A list row carries an `excerpt` and no `body`; a detail carries the
/// body, the draft and the attachments. That is the server's choice —
/// fifty notes with full bodies is a payload measured in hundreds of
/// kilobytes — so [body] is nullable and [hasBody] says which shape this
/// is. A screen that needs the body asks for the note by id.
///
/// ## Nothing here is computed
///
/// `excerpt`, `characterCount`, `documentCount`, `reminderState` and
/// `daysUntilReminder` all arrive finished. `test/notes/architecture_test.dart`
/// fails the build if this app works one of them out for itself.
class Note {
  const Note({
    required this.id,
    required this.title,
    required this.excerpt,
    required this.characterCount,
    required this.source,
    required this.reminderState,
    this.folderId,
    this.folderName = '',
    this.tags = const [],
    this.documentCount = 0,
    this.remindAt,
    this.daysUntilReminder,
    this.hasDraft = false,
    this.body,
    this.draft,
    this.attachments = const [],
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });

  final String id;

  /// May be empty. Somebody jotting a phone number down should not have
  /// had to name it first, and the server allows that.
  final String title;

  /// The first part of the body, cut at a word by the server. No ellipsis
  /// is added there, so adding one is this app's choice.
  final String excerpt;

  final int characterCount;
  final NoteSource source;
  final ReminderState reminderState;

  final String? folderId;
  final String folderName;
  final List<String> tags;
  final int documentCount;

  final DateTime? remindAt;
  final int? daysUntilReminder;

  /// Whether the **server** holds unsaved typing for this note. The local
  /// draft is a separate question — see `NoteDraft`.
  final bool hasDraft;

  /// Null on a list row. See the class docstring.
  final String? body;

  /// The server's draft, when there is one and this is a detail.
  final ServerDraft? draft;

  final List<NoteAttachment> attachments;

  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  bool get hasBody => body != null;

  bool get isDeleted => deletedAt != null;

  bool get hasTitle => title.trim().isNotEmpty;

  /// What to show where a title would go.
  ///
  /// A note with no title is ordinary, and showing an empty line is not.
  /// The excerpt stands in, which is what the person would recognise it
  /// by; a note with neither cannot exist, because the server refuses it.
  String heading(AppStrings strings) {
    if (hasTitle) return title;
    if (excerpt.trim().isNotEmpty) return excerpt;
    return strings.noteUntitled;
  }

  /// Whether the excerpt is only part of what is written.
  bool get isTruncated => characterCount > excerpt.length;

  Note copyWith({
    String? title,
    String? body,
    String? folderId,
    String? folderName,
    List<String>? tags,
    DateTime? remindAt,
    bool clearReminder = false,
    bool? hasDraft,
    ServerDraft? draft,
    bool clearDraft = false,
    List<NoteAttachment>? attachments,
    DateTime? deletedAt,
    bool clearDeleted = false,
  }) => Note(
    id: id,
    title: title ?? this.title,
    excerpt: excerpt,
    characterCount: characterCount,
    source: source,
    reminderState: reminderState,
    folderId: folderId ?? this.folderId,
    folderName: folderName ?? this.folderName,
    tags: tags ?? this.tags,
    documentCount: documentCount,
    remindAt: clearReminder ? null : remindAt ?? this.remindAt,
    daysUntilReminder: daysUntilReminder,
    hasDraft: hasDraft ?? this.hasDraft,
    body: body ?? this.body,
    draft: clearDraft ? null : draft ?? this.draft,
    attachments: attachments ?? this.attachments,
    createdAt: createdAt,
    updatedAt: updatedAt,
    deletedAt: clearDeleted ? null : deletedAt ?? this.deletedAt,
  );
}

/// Unsaved typing the **server** is holding.
///
/// Decision D74's server half. Kept apart from the body so recovery is
/// possible: a draft written into the body would leave nothing to recover
/// *to*.
class ServerDraft {
  const ServerDraft({
    required this.title,
    required this.body,
    required this.savedAt,
  });

  final String title;
  final String body;
  final DateTime savedAt;

  /// Whether this draft says anything different from what was saved.
  ///
  /// Asked before offering to restore it, because a draft identical to the
  /// note is a draft nobody needs to be asked about — which happens
  /// whenever a save and an autosave crossed paths.
  bool differsFrom(Note note) =>
      title != note.title || body != (note.body ?? '');
}

/// One page of notes.
class NotePage {
  const NotePage({
    required this.notes,
    required this.count,
    required this.total,
    this.nextOffset,
  });

  final List<Note> notes;
  final int count;
  final int total;

  /// Null on the last page. Read but not yet followed — see
  /// `docs/NOTES_APP.md` for why there is no endless scroll.
  final int? nextOffset;

  bool get hasNothingYet => notes.isEmpty;
}

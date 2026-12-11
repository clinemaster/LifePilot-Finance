import '../../../core/audit/trail_event.dart';
import '../../../core/api/api_client.dart';
import '../../wallet/domain/expiry.dart';
import '../domain/folder.dart';
import '../domain/note.dart';
import '../domain/note_attachment.dart';
import '../domain/note_tag.dart';
import '../domain/notes_repository.dart';
import '../domain/reminder_state.dart';

/// Notes, from the server.
///
/// ## Translation only
///
/// Every figure arrives finished: `excerpt`, `character_count`,
/// `document_count`, `reminder_state`, `days_until_reminder`, a folder's
/// `depth`, its `path`, its counts, and a tag's. Nothing here computes
/// one, and a `+` or a `-` appearing in this file over any of them would
/// be the defect Rule 1 exists to prevent.
///
/// ## Two intentions that look alike
///
/// Leaving a field alone and clearing it are different requests, and this
/// is where that distinction turns into JSON: an absent key means "leave
/// it", and `null` means "clear it". `NoteEdit.clearFolder` and
/// `clearReminder` are what let a caller say which, because a named
/// argument left out and one passed as null are the same call.
class ApiNotesRepository implements NotesRepository {
  const ApiNotesRepository({required this.client});

  final ApiClient client;

  static const String _notes = '/notes/';
  static const String _folders = '/folders/';

  // --- notes --------------------------------------------------------------

  @override
  Future<NotePage> notes(NoteQuery query) async {
    final body = await client.get(
      _notes,
      query: {
        if (query.unfiledOnly)
          'folder': 'none'
        else if (query.folderId != null)
          'folder': query.folderId!,
        if ((query.tag ?? '').isNotEmpty) 'tag': query.tag!,
        if (query.search.trim().isNotEmpty) 'search': query.search.trim(),
        if (query.withReminderOnly) 'has_reminder': 'true',
        if (query.includeDeleted) 'include_deleted': 'true',
        if (query.offset > 0) 'offset': '${query.offset}',
      },
    );

    return NotePage(
      notes: [for (final row in _rows(body['results'])) _noteFrom(row)],
      count: _int(body['count']),
      total: _int(body['total_count']),
      nextOffset: body['next_offset'] is int
          ? body['next_offset'] as int
          : null,
    );
  }

  @override
  Future<Note?> byId(String id) async {
    try {
      return _noteFrom(await client.get('$_notes$id/'));
    } on ApiNotFound {
      // An editor opened from a stale list is ordinary.
      return null;
    }
  }

  @override
  Future<Note> create(NoteEdit edit) async =>
      _noteFrom(await client.post(_notes, _editBody(edit, isNew: true)));

  @override
  Future<Note> update(String id, NoteEdit edit) async =>
      _noteFrom(await client.patch('$_notes$id/', _editBody(edit)));

  @override
  Future<void> delete(String id) => client.delete('$_notes$id/');

  @override
  Future<Note> restore(String id) async =>
      _noteFrom(await client.post('$_notes$id/restore/', const {}));

  // --- the server's half of autosave --------------------------------------

  @override
  Future<ServerDraft> saveDraft(
    String id, {
    String title = '',
    String body = '',
  }) async {
    final saved = await client.put('$_notes$id/draft/', {
      'title': title,
      'body': body,
    });

    return ServerDraft(
      title: '${saved['title'] ?? ''}',
      body: '${saved['body'] ?? ''}',
      savedAt: _parseDate(saved['saved_at']) ?? DateTime.now(),
    );
  }

  @override
  Future<void> discardDraft(String id) => client.delete('$_notes$id/draft/');

  // --- folders ------------------------------------------------------------

  @override
  Future<List<Folder>> folders({bool includeDeleted = false}) async {
    final body = await client.get(
      _folders,
      query: {if (includeDeleted) 'include_deleted': 'true'},
    );

    return [for (final row in _rows(body['results'])) _folderFrom(row)];
  }

  @override
  Future<int> maxFolderDepth() async {
    final body = await client.get(_folders);
    // A server too old to say falls back to the number this release was
    // built against, rather than to no limit at all.
    return body['max_depth'] is int ? body['max_depth'] as int : 8;
  }

  @override
  Future<Folder> createFolder(FolderEdit edit) async =>
      _folderFrom(await client.post(_folders, _folderBody(edit)));

  @override
  Future<Folder> updateFolder(String id, FolderEdit edit) async =>
      _folderFrom(await client.patch('$_folders$id/', _folderBody(edit)));

  @override
  Future<void> deleteFolder(String id) => client.delete('$_folders$id/');

  // --- tags ---------------------------------------------------------------

  @override
  Future<List<NoteTag>> tags() async {
    final body = await client.get('/note-tags/');

    return [
      for (final row in _rows(body['results']))
        NoteTag(
          id: '${row['id']}',
          name: '${row['name'] ?? ''}',
          noteCount: _int(row['note_count']),
        ),
    ];
  }

  // --- attachments --------------------------------------------------------

  @override
  Future<List<NoteAttachment>> attachments(String noteId) async {
    final body = await client.get('$_notes$noteId/documents/');

    return [
      for (final row in _rows(body['results'])) _attachmentFrom(row),
    ];
  }

  @override
  Future<List<TrailEvent>> activity(String noteId) async {
    final body = await client.get('$_notes$noteId/activity/');

    return [
      for (final row in _rows(body['results']))
        TrailEvent(
          event: '${row['event'] ?? ''}',
          // The server's English, and only a fallback: `EventLabels`
          // writes the words from `event` (Stage 31, risk R78).
          label: '${row['label'] ?? ''}',
          sourceAddress: '${row['source_address'] ?? ''}',
          at:
              DateTime.tryParse('${row['at'] ?? ''}')?.toLocal() ??
              DateTime.now(),
        ),
    ];
  }

  @override
  Future<NoteAttachment> attach(String noteId, String documentId) async =>
      _attachmentFrom(
        await client.post('$_notes$noteId/documents/', {
          'document_id': int.tryParse(documentId) ?? documentId,
        }),
      );

  @override
  Future<void> detach(String noteId, String documentId) =>
      client.delete('$_notes$noteId/documents/$documentId/');

  // --- turning JSON into objects -----------------------------------------

  Map<String, Object?> _editBody(NoteEdit edit, {bool isNew = false}) => {
    if (edit.title != null) 'title': edit.title,
    if (edit.body != null) 'body': edit.body,
    // Three intentions: a value files it, `null` unfiles it, and an
    // absent key leaves it where it is.
    if (edit.clearFolder)
      'folder': null
    else if (edit.folderId != null)
      'folder': int.tryParse(edit.folderId!) ?? edit.folderId,
    if (edit.tags != null) 'tags': edit.tags,
    if (edit.clearReminder)
      'remind_at': null
    else if (edit.remindAt != null)
      // UTC, because the server compares it against its own `now` and a
      // local time with no offset is a reminder an hour out in Dar es
      // Salaam.
      'remind_at': edit.remindAt!.toUtc().toIso8601String(),
    // A new note with nothing at all is refused by the server, and
    // sending the empty strings explicitly is what makes that refusal
    // name the right field rather than complain about a missing one.
    if (isNew && edit.title == null) 'title': '',
    if (isNew && edit.body == null) 'body': '',
  };

  Map<String, Object?> _folderBody(FolderEdit edit) => {
    if (edit.name != null) 'name': edit.name!.trim(),
    if (edit.moveToTop)
      'parent': null
    else if (edit.parentId != null)
      'parent': int.tryParse(edit.parentId!) ?? edit.parentId,
  };

  Note _noteFrom(Map<String, dynamic> row) {
    final draft = row['draft'];

    return Note(
      id: '${row['id']}',
      title: '${row['title'] ?? ''}',
      excerpt: '${row['excerpt'] ?? ''}',
      characterCount: _int(row['character_count']),
      source: NoteSource.parse(row['source'] as String?),
      // Straight off the wire. See the class docstring.
      reminderState: ReminderState.parse(row['reminder_state'] as String?),
      folderId: row['folder'] == null ? null : '${row['folder']}',
      folderName: '${row['folder_name'] ?? ''}',
      tags: [for (final tag in (row['tags'] as List<Object?>? ?? const [])) '$tag'],
      documentCount: _int(row['document_count']),
      remindAt: _parseDate(row['remind_at']),
      daysUntilReminder: row['days_until_reminder'] is int
          ? row['days_until_reminder'] as int
          : null,
      hasDraft: row['has_draft'] == true,
      // Absent on a list row, which is what `hasBody` is for.
      body: row.containsKey('body') ? '${row['body'] ?? ''}' : null,
      draft: draft is Map<String, dynamic>
          ? ServerDraft(
              title: '${draft['title'] ?? ''}',
              body: '${draft['body'] ?? ''}',
              savedAt: _parseDate(draft['saved_at']) ?? DateTime.now(),
            )
          : null,
      attachments: [
        for (final attached in _rows(row['documents'])) _attachmentFrom(attached),
      ],
      createdAt: _parseDate(row['created_at']),
      updatedAt: _parseDate(row['updated_at']),
      deletedAt: _parseDate(row['deleted_at']),
    );
  }

  Folder _folderFrom(Map<String, dynamic> row) => Folder(
    id: '${row['id']}',
    name: '${row['name'] ?? ''}',
    depth: _int(row['depth']),
    parentId: row['parent'] == null ? null : '${row['parent']}',
    path: [for (final part in (row['path'] as List<Object?>? ?? const [])) '$part'],
    noteCount: _int(row['note_count']),
    childCount: _int(row['child_count']),
    deletedAt: _parseDate(row['deleted_at']),
  );

  NoteAttachment _attachmentFrom(Map<String, dynamic> row) => NoteAttachment(
    id: '${row['id']}',
    kind: '${row['kind'] ?? ''}',
    kindLabel: '${row['kind_label'] ?? row['kind'] ?? ''}',
    title: '${row['title'] ?? ''}',
    expiryState: ExpiryState.parse(row['expiry_state'] as String?),
    expiresOn: _parseDate(row['expires_on']),
    daysUntilExpiry: row['days_until_expiry'] is int
        ? row['days_until_expiry'] as int
        : null,
  );

  static Iterable<Map<String, dynamic>> _rows(Object? value) =>
      (value as List<Object?>? ?? const []).whereType<Map<String, dynamic>>();

  static int _int(Object? value) => value is int
      ? value
      : value is num
      ? value.toInt()
      : 0;

  static DateTime? _parseDate(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value);
  }
}

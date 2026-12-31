import '../../../core/mock/mock_delay.dart';
import '../../../core/audit/trail_event.dart';
import 'dart:math';

import '../../../core/api/api_client.dart';
import '../../../core/review/broken_reads.dart';
import '../../wallet/data/mock_wallet_repository.dart';
import '../../wallet/domain/document_kind_labels.dart';
import '../../wallet/domain/expiry.dart';
import '../../../core/l10n/strings.dart';
import '../domain/folder.dart';
import '../domain/note.dart';
import '../domain/note_attachment.dart';
import '../domain/note_tag.dart';
import '../domain/notes_repository.dart';
import '../domain/reminder_state.dart';

/// Which awkward state a reviewer wants to look at.
///
/// Three, chosen for the same reason the wallet's four were: each is a
/// screen somebody has to design and none can be reached by using the app
/// normally.
enum MockNotesScenario {
  /// Everything works.
  normal,

  /// The server has a draft for every note, so the recovery banner is
  /// reachable without killing the app at the right moment.
  draftWaiting,

  /// Saving fails. The editor has to keep what was typed and say so.
  savingFails,

}

/// Notes, without a server.
///
/// ## It plays the server, refusals included
///
/// Everything above this class treats a figure as given — `excerpt`,
/// `character_count`, `reminder_state`, a folder's `depth` and `path` and
/// counts. If this class did not compute them, every notepad screen would
/// have nothing to show in a mock build and somebody would eventually
/// "fix" that in a widget, which is the Rule 1 defect the arrangement
/// exists to prevent. So the rules are reproduced **here**, below the
/// repository interface, and `test/notes/architecture_test.dart` fails the
/// build if any of it appears above.
///
/// The rules are `backend/notes/`'s, and
/// `tests/test_api_notes.py::TestTheAppAgreesWithTheServer` reads this
/// file to check the thresholds still match. The wallet learned that
/// lesson the hard way: three of its mock's numbers had drifted from the
/// server's within an hour of being written.
///
/// ## It deliberately keeps nothing
///
/// A fresh notebook on every launch, the same choice
/// `MockWalletRepository` made. A reviewer who types something real into
/// a demo build should not find it in `shared_preferences` afterwards —
/// and the local **draft** store is a different thing, written for a
/// reason, and argued for in `NoteDraft`.
class MockNotesRepository implements NotesRepository {
  MockNotesRepository({
    required this.now,
    required this.strings,
    this.scenario = MockNotesScenario.normal,
    this.delay = MockDelay.read,
    List<HeldFolder>? folders,
    List<HeldNote>? notes,
    this.readsFail = readsWork,
  }) : _folders = folders ?? seededFolders(),
       _notes = notes ?? seededNotes(now());

  /// Whether a read should fail, asked **at the moment of the read**.
  ///
  /// Review controls' one switch (Stage 23, risk R72), so the error state
  /// every list has is reachable in a build with no backend. A callback
  /// rather than a flag on the instance for the reason `now` is one: the
  /// answer can change without this object being rebuilt, and rebuilding
  /// it would throw away the seeded data somebody is looking at.
  final bool Function() readsFail;

  final DateTime Function() now;

  /// For the attachment kind labels, which the server would have
  /// translated.
  final AppStrings strings;

  /// Mutable so Review controls can change it without rebuilding.
  MockNotesScenario scenario;

  final Duration delay;

  final List<HeldFolder> _folders;
  final List<HeldNote> _notes;

  int _next = 100;

  List<HeldFolder> get allFolders => List.unmodifiable(_folders);

  List<HeldNote> get allNotes => List.unmodifiable(_notes);

  // --- the figures the server owns, and their thresholds ------------------

  /// Matching `notes.limits.MAX_TITLE`.
  static const int maxTitle = 160;

  /// Matching `notes.limits.MAX_BODY_CHARACTERS`.
  static const int maxBodyCharacters = 50000;

  /// Matching `notes.limits.MAX_TAGS_PER_NOTE`.
  static const int maxTagsPerNote = 10;

  /// Matching `notes.limits.MAX_TAG_LENGTH`.
  static const int maxTagLength = 40;

  /// Matching `notes.limits.MAX_DOCUMENTS_PER_NOTE`.
  static const int maxDocumentsPerNote = 10;

  /// Matching `notes.limits.MAX_FOLDER_DEPTH`.
  ///
  /// `folderDepthLimit` rather than `maxFolderDepth`, because the
  /// repository interface already has a method by that name — the server
  /// sends the ceiling with the folder list so a client never has to hold
  /// a copy of it, and this constant is the mock standing in for that.
  static const int folderDepthLimit = 8;

  /// Matching `notes.limits.MAX_FOLDER_NAME`.
  static const int maxFolderName = 80;

  /// Matching `notes.limits.MAX_SEARCH_TERMS`.
  static const int maxSearchTerms = 6;

  /// Matching `notes.limits.MAX_REMINDER_DAYS`.
  static const int maxReminderDays = 730;

  /// Matching `api/notes_views.EXCERPT_CHARACTERS`.
  static const int excerptCharacters = 200;

  /// Matching `api/notes_views.DEFAULT_LIMIT`.
  static const int pageSize = 50;

  // --- notes --------------------------------------------------------------

  @override
  Future<NotePage> notes(NoteQuery query) async {
    await _wait();
    _refuseIfReadsAreBroken();

    final matching = _notes.where((held) {
      if (held.deletedAt != null && !query.includeDeleted) return false;
      if (query.unfiledOnly && held.folderId != null) return false;
      if (!query.unfiledOnly &&
          query.folderId != null &&
          held.folderId != query.folderId) {
        return false;
      }
      if ((query.tag ?? '').isNotEmpty &&
          !held.tags.any((tag) => _fold(tag) == _fold(query.tag!))) {
        return false;
      }
      if (query.withReminderOnly && held.remindAt == null) return false;

      // Every term must appear, in the title or the body — which is what
      // makes a second word narrow. `notes/search.py` has the argument.
      for (final term in _terms(query.search)) {
        final needle = term.toLowerCase();
        if (!held.title.toLowerCase().contains(needle) &&
            !held.body.toLowerCase().contains(needle)) {
          return false;
        }
      }
      return true;
    }).toList();

    // What was touched last, first — `api/notes_views.ORDERINGS`' default.
    matching.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    final start = min(max(query.offset, 0), matching.length);
    final window = matching.skip(start).take(pageSize).toList();

    return NotePage(
      notes: [for (final held in window) _asNote(held)],
      count: window.length,
      total: matching.length,
      nextOffset: start + window.length < matching.length
          ? start + window.length
          : null,
    );
  }

  @override
  Future<Note?> byId(String id) async {
    await _wait();
    _refuseIfReadsAreBroken();
    final held = _findNote(id);
    return held == null ? null : _asNote(held, withBody: true);
  }

  @override
  Future<Note> create(NoteEdit edit) async {
    await _wait();

    final title = (edit.title ?? '').trim();
    final body = edit.body ?? '';
    _checkNote(title: title, body: body, remindAt: edit.remindAt);

    if (edit.folderId != null && _findFolder(edit.folderId!) == null) {
      throw const ApiRejected('That folder is not one of yours.');
    }

    final held = HeldNote(
      id: '${_next++}',
      title: title,
      body: body,
      folderId: edit.clearFolder ? null : edit.folderId,
      tags: _cleanTags(edit.tags ?? const []),
      remindAt: edit.clearReminder ? null : edit.remindAt,
      createdAt: now(),
      updatedAt: now(),
    );

    _notes.add(held);
    _record(held, 'note_created');
    return _asNote(held, withBody: true);
  }

  @override
  Future<Note> update(String id, NoteEdit edit) async {
    await _wait();

    if (scenario == MockNotesScenario.savingFails) {
      throw const ApiBroken('That did not save. Check your signal.');
    }

    final held = _foundNote(id);
    final title = edit.title != null ? edit.title!.trim() : held.title;
    final body = edit.body ?? held.body;
    _checkNote(
      title: title,
      body: body,
      remindAt: edit.clearReminder ? null : edit.remindAt ?? held.remindAt,
    );

    if (edit.folderId != null && _findFolder(edit.folderId!) == null) {
      throw const ApiRejected('That folder is not one of yours.');
    }

    held
      ..title = title
      ..body = body
      ..updatedAt = now();

    if (edit.clearFolder) {
      held.folderId = null;
    } else if (edit.folderId != null) {
      held.folderId = edit.folderId;
    }

    if (edit.tags != null) held.tags = _cleanTags(edit.tags!);

    if (edit.clearReminder) {
      held.remindAt = null;
      held.remindedAt = null;
    } else if (edit.remindAt != null) {
      held.remindAt = edit.remindAt;
      // A reminder that already fired and has been moved is a new
      // reminder, so it is allowed to fire again.
      held.remindedAt = null;
    }

    // Saving is what the draft was a draft of.
    held.clearDraft();

    _record(held, 'note_updated');
    return _asNote(held, withBody: true);
  }

  @override
  Future<void> delete(String id) async {
    await _wait();
    final held = _foundNote(id)
      ..deletedAt = now()
      ..updatedAt = now();
    _record(held, 'note_deleted');
  }

  @override
  Future<Note> restore(String id) async {
    await _wait();
    final held = _foundNote(id, includeDeleted: true);
    held
      ..deletedAt = null
      ..updatedAt = now();
    _record(held, 'note_restored');
    return _asNote(held, withBody: true);
  }

  // --- the server's half of autosave --------------------------------------

  @override
  Future<ServerDraft> saveDraft(
    String id, {
    String title = '',
    String body = '',
  }) async {
    await _wait();

    if (scenario == MockNotesScenario.savingFails) {
      throw const ApiBroken('That did not save. Check your signal.');
    }
    if (body.length > maxBodyCharacters) {
      throw ApiRejected(
        'A note can hold $maxBodyCharacters characters. Start another one.',
      );
    }

    final held = _foundNote(id);
    held
      ..draftTitle = title
      ..draftBody = body
      ..draftSavedAt = now();

    // Deliberately **not** `updatedAt`: a list ordered by what was
    // touched last must not reshuffle while somebody types.
    return ServerDraft(title: title, body: body, savedAt: held.draftSavedAt!);
  }

  @override
  Future<void> discardDraft(String id) async {
    await _wait();
    _foundNote(id).clearDraft();
  }

  // --- folders ------------------------------------------------------------

  @override
  Future<List<Folder>> folders({bool includeDeleted = false}) async {
    await _wait();
    _refuseIfReadsAreBroken();

    return [
      for (final held in _folders)
        if (includeDeleted || held.deletedAt == null) _asFolder(held),
    ];
  }

  @override
  Future<int> maxFolderDepth() async {
    await _wait();
    return folderDepthLimit;
  }

  @override
  Future<Folder> createFolder(FolderEdit edit) async {
    await _wait();

    final name = _normaliseName(edit.name);
    if (name.isEmpty) throw const ApiRejected('A folder needs a name.');

    if (edit.parentId != null && _findFolder(edit.parentId!) == null) {
      throw const ApiRejected('That folder is not one of yours.');
    }
    if (_depthOf(edit.parentId) + 1 > folderDepthLimit) {
      throw ApiRejected(
        'Folders can be $folderDepthLimit levels deep, no more.',
      );
    }

    final held = HeldFolder(
      id: '${_next++}',
      name: name,
      parentId: edit.moveToTop ? null : edit.parentId,
    );
    _folders.add(held);
    return _asFolder(held);
  }

  @override
  Future<Folder> updateFolder(String id, FolderEdit edit) async {
    await _wait();

    final held = _foundFolder(id);

    if (edit.name != null) {
      final name = _normaliseName(edit.name);
      if (name.isEmpty) throw const ApiRejected('A folder needs a name.');
      held.name = name;
    }

    if (edit.moveToTop || edit.parentId != null) {
      final parentId = edit.moveToTop ? null : edit.parentId;
      if (parentId != null && _findFolder(parentId) == null) {
        throw const ApiRejected('That folder is not one of yours.');
      }
      // The order matters: a cycle makes any depth answer meaningless.
      if (_wouldCycle(id, parentId)) {
        throw const ApiRejected('A folder cannot be moved inside itself.');
      }
      if (_depthOf(parentId) + _heightOf(id) > folderDepthLimit) {
        throw ApiRejected(
          'Folders can be $folderDepthLimit levels deep, no more.',
        );
      }
      held.parentId = parentId;
    }

    return _asFolder(held);
  }

  @override
  Future<void> deleteFolder(String id) async {
    await _wait();

    final held = _foundFolder(id);
    final movedTo = held.parentId;

    // A folder is a container, and tidying a container should not take
    // what was in it — the server's own behaviour (decision D129).
    for (final child in _folders.where((f) => f.parentId == id)) {
      child.parentId = movedTo;
    }
    for (final note in _notes.where((n) => n.folderId == id)) {
      note.folderId = movedTo;
    }

    held.deletedAt = now();
  }

  // --- tags ---------------------------------------------------------------

  @override
  Future<List<NoteTag>> tags() async {
    await _wait();

    // Folded for matching, shown as first typed — the server's rule.
    final firstSpelling = <String, String>{};
    final counts = <String, int>{};

    for (final held in _notes.where((note) => note.deletedAt == null)) {
      for (final tag in held.tags) {
        final key = _fold(tag);
        firstSpelling.putIfAbsent(key, () => tag);
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }

    final keys = firstSpelling.keys.toList()..sort();
    return [
      for (final key in keys)
        NoteTag(
          id: key,
          name: firstSpelling[key]!,
          noteCount: counts[key] ?? 0,
        ),
    ];
  }

  // --- attachments --------------------------------------------------------

  @override
  Future<List<NoteAttachment>> attachments(String noteId) async {
    await _wait();
    return [for (final held in _foundNote(noteId).attachments) held];
  }

  @override
  Future<List<TrailEvent>> activity(String noteId) async {
    if (readsFail()) throw const ApiUnreachable();
    await _wait();

    // Newest first, which is `trail.for_target`'s ordering.
    return [for (final event in _foundNote(noteId).events.reversed) event];
  }

  /// Records an event the way the server's trail would.
  ///
  /// **The event values are the server's** (`audit/models.py`), held to
  /// them by `tests/test_api_notes.py` — the lesson the wallet's mock
  /// learned in Stage 31, where it had been writing `number_revealed`
  /// for an event the server calls `document_revealed`.
  void _record(HeldNote held, String event) {
    held.events.add(TrailEvent(event: event, at: now()));
  }

  @override
  Future<NoteAttachment> attach(String noteId, String documentId) async {
    await _wait();

    final held = _foundNote(noteId);
    final already = held.attachments.where((a) => a.id == documentId);
    if (already.isNotEmpty) return already.first;

    if (held.attachments.length >= maxDocumentsPerNote) {
      throw ApiRejected('A note can hold $maxDocumentsPerNote documents.');
    }

    // The mock wallet's own seed is where a document comes from, so an
    // attachment in a mock build names something a reviewer can open.
    final document = MockWalletRepository.seeded(now()).where(
      (candidate) => candidate.id == documentId,
    );
    if (document.isEmpty) {
      throw const ApiRejected('No such document.');
    }

    final found = document.first;
    final attachment = NoteAttachment(
      id: found.id,
      kind: found.kind,
      kindLabel: DocumentKindLabels.known(strings, found.kind) ?? found.kind,
      title: found.title,
      expiresOn: found.expiresOn,
      expiryState: _expiryOf(found.expiresOn, found.remindDaysBefore),
      daysUntilExpiry: _daysUntil(found.expiresOn),
    );

    held.attachments.add(attachment);
    _record(held, 'note_document_attached');
    return attachment;
  }

  @override
  Future<void> detach(String noteId, String documentId) async {
    await _wait();
    final held = _foundNote(noteId)
      ..attachments.removeWhere((a) => a.id == documentId);
    _record(held, 'note_document_detached');
  }

  // --- the server's arithmetic -------------------------------------------

  Note _asNote(HeldNote held, {bool withBody = false}) {
    final draft = _draftOf(held);

    return Note(
      id: held.id,
      title: held.title,
      excerpt: _excerptOf(held.body),
      characterCount: held.body.length,
      source: held.source,
      reminderState: _reminderStateOf(held),
      folderId: held.folderId,
      folderName: _findFolder(held.folderId ?? '')?.name ?? '',
      tags: List.unmodifiable(held.tags),
      documentCount: held.attachments.length,
      remindAt: held.remindAt,
      daysUntilReminder: _daysUntilReminder(held.remindAt),
      hasDraft: draft != null,
      body: withBody ? held.body : null,
      draft: withBody ? draft : null,
      attachments: withBody ? List.unmodifiable(held.attachments) : const [],
      createdAt: held.createdAt,
      updatedAt: held.updatedAt,
      deletedAt: held.deletedAt,
    );
  }

  /// `api/notes_views.excerpt_of` — cut at a word, no ellipsis.
  String _excerptOf(String body) {
    final text = body.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ');
    if (text.length <= excerptCharacters) return text;

    final cut = text.substring(0, excerptCharacters);
    final spaced = cut.contains(' ')
        ? cut.substring(0, cut.lastIndexOf(' '))
        : cut;
    return spaced.length >= excerptCharacters ~/ 2 ? spaced : cut;
  }

  /// `notes.reminders.state_of`. `sent` wins over `due`.
  ReminderState _reminderStateOf(HeldNote held) {
    if (held.remindAt == null) return ReminderState.none;
    if (held.remindedAt != null) return ReminderState.sent;
    return held.remindAt!.isAfter(now())
        ? ReminderState.scheduled
        : ReminderState.due;
  }

  /// `notes.reminders.days_until` — negative once it has passed.
  int? _daysUntilReminder(DateTime? when) =>
      when?.difference(now()).inDays;

  ServerDraft? _draftOf(HeldNote held) {
    if (scenario == MockNotesScenario.draftWaiting && held.draftSavedAt == null) {
      // The recovery banner, reachable without killing the app at the
      // right moment.
      return ServerDraft(
        title: held.title,
        body: '${held.body}\n\n(an unsaved line somebody was typing)',
        savedAt: now(),
      );
    }
    if (held.draftSavedAt == null) return null;
    return ServerDraft(
      title: held.draftTitle,
      body: held.draftBody,
      savedAt: held.draftSavedAt!,
    );
  }

  Folder _asFolder(HeldFolder held) => Folder(
    id: held.id,
    name: held.name,
    depth: _depthOf(held.id),
    parentId: held.parentId,
    path: _pathOf(held.id),
    noteCount: _notes
        .where((n) => n.deletedAt == null && n.folderId == held.id)
        .length,
    childCount: _folders
        .where((f) => f.deletedAt == null && f.parentId == held.id)
        .length,
    deletedAt: held.deletedAt,
  );

  /// `notes.folders.depth_of`. Bounded, so a cycle cannot hang this.
  int _depthOf(String? id) {
    var depth = 0;
    var current = id;
    final seen = <String>{};

    while (current != null && depth <= folderDepthLimit) {
      if (!seen.add(current)) break;
      final found = _findFolder(current);
      if (found == null) break;
      depth++;
      current = found.parentId;
    }
    return depth;
  }

  List<String> _pathOf(String id) {
    final names = <String>[];
    var current = _findFolder(id);
    var guard = 0;

    while (current != null && guard++ <= folderDepthLimit) {
      names.insert(0, current.name);
      current = current.parentId == null ? null : _findFolder(current.parentId!);
    }
    return names;
  }

  /// `notes.folders.would_cycle`.
  bool _wouldCycle(String id, String? newParentId) {
    if (newParentId == null) return false;
    if (newParentId == id) return true;

    var current = _findFolder(newParentId);
    var guard = 0;
    while (current != null && guard++ <= folderDepthLimit) {
      if (current.id == id) return true;
      current = current.parentId == null ? null : _findFolder(current.parentId!);
    }
    return false;
  }

  /// `notes.folders.subtree_height` — a leaf is 1.
  int _heightOf(String id, [int remaining = folderDepthLimit + 1]) {
    if (remaining <= 1) return 1;
    final children = _folders.where((f) => f.parentId == id);
    if (children.isEmpty) return 1;
    return 1 +
        children
            .map((child) => _heightOf(child.id, remaining - 1))
            .reduce(max);
  }

  ExpiryState _expiryOf(DateTime? expiresOn, int? remindDaysBefore) {
    final days = _daysUntil(expiresOn);
    if (days == null) return ExpiryState.unknown;
    if (days < 0) return ExpiryState.expired;
    return days <= (remindDaysBefore ?? 30)
        ? ExpiryState.expiringSoon
        : ExpiryState.valid;
  }

  int? _daysUntil(DateTime? date) {
    if (date == null) return null;
    final today = DateTime(now().year, now().month, now().day);
    return DateTime(date.year, date.month, date.day).difference(today).inDays;
  }

  /// `notes.search.terms` — deduped by case and capped.
  List<String> _terms(String query) {
    final kept = <String>[];
    final seen = <String>{};

    for (final word in query.split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      final folded = word.toLowerCase();
      if (!seen.add(folded)) continue;
      kept.add(word);
      if (kept.length >= maxSearchTerms) break;
    }
    return kept;
  }

  /// `notes.tags.clean` — folded for duplicates, first spelling kept,
  /// punctuation stripped, truncated rather than refused.
  List<String> _cleanTags(List<String> submitted) {
    final kept = <String>[];
    final seen = <String>{};

    for (final raw in submitted) {
      final tag = _normaliseTag(raw);
      if (tag.isEmpty) continue;
      if (!seen.add(_fold(tag))) continue;
      kept.add(tag);
      if (kept.length >= maxTagsPerNote) break;
    }
    return kept;
  }

  String _normaliseTag(String raw) {
    final cleaned = raw.replaceAll(',', ' ').replaceAll('#', ' ');
    final collapsed = cleaned
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .join(' ');
    return collapsed.length <= maxTagLength
        ? collapsed
        : collapsed.substring(0, maxTagLength);
  }

  String _fold(String tag) => _normaliseTag(tag).toLowerCase();

  String _normaliseName(String? raw) {
    final collapsed = (raw ?? '')
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .join(' ');
    return collapsed.length <= maxFolderName
        ? collapsed
        : collapsed.substring(0, maxFolderName);
  }

  /// What the server refuses on a write, and only that.
  void _checkNote({
    required String title,
    required String body,
    DateTime? remindAt,
  }) {
    if (title.trim().isEmpty && body.trim().isEmpty) {
      throw const ApiRejected(
        'A note needs a title or something written in it.',
      );
    }
    if (body.length > maxBodyCharacters) {
      throw ApiRejected(
        'A note can hold $maxBodyCharacters characters. Start another one.',
      );
    }
    if (title.length > maxTitle) {
      throw ApiRejected('A title can be $maxTitle characters.');
    }
    if (remindAt != null) {
      // Two minutes of grace, as `notes.reminders.GRACE` allows.
      if (remindAt.isBefore(now().subtract(const Duration(minutes: 2)))) {
        throw const ApiRejected(
          'A reminder cannot be set for a time that has passed.',
        );
      }
      if (remindAt.isAfter(now().add(const Duration(days: maxReminderDays)))) {
        throw ApiRejected(
          'A reminder can be at most $maxReminderDays days from now.',
        );
      }
    }
  }

  // --- odds and ends ------------------------------------------------------

  /// The one scenario that breaks a read.
  ///
  /// `ApiUnreachable`-shaped rather than a refusal: a list that cannot be
  /// read is a connection problem, and the error state a screen shows for
  /// it is the one worth being able to look at.
  void _refuseIfReadsAreBroken() {
    if (readsFail()) throw const ApiUnreachable();
  }

  Future<void> _wait() =>
      delay == Duration.zero ? Future.value() : Future<void>.delayed(delay);

  HeldNote? _findNote(String id) {
    for (final held in _notes) {
      if (held.id == id) return held;
    }
    return null;
  }

  HeldNote _foundNote(String id, {bool includeDeleted = false}) {
    final held = _findNote(id);
    if (held == null) throw const ApiNotFound();
    if (held.deletedAt != null && !includeDeleted) throw const ApiNotFound();
    return held;
  }

  HeldFolder? _findFolder(String id) {
    for (final held in _folders) {
      if (held.id == id && held.deletedAt == null) return held;
    }
    return null;
  }

  HeldFolder _foundFolder(String id) {
    final held = _findFolder(id);
    if (held == null) throw const ApiNotFound();
    return held;
  }

  /// A notebook that looks like somebody uses it.
  static List<HeldFolder> seededFolders() => [
    HeldFolder(id: '1', name: 'Work'),
    HeldFolder(id: '2', name: 'Projects', parentId: '1'),
    HeldFolder(id: '3', name: 'Home'),
  ];

  /// Four notes covering the states a list screen is mostly about: one in
  /// a folder, one unfiled, one with a reminder, and one from a meeting —
  /// which is what Stage 10 will write and what a reader has to be able
  /// to tell apart from something they typed.
  ///
  /// Dates are relative to [today] so the seed never goes stale.
  static List<HeldNote> seededNotes(DateTime today) {
    DateTime ago(int days) => today.subtract(Duration(days: days));

    return [
      HeldNote(
        // A history on the first note, so the section on the editor has
        // something true to show in a build with no backend (Stage 36).
        events: [
          TrailEvent(event: 'note_created', at: ago(3)),
          TrailEvent(event: 'note_updated', at: ago(1)),
          TrailEvent(event: 'note_document_attached', at: ago(1)),
        ],
        id: '1',
        title: 'Bridge meeting',
        body:
            'Tulikubaliana kwamba bajeti ya daraja itaongezwa kwa asilimia '
            'kumi. Juma atapeleka maombi wiki ijayo.',
        folderId: '2',
        tags: const ['kazi', 'daraja'],
        createdAt: ago(3),
        updatedAt: ago(1),
      ),
      HeldNote(
        id: '2',
        title: 'Renew the licence',
        body: 'Ubungo office opens at eight. Take the old card and the receipt.',
        tags: const ['kazi'],
        remindAt: today.add(const Duration(days: 2)),
        createdAt: ago(5),
        updatedAt: ago(2),
      ),
      HeldNote(
        id: '3',
        title: '',
        body: '0754 123 456 — the plumber',
        createdAt: ago(7),
        updatedAt: ago(7),
      ),
      HeldNote(
        id: '4',
        title: 'Budget review, 2 December',
        body:
            'Decisions\n'
            '1. The bridge budget rises by ten per cent.\n'
            '2. Payroll stays as it is.\n\n'
            'Actions\n'
            '- Juma: file the application (by 16 December)\n'
            '- Amina: tell the office',
        folderId: '1',
        source: NoteSource.minutes,
        tags: const ['mkutano'],
        createdAt: ago(7),
        updatedAt: ago(6),
      ),
    ];
  }
}

/// One folder as the mock server holds it.
class HeldFolder {
  HeldFolder({
    required this.id,
    required this.name,
    this.parentId,
    this.deletedAt,
  });

  final String id;
  String name;
  String? parentId;
  DateTime? deletedAt;
}

/// One note as the mock server holds it.
///
/// Public so tests can seed a notebook without going through the screens.
class HeldNote {
  HeldNote({
    required this.id,
    required this.title,
    required this.body,
    this.folderId,
    this.source = NoteSource.written,
    List<String>? tags,
    this.remindAt,
    this.remindedAt,
    this.draftTitle = '',
    this.draftBody = '',
    this.draftSavedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.deletedAt,
    List<NoteAttachment>? attachments,
    List<TrailEvent>? events,
  }) : tags = tags ?? [],
       attachments = attachments ?? [],
       events = events ?? [],
       createdAt = createdAt ?? DateTime(2026, 12, 1),
       updatedAt = updatedAt ?? DateTime(2026, 12, 1);

  final String id;
  String title;
  String body;
  String? folderId;

  /// Not settable by a client — `source` is absent from everything the app
  /// sends, and Stage 10 is what sets it.
  final NoteSource source;

  List<String> tags;
  DateTime? remindAt;
  DateTime? remindedAt;

  String draftTitle;
  String draftBody;
  DateTime? draftSavedAt;

  DateTime createdAt;
  DateTime updatedAt;
  DateTime? deletedAt;

  final List<NoteAttachment> attachments;

  /// What has happened to this note, oldest first — the server's trail,
  /// played locally (Stage 36, risk R79). Appended to as a reviewer uses
  /// the app, the way `MockWalletRepository` records a document's.
  final List<TrailEvent> events;

  void clearDraft() {
    draftTitle = '';
    draftBody = '';
    draftSavedAt = null;
  }
}

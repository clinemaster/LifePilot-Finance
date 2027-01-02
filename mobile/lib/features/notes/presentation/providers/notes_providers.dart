import '../../../../core/audit/trail_event.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/review/broken_reads.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/storage/key_value_store.dart';
import '../../../../core/time/clock.dart';
import '../../data/api_notes_repository.dart';
import '../../data/draft_store.dart';
import '../../data/mock_notes_repository.dart';
import '../../domain/folder.dart';
import '../../domain/note.dart';
import '../../domain/note_attachment.dart';
import '../../domain/note_tag.dart';
import '../../domain/notes_repository.dart';

/// Which awkward state a mock build is playing.
class MockNotesScenarioController extends Notifier<MockNotesScenario> {
  @override
  MockNotesScenario build() => MockNotesScenario.normal;

  void select(MockNotesScenario scenario) {
    state = scenario;

    // Handed to the live instance rather than rebuilding it: switching to
    // "saving fails" must not throw away the notebook being looked at.
    final repository = ref.read(notesRepositoryProvider);
    if (repository is MockNotesRepository) repository.scenario = scenario;
  }
}

final mockNotesScenarioProvider =
    NotifierProvider<MockNotesScenarioController, MockNotesScenario>(
      MockNotesScenarioController.new,
    );

/// Where notes live.
final notesRepositoryProvider = Provider<NotesRepository>((ref) {
  final client = ref.watch(apiClientProvider);
  if (client != null) return ApiNotesRepository(client: client);

  return MockNotesRepository(
    now: ref.watch(clockProvider),
    // Read rather than watched, for the reason the wallet's mock is: a
    // language change must not rebuild the repository, because rebuilding
    // it would reseed the notebook.
    strings: ref.read(appStringsProvider),
    scenario: ref.watch(mockNotesScenarioProvider),
    // The other half of R72's gap — see `walletRepositoryProvider`.
    // `MockNotesRepository` has taken `readsFail` since Stage 7 and
    // nothing ever passed it.
    readsFail: () => ref.read(brokenReadsProvider),
  );
});

/// Where unsaved typing is kept between launches.
final draftStoreProvider = Provider<DraftStore>(
  (ref) => DraftStore(ref.watch(keyValueStoreProvider)),
);

/// What the list screen is showing.
class NoteQueryController extends Notifier<NoteQuery> {
  @override
  NoteQuery build() => const NoteQuery();

  void search(String text) => state = state.copyWith(search: text);

  void inFolder(String? folderId) => state = folderId == null
      ? state.copyWith(clearFolder: true, unfiledOnly: false)
      : state.copyWith(folderId: folderId, unfiledOnly: false);

  void onlyUnfiled(bool only) => state = state.copyWith(
    unfiledOnly: only,
    clearFolder: true,
  );

  void withTag(String? tag) =>
      state = tag == null ? state.copyWith(clearTag: true) : state.copyWith(tag: tag);

  void onlyWithReminders(bool only) =>
      state = state.copyWith(withReminderOnly: only);

  /// The bin. A filter rather than a screen: everything a deleted note
  /// needs — its body, a restore — is the editor's already.
  void showBin(bool show) => state = state.copyWith(includeDeleted: show);

  void clear() => state = const NoteQuery();
}

final noteQueryProvider = NotifierProvider<NoteQueryController, NoteQuery>(
  NoteQueryController.new,
);

/// The notes the query asks for.
final noteListProvider = FutureProvider<NotePage>((ref) {
  final query = ref.watch(noteQueryProvider);
  return ref.read(notesRepositoryProvider).notes(query);
});

/// One note, with its body, its server draft and its attachments.
final noteByIdProvider = FutureProvider.family<Note?, String>((ref, id) {
  ref.watch(noteListProvider);
  return ref.read(notesRepositoryProvider).byId(id);
});

/// The folder tree, built once from the flat list the server sends.
final folderTreeProvider = FutureProvider<FolderTree>((ref) async {
  // Watched so that filing a note updates the counts in the tree.
  ref.watch(noteListProvider);

  final repository = ref.read(notesRepositoryProvider);
  final tree = FolderTree(await repository.folders());
  // The ceiling is the server's, so a client can grey out "new subfolder"
  // without holding a copy of the rule.
  tree.maxDepth = await repository.maxFolderDepth();
  return tree;
});

final noteTagsProvider = FutureProvider<List<NoteTag>>((ref) {
  ref.watch(noteListProvider);
  return ref.read(notesRepositoryProvider).tags();
});

final noteAttachmentsProvider =
    FutureProvider.family<List<NoteAttachment>, String>((ref, noteId) {
      ref.watch(noteByIdProvider(noteId));
      return ref.read(notesRepositoryProvider).attachments(noteId);
    });

/// What has happened to one note, newest first.
///
/// Stage 36, closing risk R79. `GET /notes/{id}/activity/` has answered
/// since Stage 6 and nothing asked it. Watches the note itself, so an
/// edit that writes a row refreshes the list under it.
final noteActivityProvider = FutureProvider.family<List<TrailEvent>, String>((
  ref,
  noteId,
) {
  ref.watch(noteByIdProvider(noteId));
  return ref.read(notesRepositoryProvider).activity(noteId);
});

/// Writes, plus the rebuild every write needs.
///
/// Nothing here catches a failure. A refusal is a sentence the person who
/// pressed the button needs to read, so it travels up to the screen that
/// has somewhere to put it.
class NoteActions {
  const NoteActions(this._ref);

  final Ref _ref;

  NotesRepository get _repository => _ref.read(notesRepositoryProvider);

  Future<Note> create(NoteEdit edit) async {
    final saved = await _repository.create(edit);
    _reload();
    return saved;
  }

  Future<Note> update(String id, NoteEdit edit) async {
    final saved = await _repository.update(id, edit);
    _reload();
    return saved;
  }

  Future<void> delete(String id) async {
    await _repository.delete(id);
    // The local draft goes with it: a draft for a note in the bin would
    // be offered back by an editor opened from the bin, which is the one
    // place that would look like the delete had failed.
    await _ref.read(draftStoreProvider).clear(id);
    _reload();
  }

  Future<Note> restore(String id) async {
    final restored = await _repository.restore(id);
    _reload();
    return restored;
  }

  Future<Folder> createFolder(FolderEdit edit) async {
    final saved = await _repository.createFolder(edit);
    _reload();
    return saved;
  }

  Future<Folder> updateFolder(String id, FolderEdit edit) async {
    final saved = await _repository.updateFolder(id, edit);
    _reload();
    return saved;
  }

  Future<void> deleteFolder(String id) async {
    await _repository.deleteFolder(id);
    _reload();
  }

  Future<NoteAttachment> attach(String noteId, String documentId) async {
    final attached = await _repository.attach(noteId, documentId);
    _ref.invalidate(noteByIdProvider(noteId));
    _reload();
    return attached;
  }

  Future<void> detach(String noteId, String documentId) async {
    await _repository.detach(noteId, documentId);
    _ref.invalidate(noteByIdProvider(noteId));
    _reload();
  }

  /// The list is what everything else hangs off, so invalidating it is
  /// enough: the tree, the tags and every note watch it.
  void _reload() => _ref.invalidate(noteListProvider);
}

final noteActionsProvider = Provider<NoteActions>(NoteActions.new);

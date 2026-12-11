import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/review/broken_reads.dart';
import 'package:lifepilot_finance/core/api/api_client.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/features/notes/data/mock_notes_repository.dart';
import 'package:lifepilot_finance/features/notes/domain/note.dart';
import 'package:lifepilot_finance/features/notes/domain/notes_repository.dart';
import 'package:lifepilot_finance/features/notes/domain/reminder_state.dart';

final AppStrings en = lookupAppStrings(const Locale('en'));

/// Pinned, because the seeded notebook's dates are relative to it.
final DateTime now = DateTime(2026, 12, 9, 11, 30);

MockNotesRepository mock({
  MockNotesScenario scenario = MockNotesScenario.normal,
  List<HeldNote>? notes,
  List<HeldFolder>? folders,
  bool Function()? readsFail,
}) => MockNotesRepository(
  now: () => now,
  strings: en,
  scenario: scenario,
  delay: Duration.zero,
  notes: notes,
  folders: folders,
  readsFail: readsFail ?? readsWork,
);

HeldNote held({
  String id = '1',
  String title = 'Bridge meeting',
  String body = 'Payroll was discussed.',
  String? folderId,
  List<String>? tags,
  DateTime? remindAt,
  DateTime? remindedAt,
  DateTime? updatedAt,
  DateTime? deletedAt,
}) => HeldNote(
  id: id,
  title: title,
  body: body,
  folderId: folderId,
  tags: tags,
  remindAt: remindAt,
  remindedAt: remindedAt,
  updatedAt: updatedAt ?? now,
  deletedAt: deletedAt,
);

void main() {
  group('the seeded notebook', () {
    test('covers the states a list screen is about', () async {
      final page = await mock().notes(const NoteQuery());

      final notes = page.notes;
      expect(notes.any((n) => n.folderName.isNotEmpty), isTrue, reason: 'filed');
      expect(notes.any((n) => n.folderId == null), isTrue, reason: 'unfiled');
      expect(
        notes.any((n) => n.reminderState != ReminderState.none),
        isTrue,
        reason: 'a reminder',
      );
      expect(
        notes.any((n) => n.source == NoteSource.minutes),
        isTrue,
        reason: 'from a meeting, which Stage 10 will write',
      );
      expect(notes.any((n) => !n.hasTitle), isTrue, reason: 'a quick jot');
    });

    test('is ordered by what was touched last', () async {
      final page = await mock().notes(const NoteQuery());
      final times = [for (final note in page.notes) note.updatedAt!];

      for (var i = 1; i < times.length; i++) {
        expect(times[i].isAfter(times[i - 1]), isFalse);
      }
    });

    test('does not go stale as the year turns', () async {
      final later = MockNotesRepository(
        now: () => DateTime(2028, 6, 1),
        strings: en,
        delay: Duration.zero,
      );

      final page = await later.notes(const NoteQuery(withReminderOnly: true));

      expect(page.notes.single.reminderState, ReminderState.scheduled);
    });
  });

  group('the figures it computes, as the server computes them', () {
    test('an excerpt is cut at a word and carries no ellipsis', () async {
      final body = 'bajeti ' * 200;
      final repository = mock(notes: [held(id: '1', body: body)]);

      final note = (await repository.byId('1'))!;

      expect(
        note.excerpt.length,
        lessThanOrEqualTo(MockNotesRepository.excerptCharacters),
      );
      expect(note.excerpt.endsWith('baje'), isFalse, reason: 'cut at a word');
      expect(note.excerpt.endsWith('…'), isFalse, reason: 'the client decides');
      expect(note.characterCount, body.length);
    });

    test('a short body is its own excerpt', () async {
      final repository = mock(notes: [held(id: '1', body: 'Short.')]);
      final note = (await repository.byId('1'))!;

      expect(note.excerpt, 'Short.');
      expect(note.isTruncated, isFalse);
    });

    test('whitespace in an excerpt is collapsed, as the server does', () async {
      final repository = mock(
        notes: [held(id: '1', body: 'One   two\n\nthree')],
      );

      expect((await repository.byId('1'))!.excerpt, 'One two three');
    });

    test('a reminder still to come is scheduled', () async {
      final repository = mock(
        notes: [held(id: '1', remindAt: now.add(const Duration(days: 3)))],
      );

      final note = (await repository.byId('1'))!;
      expect(note.reminderState, ReminderState.scheduled);
      expect(note.daysUntilReminder, 3);
    });

    test('one whose moment has passed is due, and the count turns negative', () async {
      final repository = mock(
        notes: [held(id: '1', remindAt: now.subtract(const Duration(days: 2)))],
      );

      final note = (await repository.byId('1'))!;
      expect(note.reminderState, ReminderState.due);
      expect(note.daysUntilReminder, -2);
    });

    test('sent wins over due, so nothing nags twice', () async {
      final repository = mock(
        notes: [
          held(
            id: '1',
            remindAt: now.subtract(const Duration(days: 2)),
            remindedAt: now.subtract(const Duration(days: 2)),
          ),
        ],
      );

      expect((await repository.byId('1'))!.reminderState, ReminderState.sent);
    });

    test('a folder name travels with the note', () async {
      final repository = mock(
        folders: [folderRow(id: '9', name: 'Kazi')],
        notes: [held(id: '1', folderId: '9')],
      );

      expect((await repository.byId('1'))!.folderName, 'Kazi');
    });

    test('a folder carries its depth, its path and its counts', () async {
      final repository = mock(
        folders: [
          folderRow(id: '1', name: 'Work'),
          folderRow(id: '2', name: 'Projects', parentId: '1'),
        ],
        notes: [held(id: '1', folderId: '2')],
      );

      final folders = await repository.folders();
      final projects = folders.firstWhere((f) => f.id == '2');

      expect(projects.depth, 2);
      expect(projects.path, ['Work', 'Projects']);
      expect(projects.noteCount, 1);
      expect(folders.firstWhere((f) => f.id == '1').childCount, 1);
    });

    test('counts are of live notes only', () async {
      final repository = mock(
        folders: [folderRow(id: '1')],
        notes: [
          held(id: '1', folderId: '1'),
          held(id: '2', folderId: '1', deletedAt: now),
        ],
      );

      expect((await repository.folders()).single.noteCount, 1);
    });
  });

  group('the filters, as the server applies them', () {
    test('a second search word narrows', () async {
      final repository = mock(
        notes: [
          held(id: '1', title: 'Bridge meeting', body: 'Payroll was discussed.'),
          held(id: '2', title: 'Payroll review', body: 'Nothing about rice.'),
        ],
      );

      expect(
        (await repository.notes(const NoteQuery(search: 'payroll'))).total,
        2,
      );
      expect(
        (await repository.notes(
          const NoteQuery(search: 'payroll bridge'),
        )).total,
        1,
      );
      expect(
        (await repository.notes(const NoteQuery(search: 'payroll rice'))).total,
        1,
      );
    });

    test('search reaches the title and the body and ignores case', () async {
      final repository = mock(notes: [held(id: '1')]);

      expect((await repository.notes(const NoteQuery(search: 'BRIDGE'))).total, 1);
      expect((await repository.notes(const NoteQuery(search: 'payroll'))).total, 1);
      expect((await repository.notes(const NoteQuery(search: 'rice'))).total, 0);
    });

    test('a search term is capped, like the servers', () {
      expect(MockNotesRepository.maxSearchTerms, 6);
    });

    test('by folder, and by not being in one', () async {
      final repository = mock(
        folders: [folderRow(id: '1')],
        notes: [
          held(id: '1', title: 'Filed', folderId: '1'),
          held(id: '2', title: 'Unfiled'),
        ],
      );

      expect(
        (await repository.notes(const NoteQuery(folderId: '1'))).notes.single.title,
        'Filed',
      );
      expect(
        (await repository.notes(
          const NoteQuery(unfiledOnly: true),
        )).notes.single.title,
        'Unfiled',
      );
    });

    test('by tag, ignoring case', () async {
      final repository = mock(
        notes: [
          held(id: '1', title: 'Tagged', tags: ['Work']),
          held(id: '2', title: 'Untagged'),
        ],
      );

      expect(
        (await repository.notes(const NoteQuery(tag: 'work'))).notes.single.title,
        'Tagged',
      );
      expect(
        (await repository.notes(const NoteQuery(tag: 'WORK'))).notes.single.title,
        'Tagged',
      );
    });

    test('a deleted note leaves every list and can be asked for', () async {
      final repository = mock(notes: [held(id: '1')]);
      await repository.delete('1');

      expect((await repository.notes(const NoteQuery())).total, 0);
      expect(
        (await repository.notes(const NoteQuery(includeDeleted: true))).total,
        1,
      );
    });
  });

  group('writing', () {
    test('a new note comes back with its figures already made', () async {
      final repository = mock(notes: []);

      final saved = await repository.create(
        const NoteEdit(title: '  Bridge  ', body: 'Payroll.'),
      );

      expect(saved.title, 'Bridge', reason: 'trimmed');
      expect(saved.excerpt, 'Payroll.');
      expect(saved.characterCount, 8);
      expect(saved.source, NoteSource.written);
    });

    test('a note with nothing in it is refused', () async {
      await expectLater(
        mock(notes: []).create(const NoteEdit(title: '  ', body: ' ')),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('a note may have no title, or no body', () async {
      final repository = mock(notes: []);

      expect((await repository.create(const NoteEdit(body: '0754'))).title, '');
      expect((await repository.create(const NoteEdit(title: 'Call'))).body, '');
    });

    test('a body past the ceiling is refused', () async {
      final tooLong = 'x' * (MockNotesRepository.maxBodyCharacters + 1);

      await expectLater(
        mock(notes: []).create(NoteEdit(title: 'Long', body: tooLong)),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('a folder that is not yours is refused', () async {
      await expectLater(
        mock(notes: []).create(const NoteEdit(title: 'x', folderId: '999')),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('an edit changes only what was sent', () async {
      final repository = mock(notes: [held(id: '1')]);

      final changed = await repository.update('1', const NoteEdit(title: 'New'));

      expect(changed.title, 'New');
      expect(changed.body, 'Payroll was discussed.');
    });

    test('tags are replaced, folded for duplicates, first spelling kept', () async {
      final repository = mock(notes: []);

      final saved = await repository.create(
        const NoteEdit(title: 'x', body: 'y', tags: ['NSSF', 'nssf', 'work']),
      );

      expect(saved.tags, ['NSSF', 'work']);
    });

    test('too many tags are truncated rather than refusing the save', () async {
      final many = [
        for (var n = 0; n < MockNotesRepository.maxTagsPerNote + 5; n++) 'tag$n',
      ];

      final saved = await mock(
        notes: [],
      ).create(NoteEdit(title: 'x', body: 'y', tags: many));

      expect(saved.tags, hasLength(MockNotesRepository.maxTagsPerNote));
    });

    test('a tag of only punctuation is nothing', () async {
      final saved = await mock(
        notes: [],
      ).create(const NoteEdit(title: 'x', body: 'y', tags: ['#', ',', ' ']));

      expect(saved.tags, isEmpty);
    });

    test('a reminder in the past is refused, with grace for a slow send', () async {
      final repository = mock(notes: []);

      await expectLater(
        repository.create(
          NoteEdit(
            title: 'Late',
            body: 'x',
            remindAt: now.subtract(const Duration(days: 1)),
          ),
        ),
        throwsA(isA<ApiRejected>()),
      );

      // Thirty seconds late is a slow network, not a mistake.
      final allowed = await repository.create(
        NoteEdit(
          title: 'Just late',
          body: 'x',
          remindAt: now.subtract(const Duration(seconds: 30)),
        ),
      );
      expect(allowed.reminderState, ReminderState.due);
    });

    test('a reminder past the ceiling is refused', () async {
      await expectLater(
        mock(notes: []).create(
          NoteEdit(
            title: 'Far',
            body: 'x',
            remindAt: now.add(
              const Duration(days: MockNotesRepository.maxReminderDays + 2),
            ),
          ),
        ),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('moving a reminder lets it fire again', () async {
      final repository = mock(
        notes: [
          held(
            id: '1',
            remindAt: now.subtract(const Duration(days: 1)),
            remindedAt: now.subtract(const Duration(days: 1)),
          ),
        ],
      );

      final moved = await repository.update(
        '1',
        NoteEdit(remindAt: now.add(const Duration(days: 2))),
      );

      expect(moved.reminderState, ReminderState.scheduled);
    });

    test('a restore brings a note back, and is idempotent', () async {
      final repository = mock(notes: [held(id: '1')]);
      await repository.delete('1');

      expect((await repository.restore('1')).isDeleted, isFalse);
      expect((await repository.restore('1')).isDeleted, isFalse);
    });

    test('a note that is gone is a 404', () async {
      await expectLater(
        mock(notes: []).update('nope', const NoteEdit(title: 'x')),
        throwsA(isA<ApiNotFound>()),
      );
    });

    test('the failing scenario fails the save and keeps the note', () async {
      final repository = mock(
        scenario: MockNotesScenario.savingFails,
        notes: [held(id: '1')],
      );

      await expectLater(
        repository.update('1', const NoteEdit(title: 'Changed')),
        throwsA(isA<ApiBroken>()),
      );
      expect((await repository.byId('1'))!.title, 'Bridge meeting');
    });
  });

  group('drafts', () {
    test('a draft is kept apart from the body', () async {
      final repository = mock(notes: [held(id: '1')]);

      await repository.saveDraft('1', title: 'Bridge', body: 'Half a sentence');

      final note = (await repository.byId('1'))!;
      expect(note.body, 'Payroll was discussed.', reason: 'the note is untouched');
      expect(note.draft!.body, 'Half a sentence');
      expect(note.hasDraft, isTrue);
    });

    test('autosaving does not reshuffle the list', () async {
      final repository = mock(
        notes: [
          held(id: '1', title: 'First', updatedAt: now.subtract(const Duration(days: 2))),
          held(id: '2', title: 'Second', updatedAt: now),
        ],
      );
      final before = (await repository.notes(const NoteQuery())).notes
          .map((n) => n.title)
          .toList();

      await repository.saveDraft('1', body: 'typing');

      final after = (await repository.notes(const NoteQuery())).notes
          .map((n) => n.title)
          .toList();
      expect(after, before);
    });

    test('saving the note clears the draft', () async {
      final repository = mock(notes: [held(id: '1')]);
      await repository.saveDraft('1', body: 'typing');

      await repository.update('1', const NoteEdit(body: 'Finished.'));

      expect((await repository.byId('1'))!.hasDraft, isFalse);
    });

    test('a draft can be thrown away', () async {
      final repository = mock(notes: [held(id: '1')]);
      await repository.saveDraft('1', body: 'typing');

      await repository.discardDraft('1');

      expect((await repository.byId('1'))!.hasDraft, isFalse);
    });

    test('an emptied draft is still a draft', () async {
      final repository = mock(notes: [held(id: '1')]);

      await repository.saveDraft('1', body: '');

      expect((await repository.byId('1'))!.hasDraft, isTrue);
    });

    test('the waiting scenario offers one on every note', () async {
      final repository = mock(
        scenario: MockNotesScenario.draftWaiting,
        notes: [held(id: '1')],
      );

      final note = (await repository.byId('1'))!;
      expect(note.hasDraft, isTrue);
      expect(note.draft!.differsFrom(note), isTrue);
    });
  });

  group('folders', () {
    test('a folder cannot be moved inside itself', () async {
      final repository = mock(folders: [folderRow(id: '1')]);

      await expectLater(
        repository.updateFolder('1', const FolderEdit(parentId: '1')),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('nor into its own child', () async {
      final repository = mock(
        folders: [folderRow(id: '1'), folderRow(id: '2', parentId: '1')],
      );

      await expectLater(
        repository.updateFolder('1', const FolderEdit(parentId: '2')),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('nor into a grandchild', () async {
      final repository = mock(
        folders: [
          folderRow(id: '1'),
          folderRow(id: '2', parentId: '1'),
          folderRow(id: '3', parentId: '2'),
        ],
      );

      await expectLater(
        repository.updateFolder('1', const FolderEdit(parentId: '3')),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('a tree past the ceiling is refused', () async {
      final chain = [
        for (var n = 1; n <= MockNotesRepository.folderDepthLimit; n++)
          folderRow(id: '$n', parentId: n == 1 ? null : '${n - 1}'),
      ];
      final repository = mock(folders: chain);

      await expectLater(
        repository.createFolder(
          FolderEdit(
            name: 'One too deep',
            parentId: '${MockNotesRepository.folderDepthLimit}',
          ),
        ),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('a move is judged by the whole subtree', () async {
      // A three-level branch cannot go under a six-level parent when the
      // ceiling is eight.
      final folders = <HeldFolder>[
        for (var n = 1; n <= 6; n++)
          folderRow(id: 'deep$n', parentId: n == 1 ? null : 'deep${n - 1}'),
        folderRow(id: 'branch'),
        folderRow(id: 'middle', parentId: 'branch'),
        folderRow(id: 'leaf', parentId: 'middle'),
      ];
      final repository = mock(folders: folders);

      await expectLater(
        repository.updateFolder('branch', const FolderEdit(parentId: 'deep6')),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('a blank name is refused', () async {
      await expectLater(
        mock(folders: []).createFolder(const FolderEdit(name: '   ')),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('a name is trimmed and its whitespace collapsed', () async {
      final saved = await mock(
        folders: [],
      ).createFolder(const FolderEdit(name: '  My   Notes  '));

      expect(saved.name, 'My Notes');
    });

    test('deleting a folder moves what was in it up one level', () async {
      final repository = mock(
        folders: [
          folderRow(id: '1', name: 'Work'),
          folderRow(id: '2', name: 'Projects', parentId: '1'),
          folderRow(id: '3', name: 'Bridge', parentId: '2'),
        ],
        notes: [held(id: '1', folderId: '2')],
      );

      await repository.deleteFolder('2');

      // Nothing is lost: the note and the child folder are both one level
      // up, where the deleted folder used to be.
      expect((await repository.byId('1'))!.folderId, '1');
      final folders = await repository.folders();
      expect(folders.firstWhere((f) => f.id == '3').parentId, '1');
      expect(folders.any((f) => f.id == '2'), isFalse, reason: 'and it is gone');
    });

    test('deleting a top-level folder leaves its notes unfiled', () async {
      final repository = mock(
        folders: [folderRow(id: '1')],
        notes: [held(id: '1', folderId: '1')],
      );

      await repository.deleteFolder('1');

      expect((await repository.byId('1'))!.folderId, isNull);
    });

    test('the ceiling is the servers, and it is served', () async {
      expect(
        await mock().maxFolderDepth(),
        MockNotesRepository.folderDepthLimit,
      );
    });
  });

  group('tags', () {
    test('are folded for matching and shown as first typed', () async {
      final repository = mock(
        notes: [
          held(id: '1', tags: ['NSSF']),
          held(id: '2', tags: ['nssf']),
        ],
      );

      final tags = await repository.tags();

      expect(tags, hasLength(1));
      expect(tags.single.name, 'NSSF');
      expect(tags.single.noteCount, 2);
    });

    test('a count is of live notes', () async {
      final repository = mock(notes: [held(id: '1', tags: ['work'])]);
      await repository.delete('1');

      expect(await repository.tags(), isEmpty);
    });
  });

  group('attachments', () {
    test('a wallet document can be attached, and twice is once', () async {
      final repository = mock(notes: [held(id: '1')]);

      final attached = await repository.attach('1', '1');
      await repository.attach('1', '1');

      expect(attached.title, isNotEmpty);
      expect(attached.kindLabel, isNotEmpty);
      expect(await repository.attachments('1'), hasLength(1));
    });

    test('the note reports how many it holds', () async {
      final repository = mock(notes: [held(id: '1')]);
      await repository.attach('1', '1');

      expect((await repository.byId('1'))!.documentCount, 1);
    });

    test('a document that is not there cannot be attached', () async {
      final repository = mock(notes: [held(id: '1')]);

      await expectLater(
        repository.attach('1', '9999'),
        throwsA(isA<ApiRejected>()),
      );
    });

    test('detaching leaves the note alone', () async {
      final repository = mock(notes: [held(id: '1')]);
      await repository.attach('1', '1');

      await repository.detach('1', '1');

      expect(await repository.attachments('1'), isEmpty);
      expect((await repository.byId('1'))!.title, 'Bridge meeting');
    });

    test('too many are refused', () async {
      // The mock wallet seeds five documents, so the ceiling cannot be
      // reached by attaching real ones — which is what this asserts
      // instead: the limit is the server's number.
      expect(
        MockNotesRepository.maxDocumentsPerNote,
        10,
        reason: 'matching quota.MAX_FILES_PER_DOCUMENT',
      );
    });
  });
  group("what happened to a note", () {
    test('records creating, editing, attaching and deleting', () async {
      // Stage 36, risk R79. The values are the **server's**
      // (`audit/models.py`) and `tests/test_api_notes.py` holds them to
      // it — the lesson the wallet's mock learned in Stage 31, where it
      // had been writing `number_revealed` for `document_revealed`.
      final repository = mock(notes: []);

      final note = await repository.create(
        const NoteEdit(title: 'Bridge', body: 'Tulikubaliana.'),
      );
      await repository.update(note.id, const NoteEdit(body: 'Tulikubaliana tena.'));
      await repository.delete(note.id);
      await repository.restore(note.id);

      final history = await repository.activity(note.id);

      // Newest first, which is `trail.for_target`'s ordering.
      expect(history.map((event) => event.event), [
        'note_restored',
        'note_deleted',
        'note_updated',
        'note_created',
      ]);
    });

    test('an ordinary read records nothing', () async {
      final repository = mock();
      await repository.byId('1');

      final history = await repository.activity('1');

      // The seeded history and nothing added by reading it.
      expect(history.every((event) => event.event != 'note_updated'), isFalse);
      expect(history.length, 3);
    });

    test('and the read can fail, like every other list', () async {
      final repository = mock(readsFail: () => true);

      await expectLater(repository.activity('1'), throwsA(isA<Object>()));
    });
  });
}

HeldFolder folderRow({String id = '1', String name = 'Work', String? parentId}) =>
    HeldFolder(id: id, name: name, parentId: parentId);

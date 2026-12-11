import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/notes/data/api_notes_repository.dart';
import 'package:lifepilot_finance/features/notes/domain/notes_repository.dart';
import 'package:lifepilot_finance/features/notes/domain/reminder_state.dart';
import 'package:lifepilot_finance/features/wallet/domain/expiry.dart';

import '../api/fake_backend.dart';

ApiNotesRepository repositoryOver(FakeBackend backend) =>
    ApiNotesRepository(client: backend.apiClient());

Map<String, Object?> wireNote({
  int id = 7,
  bool withBody = false,
  Map<String, Object?>? draft,
}) => {
  'id': id,
  'title': 'Bridge meeting',
  'excerpt': 'Payroll was discussed.',
  'character_count': 812,
  'folder': 3,
  'folder_name': 'Work',
  'source': 'written',
  'tags': ['work', 'bridge'],
  'document_count': 1,
  'remind_at': '2026-12-15T08:00:00Z',
  'reminder_state': 'scheduled',
  'days_until_reminder': 5,
  'has_draft': draft != null,
  'created_at': '2026-12-09T11:30:00Z',
  'updated_at': '2026-12-09T11:41:00Z',
  'deleted_at': null,
  if (withBody) 'body': 'Payroll was discussed. At length.',
  if (withBody) 'draft': draft,
  if (withBody) 'documents': const [],
};

Map<String, Object?> wireFolder({int id = 3}) => {
  'id': id,
  'name': 'Work',
  'parent': null,
  'path': ['Work'],
  'depth': 1,
  'note_count': 4,
  'child_count': 1,
  'created_at': '2026-12-01T09:00:00Z',
  'updated_at': '2026-12-01T09:00:00Z',
  'deleted_at': null,
};

void main() {
  group('listing', () {
    test('passes the filter through as the server names it', () async {
      final backend = FakeBackend()
        ..endpoint('notes/', {
          'results': [wireNote()],
          'count': 1,
          'total_count': 1,
        });

      await repositoryOver(backend).notes(
        const NoteQuery(
          folderId: '3',
          tag: 'work',
          search: '  bridge  ',
          withReminderOnly: true,
        ),
      );

      final params = backend.lastUri.queryParameters;
      expect(params['folder'], '3');
      expect(params['tag'], 'work');
      expect(params['search'], 'bridge', reason: 'trimmed, not sent raw');
      expect(params['has_reminder'], 'true');
      expect(params.containsKey('include_deleted'), isFalse);
    });

    test('unfiled is a filter of its own, and wins over a folder', () async {
      final backend = FakeBackend()
        ..endpoint('notes/', {'results': const [], 'count': 0, 'total_count': 0});

      await repositoryOver(backend).notes(
        const NoteQuery(folderId: '3', unfiledOnly: true),
      );

      expect(backend.lastUri.queryParameters['folder'], 'none');
    });

    test('takes every figure as the server computed it', () async {
      final backend = FakeBackend()
        ..endpoint('notes/', {
          'results': [wireNote()],
          'count': 1,
          'total_count': 9,
          'next_offset': 50,
        });

      final page = await repositoryOver(backend).notes(const NoteQuery());
      final note = page.notes.single;

      expect(note.excerpt, 'Payroll was discussed.');
      expect(note.characterCount, 812);
      expect(note.reminderState, ReminderState.scheduled);
      expect(note.daysUntilReminder, 5);
      expect(note.documentCount, 1);
      expect(note.folderId, '3');
      expect(note.folderName, 'Work');
      expect(note.tags, ['work', 'bridge']);
      expect(page.total, 9);
      expect(page.nextOffset, 50);
    });

    test('a list row has no body at all, which is not an empty body', () async {
      final backend = FakeBackend()
        ..endpoint('notes/', {
          'results': [wireNote()],
          'count': 1,
          'total_count': 1,
        });

      final note = (await repositoryOver(backend).notes(const NoteQuery())).notes.single;

      // The distinction a screen needs: "this row does not carry the
      // body" is not "this note is empty".
      expect(note.hasBody, isFalse);
      expect(note.body, isNull);
    });

    test('a detail carries the body and the draft', () async {
      final backend = FakeBackend()
        ..endpoint(
          'notes/7/',
          wireNote(
            withBody: true,
            draft: const {
              'title': 'Bridge meeting',
              'body': 'Half a sentence',
              'saved_at': '2026-12-09T11:42:03Z',
            },
          ),
        );

      final note = (await repositoryOver(backend).byId('7'))!;

      expect(note.hasBody, isTrue);
      expect(note.body, 'Payroll was discussed. At length.');
      expect(note.draft!.body, 'Half a sentence');
      expect(note.draft!.differsFrom(note), isTrue);
    });

    test('a note that is gone comes back as null, not as a failure', () async {
      final backend = FakeBackend()
        ..endpoint('notes/9/', const {'detail': 'Not found.'}, status: 404);

      expect(await repositoryOver(backend).byId('9'), isNull);
    });
  });

  group('writing', () {
    test('sends only the fields an edit named', () async {
      final backend = FakeBackend()..write(wireNote(withBody: true));

      await repositoryOver(backend).update('7', const NoteEdit(title: 'Renamed'));

      final body = backend.lastWriteBody;
      expect(body['title'], 'Renamed');
      // Not `null`: an absent key means "leave it alone" and `null` means
      // "clear it", and those are different requests.
      expect(body.containsKey('body'), isFalse);
      expect(body.containsKey('folder'), isFalse);
      expect(body.containsKey('remind_at'), isFalse);
      expect(body.containsKey('tags'), isFalse);
    });

    test('unfiling sends null, which is not the same as not sending', () async {
      final backend = FakeBackend()..write(wireNote(withBody: true));

      await repositoryOver(backend).update('7', const NoteEdit(clearFolder: true));

      expect(backend.lastWriteBody.containsKey('folder'), isTrue);
      expect(backend.lastWriteBody['folder'], isNull);
    });

    test('clearing a reminder does the same', () async {
      final backend = FakeBackend()..write(wireNote(withBody: true));

      await repositoryOver(backend).update('7', const NoteEdit(clearReminder: true));

      expect(backend.lastWriteBody['remind_at'], isNull);
    });

    test('a reminder goes as UTC, because the server compares it to its own now', () async {
      final backend = FakeBackend()..write(wireNote(withBody: true));

      await repositoryOver(backend).update(
        '7',
        NoteEdit(remindAt: DateTime.utc(2026, 12, 15, 8)),
      );

      final sent = '${backend.lastWriteBody['remind_at']}';
      expect(sent, startsWith('2026-12-15T08:00:00'));
      expect(sent, endsWith('Z'), reason: 'a local time with no offset is an hour out');
    });

    test('a folder id goes as a number, because the server keys on one', () async {
      final backend = FakeBackend()..write(wireNote(withBody: true));

      await repositoryOver(backend).update('7', const NoteEdit(folderId: '3'));

      expect(backend.lastWriteBody['folder'], 3);
    });

    test('a new note sends both fields, so a refusal names the right one', () async {
      final backend = FakeBackend()..write(wireNote(withBody: true));

      await repositoryOver(backend).create(const NoteEdit(title: 'Only a title'));

      final body = backend.lastWriteBody;
      expect(body['title'], 'Only a title');
      expect(body['body'], '');
    });

    test('tags are replaced, and an empty list clears them', () async {
      final backend = FakeBackend()..write(wireNote(withBody: true));

      await repositoryOver(backend).update('7', const NoteEdit(tags: []));

      expect(backend.lastWriteBody['tags'], isEmpty);
    });

    test('a restore is a POST to its own path', () async {
      final backend = FakeBackend()..write(wireNote(withBody: true));

      await repositoryOver(backend).restore('7');

      expect(backend.lastWrite.method, 'POST');
      expect(backend.lastWrite.url.path, endsWith('/notes/7/restore/'));
    });
  });

  group('the draft endpoint', () {
    test('is a PUT, because a draft is replaced and not patched', () async {
      final backend = FakeBackend()
        ..write(const {
          'title': 'Bridge',
          'body': 'Half a sentence',
          'saved_at': '2026-12-09T11:42:03Z',
        });

      final saved = await repositoryOver(backend).saveDraft(
        '7',
        title: 'Bridge',
        body: 'Half a sentence',
      );

      expect(backend.lastWrite.method, 'PUT');
      expect(backend.lastWrite.url.path, endsWith('/notes/7/draft/'));
      expect(saved.body, 'Half a sentence');
    });

    test('and discarding one is a DELETE on the same path', () async {
      final backend = FakeBackend();

      await repositoryOver(backend).discardDraft('7');

      expect(backend.lastRequest.method, 'DELETE');
      expect(backend.lastRequest.url.path, endsWith('/notes/7/draft/'));
    });
  });

  group('folders', () {
    test('arrive with their shape already worked out', () async {
      final backend = FakeBackend()
        ..endpoint('folders/', {'results': [wireFolder()], 'count': 1, 'max_depth': 8});

      final folder = (await repositoryOver(backend).folders()).single;

      expect(folder.depth, 1);
      expect(folder.path, ['Work']);
      expect(folder.noteCount, 4);
      expect(folder.childCount, 1);
      expect(folder.parentId, isNull);
    });

    test('the ceiling comes from the server', () async {
      final backend = FakeBackend()
        ..endpoint('folders/', {'results': const [], 'count': 0, 'max_depth': 5});

      expect(await repositoryOver(backend).maxFolderDepth(), 5);
    });

    test('a server too old to say falls back to what this build knows', () async {
      final backend = FakeBackend()
        ..endpoint('folders/', {'results': const [], 'count': 0});

      expect(await repositoryOver(backend).maxFolderDepth(), 8);
    });

    test('moving to the top sends null, and moving under one sends a number', () async {
      final backend = FakeBackend()..write(wireFolder());

      await repositoryOver(backend).updateFolder('3', const FolderEdit(moveToTop: true));
      expect(backend.lastWriteBody['parent'], isNull);

      await repositoryOver(backend).updateFolder('3', const FolderEdit(parentId: '1'));
      expect(backend.lastWriteBody['parent'], 1);
    });

    test('a name is trimmed on the way out', () async {
      final backend = FakeBackend()..write(wireFolder());

      await repositoryOver(backend).createFolder(const FolderEdit(name: '  Work  '));

      expect(backend.lastWriteBody['name'], 'Work');
    });
  });

  group('tags and attachments', () {
    test('tags arrive with their counts', () async {
      final backend = FakeBackend()
        ..endpoint('note-tags/', const {
          'results': [
            {'id': 4, 'name': 'NSSF', 'note_count': 2},
          ],
          'count': 1,
        });

      final tag = (await repositoryOver(backend).tags()).single;

      expect(tag.name, 'NSSF');
      expect(tag.noteCount, 2);
      expect(tag.isUnused, isFalse);
    });

    test('an attachment carries an expiry state and no number', () async {
      final backend = FakeBackend()
        ..endpoint('notes/7/documents/', const {
          'results': [
            {
              'id': 12,
              'kind': 'driving_licence',
              'kind_label': 'Leseni ya udereva',
              'title': 'Driving licence',
              'expires_on': '2027-04-10',
              'expiry_state': 'valid',
              'days_until_expiry': 487,
            },
          ],
        });

      final attached = (await repositoryOver(backend).attachments('7')).single;

      expect(attached.kindLabel, 'Leseni ya udereva');
      expect(attached.expiryState, ExpiryState.valid);
      expect(attached.daysUntilExpiry, 487);
      expect(attached.needsAttention, isFalse);
    });

    test('attaching sends the document id as a number', () async {
      final backend = FakeBackend()
        ..write(const {
          'id': 12,
          'kind': 'other',
          'kind_label': 'Other document',
          'title': 'Doc',
          'expiry_state': 'unknown',
        });

      await repositoryOver(backend).attach('7', '12');

      expect(backend.lastWriteBody['document_id'], 12);
    });

    test('detaching is a DELETE naming both', () async {
      final backend = FakeBackend();

      await repositoryOver(backend).detach('7', '12');

      expect(backend.lastRequest.method, 'DELETE');
      expect(
        backend.lastRequest.url.path,
        endsWith('/notes/7/documents/12/'),
      );
    });
  });
  group('what has happened to a note', () {
    test('reads the rows the server sent, newest first', () async {
      // Stage 36, risk R79. `GET /notes/{id}/activity/` has answered
      // since Stage 6 and nothing in the app asked it.
      final backend = FakeBackend()
        ..endpoint('notes/7/activity', const {
          'count': 2,
          'limit': 50,
          'results': [
            {
              'event': 'note_updated',
              'label': 'Note changed',
              'source_address': null,
              'at': '2026-12-10T09:30:00+00:00',
            },
            {
              'event': 'note_created',
              'label': 'Note created',
              'source_address': null,
              'at': '2026-12-07T09:30:00+00:00',
            },
          ],
        });

      final history = await repositoryOver(backend).activity('7');

      expect(history, hasLength(2));
      expect(history.first.event, 'note_updated');
      expect(history.first.at.isAfter(history.last.at), isTrue);
      // A null address is an empty one: the app has one way of asking
      // *is there an address*, and it is not `null ==`.
      expect(history.first.sourceAddress, isEmpty);
    });

    test('keeps the server label only as a fallback', () async {
      final backend = FakeBackend()
        ..endpoint('notes/7/activity', const {
          'results': [
            {
              'event': 'something_new',
              'label': 'Something new',
              'at': '2026-12-10T09:30:00+00:00',
            },
          ],
        });

      final row = (await repositoryOver(backend).activity('7')).single;

      expect(row.event, 'something_new');
      expect(row.label, 'Something new');
    });
  });
}

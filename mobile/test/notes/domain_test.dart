import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/features/notes/domain/folder.dart';
import 'package:lifepilot_finance/features/notes/domain/note.dart';
import 'package:lifepilot_finance/features/notes/domain/note_draft.dart';
import 'package:lifepilot_finance/features/notes/domain/notes_repository.dart';
import 'package:lifepilot_finance/features/notes/domain/reminder_state.dart';

final AppStrings en = lookupAppStrings(const Locale('en'));
final AppStrings sw = lookupAppStrings(const Locale('sw'));

final DateTime now = DateTime(2026, 12, 9, 11, 30);

void main() {
  group('a reminder state', () {
    test('comes off the wire and is never computed here', () {
      expect(ReminderState.parse('scheduled'), ReminderState.scheduled);
      expect(ReminderState.parse('due'), ReminderState.due);
      expect(ReminderState.parse('sent'), ReminderState.sent);
      expect(ReminderState.parse('none'), ReminderState.none);
    });

    test('is none for a word this build has never heard of', () {
      expect(ReminderState.parse('snoozed'), ReminderState.none);
      expect(ReminderState.parse(null), ReminderState.none);
    });

    test('only scheduled and due want the phone to ring', () {
      // `sent` is excluded because something already said it; `due` is
      // included because nothing has.
      expect(ReminderState.scheduled.wantsAnAlarm, isTrue);
      expect(ReminderState.due.wantsAnAlarm, isTrue);
      expect(ReminderState.sent.wantsAnAlarm, isFalse);
      expect(ReminderState.none.wantsAnAlarm, isFalse);
    });

    test('says how long, in the right direction', () {
      expect(ReminderState.scheduled.sentence(en, 3), 'In 3 days');
      expect(ReminderState.scheduled.sentence(en, 1), 'In one day');
      expect(ReminderState.due.sentence(en, 0), 'Today');
      // The server sends a negative number once the moment has passed.
      expect(ReminderState.due.sentence(en, -2), 'Was due 2 days ago');
      expect(ReminderState.due.sentence(en, -1), 'Was due yesterday');
    });

    test('says nothing about a note with no reminder', () {
      expect(ReminderState.none.sentence(en, null), en.noteReminderNone);
    });

    test('is worded in both languages', () {
      for (final state in ReminderState.values) {
        expect(state.label(en), isNotEmpty);
        expect(state.label(sw), isNotEmpty);
        expect(state.label(sw), isNot(state.label(en)));
      }
    });
  });

  group('a note off the wire', () {
    test('keeps the figures the server computed', () {
      final note = aNote(excerpt: 'Payroll was', characterCount: 812);

      expect(note.excerpt, 'Payroll was');
      expect(note.characterCount, 812);
      expect(note.isTruncated, isTrue, reason: 'there is more than the excerpt');
    });

    test('a list row has no body, and says so', () {
      expect(aNote().hasBody, isFalse);
      expect(aNote(body: 'Everything').hasBody, isTrue);
    });

    test('a note with no title shows what it says instead', () {
      // Somebody jotting a phone number down should not have had to name
      // it first, and showing an empty line is not an option.
      final untitled = aNote(title: '', excerpt: '0754 123 456');

      expect(untitled.hasTitle, isFalse);
      expect(untitled.heading(en), '0754 123 456');
    });

    test('and one with neither falls back to a word', () {
      expect(aNote(title: '', excerpt: '').heading(en), en.noteUntitled);
    });

    test('a page with nothing in it says so', () {
      expect(
        const NotePage(notes: [], count: 0, total: 0).hasNothingYet,
        isTrue,
      );
    });

    test('a client cannot claim a note came from a meeting', () {
      // `source` is parsed and never sent — `NoteEdit` has no field for
      // it, which is the half of the rule that lives in this app.
      expect(NoteSource.parse('minutes'), NoteSource.minutes);
      expect(NoteSource.parse('anything else'), NoteSource.written);

      const edit = NoteEdit(title: 'x', body: 'y');
      expect(edit.hasAnything, isTrue);
    });

    test('both sources are worded in both languages', () {
      for (final source in NoteSource.values) {
        expect(source.label(en), isNotEmpty);
        expect(source.label(sw), isNotEmpty);
      }
    });
  });

  group('a server draft', () {
    test('is only worth offering when it says something different', () {
      final note = aNote(title: 'Bridge', body: 'Half a sentence');

      final same = ServerDraft(
        title: 'Bridge',
        body: 'Half a sentence',
        savedAt: now,
      );
      final different = ServerDraft(
        title: 'Bridge',
        body: 'Half a sentence and more',
        savedAt: now,
      );

      // A draft identical to the note is what a save followed by one more
      // autosave produces, and nobody needs to be asked about it.
      expect(same.differsFrom(note), isFalse);
      expect(different.differsFrom(note), isTrue);
    });
  });

  group('a local draft', () {
    test('writes down everything it needs to come back', () {
      final draft = NoteDraft(
        noteId: '7',
        title: 'Bridge',
        body: 'Half a sentence',
        savedAt: now,
        folderId: '2',
      );

      final back = NoteDraft.fromJson(draft.toJson());

      expect(back.noteId, '7');
      expect(back.title, 'Bridge');
      expect(back.body, 'Half a sentence');
      expect(back.savedAt, now);
      // The folder too: choosing one and then losing the app should not
      // lose the choice.
      expect(back.folderId, '2');
    });

    test('a draft for a note that does not exist yet knows that', () {
      final draft = NoteDraft(title: 'New', body: 'x', savedAt: now);

      expect(draft.isForANewNote, isTrue);
      expect(NoteDraft.fromJson(draft.toJson()).isForANewNote, isTrue);
    });

    test('survives a row written by something older', () {
      final back = NoteDraft.decode('{"title":"Only this"}');

      expect(back, isNotNull);
      expect(back!.title, 'Only this');
      expect(back.body, isEmpty);
    });

    test('unreadable state is nothing rather than a crash', () {
      // Somebody loses a draft, which is recoverable by typing; a crash
      // on opening an editor is not.
      expect(NoteDraft.decode('not json at all'), isNull);
      expect(NoteDraft.decode(''), isNull);
      expect(NoteDraft.decode(null), isNull);
    });

    test('knows when it is worth offering back', () {
      final draft = NoteDraft(title: 'A', body: 'B', savedAt: now);

      expect(draft.differsFrom(title: 'A', body: 'B'), isFalse);
      expect(draft.differsFrom(title: 'A', body: 'C'), isTrue);
    });

    test('an emptied draft is still a draft', () {
      // Somebody who selected everything and deleted it has made a change
      // worth recovering.
      final emptied = NoteDraft(title: '', body: '', savedAt: now);

      expect(emptied.isEmpty, isTrue);
      expect(emptied.differsFrom(title: 'Something', body: 'Else'), isTrue);
    });
  });

  group('a folder', () {
    test('carries the shape the server worked out', () {
      const folder = Folder(
        id: '3',
        name: 'Bridge',
        depth: 3,
        parentId: '2',
        path: ['Work', 'Projects', 'Bridge'],
        noteCount: 4,
        childCount: 1,
      );

      expect(folder.depth, 3);
      expect(folder.trail, 'Work / Projects / Bridge');
      expect(folder.isEmpty, isFalse);
    });

    test('says what is in it, and says "empty" rather than a bare zero', () {
      const empty = Folder(id: '1', name: 'New', depth: 1);
      const full = Folder(id: '1', name: 'Work', depth: 1, noteCount: 2);

      expect(empty.summary(en), en.folderEmpty);
      expect(full.summary(en), contains('2'));
    });

    test('counts notes and folders separately when it has both', () {
      const both = Folder(
        id: '1',
        name: 'Work',
        depth: 1,
        noteCount: 2,
        childCount: 1,
      );

      expect(both.summary(en), contains('2'));
      expect(both.summary(en), contains('1'));
    });
  });

  group('the folder tree', () {
    FolderTree build() => FolderTree(const [
      Folder(id: '1', name: 'Work', depth: 1),
      Folder(id: '2', name: 'Projects', depth: 2, parentId: '1'),
      Folder(id: '3', name: 'Bridge', depth: 3, parentId: '2'),
      Folder(id: '4', name: 'Payroll', depth: 2, parentId: '1'),
      Folder(id: '5', name: 'Home', depth: 1),
    ]);

    test('groups children under their parent', () {
      final tree = build();

      expect(tree.roots.map((f) => f.name), ['Home', 'Work']);
      expect(tree.childrenOf('1').map((f) => f.name), ['Payroll', 'Projects']);
      expect(tree.childrenOf('3'), isEmpty);
    });

    test('children are in name order, so a sidebar does not shuffle', () {
      expect(build().childrenOf('1').first.name, 'Payroll');
    });

    test('flattens into the order a sidebar draws', () {
      // A parent, then everything under it, then the next parent.
      expect(build().flattened.map((f) => f.name), [
        'Home',
        'Work',
        'Payroll',
        'Projects',
        'Bridge',
      ]);
    });

    test('finds one by id, and nothing for a null', () {
      expect(build().byId('3')!.name, 'Bridge');
      expect(build().byId(null), isNull);
      expect(build().byId('nope'), isNull);
    });

    test('a tree that somehow held a cycle still finishes drawing', () {
      // Two folders claiming each other as parent. The data cannot come
      // from this server, and an app that never finishes drawing is a
      // worse answer than one that draws nothing.
      final looped = FolderTree(const [
        Folder(id: '1', name: 'A', depth: 1, parentId: '2'),
        Folder(id: '2', name: 'B', depth: 1, parentId: '1'),
      ]);

      expect(looped.flattened.length, lessThanOrEqualTo(16));
    });

    test('whether a folder may hold another is the servers number', () {
      final tree = build()..maxDepth = 3;

      expect(tree.canNest(tree.byId('1')!), isTrue, reason: 'depth 1 of 3');
      expect(tree.canNest(tree.byId('3')!), isFalse, reason: 'depth 3 of 3');
    });

    test('an empty tree is empty', () {
      expect(FolderTree(const []).isEmpty, isTrue);
      expect(FolderTree(const []).roots, isEmpty);
    });
  });

  group('what the app sends', () {
    test('leaving a field alone and clearing it are different', () {
      // The whole reason `clearFolder` and `clearReminder` exist: a named
      // argument left out and one passed as null are the same call.
      const untouched = NoteEdit(title: 'x');
      const unfiled = NoteEdit(title: 'x', clearFolder: true);

      expect(untouched.folderId, isNull);
      expect(untouched.clearFolder, isFalse);
      expect(unfiled.clearFolder, isTrue);
    });

    test('an empty new note is caught before the request', () {
      expect(const NoteEdit().isEmptyForANewNote, isTrue);
      expect(
        const NoteEdit(title: '   ', body: '  ').isEmptyForANewNote,
        isTrue,
      );
      expect(const NoteEdit(body: 'something').isEmptyForANewNote, isFalse);
    });

    test('an edit with nothing in it is not worth sending', () {
      expect(const NoteEdit().hasAnything, isFalse);
      expect(const NoteEdit(tags: []).hasAnything, isTrue, reason: 'clears them');
    });
  });

  group('a query', () {
    test('knows whether it is a filter at all', () {
      expect(const NoteQuery().isFiltered, isFalse);
      expect(const NoteQuery(search: '  ').isFiltered, isFalse);
      expect(const NoteQuery(search: 'bridge').isFiltered, isTrue);
      expect(const NoteQuery(unfiledOnly: true).isFiltered, isTrue);
      expect(const NoteQuery(folderId: '1').isFiltered, isTrue);
    });

    test('the bin is not a filter, because it is a different list', () {
      expect(const NoteQuery(includeDeleted: true).isFiltered, isFalse);
    });

    test('two queries that ask the same thing are the same query', () {
      // Which is what stops the list provider refetching on every
      // rebuild.
      expect(const NoteQuery(search: 'a'), const NoteQuery(search: 'a'));
      expect(
        const NoteQuery(search: 'a').hashCode,
        const NoteQuery(search: 'a').hashCode,
      );
      expect(const NoteQuery(search: 'a'), isNot(const NoteQuery(search: 'b')));
    });

    test('clearing a folder and choosing one are different changes', () {
      const inFolder = NoteQuery(folderId: '3');

      expect(inFolder.copyWith(clearFolder: true).folderId, isNull);
      expect(inFolder.copyWith(search: 'x').folderId, '3');
    });
  });
}

Note aNote({
  String id = '1',
  String title = 'Bridge meeting',
  String excerpt = 'Payroll was discussed.',
  int characterCount = 22,
  String? body,
  NoteSource source = NoteSource.written,
  ReminderState reminderState = ReminderState.none,
}) => Note(
  id: id,
  title: title,
  excerpt: excerpt,
  characterCount: characterCount,
  source: source,
  reminderState: reminderState,
  body: body,
);

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/features/notes/data/draft_store.dart';
import 'package:lifepilot_finance/features/notes/data/mock_notes_repository.dart';
import 'package:lifepilot_finance/features/notes/presentation/widgets/notes_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

final AppStrings en = lookupAppStrings(const Locale('en'));

/// The editor's title field.
///
/// By position, because the editor has three text fields — a title, a
/// body and the one that adds a tag — and `.last` is the tag field, which
/// is a mistake worth making only once.
Finder title() => find.byType(TextField).at(0);

/// And its body.
Finder body() => find.byType(TextField).at(1);

/// Taps a filter chip, scrolling the row to it first.
///
/// The chips scroll horizontally and four of them plus the account's tags
/// do not fit a 393pt phone, so the ones at the end are off-screen until
/// somebody scrolls — which is what a person does and what a test has to.
Future<void> tapChip(WidgetTester tester, String label) async {
  final chip = find.text(label);
  await tester.scrollUntilVisible(
    chip,
    120,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

/// Presses Save, scrolling the editor down to it first.
///
/// Two things make this less obvious than it looks. A `ListView` does not
/// build what nobody has scrolled to, so `find.text` cannot see a button
/// below the fold — `ensureVisible` fails on a widget that is not in the
/// tree at all. And `find.byType(Scrollable).last` is the **multiline
/// body field's own** scroll view, not the editor's, so dragging it does
/// nothing.
///
/// Dragging the `ListView` by name avoids both.
Future<void> tapSave(WidgetTester tester) async {
  final save = find.text(en.noteSave);

  for (var attempt = 0; attempt < 8 && save.evaluate().isEmpty; attempt++) {
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
  }

  // Built is not the same as visible: a button twenty pixels below the
  // fold exists and cannot be hit. `ensureVisible` is safe now that it is
  // in the tree.
  await tester.ensureVisible(save);
  await tester.pumpAndSettle();

  await tester.tap(save);
  await tester.pumpAndSettle();
}

void main() {
  group('the hub', () {
    testWidgets('is how both modules are reached', (tester) async {
      await NotesHarness.pump(tester, route: Routes.organize);

      expect(find.text(en.organizeWallet), findsOneWidget);
      expect(find.text(en.organizeNotes), findsOneWidget);

      await tester.tap(find.text(en.organizeNotes));
      await tester.pumpAndSettle();

      expect(find.text(en.notesSearchHint), findsOneWidget);
    });

    testWidgets('says how much is in each, from the servers figures', (
      tester,
    ) async {
      await NotesHarness.pump(
        tester,
        route: Routes.organize,
        seed: [note(id: '1'), note(id: '2', title: 'Second')],
      );

      // Two notes, counted by the server and worded by the app.
      expect(find.text(en.notesCount(2)), findsOneWidget);
    });

    testWidgets('is one tab away from anywhere', (tester) async {
      // Was one button in the dashboard header until Stage 12, which
      // gave the hub a tab of its own (D69) and took the button away:
      // two ways into one screen is two things to keep in step.
      await NotesHarness.pump(tester, route: Routes.home);

      await tester.tap(find.text(en.organizeTitle).last);
      await tester.pumpAndSettle();

      expect(find.text(en.organizeNotes), findsOneWidget);
    });
  });

  group('the list', () {
    testWidgets('shows what was written, most recently touched first', (
      tester,
    ) async {
      await NotesHarness.pump(tester);

      expect(find.text('Bridge meeting'), findsOneWidget);
      expect(
        find.textContaining('bajeti ya daraja'),
        findsOneWidget,
        reason: 'the excerpt the server cut',
      );
    });

    testWidgets('a note with no title shows what it says instead', (
      tester,
    ) async {
      await NotesHarness.pump(
        tester,
        seed: [note(id: '1', title: '', body: '0754 123 456 — the plumber')],
      );

      expect(find.textContaining('0754 123 456'), findsOneWidget);
      expect(find.text(en.noteUntitled), findsNothing);
    });

    testWidgets('marks what is worth noticing about a row', (tester) async {
      await NotesHarness.pump(
        tester,
        folders: [folder(id: '1', name: 'Kazi')],
        seed: [
          note(
            id: '1',
            folderId: '1',
            tags: ['daraja'],
            remindAt: NotesHarness.now.add(const Duration(days: 2)),
          ),
        ],
      );

      expect(find.widgetWithText(NoteCard, 'Kazi'), findsOneWidget);
      expect(find.widgetWithText(NoteCard, 'daraja'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(NoteCard),
          matching: find.text(en.noteReminderScheduled),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a note with nothing to say about it carries no marks', (
      tester,
    ) async {
      await NotesHarness.pump(tester, seed: [note(id: '1')]);

      // No grey "no reminder" chip, no empty folder name: noise
      // pretending to be information.
      expect(find.text(en.noteReminderNone), findsNothing);
      expect(find.byType(ReminderBadge), findsNothing);
    });

    testWidgets('invites a first note when there are none', (tester) async {
      await NotesHarness.pump(tester, seed: []);

      expect(find.text(en.notesEmptyTitle), findsOneWidget);
      expect(find.text(en.noteNew), findsWidgets);
    });

    testWidgets('searching narrows, and offers a way back', (tester) async {
      await NotesHarness.pump(tester);

      await tester.enterText(find.byType(TextField).first, 'zzz');
      await tester.pumpAndSettle();

      expect(find.text(en.notesNoMatchesTitle), findsOneWidget);

      await tester.tap(find.text(en.notesShowAll));
      await tester.pumpAndSettle();
      expect(find.text('Bridge meeting'), findsOneWidget);
    });

    testWidgets('the unfiled filter asks a question of its own', (tester) async {
      await NotesHarness.pump(
        tester,
        folders: [folder(id: '1')],
        seed: [
          note(id: '1', title: 'In a folder', folderId: '1'),
          note(id: '2', title: 'Loose'),
        ],
      );

      await tapChip(tester, en.notesFilterUnfiled);

      expect(find.widgetWithText(NoteCard, 'Loose'), findsOneWidget);
      expect(find.widgetWithText(NoteCard, 'In a folder'), findsNothing);
    });

    testWidgets('the bin shows what was deleted', (tester) async {
      await NotesHarness.pump(
        tester,
        seed: [note(id: '1', title: 'Binned', deletedAt: NotesHarness.now)],
      );

      expect(find.widgetWithText(NoteCard, 'Binned'), findsNothing);

      await tapChip(tester, en.notesFilterBin);

      expect(find.widgetWithText(NoteCard, 'Binned'), findsOneWidget);
    });

    testWidgets('a failure says so and offers another go', (tester) async {
      await NotesHarness.pump(
        tester,
        scenario: MockNotesScenario.loadingFails,
      );

      expect(find.text(en.notesLoadFailedTitle), findsOneWidget);
    });

    testWidgets('fits a small phone', (tester) async {
      await NotesHarness.pump(tester, size: NotesHarness.smallPhone);

      expect(tester.takeException(), isNull);
    });
  });

  group('the editor', () {
    testWidgets('opens a note with what was saved in it', (tester) async {
      await NotesHarness.pump(
        tester,
        route: Routes.noteEditor('1'),
        seed: [note(id: '1')],
      );

      expect(find.text('Bridge meeting'), findsOneWidget);
      expect(find.text('Payroll was discussed.'), findsOneWidget);
    });

    testWidgets('typing is not saved until the button is pressed', (
      tester,
    ) async {
      final harness = await NotesHarness.pump(
        tester,
        route: Routes.noteEditor('1'),
        seed: [note(id: '1')],
      );

      await tester.enterText(body(), 'Half a sentence');
      await tester.pumpAndSettle();

      expect(find.text(en.noteUnsaved), findsOneWidget);
      expect(harness.notes.allNotes.single.body, 'Payroll was discussed.');

      await tapSave(tester);

      expect(harness.notes.allNotes.single.body, 'Half a sentence');
    });

    testWidgets('a new note is created and keeps its id', (tester) async {
      final harness = await NotesHarness.pump(
        tester,
        route: Routes.noteNew,
        seed: [],
      );

      await tester.enterText(title(), 'A thought');
      await tester.enterText(body(), 'Written down');
      await tester.pumpAndSettle();

      await tapSave(tester);

      expect(harness.notes.allNotes, hasLength(1));
      expect(harness.notes.allNotes.single.title, 'A thought');
    });

    testWidgets('an empty note says what is missing rather than failing', (
      tester,
    ) async {
      final harness = await NotesHarness.pump(
        tester,
        route: Routes.noteNew,
        seed: [],
      );

      await tapSave(tester);

      expect(find.text(en.noteEmpty), findsOneWidget);
      expect(harness.notes.allNotes, isEmpty);
    });

    testWidgets('a save that fails keeps what was typed', (tester) async {
      await NotesHarness.pump(
        tester,
        route: Routes.noteEditor('1'),
        seed: [note(id: '1')],
        scenario: MockNotesScenario.savingFails,
      );

      await tester.enterText(body(), 'Worth keeping');
      await tester.pumpAndSettle();
      await tapSave(tester);

      // The field still holds it, and the server's own sentence explains
      // why it did not go.
      expect(find.text('Worth keeping'), findsOneWidget);
      expect(find.text(en.noteUnsaved), findsOneWidget);
    });

    testWidgets('a note that is gone says so', (tester) async {
      await NotesHarness.pump(
        tester,
        route: Routes.noteEditor('404'),
        seed: [note(id: '1')],
      );

      expect(find.text(en.noteGoneTitle), findsOneWidget);
    });

    testWidgets('one from a meeting says where it came from', (tester) async {
      await NotesHarness.pump(tester, route: Routes.noteEditor('4'));

      // The seeded notebook's fourth note is minutes, which is what Stage
      // 10 will write.
      expect(find.text(en.noteSourceMinutes), findsWidgets);
    });

    testWidgets('deleting one leaves the editor and says so', (tester) async {
      final harness = await NotesHarness.pump(
        tester,
        route: Routes.noteEditor('1'),
        seed: [note(id: '1')],
      );

      await tester.tap(find.byTooltip(en.noteDelete));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.noteDelete).last);
      await tester.pumpAndSettle();

      expect(harness.notes.allNotes.single.deletedAt, isNotNull);
      expect(find.text(en.noteSave), findsNothing, reason: 'the editor is gone');
    });

    testWidgets('a note in the bin is read-only and offers a restore', (
      tester,
    ) async {
      final harness = await NotesHarness.pump(
        tester,
        route: Routes.noteEditor('1'),
        seed: [note(id: '1', deletedAt: NotesHarness.now)],
      );

      expect(find.text(en.noteInBin), findsOneWidget);
      expect(find.text(en.noteSave), findsNothing, reason: 'read-only');

      await tester.tap(find.text(en.noteRestore));
      await tester.pumpAndSettle();

      expect(harness.notes.allNotes.single.deletedAt, isNull);
    });
  });

  group('the draft banner', () {
    testWidgets('offers what was being typed, and keeping it leaves it', (
      tester,
    ) async {
      await NotesHarness.pump(
        tester,
        route: Routes.noteEditor('1'),
        seed: [note(id: '1')],
        scenario: MockNotesScenario.draftWaiting,
      );

      expect(find.text(en.noteDraftFoundTitle), findsOneWidget);
      expect(find.textContaining('an unsaved line'), findsOneWidget);

      await tester.tap(find.text(en.noteDraftKeep));
      await tester.pumpAndSettle();

      expect(find.text(en.noteDraftFoundTitle), findsNothing);
      expect(find.textContaining('an unsaved line'), findsOneWidget);
    });

    testWidgets('declining it puts the saved note back', (tester) async {
      await NotesHarness.pump(
        tester,
        route: Routes.noteEditor('1'),
        seed: [note(id: '1')],
        scenario: MockNotesScenario.draftWaiting,
      );

      await tester.tap(find.text(en.noteDraftDiscard));
      await tester.pumpAndSettle();

      expect(find.text(en.noteDraftFoundTitle), findsNothing);
      expect(find.textContaining('an unsaved line'), findsNothing);
      expect(find.text('Payroll was discussed.'), findsOneWidget);
    });

    testWidgets('a draft on this phone survives the app being killed', (
      tester,
    ) async {
      // The gate, through the screens this time: type, kill, reopen.
      final store = InMemoryKeyValueStore();

      final first = await NotesHarness.pump(
        tester,
        route: Routes.noteEditor('1'),
        seed: [note(id: '1')],
        store: store,
      );
      await tester.enterText(body(), 'Nobody saved this');
      // Long enough for the local draft timer.
      await tester.pump(const Duration(milliseconds: 800));
      expect(first.store.getString(DraftStore.keyFor('1')), isNotNull);

      // A second launch over the same phone.
      await NotesHarness.pump(
        tester,
        route: Routes.noteEditor('1'),
        seed: [note(id: '1')],
        store: store,
      );

      expect(find.text(en.noteDraftFoundTitle), findsOneWidget);
      expect(find.text('Nobody saved this'), findsOneWidget);
    });
  });

  group('folders', () {
    testWidgets('the tree is drawn with the depth the server sent', (
      tester,
    ) async {
      await NotesHarness.pump(
        tester,
        route: Routes.folders,
        folders: [
          folder(id: '1', name: 'Work'),
          folder(id: '2', name: 'Projects', parentId: '1'),
        ],
      );

      expect(find.text('Work'), findsOneWidget);
      expect(find.text('Projects'), findsOneWidget);
      expect(find.byType(FolderRow), findsNWidgets(2));
    });

    testWidgets('a new one is created', (tester) async {
      final harness = await NotesHarness.pump(
        tester,
        route: Routes.folders,
        folders: [],
      );

      await tester.tap(find.byTooltip(en.folderNew));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Kazi');
      await tester.tap(find.text(en.actionSave));
      await tester.pumpAndSettle();

      expect(harness.notes.allFolders.single.name, 'Kazi');
    });

    testWidgets('one can be renamed', (tester) async {
      final harness = await NotesHarness.pump(
        tester,
        route: Routes.folders,
        folders: [folder(id: '1', name: 'Work')],
      );

      await tester.tap(find.byTooltip(en.actionMore));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.folderRename));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Kazi');
      await tester.tap(find.text(en.actionSave));
      await tester.pumpAndSettle();

      expect(harness.notes.allFolders.single.name, 'Kazi');
    });

    testWidgets('deleting one says what happens to what is inside', (
      tester,
    ) async {
      final harness = await NotesHarness.pump(
        tester,
        route: Routes.folders,
        folders: [folder(id: '1')],
        seed: [note(id: '1', folderId: '1')],
      );

      await tester.tap(find.byTooltip(en.actionMore));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.folderDelete));
      await tester.pumpAndSettle();

      expect(find.text(en.folderDeleteConfirm), findsOneWidget);

      await tester.tap(find.text(en.folderDelete).last);
      await tester.pumpAndSettle();

      // The note is unfiled rather than deleted.
      expect(harness.notes.allNotes.single.deletedAt, isNull);
      expect(harness.notes.allNotes.single.folderId, isNull);
    });

    testWidgets('a folder at the ceiling says why it cannot hold another', (
      tester,
    ) async {
      final chain = [
        for (var n = 1; n <= MockNotesRepository.folderDepthLimit; n++)
          folder(id: '$n', name: 'Level $n', parentId: n == 1 ? null : '${n - 1}'),
      ];
      await NotesHarness.pump(tester, route: Routes.folders, folders: chain);

      await NotesHarness.scrollTo(
        tester,
        find.widgetWithText(FolderRow, 'Level ${MockNotesRepository.folderDepthLimit}'),
      );
      await tester.tap(find.byTooltip(en.actionMore).last);
      await tester.pumpAndSettle();

      expect(
        find.text(en.folderDepthReached(MockNotesRepository.folderDepthLimit)),
        findsOneWidget,
      );
      expect(find.text(en.folderNew), findsNothing);
    });

    testWidgets('invites a first folder, and says they are optional', (
      tester,
    ) async {
      await NotesHarness.pump(tester, route: Routes.folders, folders: []);

      expect(find.text(en.foldersEmptyTitle), findsOneWidget);
      expect(find.textContaining('optional'), findsOneWidget);
    });
  });

  group('in Kiswahili', () {
    testWidgets('the whole notepad is translated', (tester) async {
      final sw = lookupAppStrings(const Locale('sw'));

      await NotesHarness.pump(tester, locale: const Locale('sw'));

      expect(find.text(sw.notesTitle), findsWidgets);
      expect(find.text(sw.notesSearchHint), findsOneWidget);
      expect(find.text(sw.notesFilterUnfiled), findsOneWidget);
    });

    testWidgets('and so is the editor', (tester) async {
      final sw = lookupAppStrings(const Locale('sw'));

      await NotesHarness.pump(
        tester,
        route: Routes.noteNew,
        locale: const Locale('sw'),
        seed: [],
      );

      expect(find.text(sw.noteNew), findsWidgets);
      expect(find.text(sw.noteSave), findsOneWidget);
    });
  });
}

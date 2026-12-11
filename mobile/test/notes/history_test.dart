import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// A note's own history, on the editor.
///
/// Phase 2 Stage 36, closing risk **R79**. `GET /notes/{id}/activity/` has
/// answered since Stage 6 and nothing in the app asked it — the last of
/// the server's three activity endpoints to get a screen, after a
/// document's (Stage 4) and the account's (Stage 31).
/// Drags the editor to the bottom, where the history is.
///
/// The editor is a lazy `ListView`, so the section below the fold is not
/// built until it is scrolled to — which is also what a person does.
Future<void> reachHistory(WidgetTester tester) async {
  await tester.drag(find.byType(ListView).last, const Offset(0, -600));
  await tester.pumpAndSettle();
}

void main() {
  final en = lookupAppStrings(const Locale('en'));
  final sw = lookupAppStrings(const Locale('sw'));

  testWidgets('shows what has happened to this note', (tester) async {
    await NotesHarness.pump(tester, route: Routes.noteEditor('1'));
    await reachHistory(tester);

    // The seeded note's own history, in the app's words rather than the
    // server's English label (R78).
    expect(find.text(en.noteHistoryLabel), findsOneWidget);
    expect(find.text(en.eventNoteCreated), findsOneWidget);
    expect(find.text(en.eventNoteDocumentAttached), findsOneWidget);
  });

  testWidgets('says so when nothing has been recorded', (tester) async {
    // The note the mock seeds with no history: every row in this section
    // is something that happened, and a note somebody has only read has
    // nothing in it.
    await NotesHarness.pump(tester, route: Routes.noteEditor('3'));
    await reachHistory(tester);

    expect(find.text(en.noteHistoryNone), findsOneWidget);
  });

  testWidgets('an edit appears in it', (tester) async {
    await NotesHarness.pump(tester, route: Routes.noteEditor('2'));
    await reachHistory(tester);
    expect(find.text(en.noteHistoryNone), findsOneWidget);

    await tester.tap(find.text(en.noteSave));
    await tester.pumpAndSettle();
    await reachHistory(tester);

    expect(find.text(en.eventNoteUpdated), findsOneWidget);
  });

  testWidgets('in Kiswahili the history is in Kiswahili', (tester) async {
    // The property R78 was about: the server sends `label` in English on
    // every activity endpoint, so a screen that showed it would put an
    // English history on a Kiswahili screen.
    await NotesHarness.pump(
      tester,
      route: Routes.noteEditor('1'),
      locale: const Locale('sw'),
    );
    await reachHistory(tester);

    expect(find.text(sw.eventNoteCreated), findsOneWidget);
    expect(find.text(en.eventNoteCreated), findsNothing);
  });

  // **The section's own error state is not tested here**, and the
  // reason is the switch: *Break every read* (Stage 23) is
  // all-or-nothing, so with it on the **note** fails to load too and the
  // editor is an error screen with no history section inside it. The
  // branch is covered one layer down, where the repository can be made
  // to fail a single call —
  // `test/notes/mock_notes_repository_test.dart`'s *the read can fail,
  // like every other list*.
}

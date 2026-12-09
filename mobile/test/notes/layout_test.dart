import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/notes/data/mock_notes_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Every notepad screen, at every size and text size a phone has.
///
/// The same sweep the wallet got in Stage 5 (decision D124), and for the
/// same reason: the goldens cannot gate a Linux CI run from a Windows
/// machine, an overflow is an exception rather than a difference in
/// pixels, and a row that does not fit is what a screenshot would have
/// caught.
///
/// The editor is the screen this matters most for. It has the longest
/// labels in the app — a recovery banner with two sentences and two
/// buttons — and Kiswahili runs about a third longer than its English
/// original before any text scaling applies.
void main() {
  const sizes = <String, Size>{
    'a phone': Size(393, 851),
    'a small phone': Size(320, 568),
    'a narrow tall phone': Size(360, 780),
  };

  /// What Android's font-size setting actually offers.
  const scales = <double>[1.0, 1.3, 2.0];

  /// A notebook with every section filled, so no row is skipped for want
  /// of content.
  List<HeldNote> seeded(DateTime now) => [
    note(
      id: '1',
      title: 'Mkutano wa bajeti ya daraja la Kigamboni',
      body:
          'Tulikubaliana kwamba bajeti ya daraja itaongezwa kwa asilimia '
          'kumi, na kwamba Juma atapeleka maombi kwa ofisi ya mkoa wiki '
          'ijayo asubuhi.',
      folderId: '1',
      tags: const ['kazi', 'daraja', 'bajeti'],
      remindAt: now.add(const Duration(days: 2)),
    ),
    note(id: '2', title: '', body: '0754 123 456 — the plumber'),
  ];

  List<HeldFolder> folders() => [
    folder(id: '1', name: 'Kazi'),
    folder(id: '2', name: 'Miradi ya mwaka huu', parentId: '1'),
  ];

  for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
    for (final scale in scales) {
      group('$name at ${scale}x text', () {
        Future<void> check(WidgetTester tester, String route) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          await NotesHarness.pump(
            tester,
            route: route,
            size: size,
            seed: seeded(NotesHarness.now),
            folders: folders(),
          );

          expect(tester.takeException(), isNull, reason: route);
        }

        testWidgets('the hub', (tester) => check(tester, Routes.organize));

        testWidgets('the list', (tester) => check(tester, Routes.notes));

        testWidgets(
          'the editor',
          (tester) => check(tester, Routes.noteEditor('1')),
        );

        testWidgets('a new note', (tester) => check(tester, Routes.noteNew));

        testWidgets('the folders', (tester) => check(tester, Routes.folders));
      });
    }
  }

  group('the recovery banner, which has the longest words in the app', () {
    for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
      testWidgets('fits $name in both languages', (tester) async {
        for (final locale in [const Locale('en'), const Locale('sw')]) {
          await NotesHarness.pump(
            tester,
            route: Routes.noteEditor('1'),
            size: size,
            locale: locale,
            seed: seeded(NotesHarness.now),
            folders: folders(),
            scenario: MockNotesScenario.draftWaiting,
          );

          expect(
            tester.takeException(),
            isNull,
            reason: 'the banner in ${locale.languageCode}',
          );
        }
      });
    }
  });

  group('in Kiswahili, which runs longer', () {
    for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
      testWidgets('every screen fits $name', (tester) async {
        for (final route in [
          Routes.organize,
          Routes.notes,
          Routes.noteEditor('1'),
          Routes.folders,
        ]) {
          await NotesHarness.pump(
            tester,
            route: route,
            size: size,
            locale: const Locale('sw'),
            seed: seeded(NotesHarness.now),
            folders: folders(),
          );

          expect(tester.takeException(), isNull, reason: '$route in Kiswahili');
        }
      });
    }
  });
}

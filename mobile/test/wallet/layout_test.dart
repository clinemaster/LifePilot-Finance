import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/wallet/data/mock_wallet_repository.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_file.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_share.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Every wallet screen, at every size and text size a phone actually has.
///
/// ## Why this exists, and what it replaces
///
/// The design-system goldens (`test/golden/`) are the review artefact and
/// are deliberately **not** a CI gate: font hinting differs between machines,
/// so a PNG rendered on Windows and compared on Linux fails for reasons that
/// have nothing to do with the design. That left a gap the moment this stage
/// added screens, because the thing a screenshot catches best is exactly the
/// thing nothing else was checking — a row that does not fit.
///
/// This closes it with the half that *is* portable. An overflow is an
/// exception during layout rather than a difference in pixels, so it can be
/// asserted on any machine, and the sweep covers the two axes that cause
/// one:
///
/// - **Width.** 320pt is a Galaxy A-series in landscape-ish portrait and the
///   narrowest screen this product will meet.
/// - **Text size.** Android's font-size setting goes to 1.3 in Display size
///   and 2.0 with accessibility sizes on, and Kiswahili runs about a third
///   longer than its English original before any of that applies.
///
/// It found a real one on its first run: the share row put a state, a date
/// and an opened-count side by side, which overflowed a 393pt phone in
/// English.
void main() {
  /// A sensible phone, a narrow phone, and a tall narrow one.
  const sizes = <String, Size>{
    'a phone': Size(393, 851),
    'a small phone': Size(320, 568),
    'a narrow tall phone': Size(360, 780),
  };

  /// What Android's font-size setting actually offers.
  const scales = <double>[1.0, 1.3, 2.0];

  /// A document with every section filled, so no row is skipped for want of
  /// content: a number to mask, dates, notes, two scans with text, a live
  /// link and a trail.
  List<HeldDocument> seeded(DateTime now) {
    final held = document(
      id: '1',
      kind: 'driving_licence',
      title: 'Driving licence',
      number: '4001123456',
      authority: 'Tanzania Revenue Authority',
      expiresOn: now.add(const Duration(days: 12)),
      notes: 'Renewal booked at the Ubungo office for the 14th.',
      files: [
        scan(id: 'f1', ocrState: OcrState.done),
        scan(id: 'f2', contentType: 'application/pdf', ocrState: OcrState.failed),
      ],
      texts: {'f1': 'TANZANIA REVENUE AUTHORITY\nNo. 4001123456'},
    );

    held.shares.add(
      DocumentShare(
        id: 's1',
        state: ShareState.active,
        expiresAt: now.add(const Duration(days: 2)),
        createdAt: now,
        maxViews: 1,
        viewCount: 1,
        viewsLeft: 0,
      ),
    );

    return [held];
  }

  for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
    for (final scale in scales) {
      group('$name at ${scale}x text', () {
        Future<void> check(WidgetTester tester, String route) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          await WalletHarness.pump(
            tester,
            route: route,
            size: size,
            seed: seeded(WalletHarness.now),
          );

          // An overflow is an exception, and a screen that threw one is a
          // screen with content nobody can see.
          expect(tester.takeException(), isNull, reason: route);
        }

        testWidgets('the list', (tester) => check(tester, Routes.documents));

        testWidgets(
          'the detail screen',
          (tester) => check(tester, Routes.documentDetail('1')),
        );

        testWidgets(
          'one scan',
          (tester) => check(tester, Routes.documentFile('1', 'f1')),
        );

        // Release 2 Phase R. The caption carries a side badge, a weight and
        // a *the back has not been added yet* sentence, which is three runs
        // of words across the bottom of a 320pt screen at 2.0x text.
        testWidgets(
          'the scan viewer',
          (tester) => check(tester, Routes.documentScans('1')),
        );

        testWidgets('the form', (tester) => check(tester, Routes.documentNew));

        testWidgets(
          'the edit form',
          (tester) => check(tester, Routes.documentEdit('1')),
        );
      });
    }
  }

  group('in Kiswahili, which runs longer', () {
    for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
      testWidgets('the list and the detail screen fit $name', (tester) async {
        for (final route in [Routes.documents, Routes.documentDetail('1')]) {
          await WalletHarness.pump(
            tester,
            route: route,
            size: size,
            locale: const Locale('sw'),
            seed: seeded(WalletHarness.now),
          );

          expect(tester.takeException(), isNull, reason: '$route in Kiswahili');
        }
      });
    }
  });
}

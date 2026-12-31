import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/wallet/data/fake_document_picker.dart';
import 'package:lifepilot_finance/features/wallet/data/mock_wallet_repository.dart';
import 'package:lifepilot_finance/features/wallet/domain/document.dart';
import 'package:lifepilot_finance/features/wallet/data/fake_pdf_renderer.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_file.dart';
import 'package:lifepilot_finance/features/wallet/domain/pdf_renderer.dart';
import 'package:lifepilot_finance/features/wallet/domain/expiry.dart';
import 'package:lifepilot_finance/features/wallet/presentation/providers/upload_queue.dart';
import 'package:lifepilot_finance/features/wallet/presentation/widgets/wallet_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Which face of a document a scan is, and showing both of them.
///
/// Release 2 Phase R, the app's half. `tests/test_wallet_sides.py` holds the
/// rules themselves and `tests/test_api_documents.py` holds the endpoint;
/// what is left for this file is the three things only the app can be wrong
/// about — reading the field off the wire, asking the question at the right
/// moment, and putting the bytes on a screen.
void main() {
  final AppStrings en = lookupAppStrings(const Locale('en'));

  group('reading a side', () {
    test('front and back are the two a picker offers', () {
      expect(ScanSide.offered, [ScanSide.front, ScanSide.back]);
      expect(ScanSide.front.wire, 'front');
      expect(ScanSide.back.wire, 'back');
    });

    test('and the empty string means nobody said', () {
      // Not *missing*, not *front by default*. Every scan uploaded before
      // this column existed was uploaded by a client that was never asked.
      expect(ScanSide.fromName(''), ScanSide.unstated);
      expect(ScanSide.fromName(null), ScanSide.unstated);
      expect(ScanSide.unstated.wire, '');
      expect(ScanSide.unstated.isStated, isFalse);
    });

    test('a side this build has never heard of reads as nobody said', () {
      // A newer server is allowed to know more than this build does, and
      // the honest reading of a word it cannot translate is *no label* —
      // never a guess at which face it is.
      expect(ScanSide.fromName('sideways'), ScanSide.unstated);
    });
  });

  group('what is still missing', () {
    Document document({
      bool asksForSides = true,
      List<ScanSide> missing = const [],
    }) => Document(
      id: '1',
      kind: 'nida',
      kindLabel: 'National ID',
      title: 'National ID',
      expiryState: ExpiryState.unknown,
      fileCount: 0,
      byteSize: 0,
      asksForSides: asksForSides,
      missingSides: missing,
    );

    test('neither face reads as one sentence, not two', () {
      // Kiswahili does not join two nouns the way English does, so this is
      // a sentence of its own rather than *mbele* and *nyuma* glued
      // together by a comma somebody wrote in Dart.
      expect(
        missingSidesSentence(
          en,
          document(missing: const [ScanSide.front, ScanSide.back]),
        ),
        en.walletBothSidesMissing,
      );
    });

    test('one face names that face', () {
      expect(
        missingSidesSentence(en, document(missing: const [ScanSide.back])),
        en.walletBackMissing,
      );
      expect(
        missingSidesSentence(en, document(missing: const [ScanSide.front])),
        en.walletFrontMissing,
      );
    });

    test('and a document with nothing missing says nothing at all', () {
      expect(missingSidesSentence(en, document()), isNull);
      expect(missingSidesSentence(en, document(asksForSides: false)), isNull);
      expect(missingSidesSentence(en, null), isNull);
    });
  });

  group('the mock, which plays the server', () {
    test('an ID with nothing uploaded is missing both faces', () async {
      final wallet = MockWalletRepository(
        now: () => WalletHarness.now,
        strings: en,
        delay: Duration.zero,
        seed: [document(id: '1', kind: 'nida')],
      );

      final held = await wallet.byId('1');

      expect(held!.asksForSides, isTrue);
      expect(held.missingSides, [ScanSide.front, ScanSide.back]);
    });

    test('uploading the front leaves the back', () async {
      final wallet = MockWalletRepository(
        now: () => WalletHarness.now,
        strings: en,
        delay: Duration.zero,
        seed: [document(id: '1', kind: 'nida')],
      );

      await wallet.upload(
        '1',
        bytes: FakeDocumentPicker.aSmallJpeg(),
        contentType: 'image/jpeg',
        side: ScanSide.front,
      );

      expect((await wallet.byId('1'))!.missingSides, [ScanSide.back]);
    });

    test('unlabelled scans do not add up to a face', () async {
      // Three photographs nobody labelled are still not a front and a
      // back, which is the truth about them. `wallet/sides.missing_from`
      // says the same thing on the server.
      final wallet = MockWalletRepository(
        now: () => WalletHarness.now,
        strings: en,
        delay: Duration.zero,
        seed: [document(id: '1', kind: 'nida')],
      );

      await wallet.upload('1', bytes: FakeDocumentPicker.aSmallJpeg(), contentType: 'image/jpeg');
      await wallet.upload('1', bytes: FakeDocumentPicker.aSmallJpeg(), contentType: 'image/jpeg');

      expect((await wallet.byId('1'))!.missingSides, [
        ScanSide.front,
        ScanSide.back,
      ]);
    });

    test('and a certificate is never asked about', () async {
      // *Front or back?* has no right answer about something with pages.
      final wallet = MockWalletRepository(
        now: () => WalletHarness.now,
        strings: en,
        delay: Duration.zero,
        seed: [document(id: '1', kind: 'academic_certificate')],
      );

      await wallet.upload('1', bytes: FakeDocumentPicker.aSmallJpeg(), contentType: 'image/jpeg');
      final held = await wallet.byId('1');

      expect(held!.asksForSides, isFalse);
      expect(held.missingSides, isEmpty);
    });
  });

  group('the bytes behind a scan', () {
    test('the mock draws a card rather than shipping a photograph', () async {
      // Nothing binary is committed to this repository, and the thing a
      // reviewer needs from the viewer is not a convincing NIDA card —
      // it is a page that loads and is the right shape.
      final wallet = MockWalletRepository(
        now: () => WalletHarness.now,
        strings: en,
        delay: Duration.zero,
        seed: [
          document(id: '1', kind: 'nida', files: [scan(id: 'f1')]),
        ],
      );

      final bytes = await wallet.scanBytes('1', 'f1');

      // A PNG, by its signature rather than by its length: bytes that are
      // the wrong shape are exactly what `Image.memory` cannot report.
      expect(bytes.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
    });

    test('and refuses a scan whose bytes have not arrived', () async {
      final wallet = MockWalletRepository(
        now: () => WalletHarness.now,
        strings: en,
        delay: Duration.zero,
        seed: [
          document(
            id: '1',
            kind: 'nida',
            files: [
              DocumentFile(
                id: 'f1',
                contentType: 'image/jpeg',
                byteSize: 1,
                uploadState: FileUploadState.ticketed,
                ocrState: OcrState.none,
              ),
            ],
          ),
        ],
      );

      await expectLater(wallet.scanBytes('1', 'f1'), throwsA(isA<Exception>()));
    });
  });

  group('the viewer', () {
    testWidgets('shows a stored scan and says which face it is', (
      tester,
    ) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentScans('1'),
        seed: [
          document(
            id: '1',
            kind: 'nida',
            title: 'National ID',
            files: [scan(id: 'f1', side: ScanSide.front)],
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.byType(Image), findsOneWidget);
      expect(find.text(en.walletSideFront), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('counts the pages when there is more than one', (tester) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentScans('1'),
        seed: [
          document(
            id: '1',
            kind: 'nida',
            files: [
              scan(id: 'f1', side: ScanSide.front),
              scan(id: 'f2', side: ScanSide.back),
            ],
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.text(en.walletScanCounter(1, 2)), findsOneWidget);
    });

    testWidgets('and says nothing about counting a single one', (tester) async {
      // *1 of 1* is a number nobody needs, and a subtitle that is always
      // there is a subtitle nobody reads.
      await WalletHarness.pump(
        tester,
        route: Routes.documentScans('1'),
        seed: [
          document(id: '1', kind: 'nida', files: [scan(id: 'f1')]),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.text(en.walletScanCounter(1, 1)), findsNothing);
    });

    testWidgets('pages to the back, and the caption follows', (tester) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentScans('1'),
        seed: [
          document(
            id: '1',
            kind: 'nida',
            files: [
              scan(id: 'f1', side: ScanSide.front),
              scan(id: 'f2', side: ScanSide.back),
            ],
          ),
        ],
      );
      await tester.pumpAndSettle();

      // Three things here are deliberate, and all three are what it took to
      // make this test able to fail.
      //
      // **`runAsync` first.** `Image.memory` resolves its codec through the
      // engine, which a widget test's fake clock never advances — pump for a
      // simulated second and the image is still `unresolved` with a zero
      // size. An image with no size claims no gestures, so without this the
      // drag reaches the `PageView` whatever is in front of it.
      //
      // **Flung at the image, not at the `PageView`.** `fling` on the
      // PageView dispatches at its own render object and walks past
      // everything above it — including the `InteractiveViewer` whose pan is
      // a horizontal drag too.
      //
      // Together they reproduce the defect a real phone showed and no test
      // did: the first scan of an ID could not be swiped away from. Checked
      // by breaking `panEnabled` on purpose and watching this fail.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();

      await tester.fling(find.byType(Image), const Offset(-400, 0), 1000);
      await tester.pumpAndSettle();

      expect(find.text(en.walletSideBack), findsOneWidget);
      expect(find.text(en.walletScanCounter(2, 2)), findsOneWidget);
    });

    testWidgets('does not let panning eat the swipe that turns the page', (
      tester,
    ) async {
      // At 1x the image is `BoxFit.contain` and there is nothing to pan to,
      // so a pan at that scale is a horizontal drag taken from paging for
      // nothing; zoomed, the drag belongs to the image and paging should
      // stop. Right on its own terms — and **not** what fixed the viewer
      // that would not swipe, which was the `PageController` being replaced
      // after the first frame. See `docs/RELEASE_2_PHASE_R.md` §7: the
      // plausible diagnosis survived one rebuild and a screenshot.
      //
      // This asserts the **property** rather than driving a finger, and that
      // is not laziness. Three gesture versions were written and all three
      // passed with a defect deliberately restored: `fling` at the
      // `PageView` dispatches at its own render object; the image is
      // unresolved under the fake clock and claims nothing; and resolving it
      // with `runAsync` still hands a fast horizontal drag to the PageView.
      // A test that cannot fail is worse than no test.
      await WalletHarness.pump(
        tester,
        route: Routes.documentScans('1'),
        seed: [
          document(
            id: '1',
            kind: 'nida',
            files: [
              scan(id: 'f1', side: ScanSide.front),
              scan(id: 'f2', side: ScanSide.back),
            ],
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
            .panEnabled,
        isFalse,
      );
    });

    testWidgets('opens on the scan somebody asked for', (tester) async {
      // Tapping *Show* on the back's own row and landing on the front
      // would be the screen quietly disagreeing with the tap.
      await WalletHarness.pump(
        tester,
        route: Routes.documentScans('1', fileId: 'f2'),
        seed: [
          document(
            id: '1',
            kind: 'nida',
            files: [
              scan(id: 'f1', side: ScanSide.front),
              scan(id: 'f2', side: ScanSide.back),
            ],
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.text(en.walletSideBack), findsOneWidget);
    });

    testWidgets('tells somebody which face is still to come', (tester) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentScans('1'),
        seed: [
          document(
            id: '1',
            kind: 'nida',
            files: [scan(id: 'f1', side: ScanSide.front)],
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.text(en.walletBackMissing), findsOneWidget);
    });

    testWidgets('a document with no scans says so rather than failing', (
      tester,
    ) async {
      await WalletHarness.pump(
        tester,
        route: Routes.documentScans('1'),
        seed: [document(id: '1', kind: 'nida')],
      );
      await tester.pumpAndSettle();

      expect(find.text(en.walletNoScansTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('and a PDF is drawn rather than sent elsewhere', (
      tester,
    ) async {
      // It was not, for two phases: the app carried no renderer, so this
      // screen showed an apology and a link out. `PdfRenderer` is a seam
      // now, and what a widget test rasterises is still nothing.
      await WalletHarness.pump(
        tester,
        route: Routes.documentScans('1'),
        seed: [
          document(
            id: '1',
            kind: 'nida',
            files: [scan(id: 'f1', contentType: 'application/pdf')],
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.byType(Image), findsOneWidget);
      expect(find.text(en.walletPreviewUnavailable), findsNothing);
    });

    testWidgets('and a device with no PDF stack still gets the way out', (
      tester,
    ) async {
      // The sentence is the **fallback** now rather than the answer, and
      // this is the state it exists for: a platform that cannot draw a PDF
      // at all, where a retry would read the same answer for ever.
      await WalletHarness.pump(
        tester,
        route: Routes.documentScans('1'),
        pdf: FakePdfRenderer(blocker: PdfBlocker.unsupported),
        seed: [
          document(
            id: '1',
            kind: 'nida',
            files: [scan(id: 'f1', contentType: 'application/pdf')],
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.text(en.walletPreviewUnavailable), findsOneWidget);
      expect(find.text(en.walletOpenFile), findsOneWidget);
    });
  });

  group('asking which face, at capture', () {
    testWidgets('an ID is asked about, and the answer reaches the queue', (
      tester,
    ) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1', kind: 'nida')],
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(en.walletAddScan).last);
      await tester.pumpAndSettle();

      expect(find.text(en.walletWhichSide), findsOneWidget);

      await tester.tap(find.text(en.walletSideBack).last);
      await tester.pumpAndSettle();

      // Then the sources, as before: the question is a step in front of
      // the camera rather than a replacement for choosing one.
      await tester.tap(find.text(en.walletFromCamera).last);
      await tester.pumpAndSettle();

      final queued = harness.container.read(uploadQueueProvider);

      expect(queued, isNotEmpty);
      expect(queued.first.side, ScanSide.back);
    });

    testWidgets('and a certificate is not', (tester) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentDetail('1'),
        seed: [document(id: '1', kind: 'academic_certificate')],
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(en.walletAddScan).last);
      await tester.pumpAndSettle();

      expect(find.text(en.walletWhichSide), findsNothing);

      await tester.tap(find.text(en.walletFromCamera).last);
      await tester.pumpAndSettle();

      expect(
        harness.container.read(uploadQueueProvider).first.side,
        ScanSide.unstated,
      );
    });
  });
}

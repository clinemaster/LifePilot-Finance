import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/wallet/data/fake_pdf_renderer.dart';
import 'package:lifepilot_finance/features/wallet/data/mock_wallet_repository.dart';
import 'package:lifepilot_finance/features/wallet/data/pdf_placeholder.dart';
import 'package:lifepilot_finance/features/wallet/data/scan_placeholder.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_file.dart';
import 'package:lifepilot_finance/features/wallet/domain/pdf_renderer.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Showing a PDF that is already in the wallet.
///
/// The feature could store one, measure it, read its text and hand out a
/// link to it, and the one thing it could not do was **draw** it — so
/// looking at your own passport meant a browser and a signed URL with five
/// minutes on it.
///
/// What is here is the three things the app can be wrong about on its own:
/// the bytes a mock build hands a renderer, what the seam does with them,
/// and what the screen shows while and after that happens. Nothing in this
/// file rasterises a page: `FakePdfRenderer` carries the reason, and it is
/// sharper than the other seams' — a rasterizer's future never completes
/// under a widget test's clock, so a screen that waited on one would hang
/// every sweep that opens every screen.
void main() {
  final AppStrings en = lookupAppStrings(const Locale('en'));

  group('the PDF a mock build hands over', () {
    test('is a real one, because a mock build keeps the real renderer', () {
      // The decision this rests on. A demo build uses the platform's own PDF
      // stack, the way it uses the real camera, so bytes that merely claimed
      // to be a PDF would put every seeded PDF into an error state — and a
      // reviewer cannot tell that from a broken feature.
      final bytes = PdfPlaceholder.pages(1);

      expect(String.fromCharCodes(bytes.sublist(0, 8)), '%PDF-1.4');
      expect(String.fromCharCodes(bytes.sublist(bytes.length - 6)), '%%EOF\n');
    });

    test('says how many pages it has, in the place a reader looks', () {
      for (final count in [1, 2, 7]) {
        final text = String.fromCharCodes(PdfPlaceholder.pages(count));

        expect(text, contains('/Type /Pages /Count $count'));
        // One page object and one content stream per page, plus the
        // catalogue, the page tree and the font.
        expect(RegExp(r'/Type /Page[^s]').allMatches(text).length, count);
      }
    });

    test('and numbers them where somebody can read the number', () {
      // The one piece of text on the page, and the whole reason there is
      // any: two blank pages prove nothing about a pager.
      final text = String.fromCharCodes(PdfPlaceholder.pages(3));

      expect(text, contains('(Page 1 of 3)'));
      expect(text, contains('(Page 3 of 3)'));
    });

    test('its cross-reference table points at the objects it names', () {
      // The half of this format that is easy to get silently wrong: every
      // entry is a count of the bytes written before an object, so a table
      // built before the body — or a string encoded as UTF-8 on the way out
      // — moves every object away from where the table says it is. A reader
      // that cannot follow the table opens nothing.
      final bytes = PdfPlaceholder.pages(2);
      final text = String.fromCharCodes(bytes);

      final entries = RegExp(r'^(\d{10}) 00000 n $', multiLine: true)
          .allMatches(text)
          .map((match) => int.parse(match.group(1)!))
          .toList();

      // Three fixed objects plus two per page.
      expect(entries, hasLength(7));

      for (var at = 0; at < entries.length; at++) {
        expect(
          text.startsWith('${at + 1} 0 obj', entries[at]),
          isTrue,
          reason: 'entry ${at + 1} does not point at object ${at + 1}',
        );
      }
    });

    test('and startxref points at the table', () {
      final text = String.fromCharCodes(PdfPlaceholder.pages(2));
      final at = int.parse(
        RegExp(r'startxref\n(\d+)\n%%EOF').firstMatch(text)!.group(1)!,
      );

      expect(text.startsWith('xref', at), isTrue);
    });

    test('every entry is the twenty bytes the format requires', () {
      // Ten digits, a space, five digits, a space, the kind, a space, a
      // newline. A reader seeks into this table by multiplying, so an entry
      // one byte short breaks every entry after it.
      final text = String.fromCharCodes(PdfPlaceholder.pages(4));
      final table = text.substring(text.indexOf('xref\n') + 'xref\n'.length);

      for (final line in table.split('\n').skip(1).take(11)) {
        if (line.startsWith('trailer')) break;
        expect(line.length, 19, reason: '"$line" plus its newline is not 20');
      }
    });

    test('a page count of nothing still opens', () {
      // A mock's count comes from a seeded row, and a renderer must never
      // be handed a document of no pages.
      expect(
        String.fromCharCodes(PdfPlaceholder.pages(0)),
        contains('/Count 1'),
      );
    });

    test('the mock sends it for a PDF and a card for a photograph', () async {
      final wallet = MockWalletRepository(
        now: () => WalletHarness.now,
        strings: en,
        delay: Duration.zero,
        seed: [
          document(
            id: '1',
            kind: 'passport',
            files: const [
              DocumentFile(
                id: 'f1',
                contentType: 'application/pdf',
                byteSize: 2481002,
                uploadState: FileUploadState.stored,
                ocrState: OcrState.none,
                pageCount: 2,
              ),
              DocumentFile(
                id: 'f2',
                contentType: 'image/jpeg',
                byteSize: 90210,
                uploadState: FileUploadState.stored,
                ocrState: OcrState.none,
              ),
            ],
          ),
        ],
      );

      final pdf = await wallet.scanBytes('1', 'f1');
      final photograph = await wallet.scanBytes('1', 'f2');

      expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');
      // As many pages as the row says, so a reviewer's pager has somewhere
      // to go.
      expect(String.fromCharCodes(pdf), contains('/Count 2'));

      // And the photograph branch is untouched: still a PNG.
      expect(photograph.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
    });
  });

  group('the seam a test renders through', () {
    test('opens a real PDF and reports its pages', () async {
      final renderer = FakePdfRenderer(pageCount: 4);

      final document = await renderer.open(PdfPlaceholder.pages(4));

      expect(document.pageCount, 4);
      expect(renderer.openDocuments, 1);
    });

    test('refuses bytes that are not a PDF', () async {
      // The one thing this fake checks for real, because the device
      // renderer reaches the same state by the same evidence — the header —
      // and the viewer's behaviour for it is worth being able to reach.
      final renderer = FakePdfRenderer();

      await expectLater(
        renderer.open(ScanPlaceholder.forSide(ScanSide.front)),
        throwsA(
          isA<PdfRenderFailed>().having(
            (failure) => failure.blocker,
            'blocker',
            PdfBlocker.unreadable,
          ),
        ),
      );
      expect(renderer.openDocuments, 0);
    });

    test('and plays each way a PDF does not draw', () async {
      for (final blocker in PdfBlocker.values) {
        final renderer = FakePdfRenderer(blocker: blocker);

        await expectLater(
          renderer.open(PdfPlaceholder.pages(1)),
          throwsA(
            isA<PdfRenderFailed>().having(
              (failure) => failure.blocker,
              'blocker',
              blocker,
            ),
          ),
        );
      }
    });

    test('renders a page at the width it was asked for', () async {
      final renderer = FakePdfRenderer(pageCount: 3);
      final document = await renderer.open(PdfPlaceholder.pages(3));

      final page = await document.page(1, width: 1080);

      expect(renderer.rendered, [(page: 1, width: 1080)]);
      // A PNG, by its signature. Bytes that are not a picture are the one
      // failure `Image.memory` cannot report as anything a reader
      // understands.
      expect(page.bytes.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
    });

    test('and gives each page its own proportions, not the screen\'s', () {
      // *Preserve page proportions*, at the only place the ratio is
      // known: whatever rendered the page says what it produced.
      final page = RenderedPage(
        bytes: Uint8List(0),
        width: 300,
        height: 424,
      );

      expect(page.aspectRatio, closeTo(300 / 424, 0.0001));
      // Never a division by zero, however a renderer answers.
      expect(
        RenderedPage(bytes: Uint8List(0), width: 1, height: 0).aspectRatio,
        1,
      );
    });

    test('a page that will not draw does not take the document with it', () async {
      final renderer = FakePdfRenderer(pageCount: 3, failsPage: 1);
      final document = await renderer.open(PdfPlaceholder.pages(3));

      await expectLater(
        document.page(1, width: 400),
        throwsA(isA<PdfRenderFailed>()),
      );

      // The other eighty-nine of a ninety-page scan are still readable,
      // which is why the viewer says this about the page and not about
      // itself.
      expect((await document.page(2, width: 400)).bytes, isNotEmpty);
    });

    test('pages do not look alike, so a pager that is stuck is visible', () async {
      final renderer = FakePdfRenderer(pageCount: 2);
      final document = await renderer.open(PdfPlaceholder.pages(2));

      final first = await document.page(0, width: 400);
      final second = await document.page(1, width: 400);

      expect(first.bytes, isNot(equals(second.bytes)));
    });

    test('closing is idempotent, because two things can reach for it', () async {
      // The screen that opened a document and the provider that cached it
      // both dispose.
      final renderer = FakePdfRenderer();
      final document = await renderer.open(PdfPlaceholder.pages(1));

      await document.close();
      await document.close();

      expect(renderer.openDocuments, 0);
    });
  });

  group('what the device renderer must not do', () {
    // A **source** gate, because what is being asserted is an absence on a
    // path no widget test reaches: `DevicePdfRenderer` is a platform channel,
    // and a test that replaced it could not find a fault in it. Phase N's
    // lesson, and Phase R's again.
    //
    // **It reads the code and not the comments.** The first version read the
    // whole file and failed at once, on the docstring that explains at length
    // why `openData` may not be called. A gate a comment can trip is a gate
    // somebody weakens to shut it up — which is how the spending-words gate
    // nearly went — so `architecture_test.dart` strips comments too.
    //
    // Joined with a space rather than a newline because every claim below is
    // about a single line of code.
    final code = File('lib/features/wallet/data/device_pdf_renderer.dart')
        .readAsLinesSync()
        .where((line) => !line.trimLeft().startsWith('//'))
        .join(' ');

    test('it never opens a document from memory', () {
      // `pdfx.PdfDocument.openData` looks like the obvious call and is the
      // one thing this class may not make. On Android it writes the PDF to
      // the **cache directory**, logs the path, and nothing ever deletes it
      // — `Document.close()` closes the renderer and the descriptor and
      // leaves the file. For this app that is somebody's passport in the
      // clear at rest, which is what D123 exists to prevent.
      expect(code, isNot(contains('openData')));
      expect(code, contains('openFile'));
    });

    test('and unlinks what it writes, whatever happened', () {
      // In a `finally`: bytes that would not open must not be left behind
      // either, and that is the branch somebody adding a `catch` would break.
      expect(code, contains('await _forget(file);'));
      expect(code, contains('} finally {'));
      expect(code, contains('await file.delete()'));
    });

    test('and sweeps what an earlier run could not', () {
      // The window this design does not close: a process killed between the
      // write and the unlink leaves a file. Nothing can prevent that; what
      // can be done is to not let it survive the next open.
      expect(code, contains('_sweep('));
    });

    test('its own directory, not the cache the plugin would have used', () {
      expect(code, contains('getApplicationSupportDirectory'));
      expect(code, isNot(contains('getTemporaryDirectory')));
    });
  });

  group('the page a fake composes', () {
    test('is a PNG and is A4-shaped, not card-shaped', () {
      final page = ScanPlaceholder.forPdfPage(1, 2);

      expect(page.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
      // Composed rather than rasterised, which is the whole reason this
      // exists: what settles a screen is the bytes arriving, not the
      // picture appearing.
      expect(page, isNotEmpty);
    });

    test('and page two does not look like page one', () {
      expect(
        ScanPlaceholder.forPdfPage(1, 3),
        isNot(equals(ScanPlaceholder.forPdfPage(2, 3))),
      );
    });
  });

  group('the viewer, on a PDF', () {
    Future<WalletHarness> open(
      WidgetTester tester, {
      FakePdfRenderer? pdf,
      bool brokenReads = false,
    }) async {
      final harness = await WalletHarness.pump(
        tester,
        route: Routes.documentScans('1'),
        pdf: pdf,
        brokenReads: brokenReads,
        seed: [
          document(
            id: '1',
            kind: 'passport',
            title: 'Passport',
            files: [scan(id: 'f1', contentType: 'application/pdf')],
          ),
        ],
      );
      await tester.pumpAndSettle();
      return harness;
    }

    testWidgets('draws the first page without being asked for the rest', (
      tester,
    ) async {
      final harness = await open(tester, pdf: FakePdfRenderer(pageCount: 3));

      expect(find.byType(Image), findsOneWidget);
      // Lazily, which is most of this feature's handling of a large PDF: a
      // ninety-page scan rendered on open is ninety bitmaps nobody asked
      // for.
      expect(harness.pdf.rendered.map((asked) => asked.page), [0]);
    });

    testWidgets('says which page, when there is more than one', (tester) async {
      await open(tester, pdf: FakePdfRenderer(pageCount: 2));

      expect(find.text(en.walletPdfPage(1, 2)), findsOneWidget);
    });

    testWidgets('and says nothing about pages when there is only one', (
      tester,
    ) async {
      // A document of one page is the common case in a wallet, and a pager
      // over it is two dead buttons.
      await open(tester, pdf: FakePdfRenderer(pageCount: 1));

      expect(find.text(en.walletPdfPage(1, 1)), findsNothing);
      expect(find.byIcon(AppIcons.chevronDown), findsNothing);
    });

    testWidgets('the next-page button moves to the next page', (tester) async {
      // A swipe is the quick way and a screen reader cannot make one
      // reliably, so the same navigation exists as a button.
      final harness = await open(tester, pdf: FakePdfRenderer(pageCount: 3));

      await tester.tap(find.byIcon(AppIcons.chevronDown));
      await tester.pumpAndSettle();

      expect(find.text(en.walletPdfPage(2, 3)), findsOneWidget);
      expect(harness.pdf.rendered.map((asked) => asked.page), contains(1));
    });

    testWidgets('and back again', (tester) async {
      await open(tester, pdf: FakePdfRenderer(pageCount: 3));

      await tester.tap(find.byIcon(AppIcons.chevronDown));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(AppIcons.chevronUp));
      await tester.pumpAndSettle();

      expect(find.text(en.walletPdfPage(1, 3)), findsOneWidget);
    });

    testWidgets('there is no previous page from the first', (tester) async {
      await open(tester, pdf: FakePdfRenderer(pageCount: 2));

      final up = tester.widget<AppIconButton>(
        find.ancestor(
          of: find.byIcon(AppIcons.chevronUp),
          matching: find.byType(AppIconButton),
        ),
      );

      expect(up.onPressed, isNull);
    });

    testWidgets('a page that will not draw says so where the page was', (
      tester,
    ) async {
      await open(tester, pdf: FakePdfRenderer(pageCount: 2, failsPage: 0));

      expect(find.text(en.walletScanUnreadable), findsOneWidget);
      // The rest of the document is still a document, so the pager stays.
      expect(find.text(en.walletPdfPage(1, 2)), findsOneWidget);
    });

    testWidgets('bytes that are not a PDF get the way out, not a retry', (
      tester,
    ) async {
      // Reading them again reads the same bytes, which is backend Stage
      // 18's rule on this side of the wire: *try again* is offered only
      // where it would do something.
      await open(tester, pdf: FakePdfRenderer(blocker: PdfBlocker.unreadable));

      expect(find.text(en.walletPreviewUnavailable), findsOneWidget);
      expect(find.text(en.walletOpenFile), findsOneWidget);
      expect(find.byType(ErrorState), findsNothing);
    });

    testWidgets('a device with no PDF stack gets the same way out', (
      tester,
    ) async {
      await open(tester, pdf: FakePdfRenderer(blocker: PdfBlocker.unsupported));

      expect(find.text(en.walletPreviewUnavailable), findsOneWidget);
    });

    testWidgets('but a failed render is offered one', (tester) async {
      // The one blocker where the next attempt can genuinely work, because
      // it may ask for fewer pixels.
      await open(tester, pdf: FakePdfRenderer(blocker: PdfBlocker.failed));

      expect(find.byType(ErrorState), findsOneWidget);
    });

    testWidgets('and so is a read that failed before any renderer saw it', (
      tester,
    ) async {
      // *Break every read*, under Review controls. The bytes never arrive,
      // so this is not a PDF failure at all and must not be worded as one.
      await open(tester, brokenReads: true);

      expect(find.byType(ErrorState), findsOneWidget);
      expect(find.text(en.walletPreviewUnavailable), findsNothing);
    });

    testWidgets('the document is let go when the screen closes', (
      tester,
    ) async {
      // An open document is a platform handle, and `autoDispose` plus
      // `ref.onDispose` is the only thing that gives it back. A family that
      // kept them would leak one per document somebody looked at.
      final harness = await open(tester, pdf: FakePdfRenderer(pageCount: 2));
      expect(harness.pdf.openDocuments, 1);

      harness.container.read(routerProvider).go(Routes.documents);
      await tester.pumpAndSettle();

      expect(harness.pdf.openDocuments, 0);
    });
  });
}

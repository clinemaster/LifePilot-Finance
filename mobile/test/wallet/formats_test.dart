import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/wallet/data/fake_document_picker.dart';
import 'package:lifepilot_finance/features/wallet/data/pdf_placeholder.dart';
import 'package:lifepilot_finance/features/wallet/domain/document_picker.dart';

/// Every type the wallet takes, decoded by the thing that has to decode it.
///
/// `domain_test.dart` holds what the sniffer **names**, and
/// `tests/test_wallet_formats.py` holds the server's half and the four lists
/// being equal. What neither can answer is the question this file exists for:
/// *can this app actually draw the bytes it has agreed to accept?*
///
/// It matters for WebP specifically, because accepting the type was a
/// decision made on the server's behalf — `storage.SIGNATURES` gained an
/// entry, and nothing about that says a phone can render one. "Flutter
/// supports WebP" is a thing one reads rather than measures, and the viewer
/// hands every image to `Image.memory` without caring what it is.
///
/// ## Why these run inside `runAsync`
///
/// Because decoding is the engine's work, not a timer's. `Image.memory` does
/// **not** resolve under a widget test's clock — measured in Release 2 Phase
/// R: unresolved, `pixels: null`, zero size after a simulated second, and
/// resolving only inside `tester.runAsync`. So the codec is driven directly
/// and in real time, which is the only way to get a true answer out of it.
void main() {
  /// A real 8x5 WebP, lossless, written by Pillow and pasted byte for byte.
  ///
  /// Hand-held rather than generated, because the point of the test is that
  /// **a file a phone will meet** decodes — and a composer of my own writing
  /// would be testing the composer. Short enough to read: `RIFF`, a size, the
  /// `WEBP` form type, then a `VP8L` chunk.
  final webp = Uint8List.fromList(const [
    0x52, 0x49, 0x46, 0x46, 0x1E, 0x00, 0x00, 0x00, // RIFF, size
    0x57, 0x45, 0x42, 0x50, // WEBP
    0x56, 0x50, 0x38, 0x4C, 0x11, 0x00, 0x00, 0x00, // VP8L, size
    0x2F, 0x07, 0x00, 0x01, 0x00, 0x07, 0x50, 0xC6,
    0xE2, 0x15, 0xB4, 0xFF, 0x81, 0x88, 0xE8, 0x7F,
    0x00, 0x00,
  ]);

  group('the bytes the wallet agreed to accept', () {
    testWidgets('a WebP decodes, which is why the type could be accepted', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(webp);
        final frame = await codec.getNextFrame();

        // The dimensions Pillow was asked for. A decoder that merely did not
        // throw could have produced anything.
        expect(frame.image.width, 8);
        expect(frame.image.height, 5);

        frame.image.dispose();
        codec.dispose();
      });
    });

    testWidgets('the fake picker is a header and never a picture', (
      tester,
    ) async {
      // Measured, and it corrects what that method used to claim about
      // itself: `aSmallJpeg` is SOI, an APP0/JFIF segment and EOI — there is
      // no frame in it, so nothing can decode it.
      //
      // That is *right* for what it is for. It exists so the sniff in
      // `PickedDocument` does its real job on the way through a capture
      // test, and `MockWalletRepository` never hands these bytes to a
      // screen: `ScanPlaceholder` composes a drawable PNG for that. A fake
      // whose bytes rendered would be a second placeholder to keep working.
      await tester.runAsync(() async {
        await expectLater(
          ui.instantiateImageCodec(FakeDocumentPicker.aSmallJpeg()),
          throwsA(isA<Exception>()),
        );
      });
    });

    testWidgets('a PDF does not, which is the whole reason for the seam', (
      tester,
    ) async {
      // `Image.memory` cannot be the answer for a PDF, and this is what that
      // failure looks like: not a refusal the fetch could report, because the
      // fetch succeeded. Hence `PdfRenderer`, and hence the viewer's branch.
      await tester.runAsync(() async {
        await expectLater(
          ui.instantiateImageCodec(PdfPlaceholder.pages(1)),
          throwsA(isA<Exception>()),
        );
      });
    });
  });

  group('and the sniffer names all of them', () {
    test('by their bytes, never by a file name', () {
      // The server checks this again and is the authority; what the app's
      // copy buys is a refusal at the moment of choosing. Held equal to
      // `storage.MAX_BYTES` by `tests/test_wallet_formats.py`.
      expect(PickedDocument.sniff(webp), 'image/webp');
      expect(
        PickedDocument.sniff(FakeDocumentPicker.aSmallJpeg()),
        'image/jpeg',
      );
      expect(PickedDocument.sniff(PdfPlaceholder.pages(1)), 'application/pdf');

      // And a name it was never shown. The `.jpg` holding something else is
      // the upload this is here to catch.
      expect(PickedDocument.sniff(FakeDocumentPicker.aGif()), '');
    });

    test('every one of which the upload will carry', () {
      for (final bytes in <Uint8List>[
        webp,
        FakeDocumentPicker.aSmallJpeg(),
        PdfPlaceholder.pages(1),
      ]) {
        expect(PickedDocument.accepted, contains(PickedDocument.sniff(bytes)));
      }
    });
  });
}

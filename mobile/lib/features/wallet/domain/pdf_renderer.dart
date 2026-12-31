import 'dart:typed_data';

/// Turning a PDF in the wallet into something a screen can draw.
///
/// ## Why this is an interface
///
/// The ninth device seam, and it exists for the reason the camera and the
/// microphone do: a widget test must never reach a platform. Rendering a
/// page is `android.graphics.pdf.PdfRenderer` on one side of the wire and
/// PDFKit on the other, both of them platform channels, and a test that had
/// to rasterise a page could not run at all.
///
/// There is a second reason here that the other seams do not have, and it
/// is the sharper one. **A rasterizer's future never completes under a
/// test's clock.** `testWidgets` runs its body inside `FakeAsync`, and
/// anything finished by the engine rather than by a timer in that zone stays
/// pending for ever — measured in Release 2 Phase R, where a placeholder
/// composed with `Picture.toImage` hung nine layout sweeps with
/// `pumpAndSettle timed out` and pointed at the test rather than at itself.
/// `ScanPlaceholder` carries the full account. So the fake behind this seam
/// composes its pages in **pure Dart**, which is the only kind of bytes that
/// arrive under that clock.
///
/// ## Why it hands back bytes
///
/// The same reason `WalletRepository.scanBytes` does: one code path. A page
/// is encoded image bytes whoever produced it, so `Image.memory` is the only
/// widget the viewer needs and the PDF branch is laid out by exactly the
/// code the photograph branch is. The alternative — a renderer package's own
/// viewer widget — would be a second screen to style, a second set of
/// gestures to reconcile with the pager it sits inside, and a widget the
/// design system does not own.
abstract interface class PdfRenderer {
  /// Reads [bytes] far enough to know how many pages there are.
  ///
  /// Throws [PdfRenderFailed]. The document stays open — a page is
  /// rasterised on demand, because a ninety-page scan rendered up front is
  /// ninety bitmaps nobody asked for — so whoever opens one closes it.
  Future<RenderedPdf> open(Uint8List bytes);
}

/// A PDF that is open, and a page at a time out of it.
abstract interface class RenderedPdf {
  /// How many pages. At least one: a document with none does not open.
  int get pageCount;

  /// Page [index], zero-based, as encoded image bytes [width] pixels across.
  ///
  /// The height is the page's own, scaled — a reader must not be handed a
  /// passport stretched to the shape of a phone, which is why [RenderedPage]
  /// reports what it actually produced rather than being told.
  ///
  /// Throws [PdfRenderFailed] for a page that will not render, which is a
  /// per-page failure: one damaged page in a long document is not a reason
  /// to refuse the other eighty-nine.
  Future<RenderedPage> page(int index, {required int width});

  /// Lets the platform go. Idempotent, because the screen that opened a
  /// document and the provider that cached it can both reach for it.
  Future<void> close();
}

/// One rasterised page.
class RenderedPage {
  const RenderedPage({
    required this.bytes,
    required this.width,
    required this.height,
  });

  /// Encoded image bytes — a PNG, so a page of black text is not softened
  /// by a lossy coder in the one place somebody is reading small print.
  final Uint8List bytes;

  /// Pixels, as rendered. The ratio of the two is the page's own, and the
  /// viewer reserves a box of that shape *before* the bytes arrive so a
  /// document does not jump about as its pages come in.
  final int width;
  final int height;

  double get aspectRatio => height == 0 ? 1 : width / height;
}

/// Why a PDF could not be drawn.
///
/// Three, because each is a different sentence and a different next step —
/// the same reasoning [PickBlocker] is three rather than one boolean.
enum PdfBlocker {
  /// This platform has no PDF stack to ask. Nothing the user does changes
  /// it, so the screen offers the link out instead of a retry.
  unsupported,

  /// Bytes that are not a PDF, a PDF that will not parse, or one locked
  /// with a password. Retrying reads the same bytes again, so the screen
  /// offers the link out here too.
  unreadable,

  /// The platform was asked and failed — out of memory on a very large
  /// page, most often. The one blocker where trying again can genuinely
  /// work, because the next attempt may ask for fewer pixels.
  failed,
}

/// A PDF could not be drawn, and this is why.
class PdfRenderFailed implements Exception {
  const PdfRenderFailed(this.blocker, {this.detail = ''});

  final PdfBlocker blocker;

  /// The platform's own words, for a log rather than for a screen —
  /// `diagnostics.dart`'s rule, and the reason no screen interpolates this.
  final String detail;

  @override
  String toString() =>
      'PdfRenderFailed($blocker)${detail.isEmpty ? '' : ': $detail'}';
}

import 'dart:typed_data';

import '../domain/pdf_renderer.dart';
import 'scan_placeholder.dart';

/// A PDF stack that is never asked for.
///
/// Stands in [PdfRenderer] for tests and for a desktop build, where there is
/// no platform renderer to call. Every state above it — a document that
/// opens, one that will not, one page of ninety that fails, a platform with
/// no PDF support at all — is reachable from a widget test because of this
/// class.
///
/// ## Why the pages are composed rather than rasterised
///
/// This is the seam's whole reason for existing, and it is sharper than the
/// camera's. **A rasterizer's future never completes under a test's clock.**
/// `testWidgets` runs its body inside `FakeAsync`; `Picture.toImage` and its
/// relatives are finished by the engine rather than by a timer in that zone,
/// so a page drawn that way stays pending for ever and the screen never
/// leaves its loading state. That is not one failing test: the layout and
/// accessibility sweeps open **every** destination and wait for it to
/// settle, so a screen whose content never arrives hangs the gates that
/// review every screen, reporting `pumpAndSettle timed out` and pointing at
/// the test. Measured in Release 2 Phase R; `ScanPlaceholder` carries the
/// account.
///
/// So the pages come from [ScanPlaceholder.forPdfPage], which composes a PNG
/// byte by byte in pure Dart. What settles a screen is the bytes arriving,
/// not the picture appearing.
class FakePdfRenderer implements PdfRenderer {
  FakePdfRenderer({
    this.pageCount = 3,
    this.blocker,
    this.failsPage,
  });

  /// How many pages an opened document reports. More than one by default,
  /// because a pager with one page cannot be wrong.
  int pageCount;

  /// Set to make every open fail — the three ways a PDF does not draw, none
  /// of which a device can be put into on demand.
  PdfBlocker? blocker;

  /// Set to make one page fail while the rest render, which is the state
  /// that proves a damaged page does not take the document with it.
  int? failsPage;

  /// Which documents were opened, in order, and how wide each page was asked
  /// for. The assertion a viewer test makes: a screen must render the page
  /// somebody is looking at, at the size it is being looked at.
  final List<int> opened = [];
  final List<({int page, int width})> rendered = [];

  /// How many documents are open and not yet closed. A screen that leaves
  /// one behind leaks a platform handle in a release build, so the number is
  /// worth being able to assert on.
  int get openDocuments => _open;
  int _open = 0;

  @override
  Future<RenderedPdf> open(Uint8List bytes) async {
    opened.add(bytes.length);

    final why = blocker;
    if (why != null) throw PdfRenderFailed(why, detail: 'fake');

    // The one thing this fake checks for real, because the viewer's
    // behaviour for bytes that are not a PDF is a state worth reaching and
    // the device renderer reaches it by the same evidence: the header.
    if (!_looksLikePdf(bytes)) {
      throw const PdfRenderFailed(PdfBlocker.unreadable, detail: 'not a pdf');
    }

    _open++;
    return _FakePdf(this);
  }

  static bool _looksLikePdf(Uint8List bytes) =>
      bytes.length >= 5 &&
      bytes[0] == 0x25 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x44 &&
      bytes[3] == 0x46 &&
      bytes[4] == 0x2D;
}

class _FakePdf implements RenderedPdf {
  _FakePdf(this._renderer);

  final FakePdfRenderer _renderer;
  bool _closed = false;

  @override
  int get pageCount => _renderer.pageCount;

  @override
  Future<RenderedPage> page(int index, {required int width}) async {
    _renderer.rendered.add((page: index, width: width));

    if (_renderer.failsPage == index) {
      throw const PdfRenderFailed(PdfBlocker.failed, detail: 'fake page');
    }

    final bytes = ScanPlaceholder.forPdfPage(index + 1, pageCount);

    // The shape [ScanPlaceholder] actually composed, not the shape that was
    // asked for. A viewer that reserved a box of the wrong proportions
    // would be a viewer nobody could tell was wrong from a fake that
    // agreed with it.
    return RenderedPage(bytes: bytes, width: 300, height: 424);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _renderer._open--;
  }
}

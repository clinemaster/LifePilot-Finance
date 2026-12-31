import 'dart:async';
import 'dart:io';

// `Uint8List` and `PlatformException` both arrive through this one.
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfx/pdfx.dart' as pdfx;

import '../../../core/platform/diagnostics.dart';
import '../domain/pdf_renderer.dart';

/// The platform's own PDF stack.
///
/// ## Why `pdfx` and not a pdfium build
///
/// Because this renders through `android.graphics.pdf.PdfRenderer` and
/// PDFKit — code that is already on the phone. A pdfium package brings a
/// native library with it, fetched at build time through a hook, and buys
/// nothing a wallet needs: the documents here are a page or two of a scanned
/// card, not an annotated form somebody is filling in.
///
/// Only the rendering API is used. `pdfx` ships a viewer widget and a
/// controller too, and neither is touched: a screen in this app is built
/// from the design system, and a foreign widget inside the pager would be a
/// second set of gestures to reconcile with the one the photographs use.
///
/// ## Why this writes a file, and why it unlinks it at once
///
/// **This is the part to read before changing anything here.** `PdfRenderer`
/// takes a `ParcelFileDescriptor` over a seekable file; it cannot be handed a
/// buffer. So *something* has to put the bytes on a filesystem, and the only
/// question is what.
///
/// `pdfx.PdfDocument.openData` does it like this (`Messages.kt`):
///
/// ```kotlin
/// val tempDataFile = File(binding.applicationContext.cacheDir, "$randomFilename.pdf")
/// if (!tempDataFile.exists()) { tempDataFile.writeBytes(data) }
/// Log.d("pdf_renderer", "OpenDataDocument. Created file: " + tempDataFile.path)
/// ```
///
/// — and nothing ever deletes it. `Document.close()` closes the renderer and
/// the descriptor, and the file stays in the cache directory for the life of
/// the install, with its path in the log. For this app that is **somebody's
/// passport, in the clear, at rest**, which is exactly what D123 exists to
/// prevent: the upload queue keeps a scan's record and not its image so that
/// a killed process cannot come back holding an unencrypted copy of a NIDA
/// card.
///
/// So the bytes are written here instead, to a private directory of this
/// app's own, and the directory entry is **removed as soon as the document is
/// open**. The descriptor the platform is holding keeps the bytes reachable —
/// Android is Linux and an unlinked inode survives while a file descriptor
/// refers to it — so rendering carries on with nothing on the filesystem to
/// find. Anything an earlier run left behind is swept on the way in.
///
/// What that does **not** do is reduce the window to zero: between the write
/// and the unlink the plaintext is on disk, inside app-private storage. The
/// alternative is a renderer that rasterises from memory, which means
/// shipping pdfium. That is a real trade and it is written down rather than
/// smoothed over.
///
/// Rendered **pages** need no such care: `pdfx` writes each one to a temp
/// file and removes it when it has read the pixels (`removeTempFile`, on by
/// default).
///
/// ## One page at a time, and never two at once
///
/// `PdfPage.close`'s own documentation says it: *"the android platform does
/// not allow parallel rendering"*. A pager that renders the page somebody is
/// looking at and prefetches the next would therefore be two calls in
/// flight, so every call here queues behind the last — [_serially] is that
/// queue.
///
/// ## Why a white ground is set
///
/// `render` leaves a PNG's background **transparent** by default, and a page
/// of black text on nothing is black text on whatever is behind it — which
/// in this app's dark theme is a dark card, so a scanned document would
/// arrive as an unreadable smudge. The ground is white because that is what
/// paper is; it is not a theme colour and must not become one.
class DevicePdfRenderer implements PdfRenderer {
  /// The largest bitmap this will ask the platform for, in pixels.
  ///
  /// A ceiling rather than a guess at a device's memory, and it is the one
  /// piece of handling a *large* PDF needs beyond rendering lazily: an A0
  /// drawing at the screen's own pixel density is tens of millions of pixels
  /// and four bytes each, so the request is what has to be bounded rather
  /// than the file. 2,400 across is the number `DeviceDocumentPicker`
  /// already uses for a photographed card — about 200 dpi on A4, which is
  /// what makes small print legible — and the two are the same number by
  /// coincidence rather than by sharing, because they bound different
  /// things.
  static const int maxWidth = 2400;

  /// And the other side, for a page far taller than it is wide — a receipt,
  /// most often. Without it the height a ratio implies is unbounded.
  static const int maxHeight = 4800;

  /// Where the bytes go for the moment it takes to open them. Named, rather
  /// than the cache directory, so the sweep below can be sure what it is
  /// deleting.
  static const String folder = 'pdf-open';

  /// Everything asked of the platform, in order. See the class docstring.
  Future<void> _queue = Future<void>.value();

  int _opened = 0;

  Future<T> _serially<T>(Future<T> Function() work) {
    final result = _queue.then((_) => work());
    // The chain must not break on a failure, or one damaged page stops
    // every page after it — so the queue follows the *settled* future.
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  @override
  Future<RenderedPdf> open(Uint8List bytes) => _serially(() async {
    final File file;
    try {
      final support = await getApplicationSupportDirectory();
      final directory = Directory('${support.path}/$folder');
      await directory.create(recursive: true);
      await _sweep(directory);

      file = File('${directory.path}/${_opened++}-${DateTime.now()
          .microsecondsSinceEpoch}.pdf');
      await file.writeAsBytes(bytes, flush: true);
    } on FileSystemException catch (error) {
      // No room, or no such directory. Nothing above this can fix it, and a
      // retry may well work.
      throw PdfRenderFailed(PdfBlocker.failed, detail: '${error.osError?.errorCode}');
    }

    try {
      final document = await pdfx.PdfDocument.openFile(file.path);
      if (document.pagesCount < 1) {
        await document.close();
        throw const PdfRenderFailed(PdfBlocker.unreadable, detail: 'no pages');
      }
      return _OpenPdf(document, _serially);
    } on pdfx.PlatformNotSupportedException catch (error) {
      throw PdfRenderFailed(PdfBlocker.unsupported, detail: '$error');
    } on PlatformException catch (error) {
      // Everything the channel can say about a document it could not open:
      // bytes that are not a PDF, a damaged page tree, a password. None of
      // them is retryable, because the next attempt reads the same bytes.
      throw PdfRenderFailed(PdfBlocker.unreadable, detail: error.code);
    } finally {
      // **Whatever happened.** The descriptor, if there is one, keeps the
      // bytes; the name is what somebody reading the filesystem would have
      // found. See the class docstring.
      await _forget(file);
    }
  });

  /// Removes the directory entry, leaving any open descriptor alone.
  ///
  /// **On Windows this fails while the document is open**, because a file
  /// opened without `FILE_SHARE_DELETE` cannot be unlinked — so a desktop
  /// review build leaves the file until [_sweep] takes it on the next open,
  /// where a phone leaves nothing. Stated rather than worked around: the
  /// platforms this ships to are Android and iOS, both of which are POSIX,
  /// and a desktop build has no wallet to protect.
  static Future<void> _forget(File file) async {
    try {
      if (file.existsSync()) await file.delete();
    } on FileSystemException catch (error) {
      // A document that is open and a file that would not unlink is the one
      // outcome worth a line in a log: it is the case this class exists to
      // avoid, and nothing above it can act on it.
      noteFailure('pdf file unlink', error);
    }
  }

  /// Anything a killed process left between its write and its unlink.
  ///
  /// A minute, rather than everything, because this runs while another open
  /// could in principle be mid-write — the queue makes that impossible
  /// within one renderer and there is one of these, but a sweep that deletes
  /// the file somebody is opening is a bad way to find out otherwise.
  static Future<void> _sweep(Directory directory) async {
    final cutoff = DateTime.now().subtract(const Duration(minutes: 1));

    try {
      for (final entity in directory.listSync()) {
        if (entity is! File || !entity.path.endsWith('.pdf')) continue;
        if (entity.statSync().modified.isBefore(cutoff)) await entity.delete();
      }
    } on FileSystemException catch (error) {
      noteFailure('pdf folder sweep', error);
    }
  }
}

class _OpenPdf implements RenderedPdf {
  _OpenPdf(this._document, this._serially);

  final pdfx.PdfDocument _document;

  /// The owner's queue, so a page render and the next `open` cannot overlap
  /// either. Passed in rather than held here: there is one platform.
  final Future<T> Function<T>(Future<T> Function()) _serially;

  bool _closed = false;

  @override
  int get pageCount => _document.pagesCount;

  @override
  Future<RenderedPage> page(int index, {required int width}) =>
      _serially(() async {
        if (_closed) {
          throw const PdfRenderFailed(PdfBlocker.failed, detail: 'closed');
        }

        // `pdfx` numbers pages from one and this seam from zero, which is
        // the only place that difference is allowed to exist.
        final page = await _document.getPage(index + 1);
        try {
          // The page's own shape, never the screen's. A passport rendered to
          // a phone's aspect ratio is a passport nobody can read.
          final across = width.clamp(1, DevicePdfRenderer.maxWidth);
          final down = (across * page.height / page.width).round().clamp(
            1,
            DevicePdfRenderer.maxHeight,
          );

          final image = await page.render(
            width: across.toDouble(),
            height: down.toDouble(),
            format: pdfx.PdfPageImageFormat.png,
            // See `DevicePdfRenderer`. Paper, not a theme colour.
            backgroundColor: '#FFFFFF',
          );

          if (image == null) {
            throw const PdfRenderFailed(PdfBlocker.failed, detail: 'no image');
          }

          return RenderedPage(
            bytes: image.bytes,
            width: image.width ?? across,
            height: image.height ?? down,
          );
        } on PlatformException catch (error) {
          // A page the platform could not draw — most often because the
          // bitmap did not fit in memory, which is why this one is
          // retryable where a document that will not open is not.
          throw PdfRenderFailed(PdfBlocker.failed, detail: error.code);
        } finally {
          // Android will not open the next page until this one is let go.
          await page.close();
        }
      });

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _document.close();
    } on Object catch (error) {
      // Nothing above this can do anything about a document that would not
      // close, and failing a screen's disposal would be worse than the leak.
      noteFailure('pdf document close', error);
    }
  }
}

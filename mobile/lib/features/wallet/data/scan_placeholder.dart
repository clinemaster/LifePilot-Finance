import 'dart:typed_data';

import '../domain/document_file.dart';

/// A card-shaped PNG, composed byte by byte, for a build with no server.
///
/// Release 2 Phase R. `MockWalletRepository.scanBytes` hands this to the
/// viewer where an API build hands over what the store returned, so the
/// screen has one code path and a reviewer with no backend sees a document
/// rather than an apology.
///
/// ## Why this is not a canvas
///
/// It was. `PictureRecorder`, a `Canvas`, the document's own title and kind
/// written on it with `ParagraphBuilder`, then `toImage().toByteData(png)` —
/// twelve lines, and the obvious way to do this. It does not work, and the
/// reason is worth keeping:
///
/// **A widget test's clock never completes an engine future.** `testWidgets`
/// runs the body inside `FakeAsync`, and `Picture.toImage`, its synchronous
/// sibling's `Image.toByteData`, and `decodeImageFromPixels` are all
/// completed by the rasterizer rather than by a timer in that zone. Measured
/// rather than reasoned: a probe pumped twenty frames over a second of fake
/// time and the future was still pending, where the same call in a plain
/// `test()` returns in milliseconds.
///
/// What that costs is not one test. `test/core/screen_accessibility_test.dart`
/// and `test/wallet/layout_test.dart` open every destination and wait for it
/// to settle, so a screen whose content never arrives **hangs the gates that
/// review every screen** — the viewer failed nine layout sweeps with
/// `pumpAndSettle timed out` and told nobody why. A placeholder that cannot
/// be swept is worse than no placeholder.
///
/// What settles a screen is the **bytes arriving**, not the picture
/// appearing, and that distinction is the whole fix. `scanBytes` composed in
/// pure Dart completes under the fake clock, so the viewer leaves its
/// loading state and the sweep can measure it.
///
/// `Image.memory` still does not resolve there — measured: `unresolved`,
/// `pixels: null` and a zero size after a simulated second, and it resolves
/// only inside `tester.runAsync`. A widget test therefore lays this screen
/// out around an image with no size, which is fine for what the sweeps ask
/// and is why `scan_sides_test.dart` proves the bytes are a real PNG by
/// their signature rather than by looking at a picture.
///
/// ## What it draws, and why there are no words on it
///
/// A ground, a card, a photo block, and bars where the lines of print would
/// be — the shape of an ID at a glance and at a thumbnail's size. The front
/// and the back are laid out **differently** (the back has no photo block and
/// carries a signature strip), so paging between them visibly does something,
/// which is the behaviour the viewer exists for.
///
/// Text is deliberately absent. Composing glyphs by hand is a font renderer,
/// and the words a reviewer needs — which face this is, how big it is, which
/// face is still missing — are on the screen around the image as real
/// widgets in the reader's own language, which is where they belong and where
/// the layout sweeps and the contrast gate can see them.
abstract final class ScanPlaceholder {
  const ScanPlaceholder._();

  /// The ratio of an ID-1 card (85.6 × 54 mm), so the viewer's fit and its
  /// page indicator are reviewed against the shape a real scan arrives in.
  /// Small, because a placeholder is scaled to the screen either way and
  /// every pixel here is a byte held in memory.
  static const int width = 428;
  static const int height = 270;

  static const _ground = (0x26, 0x32, 0x38);
  static const _card = (0xEC, 0xEF, 0xF1);
  static const _block = (0xB0, 0xBE, 0xC5);
  static const _print = (0x78, 0x90, 0x9C);

  /// One card, laid out by which face it is.
  static Uint8List forSide(ScanSide side) {
    final pixels = _Canvas(width, height)..fill(_ground);

    pixels.rect(12, 12, width - 24, height - 24, _card);

    if (side == ScanSide.back) {
      // A back is a strip of small print and a signature line. No portrait,
      // which is the difference somebody paging between the two can see.
      for (var line = 0; line < 6; line++) {
        pixels.rect(36, 44 + line * 18, width - 150, 8, _print);
      }
      pixels.rect(36, height - 72, 160, 4, _print);
    } else {
      // A front, and what an unlabelled scan falls back to: a portrait
      // block, a heading and three lines beside it.
      pixels.rect(32, 60, 90, 110, _block);
      pixels.rect(140, 48, 150, 14, _print);
      for (var line = 0; line < 3; line++) {
        pixels.rect(140, 84 + line * 22, width - 190, 8, _print);
      }
    }

    return _png(pixels);
  }

  /// One page of a PDF, for the fake renderer.
  ///
  /// A4's proportions rather than a card's, so the viewer's fit and its page
  /// indicator are reviewed against the shape a rendered page actually
  /// arrives in — the same argument [width] and [height] carry for a card.
  ///
  /// The page number is drawn as that many marks down the margin rather
  /// than as digits, because composing glyphs by hand is a font renderer
  /// (the reason there are no words on a card either). It is enough for what
  /// a test and a reviewer need from it: **page two does not look like page
  /// one**, so a pager that is not moving is visible as one that is not
  /// moving.
  static Uint8List forPdfPage(int page, int of) {
    const across = 300;
    const down = 424;

    final pixels = _Canvas(across, down)..fill(_card);

    // A heading band, then print. No portrait block after the first page,
    // which is the difference somebody paging through can see at a glance.
    pixels.rect(24, 24, across - 48, 26, _block);

    if (page <= 1) {
      pixels.rect(24, 70, 80, 100, _block);
      for (var line = 0; line < 5; line++) {
        pixels.rect(118, 74 + line * 20, across - 142, 6, _print);
      }
    } else {
      for (var line = 0; line < 12; line++) {
        pixels.rect(24, 74 + line * 20, across - 48, 6, _print);
      }
    }

    // Which page this is, counted down the right margin. Capped so a
    // fifty-page document does not run off the sheet.
    for (var mark = 0; mark < page.clamp(1, 12); mark++) {
      pixels.rect(across - 18, down - 40 - mark * 12, 10, 6, _ground);
    }

    // And how many there are, as a bar along the foot whose length is the
    // fraction of the document this page is.
    pixels.rect(24, down - 22, ((across - 48) * page / of).round(), 4, _ground);

    return _png(pixels);
  }

  // --- the file format ----------------------------------------------------

  static Uint8List _png(_Canvas canvas) {
    final out = BytesBuilder(copy: false)
      ..add(const [137, 80, 78, 71, 13, 10, 26, 10]);

    final header = BytesBuilder(copy: false)
      ..add(_be32(canvas.width))
      ..add(_be32(canvas.height))
      // Eight bits a channel, colour type 2 (truecolour), no interlacing.
      ..add(const [8, 2, 0, 0, 0]);

    out
      ..add(_chunk('IHDR', header.takeBytes()))
      ..add(_chunk('IDAT', _deflated(canvas.scanlines())))
      ..add(_chunk('IEND', Uint8List(0)));

    return out.takeBytes();
  }

  /// A zlib stream of **stored** blocks — compression ratio 1:1.
  ///
  /// Deflate proper would need a Huffman coder, and `dart:io`'s `ZLibCodec`
  /// would tie a placeholder image to a platform library the web build does
  /// not have. A card of flat rectangles is about 350 kB uncompressed, held
  /// only while a screen is showing it, and only ever in a build with no
  /// server.
  static Uint8List _deflated(Uint8List data) {
    final out = BytesBuilder(copy: false)..add(const [0x78, 0x01]);

    for (var at = 0; at < data.length; at += 0xFFFF) {
      final length = at + 0xFFFF < data.length ? 0xFFFF : data.length - at;
      final last = at + length >= data.length;

      out
        ..addByte(last ? 1 : 0)
        ..add([length & 0xFF, length >> 8])
        ..add([~length & 0xFF, (~length >> 8) & 0xFF])
        ..add(Uint8List.sublistView(data, at, at + length));
    }

    return (out..add(_be32(_adler32(data)))).takeBytes();
  }

  static Uint8List _chunk(String kind, Uint8List body) {
    final named = BytesBuilder(copy: false)
      ..add(kind.codeUnits)
      ..add(body);
    final payload = named.takeBytes();

    return (BytesBuilder(copy: false)
          ..add(_be32(body.length))
          ..add(payload)
          ..add(_be32(_crc32(payload))))
        .takeBytes();
  }

  static Uint8List _be32(int value) => Uint8List.fromList([
    (value >> 24) & 0xFF,
    (value >> 16) & 0xFF,
    (value >> 8) & 0xFF,
    value & 0xFF,
  ]);

  static int _adler32(Uint8List data) {
    var a = 1;
    var b = 0;
    for (final byte in data) {
      a = (a + byte) % 65521;
      b = (b + a) % 65521;
    }
    return ((b << 16) | a) & 0xFFFFFFFF;
  }

  static final Uint32List _crcTable = () {
    final table = Uint32List(256);
    for (var i = 0; i < 256; i++) {
      var value = i;
      for (var bit = 0; bit < 8; bit++) {
        value = (value & 1) == 1 ? 0xEDB88320 ^ (value >> 1) : value >> 1;
      }
      table[i] = value;
    }
    return table;
  }();

  static int _crc32(Uint8List data) {
    var crc = 0xFFFFFFFF;
    for (final byte in data) {
      crc = _crcTable[(crc ^ byte) & 0xFF] ^ (crc >> 8);
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
}

/// Three bytes a pixel, row-major, and nothing cleverer.
class _Canvas {
  _Canvas(this.width, this.height) : _pixels = Uint8List(width * height * 3);

  final int width;
  final int height;
  final Uint8List _pixels;

  void fill((int, int, int) colour) => rect(0, 0, width, height, colour);

  void rect(int left, int top, int w, int h, (int, int, int) colour) {
    final right = (left + w).clamp(0, width);
    final bottom = (top + h).clamp(0, height);

    for (var y = top.clamp(0, height); y < bottom; y++) {
      for (var x = left.clamp(0, width); x < right; x++) {
        final at = (y * width + x) * 3;
        _pixels[at] = colour.$1;
        _pixels[at + 1] = colour.$2;
        _pixels[at + 2] = colour.$3;
      }
    }
  }

  /// Each row behind a filter byte, which for an image of flat rectangles is
  /// always zero: *this row is stored as it is*.
  Uint8List scanlines() {
    final out = Uint8List(height * (1 + width * 3));

    for (var y = 0; y < height; y++) {
      out.setRange(
        y * (1 + width * 3) + 1,
        (y + 1) * (1 + width * 3),
        Uint8List.sublistView(_pixels, y * width * 3, (y + 1) * width * 3),
      );
    }

    return out;
  }
}

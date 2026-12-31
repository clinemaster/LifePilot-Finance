import 'dart:typed_data';

/// A real PDF, written byte by byte, for a build with no server.
///
/// `MockWalletRepository.scanBytes` hands this to the viewer where an API
/// build hands over what the store returned, and the reason it is a
/// **genuine** PDF rather than a picture of one is the reason
/// `FakeDocumentPicker` hands back a genuine JPEG: a mock build keeps the
/// **real** renderer, the way it keeps the real camera, so a reviewer on a
/// phone watches the platform's own PDF stack draw a page. Bytes that only
/// looked like a PDF would make every PDF in a demo build an error state,
/// and a reviewer cannot tell that from a broken feature.
///
/// Two seeded documents are PDFs and one of them has **two** pages, which is
/// what makes paging through a document something a review build can see.
///
/// ## Why this is not a package
///
/// `pdf` would write one in a dozen lines, and it is a dependency carried
/// into every build so that a demo has something to look at. PDF's own
/// syntax is text: a handful of dictionaries, a stream of drawing
/// operators, and a table of byte offsets. The whole of it is below.
///
/// `ScanPlaceholder` is the same argument one file over, with the same
/// payoff: the bytes are composed in pure Dart, so they arrive under a
/// widget test's clock. Nothing here rasterises anything — rasterising is
/// the renderer's job, and under test that is `FakePdfRenderer`.
///
/// ## What it draws
///
/// A heading band, a block where a photograph would be, lines where print
/// would be, and — the one piece of text that matters — *Page 2 of 3*, in
/// Helvetica, which is one of the fourteen fonts every PDF reader is
/// required to have and so needs nothing embedded. The page number is what
/// makes navigation legible: two blank pages prove nothing about a pager.
abstract final class PdfPlaceholder {
  const PdfPlaceholder._();

  /// A4 in PDF points, which is the unit a `MediaBox` is in.
  static const int _width = 595;
  static const int _height = 842;

  /// A document of [pages] pages. Clamped, because a mock's page count comes
  /// from a seeded row and a renderer must never be handed nothing.
  static Uint8List pages(int pages) {
    final count = pages.clamp(1, 50);

    // Object 1 is the catalogue, 2 the page tree, 3 the font; then a page
    // and its content stream per page. Numbered rather than named, because
    // a cross-reference table is indexed by object number.
    final kids = [for (var at = 0; at < count; at++) '${4 + at * 2} 0 R'];

    final objects = <String>[
      '<< /Type /Catalog /Pages 2 0 R >>',
      '<< /Type /Pages /Count $count /Kids [${kids.join(' ')}] >>',
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
          '/Encoding /WinAnsiEncoding >>',
    ];

    for (var at = 0; at < count; at++) {
      final drawing = _drawing(at + 1, count);
      objects
        ..add(
          '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $_width $_height] '
          '/Resources << /Font << /F1 3 0 R >> >> '
          '/Contents ${5 + at * 2} 0 R >>',
        )
        // The length is the stream's own, in bytes, and every byte of a
        // drawing is ASCII — so the character count is the byte count, which
        // is the only reason it can be measured before it is written.
        ..add(
          '<< /Length ${drawing.length} >>\n'
          'stream\n'
          '$drawing\n'
          'endstream',
        );
    }

    return _assembled(objects);
  }

  /// One page's drawing operators.
  ///
  /// PDF's origin is the **bottom** left and `y` grows upwards, which is the
  /// opposite of every other coordinate system in this app — hence [_down],
  /// so each position below can be written as a distance from the top the
  /// way the rest of the app writes one.
  static String _drawing(int page, int of) {
    final out = StringBuffer()
      // The sheet. White, because paper is — and because a PNG's ground is
      // transparent until something paints it, which `DevicePdfRenderer` has
      // to say in its own way for the same reason.
      ..writeln('1 1 1 rg 0 0 $_width $_height re f')
      // A heading band.
      ..writeln('0.85 0.87 0.88 rg 40 ${_down(96)} 515 56 re f')
      ..writeln('0.15 0.19 0.22 rg')
      ..writeln('BT /F1 20 Tf 56 ${_down(78)} Td (LifePilot) Tj ET')
      // The page number, which is the whole reason there is any text here.
      ..writeln('BT /F1 13 Tf 56 ${_down(148)} Td (Page $page of $of) Tj ET')
      ..writeln('0.69 0.75 0.77 rg');

    if (page == 1) {
      // A portrait block, so the first page of a scanned document looks like
      // the front of one.
      out.writeln('40 ${_down(360)} 150 180 re f');
      for (var line = 0; line < 6; line++) {
        out.writeln('210 ${_down(210 + line * 28)} 345 10 re f');
      }
    } else {
      for (var line = 0; line < 14; line++) {
        out.writeln('40 ${_down(200 + line * 32)} 515 10 re f');
      }
    }

    return out.toString().trimRight();
  }

  /// A distance from the top of the page, in the coordinates PDF wants.
  static String _down(int from) => '${_height - from}';

  /// The objects, the cross-reference table saying where each one starts,
  /// and the trailer pointing at the table.
  ///
  /// Assembled in one place because every offset is a count of the bytes
  /// written before it: the table cannot be built until the body is, and
  /// nothing may be inserted afterwards.
  static Uint8List _assembled(List<String> objects) {
    // A comment of high bytes on the second line is the convention that
    // tells a reader the file is binary-safe. Written as escapes so this
    // source stays ASCII whatever encoding it is saved in.
    final out = StringBuffer('%PDF-1.4\n%âãÏÓ\n');

    final offsets = <int>[];
    for (var at = 0; at < objects.length; at++) {
      offsets.add(_bytes(out.toString()).length);
      out.write('${at + 1} 0 obj\n${objects[at]}\nendobj\n');
    }

    final startxref = _bytes(out.toString()).length;

    out
      ..write('xref\n')
      ..write('0 ${objects.length + 1}\n')
      // Object zero is always the head of the free list, and its entry is
      // the one carrying generation 65535.
      ..write('0000000000 65535 f \n');

    for (final offset in offsets) {
      // Exactly twenty bytes an entry, which the format requires: ten
      // digits, a space, five digits, a space, the kind, a space, a newline.
      out.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
    }

    out
      ..write('trailer\n')
      ..write('<< /Size ${objects.length + 1} /Root 1 0 R >>\n')
      ..write('startxref\n')
      ..write('$startxref\n')
      ..write('%%EOF\n');

    return _bytes(out.toString());
  }

  /// Latin-1, not UTF-8. Every character written above is below 0x100 — the
  /// binary-safe comment deliberately so — and a PDF's byte offsets are
  /// counted in bytes, so an encoder that turned one character into two
  /// would move every object away from where the table says it is.
  static Uint8List _bytes(String source) =>
      Uint8List.fromList([for (final unit in source.codeUnits) unit & 0xFF]);
}

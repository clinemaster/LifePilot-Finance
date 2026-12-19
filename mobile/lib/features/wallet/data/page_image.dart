/// A drawn page, for a build with no server.
///
/// ## Why this exists at all
///
/// The document viewer's whole purpose is showing somebody their actual
/// document. A mock build has no store and `MockWalletRepository`
/// deliberately keeps nothing — a reviewer who photographs their real NIDA
/// card in a demo must not have it written down — so there are no bytes to
/// hand back, and the one thing that screen must never show is a
/// placeholder saying the scan cannot be previewed. That placeholder *was*
/// Smart Wallet's viewer, for the whole of Phase 2.
///
/// So the mock draws a page instead. It is a plausible card rather than a
/// photograph of one, and the point is not realism: it is that zoom,
/// rotation, fit-to-screen and paging are all reviewable, and that two
/// sides of one card look different enough to tell apart while paging.
///
/// It is **mock data and lives in a mock's own file**, reached from
/// `mock_wallet_repository.dart` and from nothing else. The API repository
/// returns the bytes the store returned.
///
/// ## Why a PNG by hand
///
/// A PNG is the one raster format Flutter decodes everywhere, and encoding
/// one needs a deflate stream. Deflate's **stored** block type is
/// uncompressed data behind a five-byte header, which is a legal stream
/// that every decoder accepts — so this needs neither a compressor nor a
/// package. `FakeDocumentPicker.aSmallJpeg` already builds a real JPEG by
/// hand for the same kind of reason; this is the larger version of that
/// idea, and the arithmetic is all in [_png].
///
/// The result is about 120 KB for a 320x200 page, which is the cost of not
/// compressing and is paid only in a build that has no server.
library;

import 'dart:typed_data';

/// How wide a drawn page is, in pixels.
///
/// Small on purpose. It is held in memory uncompressed while being built,
/// and a reviewer checking that pinch-zoom works does not need a 2,400px
/// card — the zoom works on whatever it is given, and a page that is
/// *smaller* than the screen proves the fit-to-screen path as well.
const int _width = 320;

/// 1.6:1, which is roughly an ID-1 card and exactly a certificate folded in
/// half. The viewer preserves whatever ratio it is handed, so this is what
/// it has to preserve.
const int _height = 200;

/// One page of one document, drawn.
///
/// [seed] makes two documents differ, [page] makes the front and the back
/// of one card differ, and [kind] decides the band's colour so a licence
/// does not look like a passport.
Uint8List mockPageImage({
  required String seed,
  required int page,
  required String kind,
}) {
  final tint = _tintFor(kind, page);
  final noise = seed.codeUnits.fold<int>(7, (sum, unit) => (sum * 31 + unit) & 0xFF);

  // One byte per channel, row-major, and a filter byte in front of every
  // row — which is what a PNG scanline is.
  final raw = Uint8List((_width * 3 + 1) * _height);

  for (var y = 0; y < _height; y++) {
    final row = y * (_width * 3 + 1);
    raw[row] = 0; // filter: none

    for (var x = 0; x < _width; x++) {
      final at = row + 1 + x * 3;
      final colour = _pixel(x, y, tint: tint, noise: noise, page: page);
      raw[at] = colour[0];
      raw[at + 1] = colour[1];
      raw[at + 2] = colour[2];
    }
  }

  return _png(raw);
}

/// What one pixel of the drawn card is.
///
/// Deliberately plain shapes: a tinted band across the top, a portrait
/// window on the left, and lines of grey where the text of a card would be.
/// It reads as a document at a glance and as nothing in particular close
/// up, which is the honest thing for a stand-in to be.
List<int> _pixel(
  int x,
  int y, {
  required List<int> tint,
  required int noise,
  required int page,
}) {
  const margin = 10;

  // The card's edge, so the viewer's fit-to-screen has a visible boundary.
  if (x < 3 || y < 3 || x >= _width - 3 || y >= _height - 3) {
    return const [0xC8, 0xC2, 0xBA];
  }

  // The band, and the page's own marks inside it: one square per page, so
  // paging through the sides of a card is visible without reading a label.
  if (y < 46) {
    final marks = page + 1;
    for (var mark = 0; mark < marks; mark++) {
      final left = _width - margin - 14 - mark * 18;
      if (x >= left && x < left + 10 && y >= 18 && y < 28) {
        return const [0xFF, 0xFF, 0xFF];
      }
    }
    return tint;
  }

  // The portrait window.
  if (x >= margin && x < margin + 62 && y >= 58 && y < 140) {
    final inside = x >= margin + 6 && x < margin + 56 && y >= 64 && y < 134;
    return inside
        ? [0xB4 - (noise & 0x1F), 0xAE - (noise & 0x17), 0xA6]
        : const [0xDE, 0xDA, 0xD4];
  }

  // Lines of "text" to the right of it, and two longer ones below.
  const linesTop = 60;
  for (var line = 0; line < 5; line++) {
    final top = linesTop + line * 16;
    final width = line.isEven ? 170 : 128;
    if (y >= top && y < top + 8 && x >= margin + 74 && x < margin + 74 + width) {
      return line == 0 ? const [0x33, 0x33, 0x33] : const [0x8A, 0x8A, 0x8A];
    }
  }
  if (y >= 150 && y < 158 && x >= margin && x < _width - margin - 40) {
    return const [0x9A, 0x9A, 0x9A];
  }
  if (y >= 166 && y < 174 && x >= margin && x < margin + 150) {
    return const [0x9A, 0x9A, 0x9A];
  }

  // The paper.
  return const [0xFA, 0xF8, 0xF4];
}

/// The band's colour, so one kind of document does not look like another.
///
/// The back of a card is the same hue a shade darker, which is what makes
/// two pages of one document read as the same document.
List<int> _tintFor(String kind, int page) {
  final base = switch (kind) {
    'nida' => const [0x12, 0x5C, 0x2E],
    'passport' => const [0x1B, 0x3A, 0x6B],
    'driving_licence' => const [0x6B, 0x3A, 0x12],
    'nssf' => const [0x42, 0x2B, 0x6B],
    'insurance' => const [0x0E, 0x4F, 0x5C],
    _ => const [0x2B, 0x4A, 0x7A],
  };
  final shade = (page.clamp(0, 3)) * 10;

  return [
    (base[0] + shade).clamp(0, 255),
    (base[1] + shade).clamp(0, 255),
    (base[2] + shade).clamp(0, 255),
  ];
}

// ---------------------------------------------------------------- the file

const List<int> _signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

/// Wraps already-filtered scanlines in a PNG.
Uint8List _png(Uint8List raw) {
  final out = BytesBuilder(copy: false)..add(_signature);

  final header = BytesBuilder(copy: false)
    ..add(_be32(_width))
    ..add(_be32(_height))
    ..add(const [
      8, // bit depth
      2, // colour type: truecolour, no alpha
      0, // compression: deflate
      0, // filter method
      0, // not interlaced
    ]);
  out.add(_chunk('IHDR', header.takeBytes()));
  out.add(_chunk('IDAT', _zlib(raw)));
  out.add(_chunk('IEND', Uint8List(0)));

  return out.takeBytes();
}

/// A chunk: length, type, data, CRC over type and data.
Uint8List _chunk(String type, Uint8List data) {
  final name = Uint8List.fromList(type.codeUnits);
  final body = BytesBuilder(copy: false)
    ..add(name)
    ..add(data);
  final payload = body.takeBytes();

  return (BytesBuilder(copy: false)
        ..add(_be32(data.length))
        ..add(payload)
        ..add(_be32(_crc32(payload))))
      .takeBytes();
}

/// A zlib stream whose deflate blocks are all **stored**.
///
/// `0x78 0x01` is the header every decoder expects — deflate, a 32 KB
/// window, no preset dictionary, and a checksum that makes the pair a
/// multiple of 31. Each block is then a one-byte header (the final-block
/// flag plus a block type of zero), the length, its one's complement, and
/// the bytes. Legal, and about a third of a per-cent larger than the input.
Uint8List _zlib(Uint8List data) {
  const blockMax = 0xFFFF;
  final out = BytesBuilder(copy: false)..add(const [0x78, 0x01]);

  var at = 0;
  do {
    final size = (data.length - at) > blockMax ? blockMax : data.length - at;
    final isLast = at + size >= data.length;
    out
      ..addByte(isLast ? 1 : 0)
      ..addByte(size & 0xFF)
      ..addByte((size >> 8) & 0xFF)
      ..addByte((size ^ 0xFF) & 0xFF)
      ..addByte(((size >> 8) ^ 0xFF) & 0xFF)
      ..add(Uint8List.sublistView(data, at, at + size));
    at += size;
  } while (at < data.length);

  out.add(_be32(_adler32(data)));
  return out.takeBytes();
}

List<int> _be32(int value) => [
  (value >> 24) & 0xFF,
  (value >> 16) & 0xFF,
  (value >> 8) & 0xFF,
  value & 0xFF,
];

/// Built once rather than per chunk: there are three chunks and the table
/// is 256 entries.
final List<int> _crcTable = List<int>.generate(256, (index) {
  var value = index;
  for (var bit = 0; bit < 8; bit++) {
    value = (value & 1) == 1 ? 0xEDB88320 ^ (value >> 1) : value >> 1;
  }
  return value;
}, growable: false);

int _crc32(Uint8List bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc = _crcTable[(crc ^ byte) & 0xFF] ^ (crc >> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

int _adler32(Uint8List bytes) {
  var a = 1;
  var b = 0;
  for (final byte in bytes) {
    a = (a + byte) % 65521;
    b = (b + a) % 65521;
  }
  return ((b << 16) | a) & 0xFFFFFFFF;
}

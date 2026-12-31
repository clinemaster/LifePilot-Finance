import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/speech/domain/pcm.dart';

/// The adaptation between the microphone this app owns and the engine it
/// feeds, as a table of cases.
///
/// Worth testing properly because every failure here is silent: a wrong
/// scale is a quietly worse transcript, a dropped byte at a chunk
/// boundary shifts every later sample by half a frame, and neither throws.
Uint8List bytesOf(List<int> samples) {
  final out = Uint8List(samples.length * 2);
  final view = ByteData.view(out.buffer);
  for (var i = 0; i < samples.length; i++) {
    view.setInt16(i * 2, samples[i], Endian.little);
  }
  return out;
}

void main() {
  group('scaling', () {
    test('silence is zero', () {
      expect(pcm16ToFloat32(bytesOf([0, 0, 0])), [0.0, 0.0, 0.0]);
    });

    test('every representable sample lands inside [-1, 1]', () {
      // The asymmetric range is the trap: dividing by 32767 would put the
      // most negative sample at -1.000031.
      final out = pcm16ToFloat32(bytesOf([32767, -32768, 16384, -16384]));

      for (final sample in out) {
        expect(sample, greaterThanOrEqualTo(-1.0));
        expect(sample, lessThanOrEqualTo(1.0));
      }
      expect(out[1], -1.0);
      expect(out[2], closeTo(0.5, 1e-6));
      expect(out[3], closeTo(-0.5, 1e-6));
    });

    test('little-endian, because that is what the recorder produces', () {
      // 0x0100 little-endian is 1, not 256.
      final bytes = Uint8List.fromList([0x01, 0x00]);
      expect(pcm16ToFloat32(bytes).single, closeTo(1 / 32768, 1e-9));
    });

    test('an empty chunk is no samples rather than an error', () {
      expect(pcm16ToFloat32(Uint8List(0)), isEmpty);
    });

    test('an odd trailing byte is dropped rather than read past', () {
      final odd = Uint8List.fromList([...bytesOf([5]), 0x7f]);
      expect(pcm16ToFloat32(odd), hasLength(1));
    });
  });

  group('across chunk boundaries', () {
    test('a split stream produces exactly what one buffer would', () {
      final whole = bytesOf([100, -200, 300, -400, 500, -600]);
      final expected = pcm16ToFloat32(whole);

      // Split at an odd offset, so a sample straddles the boundary.
      final reader = Pcm16Reader();
      final first = reader.add(Uint8List.sublistView(whole, 0, 5));
      final second = reader.add(Uint8List.sublistView(whole, 5));

      expect([...first, ...second], expected);
    });

    test('many ragged chunks still reconstruct the stream', () {
      final whole = bytesOf(List<int>.generate(50, (i) => i * 137 - 3000));
      final expected = pcm16ToFloat32(whole);

      final reader = Pcm16Reader();
      final got = <double>[];
      var at = 0;
      // 1, 3, 7, 1, 3, 7 … byte chunks: every boundary parity occurs.
      for (final size in [1, 3, 7, 1, 3, 7, 11, 5, 9, 13, 17, 23, 29]) {
        if (at >= whole.lengthInBytes) break;
        final end = (at + size).clamp(0, whole.lengthInBytes);
        got.addAll(reader.add(Uint8List.sublistView(whole, at, end)));
        at = end;
      }
      got.addAll(reader.add(Uint8List.sublistView(whole, at)));

      expect(got, expected);
    });

    test('resetting forgets the held byte', () {
      final reader = Pcm16Reader();
      reader.add(Uint8List.fromList([0x01]));
      reader.reset();

      // Without the reset the held 0x01 would pair with this byte.
      expect(reader.add(Uint8List.fromList([0x00, 0x01])).single,
          closeTo(256 / 32768, 1e-9));
    });
  });

  test('the sample rate is one number everything agrees on', () {
    // Capture config, WAV header and feature extractor all read this. A
    // mismatch transcribes sped-up audio rather than failing.
    expect(kSampleRate, 16000);
  });
}

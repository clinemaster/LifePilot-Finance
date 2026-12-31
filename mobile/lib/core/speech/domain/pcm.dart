/// Turning the recorder's bytes into what a model eats.
///
/// `AudioRecorder.startStreaming` produces **PCM16 little-endian, 16 kHz,
/// mono** — the format the recorder already captures in, and the one
/// `RecorderController` tees into the vault as WAV. An ONNX acoustic model
/// wants **Float32 samples in [-1, 1]** at the same rate.
///
/// So this is the whole adaptation between the microphone this app already
/// owns and the engine that is fed by it, and it is a pure function for the
/// reason `LiveTranscript` is a pure value: every awkward case — an odd
/// byte count, a full-scale sample, an empty chunk — is then a table of
/// cases rather than something you need a microphone to reproduce.
library;

import 'dart:typed_data';

/// The rate everything in this product captures and recognises at.
///
/// Named once because three places have to agree: the recorder's capture
/// config, the vault's WAV header, and the model's feature extractor. A
/// mismatch does not fail — it transcribes slowed-down or sped-up audio,
/// which reads as a model that cannot hear rather than as a bug.
const int kSampleRate = 16000;

/// PCM16 little-endian bytes as Float32 samples in [-1, 1].
///
/// ## Why the odd trailing byte is dropped
///
/// A sample is two bytes, and a chunk boundary can land between them —
/// the microphone does not know about frame alignment. Dropping the
/// remainder loses at most one sample, which is 1/16000th of a second
/// and inaudible; the alternative is reading past the end of the buffer.
///
/// A caller stitching chunks should pass them in order and accept that
/// loss, which is what [Pcm16Reader] exists to avoid for anybody who
/// cares.
Float32List pcm16ToFloat32(Uint8List bytes) {
  final samples = bytes.lengthInBytes ~/ 2;
  final out = Float32List(samples);
  final view = ByteData.view(bytes.buffer, bytes.offsetInBytes, samples * 2);

  for (var i = 0; i < samples; i++) {
    // Divided by 32768 rather than 32767: the signed 16-bit range is
    // asymmetric (-32768..32767), and dividing by the larger magnitude is
    // what keeps every representable sample inside [-1, 1]. Using 32767
    // puts the most negative sample at -1.000031, which some feature
    // extractors clamp and others do not — a difference that shows up as
    // a quietly worse transcript on loud audio.
    out[i] = view.getInt16(i * 2, Endian.little) / 32768.0;
  }

  return out;
}

/// Converts a run of chunks without losing a sample at the boundaries.
///
/// Keeps the odd trailing byte and puts it at the front of the next
/// chunk, so a stream split at any point produces exactly the samples a
/// single buffer would have. The microphone emits chunks at whatever size
/// the platform chooses, and nothing guarantees they are even.
class Pcm16Reader {
  int? _carry;

  /// The samples in [chunk], including the byte held over from last time.
  Float32List add(Uint8List chunk) {
    final carried = _carry;

    if (carried == null) {
      _carry = chunk.lengthInBytes.isOdd ? chunk.last : null;
      return pcm16ToFloat32(
        chunk.lengthInBytes.isOdd
            ? Uint8List.sublistView(chunk, 0, chunk.lengthInBytes - 1)
            : chunk,
      );
    }

    final joined = Uint8List(chunk.lengthInBytes + 1)
      ..[0] = carried
      ..setRange(1, chunk.lengthInBytes + 1, chunk);

    _carry = joined.lengthInBytes.isOdd ? joined.last : null;

    return pcm16ToFloat32(
      joined.lengthInBytes.isOdd
          ? Uint8List.sublistView(joined, 0, joined.lengthInBytes - 1)
          : joined,
    );
  }

  /// Forget anything held over. What stopping does.
  void reset() => _carry = null;
}

/// Which models this app knows how to fetch, and what they cost.
///
/// ## One list, read by four things
///
/// The offer that states the size, the installer that fetches, the check
/// that a file arrived whole, and the fake that stands in for the network
/// all read this. A second copy of a filename or a byte count is how a
/// download succeeds and the engine then cannot find what it asked for.
///
/// ## The figures are measured, and dated
///
/// Read from the publisher's own file listing on **2026-12-30**. They are
/// a measurement with a date on it, like the test counts in `CLAUDE.md`,
/// and they go stale when the publisher re-uploads: the encoder is the
/// one worth re-checking, because it is 98% of the download. A wrong
/// figure here is not cosmetic — it is what [DownloadBlocker.truncated]
/// fires on, so a stale number makes every download fail rather than
/// quietly mis-reporting a percentage.
library;

import 'model_download.dart';

/// The English streaming Zipformer, int8.
///
/// **Apache-2.0**, which is why it is the one that ships. Chosen as the
/// `chunk-16-left-128` variant: 128 frames of left context is the more
/// accurate of the two published, and the difference in size between them
/// is nothing — both encoders are 67.79 MB.
///
/// Kiswahili is deliberately absent. The only published streaming model
/// for this engine is 650 MB and wants roughly its own size in RAM, which
/// a mid-range phone in the launch market has not got. The owner's
/// decision on 2026-12-30 was to ship English and leave Kiswahili to the
/// platform recogniser for dictation and to after-the-fact transcription
/// for meetings, rather than ship a model nobody had run on a real phone.
class SpeechModelCatalogue {
  const SpeechModelCatalogue._();

  static const String _base =
      'https://huggingface.co/csukuangfj/'
      'sherpa-onnx-streaming-zipformer-en-2023-06-26/resolve/main';

  static const String _stem = 'epoch-99-avg-1-chunk-16-left-128';

  /// The four files, in the order they are fetched.
  ///
  /// Smallest first, deliberately. The 68 MB encoder is last, so a device
  /// that is going to fail — no room, no network, a refused URL — fails
  /// in the first second rather than after somebody has spent five
  /// minutes of their data on it.
  static const List<ModelFile> englishStreaming = [
    ModelFile(
      name: 'tokens.txt',
      url: '$_base/tokens.txt',
      bytes: 4989,
    ),
    ModelFile(
      name: 'joiner.int8.onnx',
      url: '$_base/joiner-$_stem.int8.onnx',
      bytes: 262562,
    ),
    ModelFile(
      name: 'decoder.int8.onnx',
      url: '$_base/decoder-$_stem.int8.onnx',
      bytes: 1309533,
    ),
    ModelFile(
      name: 'encoder.int8.onnx',
      url: '$_base/encoder-$_stem.int8.onnx',
      bytes: 71077657,
    ),
  ];

  /// What the offer says before anybody agrees to it.
  static int get englishBytes =>
      englishStreaming.fold(0, (sum, file) => sum + file.bytes);
}

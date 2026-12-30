import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Where an embedded model's four files live.
///
/// Absolute paths, because sherpa-onnx takes filenames and opens them
/// natively — a Flutter asset key would mean nothing to it.
class SpeechModelFiles {
  const SpeechModelFiles({
    required this.encoder,
    required this.decoder,
    required this.joiner,
    required this.tokens,
  });

  final String encoder;
  final String decoder;
  final String joiner;
  final String tokens;

  List<String> get all => [encoder, decoder, joiner, tokens];
}

/// What models this device has, and where.
///
/// ## Why nothing is bundled
///
/// The English streaming model is **69.3 MB** and the only published
/// Kiswahili one is **650 MB**, both read from the publisher's own file
/// listing on 2026-12-30 rather than estimated. The release APK is 68.5 MB today, so
/// bundling either would multiply it; Play's base-APK ceiling is 200 MB
/// and a sideloaded 700 MB APK is not a thing anybody installs over
/// mobile data in Dar es Salaam.
///
/// So a model is **downloaded once, on purpose, by somebody who was told
/// the size**. §4 of the directive asks for exactly that — *do not
/// download large models automatically without assessing storage,
/// licensing, device compatibility, and distribution implications* — and
/// the assessment is why there is no automatic fetch anywhere in this
/// class.
///
/// ## This finds; [SpeechModelInstaller] fetches
///
/// The split is deliberate. Asking *is it here* happens on every
/// recorder open and must be cheap and synchronous-ish; fetching happens
/// once and needs progress, cancel and staging. A device that has
/// declined the download answers null here for ever, and the recorder
/// keeps the audio and transcribes afterwards — so that path is the
/// ordinary one rather than an edge case.
class SpeechModelStore {
  const SpeechModelStore();

  /// The folder holding every model, under the app's private support
  /// directory.
  ///
  /// Private rather than external storage, and outside any backup: a
  /// model is large, re-downloadable, and nobody's data — backing it up
  /// would cost somebody their quota for bytes a publisher already has.
  static const String folder = 'speech-models';

  /// The English streaming model's folder name.
  ///
  /// Versioned in the name rather than in a metadata file, so a newer
  /// model downloads beside the old one and a half-written folder can
  /// never be mistaken for a complete one.
  static const String englishFolder = 'en-streaming-zipformer-v1';

  /// Where the files are, or **null** when this device does not have
  /// them.
  ///
  /// Checks every file rather than the folder, because an interrupted
  /// download leaves a folder with some of them — and sherpa-onnx's
  /// failure mode for a missing file is a native crash rather than an
  /// exception Dart can catch.
  Future<SpeechModelFiles?> englishStreaming() async {
    final base = await root();
    if (base == null) return null;

    final at = Directory('${base.path}/$folder/$englishFolder');
    if (!at.existsSync()) return null;

    final files = SpeechModelFiles(
      encoder: '${at.path}/encoder.int8.onnx',
      decoder: '${at.path}/decoder.int8.onnx',
      joiner: '${at.path}/joiner.int8.onnx',
      tokens: '${at.path}/tokens.txt',
    );

    for (final path in files.all) {
      if (!File(path).existsSync()) return null;
    }

    return files;
  }

  /// The app's private support directory, or null where there is none.
  ///
  /// Public because the installer stages inside it and the store reads
  /// from it, and a second copy of *where models live* is exactly the
  /// drift this class exists to prevent.
  Future<Directory?> root() async {
    try {
      return await getApplicationSupportDirectory();
    } on Object {
      // No such directory on a desktop review build, or a platform with
      // no plugin behind it. Reported as *no model* rather than as an
      // error, which is a state every caller already handles.
      return null;
    }
  }
}

import 'dart:io';
import 'dart:typed_data';

import '../domain/model_catalogue.dart';
import '../domain/model_download.dart';

/// A downloader that reaches no network.
///
/// What a widget test gets, and what a review build gets. Left unfaked a
/// test pulls **69 MB** over somebody's connection, which is why
/// `test/core/seam_coverage_test.dart` fails the build on a harness that
/// boots the app without it.
///
/// It writes **real files of the real sizes**, in chunks, so the thing
/// being tested is the staging, the size check and the progress
/// arithmetic rather than a stub that returns instantly. A fake that
/// wrote nothing would make every one of those pass over code that never
/// ran.
class FakeModelDownloader implements ModelDownloader {
  FakeModelDownloader({
    this.failWith,
    this.shortBy = 0,
    this.chunk = 1 << 16,
    List<ModelFile>? catalogue,
  }) : catalogue = catalogue ?? SpeechModelCatalogue.englishStreaming;

  /// The sizes to write, read from the **same list the installer checks
  /// against**.
  ///
  /// Taken as a parameter rather than looked up from the filename, which
  /// is what the first version did: a fake guessing sizes from a URL is a
  /// second source of truth, and the test it makes pass is a test of the
  /// guess. A test wanting small files passes a small catalogue, and both
  /// halves then read it.
  final List<ModelFile> catalogue;

  /// Refuse instead of writing. For the states a working network never
  /// produces.
  final DownloadBlocker? failWith;

  /// Write this many bytes fewer than promised.
  ///
  /// The truncation case, which matters more than it looks: a short model
  /// crashes sherpa-onnx natively rather than throwing, so the check that
  /// catches it is the only thing standing between a dropped connection
  /// and a crash loop.
  final int shortBy;

  /// How much to write per progress report.
  final int chunk;

  /// Every URL asked for, in order. A test asserting the four files were
  /// fetched reads this.
  final List<String> asked = [];

  @override
  Future<void> fetch({
    required String url,
    required File into,
    required void Function(int received) onProgress,
    required bool Function() isCancelled,
  }) async {
    asked.add(url);

    final blocker = failWith;
    if (blocker != null) {
      throw ModelDownloadFailed(blocker, detail: 'fake');
    }

    final wanted = _sizeFor(url) - shortBy;

    await into.parent.create(recursive: true);
    final sink = into.openWrite();
    var written = 0;

    try {
      while (written < wanted) {
        if (isCancelled()) {
          throw const ModelDownloadFailed(
            DownloadBlocker.unreachable,
            detail: 'cancelled',
          );
        }

        final size = (wanted - written) < chunk ? wanted - written : chunk;
        sink.add(Uint8List(size));
        written += size;
        onProgress(written);

        // Yields, so a test can cancel part way and a progress listener
        // sees more than one value.
        await Future<void>.delayed(Duration.zero);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }

  /// What the catalogue says this URL should be.
  ///
  /// Zero for a URL nobody asked for, which writes an empty file and
  /// fails the installer's size check — the right answer for a fetch the
  /// catalogue does not describe.
  int _sizeFor(String url) {
    for (final file in catalogue) {
      if (file.url == url) return file.bytes;
    }
    return 0;
  }
}

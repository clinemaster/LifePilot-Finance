import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/speech/data/fake_model_downloader.dart';
import 'package:lifepilot_finance/core/speech/data/speech_model_installer.dart';
import 'package:lifepilot_finance/core/speech/data/speech_model_store.dart';
import 'package:lifepilot_finance/core/speech/domain/model_catalogue.dart';
import 'package:lifepilot_finance/core/speech/domain/model_download.dart';

/// A store rooted in a temporary folder, so the installer can be driven
/// for real without a device.
///
/// The filesystem half is deliberately **not** faked: staging, renaming
/// over an existing folder and cleaning up a part-download are exactly
/// what this class exists to get right, and a fake filesystem would test
/// the fake. Only the network is stood in for.
class TempStore extends SpeechModelStore {
  const TempStore(this.at);

  final Directory at;

  @override
  Future<Directory?> root() async => at;
}

/// Small stand-ins for the real four. Both halves read this list, so the
/// promised and arrived sizes cannot drift apart in the fixture the way
/// they could if the fake guessed.
const List<ModelFile> tiny = [
  ModelFile(name: 'tokens.txt', url: 'https://x/tokens.txt', bytes: 512),
  ModelFile(name: 'joiner.int8.onnx', url: 'https://x/joiner', bytes: 4096),
  ModelFile(name: 'decoder.int8.onnx', url: 'https://x/decoder', bytes: 8192),
  ModelFile(name: 'encoder.int8.onnx', url: 'https://x/encoder', bytes: 65536),
];

void main() {
  late Directory temp;
  late TempStore store;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('lifepilot-models');
    store = TempStore(temp);
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  Directory installed() => Directory(
    '${temp.path}/${SpeechModelStore.folder}/${SpeechModelStore.englishFolder}',
  );

  group('a download that works', () {
    test('installs every file and the store then finds them', () async {
      final installer = SpeechModelInstaller(
        downloader: FakeModelDownloader(catalogue: tiny),
        store: store,
        catalogue: tiny,
      );

      final state = await installer.install(onProgress: (_) {});

      expect(state.phase, DownloadPhase.ready);
      expect(installed().existsSync(), isTrue);

      final found = await store.englishStreaming();
      expect(found, isNotNull);
      for (final path in found!.all) {
        expect(File(path).existsSync(), isTrue, reason: path);
      }
    });

    test('fetches the smallest file first', () async {
      // So a device that is going to fail does so in the first second,
      // rather than after somebody has spent minutes of their data.
      final downloader = FakeModelDownloader(catalogue: tiny);
      final installer = SpeechModelInstaller(
        downloader: downloader,
        store: store,
        catalogue: tiny,
      );

      await installer.install(onProgress: (_) {});

      expect(downloader.asked.first, contains('tokens'));
      expect(downloader.asked.last, contains('encoder'));
    });

    test('progress only moves forward and ends at the total', () async {
      final installer = SpeechModelInstaller(
        downloader: FakeModelDownloader(catalogue: tiny, chunk: 1024),
        store: store,
        catalogue: tiny,
      );

      final seen = <int>[];
      final state = await installer.install(
        onProgress: (one) => seen.add(one.received),
      );

      expect(seen, isNotEmpty);
      for (var i = 1; i < seen.length; i++) {
        // The only drop allowed is the reset to zero on a failure, and
        // this one succeeded.
        expect(seen[i], greaterThanOrEqualTo(seen[i - 1]));
      }
      expect(state.received, state.total);
      expect(state.progress, 1.0);
    });

    test('replaces a model that was already there', () async {
      final installer = SpeechModelInstaller(
        downloader: FakeModelDownloader(catalogue: tiny),
        store: store,
        catalogue: tiny,
      );

      await installer.install(onProgress: (_) {});
      // A stale file that the second install must not leave behind.
      File('${installed().path}/leftover.txt').writeAsStringSync('old');

      await installer.install(onProgress: (_) {});

      expect(File('${installed().path}/leftover.txt').existsSync(), isFalse);
      expect(await store.englishStreaming(), isNotNull);
    });
  });

  group('a download that does not', () {
    test('a short file is refused and nothing is installed', () async {
      // The case that matters most: sherpa-onnx crashes the process on a
      // truncated model rather than throwing, so this check is the only
      // thing between a dropped connection and a crash loop.
      final installer = SpeechModelInstaller(
        downloader: FakeModelDownloader(catalogue: tiny, shortBy: 10),
        store: store,
        catalogue: tiny,
      );

      final state = await installer.install(onProgress: (_) {});

      expect(state.phase, DownloadPhase.failed);
      expect(state.blocker, DownloadBlocker.truncated);
      expect(installed().existsSync(), isFalse);
      expect(await store.englishStreaming(), isNull);
    });

    test('a network failure leaves nothing behind', () async {
      final installer = SpeechModelInstaller(
        downloader: FakeModelDownloader(
          catalogue: tiny,
          failWith: DownloadBlocker.unreachable,
        ),
        store: store,
        catalogue: tiny,
      );

      final state = await installer.install(onProgress: (_) {});

      expect(state.phase, DownloadPhase.failed);
      expect(state.blocker.mayBeRetried, isTrue);
      expect(installed().existsSync(), isFalse);

      // No staging folder either — 60 MB of a dead download is the kind
      // of thing nobody ever finds.
      final root = Directory('${temp.path}/${SpeechModelStore.folder}');
      if (root.existsSync()) {
        expect(
          root.listSync().where((e) => e.path.contains('.staging')),
          isEmpty,
        );
      }
    });

    test('cancelling stops it and cleans up', () async {
      final installer = SpeechModelInstaller(
        downloader: FakeModelDownloader(catalogue: tiny, chunk: 256),
        store: store,
        catalogue: tiny,
      );

      ModelDownloadState? last;
      final running = installer.install(onProgress: (one) {
        last = one;
        if (one.phase == DownloadPhase.downloading && one.received > 512) {
          installer.cancel();
        }
      });

      final state = await running;

      expect(state.phase, DownloadPhase.cancelled);
      expect(installed().existsSync(), isFalse);
      expect(last, isNotNull);
    });

    test('a store with nowhere to write fails rather than throwing',
        () async {
      final installer = SpeechModelInstaller(
        downloader: FakeModelDownloader(catalogue: tiny),
        store: const _NoRoot(),
        catalogue: tiny,
      );

      final state = await installer.install(onProgress: (_) {});

      expect(state.phase, DownloadPhase.failed);
      expect(state.blocker, DownloadBlocker.cannotWrite);
    });
  });

  group('the catalogue', () {
    test('states a total before anything is fetched', () {
      // What the offer shows. Four files, and the encoder is nearly all
      // of it.
      expect(SpeechModelCatalogue.englishBytes, greaterThan(60 * 1024 * 1024));
      expect(SpeechModelCatalogue.englishBytes, lessThan(80 * 1024 * 1024));
    });

    test('every file has a name, a url and a size', () {
      for (final file in SpeechModelCatalogue.englishStreaming) {
        expect(file.name, isNotEmpty);
        expect(file.url, startsWith('https://'));
        expect(file.bytes, greaterThan(0));
      }
    });

    test('the names are what the store looks for', () {
      // The drift this guards: a download that succeeds and an engine
      // that then cannot find what it asked for.
      final names =
          SpeechModelCatalogue.englishStreaming.map((f) => f.name).toSet();

      expect(names, {
        'tokens.txt',
        'joiner.int8.onnx',
        'decoder.int8.onnx',
        'encoder.int8.onnx',
      });
    });
  });
}

class _NoRoot extends SpeechModelStore {
  const _NoRoot();

  @override
  Future<Directory?> root() async => null;
}

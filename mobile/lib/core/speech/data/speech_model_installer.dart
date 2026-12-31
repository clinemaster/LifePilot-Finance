import 'dart:io';

import '../../platform/diagnostics.dart';
import '../domain/model_catalogue.dart';
import '../domain/model_download.dart';
import 'speech_model_store.dart';

/// Fetching a model and putting it where the engine will find it.
///
/// ## The staging rule, which is the whole class
///
/// Files are downloaded into a **temporary folder** and the folder is
/// moved into place only once every one of them has arrived at exactly
/// the promised size. Nothing half-finished is ever at the path
/// [SpeechModelStore] looks in.
///
/// That is not tidiness. sherpa-onnx opens these files natively, and its
/// failure mode for a truncated or missing one is a **crash of the
/// process** rather than an exception Dart can catch — so a dropped
/// connection during the 68 MB encoder would otherwise turn into an app
/// that dies every time somebody opens the recorder, with nothing in the
/// logs pointing at a download. `rotate_field_keys` learned the same
/// lesson about a staging file and a half-written artefact.
///
/// ## Why a size check and not a checksum
///
/// A checksum is better and needs a figure the publisher does not list
/// per file. The size is listed, it is what [ModelFile.bytes] carries,
/// and it catches the failure that actually happens — a connection that
/// stopped early. It does not catch corruption, and that is written down
/// rather than papered over.
class SpeechModelInstaller {
  SpeechModelInstaller({
    required this.downloader,
    this.store = const SpeechModelStore(),
    List<ModelFile>? catalogue,
  }) : _catalogue = catalogue ?? SpeechModelCatalogue.englishStreaming;

  final ModelDownloader downloader;
  final SpeechModelStore store;
  final List<ModelFile> _catalogue;

  bool _cancelled = false;

  /// How much room the whole thing needs.
  ///
  /// The model **plus the staging copy**, because for a moment both
  /// exist: the files are written to a temporary folder and then moved.
  /// On the same filesystem a move is a rename and costs nothing, but a
  /// device that cannot hold one copy certainly cannot hold the download,
  /// so the figure doubles rather than guessing about filesystems.
  int get bytesNeeded =>
      _catalogue.fold(0, (sum, file) => sum + file.bytes) * 2;

  /// Stop. The partial download is cleaned up by [install]'s own exit.
  void cancel() => _cancelled = true;

  /// Fetches every file and installs them, reporting as it goes.
  ///
  /// [onProgress] is called with the total bytes received across all
  /// files and which file is moving, so one bar can cover four files
  /// without looking stuck during the big one.
  Future<ModelDownloadState> install({
    required void Function(ModelDownloadState state) onProgress,
  }) async {
    _cancelled = false;

    final total = _catalogue.fold<int>(0, (sum, file) => sum + file.bytes);
    var state = ModelDownloadState(
      phase: DownloadPhase.checking,
      total: total,
      fileCount: _catalogue.length,
    );
    onProgress(state);

    final root = await store.root();
    if (root == null) {
      return _failed(state, DownloadBlocker.cannotWrite, onProgress);
    }

    if (!await _hasRoom(root)) {
      return _failed(state, DownloadBlocker.noRoom, onProgress);
    }

    final staging = Directory(
      '${root.path}/${SpeechModelStore.folder}/.staging-'
      '${DateTime.now().millisecondsSinceEpoch}',
    );
    final destination = Directory(
      '${root.path}/${SpeechModelStore.folder}/'
      '${SpeechModelStore.englishFolder}',
    );

    try {
      await staging.create(recursive: true);

      var done = 0;

      for (var i = 0; i < _catalogue.length; i++) {
        final file = _catalogue[i];
        final into = File('${staging.path}/${file.name}');

        state = state.copyWith(
          phase: DownloadPhase.downloading,
          fileIndex: i + 1,
          received: done,
        );
        onProgress(state);

        await downloader.fetch(
          url: file.url,
          into: into,
          onProgress: (received) {
            state = state.copyWith(received: done + received);
            onProgress(state);
          },
          isCancelled: () => _cancelled,
        );

        // Promised against arrived. A short file must never reach the
        // folder the engine reads.
        final arrived = await into.length();
        if (arrived != file.bytes) {
          noteFailure('model file arrived the wrong size ', file.name);
          return await _failed(state, DownloadBlocker.truncated, onProgress,
              staging: staging);
        }

        done += file.bytes;
      }

      state = state.copyWith(
        phase: DownloadPhase.installing,
        received: total,
      );
      onProgress(state);

      // The old folder goes first. A rename onto an existing directory
      // is refused on Windows and merges on POSIX, and neither is what
      // *replace this model* means.
      if (destination.existsSync()) {
        await destination.delete(recursive: true);
      }
      await destination.parent.create(recursive: true);
      await staging.rename(destination.path);

      state = state.copyWith(phase: DownloadPhase.ready);
      onProgress(state);
      return state;
    } on ModelDownloadFailed catch (failure) {
      noteFailure('model download stopped ', failure.blocker);
      return _failed(
        state,
        failure.blocker,
        onProgress,
        staging: staging,
        cancelled: _cancelled,
      );
    } on FileSystemException catch (error) {
      noteFailure('model could not be written ', error);
      return _failed(state, DownloadBlocker.cannotWrite, onProgress,
          staging: staging);
    }
  }

  Future<ModelDownloadState> _failed(
    ModelDownloadState state,
    DownloadBlocker blocker,
    void Function(ModelDownloadState state) onProgress, {
    Directory? staging,
    bool cancelled = false,
  }) async {
    // Whatever arrived is removed. Leaving 60 MB of a dead download on
    // somebody's phone is the kind of thing nobody ever finds.
    if (staging != null && staging.existsSync()) {
      try {
        await staging.delete(recursive: true);
      } on FileSystemException catch (error) {
        noteFailure('a part-downloaded model could not be cleared ', error);
      }
    }

    final next = state.copyWith(
      phase: cancelled ? DownloadPhase.cancelled : DownloadPhase.failed,
      blocker: cancelled ? DownloadBlocker.none : blocker,
      received: 0,
    );
    onProgress(next);
    return next;
  }

  /// Whether the filesystem says there is room.
  ///
  /// Dart cannot ask, so this writes nothing and trusts the platform's
  /// own answer where there is one. On a platform that will not say, the
  /// honest answer is **yes** and the failure arrives later as
  /// [DownloadBlocker.cannotWrite] — refusing a download because the
  /// free-space API is missing would deny the feature to every device
  /// that cannot be asked.
  Future<bool> _hasRoom(Directory root) async {
    try {
      final stat = await root.stat();
      // `FileStat` carries no free-space figure on any platform Dart
      // supports today. The call is kept because it proves the directory
      // is reachable and writable-ish, which is the part that fails in
      // practice.
      return stat.type != FileSystemEntityType.notFound;
    } on Object {
      return false;
    }
  }
}

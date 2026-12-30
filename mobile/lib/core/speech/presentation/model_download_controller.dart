import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/speech_model_installer.dart';
import '../data/speech_model_store.dart';
import '../domain/model_catalogue.dart';
import '../domain/model_download.dart';
import 'live_recognition_providers.dart';

/// Whether the embedded model is here, and fetching it if not.
///
/// ## Nothing starts on its own
///
/// [build] looks for the model and nothing else. A controller that
/// started a 69 MB download because somebody opened a settings screen
/// would be the automatic fetch §4 forbids — and on a metered connection
/// in the launch market it would be somebody's money, spent without
/// being asked.
///
/// So the resting state is [DownloadPhase.offered], which means *it is
/// not here and this is what it would cost*. Only [download] moves.
class ModelDownloadController extends Notifier<ModelDownloadState> {
  SpeechModelInstaller? _running;

  @override
  ModelDownloadState build() {
    // Asked once, on the next tick, so the first frame draws something
    // rather than waiting on the filesystem.
    Future<void>(_look);

    return ModelDownloadState(total: SpeechModelCatalogue.englishBytes);
  }

  Future<void> _look() async {
    final found = await const SpeechModelStore().englishStreaming();
    if (!ref.mounted) return;

    state = state.copyWith(
      phase: found == null ? DownloadPhase.offered : DownloadPhase.ready,
      total: SpeechModelCatalogue.englishBytes,
      received: found == null ? 0 : SpeechModelCatalogue.englishBytes,
    );
  }

  /// Fetch it. The only thing that spends anybody's data.
  Future<void> download() async {
    if (state.phase.isBusy || state.phase == DownloadPhase.ready) return;

    final installer = ref.read(speechModelInstallerProvider)();
    _running = installer;

    await installer.install(
      onProgress: (one) {
        if (!ref.mounted) return;
        state = one;
      },
    );

    _running = null;
  }

  /// Stop part way. What is on disk is cleaned up by the installer.
  void cancel() {
    _running?.cancel();
  }

  /// Give the space back.
  ///
  /// §4 asks for storage implications to be assessed, and the honest end
  /// of that is being able to undo it: 69 MB is a lot on a phone that is
  /// full of photographs, and a feature somebody tried and did not want
  /// should not be permanent.
  Future<void> remove() async {
    if (state.phase.isBusy) return;

    final base = await const SpeechModelStore().root();
    if (base == null) return;

    final at = Directory(
      '${base.path}/${SpeechModelStore.folder}/'
      '${SpeechModelStore.englishFolder}',
    );

    if (at.existsSync()) await at.delete(recursive: true);
    if (!ref.mounted) return;

    state = ModelDownloadState(total: SpeechModelCatalogue.englishBytes);
  }
}

final modelDownloadProvider =
    NotifierProvider<ModelDownloadController, ModelDownloadState>(
      ModelDownloadController.new,
    );

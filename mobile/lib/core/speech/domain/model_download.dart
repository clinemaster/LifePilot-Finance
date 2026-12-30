/// Fetching an embedded model, as a state a screen can draw.
///
/// ## Why this is a whole feature and not a `await http.get`
///
/// The English streaming model is **69.3 MB** in four files. On the
/// connection this product launches into that is minutes, not seconds, and
/// on a metered plan it is somebody's money — so every one of §4's
/// conditions has to be visible rather than assumed: how big it is before
/// anybody agrees, how far along it is, whether there is room, and a way
/// to stop.
///
/// Nothing downloads on its own. [DownloadPhase.offered] is where this
/// starts and it stays there until somebody taps.
library;

import 'dart:io';

/// Where a download is.
enum DownloadPhase {
  /// Not here, not asked for. The screen says what it would cost.
  offered,

  /// Checking there is room before spending anybody's data.
  checking,

  /// Bytes are moving.
  downloading,

  /// Downloaded, and being put where the engine will find it.
  installing,

  /// The model is on the device and usable.
  ready,

  /// Stopped by the user. What is on disk has been cleaned up.
  cancelled,

  /// Something went wrong, said plainly.
  failed;

  bool get isBusy =>
      this == DownloadPhase.checking ||
      this == DownloadPhase.downloading ||
      this == DownloadPhase.installing;
}

/// Why a download could not finish.
enum DownloadBlocker {
  none,

  /// The device does not have room for the model plus the staging copy.
  noRoom,

  /// The network did not answer, or dropped.
  unreachable,

  /// The server answered with something other than the file.
  refused,

  /// A file arrived a different size from the one promised.
  ///
  /// Its own value because the consequence is specific: sherpa-onnx's
  /// failure mode for a truncated model is a **native crash**, not an
  /// exception Dart can catch. A short file must never reach the folder
  /// the engine reads.
  truncated,

  /// The filesystem refused.
  cannotWrite;

  bool get mayBeRetried => this != DownloadBlocker.noRoom;
}

/// One attempt at fetching a model.
class ModelDownloadState {
  const ModelDownloadState({
    this.phase = DownloadPhase.offered,
    this.blocker = DownloadBlocker.none,
    this.received = 0,
    this.total = 0,
    this.fileIndex = 0,
    this.fileCount = 0,
    this.error,
  });

  final DownloadPhase phase;
  final DownloadBlocker blocker;

  /// Bytes in, across every file so far.
  final int received;

  /// Bytes expected in total. Known before anything starts, because the
  /// sizes are compiled in — which is what lets the offer state the cost
  /// honestly instead of saying *downloading…* and hoping.
  final int total;

  /// Which file of [fileCount] is moving. Shown because four files with
  /// one bar looks stuck during the 68 MB one.
  final int fileIndex;
  final int fileCount;

  /// A sentence already in the reader's language.
  final String? error;

  /// 0.0 to 1.0, or null when there is nothing to divide by.
  ///
  /// Null rather than zero for the reason `statements.py` returns null for
  /// a percentage with no baseline: 0% says *nothing has happened*, and
  /// *nobody can say yet* is a different thing a bar should draw
  /// differently.
  double? get progress {
    if (total <= 0) return null;
    return (received / total).clamp(0.0, 1.0);
  }

  ModelDownloadState copyWith({
    DownloadPhase? phase,
    DownloadBlocker? blocker,
    int? received,
    int? total,
    int? fileIndex,
    int? fileCount,
    String? error,
    bool clearError = false,
  }) => ModelDownloadState(
    phase: phase ?? this.phase,
    blocker: blocker ?? this.blocker,
    received: received ?? this.received,
    total: total ?? this.total,
    fileIndex: fileIndex ?? this.fileIndex,
    fileCount: fileCount ?? this.fileCount,
    error: clearError ? null : (error ?? this.error),
  );
}

/// One file to fetch.
///
/// [bytes] is the publisher's own figure, read from their file listing on
/// 2026-12-30 and compiled in so the offer can state a total before any
/// network call. It is also the check: a file that arrives a different
/// size is [DownloadBlocker.truncated] and never reaches the engine.
class ModelFile {
  const ModelFile({
    required this.name,
    required this.url,
    required this.bytes,
  });

  final String name;
  final String url;
  final int bytes;
}

/// Fetching bytes, as an interface the app can fake.
///
/// A seam for the reason every device capability here is one: left
/// unfaked a test downloads **69 MB** over somebody's connection, which
/// is worse than reaching a microphone.
abstract interface class ModelDownloader {
  /// Streams [url] into [into], reporting as it goes.
  ///
  /// [isCancelled] is polled rather than a token being passed, because
  /// the only thing the implementation has to do about a cancel is stop
  /// writing — and a callback cannot be forgotten to be wired up the way
  /// a token can.
  Future<void> fetch({
    required String url,
    required File into,
    required void Function(int received) onProgress,
    required bool Function() isCancelled,
  });
}

/// The download could not finish.
class ModelDownloadFailed implements Exception {
  const ModelDownloadFailed(this.blocker, {this.detail = ''});

  final DownloadBlocker blocker;

  /// The platform's own words, **for a log**. Never shown.
  final String detail;
}

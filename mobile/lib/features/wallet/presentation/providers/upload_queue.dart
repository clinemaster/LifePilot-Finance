import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/storage_revision.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/storage/key_value_store.dart';
import '../../../../core/time/clock.dart';
import '../../data/upload_store.dart';
import '../../domain/document_file.dart';
import '../../domain/document_picker.dart';
import '../../domain/queued_upload.dart';
import 'wallet_providers.dart';
import '../../../../core/platform/forget.dart';

/// Scans on their way to the server, one at a time.
///
/// ## Why a queue and not an `await` on a button
///
/// Three reasons, all of them things that happen on a phone in Dar es
/// Salaam rather than on a desk.
///
/// 1. **Somebody photographs four pages of a certificate.** Firing four
///    uploads at once on a mobile connection makes all four slow and any of
///    them likely to time out. They go in order.
/// 2. **The connection drops halfway.** That is one retry, not a lost scan
///    and a dialogue. The bytes are still in memory, so trying again costs
///    nothing.
/// 3. **The screen goes away.** A person who has taken a photo should be
///    able to leave the detail screen; the upload is the app's problem from
///    that point, not that widget's.
///
/// ## What survives what
///
/// The queue lives above every wallet screen, so **backgrounding and
/// navigation** do not touch it: the bytes stay in memory and the work
/// carries on. The process being **killed** loses the bytes deliberately —
/// `QueuedUpload.bytes` has the argument — and what comes back from storage
/// is the record that a scan was interrupted, so nothing disappears
/// silently.
///
/// ## Retries are bounded and quiet
///
/// Two retries, two seconds apart and then six, and then it waits for a
/// person. A refusal is never retried: the server said no about the file
/// itself, and asking again is how an app looks broken.
class UploadQueueController extends Notifier<List<QueuedUpload>> {
  /// How many times a failed send is tried on its own.
  static const int maxAttempts = 3;

  /// How long after the first and second failures.
  static const List<Duration> backoff = [
    Duration(seconds: 2),
    Duration(seconds: 6),
  ];

  late final UploadStore _store;

  /// One pending retry per upload, keyed by id.
  ///
  /// A single timer would be a bug with two bad scans: the second failure
  /// would cancel the first one's retry, and that scan would sit at
  /// `failed` waiting for somebody to press a button it never said it
  /// needed.
  final Map<String, Timer> _retries = {};

  bool _working = false;
  bool _disposed = false;

  /// Makes each id its own even when two scans are queued in the same
  /// microsecond — which a clock alone does not: four photographs of a
  /// certificate added in one gesture arrive close enough together that
  /// `microsecondsSinceEpoch` can repeat, and two entries sharing an id
  /// means updating one updates both.
  int _counter = 0;

  @override
  List<QueuedUpload> build() {
    _store = UploadStore(ref.watch(keyValueStoreProvider));

    ref.onDispose(() {
      _disposed = true;
      for (final timer in _retries.values) {
        timer.cancel();
      }
      _retries.clear();
    });

    // Whatever was in flight last time, as the record of an interruption.
    // Nothing is resumed: the bytes are gone.
    return _store.read();
  }

  /// Everything still being worked on.
  List<QueuedUpload> get pending =>
      state.where((upload) => upload.state.isPending).toList();

  bool get isBusy => state.any((upload) => upload.state == UploadState.sending);

  /// Put a scan in the queue and start working, if nothing else is.
  ///
  /// Returns at once. The caller gets a queue entry rather than a stored
  /// file, which is the honest answer: whether those bytes end up on the
  /// server is not known yet.
  QueuedUpload add(
    PickedDocument picked, {
    required String documentId,
    required String documentTitle,
    ScanSide side = ScanSide.unstated,
  }) {
    final upload = QueuedUpload(
      id: '${ref.read(clockProvider)().microsecondsSinceEpoch}-${_counter++}',
      documentId: documentId,
      documentTitle: documentTitle,
      name: picked.name,
      contentType: picked.contentType,
      byteSize: picked.byteSize,
      queuedAt: ref.read(clockProvider)(),
      bytes: picked.bytes,
      side: side,
    );

    _put([...state, upload]);
    unawaited(_pump());
    return upload;
  }

  /// Try a failed one again, now, at the person's request.
  void retry(String id) {
    final upload = _byId(id);
    if (upload == null || !upload.hasBytes) return;

    // A pending automatic retry is dropped: the person has asked for one
    // now, and two would send the same bytes twice.
    _retries.remove(id)?.cancel();

    // The attempt count goes back to zero: this is somebody choosing to
    // try, and they are entitled to the same patience the first scan got.
    _replace(upload.copyWith(state: UploadState.waiting, attempts: 0, message: ''));
    unawaited(_pump());
  }

  /// Take one off the list. The only way a refused or interrupted item
  /// leaves, because the person has to see that it did not work.
  void remove(String id) {
    _retries.remove(id)?.cancel();
    _put([
      for (final upload in state)
        if (upload.id != id) upload,
    ]);
  }

  /// Clear everything that is over, which is what the queue sheet offers
  /// once the dust has settled.
  void clearFinished() {
    for (final upload in state.where((upload) => upload.state.isFinished)) {
      _retries.remove(upload.id)?.cancel();
    }
    _put([
      for (final upload in state)
        if (!upload.state.isFinished) upload,
    ]);
  }

  // --- the worker ---------------------------------------------------------

  Future<void> _pump() async {
    if (_working || _disposed) return;

    final next = state.firstWhereOrNull(
      (upload) => upload.state == UploadState.waiting && upload.hasBytes,
    );
    if (next == null) return;

    _working = true;
    _replace(next.copyWith(state: UploadState.sending));

    try {
      await ref
          .read(walletRepositoryProvider)
          .upload(
            next.documentId,
            bytes: next.bytes!,
            contentType: next.contentType,
            side: next.side,
          );

      // The bytes are dropped the moment they are somebody else's problem.
      // Holding a photograph of an identity document in memory after it has
      // been stored is holding it for no reason.
      _replace(
        next.copyWith(state: UploadState.stored, dropBytes: true, message: ''),
      );

      // The file list and the meter are both wrong until this happens.
      ref.invalidate(documentFilesProvider(next.documentId));
      ref.invalidate(documentListProvider);
      // The meter half of that sentence, which was never wired: it
      // watches neither of the two providers above.
      ref.read(storageRevisionProvider.notifier).bump();
    } on ApiRejected catch (failure) {
      // The file itself is the problem — wrong type, too large, no room.
      // Retrying would be refused again, in the same words.
      _replace(
        next.copyWith(
          state: UploadState.refused,
          dropBytes: true,
          message: failure.message,
        ),
      );
    } on ApiFailure catch (failure) {
      _afterFailure(next, failure.message);
    } on Object catch (error) {
      // Anything else: a socket closing, a platform channel. Still worth
      // another go, and the message is the one the screen shows.
      _afterFailure(next, '$error');
    } finally {
      _working = false;
    }

    // Whatever happened, there may be another one waiting.
    if (!_disposed) unawaited(_pump());
  }

  void _afterFailure(QueuedUpload upload, String message) {
    final attempts = upload.attempts + 1;
    final givingUp = attempts >= maxAttempts;

    _replace(
      upload.copyWith(
        state: UploadState.failed,
        attempts: attempts,
        message: message,
      ),
    );

    if (givingUp) return;

    // Back to waiting after a pause, which `_pump` will pick up. A timer
    // rather than a loop so the queue is never blocked by a wait.
    _retries.remove(upload.id)?.cancel();
    _retries[upload.id] = Timer(
        backoff[(attempts - 1).clamp(0, backoff.length - 1)], () {
      _retries.remove(upload.id);
      if (_disposed) return;
      final still = _byId(upload.id);
      if (still == null || still.state != UploadState.failed) return;

      _replace(still.copyWith(state: UploadState.waiting));
      unawaited(_pump());
    });
  }

  // --- keeping the record -------------------------------------------------

  QueuedUpload? _byId(String id) =>
      state.firstWhereOrNull((upload) => upload.id == id);

  void _replace(QueuedUpload upload) => _put([
    for (final existing in state)
      if (existing.id == upload.id) upload else existing,
  ]);

  /// The one place state is set, so the record on disk cannot drift from
  /// the list on screen.
  void _put(List<QueuedUpload> uploads) {
    state = List.unmodifiable(uploads);
    // D123's promise lives here: a killed process comes back saying a
    // scan was interrupted, which it can only do if this write
    // happened. A silent failure loses that quietly, so it is logged.
    forget(_store.write(uploads), what: 'recording the upload queue');
  }
}

final uploadQueueProvider =
    NotifierProvider<UploadQueueController, List<QueuedUpload>>(
      UploadQueueController.new,
    );

/// The uploads belonging to one document, for its detail screen.
final uploadsForDocumentProvider =
    Provider.family<List<QueuedUpload>, String>((ref, documentId) {
      return [
        for (final upload in ref.watch(uploadQueueProvider))
          if (upload.documentId == documentId) upload,
      ];
    });

extension _FirstOrNull<T> on List<T> {
  T? firstWhereOrNull(bool Function(T element) test) {
    for (final element in this) {
      if (test(element)) return element;
    }
    return null;
  }
}

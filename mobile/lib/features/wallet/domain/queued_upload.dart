import 'dart:typed_data';

import '../../../core/l10n/strings.dart';
import 'document_file.dart';

/// Where one scan is between being taken and being stored.
enum UploadState {
  /// Taken, not started. Either the queue is busy with another one or the
  /// last attempt failed and a retry is pending.
  waiting,

  /// In flight.
  sending,

  /// Stored and confirmed. Kept on the list for a moment so the person who
  /// took it sees that it arrived.
  stored,

  /// The attempt failed and another is worth making — a lost connection,
  /// most often. The bytes are still held, so retrying costs nothing.
  failed,

  /// The server refused it: the wrong kind of file, too large, or no room
  /// left. Retrying would be refused again, so a screen offers to remove it
  /// rather than to try.
  refused,

  /// The app was closed while this was in flight, so the bytes are gone.
  ///
  /// **Not** an error the queue can recover from — see [QueuedUpload.bytes]
  /// for why the image is deliberately not kept. The scan has to be taken
  /// again, and saying so is better than a silent disappearance that leaves
  /// somebody believing their licence is filed.
  interrupted;

  static UploadState parse(String? value) => switch (value) {
    'sending' => UploadState.sending,
    'stored' => UploadState.stored,
    'failed' => UploadState.failed,
    'refused' => UploadState.refused,
    'interrupted' => UploadState.interrupted,
    _ => UploadState.waiting,
  };

  String get wire => name;

  /// Whether the queue should still be working on it.
  bool get isPending => this == UploadState.waiting || this == UploadState.sending;

  /// Whether another attempt is worth offering. A refusal is not: the
  /// server said no about the file itself, and asking twice is how an app
  /// looks broken.
  bool get canRetry => this == UploadState.failed;

  /// Whether it is over, one way or another.
  bool get isFinished =>
      this == UploadState.stored ||
      this == UploadState.refused ||
      this == UploadState.interrupted;

  String label(AppStrings strings) => switch (this) {
    UploadState.waiting => strings.walletUploadQueued,
    UploadState.sending => strings.walletUploading,
    UploadState.stored => strings.walletUploadStored,
    UploadState.failed => strings.walletUploadFailed,
    UploadState.refused => strings.walletUploadRefused,
    UploadState.interrupted => strings.walletUploadInterrupted,
  };
}

/// One scan on its way to the server.
///
/// ## The bytes are held in memory and never written down
///
/// [bytes] is not persisted, and that is the central decision in this file.
/// Writing it down would mean keeping an unencrypted copy of somebody's
/// identity document in the app's own storage — outside the one place in
/// this product that is designed to hold one, where the number is encrypted
/// per row and the file is private to its owner — purely so that a failed
/// upload could be retried without taking the photo again.
///
/// So the queue survives *backgrounding*, which is the common case and the
/// one worth engineering for: the process lives, the bytes are still in
/// memory, and the upload carries on or retries on its own. It does not
/// survive the process being killed, and it does not pretend to: what is
/// written down is the **record** that a scan was in flight, which comes
/// back as [UploadState.interrupted] so nothing vanishes silently.
///
/// Decision D123, `docs/RELEASE_1_PHASE_2_STAGE_5.md`.
class QueuedUpload {
  const QueuedUpload({
    required this.id,
    required this.documentId,
    required this.documentTitle,
    required this.name,
    required this.contentType,
    required this.byteSize,
    required this.queuedAt,
    this.bytes,
    this.state = UploadState.waiting,
    this.attempts = 0,
    this.message = '',
    this.side = ScanSide.unstated,
  });

  /// Local to this device. Not the file id — that one belongs to the server
  /// and does not exist until the ticket comes back.
  final String id;

  final String documentId;

  /// What the document is called, so the queue can say what is being filed
  /// without a lookup from whatever screen happens to be showing it.
  final String documentTitle;

  final String name;
  final String contentType;
  final int byteSize;
  final DateTime queuedAt;

  /// Null after the app has been restarted. See the class docstring.
  final Uint8List? bytes;

  final UploadState state;
  final int attempts;

  /// Why it failed, in the words whoever refused it used — the server's
  /// sentence, already in the reader's language. Empty when nothing has
  /// gone wrong.
  final String message;

  /// Which face of the document this scan was taken to be.
  ///
  /// Release 2 Phase R, and it is **persisted** with the rest of the record
  /// rather than held only in memory: the bytes are deliberately not kept
  /// (D123), so an interrupted upload comes back as a row asking to be
  /// taken again — and a row that has forgotten it was going to be the back
  /// is a row that asks for the wrong photograph.
  final ScanSide side;

  bool get hasBytes => bytes != null && bytes!.isNotEmpty;

  QueuedUpload copyWith({
    UploadState? state,
    int? attempts,
    String? message,
    bool dropBytes = false,
  }) => QueuedUpload(
    id: id,
    documentId: documentId,
    documentTitle: documentTitle,
    name: name,
    contentType: contentType,
    byteSize: byteSize,
    queuedAt: queuedAt,
    bytes: dropBytes ? null : bytes,
    state: state ?? this.state,
    attempts: attempts ?? this.attempts,
    message: message ?? this.message,
    side: side,
  );

  /// Everything but the image. See the class docstring.
  Map<String, Object?> toJson() => {
    'id': id,
    'document_id': documentId,
    'document_title': documentTitle,
    'name': name,
    'content_type': contentType,
    'byte_size': byteSize,
    'queued_at': queuedAt.toIso8601String(),
    'state': state.wire,
    'attempts': attempts,
    'message': message,
    'side': side.wire,
  };

  /// Back from storage, which means the bytes are gone.
  ///
  /// Anything that was still in flight becomes [UploadState.interrupted]
  /// here rather than in the caller, so there is one place that knows what
  /// a restored row can and cannot be.
  static QueuedUpload fromJson(Map<String, dynamic> json) {
    final state = UploadState.parse(json['state'] as String?);

    return QueuedUpload(
      id: '${json['id']}',
      documentId: '${json['document_id']}',
      documentTitle: '${json['document_title'] ?? ''}',
      name: '${json['name'] ?? ''}',
      contentType: '${json['content_type'] ?? ''}',
      byteSize: json['byte_size'] is int ? json['byte_size'] as int : 0,
      queuedAt:
          DateTime.tryParse('${json['queued_at']}') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      state: state.isPending || state == UploadState.failed
          ? UploadState.interrupted
          : state,
      attempts: json['attempts'] is int ? json['attempts'] as int : 0,
      message: '${json['message'] ?? ''}',
      side: ScanSide.fromName(json['side'] as String?),
    );
  }
}

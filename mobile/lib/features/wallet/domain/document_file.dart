import '../../../core/l10n/strings.dart';

/// Whether a file's text has been read.
///
/// Parsed, never computed. The two states worth telling apart are the last
/// two: [failed] is the **server's** problem and asking again may work, while
/// [unsupported] is the **file's** and asking again will not change it. A
/// screen that could not tell them apart would offer a retry that does
/// nothing, or hide one that would have worked.
enum OcrState {
  /// Nobody has asked. Reading a document is never automatic.
  none,

  queued,
  running,

  /// There is text.
  done,

  /// Something went wrong, or this server cannot read that kind of file.
  /// **Retrying may help.**
  failed,

  /// It was opened and holds nothing readable. **Retrying will not help.**
  unsupported;

  static OcrState parse(String? value) => switch (value) {
    'queued' => OcrState.queued,
    'running' => OcrState.running,
    'done' => OcrState.done,
    'failed' => OcrState.failed,
    'unsupported' => OcrState.unsupported,
    _ => OcrState.none,
  };

  /// Whether something is happening, so a screen shows progress rather than
  /// an outcome.
  bool get isWorking => this == OcrState.queued || this == OcrState.running;

  /// Whether asking again is worth offering. Only [failed] — see the class
  /// docstring for why [unsupported] is not.
  bool get canAskAgain => this == OcrState.failed;

  String label(AppStrings strings) => switch (this) {
    OcrState.none => strings.walletOcrNotRead,
    OcrState.queued => strings.walletOcrQueued,
    OcrState.running => strings.walletOcrRunning,
    OcrState.done => strings.walletOcrDone,
    OcrState.failed => strings.walletOcrFailed,
    OcrState.unsupported => strings.walletOcrUnsupported,
  };
}

/// Where a file is between being promised and being there.
///
/// The two-step ticket means a row can exist before its bytes do. A screen
/// shows only [stored] files as files; a [ticketed] one is an upload in
/// flight, which the upload queue is showing separately.
enum FileUploadState {
  ticketed,
  stored,
  orphaned;

  static FileUploadState parse(String? value) => switch (value) {
    'stored' => FileUploadState.stored,
    'orphaned' => FileUploadState.orphaned,
    _ => FileUploadState.ticketed,
  };
}

/// One scan of a document.
class DocumentFile {
  const DocumentFile({
    required this.id,
    required this.contentType,
    required this.byteSize,
    required this.uploadState,
    required this.ocrState,
    this.pageCount,
    this.checksum = '',
  });

  final String id;
  final String contentType;

  /// An integer in a named unit, which is Rule 2's discipline past money.
  final int byteSize;

  final FileUploadState uploadState;
  final OcrState ocrState;

  /// Filled when something opened the file to count them.
  final int? pageCount;

  final String checksum;

  bool get isStored => uploadState == FileUploadState.stored;

  /// Whether this is something the app can draw itself.
  ///
  /// A PDF is handed to the platform viewer instead: bundling a PDF renderer
  /// to show a document somebody already has a reader for is weight for no
  /// gain.
  bool get isImage => contentType.startsWith('image/');

  bool get isPdf => contentType == 'application/pdf';

  /// The same file with a different reading state.
  ///
  /// Only the two states that change after a row exists are here. A file
  /// does not change its size, its type or its checksum, and a `copyWith`
  /// that let one would be an invitation to correct a figure the store owns.
  DocumentFile copyWith({OcrState? ocrState, FileUploadState? uploadState}) =>
      DocumentFile(
        id: id,
        contentType: contentType,
        byteSize: byteSize,
        uploadState: uploadState ?? this.uploadState,
        ocrState: ocrState ?? this.ocrState,
        pageCount: pageCount,
        checksum: checksum,
      );
}

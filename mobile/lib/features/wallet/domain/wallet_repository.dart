import 'document.dart';
import 'document_event.dart';
import 'document_file.dart';
import 'document_share.dart';

/// What was read out of one file.
class OcrText {
  const OcrText({
    required this.fileId,
    required this.text,
    required this.characterCount,
    this.language = '',
    this.provider = '',
  });

  final String fileId;
  final String text;
  final int characterCount;

  /// What the text was read **as**, which is not the interface language: a
  /// Kiswahili speaker may photograph an English certificate, so a screen
  /// must not assume the two agree.
  final String language;

  final String provider;

  bool get isEmpty => text.trim().isEmpty;
}

/// How much of the account's allowance is used.
///
/// Every figure is the server's, including [portionUsed]. A meter drawn from
/// a fraction the app divided itself would be a second copy of the quota
/// rule, and the two would disagree the first time a ticket was abandoned.
class StorageUsage {
  const StorageUsage({
    required this.usedBytes,
    required this.quotaBytes,
    required this.remainingBytes,
    required this.portionUsed,
    required this.documentCount,
    required this.fileCount,
  });

  const StorageUsage.unknown()
    : usedBytes = 0,
      quotaBytes = 0,
      remainingBytes = 0,
      portionUsed = 0,
      documentCount = 0,
      fileCount = 0;

  final int usedBytes;
  final int quotaBytes;
  final int remainingBytes;
  final double portionUsed;
  final int documentCount;
  final int fileCount;

  bool get isKnown => quotaBytes > 0;

  /// Worth warning about. Four fifths, which is late enough not to nag and
  /// early enough to do something about before a scan is refused.
  bool get isNearlyFull => isKnown && portionUsed >= 0.8;

  bool get isFull => isKnown && remainingBytes <= 0;
}

/// What a new or edited document carries.
///
/// A draft rather than a [Document]: the fields a person fills in are not the
/// fields a document has. There is no `expiryState` here and no `fileCount`,
/// because those are answers rather than input — and a draft that carried
/// them would invite a screen to send a figure the server is about to
/// recompute.
class DocumentDraft {
  const DocumentDraft({
    required this.kind,
    required this.title,
    this.documentNumber,
    this.issuingAuthority = '',
    this.issuedOn,
    this.expiresOn,
    this.remindDaysBefore,
    this.notes = '',
  });

  final String kind;
  final String title;

  /// Null means "leave whatever is stored alone"; an empty string means
  /// **clear it**, which is how somebody removes a number they would rather
  /// not have kept. The two are different intentions and a single empty
  /// string could not express both.
  final String? documentNumber;

  final String issuingAuthority;
  final DateTime? issuedOn;
  final DateTime? expiresOn;
  final int? remindDaysBefore;
  final String notes;

  /// The one check worth making before a request.
  ///
  /// Deliberately the only one. The server refuses an unknown kind, a
  /// backwards pair of dates and a reminder window past its ceiling, each
  /// with a sentence already written in the reader's language — and a second
  /// copy of those rules here would be a second set of rules, one of which
  /// would eventually be wrong. A title is checked only because sending a
  /// blank one is a round trip nobody learns anything from.
  bool get hasTitle => title.trim().isNotEmpty;
}

/// Where documents live.
///
/// ## The shape of this interface is the shape of the contract
///
/// Two things it deliberately does **not** offer. There is no
/// `documentsWithText(...)`, because the OCR text of a card contains the
/// number that is masked everywhere else and a list of texts would undo
/// that. And there is no `revealAll(...)`: a reveal is recorded in the
/// owner's activity trail one document at a time, and a screen that
/// pre-fetched numbers "in case" would fill that trail with openings nobody
/// made.
abstract interface class WalletRepository {
  /// The kinds this server accepts, already named in the reader's language.
  Future<List<DocumentKind>> kinds();

  Future<DocumentPage> documents({
    String? kind,
    String search = '',
    int? expiringWithinDays,
    bool includeDeleted = false,
    int offset = 0,
  });

  Future<Document?> byId(String id);

  /// The same document with its number decrypted.
  ///
  /// A separate call rather than a flag on [byId], because this one is
  /// **recorded**: the server writes an entry to the owner's activity trail
  /// every time it answers. Making it look like an ordinary read would
  /// invite a screen to do it on build.
  Future<Document?> reveal(String id);

  Future<Document> create(DocumentDraft draft);

  Future<Document> update(String id, DocumentDraft draft);

  /// Soft. The document leaves every list and stays recoverable.
  Future<void> delete(String id);

  Future<List<DocumentFile>> files(String documentId);

  /// A link to one file's bytes, good for a few minutes.
  Future<String> downloadUrl(String documentId, String fileId);

  Future<void> deleteFile(String documentId, String fileId);

  /// Ask for a file's text to be read. Nothing else ever starts one.
  Future<DocumentFile> requestReading(String documentId, String fileId);

  /// The text, or null while there is none to show.
  Future<OcrText?> textOf(String documentId, String fileId);

  /// What has happened to this document, newest first.
  ///
  /// Worth a screen of its own eventually and worth a section now: an
  /// activity trail nobody can read is a trail that protects nobody.
  Future<List<DocumentEvent>> activity(String documentId);

  Future<List<DocumentShare>> shares(String documentId);

  /// Create a link. The returned share is the **only** time its token
  /// exists outside the server.
  Future<DocumentShare> share(
    String documentId, {
    required ShareDuration duration,
    int? maxViews,
  });

  Future<void> revokeShare(String documentId, String shareId);

  /// What the account has used, for the meter and for refusing early.
  Future<StorageUsage> usage();

  /// The two-step upload, as one call from a screen's point of view.
  ///
  /// Ticket, send the bytes, confirm — three requests the caller should not
  /// have to sequence, and one failure mode (bytes sent, confirm lost) the
  /// queue retries rather than the screen.
  Future<DocumentFile> upload(
    String documentId, {
    required List<int> bytes,
    required String contentType,
  });
}

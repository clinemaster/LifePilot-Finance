import 'dart:typed_data';

import 'document.dart';
import 'document_event.dart';
import 'document_file.dart';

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
    this.educationLevel = '',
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

  /// A value from `wallet/levels.py`, or empty. Offered on every kind,
  /// like [issuingAuthority] — see `education_levels.dart`.
  final String educationLevel;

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
///
/// ## And a third it no longer offers
///
/// `shares`, `share` and `revokeShare` were here. The Link section they
/// served is gone from Smart Wallet, so the methods went with it rather
/// than sitting unused above two implementations — a repository method
/// nothing calls is a feature the next reader believes is shipped.
///
/// **The server's half is untouched**: `backend/api/shares.py`, the
/// `wallet_documentshare` table, the retention sweep that removes dead
/// links and the three `share_*` audit events all still exist, and the
/// activity list still names them, because the events are the server's to
/// record and an account may hold a link made before this change.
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

  /// Files a new document.
  ///
  /// [idempotencyKey], when given, makes a retried save return the document
  /// the first attempt created instead of filing a second copy of somebody's
  /// passport. The mechanism is `services.create_transaction`'s, which has
  /// taken one since Phase 1 for exactly the case that matters here: a save
  /// whose reply was lost to a dropped connection and pressed again.
  ///
  /// It is **not** a field of the document, which is why it is an argument
  /// and not something on [DocumentDraft]: a draft is what a person filled
  /// in, and this is a fact about one attempt to send it.
  Future<Document> create(DocumentDraft draft, {String? idempotencyKey});

  Future<Document> update(String id, DocumentDraft draft);

  /// Soft. The document leaves every list and stays recoverable.
  Future<void> delete(String id);

  Future<List<DocumentFile>> files(String documentId);

  /// A link to one file's bytes, good for a few minutes.
  ///
  /// Still the only way out of the store: the link is signed, it expires,
  /// and nothing anywhere holds a permanent address for somebody's scan.
  /// [fileBytes] fetches through one; this returns the link itself, for
  /// handing to a browser.
  Future<String> downloadUrl(String documentId, String fileId);

  /// The bytes of one scan, for drawing.
  ///
  /// ## Why the viewer does not just take the URL
  ///
  /// It would work in production and nowhere else. A mock build has no
  /// server, so `Image.network` over a `mock://` address draws a broken
  /// glyph — which is the state Smart Wallet shipped in: a *Scans* list
  /// that opened a screen saying the scan could not be previewed here.
  /// Going through the repository means the mock plays the server for the
  /// viewer as it does for every other screen.
  ///
  /// It also puts a dead link into this project's own failures rather than
  /// into a rendering glyph: an expiring capability being refused is the
  /// ordinary case on a document somebody has had open for ten minutes,
  /// and a screen can only offer *try again* if it is told.
  ///
  /// The bytes are **never written down** — decision D123 for reading
  /// rather than for uploading. They live for as long as a screen is
  /// showing them.
  Future<Uint8List> fileBytes(String documentId, String fileId);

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

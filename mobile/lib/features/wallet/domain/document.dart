import '../../../core/l10n/strings.dart';
import 'document_file.dart';
import 'expiry.dart';

/// One kind of document, as the server serves it.
///
/// **Both halves come off the wire.** The id is what a request carries and
/// the label is already in the reader's language, because the set is a closed
/// enum in server code (`wallet/kinds.py`) and is localized there.
///
/// The app deliberately holds **no copy of the list**. A second copy would be
/// a picker offering kinds the server refuses, or missing one it accepts, and
/// the labels would drift between the two languages one release at a time.
class DocumentKind {
  const DocumentKind({required this.id, required this.label});

  final String id;
  final String label;

  @override
  bool operator ==(Object other) =>
      other is DocumentKind && other.id == id && other.label == label;

  @override
  int get hashCode => Object.hash(id, label);
}

/// A document somebody keeps: a card, a certificate, a policy.
///
/// ## Every figure here was computed by the server
///
/// `daysUntilExpiry`, `expiryState`, `kindLabel`, `fileCount`, `byteSize` and
/// `ocrState` all arrive finished. Nothing in this class derives one from
/// another, and nothing should: that is Rule 1 generalised, and the shape the
/// bug takes when it is broken is a badge that disagrees with the
/// notification about the same licence.
///
/// ## The number is a mask unless it was asked for
///
/// [documentNumber] is `••••7781` in every ordinary response and is **never**
/// anything else in a list. The full value needs an explicit reveal, which
/// the server records in the owner's activity trail — so a screen must not
/// fetch it to have it ready "in case".
///
/// [hasNumber] is separate so a screen can offer the reveal without parsing
/// bullets, and so a server that cannot decrypt can still say *there is one
/// and I cannot show it*.
class Document {
  const Document({
    required this.id,
    required this.kind,
    required this.kindLabel,
    required this.title,
    required this.expiryState,
    this.documentNumber = '',
    this.hasNumber = false,
    this.numberRevealed = false,
    this.educationLevel = '',
    this.educationLevelLabel = '',
    this.issuingAuthority = '',
    this.issuedOn,
    this.expiresOn,
    this.remindDaysBefore = 30,
    this.daysUntilExpiry,
    this.fileCount = 0,
    this.asksForSides = false,
    this.missingSides = const [],
    this.byteSize = 0,
    this.ocrState = OcrState.none,
    this.notes = '',
    this.deletedAt,
  });

  final String id;

  /// The stable machine value, for a request.
  final String kind;

  /// The same thing in words, already translated by the server.
  final String kindLabel;

  final String title;

  /// Masked, unless this object came from a reveal.
  final String documentNumber;
  final bool hasNumber;
  final bool numberRevealed;

  /// A value from `wallet/levels.py`, or empty when the owner did not
  /// say — which is almost every document. Offered on every kind, like
  /// [issuingAuthority], because a level is as plausible on a
  /// professional certificate as on an academic one.
  final String educationLevel;

  /// The server's word for [educationLevel], which wins over this
  /// build's own when it sent one. Empty when there is no level.
  final String educationLevelLabel;

  final String issuingAuthority;
  final DateTime? issuedOn;
  final DateTime? expiresOn;

  /// How long before expiry this document starts asking to be renewed.
  final int remindDaysBefore;

  /// Negative once the date has passed; null when there is no date.
  final int? daysUntilExpiry;

  final ExpiryState expiryState;

  /// **Stored** files only. A ticket is a promise, not a file.
  final int fileCount;

  /// Whether this kind of document has two faces worth asking about.
  ///
  /// Release 2 Phase R, and **the server's answer**, not this app's:
  /// which kinds are cards is a list, and a second copy of it here would
  /// disagree the day a kind is added. Rule 1's argument one step out
  /// from money.
  final bool asksForSides;

  /// Which faces nobody has photographed yet, in picker order.
  ///
  /// Empty for a document with no sides **and** for one that has both,
  /// which is the same answer to a screen: there is nothing to ask for.
  /// A screen that wants to tell those apart reads [asksForSides].
  final List<ScanSide> missingSides;

  bool get isMissingASide => missingSides.isNotEmpty;
  final int byteSize;

  /// One state for all of this document's files, decided by the server's
  /// precedence — `done` beats `failed`, because if one file was read there
  /// *is* text.
  final OcrState ocrState;

  final String notes;

  /// Set when the document is in the bin and recoverable.
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;

  bool get hasFiles => fileCount > 0;

  /// What a card shows under the title when there is no expiry sentence to
  /// show: the authority, or the kind, or nothing.
  String subtitle(AppStrings strings) =>
      issuingAuthority.isNotEmpty ? issuingAuthority : kindLabel;

  Document copyWith({
    String? documentNumber,
    bool? numberRevealed,
    DateTime? deletedAt,
  }) => Document(
    id: id,
    kind: kind,
    kindLabel: kindLabel,
    title: title,
    expiryState: expiryState,
    documentNumber: documentNumber ?? this.documentNumber,
    hasNumber: hasNumber,
    numberRevealed: numberRevealed ?? this.numberRevealed,
    educationLevel: educationLevel,
    educationLevelLabel: educationLevelLabel,
    issuingAuthority: issuingAuthority,
    issuedOn: issuedOn,
    expiresOn: expiresOn,
    remindDaysBefore: remindDaysBefore,
    daysUntilExpiry: daysUntilExpiry,
    fileCount: fileCount,
    asksForSides: asksForSides,
    missingSides: missingSides,
    byteSize: byteSize,
    ocrState: ocrState,
    notes: notes,
    deletedAt: deletedAt ?? this.deletedAt,
  );
}

/// One page of documents, with the two counts that let a screen choose its
/// words.
///
/// `count` is what matched the filter and `total` is what the account holds,
/// which together separate *"you have added nothing yet"* from *"nothing
/// matches that search"*. Those need different words and different ways out,
/// and a screen with only one number has to guess.
class DocumentPage {
  const DocumentPage({
    required this.documents,
    required this.count,
    required this.total,
    this.nextOffset,
  });

  const DocumentPage.empty()
    : documents = const [],
      count = 0,
      total = 0,
      nextOffset = null;

  final List<Document> documents;
  final int count;
  final int total;
  final int? nextOffset;

  bool get isEmpty => documents.isEmpty;

  /// True when the account holds nothing at all, as opposed to holding
  /// things that this filter excluded.
  bool get hasNothingYet => total == 0;

  bool get hasMore => nextOffset != null;
}

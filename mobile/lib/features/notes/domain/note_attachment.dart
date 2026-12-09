import '../../wallet/domain/expiry.dart';

/// A wallet document attached to a note.
///
/// ## Why this is not a `Document`
///
/// Decision **D73** says attachments are wallet documents and nothing
/// else, which is a statement about storage rather than about payloads.
/// What the server sends with a note is a *summary* — a name, a kind, and
/// whether the thing has expired — and deliberately **no document
/// number, not even the mask**.
///
/// So this is not the wallet's `Document` with fields missing. It is what
/// a note knows about an attachment, which is less, and modelling it as
/// less is what stops a screen reaching for a number that was never sent.
///
/// [ExpiryState] *is* shared with the wallet, because an expiry state
/// means exactly the same thing in both places and two copies of that
/// enum would be two vocabularies for one server field.
class NoteAttachment {
  const NoteAttachment({
    required this.id,
    required this.kind,
    required this.kindLabel,
    required this.title,
    required this.expiryState,
    this.expiresOn,
    this.daysUntilExpiry,
  });

  final String id;
  final String kind;

  /// The server's own wording, in the reader's language.
  final String kindLabel;

  final String title;
  final ExpiryState expiryState;
  final DateTime? expiresOn;
  final int? daysUntilExpiry;

  /// Whether this is worth drawing attention to on a note.
  ///
  /// A note about a trip with an expired passport attached is the case
  /// this exists for.
  bool get needsAttention => expiryState.needsAttention;
}

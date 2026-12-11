/// One thing that happened to one document.
///
/// ## Why the app does word these, after all
///
/// This said the opposite for seven stages: *"[label] arrives from the
/// server already written in the reader's language, and this class holds no
/// catalogue of event names."* It does not and it never did —
/// `str(Event(value).label)` is a Django enum label, English always, with
/// no `Accept-Language` anywhere near it — so a Kiswahili reader read an
/// English history of their own documents from Stage 4 to Stage 31 (risk
/// **R78**).
///
/// `core/l10n/event_labels.dart` holds the catalogue now, and [label] is
/// what it falls back to: the half of the old argument that was right is
/// that *a server recording a new kind of event should be able to say so
/// without the app being rebuilt*, and an English sentence is a better
/// answer to that than a blank row.
///
/// ## What is deliberately absent
///
/// Everything but the event, the time and the address. There is no free-text
/// column on an audit row to show — `audit/models.py` explains why that
/// absence is the design — so there is nothing here to render either. An
/// activity list that said *which* number was revealed would be a second
/// copy of the thing the trail exists to protect.
class DocumentEvent {
  const DocumentEvent({
    required this.event,
    required this.label,
    required this.at,
    this.sourceAddress = '',
  });

  /// The server's own name for it: `document_created`, `document_revealed`.
  /// Shown to nobody; useful for an icon and for a test.
  final String event;

  /// The server's English, used only when this build has no words of its
  /// own for [event] — see `EventLabels`.
  final String label;

  final DateTime at;

  /// Where the request came from, when the server recorded one. Shown
  /// because an opening somebody does not recognise is the whole reason to
  /// keep a trail.
  final String sourceAddress;

  bool get isReveal => event.contains('revealed');

  bool get isShare => event.contains('share');
}

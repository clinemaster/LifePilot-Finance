/// One thing that happened to one document.
///
/// ## Why the app does not word these
///
/// [label] arrives from the server already written in the reader's language,
/// and this class holds no catalogue of event names. That is deliberate: the
/// closed list lives in `audit/models.py`, a server that records a new kind
/// of event should be able to say so without the app being rebuilt, and an
/// app that worded them itself would show nothing for the one event it had
/// never heard of.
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

  /// The server's own name for it: `document_created`, `number_revealed`.
  /// Shown to nobody; useful for an icon and for a test.
  final String event;

  /// What to show, already in the reader's language.
  final String label;

  final DateTime at;

  /// Where the request came from, when the server recorded one. Shown
  /// because an opening somebody does not recognise is the whole reason to
  /// keep a trail.
  final String sourceAddress;

  bool get isReveal => event.contains('revealed');

  bool get isShare => event.contains('share');
}

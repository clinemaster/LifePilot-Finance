/// One row of the audit trail, whatever it was about.
///
/// Phase 2 Stage 36, and a consolidation rather than a new idea. Three
/// screens read the same four columns out of `audit_auditentry` — a
/// document's history (Stage 4), the account's own (Stage 31) and a
/// note's (this stage) — and the first two had each written their own
/// class for it. A third copy was the moment to stop: the row is the
/// *trail's* shape, not a feature's.
///
/// `DocumentEvent` and `AccountEvent` are typedefs for this, so each
/// feature still says the name that reads best where it is used and
/// there is one definition underneath. The fields a given screen does
/// not use — a document's history has no target, because every row on
/// it is about that document — default to empty rather than being
/// absent, which is what lets one class serve all three.
///
/// ## What is deliberately absent
///
/// Everything but the event, the time, what it was about and where the
/// request came from. `audit.AuditEntry` has **no free-text column** — a
/// `details` field is where somebody eventually puts a document number —
/// so there is nothing else to show, and a row here that named *which*
/// document was revealed would be a second copy of the thing the trail
/// exists to protect.
class TrailEvent {
  const TrailEvent({
    required this.event,
    required this.at,
    this.label = '',
    this.targetKind = '',
    this.targetId = '',
    this.sourceAddress = '',
  });

  /// The server's stable name for it: `signed_in`, `share_resolved`.
  ///
  /// The words come from this, in the reader's own language
  /// (`EventLabels`), because an entry is written once and read later —
  /// possibly after the reader has switched language.
  final String event;

  /// The server's English, used only for an event this build has never
  /// heard of. A newer server's event should read as its own sentence
  /// rather than as a machine value.
  final String label;

  /// What it was about — `document`, `note`, `recording` — and which one.
  /// A kind and a row id, never a name.
  final String targetKind;
  final String targetId;

  /// Where the request came from, for the two events where that is the
  /// point of the entry: a share link being opened, and a sign-in being
  /// refused. Empty everywhere else, because an address is personal data
  /// and collecting it to no purpose is not done.
  final String sourceAddress;

  final DateTime at;

  /// The one a person is meant to notice.
  ///
  /// Somebody else's verified Google account asked this installation for
  /// this account, and was turned away (Stage 30). Shown with a warning
  /// tone for the same reason a revealed document number is: the point of
  /// keeping a trail is that an entry somebody does not recognise stands
  /// out from the ones they do.
  bool get isRefusal => event == 'sign_in_refused';

  /// Somebody opened a link this account handed out.
  bool get isShare => event.startsWith('share_');

  /// This account looked at a document number.
  bool get isReveal => event == 'document_revealed';
}

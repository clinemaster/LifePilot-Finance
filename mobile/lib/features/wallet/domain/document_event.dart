import '../../../core/audit/trail_event.dart';

export '../../../core/audit/trail_event.dart' show TrailEvent;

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
///
/// Since Stage 36 this is a **typedef** for `TrailEvent`: a
/// document's history, the account's and a note's are the same four
/// columns of `audit_auditentry`, and two of the three had each
/// grown a class of their own. The name stays because it is the one
/// that reads best on this screen.
typedef DocumentEvent = TrailEvent;

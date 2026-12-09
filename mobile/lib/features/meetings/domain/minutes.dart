import 'package:material_ui/material_ui.dart';

import '../../../core/design_system/design_system.dart';
import '../../../core/l10n/strings.dart';

/// What kind of thing an item is.
///
/// Three, and `risk` is one of them because a meeting whose minutes record
/// four decisions and no unresolved concerns is a meeting nobody will
/// revisit. The thing left hanging is usually the thing worth finding
/// later.
enum ItemKind {
  decision,
  action,
  risk;

  static ItemKind fromName(String? value) => switch (value) {
    'action' => ItemKind.action,
    'risk' => ItemKind.risk,
    _ => ItemKind.decision,
  };

  String get wire => name;

  /// The order they are read in, which is the server's order too:
  /// decisions are what the meeting *was*, actions are what happens as a
  /// result, and risks last because a list opening with them would read as
  /// a list of problems rather than a record of a meeting.
  static const List<ItemKind> readingOrder = [
    ItemKind.decision,
    ItemKind.action,
    ItemKind.risk,
  ];

  String label(AppStrings strings) => switch (this) {
    ItemKind.decision => strings.meetKindDecision,
    ItemKind.action => strings.meetKindAction,
    ItemKind.risk => strings.meetKindRisk,
  };

  /// The heading a group of them sits under.
  String heading(AppStrings strings) => switch (this) {
    ItemKind.decision => strings.meetDecisions,
    ItemKind.action => strings.meetActions,
    ItemKind.risk => strings.meetRisks,
  };

  IconData get icon => switch (this) {
    ItemKind.decision => AppIcons.check,
    ItemKind.action => AppIcons.reminder,
    ItemKind.risk => AppIcons.warning,
  };
}

/// Whether anybody has dealt with an item.
///
/// `dropped` is a state and **not** a deletion, which is the whole reason
/// there are three: an action somebody decided not to do is part of the
/// record of the meeting, and an item that vanished would leave the minutes
/// saying the thing was never raised.
enum ItemState {
  open,
  done,
  dropped;

  static ItemState fromName(String? value) => switch (value) {
    'done' => ItemState.done,
    'dropped' => ItemState.dropped,
    _ => ItemState.open,
  };

  String get wire => name;

  String label(AppStrings strings) => switch (this) {
    ItemState.open => strings.meetStateOpen,
    ItemState.done => strings.meetStateDone,
    ItemState.dropped => strings.meetStateDropped,
  };
}

/// The segment an item came from.
///
/// **Not optional.** The server drops an item whose citation it cannot
/// resolve before storing it, so an item without one never reaches the app
/// — which is why this field is non-nullable here and why a screen may draw
/// *"this is what was said"* without checking first.
///
/// It carries the segment's own [text] rather than only an index, because
/// the point of a citation is that the reader can check it, and a client
/// that needed another request per item would show it for none of them.
class ItemSource {
  const ItemSource({
    required this.segmentIndex,
    required this.startMs,
    required this.endMs,
    required this.text,
    this.speakerLabel = '',
  });

  final int segmentIndex;
  final int startMs;
  final int endMs;
  final String speakerLabel;

  /// What was actually said. The evidence.
  final String text;
}

/// One decision, action or risk — and the sentence it came from.
class MinutesItem {
  const MinutesItem({
    required this.id,
    required this.kind,
    required this.text,
    required this.source,
    this.responsibleName = '',
    this.dueOn,
    this.state = ItemState.open,
    this.isEdited = false,
  });

  final String id;
  final ItemKind kind;
  final String text;

  /// A name **as spoken in the meeting**, never an account. Nothing in this
  /// product resolves it to a person: being wrong about which Juma in a
  /// document people act on is worse than leaving it as written, and a
  /// reviewer who sees a blank fills it in from the citation in one tap.
  final String responsibleName;

  /// A date, not a timestamp: *"by Friday"* is a day.
  final DateTime? dueOn;

  final ItemState state;

  /// Whether a person has corrected this one. Shown, because a reader
  /// deciding whether to trust a line is entitled to know whether a human
  /// or a model wrote it.
  final bool isEdited;

  final ItemSource source;

  bool get hasResponsible => responsibleName.trim().isNotEmpty;

  MinutesItem copyWith({
    String? text,
    ItemKind? kind,
    String? responsibleName,
    DateTime? dueOn,
    bool clearDue = false,
    ItemState? state,
    bool? isEdited,
  }) => MinutesItem(
    id: id,
    kind: kind ?? this.kind,
    text: text ?? this.text,
    responsibleName: responsibleName ?? this.responsibleName,
    dueOn: clearDue ? null : (dueOn ?? this.dueOn),
    state: state ?? this.state,
    isEdited: isEdited ?? this.isEdited,
    source: source,
  );

  // **No `==` on identity alone.**
  //
  // An id-only `==` is tempting on a model like this and is wrong for one
  // held as provider state: Riverpod compares the old value with the new
  // one and notifies nobody when they are equal, so a recording whose
  // transcription state had just changed from `none` to `done` compared
  // **equal** to itself and the screen kept drawing *Not transcribed*.
  //
  // Found by a test that tapped *Transcribe*, saw the provider hold the
  // new state, and watched the screen show the old one. Default identity
  // equality is what a provider wants: a new instance is new state.
}

/// How many of each, and how many actions nobody has dealt with.
///
/// **The server's figures.** A client folding over items to count them is
/// the Dart-side defect Rule 1 exists to name, and
/// `test/meetings/architecture_test.dart` fails the build for it.
class MinutesCounts {
  const MinutesCounts({
    this.decision = 0,
    this.action = 0,
    this.risk = 0,
    this.total = 0,
    this.openActions = 0,
  });

  final int decision;
  final int action;
  final int risk;
  final int total;
  final int openActions;

  int of(ItemKind kind) => switch (kind) {
    ItemKind.decision => decision,
    ItemKind.action => action,
    ItemKind.risk => risk,
  };

  bool get isEmpty => total == 0;
}

/// A draft set of minutes, or an approved one.
class Minutes {
  const Minutes({
    required this.id,
    required this.recordingId,
    required this.state,
    required this.body,
    required this.counts,
    required this.items,
    this.provider = '',
    this.model = '',
    this.language = '',
    this.generatedAt,
    this.approvedAt,
    this.noteId,
    this.updatedAt,
  });

  final String id;
  final String recordingId;

  /// `draft` or `approved`. A string rather than an enum of two, because
  /// the only question anybody asks of it is [isApproved] and a two-value
  /// enum would be ceremony.
  final String state;

  /// Markdown, and the reviewer's own words. Starts **empty**: the
  /// extractive drafter can find what was said, and only somebody who was
  /// there can say what the meeting was about.
  final String body;

  final MinutesCounts counts;
  final List<MinutesItem> items;

  final String provider;
  final String model;

  /// What the draft was written in — from the transcript, not from the
  /// reader's language. A Kiswahili meeting stays in Kiswahili when an
  /// English speaker opens it, because translating what was said would be
  /// rewriting it.
  final String language;

  final DateTime? generatedAt;
  final DateTime? approvedAt;

  /// The note approval made. What turns *"an approved minute appears in
  /// Notepad"* into something a tap can reach.
  final String? noteId;

  final DateTime? updatedAt;

  bool get isApproved => state == 'approved';

  bool get hasNote => noteId != null && noteId!.isNotEmpty;

  /// Whether the body or the items may still be changed.
  ///
  /// False once approved: a note has been made from these and people may
  /// have acted on it, so the server refuses an edit and the screen must
  /// not offer one.
  bool get isEditable => !isApproved;

  List<MinutesItem> ofKind(ItemKind kind) => [
    for (final item in items)
      if (item.kind == kind) item,
  ];

  Minutes copyWith({
    String? body,
    String? state,
    List<MinutesItem>? items,
    MinutesCounts? counts,
    DateTime? approvedAt,
    String? noteId,
  }) => Minutes(
    id: id,
    recordingId: recordingId,
    state: state ?? this.state,
    body: body ?? this.body,
    counts: counts ?? this.counts,
    items: items ?? this.items,
    provider: provider,
    model: model,
    language: language,
    generatedAt: generatedAt,
    approvedAt: approvedAt ?? this.approvedAt,
    noteId: noteId ?? this.noteId,
    updatedAt: updatedAt,
  );

  // **No `==` on identity alone.**
  //
  // An id-only `==` is tempting on a model like this and is wrong for one
  // held as provider state: Riverpod compares the old value with the new
  // one and notifies nobody when they are equal, so a recording whose
  // transcription state had just changed from `none` to `done` compared
  // **equal** to itself and the screen kept drawing *Not transcribed*.
  //
  // Found by a test that tapped *Transcribe*, saw the provider hold the
  // new state, and watched the screen show the old one. Default identity
  // equality is what a provider wants: a new instance is new state.
}

/// What approval produced.
class Approval {
  const Approval({
    required this.minutes,
    required this.noteId,
    required this.wasAlreadyApproved,
  });

  final Minutes minutes;

  /// The note in the Notepad. A tap away.
  final String noteId;

  /// True when this call found an approval that had already happened,
  /// which is the ordinary result of a retry rather than a problem.
  final bool wasAlreadyApproved;
}

/// One change to one item.
///
/// Partial on purpose, and with **no way to create one**: the server will
/// not accept an item without a citation, and an item a person typed would
/// be the only row in the minutes nobody can check. Somebody who wants to
/// add something writes it in the body.
class ItemEdit {
  const ItemEdit({
    required this.id,
    this.text,
    this.kind,
    this.responsibleName,
    this.dueOn,
    this.clearDue = false,
    this.state,
  });

  final String id;
  final String? text;
  final ItemKind? kind;
  final String? responsibleName;
  final DateTime? dueOn;
  final bool clearDue;
  final ItemState? state;

  Map<String, Object?> toJson() => {
    'id': int.tryParse(id) ?? id,
    if (text != null) 'text': text,
    if (kind != null) 'kind': kind!.wire,
    if (responsibleName != null) 'responsible_name': responsibleName,
    if (clearDue)
      'due_on': null
    else if (dueOn != null)
      'due_on': _day(dueOn!),
    if (state != null) 'state': state!.wire,
  };

  static String _day(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}

/// What an export may be asked for.
///
/// Two, and decision **D78** is why there is no third: a PDF needs a
/// rendering dependency on the server, and markdown and text open
/// everywhere and are what somebody pastes into an email.
enum ExportFormat {
  markdown('md'),
  text('txt');

  const ExportFormat(this.wire);

  final String wire;

  String label(AppStrings strings) => switch (this) {
    ExportFormat.markdown => strings.meetExportMarkdown,
    ExportFormat.text => strings.meetExportText,
  };
}

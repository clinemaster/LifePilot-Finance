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
  /// Release 2 Phase Q. What the meeting turned its attention to — §3's
  /// *agenda items, where identifiable* — and what was said under it that
  /// a reader should not miss.
  ///
  /// Both are **items with citations**, like the three that existed, and
  /// that is the server's decision rather than this file's: §11 asks that
  /// AI-generated content link to transcript evidence, and an item is the
  /// only shape that carries any.
  topic,
  point,
  decision,
  action,
  risk;

  static ItemKind fromName(String? value) => switch (value) {
    'action' => ItemKind.action,
    'risk' => ItemKind.risk,
    'topic' => ItemKind.topic,
    'point' => ItemKind.point,
    _ => ItemKind.decision,
  };

  String get wire => name;

  /// The order they are read in, which is the server's order too: topics
  /// are what the meeting was *about*, points are what was said under
  /// them, decisions are what the meeting *was*, actions are what happens
  /// as a result, and risks last because a list opening with them would
  /// read as a list of problems rather than a record of a meeting.
  ///
  /// The last three keep the order Phase 2 gave them, so an existing set
  /// of minutes reads exactly as it did with two new sections above it.
  static const List<ItemKind> readingOrder = [
    ItemKind.topic,
    ItemKind.point,
    ItemKind.decision,
    ItemKind.action,
    ItemKind.risk,
  ];

  String label(AppStrings strings) => switch (this) {
    ItemKind.topic => strings.meetKindTopic,
    ItemKind.point => strings.meetKindPoint,
    ItemKind.decision => strings.meetKindDecision,
    ItemKind.action => strings.meetKindAction,
    ItemKind.risk => strings.meetKindRisk,
  };

  /// The heading a group of them sits under.
  String heading(AppStrings strings) => switch (this) {
    ItemKind.topic => strings.meetTopics,
    ItemKind.point => strings.meetPoints,
    ItemKind.decision => strings.meetDecisions,
    ItemKind.action => strings.meetActions,
    ItemKind.risk => strings.meetRisks,
  };

  IconData get icon => switch (this) {
    ItemKind.topic => AppIcons.textRead,
    ItemKind.point => AppIcons.info,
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
/// Whether a person has checked an extracted item.
///
/// Release 2 Phase Q, §4 and §5 of the Phase 3 directive. **Not the same
/// question as `ItemState`**, and a screen that showed one as the other
/// would lose exactly what §11 is about: an action nobody has verified and
/// an action nobody has started are both `open`.
enum ItemReview {
  /// Nobody has looked at it. What every extracted item starts as, and
  /// what no provider can change — the server discards a review a draft
  /// arrives with, so a value other than this was set by the owner.
  pending,

  /// A person read it and says it is right.
  confirmed,

  /// A person read it and says it is not.
  ///
  /// The row is kept rather than deleted, which is `ItemState.dropped`'s
  /// argument one level up: an item a model invented and a person struck
  /// out is evidence about the model.
  rejected;

  static ItemReview fromName(String? value) => switch (value) {
    'confirmed' => ItemReview.confirmed,
    'rejected' => ItemReview.rejected,
    _ => ItemReview.pending,
  };

  String get wire => name;

  bool get isChecked => this != ItemReview.pending;

  String label(AppStrings strings) => switch (this) {
    ItemReview.pending => strings.meetReviewPending,
    ItemReview.confirmed => strings.meetReviewConfirmed,
    ItemReview.rejected => strings.meetReviewRejected,
  };
}

/// How much an action matters, where anybody has said.
///
/// §5's *priority, where supported*. **No provider sets this**: the
/// server discards a priority a draft arrives with, because deciding what
/// matters to somebody else is not a model's to do.
enum ItemPriority {
  low,
  normal,
  high;

  static ItemPriority fromName(String? value) => switch (value) {
    'low' => ItemPriority.low,
    'high' => ItemPriority.high,
    _ => ItemPriority.normal,
  };

  String get wire => name;

  String label(AppStrings strings) => switch (this) {
    ItemPriority.low => strings.meetPriorityLow,
    ItemPriority.normal => strings.meetPriorityNormal,
    ItemPriority.high => strings.meetPriorityHigh,
  };
}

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
    this.detail = '',
    this.topic = '',
    this.priority = ItemPriority.normal,
    this.review = ItemReview.pending,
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

  /// §4's description: the paragraph under the title, where somebody has
  /// written one. Empty is the ordinary case — the shipped provider
  /// composes no prose.
  final String detail;

  /// §4's related topic: the heading this is filed under, as a label
  /// rather than a key. The server files an item under the heading last
  /// announced before it, which is the order things were said in and not
  /// an inference about what they meant.
  final String topic;

  final ItemPriority priority;

  /// §4 and §5's review status. See `ItemReview` on why this is not
  /// `state`.
  final ItemReview review;

  bool get hasResponsible => responsibleName.trim().isNotEmpty;

  bool get hasDetail => detail.trim().isNotEmpty;

  bool get hasTopic => topic.trim().isNotEmpty;

  /// Whether this still needs somebody to look at it.
  bool get needsReview => review == ItemReview.pending;

  MinutesItem copyWith({
    String? text,
    ItemKind? kind,
    String? responsibleName,
    DateTime? dueOn,
    bool clearDue = false,
    ItemState? state,
    bool? isEdited,
    String? detail,
    String? topic,
    ItemPriority? priority,
    ItemReview? review,
  }) => MinutesItem(
    id: id,
    kind: kind ?? this.kind,
    text: text ?? this.text,
    responsibleName: responsibleName ?? this.responsibleName,
    dueOn: clearDue ? null : (dueOn ?? this.dueOn),
    state: state ?? this.state,
    isEdited: isEdited ?? this.isEdited,
    source: source,
    detail: detail ?? this.detail,
    topic: topic ?? this.topic,
    priority: priority ?? this.priority,
    review: review ?? this.review,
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
    this.topic = 0,
    this.point = 0,
    this.decision = 0,
    this.action = 0,
    this.risk = 0,
    this.total = 0,
    this.openActions = 0,
    this.unreviewed = 0,
  });

  /// Release 2 Phase Q.
  final int topic;
  final int point;

  final int decision;
  final int action;
  final int risk;
  final int total;
  final int openActions;

  /// How much of this draft nobody has checked.
  ///
  /// Release 2 Phase Q, and the figure §11 exists for: a reader is
  /// entitled to know how much of what they are looking at is still a
  /// model's unverified output. The server's count, like every other here.
  final int unreviewed;

  int of(ItemKind kind) => switch (kind) {
    ItemKind.topic => topic,
    ItemKind.point => point,
    ItemKind.decision => decision,
    ItemKind.action => action,
    ItemKind.risk => risk,
  };

  bool get isEmpty => total == 0;

  /// Whether any of it is still unchecked, for a screen that wants to say
  /// so once rather than per item.
  bool get hasUnreviewed => unreviewed > 0;
}

/// A draft set of minutes, or an approved one.
class Minutes {
  const Minutes({
    required this.id,
    required this.recordingId,
    required this.state,
    required this.body,
    this.summary = '',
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

  /// §2's **detailed** summary. Markdown, and the reviewer's own words.
  /// Starts **empty**: the extractive drafter can find what was said, and
  /// only somebody who was there can say what the meeting was about.
  final String body;

  /// §2's **short** summary. Release 2 Phase Q.
  ///
  /// A field of its own rather than the first paragraph of [body],
  /// because a shortened long summary is not a short summary — it is a
  /// long summary with the end cut off. Both are editable, and a
  /// regeneration preserves whichever of them a person has written.
  final String summary;

  bool get hasSummary => summary.trim().isNotEmpty;

  bool get hasBody => body.trim().isNotEmpty;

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
    this.detail,
    this.topic,
    this.priority,
    this.review,
  });

  final String id;
  final String? text;
  final ItemKind? kind;
  final String? responsibleName;
  final DateTime? dueOn;
  final bool clearDue;
  final ItemState? state;

  /// Release 2 Phase Q. §4's description and topic, §5's priority, and
  /// the review status §4 and §5 both ask for.
  ///
  /// Null means *leave it*, which is every field here: this is a
  /// correction and not a replacement, so confirming an item does not
  /// also clear the description somebody wrote under it.
  final String? detail;
  final String? topic;
  final ItemPriority? priority;
  final ItemReview? review;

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
    if (detail != null) 'detail': detail,
    if (topic != null) 'topic': topic,
    if (priority != null) 'priority': priority!.wire,
    if (review != null) 'review': review!.wire,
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

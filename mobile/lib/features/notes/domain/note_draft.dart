import 'dart:convert';

/// Typing that has not been saved, held on this phone.
///
/// ## Why there are two drafts and not one
///
/// Decision **D74** asked for both halves, and they survive different
/// things:
///
/// - **This one, local.** Survives the app being killed, the battery
///   dying, and the aeroplane. It is written on a timer while somebody
///   types and costs nothing.
/// - **The server's** (`ServerDraft`). Survives a new phone, and is a
///   request — so it goes less often.
///
/// A local draft also covers the one case the server cannot: a note that
/// does not exist yet. There is no id to `PUT` a draft to until the first
/// save, so everything typed before that is only here.
///
/// ## Where it is kept, and why that is acceptable here
///
/// `KeyValueStore`, which is an unencrypted XML file on Android. Stage 5
/// refused to put a scan of a NIDA card there (decision D123) and this is
/// the same store — so the difference has to be stated rather than
/// assumed.
///
/// The difference is what the server does with the same data. A document
/// number is encrypted at rest and a scan is private to its owner, so a
/// plaintext copy on the phone would be a **downgrade** from the
/// protection the product promises. A note's body is deliberately stored
/// in the clear (decision **D128**, so that search can work), so a local
/// draft is the *same* posture rather than a worse one — and the thing it
/// buys is somebody's unsaved writing surviving a crash.
///
/// Decision **D136**. If D128 is ever reversed and note bodies are
/// encrypted, this has to move with it.
class NoteDraft {
  const NoteDraft({
    required this.title,
    required this.body,
    required this.savedAt,
    this.noteId,
    this.folderId,
  });

  /// Null for a note that has never been saved. That draft is the only
  /// copy of what somebody has written, which is why it is kept under its
  /// own key rather than in a list that could be trimmed.
  final String? noteId;

  final String title;
  final String body;
  final DateTime savedAt;

  /// Where a new note was going to be filed, so choosing a folder and
  /// then losing the app does not lose the choice too.
  final String? folderId;

  bool get isForANewNote => noteId == null;

  bool get isEmpty => title.trim().isEmpty && body.trim().isEmpty;

  /// Whether this says anything the given saved text does not.
  ///
  /// Asked before offering to restore: a draft identical to what is saved
  /// is a draft nobody needs to be asked about, which is what a save
  /// followed by one more autosave produces.
  bool differsFrom({required String title, required String body}) =>
      this.title != title || this.body != body;

  NoteDraft copyWith({
    String? title,
    String? body,
    DateTime? savedAt,
    String? folderId,
  }) => NoteDraft(
    noteId: noteId,
    title: title ?? this.title,
    body: body ?? this.body,
    savedAt: savedAt ?? this.savedAt,
    folderId: folderId ?? this.folderId,
  );

  Map<String, Object?> toJson() => {
    'note_id': noteId,
    'title': title,
    'body': body,
    'saved_at': savedAt.toIso8601String(),
    'folder_id': folderId,
  };

  static NoteDraft fromJson(Map<String, dynamic> json) => NoteDraft(
    noteId: json['note_id'] as String?,
    title: '${json['title'] ?? ''}',
    body: '${json['body'] ?? ''}',
    savedAt:
        DateTime.tryParse('${json['saved_at']}') ??
        DateTime.fromMillisecondsSinceEpoch(0),
    folderId: json['folder_id'] as String?,
  );

  /// For the store, which keeps one JSON object per key.
  String encode() => jsonEncode(toJson());

  static NoteDraft? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      // Unreadable state is treated as none: somebody loses a draft,
      // which is recoverable by typing, rather than meeting a crash on
      // opening an editor, which is not.
      return null;
    }
  }
}

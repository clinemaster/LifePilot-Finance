/// One word somebody files notes under.
///
/// Matched folded and shown as first typed — that rule lives on the
/// server (`notes/tags.py`), and this app never folds a tag itself: it
/// sends what was typed and shows what comes back. A client that lowered
/// a tag for display would show `nssf` to somebody who typed `NSSF`.
class NoteTag {
  const NoteTag({required this.id, required this.name, this.noteCount = 0});

  final String id;
  final String name;

  /// Live notes carrying it. A tag whose only note is in the bin reads as
  /// a tag with nothing in it, which is what it is.
  final int noteCount;

  bool get isUnused => noteCount == 0;
}

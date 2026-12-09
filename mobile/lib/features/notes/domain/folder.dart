import '../../../core/l10n/strings.dart';

/// A place to keep notes, inside another place if you like.
///
/// ## The shape of the tree arrives worked out
///
/// [depth] and [path] come from the server, which walks the tree once and
/// bounds the walk. An app that followed parent ids to build a breadcrumb
/// would be making a request per level and would hang on a tree that
/// somehow held a cycle. [Folder] holds the answer, not the walk.
class Folder {
  const Folder({
    required this.id,
    required this.name,
    required this.depth,
    this.parentId,
    this.path = const [],
    this.noteCount = 0,
    this.childCount = 0,
    this.deletedAt,
  });

  final String id;
  final String name;

  /// 1 for a folder at the top. The server counts it, so a client indents
  /// by it rather than sorting.
  final int depth;

  final String? parentId;

  /// The names from the root down, for a breadcrumb.
  final List<String> path;

  /// Live notes directly in it, and live folders directly under it.
  final int noteCount;
  final int childCount;

  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;

  bool get isEmpty => noteCount == 0 && childCount == 0;

  /// The breadcrumb as one line, for a row that has no room for a tree.
  String get trail => path.join(' / ');

  /// What a folder with nothing in it should say, so a tree does not show
  /// a bare zero.
  String summary(AppStrings strings) {
    if (isEmpty) return strings.folderEmpty;
    if (childCount == 0) return strings.folderNoteCount(noteCount);
    return '${strings.folderNoteCount(noteCount)}'
        ' · ${strings.folderChildCount(childCount)}';
  }
}

/// Every folder an account has, with the parts a tree view needs.
///
/// Built once from a flat list, because the server sends it flat: a tree
/// drawn from repeated lookups is a tree that is O(n squared) to draw and
/// impossible to test.
class FolderTree {
  FolderTree(List<Folder> folders)
    : all = List.unmodifiable(folders),
      _byParent = _group(folders);

  final List<Folder> all;
  final Map<String?, List<Folder>> _byParent;

  static Map<String?, List<Folder>> _group(List<Folder> folders) {
    final grouped = <String?, List<Folder>>{};
    for (final folder in folders) {
      grouped.putIfAbsent(folder.parentId, () => []).add(folder);
    }
    for (final children in grouped.values) {
      children.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    return grouped;
  }

  bool get isEmpty => all.isEmpty;

  List<Folder> get roots => childrenOf(null);

  List<Folder> childrenOf(String? parentId) =>
      List.unmodifiable(_byParent[parentId] ?? const []);

  Folder? byId(String? id) {
    if (id == null) return null;
    for (final folder in all) {
      if (folder.id == id) return folder;
    }
    return null;
  }

  /// Every folder in the order a sidebar draws them: a parent, then its
  /// children, then the next parent.
  ///
  /// Bounded by the server's own ceiling rather than trusting the data:
  /// a tree that somehow held a cycle would otherwise be an app that
  /// never finishes drawing.
  List<Folder> get flattened {
    final ordered = <Folder>[];

    void walk(String? parentId, int depth) {
      if (depth > maxDepth) return;
      for (final folder in childrenOf(parentId)) {
        ordered.add(folder);
        walk(folder.id, depth + 1);
      }
    }

    walk(null, 1);
    return List.unmodifiable(ordered);
  }

  /// The server's ceiling, which it sends with the list so a client can
  /// grey out "new subfolder" without holding a copy of the rule.
  int maxDepth = 8;

  /// Whether a folder may hold another one, which is the only thing a
  /// client decides about depth — and it decides it from the server's
  /// number.
  bool canNest(Folder folder) => folder.depth < maxDepth;
}

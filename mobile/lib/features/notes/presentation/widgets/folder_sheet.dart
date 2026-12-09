import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../providers/notes_providers.dart';
import 'notes_widgets.dart';

/// Which folder somebody picked, and whether they picked "none".
///
/// A record rather than a nullable id, because null already means
/// "cancelled" at a sheet's boundary and "the top level" is a real answer
/// that has to be told apart from it.
class FolderChoice {
  const FolderChoice.folder(this.folderId) : isTopLevel = false;

  const FolderChoice.topLevel() : folderId = null, isTopLevel = true;

  final String? folderId;
  final bool isTopLevel;
}

/// Choosing where a note goes, or where a folder goes.
///
/// The tree as the server sent it, indented by the depth it sent — and
/// **no folder** at the top, because an unfiled note is the ordinary case
/// and should be the easiest thing to pick.
abstract final class FolderSheet {
  const FolderSheet._();

  /// Returns null when the sheet was dismissed.
  ///
  /// [excluding] hides one folder and its descendants, which is what
  /// stops somebody choosing a parent that would make a cycle — the
  /// server refuses it anyway, and offering a choice that will be refused
  /// is worse than not offering it.
  static Future<FolderChoice?> show(
    BuildContext context, {
    String? selected,
    String? excluding,
  }) => AppBottomSheet.show<FolderChoice>(
    context,
    title: context.strings.noteFolderChoose,
    child: _Tree(
      selected: selected,
      excluding: excluding,
      // The top row means two different things depending on what is being
      // moved. "No folder" is where an unfiled **note** lives; "Top
      // level" is where a **folder** with no parent lives, and calling
      // that "no folder" would be calling a folder's own place nothing.
      isMovingAFolder: excluding != null,
    ),
  );
}

class _Tree extends ConsumerWidget {
  const _Tree({
    this.selected,
    this.excluding,
    this.isMovingAFolder = false,
  });

  final String? selected;
  final String? excluding;
  final bool isMovingAFolder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final tree = ref.watch(folderTreeProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () =>
                Navigator.of(context).pop(const FolderChoice.topLevel()),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              child: Row(
                children: [
                  Icon(
                    AppIcons.folderOpen,
                    size: AppIconSize.sm,
                    color: finance.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    isMovingAFolder
                        ? strings.folderMoveToTop
                        : strings.noteFolderNone,
                    style: AppTypography.bodyMedium.copyWith(
                      color: finance.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const AppDivider(),

          switch (tree) {
            AsyncData(:final value) when value.isEmpty => Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              child: Text(
                strings.foldersEmptyBody,
                style: AppTypography.bodySmall.copyWith(
                  color: finance.textSecondary,
                ),
              ),
            ),
            AsyncData(:final value) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final folder in value.flattened)
                  if (!_isHidden(folder.id, value))
                    FolderRow(
                      folder: folder,
                      isSelected: folder.id == selected,
                      onTap: () => Navigator.of(context).pop(
                        FolderChoice.folder(folder.id),
                      ),
                    ),
              ],
            ),
            _ => const Skeleton(height: 48, radius: AppRadius.sm),
          },
        ],
      ),
    );
  }

  /// Whether a folder is the one being moved, or inside it.
  ///
  /// Walked upwards rather than downwards, so the question is answered in
  /// the same bounded way the server answers it.
  bool _isHidden(String id, dynamic tree) {
    if (excluding == null) return false;
    if (id == excluding) return true;

    var current = tree.byId(id);
    var guard = 0;
    while (current != null && guard++ <= tree.maxDepth) {
      if (current.id == excluding) return true;
      current = tree.byId(current.parentId);
    }
    return false;
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../domain/folder.dart';
import '../../domain/notes_repository.dart';
import '../providers/notes_providers.dart';
import '../widgets/folder_sheet.dart';
import '../widgets/notes_widgets.dart';

/// The folder tree: making one, renaming one, moving one, deleting one.
///
/// ## A screen rather than a sheet
///
/// Moving a folder needs the tree visible while choosing where it goes,
/// and eight levels of indentation needs the width. A sheet would be a
/// tree in a third of a screen.
///
/// ## Nothing here decides what the tree may be
///
/// A cycle, a depth, a name — all the server's, each refused with a
/// sentence already written in the reader's language. What this screen
/// does is *not offer* a move that would be refused: the picker hides the
/// folder being moved and everything inside it, because offering a choice
/// that will be refused is worse than not offering it.
class FoldersScreen extends ConsumerWidget {
  const FoldersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final tree = ref.watch(folderTreeProvider);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.foldersTitle,
        showBack: true,
        actions: [
          AppIconButton(
            icon: AppIcons.add,
            tooltip: strings.folderNew,
            onPressed: () => _create(context, ref, parentId: null),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: SafeArea(
        child: switch (tree) {
          AsyncData(:final value) when value.isEmpty => _Empty(
            onCreate: () => _create(context, ref, parentId: null),
          ),
          AsyncData(:final value) => ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.md,
              AppSpacing.screenH,
              AppSpacing.xxxl,
            ),
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final folder in value.flattened)
                      FolderRow(
                        folder: folder,
                        // Tapping a folder shows what is in it, which is
                        // the list screen's job.
                        onTap: () {
                          ref
                              .read(noteQueryProvider.notifier)
                              .inFolder(folder.id);
                          context.pop();
                        },
                        onMore: () => _more(context, ref, folder, value),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                strings.foldersEmptyBody,
                style: AppTypography.caption.copyWith(
                  color: context.finance.textTertiary,
                ),
              ),
            ],
          ),
          AsyncError(:final error) => ErrorState(
            message: apiMessage(strings, error),
            onRetry: () => ref.invalidate(folderTreeProvider),
          ),
          _ => const LoadingState(),
        },
      ),
    );
  }

  Future<void> _more(
    BuildContext context,
    WidgetRef ref,
    Folder folder,
    FolderTree tree,
  ) async {
    final strings = context.strings;

    final chosen = await AppBottomSheet.show<String>(
      context,
      title: folder.name,
      child: Padding(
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
            _Action(
              icon: AppIcons.edit,
              label: strings.folderRename,
              value: 'rename',
            ),
            const AppDivider(),
            _Action(
              icon: AppIcons.folderOpen,
              label: strings.folderMove,
              value: 'move',
            ),
            // Only where the server would allow a child. The ceiling
            // travels with the folder list for exactly this.
            if (tree.canNest(folder)) ...[
              const AppDivider(),
              _Action(
                icon: AppIcons.add,
                label: strings.folderNew,
                value: 'child',
              ),
            ] else ...[
              const AppDivider(),
              // Said rather than silently missing: a menu with an option
              // absent and no reason given reads as a bug.
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: Text(
                  strings.folderDepthReached(tree.maxDepth),
                  style: AppTypography.caption.copyWith(
                    color: context.finance.textTertiary,
                  ),
                ),
              ),
            ],
            const AppDivider(),
            _Action(
              icon: AppIcons.delete,
              label: strings.folderDelete,
              value: 'delete',
              isDestructive: true,
            ),
          ],
        ),
      ),
    );

    if (chosen == null || !context.mounted) return;

    switch (chosen) {
      case 'rename':
        await _rename(context, ref, folder);
      case 'move':
        await _move(context, ref, folder);
      case 'child':
        await _create(context, ref, parentId: folder.id);
      case 'delete':
        await _delete(context, ref, folder);
    }
  }

  Future<void> _create(
    BuildContext context,
    WidgetRef ref, {
    required String? parentId,
  }) async {
    final name = await _askForAName(context);
    if (name == null || !context.mounted) return;

    await _attempt(
      context,
      () => ref.read(noteActionsProvider).createFolder(
        FolderEdit(name: name, parentId: parentId, moveToTop: parentId == null),
      ),
    );
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    Folder folder,
  ) async {
    final name = await _askForAName(context, initial: folder.name);
    if (name == null || !context.mounted) return;

    await _attempt(
      context,
      () => ref
          .read(noteActionsProvider)
          .updateFolder(folder.id, FolderEdit(name: name)),
    );
  }

  Future<void> _move(
    BuildContext context,
    WidgetRef ref,
    Folder folder,
  ) async {
    final chosen = await FolderSheet.show(
      context,
      selected: folder.parentId,
      // Itself and its own descendants, which is the move the server
      // refuses as a cycle.
      excluding: folder.id,
    );
    if (chosen == null || !context.mounted) return;

    await _attempt(
      context,
      () => ref.read(noteActionsProvider).updateFolder(
        folder.id,
        FolderEdit(
          parentId: chosen.folderId,
          moveToTop: chosen.isTopLevel,
        ),
      ),
    );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    Folder folder,
  ) async {
    final strings = context.strings;
    final confirmed = await AppDialog.confirm(
      context,
      title: strings.folderDelete,
      // Says what happens to what is inside, because "delete" on a folder
      // reads as "delete what is in it" to everybody who has used a
      // computer.
      message: strings.folderDeleteConfirm,
      confirmLabel: strings.folderDelete,
      cancelLabel: strings.actionCancel,
      isDestructive: true,
    );
    if (confirmed != true || !context.mounted) return;

    await _attempt(
      context,
      () => ref.read(noteActionsProvider).deleteFolder(folder.id),
      success: strings.folderDeleted,
    );
  }

  /// One dialogue for a name, used by create and rename.
  ///
  /// `AppDialog.prompt` rather than a hand-rolled `AlertDialog`: the
  /// first version of this disposed its controller while the dialog was
  /// still animating out, and put a text field in an unbounded box. Both
  /// are lifecycle and layout, which is what the design system is for.
  Future<String?> _askForAName(
    BuildContext context, {
    String initial = '',
  }) async {
    final strings = context.strings;

    final name = await AppDialog.prompt(
      context,
      title: initial.isEmpty ? strings.folderNew : strings.folderRename,
      label: strings.folderNameLabel,
      hint: strings.folderNameHint,
      initial: initial,
    );

    return (name ?? '').isEmpty ? null : name;
  }

  /// Runs a folder change and says what happened.
  ///
  /// One place, because every one of these can be refused by the server —
  /// a cycle, a depth, a name, a ceiling — and each refusal is a sentence
  /// already written in the reader's language.
  Future<void> _attempt(
    BuildContext context,
    Future<void> Function() change, {
    String? success,
  }) async {
    try {
      await change();
      if (context.mounted && success != null) {
        AppSnackbar.success(context, success);
      }
    } on Object catch (error) {
      if (context.mounted) {
        AppSnackbar.error(context, apiMessageIn(context, error));
      }
    }
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.value,
    this.isDestructive = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final ink = isDestructive ? finance.expenseText : finance.textPrimary;

    return InkWell(
      onTap: () => Navigator.of(context).pop(value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Row(
          children: [
            Icon(icon, size: AppIconSize.md, color: ink),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                label,
                style: AppTypography.bodyMedium.copyWith(color: ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.screenH),
        child: EmptyState(
          icon: AppIcons.folder,
          title: context.strings.foldersEmptyTitle,
          message: context.strings.foldersEmptyBody,
          actionLabel: context.strings.folderNew,
          onAction: onCreate,
        ),
      ),
    );
  }
}

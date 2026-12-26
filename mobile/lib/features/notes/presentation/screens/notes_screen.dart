import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/time/clock.dart';
import '../../domain/note.dart';
import '../providers/note_reminders.dart';
import '../providers/notes_providers.dart';
import '../widgets/notes_widgets.dart';
import '../../../voice/presentation/widgets/spoken_note_button.dart';

/// Everything somebody has written down, most recently touched first.
///
/// ## Why that order
///
/// A notepad is not an archive. What somebody wants is almost always the
/// thing they were last looking at, and the thing they cannot find by
/// scrolling they find by searching. That is the server's ordering, not a
/// sort applied here.
///
/// ## The bin is a filter, not a screen
///
/// Everything a deleted note needs — its body, a restore — the editor
/// already has, so the bin is a chip that asks for deleted notes and the
/// editor is where one comes back from.
class NotesScreen extends ConsumerWidget {
  const NotesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final page = ref.watch(noteListProvider);
    final query = ref.watch(noteQueryProvider);
    final notes = ref.read(noteQueryProvider.notifier);

    // Watched here because this is the screen that is open when a
    // reminder is set, and the scheduler's whole job is to notice.
    ref.watch(noteReminderSchedulerProvider);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.notesTitle,
        showBack: true,
        actions: [
          AppIconButton(
            icon: AppIcons.folder,
            tooltip: strings.notesFolders,
            onPressed: () => context.push(Routes.folders),
          ),
          // Phase 3, §4 and §5. Beside the keyboard rather than instead
          // of it: speaking is a way in, and the plus is still the way for
          // somebody who would rather type.
          const SpokenNoteButton(),
          AppIconButton(
            icon: AppIcons.add,
            tooltip: strings.noteNew,
            onPressed: () => context.push(Routes.noteNew),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenH,
                AppSpacing.md,
                AppSpacing.screenH,
                AppSpacing.md,
              ),
              child: SearchField(
                hint: strings.notesSearchHint,
                onChanged: notes.search,
              ),
            ),

            _Filters(),

            const SizedBox(height: AppSpacing.md),

            Expanded(
              child: switch (page) {
                AsyncData(:final value) when value.hasNothingYet =>
                  query.isFiltered || query.includeDeleted
                      ? _NoMatches(onClear: notes.clear)
                      : const _Empty(),
                AsyncData(:final value) => _List(page: value),
                AsyncError(:final error) => ErrorState(
                  title: strings.notesLoadFailedTitle,
                  message: apiMessage(strings, error),
                  onRetry: () => ref.invalidate(noteListProvider),
                ),
                _ => const _Loading(),
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// What the list is narrowed to.
///
/// The folders live on their own screen — a tree needs room — so what is
/// here is the four questions somebody asks without going anywhere:
/// everything, what is not filed, what has a reminder, and the bin.
class _Filters extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final query = ref.watch(noteQueryProvider);
    final notes = ref.read(noteQueryProvider.notifier);
    final tags = ref.watch(noteTagsProvider);

    final isPlain =
        !query.isFiltered && !query.includeDeleted;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenH),
      child: Row(
        children: [
          _Chip(
            label: strings.notesFilterAll,
            isSelected: isPlain,
            onTap: notes.clear,
          ),
          const SizedBox(width: AppSpacing.sm),
          _Chip(
            label: strings.notesFilterUnfiled,
            isSelected: query.unfiledOnly,
            onTap: () => notes.onlyUnfiled(!query.unfiledOnly),
          ),
          const SizedBox(width: AppSpacing.sm),
          _Chip(
            label: strings.notesFilterReminders,
            icon: AppIcons.reminder,
            isSelected: query.withReminderOnly,
            onTap: () => notes.onlyWithReminders(!query.withReminderOnly),
          ),
          const SizedBox(width: AppSpacing.sm),
          _Chip(
            label: strings.notesFilterBin,
            icon: AppIcons.bin,
            isSelected: query.includeDeleted,
            onTap: () => notes.showBin(!query.includeDeleted),
          ),

          // The tags the account actually has, which is the filter people
          // use once they have started tagging.
          if (tags case AsyncData(:final value))
            for (final tag in value) ...[
              const SizedBox(width: AppSpacing.sm),
              _Chip(
                label: tag.name,
                icon: AppIcons.tag,
                isSelected: query.tag == tag.name,
                onTap: () => notes.withTag(
                  query.tag == tag.name ? null : tag.name,
                ),
              ),
            ],
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: isSelected ? finance.infoSurface : finance.surfaceMuted,
        borderRadius: AppRadius.badgeAll,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.badgeAll,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: AppIconSize.sm,
                    color: isSelected
                        ? finance.infoText
                        : finance.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                ],
                Text(
                  label,
                  style: AppTypography.bodySmall.copyWith(
                    color: isSelected ? finance.infoText : finance.textSecondary,
                    fontWeight: isSelected
                        ? AppTypography.medium
                        : AppTypography.regular,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _List extends ConsumerWidget {
  const _List({required this.page});

  final NotePage page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(clockProvider)();

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(noteListProvider),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenH,
          0,
          AppSpacing.screenH,
          AppSpacing.xxxl,
        ),
        children: [
          for (final note in page.notes) ...[
            NoteCard(
              note: note,
              today: today,
              onTap: () => context.push(Routes.noteEditor(note.id)),
            ),
            const SizedBox(height: AppSpacing.md),
          ],

          if (page.total > page.count)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Text(
                // The server's figures, both of them. A "showing x of y"
                // a client worked out would be a client that had to know
                // the page size.
                context.strings.notesCount(page.total),
                textAlign: TextAlign.center,
                style: AppTypography.caption.copyWith(
                  color: context.finance.textTertiary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.screenH),
              child: EmptyState(
                icon: AppIcons.note,
                title: context.strings.notesEmptyTitle,
                message: context.strings.notesEmptyBody,
                actionLabel: context.strings.noteNew,
                onAction: () => context.push(Routes.noteNew),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoMatches extends StatelessWidget {
  const _NoMatches({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.screenH),
        child: EmptyState(
          icon: AppIcons.search,
          title: context.strings.notesNoMatchesTitle,
          message: context.strings.notesNoMatchesBody,
          actionLabel: context.strings.notesShowAll,
          onAction: onClear,
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return const SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.screenH),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Skeleton(height: 96, radius: AppRadius.card),
          SizedBox(height: AppSpacing.md),
          Skeleton(height: 96, radius: AppRadius.card),
          SizedBox(height: AppSpacing.md),
          Skeleton(height: 96, radius: AppRadius.card),
        ],
      ),
    );
  }
}

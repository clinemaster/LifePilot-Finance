import '../../../../core/audit/trail_event_row.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/time/clock.dart';
import '../providers/note_editor.dart';
import '../providers/notes_providers.dart';
import '../widgets/attach_sheet.dart';
import '../widgets/folder_sheet.dart';
import '../widgets/notes_widgets.dart';
import '../widgets/reminder_sheet.dart';
import '../../../voice/presentation/widgets/dictation_sheet.dart';

/// Writing a note, or correcting one.
///
/// ## Autosave is the feature, and recovery is what makes it safe
///
/// Typing is kept twice (decision D74): on this phone after half a
/// second, and on the server after three. Neither is the note — a draft
/// written into the body would leave nothing to recover *to* — so when
/// one is found on opening, it is **offered** rather than applied.
///
/// That banner is the whole of `DraftBanner` and the reason this screen
/// has a state machine rather than two text fields.
///
/// ## Saving is explicit
///
/// A save button, not a save-on-leave. Autosave keeps the typing; the
/// button is what turns typing into a note, and leaving without pressing
/// it keeps the draft rather than the half-written note.
class NoteEditorScreen extends ConsumerStatefulWidget {
  const NoteEditorScreen({super.key, this.noteId});

  /// Null for a new note.
  final String? noteId;

  bool get isNew => noteId == null;

  @override
  ConsumerState<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends ConsumerState<NoteEditorScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();

  /// What the controllers were last set to from the session, so that
  /// writing the session back into them does not fight the person typing.
  String _titleShown = '';
  String _bodyShown = '';

  @override
  void initState() {
    super.initState();
    // Opened here rather than in `build`: `build` runs again for every
    // keystroke, and `open` is idempotent only for the same id.
    Future.microtask(
      () => ref.read(noteEditorProvider.notifier).open(widget.noteId),
    );
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final session = ref.watch(noteEditorProvider);
    final editor = ref.read(noteEditorProvider.notifier);

    _syncFields(session);

    return PopScope(
      // Leaving writes the local draft at once, because the timer that
      // would have written it is about to be cancelled.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          editor.leaving();
          editor.close();
        }
      },
      child: Scaffold(
        appBar: AppTopBar(
          title: widget.isNew ? strings.noteNew : strings.notesTitle,
          showBack: true,
          subtitle: _status(context, session),
          actions: [
            if (session.noteId != null && !session.isDeleted)
              AppIconButton(
                icon: AppIcons.delete,
                tooltip: strings.noteDelete,
                onPressed: () => _delete(session.noteId!),
              ),
            const SizedBox(width: AppSpacing.sm),
          ],
        ),
        body: SafeArea(
          child: switch (session.state) {
            EditorState.opening => const LoadingState(),
            EditorState.gone => Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.screenH),
                child: EmptyState(
                  icon: AppIcons.note,
                  title: strings.noteGoneTitle,
                  message: strings.noteGoneBody,
                  actionLabel: strings.notesShowAll,
                  onAction: () => context.pop(),
                ),
              ),
            ),
            _ => _Editor(
              session: session,
              title: _title,
              body: _body,
              onSave: _save,
            ),
          },
        ),
      ),
    );
  }

  /// Keeps the text fields and the session in step without stealing the
  /// cursor.
  ///
  /// The session is the truth, but writing it into a controller on every
  /// rebuild would reset the selection mid-word. So a field is only
  /// written when the session's value is something this screen has not
  /// shown yet — which is what happens on open, on recovery and after a
  /// save, and never while somebody types.
  void _syncFields(EditorSession session) {
    if (session.title != _titleShown) {
      _titleShown = session.title;
      if (_title.text != session.title) _title.text = session.title;
    }
    if (session.body != _bodyShown) {
      _bodyShown = session.body;
      if (_body.text != session.body) _body.text = session.body;
    }
  }

  /// What the top bar says about where the typing stands.
  String? _status(BuildContext context, EditorSession session) {
    final strings = context.strings;
    final dates = DateLabels.of(context);

    return switch (session.state) {
      EditorState.saving => strings.noteSaving,
      EditorState.failed => strings.noteUnsaved,
      EditorState.dirty => strings.noteUnsaved,
      EditorState.settled when session.savedAt != null => strings.noteSavedAt(
        dates.timeLabel(session.savedAt!, ref.read(clockProvider)()),
      ),
      _ => null,
    };
  }

  Future<void> _save() async {
    final strings = context.strings;
    final session = ref.read(noteEditorProvider);

    if (session.isEmpty) {
      AppSnackbar.error(context, strings.noteEmpty);
      return;
    }

    final saved = await ref.read(noteEditorProvider.notifier).save();
    if (!mounted) return;

    if (saved == null) {
      // The failure is already in the session, and the fields still hold
      // what was typed — which is the behaviour worth being loud about.
      final failure = ref.read(noteEditorProvider).failure;
      AppSnackbar.error(
        context,
        failure.isEmpty ? strings.noteSaveFailed : failure,
      );
      return;
    }

    AppSnackbar.success(context, strings.noteSaved);
  }

  Future<void> _delete(String noteId) async {
    final strings = context.strings;
    final confirmed = await AppDialog.confirm(
      context,
      title: strings.noteDelete,
      message: strings.noteDeleteConfirm,
      confirmLabel: strings.noteDelete,
      cancelLabel: strings.actionCancel,
      isDestructive: true,
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(noteActionsProvider).delete(noteId);
      if (!mounted) return;
      ref.read(noteEditorProvider.notifier).close();
      AppSnackbar.success(context, strings.noteDeleted);
      context.pop();
    } on Object catch (error) {
      if (mounted) AppSnackbar.error(context, apiMessageIn(context, error));
    }
  }
}

class _Editor extends ConsumerWidget {
  const _Editor({
    required this.session,
    required this.title,
    required this.body,
    required this.onSave,
  });

  final EditorSession session;
  final TextEditingController title;
  final TextEditingController body;
  final Future<void> Function() onSave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final editor = ref.read(noteEditorProvider.notifier);
    final recovered = session.recovered;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.md,
        AppSpacing.screenH,
        AppSpacing.xxxl,
      ),
      children: [
        if (session.isDeleted) ...[
          _BinBanner(noteId: session.noteId!),
          const SizedBox(height: AppSpacing.md),
        ],

        if (recovered != null) ...[
          DraftBanner(
            savedAt: recovered.savedAt,
            onKeep: editor.keepRecovered,
            onDiscard: editor.discardRecovered,
          ),
          const SizedBox(height: AppSpacing.md),
        ],

        if (session.note?.source.isFromAMeeting ?? false) ...[
          Row(
            children: [
              Icon(
                AppIcons.textRead,
                size: AppIconSize.sm,
                color: finance.textSecondary,
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                strings.noteSourceMinutes,
                style: AppTypography.caption.copyWith(
                  color: finance.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
        ],

        AppTextField(
          label: strings.noteTitleHint,
          controller: title,
          suffix: DictationButton(
            controller: title,
            fieldLabel: strings.noteTitleHint,
          ),
          enabled: !session.isDeleted,
          onChanged: editor.onTitle,
        ),
        const SizedBox(height: AppSpacing.md),

        AppTextField(
          label: strings.noteBodyHint,
          controller: body,
          suffix: DictationButton(
            controller: body,
            fieldLabel: strings.noteBodyHint,
          ),
          enabled: !session.isDeleted,
          // Tall, because this is the field the screen is for. Not
          // unbounded: a `maxLines: null` inside a `ListView` grows
          // without limit and takes the scroll position with it.
          maxLines: 12,
          onChanged: editor.onBody,
        ),
        const SizedBox(height: AppSpacing.md),

        Text(
          strings.noteDraftKeptNote,
          style: AppTypography.caption.copyWith(color: finance.textTertiary),
        ),
        const SizedBox(height: AppSpacing.sectionGap),

        _FolderField(session: session),
        const SizedBox(height: AppSpacing.lg),

        TagField(tags: session.tags, onChanged: editor.onTags),
        const SizedBox(height: AppSpacing.lg),

        _ReminderField(session: session),
        const SizedBox(height: AppSpacing.sectionGap),

        if (session.noteId != null) ...[
          _Attachments(noteId: session.noteId!, session: session),
          const SizedBox(height: AppSpacing.sectionGap),
          // What has happened to this note (Stage 36, risk R79). Below
          // the attachments and above the save button: it is the
          // section a person reads rather than fills in.
          _History(noteId: session.noteId!),
          const SizedBox(height: AppSpacing.sectionGap),
        ],

        if (!session.isDeleted)
          AppButton.primary(
            label: strings.noteSave,
            isLoading: session.state == EditorState.saving,
            onPressed: session.state == EditorState.saving ? null : onSave,
          ),
      ],
    );
  }
}

/// What a note in the bin says, and the way back.
class _BinBanner extends ConsumerWidget {
  const _BinBanner({required this.noteId});

  final String noteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;

    return AppCard(
      background: finance.surfaceMuted,
      child: Row(
        children: [
          Icon(AppIcons.bin, size: AppIconSize.sm, color: finance.textSecondary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              strings.noteInBin,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
          ),
          AppButton.text(
            label: strings.noteRestore,
            size: AppButtonSize.small,
            onPressed: () async {
              try {
                await ref.read(noteActionsProvider).restore(noteId);
                if (!context.mounted) return;
                // Reopened, because the editor is holding a deleted note
                // and the restored one is a different answer.
                ref.read(noteEditorProvider.notifier).close();
                await ref.read(noteEditorProvider.notifier).open(noteId);
                if (context.mounted) {
                  AppSnackbar.success(context, strings.noteRestored);
                }
              } on Object catch (error) {
                if (context.mounted) {
                  AppSnackbar.error(context, apiMessageIn(context, error));
                }
              }
            },
          ),
        ],
      ),
    );
  }
}

class _FolderField extends ConsumerWidget {
  const _FolderField({required this.session});

  final EditorSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final tree = ref.watch(folderTreeProvider);

    final folder = switch (tree) {
      AsyncData(:final value) => value.byId(session.folderId),
      _ => null,
    };

    return _Field(
      label: strings.noteFolderLabel,
      icon: AppIcons.folder,
      value: folder?.trail ?? strings.noteFolderNone,
      isSet: folder != null,
      onTap: session.isDeleted
          ? null
          : () async {
              final chosen = await FolderSheet.show(
                context,
                selected: session.folderId,
              );
              if (chosen == null) return;
              ref
                  .read(noteEditorProvider.notifier)
                  .onFolder(chosen.isTopLevel ? null : chosen.folderId);
            },
    );
  }
}

class _ReminderField extends ConsumerWidget {
  const _ReminderField({required this.session});

  final EditorSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final dates = DateLabels.of(context);
    final when = session.remindAt;

    return _Field(
      label: strings.noteReminderLabel,
      icon: AppIcons.reminder,
      value: when == null
          ? strings.noteReminderNone
          : '${dates.full(when)} · ${dates.time(when)}',
      isSet: when != null,
      onTap: session.isDeleted
          ? null
          : () async {
              final chosen = await ReminderSheet.show(context, current: when);
              if (chosen == null) return;
              ref
                  .read(noteEditorProvider.notifier)
                  .onReminder(chosen.isCleared ? null : chosen.at);
            },
    );
  }
}

/// One tappable row: a label, what it is set to, and a chevron.
class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.icon,
    required this.value,
    required this.isSet,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final String value;
  final bool isSet;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Semantics(
      button: onTap != null,
      label: '$label: $value',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.cardAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Row(
            children: [
              Icon(icon, size: AppIconSize.md, color: finance.textSecondary),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: AppTypography.label.copyWith(
                        color: finance.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyMedium.copyWith(
                        color: isSet ? finance.textPrimary : finance.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                Icon(
                  AppIcons.chevronRight,
                  size: AppIconSize.sm,
                  color: finance.textTertiary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Attachments extends ConsumerWidget {
  const _Attachments({required this.noteId, required this.session});

  final String noteId;
  final EditorSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final attached = ref.watch(noteAttachmentsProvider(noteId));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: strings.noteAttachmentsLabel,
          actionLabel: session.isDeleted ? null : strings.noteAttach,
          onAction: session.isDeleted
              ? null
              : () => AttachSheet.show(context, noteId: noteId),
          padding: EdgeInsets.zero,
        ),
        const SizedBox(height: AppSpacing.md),
        AppCard(
          child: switch (attached) {
            AsyncData(:final value) when value.isEmpty => Text(
              strings.noteAttachNone,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
            AsyncData(:final value) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final attachment in value)
                  AttachmentRow(
                    attachment: attachment,
                    onRemove: session.isDeleted
                        ? null
                        : () => ref
                              .read(noteActionsProvider)
                              .detach(noteId, attachment.id),
                  ),
              ],
            ),
            AsyncError(:final error) => Text(
              apiMessage(strings, error),
              style: AppTypography.bodySmall.copyWith(
                color: finance.expenseText,
              ),
            ),
            _ => const Skeleton(height: 48, radius: AppRadius.sm),
          },
        ),
      ],
    );
  }
}

/// What has happened to this note.
///
/// Phase 2 Stage 36, closing risk **R79**. `GET /notes/{id}/activity/`
/// has answered since Stage 6 and nothing in the app asked it — the last
/// of the server's three activity endpoints to get a screen.
///
/// A note is the one record here somebody edits over and over, so *when
/// did I change this* is its own question; and because a note can be
/// attached to a document and shared through it, *what happened to it*
/// is not always something the owner did.
class _History extends ConsumerWidget {
  const _History({required this.noteId});

  final String noteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final history = ref.watch(noteActivityProvider(noteId));
    final today = ref.watch(clockProvider)();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: strings.noteHistoryLabel, padding: EdgeInsets.zero),
        const SizedBox(height: AppSpacing.md),
        AppCard(
          child: switch (history) {
            AsyncData(:final value) when value.isEmpty => Text(
              strings.noteHistoryNone,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
            AsyncData(:final value) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final event in value)
                  TrailEventRow(event: event, today: today),
              ],
            ),
            AsyncError(:final error) => Text(
              apiMessage(strings, error),
              style: AppTypography.bodySmall.copyWith(
                color: finance.expenseText,
              ),
            ),
            _ => Text(
              strings.stateLoading,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
          },
        ),
      ],
    );
  }
}

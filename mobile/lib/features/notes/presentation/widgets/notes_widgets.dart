import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../wallet/domain/expiry.dart';
import '../../domain/folder.dart';
import '../../domain/note.dart';
import '../../domain/note_attachment.dart';
import '../../domain/reminder_state.dart';

/// Where a note's reminder is, stated in words and colour.
///
/// The state is the **server's**. A client comparing a timestamp against
/// its own clock would be a client that disagrees with the server about
/// whether a reminder has arrived.
///
/// [ReminderState.none] renders nothing: most notes have no reminder, and
/// a grey "no reminder" chip on every row is noise pretending to be
/// information.
class ReminderBadge extends StatelessWidget {
  const ReminderBadge({
    required this.state,
    required this.days,
    super.key,
    this.compact = false,
  });

  final ReminderState state;
  final int? days;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (state == ReminderState.none) return const SizedBox.shrink();

    final strings = context.strings;

    return StatusIndicator(
      // The sentence when there is room: "In 3 days" is what somebody
      // needs; "Reminder set" is what it means.
      label: compact ? state.label(strings) : state.sentence(strings, days),
      tone: switch (state) {
        ReminderState.none => StatusTone.info,
        ReminderState.scheduled => StatusTone.pending,
        ReminderState.due => StatusTone.warning,
        ReminderState.sent => StatusTone.success,
      },
      compact: compact,
    );
  }
}

/// One note, as a row in the list.
///
/// Two lines of what was written and the things that distinguish it: the
/// folder, whether it came from a meeting, whether a document is attached,
/// whether a reminder is waiting, and whether there is typing that has not
/// been saved.
class NoteCard extends StatelessWidget {
  const NoteCard({
    required this.note,
    required this.onTap,
    required this.today,
    super.key,
  });

  final Note note;
  final VoidCallback onTap;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final dates = DateLabels.of(context);

    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (note.source.isFromAMeeting) ...[
                Icon(
                  AppIcons.textRead,
                  size: AppIconSize.sm,
                  color: finance.textSecondary,
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              Expanded(
                child: Text(
                  note.heading(strings),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleCard.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
              ),
              Text(
                dates.rowLabel(note.updatedAt ?? today, today),
                style: AppTypography.caption.copyWith(
                  color: finance.textTertiary,
                ),
              ),
            ],
          ),

          // The excerpt only when it is not already the heading, which it
          // is for a note with no title.
          if (note.hasTitle && note.excerpt.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              note.excerpt,
              // **One line, not two.** An excerpt on a list row is a hint
              // that there are words and roughly what they are, which is
              // the rule `DocumentCard`'s note line already follows — the
              // note itself is one tap away, and a second line of it cost
              // sixteen points on every row of the list.
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
          ],

          if (_hasAnythingToSay(note)) ...[
            // `xs` rather than `sm`: these marks are more of the row,
            // not a control under it.
            const SizedBox(height: AppSpacing.xs),
            // A wrap rather than a row: four marks and a Kiswahili
            // reminder sentence do not share a line on a narrow phone.
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (note.reminderState != ReminderState.none)
                  ReminderBadge(
                    state: note.reminderState,
                    days: note.daysUntilReminder,
                    compact: true,
                  ),
                if (note.hasDraft)
                  AppBadge(
                    label: strings.noteUnsaved,
                    tone: BadgeTone.warning,
                  ),
                if (note.folderName.isNotEmpty)
                  _Mark(icon: AppIcons.folder, label: note.folderName),
                if (note.documentCount > 0)
                  _Mark(
                    icon: AppIcons.file,
                    label: strings.noteAttachmentCount(note.documentCount),
                  ),
                for (final tag in note.tags.take(3))
                  _Mark(icon: AppIcons.tag, label: tag),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static bool _hasAnythingToSay(Note note) =>
      note.reminderState != ReminderState.none ||
      note.hasDraft ||
      note.folderName.isNotEmpty ||
      note.documentCount > 0 ||
      note.tags.isNotEmpty;
}

/// One small fact about a note: a folder, a tag, a count.
class _Mark extends StatelessWidget {
  const _Mark({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: AppIconSize.sm, color: finance.textTertiary),
        const SizedBox(width: AppSpacing.xxs),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 120),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.caption.copyWith(color: finance.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// One folder in the tree, indented by the depth the server sent.
class FolderRow extends StatelessWidget {
  const FolderRow({
    required this.folder,
    required this.onTap,
    super.key,
    this.onMore,
    this.isSelected = false,
  });

  final Folder folder;
  final VoidCallback onTap;
  final VoidCallback? onMore;
  final bool isSelected;

  /// How much one level indents by. Enough to read as nesting and small
  /// enough that eight levels still fit a 320pt phone, which is the
  /// constraint that decided it.
  static const double indentPerLevel = AppSpacing.md;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.only(
          left: (folder.depth - 1).clamp(0, 8) * indentPerLevel,
          top: AppSpacing.sm,
          bottom: AppSpacing.sm,
        ),
        child: Row(
          children: [
            Icon(
              AppIcons.folder,
              size: AppIconSize.sm,
              color: isSelected ? finance.infoText : finance.textSecondary,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    folder.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodyMedium.copyWith(
                      color: finance.textPrimary,
                      fontWeight: isSelected
                          ? AppTypography.medium
                          : AppTypography.regular,
                    ),
                  ),
                  Text(
                    folder.summary(strings),
                    style: AppTypography.caption.copyWith(
                      color: finance.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            if (onMore != null)
              AppIconButton(
                icon: AppIcons.more,
                tooltip: strings.actionMore,
                onPressed: onMore!,
              ),
          ],
        ),
      ),
    );
  }
}

/// The tags on a note, and a field to add one.
///
/// Nothing here folds or de-duplicates: that is the server's rule
/// (`notes/tags.py`), and an app that lowered a tag for display would show
/// `nssf` to somebody who typed `NSSF`.
class TagField extends StatefulWidget {
  const TagField({required this.tags, required this.onChanged, super.key});

  final List<String> tags;
  final ValueChanged<List<String>> onChanged;

  @override
  State<TagField> createState() => _TagFieldState();
}

class _TagFieldState extends State<TagField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _add() {
    final typed = _controller.text.trim();
    if (typed.isEmpty) return;

    // Sent as typed. The server decides whether this is a new tag or the
    // one that already exists under a different spelling.
    widget.onChanged([...widget.tags, typed]);
    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.tags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                for (final tag in widget.tags)
                  _RemovableTag(
                    label: tag,
                    onRemove: () => widget.onChanged(
                      widget.tags.where((kept) => kept != tag).toList(),
                    ),
                  ),
              ],
            ),
          ),
        AppTextField(
          label: strings.noteTagsLabel,
          hint: strings.noteTagsHint,
          controller: _controller,
          textInputAction: TextInputAction.done,
          onChanged: (_) {},
          suffix: AppIconButton(
            icon: AppIcons.add,
            tooltip: strings.noteTagsHint,
            onPressed: _add,
          ),
        ),
      ],
    );
  }
}

class _RemovableTag extends StatelessWidget {
  const _RemovableTag({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Material(
      color: finance.surfaceMuted,
      borderRadius: AppRadius.badgeAll,
      child: Padding(
        padding: const EdgeInsets.only(
          left: AppSpacing.md,
          right: AppSpacing.xs,
          top: AppSpacing.xxs,
          bottom: AppSpacing.xxs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
            const SizedBox(width: AppSpacing.xxs),
            // A tap target of its own, because removing the wrong tag is
            // annoying and the label is the thing being pointed at.
            InkWell(
              onTap: onRemove,
              customBorder: const CircleBorder(),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xxs),
                child: Semantics(
                  button: true,
                  label: '${context.strings.noteDetach} $label',
                  excludeSemantics: true,
                  child: Icon(
                    AppIcons.close,
                    size: AppIconSize.sm,
                    color: finance.textTertiary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A wallet document attached to a note.
class AttachmentRow extends StatelessWidget {
  const AttachmentRow({
    required this.attachment,
    super.key,
    this.onOpen,
    this.onRemove,
  });

  final NoteAttachment attachment;
  final VoidCallback? onOpen;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          children: [
            Icon(
              AppIcons.forDocumentKind(attachment.kind),
              size: AppIconSize.md,
              color: finance.textSecondary,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    attachment.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySmall.copyWith(
                      color: finance.textPrimary,
                    ),
                  ),
                  Text(
                    attachment.kindLabel,
                    style: AppTypography.caption.copyWith(
                      color: finance.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            // Only when there is something to say: a valid licence on a
            // note needs no badge, and an expired one does.
            if (attachment.needsAttention)
              StatusIndicator(
                label: attachment.expiryState.label(strings),
                tone: attachment.expiryState == ExpiryState.expired
                    ? StatusTone.error
                    : StatusTone.warning,
                compact: true,
              ),
            if (onRemove != null)
              AppIconButton(
                icon: AppIcons.close,
                tooltip: strings.noteDetach,
                onPressed: onRemove!,
              ),
          ],
        ),
      ),
    );
  }
}

/// What LifePilot kept while somebody was typing, offered back.
///
/// Offered rather than applied: silently replacing what somebody saved
/// with what they abandoned is the one way this feature could lose work.
class DraftBanner extends StatelessWidget {
  const DraftBanner({
    required this.savedAt,
    required this.onKeep,
    required this.onDiscard,
    super.key,
  });

  final DateTime savedAt;
  final VoidCallback onKeep;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final dates = DateLabels.of(context);

    return AppCard(
      background: finance.warningSurface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                AppIcons.warning,
                size: AppIconSize.sm,
                color: finance.warningText,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  strings.noteDraftFoundTitle,
                  style: AppTypography.titleCard.copyWith(
                    color: finance.warningText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            strings.noteDraftFoundBody,
            style: AppTypography.bodySmall.copyWith(color: finance.warningText),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            strings.noteDraftSavedAt(dates.timeLabel(savedAt, savedAt)),
            style: AppTypography.caption.copyWith(color: finance.warningText),
          ),
          const SizedBox(height: AppSpacing.md),
          // A wrap, because these two labels are sentences in Kiswahili
          // and do not share a line on a narrow phone.
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              AppButton.primary(
                label: strings.noteDraftKeep,
                size: AppButtonSize.small,
                onPressed: onKeep,
              ),
              AppButton.text(
                label: strings.noteDraftDiscard,
                size: AppButtonSize.small,
                onPressed: onDiscard,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

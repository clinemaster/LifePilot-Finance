import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../domain/language_hint.dart';
import '../../domain/transcript.dart';
import '../providers/transcript_editor.dart';
import '../widgets/meeting_widgets.dart';

/// What was said, editable.
///
/// ## The directive asks for *editable timestamped transcripts*
///
/// So every segment is a row with its time, its speaker where there is
/// one, and its words — and tapping the words opens a field over them.
/// Saving replaces the row with **what came back from the server**, which
/// is how an edit persists rather than appearing to.
///
/// ## Large text does not break this screen
///
/// Part of the acceptance gate, and the reason the segment row is a
/// `Column` of a time and a text rather than a `Row` with the time
/// beside it: at 2.0× text scale a timestamp and a sentence on one line
/// have nowhere to go. `test/meetings/layout_test.dart` sweeps this
/// screen across three widths, three text scales and both languages.
///
/// ## One editor at a time
///
/// Tapping a second segment closes the first, saving it. Two open fields
/// would mean two unsaved corrections and no way for somebody to tell
/// which one the keyboard belongs to.
class TranscriptScreen extends ConsumerStatefulWidget {
  const TranscriptScreen({required this.recordingId, super.key});

  final String recordingId;

  @override
  ConsumerState<TranscriptScreen> createState() => _TranscriptScreenState();
}

class _TranscriptScreenState extends ConsumerState<TranscriptScreen> {
  /// Which segment is open, by index. Null when none is.
  int? _editing;

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref
          .read(transcriptEditorProvider.notifier)
          .open(widget.recordingId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final state = ref.watch(transcriptEditorProvider);

    return Scaffold(
      appBar: AppTopBar(title: strings.meetTranscript, showBack: true),
      body: SafeArea(
        child: switch (state.status) {
          TranscriptStatus.loading => const LoadingState(),
          TranscriptStatus.failed => ErrorState(
            message: strings.meetTranscriptLoadFailed,
            onRetry: () =>
                ref.read(transcriptEditorProvider.notifier).refresh(),
          ),
          TranscriptStatus.working => _Waiting(message: state.message),
          TranscriptStatus.absent => _Absent(state: state),
          TranscriptStatus.ready => _Segments(
            state: state,
            editing: _editing,
            onOpen: (index) => setState(() => _editing = index),
            onClose: () => setState(() => _editing = null),
          ),
        },
      ),
    );
  }
}

/// Still being transcribed. The controller is polling; this says so.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: AppSpacing.lg),
            Text(
              strings.meetTranscribeRunning,
              style: AppTypography.titleSection,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              message.isEmpty ? strings.meetTranscribeWaitingWhy : message,
              style: AppTypography.bodySmall.copyWith(
                color: context.finance.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// There is no transcript, and the server's sentence says why.
class _Absent extends ConsumerWidget {
  const _Absent({required this.state});

  final TranscriptState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;

    return EmptyState(
      icon: AppIcons.transcript,
      title: strings.meetNoTranscript,
      message: state.message,
      // Offered only where asking again could change the answer, which
      // the controller decides from the refusal's code: *nothing was
      // said* will not change, and a button there would spend somebody's
      // allowance on the same answer.
      actionLabel: state.canRetry ? strings.actionRetry : null,
      actionIcon: AppIcons.refresh,
      onAction: state.canRetry
          ? () => ref.read(transcriptEditorProvider.notifier).refresh()
          : null,
    );
  }
}

class _Segments extends ConsumerWidget {
  const _Segments({
    required this.state,
    required this.editing,
    required this.onOpen,
    required this.onClose,
  });

  final TranscriptState state;
  final int? editing;
  final void Function(int index) onOpen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final page = state.page!;

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.md,
        AppSpacing.screenH,
        AppSpacing.xxxl,
      ),
      itemCount: page.segments.length + 1 + (page.hasMore ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) {
        if (index == 0) return _Header(page: page);

        final at = index - 1;
        if (at >= page.segments.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: AppButton(
              label: strings.meetMoreOfTranscript,
              onPressed: () =>
                  ref.read(transcriptEditorProvider.notifier).more(),
              variant: AppButtonVariant.text,
              isFullWidth: true,
            ),
          );
        }

        final segment = page.segments[at];
        return SegmentRow(
          segment: segment,
          isEditing: editing == segment.index,
          isSaving: state.savingIndex == segment.index,
          error: editing == segment.index ? state.saveError : '',
          onOpen: () => onOpen(segment.index),
          onCancel: onClose,
          onSave: (text) async {
            final stored = await ref
                .read(transcriptEditorProvider.notifier)
                .saveSegment(segment.index, text);
            // A refused edit stays open: dismissing it would look like it
            // had been saved.
            if (stored) onClose();
          },
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.page});

  final TranscriptPage page;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strings.meetTranscriptSummary(
              page.count,
              foundLanguageLabel(strings, page.language),
            ),
            style: AppTypography.bodySmall.copyWith(
              color: finance.textSecondary,
            ),
          ),
          if (page.wasTruncated) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              strings.meetTranscriptTruncated,
              style: AppTypography.caption.copyWith(color: finance.warning),
            ),
          ],
          const SizedBox(height: AppSpacing.xs),
          Text(
            strings.meetTapToCorrect,
            style: AppTypography.caption.copyWith(
              color: finance.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

/// One segment: its time, who said it, and what they said.
///
/// A `Column` and not a `Row`, deliberately — see the screen's docstring
/// on large text.
class SegmentRow extends StatefulWidget {
  const SegmentRow({
    required this.segment,
    required this.isEditing,
    required this.isSaving,
    required this.error,
    required this.onOpen,
    required this.onCancel,
    required this.onSave,
    super.key,
  });

  final TranscriptSegment segment;
  final bool isEditing;
  final bool isSaving;
  final String error;
  final VoidCallback onOpen;
  final VoidCallback onCancel;
  final Future<void> Function(String text) onSave;

  @override
  State<SegmentRow> createState() => _SegmentRowState();
}

class _SegmentRowState extends State<SegmentRow> {
  TextEditingController? _field;

  @override
  void didUpdateWidget(SegmentRow old) {
    super.didUpdateWidget(old);
    if (widget.isEditing && _field == null) {
      _field = TextEditingController(text: widget.segment.text);
    } else if (!widget.isEditing && _field != null) {
      _field!.dispose();
      _field = null;
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.isEditing) {
      _field = TextEditingController(text: widget.segment.text);
    }
  }

  @override
  void dispose() {
    _field?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final segment = widget.segment;

    return AppCard(
      onTap: widget.isEditing ? null : widget.onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // The timestamp and the speaker **wrap** rather than share
              // one line at any cost: *0:00 · Speaker 1 · Edited* is more
              // than a 320-wide card holds at 2.0x text, and three
              // unflexible `Text`s in a `Row` overflowed it by 58 pixels.
              // Ellipsis was not an option here — a half-printed speaker
              // label is worse than a second line.
              Expanded(
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      clockLabel(segment.startMs),
                      style: AppTypography.labelSmall.copyWith(
                        color: finance.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (segment.speakerLabel.isNotEmpty)
                      Text(
                        segment.speakerLabel,
                        style: AppTypography.labelSmall.copyWith(
                          color: finance.info,
                        ),
                      ),
                  ],
                ),
              ),
              if (segment.isEdited)
                Text(
                  strings.meetEdited,
                  style: AppTypography.caption.copyWith(
                    color: finance.textTertiary,
                  ),
                ),
              if (widget.isSaving)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),

          if (widget.isEditing) ...[
            AppTextField(
              controller: _field!,
              label: strings.meetCorrectThis,
              maxLines: 6,
              autofocus: true,
            ),
            if (widget.error.trim().isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                widget.error,
                style: AppTypography.caption.copyWith(color: finance.expense),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: strings.actionCancel,
                    onPressed: widget.onCancel,
                    variant: AppButtonVariant.text,
                    size: AppButtonSize.small,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: AppButton(
                    label: strings.actionSave,
                    onPressed: widget.isSaving
                        ? null
                        : () => widget.onSave(_field!.text),
                    size: AppButtonSize.small,
                  ),
                ),
              ],
            ),
          ] else
            Text(segment.text, style: AppTypography.bodyMedium),
        ],
      ),
    );
  }
}

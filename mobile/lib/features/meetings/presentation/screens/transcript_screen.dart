import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../domain/language_hint.dart';
import '../../domain/live.dart';
import '../../domain/transcript.dart';
import '../providers/playback.dart';
import '../providers/transcript_editor.dart';
import '../widgets/meeting_widgets.dart';
import '../widgets/player_bar.dart';
import '../widgets/transcript_sheets.dart';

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

  /// Release 2 Phase P, §8.
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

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
          TranscriptStatus.ready => Column(
            children: [
              // Above the list rather than in it, because it must not
              // scroll away: the point of it is to be reachable from the
              // line somebody is correcting, which may be line 300.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.screenH,
                  AppSpacing.md,
                  AppSpacing.screenH,
                  0,
                ),
                child: PlayerBar(
                  recordingId: widget.recordingId,
                  showTapHint: true,
                ),
              ),

              // §8. Below the player and above the lines, and it does not
              // scroll away for the same reason the player does not: a
              // search somebody has to scroll back to the top to change
              // is a search they use once.
              //
              // **Closes the open editor.** A field that stayed open
              // while the list beneath it was replaced would be saving a
              // correction into whichever line had taken its place.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.screenH,
                  AppSpacing.md,
                  AppSpacing.screenH,
                  0,
                ),
                child: SearchField(
                  controller: _search,
                  hint: strings.transcriptSearchHint,
                  onChanged: (words) {
                    setState(() => _editing = null);
                    ref.read(transcriptEditorProvider.notifier).find(words);
                  },
                ),
              ),
              Expanded(
                child: _Segments(
                  state: state,
                  // Whether the list is narrowed is a fact about the
                  // field, not about two counts: a page built before this
                  // phase carries `totalCount: 0`, and comparing the two
                  // would call every such transcript a search result.
                  searching: _search.text.trim().isNotEmpty,
                  editing: _editing,
                  onOpen: (index) => setState(() => _editing = index),
                  onClose: () => setState(() => _editing = null),
                ),
              ),
            ],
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
        padding: const EdgeInsets.all(AppSpacing.xl),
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
    required this.searching,
    required this.editing,
    required this.onOpen,
    required this.onClose,
  });

  final TranscriptState state;
  final bool searching;
  final int? editing;
  final void Function(int index) onOpen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final page = state.page!;

    // Watched here rather than inside the row, so one position change
    // rebuilds this list once instead of every row separately.
    final playhead = ref.watch(playbackProvider).head;
    final playingAt = playhead.isPlaying
        ? segmentAt([
            for (final one in page.segments) one.startMs,
          ], playhead.positionMs)
        : -1;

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
        if (index == 0) {
          // §8. A transcript that is narrowed says so where its summary
          // would be, because the summary describes the whole transcript
          // and what is below is not it.
          return searching
              ? _Matches(count: page.count)
              : _Header(page: page);
        }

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
          // Which line the playhead is inside, worked out from the starts
          // this page already has. `segmentAt` takes the numbers rather
          // than the segments so the arithmetic is testable on its own.
          isSpeaking:
              playingAt >= 0 && page.segments[playingAt].index == segment.index,
          onPlayFrom: () => ref
              .read(playbackProvider.notifier)
              .seekTo(segment.startMs, thenPlay: true),
          // Release 2 Phase N. Only for a line somebody has corrected:
          // the row shows the affordance only then, and offering the
          // sheet from a line with no history would open it onto a
          // sentence explaining that there is none.
          onShowHistory: segment.isEdited
              ? () => showSegmentHistory(
                  context,
                  transcriptId: page.transcriptId,
                  index: segment.index,
                )
              : null,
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

/// How many lines a search found, in place of the summary.
class _Matches extends StatelessWidget {
  const _Matches({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Text(
      context.strings.transcriptSearchCount(count),
      style: AppTypography.caption.copyWith(
        color: context.finance.textSecondary,
      ),
    ),
  );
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
    this.onShowHistory,
    required this.segment,
    required this.isEditing,
    required this.isSaving,
    required this.error,
    required this.onOpen,
    required this.onCancel,
    required this.onSave,
    this.isSpeaking = false,
    this.onPlayFrom,
    super.key,
  });

  final TranscriptSegment segment;
  final bool isEditing;
  final bool isSaving;
  final String error;
  final VoidCallback onOpen;
  final VoidCallback onCancel;
  final Future<void> Function(String text) onSave;

  /// Whether the playhead is inside this segment (Stage 19).
  ///
  /// Marked rather than scrolled to: a list that moved itself while
  /// somebody was reading it would take the screen away from them, and
  /// this screen exists for editing.
  final bool isSpeaking;

  /// Play from this segment's start. Null where there is no player —
  /// the row is used by the layout sweeps on its own.
  final VoidCallback? onPlayFrom;

  /// Opens the sheet showing every version of this line.
  ///
  /// Release 2 Phase N. Null where there is nothing to open it from —
  /// the layout sweeps use this row on its own, as they do for
  /// [onPlayFrom], and a line nobody has corrected shows no affordance
  /// anyway.
  final VoidCallback? onShowHistory;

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
                    // **The timestamp is the play control** (Stage 19).
                    //
                    // Not a second icon on every row: a transcript is
                    // forty rows of its own words, and forty play buttons
                    // is the overcrowding the directive asks us to avoid.
                    // Tapping a time to hear that moment is also what the
                    // number already means.
                    //
                    // The card's own tap still opens the editor, so the
                    // two affordances do not compete: a precise tap on
                    // the time plays, anywhere else edits.
                    _Clock(
                      startMs: segment.startMs,
                      isSpeaking: widget.isSpeaking,
                      onPlayFrom: widget.isEditing ? null : widget.onPlayFrom,
                    ),
                    if (segment.speakerLabel.isNotEmpty)
                      // Release 2 Phase N. The owner's name for this
                      // voice where they have given one, and the
                      // provider's label otherwise. `SpeakerVoice.shown`
                      // is the one place that fallback lives, because
                      // three screens ask the same question and a
                      // fallback written three times eventually differs.
                      Text(
                        SpeakerVoice(
                          label: segment.speakerLabel,
                          name: segment.speakerName,
                        ).shown(strings),
                        style: AppTypography.labelSmall.copyWith(
                          color: finance.info,
                        ),
                      ),
                  ],
                ),
              ),
              if (segment.isEdited)
                // Tappable since Phase N: *edited* is the one word on
                // this screen a reader may want to follow up, and what
                // it used to say is now recoverable. A line nobody has
                // corrected has no history to show, which is why this is
                // the only place the sheet opens from.
                GestureDetector(
                  onTap: widget.onShowHistory,
                  child: Text(
                    strings.meetEdited,
                    style: AppTypography.caption.copyWith(
                      color: finance.info,
                      decoration: TextDecoration.underline,
                    ),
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

/// A segment's start time, which is also how to hear it.
class _Clock extends StatelessWidget {
  const _Clock({
    required this.startMs,
    required this.isSpeaking,
    required this.onPlayFrom,
  });

  final int startMs;
  final bool isSpeaking;
  final VoidCallback? onPlayFrom;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    final label = Text(
      clockLabel(startMs),
      style: AppTypography.labelSmall.copyWith(
        // The line being spoken is marked on the **time**, which is the
        // one part of the row the eye is already using to follow along.
        // Not the body text: a highlight behind words somebody is about
        // to edit makes them harder to read, and this screen is for
        // editing.
        color: isSpeaking ? finance.info : finance.textSecondary,
        fontWeight: isSpeaking ? FontWeight.w700 : null,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

    if (onPlayFrom == null) return label;

    return Semantics(
      button: true,
      label: '${strings.meetPlay} ${clockLabel(startMs)}',
      child: InkWell(
        onTap: onPlayFrom,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: Padding(
          // A time label is a small target; this brings it to something a
          // thumb can hit without making the row taller.
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: AppSpacing.xxs,
          ),
          child: label,
        ),
      ),
    );
  }
}

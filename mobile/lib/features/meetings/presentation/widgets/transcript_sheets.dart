/// Two sheets over a transcript: who was speaking, and what a line used
/// to say.
///
/// Release 2 Phase N. Sheets rather than screens, deliberately — both
/// are read *about* the transcript and then dismissed, and pushing a
/// route would take the words off screen to talk about them. A route
/// would also need a sweep, an accessibility entry and a place in the
/// router's table, which is a lot of machinery for something somebody
/// looks at for four seconds.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../domain/live.dart';
import '../providers/meetings_providers.dart';

/// Show who was speaking, and let the owner put names to the voices.
Future<void> showSpeakers(
  BuildContext context,
  WidgetRef ref, {
  required String recordingId,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => _SpeakersSheet(recordingId: recordingId),
);

/// Show every version of one line.
Future<void> showSegmentHistory(
  BuildContext context, {
  required String transcriptId,
  required int index,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) =>
      _HistorySheet(transcriptId: transcriptId, index: index),
);

// --- who was speaking -------------------------------------------------

class _SpeakersSheet extends ConsumerStatefulWidget {
  const _SpeakersSheet({required this.recordingId});

  final String recordingId;

  @override
  ConsumerState<_SpeakersSheet> createState() => _SpeakersSheetState();
}

class _SpeakersSheetState extends ConsumerState<_SpeakersSheet> {
  late Future<List<SpeakerVoice>> _voices;

  /// One controller per label, made on first sight and disposed with the
  /// sheet. A map rather than a list because the labels are the identity
  /// and their order can change between reads.
  final Map<String, TextEditingController> _fields = {};

  String? _saving;

  @override
  void initState() {
    super.initState();
    _voices = ref
        .read(meetingsRepositoryProvider)
        .speakers(widget.recordingId);
  }

  @override
  void dispose() {
    for (final one in _fields.values) {
      one.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: AppSpacing.screenH,
          right: AppSpacing.screenH,
          bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.lg,
        ),
        child: FutureBuilder<List<SpeakerVoice>>(
          future: _voices,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  apiMessageIn(context, snapshot.error!),
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.expenseText,
                  ),
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Padding(
                padding: EdgeInsets.all(AppSpacing.xxxl),
                child: Center(child: CircularProgressIndicator()),
              );
            }

            final voices = snapshot.data!;

            return ListView(
              shrinkWrap: true,
              children: [
                Text(strings.speakersTitle, style: AppTypography.titleSection),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  strings.speakersIntro,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                // The boundary, said out loud on the screen where it
                // matters. Somebody typing a name here should know that
                // is all that is happening.
                Text(
                  strings.speakersNotIdentification,
                  style: AppTypography.caption.copyWith(
                    color: finance.textTertiary,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),

                if (voices.isEmpty)
                  Text(
                    strings.speakersNone,
                    style: AppTypography.bodySmall.copyWith(
                      color: finance.textSecondary,
                    ),
                  ),

                for (final voice in voices) ...[
                  _VoiceRow(
                    voice: voice,
                    controller: _fields.putIfAbsent(
                      voice.label,
                      () => TextEditingController(text: voice.name),
                    ),
                    isSaving: _saving == voice.label,
                    onSave: () => _save(voice.label),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _save(String label) async {
    final strings = context.strings;
    setState(() => _saving = label);

    try {
      await ref
          .read(meetingsRepositoryProvider)
          .nameSpeaker(
            widget.recordingId,
            label: label,
            name: _fields[label]?.text ?? '',
          );

      if (!mounted) return;
      AppSnackbar.success(context, strings.speakerSaved);
      // The transcript is re-read, because the names are drawn on it and
      // a sheet that saved without the lines changing underneath would
      // look like it had not worked. `recordingProvider` holds one
      // recording at a time rather than a family, so this invalidates
      // the one that is open — which is this one.
      ref.invalidate(recordingProvider);
      Navigator.of(context).maybePop();
    } catch (error) {
      if (!mounted) return;
      AppSnackbar.error(context, apiMessageIn(context, error));
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }
}

class _VoiceRow extends StatelessWidget {
  const _VoiceRow({
    required this.voice,
    required this.controller,
    required this.isSaving,
    required this.onSave,
  });

  final SpeakerVoice voice;
  final TextEditingController controller;
  final bool isSaving;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: AppTextField(
            controller: controller,
            label: strings.speakerUnnamed(voice.label),
            hint: strings.speakerName,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        AppButton(
          label: controller.text.trim().isEmpty
              ? strings.speakerClear
              : strings.speakerSave,
          variant: AppButtonVariant.secondary,
          isLoading: isSaving,
          onPressed: isSaving ? null : onSave,
        ),
      ],
    );
  }
}

// --- what a line used to say --------------------------------------------

class _HistorySheet extends ConsumerStatefulWidget {
  const _HistorySheet({required this.transcriptId, required this.index});

  final String transcriptId;
  final int index;

  @override
  ConsumerState<_HistorySheet> createState() => _HistorySheetState();
}

class _HistorySheetState extends ConsumerState<_HistorySheet> {
  late Future<SegmentHistory> _history;

  @override
  void initState() {
    super.initState();
    _history = ref
        .read(meetingsRepositoryProvider)
        .segmentHistory(widget.transcriptId, widget.index);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenH,
          0,
          AppSpacing.screenH,
          AppSpacing.lg,
        ),
        child: FutureBuilder<SegmentHistory>(
          future: _history,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  apiMessageIn(context, snapshot.error!),
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.expenseText,
                  ),
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Padding(
                padding: EdgeInsets.all(AppSpacing.xxxl),
                child: Center(child: CircularProgressIndicator()),
              );
            }

            final history = snapshot.data!;

            return ListView(
              shrinkWrap: true,
              children: [
                Text(strings.historyTitle, style: AppTypography.titleSection),
                const SizedBox(height: AppSpacing.lg),

                // No history is **one version**, not no words — and
                // saying so beats an empty list, which reads as a
                // failure.
                if (!history.hasHistory)
                  Text(
                    strings.historyNone,
                    style: AppTypography.bodySmall.copyWith(
                      color: finance.textSecondary,
                    ),
                  ),

                for (final revision in history.revisions) ...[
                  _RevisionRow(revision: revision),
                  const SizedBox(height: AppSpacing.md),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _RevisionRow extends StatelessWidget {
  const _RevisionRow({required this.revision});

  final SegmentRevision revision;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          revision.label(strings),
          style: AppTypography.labelSmall.copyWith(
            // The machine's original is marked differently from a
            // person's correction, because which of the two a reader is
            // looking at is the whole question the sheet answers.
            color: revision.isMachine ? finance.info : finance.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Text(revision.text, style: AppTypography.bodyMedium),
      ],
    );
  }
}

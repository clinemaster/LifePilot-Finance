import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../settings/presentation/widgets/settings_widgets.dart';
import '../../domain/language_hint.dart';
import '../../domain/meetings_repository.dart';
import '../../domain/recording.dart';
import '../../../../core/platform/open_link.dart';
import '../providers/meetings_providers.dart';
import '../widgets/export_sheet.dart';
import '../../../../core/api/failure_message.dart';
import '../widgets/meeting_widgets.dart';
import '../widgets/transcript_sheets.dart';
import '../widgets/player_bar.dart';

/// One meeting: what it was, what was said, what was decided.
///
/// The hub for a recording. Three rows that lead somewhere — the
/// transcript, the minutes, the audio — and each says what state it is in
/// rather than only its own name, because a row that says only its name is
/// a menu and a menu is one more tap for no information.
class RecordingDetailScreen extends ConsumerStatefulWidget {
  const RecordingDetailScreen({required this.recordingId, super.key});

  final String recordingId;

  @override
  ConsumerState<RecordingDetailScreen> createState() =>
      _RecordingDetailScreenState();
}

class _RecordingDetailScreenState
    extends ConsumerState<RecordingDetailScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(recordingProvider.notifier).open(widget.recordingId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final held = ref.watch(recordingProvider);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.meetOneTitle,
        showBack: true,
        actions: [
          if (held.value != null)
            AppIconButton(
              icon: AppIcons.more,
              tooltip: strings.actionMore,
              onPressed: () => _menu(held.value!),
            ),
        ],
      ),
      body: SafeArea(
        child: switch (held) {
          AsyncLoading() => const LoadingState(),
          AsyncError() => ErrorState(
            message: strings.meetLoadOneFailed,
            onRetry: () => ref.read(recordingProvider.notifier).refresh(),
          ),
          AsyncData(value: null) => const LoadingState(),
          AsyncData(:final value) => _Body(recording: value!),
        },
      ),
    );
  }

  /// File a meeting away, or take it back out.
  ///
  /// The server stamps the time, so this sends only the intent — a client
  /// that chose the moment could file a meeting away last year.
  Future<void> _archive(Recording recording) async {
    final strings = context.strings;

    try {
      await ref
          .read(meetingsRepositoryProvider)
          .describe(recording.id, archived: !recording.isArchived);

      if (!mounted) return;
      AppSnackbar.success(
        context,
        recording.isArchived ? strings.meetUnarchive : strings.meetArchived,
      );
      ref.read(recordingProvider.notifier).refresh();
      ref.read(recordingListProvider.notifier).refresh();
    } catch (error) {
      if (!mounted) return;
      AppSnackbar.error(context, apiMessageIn(context, error));
    }
  }

  Future<void> _menu(Recording recording) async {
    final strings = context.strings;

    final chosen = await AppBottomSheet.show<String>(
      context,
      title: strings.actionMore,
      child: Column(
        children: [
          SettingsRow(
            title: strings.meetRename,
            icon: AppIcons.edit,
            onTap: () => Navigator.of(context).pop('rename'),
          ),
          SettingsRow(
            title: strings.meetChangeLanguage,
            value: recording.languageHint.label(strings),
            icon: AppIcons.voice,
            onTap: () => Navigator.of(context).pop('language'),
          ),
          SettingsRow(
            title: strings.meetExport,
            icon: AppIcons.share,
            onTap: () => Navigator.of(context).pop('export'),
          ),
          // Release 2 Phase N. Only where there is a transcript to have
          // voices in: a sheet that opened to *this transcript does not
          // tell the voices apart* from a meeting with no transcript at
          // all would be answering the wrong question.
          if (recording.hasTranscript)
            SettingsRow(
              title: strings.speakersTitle,
              icon: AppIcons.voice,
              onTap: () => Navigator.of(context).pop('speakers'),
            ),
          SettingsRow(
            title: recording.isArchived
                ? strings.meetUnarchive
                : strings.meetArchive,
            icon: AppIcons.history,
            onTap: () => Navigator.of(context).pop('archive'),
          ),
          SettingsRow(
            title: strings.meetDeleteRecording,
            icon: AppIcons.delete,
            isDestructive: true,
            onTap: () => Navigator.of(context).pop('delete'),
          ),
        ],
      ),
    );
    if (!mounted || chosen == null) return;

    switch (chosen) {
      case 'rename':
        await _rename(recording);
      case 'language':
        await _changeLanguage(recording);
      case 'speakers':
        await showSpeakers(context, ref, recordingId: recording.id);
      case 'archive':
        await _archive(recording);
      case 'export':
        await showExportSheet(context, recording: recording);
      case 'delete':
        await _delete(recording);
    }
  }

  Future<void> _rename(Recording recording) async {
    final strings = context.strings;

    final name = await AppDialog.prompt(
      context,
      title: strings.meetRename,
      label: strings.meetWhatIsItAbout,
      initial: recording.title,
    );
    if (name == null || !mounted) return;

    await ref.read(recordingProvider.notifier).rename(title: name);
  }

  Future<void> _changeLanguage(Recording recording) async {
    final strings = context.strings;

    // Changing it after the fact matters: it is what the **next**
    // transcription is told, so a meeting transcribed as English and come
    // back as nonsense is fixed by changing this and asking again.
    final chosen = await AppBottomSheet.show<LanguageHint>(
      context,
      title: strings.meetWhichLanguage,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(
              strings.meetChangeLanguageWhy,
              style: AppTypography.bodySmall.copyWith(
                color: context.finance.textSecondary,
              ),
            ),
          ),
          for (final hint in LanguageHint.offered)
            SettingsRow(
              title: hint.label(strings),
              subtitle: hint.why(strings),
              trailing: recording.languageHint == hint
                  ? Icon(AppIcons.check, size: 18, color: context.finance.info)
                  : null,
              onTap: () => Navigator.of(context).pop(hint),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;

    await ref
        .read(recordingProvider.notifier)
        .rename(hint: LanguageHintChange(chosen));
  }

  Future<void> _delete(Recording recording) async {
    final strings = context.strings;

    final sure = await AppDialog.confirm(
      context,
      title: strings.meetDeleteRecording,
      message: strings.meetDeleteWhy,
      confirmLabel: strings.meetDeleteRecording,
      isDestructive: true,
      icon: AppIcons.delete,
    );
    if (sure != true || !mounted) return;

    await ref.read(recordingListProvider.notifier).remove(recording.id);
    if (mounted) context.pop();
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.recording});

  final Recording recording;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final dates = DateLabels.of(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.md,
        AppSpacing.screenH,
        AppSpacing.xxxl,
      ),
      children: [
        Text(recording.title, style: AppTypography.titleScreen),
        const SizedBox(height: AppSpacing.xs),
        Text(
          '${dates.full(recording.startedAt)} · '
          '${dates.time(recording.startedAt)} · '
          '${lengthLabel(strings, recording.durationMs)}',
          style: AppTypography.bodySmall.copyWith(
            color: finance.textSecondary,
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            // Release 2 Phase N. **First**, because it is the one state
            // to read: `status` is the server's derivation over the three
            // state columns, and the chips after it answer narrower
            // questions.
            _Pill(
              label: recording.status.label(strings),
              icon: AppIcons.meeting,
            ),
            if (recording.isArchived)
              _Pill(label: strings.meetArchived, icon: AppIcons.history),
            TranscriptionChip(state: recording.transcriptionState),
            if (recording.minutes case final summary?)
              MinutesChip(summary: summary),
            // Whether the audio left this server to be transcribed. Shown
            // beside the engine rather than buried, because *was my
            // meeting sent somewhere* is a question the owner is entitled
            // to answer without knowing a provider's name.
            if (recording.hasRemoteTranscript)
              _Pill(label: strings.meetSentOffsite, icon: AppIcons.upload),
            _Pill(
              label: recording.languageHint.label(strings),
              icon: AppIcons.voice,
            ),
            _Pill(
              label: recording.source.label(strings),
              icon: recording.source == RecordingSource.device
                  ? AppIcons.record
                  : AppIcons.upload,
            ),
          ],
        ),
        // Release 2 Phase N. What it was about, in the owner's own
        // words. Absent rather than shown empty: a labelled blank is a
        // reader wondering whether something failed to load.
        if (recording.description.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            strings.meetDescription,
            style: AppTypography.labelSmall.copyWith(
              color: finance.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(recording.description, style: AppTypography.bodyMedium),
        ],

        // When it ended, where somebody said. **Not** derived from the
        // audio's length: the two are separate facts, and the server
        // keeps them apart for that reason.
        if (recording.endedAt case final ended?) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            '${strings.meetEnded} · ${dates.time(ended)}',
            style: AppTypography.bodySmall.copyWith(
              color: finance.textSecondary,
            ),
          ),
        ],

        if (recording.isArchived) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            strings.meetArchivedNote,
            style: AppTypography.caption.copyWith(
              color: finance.textTertiary,
            ),
          ),
        ],

        const SizedBox(height: AppSpacing.sectionGap),

        // The consent stamp, shown rather than hidden. It is the owner's
        // own evidence about their own recording, and the one thing they
        // may later need to point at.
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: finance.surfaceMuted,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(AppIcons.check, size: 18, color: finance.income),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  strings.meetConsentRecordedAt(
                    dates.full(recording.consentAcknowledgedAt),
                    dates.time(recording.consentAcknowledgedAt),
                  ),
                  style: AppTypography.caption.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sectionGap),

        SectionHeader(title: strings.meetWhatWasSaid),
        const SizedBox(height: AppSpacing.sm),
        _TranscriptRow(recording: recording),
        const SizedBox(height: AppSpacing.sectionGap),

        SectionHeader(title: strings.meetWhatWasDecided),
        const SizedBox(height: AppSpacing.sm),
        _MinutesRow(recording: recording),
        const SizedBox(height: AppSpacing.sectionGap),

        SectionHeader(title: strings.meetTheAudio),
        const SizedBox(height: AppSpacing.sm),
        _AudioRow(recording: recording),

        // **Listening to it, before paying to transcribe it** (Stage 19).
        //
        // This is where the question *did it actually record?* gets
        // answered. It used to have no answer in the app at all: R58
        // says an unuploaded capture can be lost, and the one thing
        // somebody wants after a ninety-minute meeting is to hear thirty
        // seconds of it before spending a transcription on it.
        if (recording.isStored) ...[
          const SizedBox(height: AppSpacing.md),
          PlayerBar(recordingId: recording.id),
        ],
      ],
    );
  }
}

/// The transcript, and what to do about it not being there.
class _TranscriptRow extends ConsumerWidget {
  const _TranscriptRow({required this.recording});

  final Recording recording;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final state = recording.transcriptionState;

    if (state == TranscriptionState.done && recording.hasTranscript) {
      final summary = recording.transcript!;
      return AppCard(
        onTap: () => context.push(Routes.transcript(recording.id)),
        child: Row(
          children: [
            Icon(AppIcons.transcript, size: 20, color: context.finance.info),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(strings.meetReadTranscript, style: AppTypography.label),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    // The server's counts, and the language it **found** —
                    // which may differ from the hint, and saying so is
                    // information rather than an error.
                    strings.meetTranscriptSummary(
                      summary.segmentCount,
                      foundLanguageLabel(strings, summary.language),
                    ),
                    style: AppTypography.caption.copyWith(
                      color: context.finance.textSecondary,
                    ),
                  ),
                  if (summary.wasTruncated) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      strings.meetTranscriptTruncated,
                      style: AppTypography.caption.copyWith(
                        color: context.finance.warning,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Icon(
              AppIcons.chevronRight,
              size: 20,
              color: context.finance.textTertiary,
            ),
          ],
        ),
      );
    }

    return _Prompt(
      icon: AppIcons.transcript,
      title: state.label(strings),
      message: switch (state) {
        TranscriptionState.unsupported => strings.meetNothingSpokenWhy,
        TranscriptionState.failed => strings.meetTranscribeFailedWhy,
        TranscriptionState.queued ||
        TranscriptionState.running => strings.meetTranscribeWaitingWhy,
        _ => strings.meetTranscribeWhy,
      },
      // Offered only where asking again could change the answer. A *try
      // again* on *nothing was said* would spend the allowance on the
      // same answer.
      action: recording.mayBeTranscribed ? strings.meetTranscribe : null,
      onAction: recording.mayBeTranscribed
          ? () => _transcribe(context, ref)
          : null,
      isBusy: state.isWorking,
    );
  }

  Future<void> _transcribe(BuildContext context, WidgetRef ref) async {
    final refused = await ref.read(recordingProvider.notifier).transcribe();
    if (!context.mounted || refused == null) return;

    // The server's sentence, which already has the day's number in it
    // when that is what happened.
    AppSnackbar.error(context, refused.message);
  }
}

/// The minutes, and the two different things *there are none* can mean.
class _MinutesRow extends ConsumerWidget {
  const _MinutesRow({required this.recording});

  final Recording recording;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;

    if (recording.minutes case final summary?) {
      return AppCard(
        onTap: () => context.push(Routes.minutes(recording.id)),
        child: Row(
          children: [
            Icon(
              AppIcons.minutes,
              size: 20,
              color: summary.isApproved
                  ? context.finance.income
                  : context.finance.warning,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    summary.isApproved
                        ? strings.meetReadApproved
                        : strings.meetReviewDraft,
                    style: AppTypography.label,
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    strings.meetMinutesSummary(summary.total),
                    style: AppTypography.caption.copyWith(
                      color: context.finance.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              AppIcons.chevronRight,
              size: 20,
              color: context.finance.textTertiary,
            ),
          ],
        ),
      );
    }

    // No minutes. Which of two things to offer depends on whether there
    // is a transcript to draw them from — a different button, not a
    // different sentence.
    final ready = recording.mayBeDrafted;

    return _Prompt(
      icon: AppIcons.minutes,
      title: strings.meetNoMinutesYet,
      message: ready ? strings.meetDraftWhy : strings.meetNeedsTranscriptFirst,
      action: ready ? strings.meetOpenMinutes : null,
      onAction: ready
          ? () => context.push(Routes.minutes(recording.id))
          : null,
    );
  }
}

/// The audio itself.
class _AudioRow extends ConsumerWidget {
  const _AudioRow({required this.recording});

  final Recording recording;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;

    if (!recording.isStored) {
      return _Prompt(
        icon: AppIcons.warning,
        title: strings.meetAudioMissing,
        message: strings.meetAudioMissingWhy,
      );
    }

    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(strings.meetAudioStored, style: AppTypography.label),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          // The size, from the server's byte count. The division is a
          // format and the comment is here because
          // `architecture_test.dart` exempts this file for it.
          strings.meetAudioSize(recording.byteSize ~/ (1024 * 1024)),
          style: AppTypography.caption.copyWith(
            color: context.finance.textSecondary,
          ),
        ),
      ],
    );

    final link = AppButton(
      label: strings.meetGetAudio,
      onPressed: () => _fetch(context, ref),
      variant: AppButtonVariant.text,
      size: AppButtonSize.small,
      // Beside the row's text, so it sizes to its label. The default is
      // full width, which in a `Row` is an infinite width and a
      // render-tree exception.
      isFullWidth: false,
    );

    // Side by side normally, **stacked at accessibility text sizes**.
    //
    // *Audio saved · About 17 MB · Get a link* does not fit across a
    // 320-wide phone at 2.0x text: the button sizes to its own label and
    // has no flex, so the row overflowed by 58 pixels and the layout
    // sweep failed four cases on it. Giving the button a `Flexible` and
    // an ellipsis would have fitted it and lost the words — a truncated
    // *Get a l…* is not an affordance — so the row becomes a column
    // instead, which is the same answer the transcript segment reached.
    final stacked = MediaQuery.textScalerOf(context).scale(16) > 24;

    return AppCard(
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      AppIcons.voice,
                      size: 20,
                      color: context.finance.textSecondary,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(child: words),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                link,
              ],
            )
          : Row(
              children: [
                Icon(
                  AppIcons.voice,
                  size: 20,
                  color: context.finance.textSecondary,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: words),
                link,
              ],
            ),
    );
  }

  Future<void> _fetch(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;

    try {
      final url = await ref
          .read(meetingsRepositoryProvider)
          .audioUrl(recording.id);
      if (!context.mounted) return;

      // Shown **and** openable since Stage 21. The URL stays in the
      // body, because a capability is still the user's to hand over;
      // what changed is that saying yes is a button rather than a
      // copy-and-paste. Playback is the other answer to this screen's
      // question and arrived in Stage 19 — this link is for the person
      // who wants the *file*.
      final open = await AppDialog.confirm(
        context,
        title: strings.meetAudioLink,
        message: '${strings.meetAudioLinkWhy}\n\n$url',
        confirmLabel: strings.linkOpen,
      );
      if (open == true && context.mounted) {
        await openLink(context, ref, url);
      }
    } on MeetingsUnavailable catch (refused) {
      if (context.mounted) AppSnackbar.error(context, refused.message);
    }
  }
}

/// A row that is not a link yet: what is missing, why, and what to do.
class _Prompt extends StatelessWidget {
  const _Prompt({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.onAction,
    this.isBusy = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? action;
  final VoidCallback? onAction;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isBusy)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(icon, size: 20, color: finance.textSecondary),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTypography.label),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      message,
                      style: AppTypography.caption.copyWith(
                        color: finance.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (action != null && onAction != null) ...[
            const SizedBox(height: AppSpacing.md),
            AppButton(
              label: action!,
              onPressed: isBusy ? null : onAction,
              variant: AppButtonVariant.secondary,
              size: AppButtonSize.small,
              // Sized to its label rather than stretched across the
              // card: it is an offer, not the screen's main action.
              isFullWidth: false,
            ),
          ],
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: finance.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: finance.textSecondary),
          const SizedBox(width: AppSpacing.xxs),
          // Ellipsis, unlike the segment header's speaker label: a pill
          // is metadata the screen says again in full further down, and
          // at 2.0x text *Device recording* is wider than the line it
          // sits on — 18 pixels of overflow stripes across the top of the
          // meeting. The same fix `_Chip` needed, for the same reason.
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.labelSmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

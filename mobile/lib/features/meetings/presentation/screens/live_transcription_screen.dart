import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../domain/language_hint.dart';
import '../../domain/transcript.dart';
import '../providers/live_transcription.dart';
import '../widgets/meeting_widgets.dart';

/// Transcribing a meeting while it happens.
///
/// Release 2 Phase N. The same six-stage shape as the recorder screen and
/// deliberately so — somebody who has recorded a meeting here once should
/// recognise this — with one stage the recorder does not have: words
/// arriving while it listens.
///
/// ## The consent notice is heavier here, and that is the point
///
/// Every recording in this product needs consent. This one also sends
/// what is said in the room to a service **outside the app**, and the
/// person pressing the button is the only one who can tell the room
/// that. So the notice says both things, and the offsite sentence is not
/// tucked into small print: it is the second line.
///
/// ## Nothing opens the microphone from here
///
/// The button calls `consentGiven`, which is the one caller of
/// `startStreaming` in the app. This screen cannot start a capture and
/// `test/meetings/architecture_test.dart` holds that.
class LiveTranscriptionScreen extends ConsumerStatefulWidget {
  const LiveTranscriptionScreen({super.key});

  @override
  ConsumerState<LiveTranscriptionScreen> createState() =>
      _LiveTranscriptionScreenState();
}

class _LiveTranscriptionScreenState
    extends ConsumerState<LiveTranscriptionScreen> {
  final TextEditingController _title = TextEditingController();
  LanguageHint _hint = LanguageHint.initial;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final live = ref.watch(liveTranscriptionProvider);

    // Opens what was stored, once. Watched rather than awaited at the tap
    // for the recorder's reason: the save outlives the button, and
    // somebody who backs out while it finishes still gets their meeting.
    ref.listen(liveTranscriptionProvider, (was, now) {
      if (now.phase != LivePhase.done || was?.phase == LivePhase.done) return;

      // The audio having been dropped is worth saying out loud: the
      // transcript is there and playback is not, and a person who later
      // taps a timestamp expecting sound needs to have been told why.
      if (!now.audioKept) {
        AppSnackbar.info(context, strings.liveAudioFailed);
      } else {
        AppSnackbar.success(context, strings.liveSaved);
      }

      final id = now.recordingId;
      if (id != null && mounted) context.go(Routes.recordingDetail(id));
    });

    return PopScope(
      // A meeting being recorded is not something to leave by accident.
      canPop: !live.phase.isCapturing,
      child: Scaffold(
        appBar: AppTopBar(
          title: strings.liveTitle,
          showBack: !live.phase.isCapturing,
        ),
        body: SafeArea(
          child: switch (live.phase) {
            LivePhase.askingConsent => _consent(strings),
            LivePhase.connecting => const LoadingState(),
            LivePhase.listening => _listening(strings, live),
            LivePhase.saving => _saving(strings),
            LivePhase.failed => _failed(strings, live),
            LivePhase.done => const LoadingState(),
            LivePhase.idle => _idle(strings),
          },
        ),
      ),
    );
  }

  // --- before it starts ---------------------------------------------------

  Widget _idle(AppStrings strings) {
    final finance = context.finance;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.lg,
        AppSpacing.screenH,
        AppSpacing.xxxl,
      ),
      children: [
        Text(
          strings.liveIntro,
          style: AppTypography.bodySmall.copyWith(color: finance.textSecondary),
        ),
        const SizedBox(height: AppSpacing.lg),

        AppTextField(
          label: strings.meetWhatIsItAbout,
          hint: strings.meetTitleHint,
          controller: _title,
        ),
        const SizedBox(height: AppSpacing.lg),

        AppDropdown<LanguageHint>(
          label: strings.meetWhichLanguage,
          items: LanguageHint.values,
          value: _hint,
          itemLabel: (one) => one.label(strings),
          onChanged: (one) => setState(() => _hint = one ?? _hint),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          _hint.why(strings),
          style: AppTypography.caption.copyWith(color: finance.textSecondary),
        ),

        const SizedBox(height: AppSpacing.xl),
        AppButton(
          label: strings.liveStart,
          icon: AppIcons.record,
          isFullWidth: true,
          onPressed: () => ref
              .read(liveTranscriptionProvider.notifier)
              .askForConsent(title: _title.text.trim(), hint: _hint),
        ),
      ],
    );
  }

  /// The consent notice, which is two promises rather than one.
  Widget _consent(AppStrings strings) {
    final finance = context.finance;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.lg,
        AppSpacing.screenH,
        AppSpacing.xxxl,
      ),
      children: [
        Text(strings.meetBeforeYouStart, style: AppTypography.titleSection),
        const SizedBox(height: AppSpacing.sm),
        Text(
          strings.meetBeforeYouStartWhy,
          style: AppTypography.bodySmall.copyWith(color: finance.textSecondary),
        ),

        const SizedBox(height: AppSpacing.lg),
        // The second promise, and the one only this screen has to make.
        AppCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                AppIcons.info,
                size: AppIconSize.sm,
                color: finance.warningText,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  strings.liveOffsiteWarning,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: AppSpacing.xl),
        AppButton(
          label: strings.meetConsentConfirm,
          icon: AppIcons.record,
          isFullWidth: true,
          onPressed: () =>
              ref.read(liveTranscriptionProvider.notifier).consentGiven(),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppButton(
          label: strings.actionCancel,
          variant: AppButtonVariant.text,
          isFullWidth: true,
          onPressed: () =>
              ref.read(liveTranscriptionProvider.notifier).consentDeclined(),
        ),
      ],
    );
  }

  // --- while it listens ----------------------------------------------------

  Widget _listening(AppStrings strings, LiveProgress live) {
    final finance = context.finance;

    return Column(
      children: [
        // *A recording is visibly in progress at all times.* Drawn from
        // the phase and from nothing else.
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.md,
            AppSpacing.screenH,
            0,
          ),
          child: RecordingIndicator(
            elapsedMs: live.elapsedMs,
            // Phase 2, §6's *audio level*. The same indicator the
            // device-recording screen has had since Stage 11; it took an
            // argument for this all along and the live screen was not
            // passing one, so a live meeting drew a steady dot whether the
            // room was talking or silent.
            amplitude: live.amplitude,
            // §5. A paused live meeting is still a recorder in the room,
            // so the indicator stays and says which of the two it is —
            // `CaptureState.paused`'s rule, kept here deliberately.
            isPaused: live.isPaused,
          ),
        ),

        // §6. Whether the words are getting through. A line and not a
        // badge on the indicator: the indicator answers *is this
        // recording*, which stays true when the connection does not.
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.sm,
            AppSpacing.screenH,
            0,
          ),
          child: _LinkRow(link: live.link, isPaused: live.isPaused),
        ),

        Expanded(
          child: live.hasWords
              ? _words(strings, live)
              : Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.screenH),
                    child: Text(
                      strings.liveWaitingForWords,
                      textAlign: TextAlign.center,
                      style: AppTypography.bodySmall.copyWith(
                        color: finance.textSecondary,
                      ),
                    ),
                  ),
                ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.sm,
            AppSpacing.screenH,
            AppSpacing.lg,
          ),
          child: Column(
            children: [
              if (live.provisional.isNotEmpty) ...[
                Text(
                  strings.liveProvisionalNote,
                  textAlign: TextAlign.center,
                  style: AppTypography.caption.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              Row(
                children: [
                  // §5. Pause first, stop second, which is the order the
                  // recorder screen uses — and the destructive one is
                  // never the button under a thumb that was reaching for
                  // the other.
                  Expanded(
                    child: AppButton(
                      label: live.isPaused
                          ? strings.liveResume
                          : strings.livePause,
                      icon: live.isPaused ? AppIcons.record : AppIcons.pause,
                      variant: AppButtonVariant.secondary,
                      isFullWidth: true,
                      onPressed: () {
                        final controller = ref.read(
                          liveTranscriptionProvider.notifier,
                        );
                        live.isPaused
                            ? controller.resume()
                            : controller.pause();
                      },
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: AppButton(
                      label: strings.liveStop,
                      icon: AppIcons.stop,
                      isFullWidth: true,
                      onPressed: () => ref
                          .read(liveTranscriptionProvider.notifier)
                          .stopAndSave(),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The transcript as it arrives.
  ///
  /// Settled lines then provisional ones, in one scrolling list, because
  /// they are one transcript — a separate box for the unsettled tail
  /// would read as a different thing rather than as the same sentence
  /// still being written.
  Widget _words(AppStrings strings, LiveProgress live) {
    final rows = [...live.settled, ...live.provisional];
    final settledCount = live.settled.length;

    return ListView.separated(
      // Newest at the bottom, and the list sticks there: a meeting being
      // transcribed is read at the end, not the beginning.
      reverse: true,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.md,
        AppSpacing.screenH,
        AppSpacing.md,
      ),
      itemCount: rows.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
      itemBuilder: (context, at) {
        // Reversed, so the index counts back from the end.
        final index = rows.length - 1 - at;
        return _LiveLine(
          segment: rows[index],
          isSettled: index < settledCount,
        );
      },
    );
  }

  // --- afterwards -----------------------------------------------------------

  Widget _saving(AppStrings strings) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.screenH),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            height: AppIconSize.lg,
            width: AppIconSize.lg,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(strings.liveSaving, style: AppTypography.bodySmall),
        ],
      ),
    ),
  );

  Widget _failed(AppStrings strings, LiveProgress live) {
    final finance = context.finance;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.lg,
        AppSpacing.screenH,
        AppSpacing.xxxl,
      ),
      children: [
        Text(
          live.error ?? strings.meetSaveFailed,
          style: AppTypography.bodyMedium.copyWith(color: finance.expenseText),
        ),

        // **What was heard is still here.** A stream cut after twenty
        // minutes holds twenty minutes of somebody's meeting, and the
        // only honest offer is to keep it.
        if (live.hasWords) ...[
          const SizedBox(height: AppSpacing.lg),
          Text(
            strings.liveDropped,
            style: AppTypography.bodySmall.copyWith(
              color: finance.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: strings.liveSaving,
            isFullWidth: true,
            onPressed: () =>
                ref.read(liveTranscriptionProvider.notifier).stopAndSave(),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],

        if (live.mayRetry && !live.hasWords) ...[
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: strings.liveTryAgain,
            isFullWidth: true,
            onPressed: () =>
                ref.read(liveTranscriptionProvider.notifier).retry(),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],

        AppButton(
          label: strings.actionCancel,
          variant: AppButtonVariant.text,
          isFullWidth: true,
          onPressed: () =>
              ref.read(liveTranscriptionProvider.notifier).discard(),
        ),
      ],
    );
  }
}

/// One line of a live transcript.
///
/// A provisional line is drawn faintly and says nothing else about
/// itself: a badge reading *provisional* on every second line would be
/// noise, and the faintness is the whole message — these words may
/// change. `liveProvisionalNote` explains it once, below the list.
/// Whether the words are getting through, in one line.
///
/// Release 2 Phase P, §6. Three states and no spinner: a spinner here
/// would be indistinguishable from the recording indicator above it, and
/// what somebody needs to know is whether anything has come back, not
/// whether the app is busy.
class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.link, required this.isPaused});

  final LiveLink link;
  final bool isPaused;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    // Paused wins the sentence. The connection is fine and nothing is
    // being sent down it, and *Connected* beside a paused recorder reads
    // as *it is still listening*.
    final (label, colour) = isPaused
        ? (strings.livePausedNote, finance.textSecondary)
        : switch (link) {
            LiveLink.open => (strings.liveLinkOpen, finance.incomeText),
            LiveLink.opening => (
              strings.liveLinkOpening,
              finance.textSecondary,
            ),
            LiveLink.lost => (strings.liveLinkLost, finance.expenseText),
          };

    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
        ),
        const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Text(
            label,
            style: AppTypography.caption.copyWith(color: colour),
          ),
        ),
      ],
    );
  }
}

class _LiveLine extends StatelessWidget {
  const _LiveLine({required this.segment, required this.isSettled});

  final TranscriptSegment segment;
  final bool isSettled;

  /// `m:ss`, which is what a transcript line has always shown.
  static String _at(int ms) {
    final seconds = ms ~/ 1000;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    final caption = AppTypography.caption.copyWith(
      color: isSettled ? finance.textSecondary : finance.textTertiary,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // §6. The timestamp and the speaker on one line, which is what the
        // stored transcript shows — the figure is the provider's own
        // `start_ms` and is the same number that becomes a play control
        // once there is audio to play.
        //
        // **Not** a tap target here: there is nothing to play yet, and a
        // timestamp that is tappable on one screen and inert on another is
        // worse than one that is inert on both.
        Row(
          children: [
            Text(_at(segment.startMs), style: caption),
            if (segment.speakerLabel.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  context.strings.speakerUnnamed(segment.speakerLabel),
                  style: caption,
                ),
              ),
            ],
          ],
        ),
        Text(
          segment.text,
          style: AppTypography.bodyMedium.copyWith(
            color: isSettled ? finance.textPrimary : finance.textTertiary,
          ),
        ),
      ],
    );
  }
}

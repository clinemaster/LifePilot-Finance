import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../account/presentation/providers/account_providers.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../notifications/presentation/providers/notification_providers.dart';
import '../../domain/language_hint.dart';
import '../providers/recorder.dart';
import '../widgets/meeting_widgets.dart';
import '../../../voice/presentation/widgets/dictation_sheet.dart';

/// Recording a meeting.
///
/// ## Three states, and the consent notice is one of them
///
/// *Idle* offers a record button and the language question. *Asking* shows
/// the notice and records nothing. *Recording* shows the indicator, the
/// clock, and pause and stop.
///
/// The notice is a **state of this screen** rather than a dialog's return
/// value, which matters: a dialog can be dismissed by a back gesture with
/// its `await` never resolving, and a screen whose indicator depended on
/// that would have a path where the microphone is open and nothing says
/// so. Here the indicator is drawn from `CaptureState.isLive`, and nothing
/// sets that except the platform confirming it started.
///
/// ## What the notice says
///
/// §8.6's third requirement: *what is captured, where it goes, who can
/// hear it, and how to delete it* — in both languages, before the first
/// recording and before every one after it. Not a checkbox somebody ticks
/// once in settings: the people in the room are different each time, and
/// the person recording is the one who has to tell them.
class RecorderScreen extends ConsumerStatefulWidget {
  const RecorderScreen({super.key});

  @override
  ConsumerState<RecorderScreen> createState() => _RecorderScreenState();
}

class _RecorderScreenState extends ConsumerState<RecorderScreen> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _description = TextEditingController();
  LanguageHint _hint = LanguageHint.initial;

  @override
  void initState() {
    super.initState();
    // Asked without prompting, so the screen can say *the microphone is
    // blocked* before anybody taps rather than after.
    Future.microtask(() => ref.read(recorderProvider.notifier).check());
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final capture = ref.watch(recorderProvider);

    // Opens what was just saved, once. Watched here rather than awaited
    // at the call site because the upload outlives the tap that started
    // it: somebody who backs out while it is saving still gets the row.
    ref.listen(recorderProvider, (was, now) {
      // A capture that held nothing (Stage 22, risk R57). Said here
      // rather than drawn into the screen, because there is nothing left
      // on screen to attach it to: the recorder has already gone back to
      // its starting state, which is exactly what made the old
      // behaviour read as a tap that did not register.
      if (now.capturedNothing && !(was?.capturedNothing ?? false)) {
        AppSnackbar.info(context, strings.meetNothingCaptured);
      }

      // Release 2 Phase P, §7. Kept, and not sent — nothing failed and
      // there is no meeting to open yet, so this says so and goes back to
      // the list rather than leaving somebody on a recorder screen
      // wondering whether their meeting exists. It does; the row for it
      // does not.
      final queued = now.queuedLocalId;
      if (queued != null && was?.queuedLocalId != queued) {
        ref.read(recorderProvider.notifier).done();
        AppSnackbar.info(context, strings.meetKeptNotSent);
        if (mounted) context.go(Routes.recordings);
        return;
      }

      final id = now.savedRecordingId;
      if (id == null || was?.savedRecordingId == id) return;
      ref.read(recorderProvider.notifier).done();
      if (mounted) context.go(Routes.recordingDetail(id));
    });

    return Scaffold(
      appBar: AppTopBar(
        title: strings.meetRecorderTitle,
        showBack: !capture.isLive,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.lg,
            AppSpacing.screenH,
            AppSpacing.xxxl,
          ),
          children: switch (capture.state) {
            CaptureState.askingConsent => _consent(strings),
            CaptureState.recording || CaptureState.paused => _live(
              strings,
              capture,
            ),
            CaptureState.saving => _saving(strings, capture),
            CaptureState.failed => _failed(strings, capture),
            CaptureState.idle => _idle(strings, capture),
          },
        ),
      ),
    );
  }

  // --- idle ---------------------------------------------------------------

  List<Widget> _idle(AppStrings strings, CaptureProgress capture) {
    final finance = context.finance;

    return [
      if (capture.blocker case final blocker?) ...[
        MicrophoneBlockedNote(
          blocker: blocker,
          onAllow: () => ref.read(recorderProvider.notifier).check(),
          onOpenSettings: _openSettings,
        ),
        const SizedBox(height: AppSpacing.lg),
      ],

      // **Room to record in** (Stage 27, risk R64).
      //
      // Shown only when it is tight, which is the design decision that
      // kept this open: a meter on this screen every time would be a
      // figure nobody needs on the way to pressing one button, and §4
      // asks for screens that are not overcrowded. Four fifths full is
      // the wallet's own threshold, so the two screens agree about when
      // *nearly full* starts.
      //
      // Before capture only. A warning that arrived mid-meeting would
      // be noise at the one moment somebody cannot act on it, and the
      // upload happens after the recording stops anyway.
      if (ref.watch(storageUsageProvider).value case final usage?)
        if (usage.isFull || usage.isNearlyFull) ...[
          StatusIndicator(
            label: usage.isFull
                ? strings.meetStorageFull
                : strings.meetStorageTight,
            tone: usage.isFull ? StatusTone.error : StatusTone.warning,
          ),
          const SizedBox(height: AppSpacing.lg),
        ],

      Text(strings.meetBeforeYouStart, style: AppTypography.titleSection),
      const SizedBox(height: AppSpacing.sm),
      Text(
        strings.meetBeforeYouStartWhy,
        style: AppTypography.bodySmall.copyWith(color: finance.textSecondary),
      ),
      const SizedBox(height: AppSpacing.sectionGap),

      AppTextField(
        controller: _title,
        suffix: DictationButton(
          controller: _title,
          fieldLabel: strings.meetWhatIsItAbout,
        ),
        label: strings.meetWhatIsItAbout,
        hint: strings.meetTitleHint,
        // No counter and no hard stop: the server trims to 160 and a
        // meeting's name is not where somebody should meet a limit while
        // a room waits for them to start recording.
      ),
      const SizedBox(height: AppSpacing.lg),

      Text(strings.meetWhichLanguage, style: AppTypography.label),
      const SizedBox(height: AppSpacing.xs),
      Text(
        strings.meetWhichLanguageWhy,
        style: AppTypography.caption.copyWith(color: finance.textSecondary),
      ),
      const SizedBox(height: AppSpacing.lg),

      // Release 2 Phase N. What the meeting was for. Optional, and after
      // the title because a title is what finds a meeting again and this
      // is what explains it — somebody in a hurry fills in one of them.
      AppTextField(
        controller: _description,
        suffix: DictationButton(
          controller: _description,
          fieldLabel: strings.meetDescription,
        ),
        label: strings.meetDescription,
        hint: strings.meetDescriptionHint,
        maxLines: 3,
      ),
      const SizedBox(height: AppSpacing.sm),
      for (final hint in LanguageHint.offered) ...[
        _HintRow(
          hint: hint,
          selected: _hint == hint,
          onTap: () => setState(() => _hint = hint),
        ),
        const SizedBox(height: AppSpacing.xs),
      ],
      const SizedBox(height: AppSpacing.sectionGap),

      AppButton(
        label: strings.meetStartRecording,
        icon: AppIcons.record,
        // The only thing this button does is **ask**. Nothing here opens
        // a microphone, which is §8.6's fourth requirement.
        onPressed: capture.blocker == null
            ? () => ref.read(recorderProvider.notifier).askForConsent()
            : null,
        isFullWidth: true,
      ),
    ];
  }

  // --- the consent notice -------------------------------------------------

  List<Widget> _consent(AppStrings strings) {
    final finance = context.finance;

    return [
      Container(
        padding: const EdgeInsets.all(AppSpacing.lg),
        decoration: BoxDecoration(
          color: finance.warningSurface,
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(AppIcons.warning, size: 22, color: finance.warning),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    strings.meetConsentTitle,
                    style: AppTypography.titleCard,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(strings.meetConsentLead, style: AppTypography.bodySmall),
            const SizedBox(height: AppSpacing.md),

            // Four sentences, and each answers one of §8.6's questions:
            // what is captured, where it goes, who can hear it, and how to
            // delete it.
            for (final said in [
              strings.meetConsentWhat,
              strings.meetConsentWhere,
              strings.meetConsentWho,
              strings.meetConsentDelete,
            ]) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('•  ', style: AppTypography.bodySmall),
                  Expanded(
                    child: Text(said, style: AppTypography.bodySmall),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.lg),

      Text(
        strings.meetConsentAsk,
        style: AppTypography.label,
      ),
      const SizedBox(height: AppSpacing.md),

      AppButton(
        label: strings.meetConsentConfirm,
        icon: AppIcons.record,
        onPressed: () => ref
            .read(recorderProvider.notifier)
            .consentGiven(
              hint: _hint,
              title: _title.text,
              description: _description.text,
            ),
        isFullWidth: true,
      ),
      const SizedBox(height: AppSpacing.sm),
      AppButton(
        label: strings.actionCancel,
        onPressed: () => ref.read(recorderProvider.notifier).consentDeclined(),
        variant: AppButtonVariant.text,
        isFullWidth: true,
      ),
    ];
  }

  // --- live ---------------------------------------------------------------

  List<Widget> _live(AppStrings strings, CaptureProgress capture) {
    final finance = context.finance;
    final isPaused = capture.state == CaptureState.paused;

    return [
      Center(
        child: RecordingIndicator(
          elapsedMs: capture.elapsedMs,
          isPaused: isPaused,
          amplitude: capture.amplitude,
        ),
      ),
      const SizedBox(height: AppSpacing.xxl),

      Center(
        child: Text(
          clockLabel(capture.elapsedMs),
          style: AppTypography.displayLarge.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      Center(
        child: Text(
          strings.meetOfNinetyMinutes(
            // A ceiling the server set, shown so nobody is surprised by
            // it ninety minutes in. The division is a format.
            MeetingLimits.maxDurationMs ~/ 60000,
          ),
          style: AppTypography.caption.copyWith(color: finance.textSecondary),
        ),
      ),
      const SizedBox(height: AppSpacing.sectionGap),

      Text(
        strings.meetEveryoneCanSee,
        style: AppTypography.bodySmall.copyWith(color: finance.textSecondary),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: AppSpacing.sectionGap),

      AppButton(
        label: isPaused ? strings.meetResume : strings.meetPause,
        icon: isPaused ? AppIcons.play : AppIcons.pause,
        onPressed: () => isPaused
            ? ref.read(recorderProvider.notifier).resume()
            : ref.read(recorderProvider.notifier).pause(),
        variant: AppButtonVariant.secondary,
        isFullWidth: true,
      ),
      const SizedBox(height: AppSpacing.sm),
      AppButton(
        label: strings.meetStopAndSave,
        icon: AppIcons.stop,
        onPressed: () => ref.read(recorderProvider.notifier).stopAndSave(),
        isFullWidth: true,
      ),
      const SizedBox(height: AppSpacing.sm),
      AppButton(
        label: strings.meetDiscard,
        onPressed: _confirmDiscard,
        variant: AppButtonVariant.text,
        isFullWidth: true,
      ),
    ];
  }

  // --- saving and failing -------------------------------------------------

  List<Widget> _saving(AppStrings strings, CaptureProgress capture) => [
    const SizedBox(height: AppSpacing.xxxl),
    const Center(child: CircularProgressIndicator()),
    const SizedBox(height: AppSpacing.lg),
    Center(
      child: Text(strings.meetSaving, style: AppTypography.titleSection),
    ),
    const SizedBox(height: AppSpacing.sm),
    Center(
      child: Text(
        strings.meetSavingWhy(clockLabel(capture.elapsedMs)),
        style: AppTypography.bodySmall.copyWith(
          color: context.finance.textSecondary,
        ),
        textAlign: TextAlign.center,
      ),
    ),
  ];

  List<Widget> _failed(AppStrings strings, CaptureProgress capture) => [
    Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: context.finance.expenseSurface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(strings.meetSaveFailed, style: AppTypography.titleCard),
          const SizedBox(height: AppSpacing.sm),
          Text(
            capture.error ?? strings.meetSaveFailedWhy,
            style: AppTypography.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          // The one thing somebody needs to know: the recording is still
          // here, and closing the app is what loses it.
          Text(
            strings.meetStillHeld,
            style: AppTypography.caption.copyWith(
              color: context.finance.textSecondary,
            ),
          ),
        ],
      ),
    ),
    const SizedBox(height: AppSpacing.lg),
    AppButton(
      label: strings.actionRetry,
      icon: AppIcons.refresh,
      onPressed: () => ref.read(recorderProvider.notifier).retry(),
      isFullWidth: true,
    ),
    const SizedBox(height: AppSpacing.sm),
    AppButton(
      label: strings.meetDiscard,
      onPressed: _confirmDiscard,
      variant: AppButtonVariant.destructive,
      isFullWidth: true,
    ),
  ];

  // --- the two confirmations ----------------------------------------------

  Future<void> _confirmDiscard() async {
    final strings = context.strings;

    final sure = await AppDialog.confirm(
      context,
      title: strings.meetDiscardTitle,
      message: strings.meetDiscardWhy,
      confirmLabel: strings.meetDiscard,
      isDestructive: true,
      icon: AppIcons.delete,
    );
    if (sure != true || !mounted) return;

    await ref.read(recorderProvider.notifier).discard();
    if (mounted) context.pop();
  }

  Future<void> _openSettings() async {
    // `DeviceNotifier` already owns opening the system settings — it is
    // the same screen for a blocked microphone as for blocked
    // notifications — and asking it rather than reaching for the plugin
    // keeps one caller for one platform capability.
    await ref.read(deviceNotifierProvider).openSystemSettings();
  }
}

/// The ceilings this screen shows, read from the mock's copy of the
/// server's.
///
/// Here rather than inline so there is exactly one place in the app that
/// names a number the server owns, and
/// `tests/test_api_recordings.py` reads it.
abstract final class MeetingLimits {
  const MeetingLimits._();

  /// `lifepilot_api.storage.MAX_DURATION_MS` — decision D72.
  static const int maxDurationMs = 90 * 60 * 1000;
}

class _HintRow extends StatelessWidget {
  const _HintRow({
    required this.hint,
    required this.selected,
    required this.onTap,
  });

  final LanguageHint hint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: selected ? finance.infoSurface : finance.surfaceMuted,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(
            color: selected ? finance.info : finance.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected ? AppIcons.check : AppIcons.chevronRight,
              size: 18,
              // The ink made for this tint, not the mark (Stage 39).
              // The border above keeps the mark: a border is decoration
              // and clears the 3:1 floor that applies to it.
              color: selected ? finance.infoText : finance.textTertiary,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(hint.label(strings), style: AppTypography.label),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    hint.why(strings),
                    style: AppTypography.caption.copyWith(
                      color: finance.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

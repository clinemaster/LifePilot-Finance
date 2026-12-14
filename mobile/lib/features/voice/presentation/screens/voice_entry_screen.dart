import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/time/clock.dart';
import '../../../../core/api/failure_message.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/l10n/category_labels.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../transactions/domain/transaction.dart';
import '../../../transactions/presentation/providers/transaction_providers.dart';
import '../../data/device_speech_service.dart';
import '../../domain/speech_service.dart';
import '../../domain/voice_extraction.dart';
import '../../domain/voice_language.dart';
import '../../domain/voice_session.dart';
import '../providers/voice_providers.dart';
import '../widgets/voice_widgets.dart';
import '../../../../core/platform/forget.dart';

/// Leaves the voice screen.
///
/// Normally a pop, because the screen is pushed over whatever the user
/// was doing. A deep link straight to it has nothing underneath, so it
/// falls back to the dashboard rather than throwing — the user did not
/// ask to be stranded on a screen with no way back.
void _leaveVoice(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(Routes.home);
  }
}

/// Saying a transaction instead of typing it.
///
/// ## One screen, six states
///
/// Ready, listening, understanding, what-we-heard, what-we-understood,
/// and something-went-wrong. They are stages of one attempt rather than
/// separate screens: the user's place in the flow never moves, only what
/// the screen is showing them, and Cancel always means the same thing.
///
/// ## Nothing is saved until the user says so
///
/// The extraction is a suggestion, shown as one. A voice feature that
/// files money on its own is one people stop trusting the first time it
/// mishears — so the primary button is a confirmation, and every field it
/// is confirming can be changed first.
class VoiceEntryScreen extends ConsumerStatefulWidget {
  const VoiceEntryScreen({super.key});

  @override
  ConsumerState<VoiceEntryScreen> createState() => _VoiceEntryScreenState();
}

class _VoiceEntryScreenState extends ConsumerState<VoiceEntryScreen> {
  /// Held from the start, and deliberately not `late`: a lazy field
  /// would first be read inside `dispose`, which is the one moment
  /// `ref` cannot be used.
  SpeechService? _speech;

  @override
  void initState() {
    super.initState();
    _speech = ref.read(speechServiceProvider);
  }

  @override
  void dispose() {
    // The microphone closes when this screen goes away, however it goes
    // away — popped, replaced, or taken off the stack by something else
    // entirely. Relying on the back button alone would leave one route
    // change away from a microphone listening behind a screen nobody is
    // looking at, which is the worst thing this feature could do.
    //
    // The service, not the controller: a provider's state must not be
    // written during disposal, and closing the microphone is the part
    // that actually matters.
    final speech = _speech;
    if (speech != null) {
      forget(speech.cancel(), what: 'stopping dictation');
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(voiceControllerProvider);
    final controller = ref.read(voiceControllerProvider.notifier);

    return PopScope(
      // Leaving mid-attempt throws the attempt away rather than leaving a
      // timer running behind a screen nobody is looking at.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) controller.reset();
      },
      child: Scaffold(
        appBar: AppTopBar(
          title: context.strings.voiceTitle,
          showBack: true,
          onBack: () {
            controller.reset();
            _leaveVoice(context);
          },
        ),
        body: SafeArea(
          child: switch (session.stage) {
            VoiceStage.idle => _Idle(session: session),
            VoiceStage.preparing => const _Preparing(),
            VoiceStage.recording => _Recording(session: session),
            VoiceStage.processing => const _Processing(),
            VoiceStage.transcribed => _Transcribed(session: session),
            VoiceStage.review || VoiceStage.saving => _Review(session: session),
            VoiceStage.blocked => _Blocked(session: session),
            VoiceStage.error => _Error(session: session),
          },
        ),
      ),
    );
  }
}

/// Ready, and explaining itself.
class _Idle extends ConsumerWidget {
  const _Idle({required this.session});

  final VoiceSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final controller = ref.read(voiceControllerProvider.notifier);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.lg,
        AppSpacing.screenH,
        AppSpacing.xxl,
      ),
      children: [
        Text(
          context.strings.voicePrompt,
          textAlign: TextAlign.center,
          style: AppTypography.titleScreen.copyWith(color: finance.textPrimary),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          context.strings.voicePromptHint,
          textAlign: TextAlign.center,
          style: AppTypography.bodyMedium.copyWith(
            color: finance.textSecondary,
          ),
        ),
        const SizedBox(height: AppSpacing.xl),

        Center(
          child: MicButton(
            isRecording: false,
            onPressed: controller.startRecording,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          context.strings.voiceTapToStart,
          textAlign: TextAlign.center,
          style: AppTypography.label.copyWith(color: finance.textSecondary),
        ),
        const SizedBox(height: AppSpacing.xl),

        LanguagePicker(
          value: session.language,
          onChanged: controller.setLanguage,
        ),
        const SizedBox(height: AppSpacing.xl),

        VoiceExamples(language: session.language),
        const SizedBox(height: AppSpacing.lg),

        // The way out, kept quiet but kept present: a voice feature that
        // corners someone into using it is worse than no voice feature.
        AppButton.text(
          label: context.strings.voiceEnterManually,
          icon: AppIcons.edit,
          isFullWidth: true,
          onPressed: () => context.pushReplacement(Routes.transactionNew),
        ),
      ],
    );
  }
}

/// Listening, and saying so.
class _Recording extends ConsumerWidget {
  const _Recording({required this.session});

  final VoiceSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final controller = ref.read(voiceControllerProvider.notifier);

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.screenH),
      child: Column(
        children: [
          const Spacer(),
          Semantics(
            liveRegion: true,
            label: context.strings.voiceRecordingLabel(
              session.elapsedLabel,
            ),
            excludeSemantics: true,
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: AppSpacing.sm,
                      height: AppSpacing.sm,
                      decoration: BoxDecoration(
                        color: finance.expense,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      session.language.listening(context.strings),
                      style: AppTypography.label.copyWith(
                        color: finance.expenseText,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  session.elapsedLabel,
                  style: AppTypography.amountLarge.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),

          MicButton(isRecording: true, onPressed: controller.stopRecording),
          const SizedBox(height: AppSpacing.md),
          Text(
            context.strings.voiceTapToStop,
            textAlign: TextAlign.center,
            style: AppTypography.bodySmall.copyWith(
              color: finance.textSecondary,
            ),
          ),

          const SizedBox(height: AppSpacing.lg),
          // What the recogniser has picked up so far. The difference
          // between a microphone that is working and one that is not is
          // otherwise invisible until the very end.
          if (session.hasHeardSomething)
            Semantics(
              liveRegion: true,
              child: Text(
                session.heard,
                textAlign: TextAlign.center,
                style: AppTypography.bodyMedium.copyWith(
                  color: finance.textPrimary,
                ),
              ),
            ),

          const Spacer(),
          AppButton.primary(
            label: context.strings.voiceStopAndContinue,
            onPressed: controller.stopRecording,
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton.text(
            label: context.strings.actionCancel,
            isFullWidth: true,
            onPressed: controller.cancel,
          ),
        ],
      ),
    );
  }
}

/// Asking the phone for the microphone.
///
/// Brief, and usually behind a system dialog — but it is a real state,
/// and a screen that showed nothing here would look frozen on a slow
/// device while someone decides whether to grant permission.
class _Preparing extends StatelessWidget {
  const _Preparing();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: LoadingState(message: context.strings.voicePreparingMic),
    );
  }
}

/// The microphone cannot be used, and what to do about it.
///
/// Four different problems with four different ways out. Collapsing them
/// into one "speech unavailable" message would leave the user with
/// nothing to act on in three of the four cases.
class _Blocked extends ConsumerWidget {
  const _Blocked({required this.session});

  final VoiceSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final controller = ref.read(voiceControllerProvider.notifier);
    final available = session.availability?.available ?? const <VoiceLanguage>{};

    final (title, message) = switch (session.blocker) {
      SpeechBlocker.permissionDenied => (
        strings.voiceNeedsMicTitle,
        strings.voiceNeedsMicBody,
      ),
      SpeechBlocker.permissionPermanentlyDenied => (
        strings.voiceMicBlockedTitle,
        strings.voiceMicBlockedBody,
      ),
      SpeechBlocker.noRecogniser => (
        strings.voiceNoRecogniserTitle,
        strings.voiceNoRecogniserBody,
      ),
      SpeechBlocker.languageUnavailable => (
        strings.voiceLanguageMissingTitle,
        available.isEmpty
            ? strings.voiceLanguageMissingNone
            : strings.voiceLanguageMissingSome(
                session.language.label(strings),
                available.map((l) => l.label(strings)).join(', '),
              ),
      ),
      SpeechBlocker.none => (
        strings.voiceUnavailableTitle,
        strings.voiceUnavailableBody,
      ),
    };

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.screenH),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EmptyState(
              icon: AppIcons.voice,
              title: title,
              message: message,
              // Asking again only helps where Android will ask again.
              actionLabel: session.blocker == SpeechBlocker.permissionDenied
                  ? strings.voiceAllowMic
                  : null,
              actionIcon: AppIcons.voice,
              onAction: session.blocker == SpeechBlocker.permissionDenied
                  ? controller.startRecording
                  : null,
            ),
            const SizedBox(height: AppSpacing.md),

            if (session.blocker == SpeechBlocker.permissionPermanentlyDenied)
              AppButton.secondary(
                label: strings.voiceOpenSettings,
                icon: AppIcons.settings,
                isFullWidth: true,
                onPressed: DeviceSpeechService.openSettings,
              ),

            // A language this phone does have, offered rather than
            // described: the fix is one tap, not a trip to Settings.
            if (session.blocker == SpeechBlocker.languageUnavailable)
              for (final language in available)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: AppButton.secondary(
                    label: strings.voiceSpeakInstead(
                      language.label(strings),
                    ),
                    isFullWidth: true,
                    onPressed: () {
                      controller.setLanguage(language);
                      controller.startRecording();
                    },
                  ),
                ),

            const SizedBox(height: AppSpacing.sm),
            AppButton.text(
              label: strings.voiceEnterManually,
              icon: AppIcons.edit,
              isFullWidth: true,
              onPressed: () {
                controller.reset();
                context.pushReplacement(Routes.transactionNew);
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Working it out.
class _Processing extends StatelessWidget {
  const _Processing();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: LoadingState(message: context.strings.voiceUnderstanding),
    );
  }
}

/// What we heard, before anything is derived from it.
class _Transcribed extends ConsumerStatefulWidget {
  const _Transcribed({required this.session});

  final VoiceSession session;

  @override
  ConsumerState<_Transcribed> createState() => _TranscribedState();
}

class _TranscribedState extends ConsumerState<_Transcribed> {
  late final TextEditingController _text = TextEditingController(
    text: widget.session.transcript?.text ?? '',
  );
  bool _isEditing = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;
    final controller = ref.read(voiceControllerProvider.notifier);
    final transcript = widget.session.transcript;
    if (transcript == null) return const SizedBox.shrink();

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.lg,
              AppSpacing.screenH,
              AppSpacing.xxl,
            ),
            children: [
              if (_isEditing)
                AppTextField(
                  label: strings.voiceWhatYouSaid,
                  controller: _text,
                  maxLines: 3,
                  autofocus: true,
                  helper: strings.voiceEditHelper,
                )
              else
                TranscriptCard(transcript: transcript),
              const SizedBox(height: AppSpacing.lg),

              if (_isEditing)
                Row(
                  children: [
                    Expanded(
                      child: AppButton.outlined(
                        label: strings.voiceDiscard,
                        onPressed: () => setState(() {
                          _text.text = transcript.text;
                          _isEditing = false;
                        }),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: AppButton.primary(
                        label: strings.voiceUseThis,
                        onPressed: () async {
                          setState(() => _isEditing = false);
                          await controller.applyTranscript(_text.text);
                        },
                      ),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: AppButton.outlined(
                        label: strings.voiceEditText,
                        icon: AppIcons.edit,
                        onPressed: () => setState(() => _isEditing = true),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: AppButton.outlined(
                        label: strings.actionRetry,
                        icon: AppIcons.refresh,
                        onPressed: controller.reset,
                      ),
                    ),
                  ],
                ),

              const SizedBox(height: AppSpacing.lg),
              Text(
                strings.voiceNothingSavedYet,
                textAlign: TextAlign.center,
                style: AppTypography.caption.copyWith(
                  color: finance.textTertiary,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.md,
            AppSpacing.screenH,
            AppSpacing.lg,
          ),
          child: AppButton.primary(
            label: strings.actionContinue,
            onPressed: _isEditing ? null : controller.review,
          ),
        ),
      ],
    );
  }
}

/// What we understood, for the user to confirm or correct.
class _Review extends ConsumerWidget {
  const _Review({required this.session});

  final VoiceSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final controller = ref.read(voiceControllerProvider.notifier);
    // Narrowed rather than assumed. The session holds a [SpokenDraft]
    // since Release 2 Phase F, because the same nine stages now serve a
    // transaction, a budget and a goal — and this screen is the one that
    // asked for a transaction, so it is the one entitled to say so. A
    // mismatch renders nothing rather than throwing: there is no state
    // that produces one, and a screen is not the place to prove it.
    final extraction = session.extraction;
    if (extraction is! VoiceExtraction) return const SizedBox.shrink();

    final draft = extraction.draft;
    final isSaving = session.stage == VoiceStage.saving;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.lg,
              AppSpacing.screenH,
              AppSpacing.xxl,
            ),
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: finance.infoSurface,
                  borderRadius: AppRadius.cardAll,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      AppIcons.info,
                      size: AppIconSize.sm,
                      color: finance.infoText,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        strings.voiceReviewNote,
                        style: AppTypography.caption.copyWith(
                          color: finance.infoText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              TranscriptCard(transcript: extraction.transcript),
              const SizedBox(height: AppSpacing.lg),

              // Anything the reader wanted to say that is not about a
              // single field — two currencies in one sentence, an
              // amount that made no sense. Shown rather than dropped:
              // the user is the one who can resolve it.
              for (final warning in extraction.warnings) ...[
                AppCard(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        AppIcons.warning,
                        size: AppIconSize.sm,
                        color: finance.warningText,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          warning,
                          style: AppTypography.caption.copyWith(
                            color: finance.warningText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],

              AppCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.cardPadding,
                  vertical: AppSpacing.xs,
                ),
                child: Column(
                  children: [
                    ExtractedRow(
                      label: strings.voiceMoney,
                      value: switch (draft.type) {
                        TransactionType.expense => strings.voiceMoneyOut,
                        TransactionType.income => strings.voiceMoneyIn,
                        null => null,
                      },
                      isUncertain: extraction.isUncertainAbout(VoiceField.type),
                      question: extraction.questionFor(VoiceField.type, strings),
                      onEdit: () => _openForm(context, ref),
                    ),
                    const AppDivider(),
                    ExtractedRow(
                      label: strings.txnAmount,
                      value: draft.magnitudeMinorUnits == null
                          ? null
                          : Money(draft.magnitudeMinorUnits!).format(),
                      isUncertain: extraction.isUncertainAbout(
                        VoiceField.amount,
                      ),
                      question: extraction.questionFor(VoiceField.amount, strings),
                      onEdit: () => _openForm(context, ref),
                    ),
                    const AppDivider(),
                    ExtractedRow(
                      label: strings.txnCategory,
                      value: draft.categoryId == null
                          ? null
                          : CategoryLabels.of(
                              strings,
                              draft.categoryId!,
                              fallback: draft.categoryLabel,
                            ),
                      isUncertain: extraction.isUncertainAbout(
                        VoiceField.category,
                      ),
                      question: extraction.questionFor(VoiceField.category, strings),
                      onEdit: () => _openForm(context, ref),
                    ),
                    const AppDivider(),
                    ExtractedRow(
                      label: strings.txnDate,
                      value: draft.date == null
                          ? null
                          : DateLabels.of(context).full(draft.date!),
                      isUncertain: extraction.isUncertainAbout(VoiceField.date),
                      question: extraction.questionFor(VoiceField.date, strings),
                      onEdit: () => _openForm(context, ref),
                    ),
                    const AppDivider(),
                    ExtractedRow(
                      label: strings.txnDescription,
                      value: draft.description.isEmpty
                          ? null
                          : draft.description,
                      emptyLabel: strings.txnNone,
                      onEdit: () => _openForm(context, ref),
                    ),
                    const AppDivider(),
                    ExtractedRow(
                      label: strings.currencyLabel,
                      value: Currency.tzs.code,
                      onEdit: () => _openForm(context, ref),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: AppSpacing.lg),
              AppButton.text(
                label: strings.voiceBackToTranscript,
                icon: AppIcons.back,
                isFullWidth: true,
                onPressed: controller.backToTranscript,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.md,
            AppSpacing.screenH,
            AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (extraction.isReadyToSave)
                AppButton.primary(
                  label: strings.voiceConfirmAndSave,
                  icon: AppIcons.check,
                  isLoading: isSaving,
                  onPressed: isSaving ? null : () => _save(context, ref),
                )
              else
                // Nothing to confirm yet: the missing field has to be
                // filled before there is a transaction to agree to, so
                // the primary action takes the user there rather than
                // offering a save that would be refused.
                AppButton.primary(
                  label: strings.voiceAddMissing,
                  icon: AppIcons.edit,
                  onPressed: () => _openForm(context, ref),
                ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  // Only alongside a confirmation. When the primary
                  // button already says "Add the missing details", a
                  // second one going to the same form is just a second
                  // way to say the same thing.
                  if (extraction.isReadyToSave)
                    Expanded(
                      child: AppButton.text(
                        label: strings.voiceEditDetails,
                        onPressed: () => _openForm(context, ref),
                      ),
                    ),
                  Expanded(
                    child: AppButton.text(
                      label: strings.actionCancel,
                      onPressed: () {
                        controller.cancel();
                        _leaveVoice(context);
                      },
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

  /// Hands the draft to the form from Phase 05.
  ///
  /// `pushReplacement`, not `push`: the voice screen has done its job
  /// once the fields are on a form, and leaving it underneath would let
  /// the user save the same thing twice — once on the form and again on
  /// the review it came back to.
  void _openForm(BuildContext context, WidgetRef ref) {
    final read = ref.read(voiceControllerProvider).extraction;
    final draft = read is VoiceExtraction ? read.draft : null;
    ref.read(voiceControllerProvider.notifier).reset();
    context.pushReplacement(Routes.transactionNew, extra: draft);
  }

  Future<void> _save(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;
    final controller = ref.read(voiceControllerProvider.notifier);
    final read = session.extraction;
    if (read is! VoiceExtraction) return;
    final draft = read.draft;
    final actions = ref.read(transactionActionsProvider);
    final today = ref.read(clockProvider)();

    // A second tap while the first save is in flight does nothing. The
    // button is disabled too, but a fast double tap can land before the
    // rebuild, and a duplicate transaction is not a cosmetic bug.
    if (!controller.saving()) return;

    try {
      await actions.add(
        Transaction.create(
          id: actions.newId(),
          type: draft.type!,
          magnitudeMinorUnits: draft.magnitudeMinorUnits!,
          categoryId: draft.categoryId!,
          // The id, not a label: a saved record belongs to no one
          // language, and the screens that show it look the wording up.
          categoryLabel: draft.categoryId!,
          description: draft.description.trim(),
          date: draft.date ?? today,
          createdAt: today,
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      controller.saveFailed(apiMessage(strings, error));
      AppSnackbar.error(context, apiMessage(strings, error));
      return;
    }

    controller.reset();
    if (!context.mounted) return;
    AppSnackbar.success(context, strings.txnSaved);
    _leaveVoice(context);
  }
}

/// Something went wrong, said in a way that does not blame the user.
class _Error extends ConsumerWidget {
  const _Error({required this.session});

  final VoiceSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final controller = ref.read(voiceControllerProvider.notifier);

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.screenH),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EmptyState(
              icon: AppIcons.voice,
              title: strings.voiceNotCaughtTitle,
              message:
                  session.errorMessage ??
                  strings.voiceNotCaughtBody,
              actionLabel: strings.actionRetry,
              actionIcon: AppIcons.refresh,
              onAction: controller.reset,
            ),
            const SizedBox(height: AppSpacing.md),
            AppButton.text(
              label: strings.voiceEnterManually,
              icon: AppIcons.edit,
              isFullWidth: true,
              onPressed: () {
                controller.reset();
                context.pushReplacement(Routes.transactionNew);
              },
            ),
          ],
        ),
      ),
    );
  }
}

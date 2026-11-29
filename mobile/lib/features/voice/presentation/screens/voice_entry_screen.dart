import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/time/clock.dart';
import '../../../transactions/domain/date_labels.dart';
import '../../../transactions/domain/transaction.dart';
import '../../../transactions/presentation/providers/transaction_providers.dart';
import '../../data/device_speech_service.dart';
import '../../domain/speech_service.dart';
import '../../domain/voice_extraction.dart';
import '../../domain/voice_language.dart';
import '../../domain/voice_session.dart';
import '../providers/voice_providers.dart';
import '../widgets/voice_widgets.dart';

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
    unawaited(_speech?.cancel());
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
          title: 'Say it',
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
          'What did you spend or earn?',
          textAlign: TextAlign.center,
          style: AppTypography.titleScreen.copyWith(color: finance.textPrimary),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          "Just say it naturally. We'll help organise it.",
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
          'Tap to start',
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
          label: 'Enter transaction manually',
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
            label: 'Recording, ${session.elapsedLabel}',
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
                      session.language.listening,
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
            'Tap to stop when you are done',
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
            label: 'Stop and continue',
            onPressed: controller.stopRecording,
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton.text(
            label: 'Cancel',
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
    return const Center(
      child: LoadingState(message: 'Getting the microphone ready…'),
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
    final controller = ref.read(voiceControllerProvider.notifier);
    final available = session.availability?.available ?? const <VoiceLanguage>{};

    final (title, message) = switch (session.blocker) {
      SpeechBlocker.permissionDenied => (
        'LifePilot needs the microphone',
        'To record a transaction by speaking, the app needs permission to '
            'use the microphone. Nothing is recorded until you tap the '
            'button, and the audio is not kept.',
      ),
      SpeechBlocker.permissionPermanentlyDenied => (
        'Microphone access is turned off',
        'Android is set to refuse this app the microphone. You can turn it '
            'back on in Settings — or just type the transaction instead.',
      ),
      SpeechBlocker.noRecogniser => (
        'This phone cannot do speech',
        'There is no speech recogniser installed, so LifePilot cannot listen '
            'on this device. Typing a transaction works exactly the same way.',
      ),
      SpeechBlocker.languageUnavailable => (
        'That language is not installed',
        available.isEmpty
            ? 'This phone has no speech language LifePilot can use. You can '
                  'type the transaction instead.'
            : 'This phone cannot hear ${session.language.label}. It can hear '
                  '${available.map((l) => l.label).join(' and ')} — or you can type the transaction '
                  'instead.',
      ),
      SpeechBlocker.none => (
        'Speech is not available',
        'You can type the transaction instead.',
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
                  ? 'Allow microphone'
                  : null,
              actionIcon: AppIcons.voice,
              onAction: session.blocker == SpeechBlocker.permissionDenied
                  ? controller.startRecording
                  : null,
            ),
            const SizedBox(height: AppSpacing.md),

            if (session.blocker == SpeechBlocker.permissionPermanentlyDenied)
              AppButton.secondary(
                label: 'Open Settings',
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
                    label: 'Speak ${language.label} instead',
                    isFullWidth: true,
                    onPressed: () {
                      controller.setLanguage(language);
                      controller.startRecording();
                    },
                  ),
                ),

            const SizedBox(height: AppSpacing.sm),
            AppButton.text(
              label: 'Enter transaction manually',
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
    return const Center(
      child: LoadingState(message: 'Understanding your transaction…'),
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
                  label: 'What you said',
                  controller: _text,
                  maxLines: 3,
                  autofocus: true,
                  helper: 'Fix a word we got wrong and we will read it again.',
                )
              else
                TranscriptCard(transcript: transcript),
              const SizedBox(height: AppSpacing.lg),

              if (_isEditing)
                Row(
                  children: [
                    Expanded(
                      child: AppButton.outlined(
                        label: 'Discard',
                        onPressed: () => setState(() {
                          _text.text = transcript.text;
                          _isEditing = false;
                        }),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: AppButton.primary(
                        label: 'Use this',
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
                        label: 'Edit text',
                        icon: AppIcons.edit,
                        onPressed: () => setState(() => _isEditing = true),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: AppButton.outlined(
                        label: 'Try again',
                        icon: AppIcons.refresh,
                        onPressed: controller.reset,
                      ),
                    ),
                  ],
                ),

              const SizedBox(height: AppSpacing.lg),
              Text(
                'Nothing is saved yet. The next screen shows what we '
                'understood, for you to check.',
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
            label: 'Continue',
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
    final finance = context.finance;
    final controller = ref.read(voiceControllerProvider.notifier);
    final extraction = session.extraction;
    if (extraction == null) return const SizedBox.shrink();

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
                        'Please review your transaction before saving. These '
                        'are suggestions from what you said.',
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
                      label: 'Money',
                      value: switch (draft.type) {
                        TransactionType.expense => 'Out',
                        TransactionType.income => 'In',
                        null => null,
                      },
                      isUncertain: extraction.isUncertainAbout(VoiceField.type),
                      question: extraction.questionFor(VoiceField.type),
                      onEdit: () => _openForm(context, ref),
                    ),
                    const AppDivider(),
                    ExtractedRow(
                      label: 'Amount',
                      value: draft.magnitudeMinorUnits == null
                          ? null
                          : Money(draft.magnitudeMinorUnits!).format(),
                      isUncertain: extraction.isUncertainAbout(
                        VoiceField.amount,
                      ),
                      question: extraction.questionFor(VoiceField.amount),
                      onEdit: () => _openForm(context, ref),
                    ),
                    const AppDivider(),
                    ExtractedRow(
                      label: 'Category',
                      value: draft.categoryLabel,
                      isUncertain: extraction.isUncertainAbout(
                        VoiceField.category,
                      ),
                      question: extraction.questionFor(VoiceField.category),
                      onEdit: () => _openForm(context, ref),
                    ),
                    const AppDivider(),
                    ExtractedRow(
                      label: 'Date',
                      value: draft.date == null
                          ? null
                          : DateLabels.full(draft.date!),
                      isUncertain: extraction.isUncertainAbout(VoiceField.date),
                      question: extraction.questionFor(VoiceField.date),
                      onEdit: () => _openForm(context, ref),
                    ),
                    const AppDivider(),
                    ExtractedRow(
                      label: 'Description',
                      value: draft.description.isEmpty
                          ? null
                          : draft.description,
                      emptyLabel: 'None',
                      onEdit: () => _openForm(context, ref),
                    ),
                    const AppDivider(),
                    ExtractedRow(
                      label: 'Currency',
                      value: Currency.tzs.code,
                      onEdit: () => _openForm(context, ref),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: AppSpacing.lg),
              AppButton.text(
                label: 'Back to what you said',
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
                  label: 'Confirm & save',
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
                  label: 'Add the missing details',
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
                        label: 'Edit details',
                        onPressed: () => _openForm(context, ref),
                      ),
                    ),
                  Expanded(
                    child: AppButton.text(
                      label: 'Cancel',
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
    final draft = ref.read(voiceControllerProvider).extraction?.draft;
    ref.read(voiceControllerProvider.notifier).reset();
    context.pushReplacement(Routes.transactionNew, extra: draft);
  }

  Future<void> _save(BuildContext context, WidgetRef ref) async {
    final controller = ref.read(voiceControllerProvider.notifier);
    final draft = session.extraction!.draft;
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
          categoryLabel: draft.categoryLabel!,
          description: draft.description.trim(),
          date: draft.date ?? today,
          createdAt: today,
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      controller.saveFailed('$error');
      AppSnackbar.error(context, 'Could not save that. $error');
      return;
    }

    controller.reset();
    if (!context.mounted) return;
    AppSnackbar.success(context, 'Transaction saved');
    _leaveVoice(context);
  }
}

/// Something went wrong, said in a way that does not blame the user.
class _Error extends ConsumerWidget {
  const _Error({required this.session});

  final VoiceSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(voiceControllerProvider.notifier);

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.screenH),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EmptyState(
              icon: AppIcons.voice,
              title: 'We did not catch that',
              message:
                  session.errorMessage ??
                  'Please try again, or enter the transaction yourself.',
              actionLabel: 'Try again',
              actionIcon: AppIcons.refresh,
              onAction: controller.reset,
            ),
            const SizedBox(height: AppSpacing.md),
            AppButton.text(
              label: 'Enter transaction manually',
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

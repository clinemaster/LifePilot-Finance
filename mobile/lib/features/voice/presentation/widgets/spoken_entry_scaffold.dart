import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/platform/forget.dart';
import '../../../../core/router/routes.dart';
import '../../data/device_speech_service.dart';
import '../../domain/speech_service.dart';
import '../../domain/voice_language.dart';
import '../../domain/voice_session.dart';
import '../providers/voice_providers.dart';
import 'voice_widgets.dart';

/// Everything a spoken-entry screen needs that differs by what is being
/// spoken.
///
/// ## Why this exists rather than three screens
///
/// Eight of the nine stages — ready, asking for the microphone,
/// listening, working it out, what-we-heard, blocked, and
/// something-went-wrong — are the same screen whatever the sentence was
/// about. Only the **review** differs, because only the review knows
/// what kind of record it is confirming.
///
/// Writing them three times would have duplicated `_Blocked`'s five
/// cases, which is the one widget here nobody should ever have to get
/// right twice: it is the screen somebody sees when the microphone will
/// not work, and three of its five cases are the only place the app
/// tells them what to do about it.
///
/// ## Why two functions instead of a provider
///
/// Riverpod's providers are invariant, so
/// `NotifierProvider<VoiceController, VoiceSession>` is not a subtype of
/// `NotifierProvider<SpokenEntryController, VoiceSession>` — passing one
/// where the other is expected does not compile. The alternatives were
/// generics threaded through eight widgets, or a cast in every screen.
///
/// Taking a pair of functions has neither, and does not reach into
/// Riverpod's internals either: `ProviderListenable` is not exported
/// from `flutter_riverpod`, so a field holding one would mean importing
/// `src/`. Each screen closes over its own strongly typed provider and
/// hands back what it reads.
class SpokenEntryKind {
  const SpokenEntryKind({
    required this.sessionOf,
    required this.controllerOf,
    required this.title,
    required this.prompt,
    required this.promptHint,
    required this.manualRoute,
    required this.examples,
    required this.review,
  });

  /// Watches the current attempt. Called from `build`, as `watch` must be.
  final VoiceSession Function(WidgetRef) sessionOf;

  /// How to reach the controller driving it.
  final SpokenEntryController Function(WidgetRef) controllerOf;

  final String Function(AppStrings) title;

  /// The two lines on the opening screen: what to do, and what it does.
  final String Function(AppStrings) prompt;
  final String Function(AppStrings) promptHint;

  /// Where "enter it myself" goes. Every one of the three offers a way
  /// out of speaking, on four different screens — a voice feature that
  /// corners somebody into using it is worse than no voice feature.
  final String manualRoute;

  /// Sentences somebody could say, in the language they are speaking.
  final Widget Function(VoiceLanguage) examples;

  /// The one stage that knows what it is looking at.
  final Widget Function(VoiceSession) review;
}

/// Leaves a spoken-entry screen.
///
/// Normally a pop, because the screen is pushed over whatever the user
/// was doing. A deep link straight to it has nothing underneath, so it
/// falls back to the dashboard rather than throwing — the user did not
/// ask to be stranded on a screen with no way back.
void leaveSpokenEntry(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(Routes.home);
  }
}

/// Saying a record instead of typing it.
///
/// ## Nothing is saved until the user says so
///
/// The extraction is a suggestion, shown as one. A voice feature that
/// files money on its own is one people stop trusting the first time it
/// mishears — so the primary button is a confirmation, and every field
/// it is confirming can be changed first.
class SpokenEntryScaffold extends ConsumerStatefulWidget {
  const SpokenEntryScaffold({required this.kind, super.key});

  final SpokenEntryKind kind;

  @override
  ConsumerState<SpokenEntryScaffold> createState() =>
      _SpokenEntryScaffoldState();
}

class _SpokenEntryScaffoldState extends ConsumerState<SpokenEntryScaffold> {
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
    final kind = widget.kind;
    final session = kind.sessionOf(ref);
    final controller = kind.controllerOf(ref);

    return PopScope(
      // Leaving mid-attempt throws the attempt away rather than leaving a
      // timer running behind a screen nobody is looking at.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) controller.reset();
      },
      child: Scaffold(
        appBar: AppTopBar(
          title: kind.title(context.strings),
          showBack: true,
          onBack: () {
            controller.reset();
            leaveSpokenEntry(context);
          },
        ),
        body: SafeArea(
          child: switch (session.stage) {
            VoiceStage.idle => SpokenIdle(kind: kind, session: session),
            VoiceStage.preparing => const SpokenPreparing(),
            VoiceStage.recording =>
              SpokenRecording(kind: kind, session: session),
            VoiceStage.processing => const SpokenProcessing(),
            VoiceStage.transcribed =>
              SpokenTranscribed(kind: kind, session: session),
            VoiceStage.review || VoiceStage.saving => kind.review(session),
            VoiceStage.blocked => SpokenBlocked(kind: kind, session: session),
            VoiceStage.error => SpokenError(kind: kind, session: session),
          },
        ),
      ),
    );
  }
}

/// Ready, and explaining itself.
class SpokenIdle extends ConsumerWidget {
  const SpokenIdle({required this.kind, required this.session, super.key});

  final SpokenEntryKind kind;
  final VoiceSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final controller = kind.controllerOf(ref);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.lg,
        AppSpacing.screenH,
        AppSpacing.xxl,
      ),
      children: [
        Text(
          kind.prompt(context.strings),
          textAlign: TextAlign.center,
          style: AppTypography.titleScreen.copyWith(color: finance.textPrimary),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          kind.promptHint(context.strings),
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

        kind.examples(session.language),
        const SizedBox(height: AppSpacing.lg),

        // The way out, kept quiet but kept present: a voice feature that
        // corners someone into using it is worse than no voice feature.
        AppButton.text(
          label: context.strings.voiceEnterManually,
          icon: AppIcons.edit,
          isFullWidth: true,
          onPressed: () => context.pushReplacement(kind.manualRoute),
        ),
      ],
    );
  }
}

/// Listening, and saying so.
class SpokenRecording extends ConsumerWidget {
  const SpokenRecording({
    required this.kind,
    required this.session,
    super.key,
  });

  final SpokenEntryKind kind;
  final VoiceSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final controller = kind.controllerOf(ref);

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.screenH),
      child: Column(
        children: [
          const Spacer(),
          Semantics(
            liveRegion: true,
            label: context.strings.voiceRecordingLabel(session.elapsedLabel),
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
                    Flexible(
                      child: Text(
                        session.language.listening(context.strings),
                        style: AppTypography.label.copyWith(
                          color: finance.expenseText,
                        ),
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
class SpokenPreparing extends StatelessWidget {
  const SpokenPreparing({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: LoadingState(message: context.strings.voicePreparingMic),
    );
  }
}

/// Working it out.
class SpokenProcessing extends StatelessWidget {
  const SpokenProcessing({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: LoadingState(message: context.strings.voiceUnderstanding),
    );
  }
}

/// The microphone cannot be used, and what to do about it.
///
/// Five different problems with five different ways out. Collapsing them
/// into one "speech unavailable" message would leave the user with
/// nothing to act on in most of them.
class SpokenBlocked extends ConsumerWidget {
  const SpokenBlocked({required this.kind, required this.session, super.key});

  final SpokenEntryKind kind;
  final VoiceSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final controller = kind.controllerOf(ref);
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
        child: SingleChildScrollView(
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
                      label: strings.voiceSpeakInstead(language.label(strings)),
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
                  context.pushReplacement(kind.manualRoute);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What we heard, before anything is derived from it.
class SpokenTranscribed extends ConsumerStatefulWidget {
  const SpokenTranscribed({
    required this.kind,
    required this.session,
    super.key,
  });

  final SpokenEntryKind kind;
  final VoiceSession session;

  @override
  ConsumerState<SpokenTranscribed> createState() => _SpokenTranscribedState();
}

class _SpokenTranscribedState extends ConsumerState<SpokenTranscribed> {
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
    final controller = widget.kind.controllerOf(ref);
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

/// Something went wrong, said plainly.
class SpokenError extends ConsumerWidget {
  const SpokenError({required this.kind, required this.session, super.key});

  final SpokenEntryKind kind;
  final VoiceSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final controller = kind.controllerOf(ref);

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.screenH),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              EmptyState(
                icon: AppIcons.voice,
                title: strings.voiceNotCaughtTitle,
                message: session.errorMessage ?? strings.voiceNotCaughtBody,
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
                  context.pushReplacement(kind.manualRoute);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/time/clock.dart';
import '../../../savings/domain/savings_goal.dart';
import '../../../savings/presentation/providers/savings_providers.dart';
import '../../domain/spoken_plan.dart';
import '../../domain/voice_extraction.dart';
import '../../domain/voice_session.dart';
import '../providers/voice_providers.dart';
import '../widgets/spoken_entry_scaffold.dart';
import '../widgets/voice_widgets.dart';

/// Saying a savings goal instead of typing it.
///
/// Eight of the nine stages are [SpokenEntryScaffold]'s. What is here is
/// the review, because the review is the only stage that knows what kind
/// of record it is confirming.
///
/// ## The name is shown as a guess, and the save still works
///
/// Decision **D402**: a goal's name is a noun phrase pulled out of free
/// speech, which a rule reader cannot do the way it reads an amount. The
/// server reports a found one as **placed** rather than certain, and this
/// screen says so in a line under the row — but it does **not** block the
/// save, because a name the reader got right is the common case and
/// stopping on it every time would make the feature slower than typing.
///
/// A sentence that named *nothing* is different: that is uncertainty
/// rather than imprecision, and then the primary button opens the form.
class SpokenGoalScreen extends StatelessWidget {
  const SpokenGoalScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SpokenEntryScaffold(
      kind: SpokenEntryKind(
        sessionOf: (ref) => ref.watch(spokenGoalControllerProvider),
        controllerOf: (ref) => ref.read(spokenGoalControllerProvider.notifier),
        title: (strings) => strings.voiceGoalTitle,
        prompt: (strings) => strings.voiceGoalPrompt,
        promptHint: (strings) => strings.voiceGoalPromptHint,
        manualRoute: Routes.goalNew,
        manualLabel: (strings) => strings.voiceEnterGoalManually,
        examples: (language) => VoiceExamples(sentences: language.goalExamples),
        review: (session) => _Review(session: session),
      ),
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
    final controller = ref.read(spokenGoalControllerProvider.notifier);

    // Narrowed rather than assumed: the session holds a `SpokenDraft`,
    // and this screen is the one that asked for a goal.
    final read = session.extraction;
    if (read is! SpokenGoal) return const SizedBox.shrink();

    final draft = read.draft;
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
                        strings.voiceGoalReviewNote,
                        style: AppTypography.caption.copyWith(
                          color: finance.infoText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              TranscriptCard(transcript: read.transcript),
              const SizedBox(height: AppSpacing.lg),

              for (final warning in read.warnings) ...[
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
                      label: strings.goalName,
                      value: draft.name.isEmpty ? null : draft.name,
                      isUncertain: read.isUncertainAbout(VoiceField.name),
                      question: read.isUncertainAbout(VoiceField.name)
                          ? read.questionFor(VoiceField.name, strings)
                          : null,
                      onEdit: () => _openForm(context, ref),
                    ),
                    const AppDivider(),
                    ExtractedRow(
                      label: strings.goalTargetAmount,
                      value: draft.targetMinorUnits == null
                          ? null
                          : Money(draft.targetMinorUnits!).format(),
                      isUncertain: read.isUncertainAbout(VoiceField.target),
                      question: read.isUncertainAbout(VoiceField.target)
                          ? read.questionFor(VoiceField.target, strings)
                          : null,
                      onEdit: () => _openForm(context, ref),
                    ),
                    const AppDivider(),
                    ExtractedRow(
                      label: strings.goalTargetDate,
                      value: draft.targetDate == null
                          ? null
                          : DateLabels.of(context).full(draft.targetDate!),
                      // Not "Not heard". A goal with no date is a goal
                      // all the same — "when I can" is how most emergency
                      // funds are actually saved — so an empty deadline
                      // is an answer rather than a failure to hear one.
                      emptyLabel: strings.voiceNoDeadline,
                      isUncertain: read.isUncertainAbout(VoiceField.deadline),
                      question: read.isUncertainAbout(VoiceField.deadline)
                          ? read.questionFor(VoiceField.deadline, strings)
                          : null,
                      onEdit: () => _openForm(context, ref),
                    ),
                  ],
                ),
              ),

              // Said only when there is a name to doubt. D402: placed,
              // not certain — and the user is the only one who can tell.
              if (read.nameWasPlaced) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  strings.voiceNamePlacedHint,
                  style: AppTypography.caption.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ],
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
          child: Column(
            children: [
              if (read.isReadyToSave)
                AppButton.primary(
                  label: strings.voiceConfirmAndSave,
                  icon: AppIcons.check,
                  isFullWidth: true,
                  onPressed: isSaving ? null : () => _save(context, ref),
                )
              else
                AppButton.primary(
                  label: strings.voiceAddMissing,
                  icon: AppIcons.edit,
                  isFullWidth: true,
                  onPressed: () => _openForm(context, ref),
                ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  if (read.isReadyToSave)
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
                        leaveSpokenEntry(context);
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

  Future<void> _save(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;
    final controller = ref.read(spokenGoalControllerProvider.notifier);
    final read = session.extraction;
    if (read is! SpokenGoal) return;

    final draft = read.draft;
    final actions = ref.read(savingsActionsProvider);
    final now = ref.read(clockProvider)();

    // A second tap while the first save is in flight does nothing.
    if (!controller.saving()) return;

    try {
      await actions.create(
        SavingsGoal(
          id: actions.newId(),
          name: draft.name.trim(),
          target: Money(draft.targetMinorUnits!),
          createdAt: now,
          targetDate: draft.targetDate,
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
    AppSnackbar.success(context, strings.goalCreated);
    leaveSpokenEntry(context);
  }

  /// Hands the draft to the goal form.
  ///
  /// `pushReplacement`, not `push`: this screen has done its job once the
  /// fields are on a form, and leaving it underneath would let the user
  /// save the same goal twice — once on the form and again on the review
  /// it came back to.
  void _openForm(BuildContext context, WidgetRef ref) {
    final read = ref.read(spokenGoalControllerProvider).extraction;
    final draft = read is SpokenGoal ? read.draft : null;
    ref.read(spokenGoalControllerProvider.notifier).reset();
    context.pushReplacement(Routes.goalNew, extra: draft);
  }
}

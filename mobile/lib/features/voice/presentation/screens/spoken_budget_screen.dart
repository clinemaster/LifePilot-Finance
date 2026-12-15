import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/category_labels.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../budgets/domain/budget.dart';
import '../../../budgets/domain/budget_draft.dart';
import '../../../budgets/presentation/providers/budget_providers.dart';
import '../../domain/spoken_plan.dart';
import '../../domain/voice_extraction.dart';
import '../../domain/voice_session.dart';
import '../providers/voice_providers.dart';
import '../widgets/spoken_entry_scaffold.dart';
import '../widgets/voice_widgets.dart';

/// Saying a budget instead of typing it.
///
/// Eight of the nine stages are [SpokenEntryScaffold]'s. What is here is
/// the review, because the review is the only stage that knows what kind
/// of record it is confirming.
///
/// ## Confirm and save, or open the form — the same two as a transaction
///
/// When every field the save needs is there, the primary button saves:
/// somebody who spoke a budget to be quick should not be sent to a form
/// to retype it. When something is missing the primary button opens the
/// form instead, because offering a save that would be refused is worse
/// than naming what is needed.
///
/// ## This app has no standing budget, and the review says so
///
/// The server reads *"bajeti ya chakula laki tatu kwa mwezi"* as a budget
/// that **stands every month** and sends `month: null` for it. The app's
/// own `Budget` has no such idea: `year` and `month` are required and
/// `ApiBudgetRepository.create` always sends one, so every budget this
/// app files belongs to a particular month.
///
/// So the month row shows the month it will actually be filed under —
/// never "every month", which would be a promise the save cannot keep —
/// and a note underneath says what happened when the sentence asked for
/// every month. Narrowing it silently is the quiet kind of wrongness
/// this project exists to avoid; risk **R111** is the gap itself.
class SpokenBudgetScreen extends StatelessWidget {
  const SpokenBudgetScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SpokenEntryScaffold(
      kind: SpokenEntryKind(
        sessionOf: (ref) => ref.watch(spokenBudgetControllerProvider),
        controllerOf: (ref) =>
            ref.read(spokenBudgetControllerProvider.notifier),
        title: (strings) => strings.voiceBudgetTitle,
        prompt: (strings) => strings.voiceBudgetPrompt,
        promptHint: (strings) => strings.voiceBudgetPromptHint,
        manualRoute: Routes.budgetNew,
        manualLabel: (strings) => strings.voiceEnterBudgetManually,
        examples: (language) =>
            VoiceExamples(sentences: language.budgetExamples),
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
    final controller = ref.read(spokenBudgetControllerProvider.notifier);

    // Narrowed rather than assumed: the session holds a `SpokenDraft`,
    // and this screen is the one that asked for a budget.
    final read = session.extraction;
    if (read is! SpokenBudget) return const SizedBox.shrink();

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
                        strings.voiceBudgetReviewNote,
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

              // Anything the reader wanted to say that is not about a
              // single field. Shown rather than dropped: the user is the
              // one who can resolve it.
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
                      label: strings.voiceBudgetKindLabel,
                      value: draft.kind.label(strings),
                      onEdit: () => _openForm(context, ref),
                    ),
                    ExtractedRow(
                      label: strings.txnAmount,
                      value: draft.limitMinorUnits == null
                          ? null
                          : Money(draft.limitMinorUnits!).format(),
                      isUncertain: read.isUncertainAbout(VoiceField.amount),
                      question: read.isUncertainAbout(VoiceField.amount)
                          ? read.questionFor(VoiceField.amount, strings)
                          : null,
                      onEdit: () => _openForm(context, ref),
                    ),
                    if (!draft.isOverall)
                      ExtractedRow(
                        label: strings.txnCategory,
                        value: draft.categoryId == null
                            ? null
                            : CategoryLabels.of(
                                strings,
                                draft.categoryId!,
                                fallback: draft.categoryLabel,
                              ),
                        isUncertain: read.isUncertainAbout(VoiceField.category),
                        question: read.isUncertainAbout(VoiceField.category)
                            ? read.questionFor(VoiceField.category, strings)
                            : null,
                        onEdit: () => _openForm(context, ref),
                      ),
                    ExtractedRow(
                      label: strings.reportKindMonth,
                      // The month the save will use, resolved here so
                      // the row cannot show one thing and file another.
                      value: DateLabels.of(
                        context,
                      ).monthAndYear(_filedUnder(ref, draft)),
                      isUncertain: read.isUncertainAbout(VoiceField.month),
                      question: read.isUncertainAbout(VoiceField.month)
                          ? read.questionFor(VoiceField.month, strings)
                          : null,
                      onEdit: () => _openForm(context, ref),
                    ),
                  ],
                ),
              ),

              // Only when the sentence asked for every month and this
              // app cannot keep one.
              if (draft.month == null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  strings.voiceBudgetStandingNote,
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
                  // Disabled while a save is in flight, and the save
                  // itself refuses a second call — a fast double tap can
                  // land before the rebuild, and a duplicate budget is
                  // not a cosmetic bug.
                  onPressed: isSaving ? null : () => _save(context, ref),
                )
              else
                // Something is missing, so the primary action takes the
                // user to the form rather than offering a save that
                // would be refused.
                AppButton.primary(
                  label: strings.voiceAddMissing,
                  icon: AppIcons.edit,
                  isFullWidth: true,
                  onPressed: () => _openForm(context, ref),
                ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  // Only alongside a confirmation: when the primary
                  // button already says "Add the missing details", a
                  // second one going to the same form says nothing new.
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

  /// Which month the budget will be filed under.
  ///
  /// The one the sentence named, or the month the budget screens are
  /// showing — which is what `BudgetFormScreen` itself falls back to, so
  /// the review and the save agree by construction rather than by
  /// coincidence.
  DateTime _filedUnder(WidgetRef ref, BudgetDraft draft) {
    final month = draft.month;
    if (month != null) {
      final parsed = DateTime.tryParse('$month-01');
      if (parsed != null) return parsed;
    }
    final showing = ref.read(budgetMonthProvider);
    return DateTime(showing.year, showing.month);
  }

  Future<void> _save(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;
    final controller = ref.read(spokenBudgetControllerProvider.notifier);
    final read = session.extraction;
    if (read is! SpokenBudget) return;

    final draft = read.draft;
    final actions = ref.read(budgetActionsProvider);
    final filed = _filedUnder(ref, draft);

    if (!controller.saving()) return;

    try {
      await actions.create(
        Budget(
          id: actions.newId(),
          kind: draft.kind,
          amount: Money(draft.limitMinorUnits!),
          year: filed.year,
          month: filed.month,
          categoryId: draft.categoryId,
          // The id, not a label: a saved record belongs to no one
          // language, and the screens that show it look the wording up.
          categoryLabel: draft.categoryId,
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
    AppSnackbar.success(context, strings.budgetCreated);
    leaveSpokenEntry(context);
  }

  /// Hands the draft to the budget form.
  ///
  /// `pushReplacement`, not `push`: this screen has done its job once the
  /// fields are on a form, and leaving it underneath would let the user
  /// save the same budget twice — once on the form and again on the
  /// review it came back to.
  void _openForm(BuildContext context, WidgetRef ref) {
    final read = ref.read(spokenBudgetControllerProvider).extraction;
    final draft = read is SpokenBudget ? read.draft : null;
    ref.read(spokenBudgetControllerProvider.notifier).reset();
    context.pushReplacement(Routes.budgetNew, extra: draft);
  }
}

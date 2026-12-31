import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/category_labels.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/speech/domain/voice_language.dart';
import '../../../../core/time/clock.dart';
import '../../../settings/presentation/providers/settings_providers.dart';
import '../../../transactions/domain/payment_method.dart';
import '../../../transactions/domain/transaction.dart';
import '../../../transactions/presentation/providers/transaction_providers.dart';
import '../../domain/voice_extraction.dart';
import '../../domain/voice_session.dart';
import '../providers/voice_providers.dart';
import '../widgets/spoken_entry_scaffold.dart';
import '../widgets/voice_widgets.dart';

/// Saying a transaction instead of typing it.
///
/// ## One screen, nine stages, and only one of them is here
///
/// Ready, listening, understanding, what-we-heard, what-we-understood,
/// blocked, and something-went-wrong are stages of one attempt rather
/// than separate screens: the user's place in the flow never moves, only
/// what the screen is showing them, and Cancel always means the same
/// thing.
///
/// Eight of those nine are [SpokenEntryScaffold]'s, shared with the
/// spoken budget and the spoken goal — Release 2 Phase F2b. What is left
/// here is the review, because the review is the only stage that knows
/// what kind of record it is confirming.
class VoiceEntryScreen extends StatelessWidget {
  const VoiceEntryScreen({super.key, this.initialType});

  /// The side of the ledger the user pressed to get here, if any.
  ///
  /// Release 2 Phase G: *Add expense* and *Add income* now open this
  /// screen rather than the form, so the tap that used to preselect a
  /// form's type arrives here instead. It is carried through to the
  /// keyboard fallback and to the form a half-understood sentence hands
  /// over to — and it never silences a question the server asked, which
  /// is the whole of [_Review._openForm]'s one subtlety.
  final TransactionType? initialType;

  @override
  Widget build(BuildContext context) {
    return SpokenEntryScaffold(
      kind: SpokenEntryKind(
        sessionOf: (ref) => ref.watch(voiceControllerProvider),
        controllerOf: (ref) => ref.read(voiceControllerProvider.notifier),
        title: (strings) => strings.voiceTitle,
        prompt: (strings) => strings.voicePrompt,
        promptHint: (strings) => strings.voicePromptHint,
        manualRoute: initialType == null
            ? Routes.transactionNew
            : Routes.transactionNewOfType(initialType!.name),
        manualLabel: (strings) => strings.voiceEnterManually,
        examples: (language) => VoiceExamples(sentences: language.examples),
        review: (session) =>
            _Review(session: session, initialType: initialType),
        // Two chips rather than three, at the owner's request on
        // 2026-12-31. **This does not stop anybody speaking Kiswahili
        // here**: `automatic` accepts it and shows Kiswahili examples,
        // and `VoiceLanguage.swahili` is untouched — the budget screen,
        // the goal screen, the notepad's dictation and the meeting
        // recorder all still name it. What went is the chip.
        languages: const [VoiceLanguage.automatic, VoiceLanguage.english],
      ),
    );
  }
}

/// What we understood, for the user to confirm or correct.
///
/// ## Stateful for one reason
///
/// The trusted-save path (Release 2 Phase G) has to fire **once**, after
/// the first frame, and never again for the same extraction. A
/// `ConsumerWidget` has nowhere to remember that it already did, and
/// saving from inside `build` is saving during a build.
class _Review extends ConsumerStatefulWidget {
  const _Review({required this.session, this.initialType});

  final VoiceSession session;
  final TransactionType? initialType;

  @override
  ConsumerState<_Review> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<_Review> {
  /// Whether the automatic save has already been considered.
  ///
  /// Considered, not performed: a decision not to save is just as final,
  /// because the alternative is re-asking on every rebuild and saving the
  /// moment a setting changes under a screen somebody is reading.
  bool _autoSaveSettled = false;

  VoiceSession get session => widget.session;

  @override
  void initState() {
    super.initState();
    // After the first frame. The user sees what is about to be saved even
    // when they are not being asked to approve it, which is what makes
    // the undo meaningful rather than a message about something invisible.
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeSaveItself());
  }

  /// Saves without asking, if and only if the user has said that is fine.
  ///
  /// Three conditions, and every one of them is somebody else's judgement
  /// rather than this screen's:
  ///
  /// - the **user** turned the setting on (`trustedVoiceSaveProvider`);
  /// - the **server** called its own reading high confidence
  ///   (`VoiceExtraction.isConfident`, read from `confidence.overall`);
  /// - the draft is complete on the same terms a manual confirmation
  ///   needs (`isReadyToSave`).
  ///
  /// `requires_review` is **not** consulted, and that is deliberate: it is
  /// a constant the server sends to say it never authorises an unreviewed
  /// save, which stays true. What changed is that the person holding the
  /// phone may authorise one for themselves, and the thing they are
  /// allowed to rely on is the confidence the server actually reports.
  Future<void> _maybeSaveItself() async {
    if (!mounted || _autoSaveSettled) return;
    _autoSaveSettled = true;

    final read = session.extraction;
    if (read is! VoiceExtraction) return;
    if (!read.isConfident || !read.isReadyToSave) return;
    if (!ref.read(trustedVoiceSaveProvider)) return;

    await _save(context, ref, automatic: true);
  }

  @override
  Widget build(BuildContext context) {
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
                    // Release 2 Phase G's two. Named for the side of the
                    // ledger, like the form's own field: "Paid to" on an
                    // income record asks the wrong question.
                    ExtractedRow(
                      label: (draft.type ?? widget.initialType)?.isIncome ??
                              false
                          ? strings.txnReceivedFrom
                          : strings.txnPaidTo,
                      value: draft.merchant.isEmpty ? null : draft.merchant,
                      // Nobody said is not a failure, so this reads as
                      // "None" rather than "Not heard" -- most sentences
                      // about money name no shop, and inviting somebody
                      // to go and fix that would be inviting them to fix
                      // something that is fine.
                      emptyLabel: strings.txnNone,
                      onEdit: () => _openForm(context, ref),
                    ),
                    const AppDivider(),
                    ExtractedRow(
                      label: strings.txnPaymentMethod,
                      value: PaymentMethod.labelFor(
                        strings,
                        draft.paymentMethodId,
                        fallback: draft.paymentMethodLabel,
                      ),
                      emptyLabel: strings.txnPaymentMethodNone,
                      onEdit: () => _openForm(context, ref),
                    ),
                    // There is deliberately no row for the note. It holds
                    // the sentence, verbatim, and `TranscriptCard` above
                    // is already showing exactly that text -- a second
                    // copy of it would make the card a screen longer and
                    // tell the reader nothing. It is on the form, where
                    // somebody who wants to change it goes.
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
    context.pushReplacement(
      Routes.transactionNew,
      // The side the user pressed on the way in fills a gap and never
      // overrides an answer: a sentence that said which way the money
      // went has said the more specific thing, and a sentence that did
      // not leaves the form on the side the user was already thinking
      // about. The field stays marked either way, because the server is
      // the thing that decided it was unsure.
      extra: draft?.copyWith(type: draft.type ?? widget.initialType),
    );
  }

  Future<void> _save(
    BuildContext context,
    WidgetRef ref, {
    bool automatic = false,
  }) async {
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
    //
    // It guards the automatic path too, and that is the one place it
    // really earns its keep: a user who taps Save on the same frame the
    // post-frame callback fires would otherwise record the transaction
    // twice.
    if (!controller.saving()) return;

    final Transaction saved;
    try {
      saved = await actions.add(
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
          // Release 2 Phase G. Everything the review screen showed goes
          // with the save -- a field somebody looked at and a field the
          // save dropped would be two different records.
          notes: draft.notes.trim(),
          merchant: draft.merchant.trim(),
          paymentMethodId: draft.paymentMethodId,
          paymentMethodLabel: draft.paymentMethodLabel,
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
    if (automatic) {
      // Everything the undo needs is captured **before** the pop, because
      // after it this widget is gone and neither its `context` nor its
      // `ref` may be touched. `ScaffoldMessenger` sits above the
      // navigator, so the message and its action outlive the screen that
      // posted them -- which is exactly what this flow needs: the user is
      // already back where they were when they decide.
      final messenger = ScaffoldMessenger.of(context);
      AppSnackbar.undone(
        context,
        strings.voiceSavedAutomatically,
        actionLabel: strings.actionUndo,
        onPressed: () => _undo(messenger, actions, strings, saved.id),
      );
    } else {
      AppSnackbar.success(context, strings.txnSaved);
    }
    leaveSpokenEntry(context);
  }

  /// Takes back a transaction this screen saved without being asked.
  ///
  /// Static, and handed everything it uses. By the time somebody presses
  /// Undo the screen has been popped: `actions` is safe because it hangs
  /// off the provider container rather than off this widget, `strings` is
  /// a value, and `messenger` is the app-level state.
  static Future<void> _undo(
    ScaffoldMessengerState messenger,
    TransactionActions actions,
    AppStrings strings,
    String id,
  ) async {
    try {
      await actions.delete(id);
    } catch (_) {
      // Never the error's own text. This is a delete of a record the user
      // can still open, so what they need is where to go rather than what
      // went wrong.
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(strings.voiceUndoFailed)));
      return;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(strings.voiceUndone)));
  }
}

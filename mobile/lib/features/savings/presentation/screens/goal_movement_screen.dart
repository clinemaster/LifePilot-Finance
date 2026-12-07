import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/time/clock.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../domain/goal_movement.dart';
import '../../domain/goal_progress.dart';
import '../../domain/savings_validator.dart';
import '../providers/savings_providers.dart';
import '../../../../core/router/routes.dart';
import '../leaving.dart';

/// Putting money into a goal, or taking some back out.
///
/// One screen for both directions: the fields are identical and only the
/// rules and the words differ, so two screens would be the same screen
/// twice with one of them quietly falling behind.
class GoalMovementScreen extends ConsumerStatefulWidget {
  const GoalMovementScreen({
    required this.goalId,
    required this.kind,
    super.key,
  });

  final String goalId;
  final MovementKind kind;

  @override
  ConsumerState<GoalMovementScreen> createState() => _GoalMovementScreenState();
}

class _GoalMovementScreenState extends ConsumerState<GoalMovementScreen> {
  final _amountController = TextEditingController();
  final _descriptionController = TextEditingController();

  DateTime? _date;
  int? _minorUnits;
  bool _showErrors = false;
  bool _isSaving = false;

  bool get _isContribution => widget.kind.isContribution;

  @override
  void dispose() {
    _amountController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  String? _amountError(AppStrings strings, int savedMinorUnits) =>
      _isContribution
      ? SavingsValidator.contribution(strings, _minorUnits)
      : SavingsValidator.withdrawal(strings, _minorUnits, savedMinorUnits);

  Future<void> _save(GoalProgress progress) async {
    final strings = context.strings;
    final now = ref.read(clockProvider)();
    final date = _date ?? now;

    final failed =
        _amountError(strings, progress.saved.minorUnits) != null ||
        SavingsValidator.movementDate(strings, date, now) != null ||
        SavingsValidator.description(
              strings,
              _descriptionController.text,
            ) !=
            null;

    if (failed) {
      setState(() => _showErrors = true);
      return;
    }

    setState(() => _isSaving = true);

    final actions = ref.read(savingsActionsProvider);

    try {
      await actions.addMovement(
        GoalMovement(
          id: actions.newId(),
          goalId: widget.goalId,
          kind: widget.kind,
          amount: Money(_minorUnits!),
          date: date,
          recordedAt: now,
          description: _descriptionController.text.trim(),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppSnackbar.error(context, apiMessage(strings, error));
      return;
    }

    if (!mounted) return;
    AppSnackbar.success(
      context,
      _isContribution
          ? strings.goalAddedTo(progress.goal.name)
          : strings.goalTakenOutOf(progress.goal.name),
    );
    leave(context, fallback: Routes.goalDetail(widget.goalId));
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final progress = ref.watch(goalProgressProvider(widget.goalId));

    return Scaffold(
      appBar: AppTopBar(
        title: _isContribution
            ? strings.goalAddMoney
            : strings.goalTakeMoneyOut,
        showBack: true,
        onBack: () => leave(context, fallback: Routes.goalDetail(widget.goalId)),
      ),
      body: SafeArea(
        child: switch (progress) {
          AsyncData(:final value) when value != null => _form(context, value),
          AsyncData() => Padding(
            padding: const EdgeInsets.all(AppSpacing.screenH),
            child: Center(
              child: EmptyState(
                icon: AppIcons.error,
                title: strings.goalGoneTitle,
                message: strings.goalGoneBody,
                actionLabel: strings.goalGoneAction,
                onAction: () => leave(context),
              ),
            ),
          ),
          AsyncError(:final error) => ErrorState(
            title: strings.goalOpenFailedTitle,
            message: apiMessage(strings, error),
            onRetry: () => ref.invalidate(goalProgressProvider(widget.goalId)),
          ),
          _ => LoadingState(message: strings.goalOpening),
        },
      ),
    );
  }

  /// The form itself, built as a method rather than a separate
  /// widget: it reads and writes this screen's own state, and a
  /// child widget reaching back into a State to call setState is
  /// both a lint and a seam waiting to break.
  Widget _form(BuildContext context, GoalProgress progress) {
    final finance = context.finance;
    final strings = context.strings;
    final now = ref.watch(clockProvider)();
    final date = _date ?? now;
    final isContribution = _isContribution;

    final amountError = _showErrors
        ? _amountError(strings, progress.saved.minorUnits)
        : null;
    final dateError = _showErrors
        ? SavingsValidator.movementDate(strings, date, now)
        : null;
    final descriptionError = _showErrors
        ? SavingsValidator.description(strings, _descriptionController.text)
        : null;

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
              // What the goal holds right now, stated before the field
              // rather than after a refusal: a user taking money out
              // needs to know the ceiling while they type, not once they
              // have hit it.
              AppCard(
                child: Row(
                  children: [
                    CategoryIcon(
                      category: progress.goal.iconKey,
                      size: AppIconSize.xl,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            progress.goal.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.label.copyWith(
                              color: finance.textPrimary,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            isContribution
                                ? strings.goalSavedOfTarget(
                                    progress.saved.format(),
                                    progress.goal.target.format(),
                                  )
                                : strings.goalAmountAvailable(
                                    progress.saved.format(),
                                  ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
              const SizedBox(height: AppSpacing.xl),

              AmountField(
                label: isContribution
                    ? strings.goalAmountToAdd
                    : strings.goalAmountToTakeOut,
                controller: _amountController,
                autofocus: true,
                error: amountError,
                helper: isContribution
                    ? strings.goalAddHelper
                    : strings.goalTakeOutHelper,
                onChangedMinorUnits: (value) {
                  _minorUnits = value;
                  if (_showErrors) setState(() {});
                },
              ),
              const SizedBox(height: AppSpacing.xl),

              DateField(
                label: strings.txnDate,
                value: DateLabels.of(context).full(date),
                error: dateError,
                firstDate: DateTime(now.year - 5),
                lastDate: now,
                onChanged: (value) => setState(() => _date = value),
              ),
              const SizedBox(height: AppSpacing.xl),

              AppTextField(
                label: strings.goalNote,
                controller: _descriptionController,
                hint: isContribution
                    ? strings.goalAddNoteHint
                    : strings.goalTakeOutNoteHint,
                helper: strings.budgetNoteHelper,
                error: descriptionError,
                textInputAction: TextInputAction.done,
                onChanged: (_) {
                  if (_showErrors) setState(() {});
                },
              ),

              if (!isContribution) ...[
                const SizedBox(height: AppSpacing.lg),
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
                          strings.goalWithdrawalNote,
                          style: AppTypography.caption.copyWith(
                            color: finance.infoText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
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
          child: isContribution
              ? AppButton.primary(
                  label: strings.goalAddToGoal,
                  isLoading: _isSaving,
                  onPressed: _isSaving ? null : () => _save(progress),
                )
              : AppButton.secondary(
                  label: strings.goalTakeOut,
                  isLoading: _isSaving,
                  onPressed: _isSaving ? null : () => _save(progress),
                ),
        ),
      ],
    );
  }
}

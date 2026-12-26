import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/time/clock.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/router/routes.dart';
import '../../domain/goal_draft.dart';
import '../../domain/savings_goal.dart';
import '../../domain/savings_validator.dart';
import '../providers/savings_providers.dart';
import '../leaving.dart';
import '../widgets/savings_widgets.dart';
import '../../../voice/presentation/widgets/dictation_sheet.dart';

/// Creating a goal, and editing one.
///
/// One screen for both: the fields and the rules are the same, and two
/// would drift. [existing] is null when creating.
///
/// ## Five fields, two of them optional
///
/// Name, target, picture — then a date and a note the user may skip.
/// Saving is the thing people mean to start and never do; every extra
/// required field is another reason this never gets finished.
class GoalFormScreen extends ConsumerStatefulWidget {
  const GoalFormScreen({super.key, this.existing, this.draft});

  final SavingsGoal? existing;

  /// Set when the spoken-goal screen hands over what it understood.
  ///
  /// It travels as `extra` rather than in the path, for the reason the
  /// transaction form's draft does: a URL carrying somebody's target ends
  /// up in a log.
  ///
  /// Ignored when [existing] is set, so a draft can never overwrite a
  /// goal being edited.
  final GoalDraft? draft;

  @override
  ConsumerState<GoalFormScreen> createState() => _GoalFormScreenState();
}

class _GoalFormScreenState extends ConsumerState<GoalFormScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _targetController;
  late final TextEditingController _initialController;
  late final TextEditingController _descriptionController;

  late String _iconKey;
  DateTime? _targetDate;

  int? _targetMinorUnits;
  int? _initialMinorUnits;
  bool _showErrors = false;
  bool _isSaving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;

    final draft = existing == null ? widget.draft : null;

    _iconKey = existing?.iconKey ?? GoalIcon.fallback;
    _targetDate = existing?.targetDate ?? draft?.targetDate;
    _targetMinorUnits = existing?.target.minorUnits ?? draft?.targetMinorUnits;
    _nameController = TextEditingController(
      text: existing?.name ?? draft?.name ?? '',
    );
    _targetController = TextEditingController(
      text: _targetMinorUnits == null ? '' : '$_targetMinorUnits',
    );
    _initialController = TextEditingController();
    _descriptionController = TextEditingController(
      text: existing?.description ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _targetController.dispose();
    _initialController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final strings = context.strings;
    final now = ref.read(clockProvider)();

    final canSave = SavingsValidator.canSaveGoal(
      strings: strings,
      name: _nameController.text,
      targetMinorUnits: _targetMinorUnits,
      initialMinorUnits: _initialMinorUnits,
      description: _descriptionController.text,
      targetDate: _targetDate,
      now: now,
      isEditing: _isEditing,
    );

    if (!canSave) {
      setState(() => _showErrors = true);
      return;
    }

    setState(() => _isSaving = true);

    final actions = ref.read(savingsActionsProvider);
    final existing = widget.existing;

    final goal = SavingsGoal(
      id: existing?.id ?? actions.newId(),
      name: _nameController.text.trim(),
      target: Money(_targetMinorUnits!),
      createdAt: existing?.createdAt ?? now,
      iconKey: _iconKey,
      targetDate: _targetDate,
      description: _descriptionController.text.trim(),
    );

    try {
      if (existing == null) {
        await actions.create(goal, initialMinorUnits: _initialMinorUnits ?? 0);
      } else {
        await actions.update(goal);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppSnackbar.error(context, apiMessage(context.strings, error));
      return;
    }

    if (!mounted) return;
    AppSnackbar.success(
      context,
      _isEditing ? context.strings.goalUpdated : context.strings.goalCreated,
    );
    leave(context);
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final now = ref.watch(clockProvider)();

    final nameError = _showErrors
        ? SavingsValidator.name(strings, _nameController.text)
        : null;
    final targetError = _showErrors
        ? SavingsValidator.target(strings, _targetMinorUnits)
        : null;
    final initialError = _showErrors && !_isEditing
        ? SavingsValidator.initialAmount(
            strings,
            _initialMinorUnits,
            _targetMinorUnits,
          )
        : null;
    final dateError = _showErrors
        ? SavingsValidator.targetDate(strings, _targetDate, now)
        : null;
    final descriptionError = _showErrors
        ? SavingsValidator.description(strings, _descriptionController.text)
        : null;

    // Lowering a target below what is already saved finishes the goal.
    // Said plainly before it happens, because a user who meant to correct
    // a typo should not be surprised by a completion.
    final completesOnSave =
        _isEditing &&
        _targetMinorUnits != null &&
        _targetMinorUnits! > 0 &&
        (ref
                    .watch(goalProgressProvider(widget.existing!.id))
                    .value
                    ?.saved
                    .minorUnits ??
                0) >=
            _targetMinorUnits!;

    return Scaffold(
      appBar: AppTopBar(
        title: _isEditing ? strings.goalEditTitle : strings.goalNewTitle,
        showBack: true,
        onBack: () => leave(context),
      ),
      body: SafeArea(
        child: Column(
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
                  AppTextField(
                    label: strings.goalName,
                    controller: _nameController,
                    suffix: DictationButton(
                      controller: _nameController,
                      fieldLabel: strings.goalName,
                    ),
                    hint: strings.goalNameHint,
                    autofocus: !_isEditing,
                    error: nameError,
                    onChanged: (_) {
                      if (_showErrors) setState(() {});
                    },
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  AmountField(
                    label: strings.goalTargetAmount,
                    controller: _targetController,
                    error: targetError,
                    helper: strings.goalTargetHelper,
                    onChangedMinorUnits: (value) {
                      _targetMinorUnits = value;
                      if (_showErrors) setState(() {});
                      // The completion warning depends on this figure, so
                      // the field drives a rebuild while editing.
                      if (_isEditing) setState(() {});
                    },
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  // Only on creation. An existing goal's balance is its
                  // movements, and an "amount" box on the edit form would
                  // look like a way to overwrite them.
                  if (!_isEditing) ...[
                    AmountField(
                      label: strings.goalAlreadySaved,
                      controller: _initialController,
                      error: initialError,
                      helper: strings.goalAlreadySavedHelper,
                      onChangedMinorUnits: (value) {
                        _initialMinorUnits = value;
                        if (_showErrors) setState(() {});
                      },
                    ),
                    const SizedBox(height: AppSpacing.xl),
                  ],

                  GoalIconPicker(
                    selectedKey: _iconKey,
                    onSelected: (icon) => setState(() => _iconKey = icon.key),
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  DateField(
                    label: strings.goalTargetDate,
                    hint: strings.goalOptional,
                    value: _targetDate == null
                        ? null
                        : DateLabels.of(context).full(_targetDate!),
                    error: dateError,
                    firstDate: DateTime(now.year, now.month, now.day),
                    lastDate: DateTime(
                      now.year + SavingsValidator.maxYearsAhead,
                      now.month,
                      now.day,
                    ),
                    onChanged: (date) => setState(() => _targetDate = date),
                  ),
                  if (_targetDate != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: AppButton.text(
                        label: strings.goalClearDate,
                        icon: AppIcons.close,
                        onPressed: () => setState(() => _targetDate = null),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.xl),

                  AppTextField(
                    label: strings.goalNote,
                    controller: _descriptionController,
                    suffix: DictationButton(
                      controller: _descriptionController,
                      fieldLabel: strings.goalNote,
                    ),
                    hint: strings.goalNoteHint,
                    helper: strings.budgetNoteHelper,
                    error: descriptionError,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) {
                      if (_showErrors) setState(() {});
                    },
                  ),

                  // Offered on the way in, not forced: someone who
                  // opened the form knows how to type, and the people
                  // who want to speak are the ones who will take this.
                  // Matches the transaction form's own affordance.
                  //
                  // Inside the scrolling form, not beside the save
                  // button, for the reason the budget form's is: in the
                  // footer it pushed the primary button off the bottom
                  // of an 800px viewport.
                  if (!_isEditing) ...[
                    const SizedBox(height: AppSpacing.lg),
                    AppButton.text(
                      label: strings.voiceSayItInstead,
                      icon: AppIcons.voice,
                      isFullWidth: true,
                      onPressed: () =>
                          context.pushReplacement(Routes.addVoiceGoal),
                    ),
                  ],
                ],
              ),
            ),

            if (completesOnSave)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.screenH,
                  AppSpacing.md,
                  AppSpacing.screenH,
                  0,
                ),
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: finance.successSurface,
                    borderRadius: AppRadius.cardAll,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        AppIcons.success,
                        size: AppIconSize.sm,
                        color: finance.successText,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          strings.goalCompletionWarning,
                          style: AppTypography.caption.copyWith(
                            color: finance.successText,
                          ),
                        ),
                      ),
                    ],
                  ),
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
                label: _isEditing
                    ? strings.actionSaveChanges
                    : strings.goalCreate,
                isLoading: _isSaving,
                onPressed: _isSaving ? null : _save,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

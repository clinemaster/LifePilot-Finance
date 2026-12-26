import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/router/routes.dart';
import '../../../transactions/domain/transaction.dart';
import '../../../transactions/domain/transaction_category.dart';
import '../../../transactions/presentation/providers/category_providers.dart';
import '../../domain/budget.dart';
import '../../domain/budget_draft.dart';
import '../../domain/budget_validator.dart';
import '../providers/budget_providers.dart';
import '../../../voice/presentation/widgets/dictation_sheet.dart';

/// Creating a budget, and editing one.
///
/// One screen for both: the fields and the rules are identical, and two
/// would drift. [existing] is null when creating.
///
/// ## Kept to four fields
///
/// Type, amount, category, note. Budgeting is the feature people abandon
/// first, and every extra field is another chance to abandon it — so the
/// month comes from the screen the user was already looking at, and the
/// period is monthly because that is the only one this phase supports.
class BudgetFormScreen extends ConsumerStatefulWidget {
  const BudgetFormScreen({
    super.key,
    this.existing,
    this.initialKind,
    this.draft,
  });

  final Budget? existing;

  /// Preselects the type, so "Set a monthly budget" lands on a form that
  /// already knows what the user pressed.
  final BudgetKind? initialKind;

  /// Set when the spoken-budget screen hands over what it understood.
  ///
  /// It travels as `extra` rather than in the path, for the reason the
  /// transaction form's draft does: a URL carrying somebody's amount and
  /// category ends up in a log.
  ///
  /// Ignored when [existing] is set. A draft describes a budget nobody
  /// has saved yet, and letting one overwrite a budget being edited
  /// would be the voice screen reaching into a record it never read.
  final BudgetDraft? draft;

  @override
  ConsumerState<BudgetFormScreen> createState() => _BudgetFormScreenState();
}

class _BudgetFormScreenState extends ConsumerState<BudgetFormScreen> {
  late final TextEditingController _amountController;
  late final TextEditingController _descriptionController;

  late BudgetKind _kind;
  String? _categoryId;

  int? _minorUnits;
  bool _showErrors = false;
  bool _isSaving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;

    final draft = existing == null ? widget.draft : null;

    _kind = existing?.kind ?? draft?.kind ?? widget.initialKind ??
        BudgetKind.category;
    _categoryId = existing?.categoryId ?? draft?.categoryId;
    _minorUnits = existing?.amount.minorUnits ?? draft?.limitMinorUnits;
    _amountController = TextEditingController(
      text: _minorUnits == null ? '' : '$_minorUnits',
    );
    _descriptionController = TextEditingController(
      text: existing?.description ?? '',
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  /// Switching to an overall budget drops the category, which an overall
  /// budget has no use for and which would otherwise be saved alongside
  /// it and confuse every later read.
  void _onKindChanged(BudgetKind kind) {
    setState(() {
      _kind = kind;
      if (kind == BudgetKind.overall) {
        _categoryId = null;
      }
    });
  }

  Future<void> _save() async {
    // The month's plans are read here rather than taken from the last
    // build: the duplicate rule is the only one that depends on data
    // loaded asynchronously, and a user who presses Create inside that
    // window would otherwise save a second budget for the same category
    // against an empty list.
    final strings = context.strings;
    final existingBudgets = await ref.read(budgetsForMonthProvider.future);
    if (!mounted) return;

    final canSave = BudgetValidator.canSave(
      strings: strings,
      kind: _kind,
      minorUnits: _minorUnits,
      categoryId: _categoryId,
      description: _descriptionController.text,
      existing: existingBudgets,
      editingId: widget.existing?.id,
    );

    if (!canSave) {
      setState(() => _showErrors = true);
      return;
    }

    setState(() => _isSaving = true);

    final actions = ref.read(budgetActionsProvider);
    final month = ref.read(budgetMonthProvider);
    final existing = widget.existing;

    final budget = Budget(
      id: existing?.id ?? actions.newId(),
      kind: _kind,
      amount: Money(_minorUnits!),
      year: existing?.year ?? month.year,
      month: existing?.month ?? month.month,
      categoryId: _categoryId,
      // The id, not a label. A budget written here belongs to no
      // particular language: the screens that show it look the wording
      // up per locale.
      categoryLabel: _categoryId,
      description: _descriptionController.text.trim(),
    );

    try {
      if (existing == null) {
        await actions.create(budget);
      } else {
        await actions.update(budget);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppSnackbar.error(context, apiMessage(strings, error));
      return;
    }

    if (!mounted) return;
    AppSnackbar.success(
      context,
      _isEditing ? strings.budgetUpdated : strings.budgetCreated,
    );
    _leave(context);
  }

  /// Back to where this came from, or to the Budgets screen.
  ///
  /// `pop` alone throws when there is nothing to pop, which is what
  /// happens when the form is reached by a link rather than pushed —
  /// from a notification one day, or from a test driving the route
  /// directly. Saving a budget must not end in a crash because of how
  /// the user got here.
  void _leave(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.budgets);
    }
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final month = ref.watch(budgetMonthProvider);
    final existingBudgets =
        ref.watch(budgetsForMonthProvider).value ?? const <Budget>[];

    final amountError = _showErrors
        ? BudgetValidator.amount(strings, _minorUnits)
        : null;
    final categoryError = _showErrors
        ? BudgetValidator.category(strings, _kind, _categoryId)
        : null;
    final descriptionError = _showErrors
        ? BudgetValidator.description(strings, _descriptionController.text)
        : null;
    final duplicateError = _showErrors
        ? BudgetValidator.duplicate(
            strings: strings,
            kind: _kind,
            categoryId: _categoryId,
            existing: existingBudgets,
            editingId: widget.existing?.id,
          )
        : null;

    final labels = DateLabels.of(context);
    final period = _isEditing
        ? labels.monthAndYear(
            DateTime(widget.existing!.year, widget.existing!.month),
          )
        : labels.monthAndYear(DateTime(month.year, month.month));

    return Scaffold(
      appBar: AppTopBar(
        title: _isEditing ? strings.budgetEditTitle : strings.budgetNewTitle,
        showBack: true,
        onBack: () => _leave(context),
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
                  _KindSelector(value: _kind, onChanged: _onKindChanged),
                  const SizedBox(height: AppSpacing.xl),

                  AmountField(
                    label: strings.budgetAmount,
                    controller: _amountController,
                    autofocus: !_isEditing,
                    error: amountError,
                    helper: _kind == BudgetKind.overall
                        ? strings.budgetAmountHelperOverall
                        : strings.budgetAmountHelperCategory,
                    onChangedMinorUnits: (value) {
                      _minorUnits = value;
                      if (_showErrors) setState(() {});
                    },
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  if (_kind == BudgetKind.category) ...[
                    _CategoryPicker(
                      selectedId: _categoryId,
                      error: categoryError,
                      onSelected: (category) =>
                          setState(() => _categoryId = category.id),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                  ],

                  // The month is shown, not chosen: the user came from a
                  // screen already showing a month, and asking them to
                  // pick it again invites choosing the wrong one.
                  _PeriodRow(period: period),
                  const SizedBox(height: AppSpacing.xl),

                  AppTextField(
                    label: strings.budgetNote,
                    controller: _descriptionController,
                    suffix: DictationButton(
                      controller: _descriptionController,
                      fieldLabel: strings.budgetNote,
                    ),
                    hint: strings.budgetNoteHint,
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
                  // button. Putting it in the footer pushed "Create budget"
                  // off the bottom of an 800px viewport — measured, by
                  // two budget tests whose tap then landed on nothing.
                  if (!_isEditing) ...[
                    const SizedBox(height: AppSpacing.lg),
                    AppButton.text(
                      label: strings.voiceSayItInstead,
                      icon: AppIcons.voice,
                      isFullWidth: true,
                      onPressed: () =>
                          context.pushReplacement(Routes.addVoiceBudget),
                    ),
                  ],
                ],
              ),
            ),
            // The duplicate message sits with the button, not in the
            // form.
            //
            // It is the one error that belongs to no single field, and
            // inside the scrolling form it landed below the fold: the
            // user pressed Create budget, nothing appeared to happen,
            // and the explanation was off-screen. Beside the refused
            // action it cannot be missed.
            if (duplicateError != null)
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
                    color: finance.expenseSurface,
                    borderRadius: AppRadius.cardAll,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        AppIcons.error,
                        size: AppIconSize.sm,
                        color: finance.expenseText,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          duplicateError,
                          style: AppTypography.caption.copyWith(
                            color: finance.expenseText,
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
                    : strings.budgetCreate,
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

/// Overall or one category, as two halves of one control.
class _KindSelector extends StatelessWidget {
  const _KindSelector({required this.value, required this.onChanged});

  final BudgetKind value;
  final ValueChanged<BudgetKind> onChanged;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.strings.budgetCoversQuestion,
          style: AppTypography.label.copyWith(color: finance.textPrimary),
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            for (final kind in BudgetKind.values) ...[
              if (kind != BudgetKind.values.first)
                const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _KindHalf(
                  kind: kind,
                  isSelected: value == kind,
                  onTap: () => onChanged(kind),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _KindHalf extends StatelessWidget {
  const _KindHalf({
    required this.kind,
    required this.isSelected,
    required this.onTap,
  });

  final BudgetKind kind;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    // `infoText` and not `colors.primary`: the fill below is
    // `infoSurface`, and the design system has an ink for that tint.
    // Material's primary is a mark, and on its own tint in the dark
    // theme it measured 4.07:1 (Phase 2 Stage 39). The border keeps the
    // mark, which is right for a border.
    final primary = finance.infoText;
    final mark = context.colors.primary;

    return Semantics(
      button: true,
      selected: isSelected,
      label: kind == BudgetKind.overall
          ? context.strings.budgetWholeMonth
          : context.strings.budgetOneCategory,
      excludeSemantics: true,
      child: Material(
        color: isSelected ? finance.infoSurface : finance.surfaceMuted,
        borderRadius: AppRadius.buttonAll,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.buttonAll,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: AppRadius.buttonAll,
              border: Border.all(
                color: isSelected ? mark : finance.border,
                width: isSelected ? AppStroke.focus : AppStroke.hairline,
              ),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(
                vertical: AppSpacing.md,
                horizontal: AppSpacing.sm,
              ),
              constraints: const BoxConstraints(
                minHeight: AppSpacing.controlHeight,
              ),
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    kind == BudgetKind.overall
                        ? AppIcons.budgets
                        : AppIcons.filter,
                    size: AppIconSize.md,
                    color: isSelected ? primary : finance.textSecondary,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    // Plainer than the enum's own label: "Overall monthly
                    // budget" is accurate and reads like a form field.
                    kind == BudgetKind.overall
                        ? context.strings.budgetWholeMonth
                        : context.strings.budgetOneCategory,
                    textAlign: TextAlign.center,
                    style: AppTypography.labelSmall.copyWith(
                      color: isSelected ? primary : finance.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Expense categories only — income cannot be budgeted.
class _CategoryPicker extends ConsumerWidget {
  const _CategoryPicker({
    required this.selectedId,
    required this.onSelected,
    this.error,
  });

  final String? selectedId;
  final ValueChanged<TransactionCategory> onSelected;
  final String? error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final mine = ref.watch(customCategoriesProvider);
    // `offeredFor`, not `forType`: the unfiltered list includes retired
    // categories, which validation needs and a picker must never show.
    // This screen was the one picker still offering `bills`.
    final everything = TransactionCategories.offeredFor(
      TransactionType.expense,
      custom: mine,
    );

    // The first group, plus whatever this budget already carries, and
    // *More* for the rest. Twenty-one chips is six rows on a phone, which
    // put the save button past the bottom of the form.
    //
    // The walk is over the unfiltered list for the second clause's sake:
    // a budget filed under `bills` before Release 2 Phase E retired it
    // has to show `Bills` while it is open (D387 -- retired means no
    // longer offered, never no longer resolved). Editing one otherwise
    // opens with nothing selected.
    final first = everything.isEmpty ? '' : everything.first.group;
    final shown = [
      for (final one in TransactionCategories.forType(
        TransactionType.expense,
        custom: mine,
      ))
        if ((one.group == first && !one.retired) || one.id == selectedId) one,
    ];
    final shownIds = {for (final one in shown) one.id};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              context.strings.txnCategory,
              style: AppTypography.label.copyWith(color: finance.textPrimary),
            ),
            Text(
              ' *',
              style: AppTypography.label.copyWith(color: finance.expenseText),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final category in shown)
              _CategoryChip(
                category: category,
                isSelected: category.id == selectedId,
                onTap: () => onSelected(category),
              ),
            if (everything.any((one) => !shownIds.contains(one.id)))
              _MoreChip(onTap: () => _showAll(context, everything)),
          ],
        ),
        if (error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            error!,
            style: AppTypography.caption.copyWith(color: finance.expenseText),
          ),
        ],
      ],
    );
  }

  /// The whole list, in a sheet.
  ///
  /// In group order and without headings, the same compromise the grid
  /// makes: the order carries the organisation. A sheet scrolls by
  /// design, so length costs nothing here.
  void _showAll(BuildContext context, List<TransactionCategory> all) {
    AppBottomSheet.show(
      context,
      title: context.strings.categoryAllTitle,
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          for (final category in all)
            _CategoryChip(
              category: category,
              isSelected: category.id == selectedId,
              onTap: () {
                Navigator.of(context).pop();
                onSelected(category);
              },
            ),
        ],
      ),
    );
  }
}

/// The chip that opens the rest.
class _MoreChip extends StatelessWidget {
  const _MoreChip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Semantics(
      button: true,
      label: context.strings.categoryMore,
      excludeSemantics: true,
      child: Material(
        color: finance.surfaceMuted,
        borderRadius: const BorderRadius.all(Radius.circular(AppRadius.pill)),
        child: InkWell(
          onTap: onTap,
          borderRadius: const BorderRadius.all(Radius.circular(AppRadius.pill)),
          child: Container(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Center(
              widthFactor: 1,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    AppIcons.more,
                    size: AppIconSize.sm,
                    color: finance.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    context.strings.categoryMore,
                    style: AppTypography.labelSmall.copyWith(
                      color: finance.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.category,
    required this.isSelected,
    required this.onTap,
  });

  final TransactionCategory category;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final foreground = isSelected
        ? context.colors.onPrimary
        : finance.textSecondary;

    return Semantics(
      button: true,
      selected: isSelected,
      label: category.label(context.strings),
      excludeSemantics: true,
      child: Material(
        color: isSelected ? context.colors.primary : finance.surfaceMuted,
        borderRadius: const BorderRadius.all(Radius.circular(AppRadius.pill)),
        child: InkWell(
          onTap: onTap,
          borderRadius: const BorderRadius.all(Radius.circular(AppRadius.pill)),
          child: Container(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            // Center with widthFactor, not alignment: a Wrap hands each
            // child unbounded width, and a Container with an alignment
            // takes all of it — one full-width chip per row.
            child: Center(
              widthFactor: 1,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    AppIcons.forCategory(category.id),
                    size: AppIconSize.sm,
                    color: foreground,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  // Flexible since Stage 33: a `Wrap` line is as wide as
                  // the screen, and *Burudani* at 2.0x text is wider
                  // than that with an icon beside it. The icon carries
                  // the category when the word has to give way, and the
                  // whole label still reaches a screen reader through
                  // the `Semantics` above.
                  Flexible(
                    child: Text(
                      category.label(context.strings),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.labelSmall.copyWith(
                        color: foreground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PeriodRow extends StatelessWidget {
  const _PeriodRow({required this.period});

  final String period;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.strings.budgetPeriod,
          style: AppTypography.label.copyWith(color: finance.textPrimary),
        ),
        const SizedBox(height: AppSpacing.sm),
        Container(
          width: double.infinity,
          height: AppSpacing.controlHeight,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          decoration: BoxDecoration(
            color: finance.surfaceMuted,
            borderRadius: AppRadius.inputAll,
            border: Border.all(color: finance.border),
          ),
          child: Row(
            children: [
              Icon(
                AppIcons.calendar,
                size: AppIconSize.md,
                color: finance.textSecondary,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  period,
                  style: AppTypography.bodyLarge.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ),
              // Flexible since Stage 32: the word *Kila mwezi* beside a
              // month and a year is wider than a 320pt field at 2.0x.
              Flexible(
                child: Text(
                  context.strings.budgetMonthly,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption.copyWith(
                    color: finance.textTertiary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

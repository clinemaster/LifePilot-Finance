import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/category_labels.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/time/clock.dart';
import '../../../transactions/domain/transaction.dart';
import '../../../transactions/presentation/providers/category_providers.dart';
import '../../domain/recurring_schedule.dart';
import '../providers/recurring_providers.dart';
import '../../../voice/presentation/widgets/dictation_sheet.dart';

/// Setting up a repeating income or expense.
///
/// ## Every selection is non-nullable
///
/// Decision D356, from the stage that found the wallet's kind picker
/// showing one thing and saving another: a form may decide for somebody
/// and it may refuse to decide, and substituting a *different* decision is
/// not honest. So `_type`, `_frequency` and `_dayOfMonth` hold the value
/// that is saved, and the one genuinely-optional choice — the category —
/// is validated rather than defaulted.
///
/// ## It does not decide which fields matter
///
/// Which extra field a frequency needs is `recurrence.py`'s rule: an
/// interval belongs to a custom repeat, a weekday to a weekly one. The
/// form shows the one the chosen frequency uses because showing all four
/// would be the overcrowded form §6 prohibits — but it does not enforce
/// the rule, and sending the wrong one is refused by name from the server
/// rather than silently dropped.
class RecurringFormScreen extends ConsumerStatefulWidget {
  const RecurringFormScreen({this.schedule, super.key});

  /// Set when editing. Null when creating.
  final RecurringSchedule? schedule;

  @override
  ConsumerState<RecurringFormScreen> createState() =>
      _RecurringFormScreenState();
}

class _RecurringFormScreenState extends ConsumerState<RecurringFormScreen> {
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _interval = TextEditingController();

  late TransactionType _type;
  late Frequency _frequency;
  late DateTime _startDate;
  late bool _autoconfirm;
  late int _dayOfMonth;
  late int _dayOfWeek;

  String? _categoryId;
  DateTime? _endDate;
  int? _minorUnits;
  bool _showErrors = false;

  bool get _isEditing => widget.schedule != null;

  @override
  void initState() {
    super.initState();

    final held = widget.schedule;
    final today = ref.read(clockProvider)();

    _type = held?.type ?? TransactionType.expense;
    _frequency = held?.frequency ?? Frequency.monthly;
    _startDate = held?.startDate ?? today;
    _autoconfirm = held?.autoconfirm ?? false;
    _dayOfMonth = held?.dayOfMonth ?? 0;
    _dayOfWeek = held?.dayOfWeek ?? 0;
    _categoryId = (held?.categoryId.isEmpty ?? true) ? null : held!.categoryId;
    _endDate = held?.endDate;

    if (held != null) {
      _name.text = held.name;
      _note.text = held.note;
      _minorUnits = held.amount.minorUnits.abs();
      _amount.text = '${held.amount.minorUnits.abs()}';
      if (held.intervalDays > 0) _interval.text = '${held.intervalDays}';
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _note.dispose();
    _interval.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final busy = ref.watch(recurringControllerProvider) == ScheduleAction.saving;
    // Shipped plus the account's own, and `offeredFor` rather than
    // `forType` because this is a picker: a retired category stays
    // resolvable and stops being offered.
    final categories = ref.watch(offeredCategoriesProvider(_type));

    return Scaffold(
      appBar: AppTopBar(
        title: _isEditing ? strings.recurringEditTitle : strings.recurringAdd,
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          AppTextField(
            label: strings.recurringNameLabel,
            controller: _name,
            suffix: DictationButton(
              controller: _name,
              fieldLabel: strings.recurringNameLabel,
            ),
            hint: strings.recurringNameHint,
            error: _showErrors && _name.text.trim().isEmpty
                ? strings.recurringNameRequired
                : null,
          ),
          const SizedBox(height: AppSpacing.md),
          AppDropdown<TransactionType>(
            label: strings.recurringTypeLabel,
            items: TransactionType.values,
            value: _type,
            itemLabel: (type) => type.label(strings),
            onChanged: (type) => setState(() {
              _type = type ?? _type;
              // A category is only valid on one side of the ledger, so
              // flipping the type has to clear it rather than carry
              // "Salary" into an expense.
              _categoryId = null;
            }),
          ),
          const SizedBox(height: AppSpacing.md),
          AppDropdown<String>(
            label: strings.txnCategory,
            items: [for (final one in categories) one.id],
            value: _categoryId,
            hint: strings.recurringCategoryHint,
            itemLabel: (id) => CategoryLabels.of(strings, id),
            onChanged: (id) => setState(() => _categoryId = id),
            error: _showErrors && _categoryId == null
                ? strings.recurringCategoryRequired
                : null,
          ),
          const SizedBox(height: AppSpacing.md),
          AmountField(
            label: strings.recurringAmountLabel,
            controller: _amount,
            onChangedMinorUnits: (value) => setState(() => _minorUnits = value),
            error: _showErrors && (_minorUnits ?? 0) <= 0
                ? strings.recurringAmountRequired
                : null,
          ),
          const SizedBox(height: AppSpacing.md),
          AppDropdown<Frequency>(
            label: strings.recurringFrequencyLabel,
            items: Frequency.values,
            value: _frequency,
            itemLabel: (one) => one.label(strings),
            onChanged: (one) => setState(() => _frequency = one ?? _frequency),
          ),
          ..._fieldsFor(_frequency, strings),
          const SizedBox(height: AppSpacing.md),
          DateField(
            label: strings.recurringStartLabel,
            value: DateLabels.of(context).full(_startDate),
            onChanged: (when) => setState(() => _startDate = when),
          ),
          const SizedBox(height: AppSpacing.md),
          DateField(
            label: strings.recurringEndLabel,
            value: _endDate == null
                ? null
                : DateLabels.of(context).full(_endDate!),
            hint: strings.recurringEndHint,
            firstDate: _startDate,
            onChanged: (when) => setState(() => _endDate = when),
          ),
          const SizedBox(height: AppSpacing.md),
          _AutoconfirmSwitch(
            value: _autoconfirm,
            onChanged: (on) => setState(() => _autoconfirm = on),
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            label: strings.recurringNoteLabel,
            controller: _note,
            suffix: DictationButton(
              controller: _note,
              fieldLabel: strings.recurringNoteLabel,
            ),
            maxLines: 3,
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: _isEditing ? strings.actionSave : strings.recurringCreate,
            onPressed: busy ? null : _save,
            isLoading: busy,
          ),
        ],
      ),
    );
  }

  /// The one extra field the chosen frequency uses.
  List<Widget> _fieldsFor(Frequency frequency, AppStrings strings) {
    if (frequency.usesInterval) {
      return [
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: strings.recurringIntervalLabel,
          controller: _interval,
          keyboardType: TextInputType.number,
          helper: strings.recurringIntervalHelper,
          error: _showErrors && (int.tryParse(_interval.text) ?? 0) <= 0
              ? strings.recurringIntervalRequired
              : null,
        ),
      ];
    }

    if (frequency.usesDayOfMonth) {
      return [
        const SizedBox(height: AppSpacing.md),
        AppDropdown<int>(
          label: strings.recurringDayOfMonthLabel,
          items: [0, ...List<int>.generate(31, _oneBased)],
          value: _dayOfMonth,
          itemLabel: (day) => day == 0
              ? strings.recurringDayFromStart
              // 31 is exactly "the last day": a date that does not exist
              // is clamped into its month by the server, never spilled
              // out of it, so there is no separate option for it.
              : day == 31
                  ? strings.recurringLastDayOfMonth
                  : '$day',
          onChanged: (day) => setState(() => _dayOfMonth = day ?? 0),
        ),
      ];
    }

    if (frequency.usesDayOfWeek) {
      return [
        const SizedBox(height: AppSpacing.md),
        AppDropdown<int>(
          label: strings.recurringDayOfWeekLabel,
          items: const [0, 1, 2, 3, 4, 5, 6, 7],
          value: _dayOfWeek,
          itemLabel: (day) => day == 0
              ? strings.recurringDayFromStart
              // From `intl`, through the same helper the notification
              // settings use. Seven new ARB keys for the days of the week
              // would be seven translations the platform already has.
              : DateLabels.of(context).shortWeekdays[day - 1],
          onChanged: (day) => setState(() => _dayOfWeek = day ?? 0),
        ),
      ];
    }

    return const [];
  }

  static int _oneBased(int index) => index + 1;

  Future<void> _save() async {
    final amount = _minorUnits ?? 0;
    final interval = int.tryParse(_interval.text) ?? 0;

    final incomplete = _name.text.trim().isEmpty ||
        _categoryId == null ||
        amount <= 0 ||
        (_frequency.usesInterval && interval <= 0);

    if (incomplete) {
      // Refuses rather than guessing. An amount or a category this form
      // invented would be a schedule nobody configured, writing money
      // rows every month.
      setState(() => _showErrors = true);
      return;
    }

    final held = widget.schedule;
    final draft = RecurringSchedule(
      id: held?.id ?? '',
      type: _type,
      name: _name.text.trim(),
      amount: Money(amount),
      frequency: _frequency,
      startDate: _startDate,
      status: held?.status ?? ScheduleStatus.active,
      categoryId: _categoryId!,
      intervalDays: interval,
      dayOfMonth: _dayOfMonth,
      dayOfWeek: _dayOfWeek,
      endDate: _endDate,
      autoconfirm: _autoconfirm,
      note: _note.text.trim(),
    );

    final controller = ref.read(recurringControllerProvider.notifier);
    final stored = _isEditing
        ? await controller.update(draft)
        : await controller.create(draft);

    if (!mounted) return;
    if (stored == null) {
      AppSnackbar.error(context, context.strings.recurringSaveFailed);
      return;
    }
    // Not a bare `pop`. A form reached from the list has something to pop;
    // one reached by a **deep link** does not, and `GoRouter.pop` throws
    // `There is nothing to pop` — so the save button would crash for
    // anybody arriving at /recurring/new from outside the app. Found by a
    // test whose harness navigates with `go`, which is the same situation.
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.recurring);
    }
  }
}

/// The switch that decides whether this schedule's entries count.
///
/// Its own widget because the explanation is the important part. "Record
/// it as already paid" is a sentence somebody can act on; `autoconfirm` is
/// not, and a switch with no why beside it is a switch people leave alone.
class _AutoconfirmSwitch extends StatelessWidget {
  const _AutoconfirmSwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final text = context.text;
    final finance = context.finance;

    return AppCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(strings.recurringAutoconfirmLabel, style: text.titleSmall),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  strings.recurringAutoconfirmWhy,
                  style: text.bodySmall?.copyWith(color: finance.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          AppSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

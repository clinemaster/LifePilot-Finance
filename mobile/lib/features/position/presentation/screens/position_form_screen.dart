import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/time/clock.dart';
import '../../domain/position.dart';
import '../leaving.dart';
import '../providers/position_providers.dart';
import '../widgets/position_widgets.dart';
import '../widgets/restate_sheet.dart';

/// Recording an account, an asset or a debt — and correcting one.
///
/// ## One form for the three
///
/// They ask different questions and they ask them the same way: a name, a
/// kind, a counterparty, an amount, a date. [PositionFormKind] decides
/// which fields appear, so the validation, the date bounds, the refusal
/// surface and the save live once.
///
/// ## The amount field disappears on an edit, and that is the design
///
/// A balance is never corrected in place. Once a record has an opening
/// balance, changing it is an **adjustment** or a **valuation**, both of
/// which leave the first figure standing — §7's auditable process. So an
/// edit form shows the description fields and offers the restatement as a
/// button, rather than offering a text field that would quietly destroy
/// the evidence.
///
/// A record that has **no** balance yet still shows the field, because
/// that is §7's "complete setup later" and there is nothing to overwrite.
enum PositionFormKind { account, asset, liability }

class PositionFormScreen extends ConsumerStatefulWidget {
  const PositionFormScreen({required this.kind, super.key, this.recordId});

  final PositionFormKind kind;

  /// Null for a new record.
  final String? recordId;

  bool get isEditing => recordId != null;

  @override
  ConsumerState<PositionFormScreen> createState() => _PositionFormScreenState();
}

class _PositionFormScreenState extends ConsumerState<PositionFormScreen> {
  final _name = TextEditingController();
  final _counterparty = TextEditingController();
  final _description = TextEditingController();
  final _amount = TextEditingController();
  final _original = TextEditingController();
  final _rate = TextEditingController();
  final _repayment = TextEditingController();

  late String _category = switch (widget.kind) {
    PositionFormKind.account => AccountTypes.other,
    PositionFormKind.asset => AssetCategories.other,
    PositionFormKind.liability => LiabilityCategories.other,
  };

  String _currency = Currency.tzs.code;
  DateTime? _effectiveOn;
  DateTime? _acquiredOn;

  /// What `AmountField` parsed, in integer minor units.
  ///
  /// Held rather than re-parsed at save time, because the field is the
  /// only thing that knows how many digits the currency carries — asking
  /// the text again would mean writing that rule a second time.
  int _amountMinor = 0;
  int _originalMinor = 0;
  int _rateBasisPoints = 0;

  bool _isSaving = false;
  bool _filled = false;
  String? _nameError;

  @override
  void dispose() {
    _name.dispose();
    _counterparty.dispose();
    _description.dispose();
    _amount.dispose();
    _original.dispose();
    _rate.dispose();
    _repayment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final today = ref.watch(clockProvider)();
    final dates = ref.watch(dateLabelsProvider);
    final position = ref.watch(financialPositionProvider);

    if (widget.isEditing && !_filled) {
      if (position case AsyncData(:final value)) _fill(value);
    }

    final effective = _effectiveOn ?? today;

    return Scaffold(
      appBar: AppTopBar(title: _title(strings), showBack: true),
      body: SafeArea(
        child: switch (position) {
          AsyncLoading() when widget.isEditing => const LoadingState(),
          _ => ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.md,
              AppSpacing.screenH,
              AppSpacing.xxxl,
            ),
            children: [
              if (_showsAmount) ...[
                const NotIncomeNote(),
                const SizedBox(height: AppSpacing.lg),
              ],

              AppTextField(
                label: strings.positionNameLabel,
                hint: strings.positionNameHint,
                controller: _name,
                error: _nameError,
                isRequired: true,
              ),
              const SizedBox(height: AppSpacing.lg),

              AppDropdown<String>(
                label: strings.positionTypeLabel,
                items: _categories,
                value: _categories.contains(_category)
                    ? _category
                    : _categories.last,
                itemLabel: (id) => _labelFor(strings, id),
                onChanged: (id) =>
                    setState(() => _category = id ?? _categories.last),
              ),
              const SizedBox(height: AppSpacing.lg),

              if (_showsCounterparty) ...[
                AppTextField(
                  label: widget.kind == PositionFormKind.liability
                      ? strings.positionLenderLabel
                      : strings.positionInstitutionLabel,
                  controller: _counterparty,
                ),
                const SizedBox(height: AppSpacing.lg),
              ],

              // Write-once, so it is offered on a new record and shown as
              // settled on an edit. Entries are already posted in it, and
              // relabelling the ledger would relabel every figure behind
              // it without converting one of them.
              if (!widget.isEditing) ...[
                // Searchable since Release 2 Phase L. §9 asks that every
                // account, asset and liability keep its own currency, and
                // at 155 of them a dropdown of codes is not how somebody
                // finds theirs.
                CurrencyField(
                  label: strings.positionCurrencyLabel,
                  value: Currency.byCode(_currency),
                  onChanged: (picked) => setState(
                    () => _currency = picked?.code ?? _currency,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
              ],

              // What an edit offers instead of an amount field. The
              // figure moves through a **posting** that keeps the one
              // before it, which is the whole of §7's auditable process
              // — so this is a button and there is no text field that
              // could overwrite anything.
              if (widget.isEditing && _restatable) ...[
                AppButton.outlined(
                  label: widget.kind == PositionFormKind.asset
                      ? strings.positionRevalue
                      : strings.positionAdjust,
                  icon: AppIcons.refresh,
                  onPressed: _restate,
                ),
                const SizedBox(height: AppSpacing.lg),
              ],

              if (_showsAmount) ...[
                // `AmountField` and never a text field. It is the one
                // place in this app that turns typing into money: the
                // keyboard offers a decimal point only where the currency
                // has one, the input is filtered before it reaches a
                // parser, and what comes out is **integer minor units**.
                // A screen doing this itself would be a screen that
                // multiplies by a hundred, which is wrong for every
                // shilling in Tanzania.
                AmountField(
                  label: _amountLabel(strings),
                  helper: _amountHelp(strings),
                  controller: _amount,
                  currency: _currencyFor(_currency),
                  onChangedMinorUnits: (minor) => _amountMinor = minor ?? 0,
                ),
                const SizedBox(height: AppSpacing.lg),
              ],

              if (widget.kind == PositionFormKind.liability) ...[
                AmountField(
                  label: strings.positionOriginalLabel,
                  controller: _original,
                  currency: _currencyFor(_currency),
                  onChangedMinorUnits: (minor) => _originalMinor = minor ?? 0,
                ),
                const SizedBox(height: AppSpacing.lg),
                // A rate through the same field, with a **two-digit**
                // currency standing in for percent: 12.5 comes out as
                // 1250, which is basis points exactly. The alternative
                // was a text field and a multiplication, and a rate is
                // the one figure on a loan that must not become a float.
                AmountField(
                  label: strings.positionRateLabel,
                  helper: strings.positionRateHelp,
                  controller: _rate,
                  currency: Currency.usd,
                  onChangedMinorUnits: (minor) => _rateBasisPoints = minor ?? 0,
                ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  label: strings.positionRepaymentLabel,
                  hint: strings.positionRepaymentHint,
                  controller: _repayment,
                ),
                const SizedBox(height: AppSpacing.lg),
              ],

              DateField(
                label: _dateLabel(strings),
                value: dates.full(effective),
                // Sixty years back, which is the server's ceiling and the
                // reason for it: somebody may be valuing land their
                // family has held since before they were born. Never
                // forward — a position is what was true on a day, and a
                // day that has not happened has no truth about it.
                firstDate: DateTime(today.year - 60),
                lastDate: today,
                onChanged: (date) => setState(() => _effectiveOn = date),
              ),

              if (widget.kind == PositionFormKind.asset) ...[
                const SizedBox(height: AppSpacing.lg),
                DateField(
                  label: strings.positionAcquiredOnLabel,
                  value: _acquiredOn == null ? null : dates.full(_acquiredOn!),
                  firstDate: DateTime(today.year - 60),
                  lastDate: today,
                  onChanged: (date) => setState(() => _acquiredOn = date),
                ),
              ],

              const SizedBox(height: AppSpacing.lg),
              AppTextField(
                label: strings.positionDescriptionLabel,
                controller: _description,
                maxLines: 3,
              ),

              const SizedBox(height: AppSpacing.sectionGap),
              AppButton.primary(
                label: strings.positionSave,
                isLoading: _isSaving,
                onPressed: _isSaving ? null : () => _save(effective),
              ),
            ],
          ),
        },
      ),
    );
  }

  // --- what this form is ---------------------------------------------------

  String _title(AppStrings strings) => switch ((widget.kind, widget.isEditing)) {
    (PositionFormKind.account, false) => strings.positionAddAccount,
    (PositionFormKind.account, true) => strings.positionEditAccount,
    (PositionFormKind.asset, false) => strings.positionAddAsset,
    (PositionFormKind.asset, true) => strings.positionEditAsset,
    (PositionFormKind.liability, false) => strings.positionAddLiability,
    (PositionFormKind.liability, true) => strings.positionEditLiability,
  };

  List<String> get _categories => switch (widget.kind) {
    PositionFormKind.account => AccountTypes.ids,
    PositionFormKind.asset => AssetCategories.ids,
    PositionFormKind.liability => LiabilityCategories.ids,
  };

  String _labelFor(AppStrings strings, String id) => switch (widget.kind) {
    PositionFormKind.account => PositionLabels.accountType(strings, id),
    PositionFormKind.asset => PositionLabels.assetCategory(strings, id),
    PositionFormKind.liability => PositionLabels.liabilityCategory(strings, id),
  };

  /// Whether the amount field appears. See the class docstring.
  bool get _showsAmount => !widget.isEditing;

  /// Whether this kind of record has a figure that can be restated.
  ///
  /// An account's balance is not one of them in this phase: it moves when
  /// money moves, which is Phase 2's job. Offering a button that wrote a
  /// balance by hand would be the shortcut this design exists to refuse.
  bool get _restatable => widget.kind != PositionFormKind.account;

  Future<void> _restate() async {
    final id = widget.recordId;
    if (id == null) return;

    final currency = _currencyFor(_currency);
    final changed = widget.kind == PositionFormKind.asset
        ? await RestateSheet.revalue(
            context,
            ref,
            assetId: id,
            name: _name.text,
            currency: currency,
          )
        : await RestateSheet.adjust(
            context,
            ref,
            liabilityId: id,
            name: _name.text,
            currency: currency,
          );

    if (changed && mounted) leave(context, fallback: _list);
  }

  bool get _showsCounterparty => widget.kind != PositionFormKind.asset;

  /// Where leaving this form lands when there is nothing to pop — the
  /// list the record is in, which is what *back* means either way.
  String get _list => switch (widget.kind) {
    PositionFormKind.account => Routes.positionAccounts,
    PositionFormKind.asset => Routes.positionAssets,
    PositionFormKind.liability => Routes.positionLiabilities,
  };

  String _amountLabel(AppStrings strings) => switch (widget.kind) {
    PositionFormKind.account => strings.positionOpeningBalanceLabel,
    PositionFormKind.asset => strings.positionValueLabel,
    PositionFormKind.liability => strings.positionOutstandingLabel,
  };

  String _amountHelp(AppStrings strings) => switch (widget.kind) {
    PositionFormKind.account => strings.positionOpeningBalanceHelp,
    PositionFormKind.asset => strings.positionValueHelp,
    PositionFormKind.liability => strings.positionRestateNote,
  };

  String _dateLabel(AppStrings strings) => switch (widget.kind) {
    PositionFormKind.asset => strings.positionValuedOnLabel,
    _ => strings.positionOpenedOnLabel,
  };

  // --- filling it in from what is stored ------------------------------------

  void _fill(FinancialPosition position) {
    final id = widget.recordId;
    if (id == null) return;

    switch (widget.kind) {
      case PositionFormKind.account:
        final found = position.accounts.where((row) => row.id == id).firstOrNull;
        if (found == null) return;
        _name.text = found.name;
        _counterparty.text = found.institution;
        _description.text = found.description;
        _category = found.accountType;
        _currency = found.currentBalance.currency.code;
        _effectiveOn = found.openedOn;
      case PositionFormKind.asset:
        final found = position.assets.where((row) => row.id == id).firstOrNull;
        if (found == null) return;
        _name.text = found.name;
        _description.text = found.description;
        _category = found.category;
        _currency = found.value.currency.code;
        _effectiveOn = found.valuedOn;
        _acquiredOn = found.acquiredOn;
      case PositionFormKind.liability:
        final found =
            position.liabilities.where((row) => row.id == id).firstOrNull;
        if (found == null) return;
        _name.text = found.name;
        _counterparty.text = found.lender;
        _description.text = found.description;
        _repayment.text = found.repayment;
        _rate.text = found.hasRate ? found.ratePercent : '';
        _original.text = _typed(found.original);
        _originalMinor = found.original.minorUnits;
        _rateBasisPoints = found.interestRateBasisPoints;
        _category = found.category;
        _currency = found.outstanding.currency.code;
        _effectiveOn = found.openedOn;
    }
    _filled = true;
  }

  // --- saving ---------------------------------------------------------------

  Future<void> _save(DateTime effective) async {
    final strings = context.strings;

    if (_name.text.trim().isEmpty) {
      setState(() => _nameError = strings.positionNameRequired);
      return;
    }
    // The server refuses this too, with a sentence in both languages. It
    // is checked here as well because the two date fields sit next to
    // each other and a year is easy to transpose — a round trip to be
    // told so teaches nobody anything.
    final acquired = _acquiredOn;
    if (widget.kind == PositionFormKind.asset &&
        acquired != null &&
        effective.isBefore(acquired)) {
      AppSnackbar.error(context, strings.positionAcquiredAfterValued);
      return;
    }
    setState(() {
      _nameError = null;
      _isSaving = true;
    });

    final actions = ref.read(positionActionsProvider);
    final id = widget.recordId;

    try {
      switch (widget.kind) {
        case PositionFormKind.account:
          final draft = AccountDraft(
            name: _name.text,
            accountType: _category,
            institution: _counterparty.text,
            description: _description.text,
            currency: _currency,
            openedOn: effective,
            openingBalanceMinor: _amountMinor,
          );
          id == null
              ? await actions.createAccount(draft)
              : await actions.updateAccount(id, draft);
        case PositionFormKind.asset:
          final draft = AssetDraft(
            name: _name.text,
            category: _category,
            description: _description.text,
            currency: _currency,
            valuedOn: effective,
            acquiredOn: _acquiredOn,
            valueMinor: _amountMinor,
          );
          id == null
              ? await actions.createAsset(draft)
              : await actions.updateAsset(id, draft);
        case PositionFormKind.liability:
          final draft = LiabilityDraft(
            name: _name.text,
            category: _category,
            lender: _counterparty.text,
            description: _description.text,
            repayment: _repayment.text,
            currency: _currency,
            openedOn: effective,
            originalMinor: _originalMinor,
            outstandingMinor: _amountMinor,
            interestRateBasisPoints: _rateBasisPoints,
          );
          id == null
              ? await actions.createLiability(draft)
              : await actions.updateLiability(id, draft);
      }

      if (!mounted) return;
      AppSnackbar.success(context, strings.positionSaved);
      leave(context, fallback: _list);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppSnackbar.error(context, apiMessageIn(context, error));
    }
  }

  /// A stored figure back as the digits somebody would have typed.
  ///
  /// `Money.format` without a symbol and without separators, so the field
  /// can re-parse it. Not arithmetic: the shared type knows where its own
  /// decimal point goes.
  static String _typed(Money amount) =>
      amount.format(showSymbol: false).replaceAll(',', '');

  /// The currency for [code].
  ///
  /// `Currency.byCode` rather than a loop of its own: this walked
  /// `Currency.supported` and fell back to `Currency.tzs` until
  /// Release 2 Phase L, which was one of fifteen copies of the same
  /// six lines — and a mislabelling bug once the catalogue grew to
  /// 155, because an unrecognised code came back as shillings.
  static Currency _currencyFor(String? code) =>
      Currency.byCode(code ?? '');
}

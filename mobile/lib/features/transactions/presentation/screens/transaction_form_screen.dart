import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/time/clock.dart';
import '../../../onboarding/presentation/providers/onboarding_providers.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/api/failure_message.dart';
import '../../domain/payment_method.dart';
import '../../../position/domain/position.dart';
import '../../../position/presentation/widgets/position_widgets.dart';
import '../../../position/presentation/providers/position_providers.dart';
import '../../domain/transaction.dart';
import '../../domain/transaction_category.dart';
import '../providers/category_providers.dart';
import '../../domain/transaction_draft.dart';
import '../../domain/transaction_validator.dart';
import '../providers/transaction_providers.dart';
import '../widgets/category_picker.dart';
import '../../../voice/presentation/widgets/dictation_sheet.dart';

/// Recording a transaction, and editing one.
///
/// One screen for both, because the fields and the rules are identical and
/// two screens would drift. [existing] is null when adding.
///
/// ## The amount comes first and stays first
///
/// It is the only field the user definitely knows when they open this
/// screen — they have just paid for something — so it is at the top, large,
/// and focused on arrival. Everything beneath it either has a sensible
/// default (today) or is one tap (category).
class TransactionFormScreen extends ConsumerStatefulWidget {
  const TransactionFormScreen({
    super.key,
    this.existing,
    this.initialType,
    this.draft,
  });

  /// The transaction being edited, or null when adding a new one.
  final Transaction? existing;

  /// Preselects a side of the ledger. The dashboard's two quick actions
  /// use it so "Add income" does not land on an expense form.
  final TransactionType? initialType;

  /// What is known so far, from somewhere that is not this form — voice
  /// today. Fills the fields in and still saves as a new transaction: a
  /// draft is not an edit, and treating it as one would mean looking for
  /// a record that does not exist.
  final TransactionDraft? draft;

  @override
  ConsumerState<TransactionFormScreen> createState() =>
      _TransactionFormScreenState();
}

class _TransactionFormScreenState extends ConsumerState<TransactionFormScreen> {
  late final TextEditingController _amountController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _merchantController;
  late final TextEditingController _notesController;

  late TransactionType _type;
  String? _categoryId;
  late DateTime _date;

  /// How it was paid, or null for "nobody said".
  ///
  /// Release 2 Phase G. Null is a real value here rather than an unset
  /// one, which is why the picker offers it: a record whose method was
  /// set by mistake has to be able to go back to saying nothing.
  PaymentMethod? _method;

  /// The label a newer server sent for a method this build cannot name.
  ///
  /// Carried so that editing a record does not quietly drop a method the
  /// picker could not display. Nulled the moment somebody picks one, for
  /// the obvious reason.
  String? _unknownMethodLabel;

  int? _minorUnits;

  /// The currency **this** transaction is in.
  ///
  /// Release 2 Phase L, §3: *allow users to change the currency for
  /// individual transactions*. Seeded from the record being edited, or
  /// from the preferred currency for a new one — which is also what keeps
  /// §3's other rule, that changing the preferred currency must never
  /// silently reinterpret a record somebody already saved. The seed is the
  /// record's own currency, so the preference cannot reach it.
  ///
  /// Nullable until `initState` runs, and non-null from there.
  late Currency _chosenCurrency;

  bool _showErrors = false;
  bool _isSaving = false;

  /// Field errors the server sent back, keyed by its own field names.
  /// Empty until a save is refused, and cleared by the next attempt.
  Map<String, String> _serverErrors = const {};

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final draft = widget.draft;

    _type =
        existing?.type ??
        draft?.type ??
        widget.initialType ??
        TransactionType.expense;
    _categoryId = existing?.categoryId ?? draft?.categoryId;
    _date = existing?.date ?? draft?.date ?? ref.read(clockProvider)();

    // Seeded as a magnitude: the form asks "how much", and the sign is the
    // type selector's job.
    _minorUnits =
        existing?.amount.minorUnits.abs() ?? draft?.magnitudeMinorUnits;
    // The record's own currency wins over the preference, always: an
    // amount is only meaningful next to the currency it was stored in.
    _chosenCurrency = existing?.amount.currency ?? _currency;
    _amountController = TextEditingController(
      text: _minorUnits == null ? '' : _minorUnits.toString(),
    );
    _descriptionController = TextEditingController(
      text: existing?.description ?? draft?.description ?? '',
    );
    _merchantController = TextEditingController(
      text: existing?.merchant ?? draft?.merchant ?? '',
    );
    _notesController = TextEditingController(
      text: existing?.notes ?? draft?.notes ?? '',
    );

    // Release 2 Phase J. An edit starts from what the record says; a new
    // one starts from nothing, which is "not tracked" and is a correct
    // answer rather than a gap -- a transaction with no account is simply
    // not in the books, and `txnNotPosted` says so under the control.
    _accountId = existing?.financialAccountId;
    _counterpartKind = existing?.counterpartKind;
    _counterpartId = existing?.counterpartId;
    _interestMinorUnits = existing?.interestMinorUnits ?? 0;
    _interestController = TextEditingController(
      text: _interestMinorUnits == 0 ? '' : _interestMinorUnits.toString(),
    );

    final methodId = existing?.paymentMethodId ?? draft?.paymentMethodId;
    _method = PaymentMethod.of(methodId);
    // Only when the id meant something this build has no word for. An
    // empty id is nobody saying, which is not an unknown method.
    _unknownMethodLabel = (_method == null && (methodId ?? '').isNotEmpty)
        ? (existing?.paymentMethodLabel ?? draft?.paymentMethodLabel)
        : null;
  }

  /// Which of the owner's accounts the money moved through, or null.
  ///
  /// Release 2 Phase J. Null is **not tracked**, which is what every
  /// transaction recorded before this phase is and what a person who does
  /// not keep accounts should be able to go on recording.
  String? _accountId;

  /// What was on the other side, and which record it was.
  String? _counterpartKind;
  String? _counterpartId;

  int _interestMinorUnits = 0;
  late final TextEditingController _interestController;

  @override
  void dispose() {
    _interestController.dispose();
    _amountController.dispose();
    _descriptionController.dispose();
    _merchantController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  /// Switching side clears a category that does not exist on the new side.
  ///
  /// Keeping "Salary" selected after switching to Expense would save a
  /// transaction filed under a category its own type does not offer.
  void _onTypeChanged(TransactionType type) {
    setState(() {
      _type = type;
      // The account's own count here too (Release 2 Phase E2): somebody
      // who has `Shule` on the expense side and switches to Income must
      // lose it, and somebody with `Mradi` on both must keep it.
      final id = _categoryId;
      final mine = ref.read(customCategoriesProvider);
      if (id != null &&
          TransactionCategories.find(id, type, custom: mine) == null) {
        _categoryId = null;
      }
    });
  }

  // --- what this moved, and against what (Release 2 Phase J) ------------

  /// Whether this is a loan repayment, which is the one event with an
  /// interest part.
  bool get _isRepayment =>
      !_type.isIncome && _counterpartKind == CounterpartKinds.liability;

  /// The controls Phase J added, which appear as they become relevant.
  ///
  /// Three at most, and usually one. Somebody recording lunch picks the
  /// account and is done; the counterpart only appears once an account is
  /// chosen, because there is nothing for a transfer to be *from*
  /// otherwise; and the interest field only appears on a repayment.
  ///
  /// A form that showed all four at all times would ask a person
  /// recording lunch to answer three questions about loans.
  List<Widget> _postingControls(AppStrings strings) {
    final position = ref.watch(financialPositionProvider);
    final accounts = switch (position) {
      AsyncData(:final value) => value.accounts,
      _ => const <FinancialAccount>[],
    };

    // Nothing to choose from and nothing recorded: a person who has never
    // set up an account should not be shown an empty picker asking them
    // to. The position hub is where accounts are made, and this appears
    // the moment one exists.
    if (accounts.isEmpty && _accountId == null) return const [];

    // **Whatever the record already carries, even when the list has not
    // arrived.** D387's rule, which the category picker states: *a form
    // that cannot display the value a row holds re-files that row the
    // moment somebody saves.* Here it is worse than a re-filing — the
    // position read takes a frame, so an edit form would open with an
    // account id its own picker could not show, and `AppDropdown` asserts
    // on exactly that. Caught by this feature's own form test.
    final offered = <String?>[
      null,
      for (final row in accounts) row.id,
      if (_accountId != null && !accounts.any((row) => row.id == _accountId))
        _accountId,
    ];

    return [
      AppDropdown<String?>(
        label: strings.txnAccount,
        items: offered,
        value: _accountId,
        error: _serverErrors['financial_account_id'],
        itemLabel: (id) =>
            id == null
                ? strings.txnAccountNone
                : accounts
                      .where((row) => row.id == id)
                      .map((row) => row.name)
                      .firstOrNull ??
                  // The id itself while the list is loading: unlovely for
                  // one frame, and honest -- the alternative is a picker
                  // showing "Not tracked" over a record that is.
                  id,
        onChanged: (picked) => setState(() {
          _accountId = picked;
          // An account cleared takes the counterpart with it: *moved
          // against a loan, out of nothing* is not a record the server
          // would accept, and leaving it selected would be a form
          // remembering half an answer.
          if (picked == null) {
            _counterpartKind = null;
            _counterpartId = null;
          }
        }),
      ),
      if (_accountId == null) ...[
        const SizedBox(height: AppSpacing.sm),
        // Said under the control rather than as its helper, because
        // `AppDropdown` has no helper slot and because this is a
        // *consequence* rather than guidance: nothing is wrong, and the
        // balances simply will not move.
        InlineNote(text: strings.txnNotPosted),
      ],
      const SizedBox(height: AppSpacing.xl),
      if (_accountId != null) ..._counterpartControls(strings, accounts),
    ];
  }

  List<Widget> _counterpartControls(
    AppStrings strings,
    List<FinancialAccount> accounts,
  ) {
    final position = ref.watch(financialPositionProvider);
    final (assets, liabilities) = switch (position) {
      AsyncData(:final value) => (value.assets, value.liabilities),
      _ => (const <PositionAsset>[], const <Liability>[]),
    };

    /// The records of the chosen kind, as (id, name) pairs — the other
    /// account in a transfer excluded, because a transfer to itself is a
    /// thing the server refuses and a picker should not offer.
    List<(String, String)> choices() => switch (_counterpartKind) {
      CounterpartKinds.account => [
        for (final row in accounts)
          if (row.id != _accountId) (row.id, row.name),
      ],
      CounterpartKinds.liability => [
        for (final row in liabilities) (row.id, row.name),
      ],
      CounterpartKinds.asset => [for (final row in assets) (row.id, row.name)],
      _ => const [],
    };

    final available = choices();
    final note = _movementNote(strings);

    return [
      AppDropdown<String?>(
        label: strings.txnMovedAgainst,
        items: const [null, ...CounterpartKinds.ids],
        value: _counterpartKind,
        error: _serverErrors['counterpart_kind'],
        itemLabel: (kind) => switch (kind) {
          CounterpartKinds.account => strings.txnCounterpartAccount,
          CounterpartKinds.liability => strings.txnCounterpartLiability,
          CounterpartKinds.asset => strings.txnCounterpartAsset,
          _ => strings.txnCounterpartNothing,
        },
        onChanged: (picked) => setState(() {
          _counterpartKind = picked;
          // The record from the old kind cannot stand for the new one.
          _counterpartId = null;
        }),
      ),
      if (note != null) ...[
        const SizedBox(height: AppSpacing.sm),
        // What will actually be recorded, in one sentence. The four
        // events that are **not** earning or spending each have one,
        // because each is wrong in a way that looks right -- borrowed
        // money read as income, a repayment read as spending.
        InlineNote(text: note),
      ],
      const SizedBox(height: AppSpacing.xl),
      if (_counterpartKind != null) ...[
        AppDropdown<String?>(
          label: strings.txnCounterpartPick,
          items: [null, for (final row in available) row.$1],
          value: _counterpartId,
          error: _serverErrors['counterpart_id'],
          itemLabel: (id) =>
              available
                  .where((row) => row.$1 == id)
                  .map((row) => row.$2)
                  .firstOrNull ??
              strings.txnCounterpartNothing,
          onChanged: (picked) => setState(() => _counterpartId = picked),
        ),
        const SizedBox(height: AppSpacing.xl),
      ],
      if (_isRepayment) ...[
        AmountField(
          label: strings.txnInterest,
          helper: strings.txnInterestHelper,
          controller: _interestController,
          currency: _currency,
          error: _serverErrors['interest_minor'],
          onChangedMinorUnits: (minor) => _interestMinorUnits = minor ?? 0,
        ),
        const SizedBox(height: AppSpacing.xl),
      ],
    ];
  }

  /// The sentence under the counterpart picker, or null for the ordinary
  /// case.
  ///
  /// Income and expense get none: a person recording lunch does not need
  /// to be told that lunch is spending, and a note on every record would
  /// teach them to stop reading the ones that matter.
  String? _movementNote(AppStrings strings) {
    if (_counterpartKind == null) return null;

    return switch ((_counterpartKind, _type.isIncome)) {
      (CounterpartKinds.account, _) => strings.txnMovementTransfer,
      (CounterpartKinds.liability, true) => strings.txnMovementLoanReceived,
      (CounterpartKinds.liability, false) => strings.txnMovementLoanRepaid,
      (CounterpartKinds.asset, true) => strings.txnMovementAssetSold,
      (CounterpartKinds.asset, false) => strings.txnMovementAssetBought,
      _ => null,
    };
  }

  /// The currency this account records in.
  ///
  /// One per account, chosen in Preferences, rather than a picker on every
  /// entry: a person recording lunch does not want to confirm that they
  /// are still being paid in shillings. The server stores a currency per
  /// transaction regardless, so an account that starts recording in two
  /// currencies does not need a migration — only a control.
  Currency get _currency =>
      ref.read(onboardingControllerProvider).draft?.currency ?? Currency.tzs;

  /// Changing the currency re-reads what was already typed.
  ///
  /// The same digits mean different money under a different currency —
  /// `12500` is TSh 12,500 and `$125.00` — and `AmountField` reports a
  /// figure only when the **text** changes. Without this the form would go
  /// on holding the number it parsed under the old currency, and the save
  /// would store an amount nobody typed.
  ///
  /// The typed text is left exactly as it is. Somebody who wrote *12500*
  /// and then chose dollars meant twelve and a half thousand dollars, not
  /// a hundred and twenty-five; re-reading the text is what honours that,
  /// and rewriting it would be the app deciding.
  void _onCurrencyChanged(Currency? picked) {
    if (picked == null) return;

    setState(() {
      _chosenCurrency = picked;
      _minorUnits = AmountField.parseMinorUnits(
        _amountController.text,
        picked,
      );
    });
  }

  Future<void> _save() async {
    final strings = context.strings;
    final today = ref.read(clockProvider)();

    final canSave = TransactionValidator.canSave(
      strings: strings,
      minorUnits: _minorUnits,
      categoryId: _categoryId,
      date: _date,
      description: _descriptionController.text,
      today: today,
    );

    if (!canSave) {
      setState(() => _showErrors = true);
      return;
    }

    setState(() => _isSaving = true);

    final actions = ref.read(transactionActionsProvider);
    final existing = widget.existing;

    final transaction = Transaction.create(
      id: existing?.id ?? actions.newId(),
      type: _type,
      magnitudeMinorUnits: _minorUnits!,
      categoryId: _categoryId!,
      // The id, not a label. A record written here is written in no
      // particular language: the screen that shows it looks the wording
      // up, so storing "Chakula" would freeze one reader's language into
      // the ledger.
      categoryLabel: _categoryId!,
      description: _descriptionController.text.trim(),
      date: _date,
      createdAt: existing?.createdAt ?? today,
      // What the picker holds, which started as the record's own currency
      // for an edit and as the preference for a new one. §3 forbids
      // changing a transaction's currency *silently* — a control somebody
      // used is not silent, and the seeding above is what keeps a changed
      // preference from reaching a record already saved.
      currency: _chosenCurrency,
      // Release 2 Phase G. Sent on every save, including an empty one:
      // the server reads a blank as "nobody said", so clearing a field
      // here actually clears it rather than leaving the old value.
      merchant: _merchantController.text.trim(),
      notes: _notesController.text.trim(),
      paymentMethodId: _method?.id,
      paymentMethodLabel: _method == null ? _unknownMethodLabel : null,
      // Release 2 Phase J. Sent on every save, empty included, for Phase
      // G's reason: the server reads a blank as "nobody said", so
      // clearing the account here actually clears it -- and the entries
      // behind the row are reversed rather than left pointing at a
      // transaction that no longer claims them.
      financialAccountId: _accountId,
      counterpartKind: _accountId == null ? null : _counterpartKind,
      counterpartId: _accountId == null ? null : _counterpartId,
      interestMinorUnits: _isRepayment ? _interestMinorUnits : 0,
    );

    try {
      if (existing == null) {
        await actions.add(transaction);
      } else {
        await actions.update(transaction);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        // Whatever the server objected to, shown under the control it
        // objected to. The form keeps everything the user typed: losing
        // it because a request failed is the second insult.
        _serverErrors = error is ApiRejected ? error.errors : const {};
      });
      AppSnackbar.error(context, apiMessageIn(context, error));
      return;
    }

    if (!mounted) return;
    AppSnackbar.success(
      context,
      _isEditing ? strings.txnUpdated : strings.txnSaved,
    );
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final today = ref.watch(clockProvider)();

    final amountError = _showErrors
        ? TransactionValidator.amount(strings, _minorUnits)
        : null;
    final categoryError = _showErrors
        ? TransactionValidator.category(strings, _categoryId)
        : null;
    final dateError = _showErrors
        ? TransactionValidator.date(strings, _date, today: today)
        : null;
    final descriptionError = _showErrors
        ? TransactionValidator.description(strings, _descriptionController.text)
        : null;

    return Scaffold(
      appBar: AppTopBar(
        title: _isEditing ? strings.txnEditTitle : strings.txnNewTitle,
        showBack: true,
        onBack: () => context.pop(),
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
                  TransactionTypeSelector(
                    value: _type,
                    onChanged: _onTypeChanged,
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  CurrencyField(
                    label: strings.txnCurrency,
                    value: _chosenCurrency,
                    onChanged: _onCurrencyChanged,
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  AmountField(
                    label: strings.txnAmount,
                    controller: _amountController,
                    // The chosen currency decides how many decimals the
                    // keypad will accept: TZS has none, so somebody
                    // cannot type "12,500.50" and wonder where it went.
                    currency: _chosenCurrency,
                    autofocus: !_isEditing,
                    error: amountError ?? _serverErrors['amount_minor'],
                    helper: _type.isIncome
                        ? strings.txnAmountHelperIn
                        : strings.txnAmountHelperOut,
                    onChangedMinorUnits: (value) {
                      _minorUnits = value;
                      if (_showErrors) setState(() {});
                    },
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  CategoryPicker(
                    type: _type,
                    selectedId: _categoryId,
                    error: categoryError ?? _serverErrors['category'],
                    onSelected: (category) =>
                        setState(() => _categoryId = category.id),
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  DateField(
                    label: strings.txnDate,
                    value: DateLabels.of(context).full(_date),
                    error: dateError,
                    lastDate: today,
                    onChanged: (picked) => setState(() => _date = picked),
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  AppTextField(
                    label: strings.txnDescription,
                    controller: _descriptionController,
                    suffix: DictationButton(
                      controller: _descriptionController,
                      fieldLabel: strings.txnDescription,
                      onInserted: (_) {
                        // The form re-validates: a description
                        // dictated into an empty required field
                        // has to clear its own error.
                        if (_showErrors) setState(() {});
                      },
                    ),
                    // Generic examples on purpose: a hint that reads like
                    // a real entry is mistaken for one, both by a user
                    // glancing at a pre-filled edit form and by a test.
                    hint: _type.isIncome
                        ? strings.txnDescriptionHintIn
                        : strings.txnDescriptionHintOut,
                    helper: strings.txnDescriptionHelper,
                    error: descriptionError,
                    maxLines: 1,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) {
                      if (_showErrors) setState(() {});
                    },
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  // Release 2 Phase J's controls, above Phase G's three
                  // and below the date, because they decide what the
                  // record **is** rather than describing it: an expense
                  // taken out of an account and the same expense taken
                  // out of nothing are two different records, and only
                  // one of them moves a balance.
                  ..._postingControls(strings),

                  // Release 2 Phase G's three, under the fields that
                  // decide what the record *is*. The order matters: a
                  // person recording lunch needs the amount, the category
                  // and the day, and would resent scrolling past a
                  // merchant to reach them.
                  AppTextField(
                    // Named for the side of the ledger, like the
                    // description's hint: "Paid to" on an income record
                    // would be asking the wrong question.
                    label: _type.isIncome
                        ? strings.txnReceivedFrom
                        : strings.txnPaidTo,
                    controller: _merchantController,
                    suffix: DictationButton(
                      controller: _merchantController,
                      fieldLabel: _type.isIncome
                          ? strings.txnReceivedFrom
                          : strings.txnPaidTo,
                    ),
                    hint: strings.txnMerchantHint,
                    helper: strings.txnDescriptionHelper,
                    error: _serverErrors['merchant'],
                    maxLines: 1,
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  AppDropdown<PaymentMethod?>(
                    label: strings.txnPaymentMethod,
                    // Null first and always offered: it is what most
                    // records honestly are, and a method set by mistake
                    // has to have somewhere to go back to.
                    items: const [null, ...PaymentMethod.values],
                    value: _method,
                    error: _serverErrors['payment_method'],
                    itemLabel: (method) =>
                        method?.label(strings) ??
                        _unknownMethodLabel ??
                        strings.txnPaymentMethodNone,
                    onChanged: (picked) => setState(() {
                      _method = picked;
                      _unknownMethodLabel = null;
                    }),
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  AppTextField(
                    label: strings.txnNotes,
                    controller: _notesController,
                    suffix: DictationButton(
                      controller: _notesController,
                      fieldLabel: strings.txnNotes,
                    ),
                    hint: strings.txnNotesHint,
                    error: _serverErrors['notes'],
                    // Three lines, because this is where a record made by
                    // speaking keeps the whole sentence -- one line would
                    // show the user a tenth of their own words.
                    maxLines: 3,
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // Offered on the way in, not forced. Since Release 2
                  // Phase G speaking is the way *into* this form rather
                  // than an alternative discovered inside it, so this is
                  // the way back for somebody who started typing and
                  // changed their mind.
                  if (!_isEditing)
                    AppButton.text(
                      label: strings.txnSayItInstead,
                      icon: AppIcons.voice,
                      isFullWidth: true,
                      onPressed: () => context.pushReplacement(
                        Routes.addVoiceOfType(_type.name),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.md),

                  // Where this transaction actually goes. The
                  // device-only line was unconditional, so a build with
                  // a server configured told the user nothing left the
                  // phone while it was posting every transaction to a
                  // server. A privacy claim is the last thing that
                  // should be a leftover default.
                  Builder(
                    builder: (context) {
                      final api = ref.watch(apiConfigProvider);

                      return Text(
                        api.isUsable
                            ? strings.txnServerNotice(api.uri?.host ?? '')
                            : strings.txnDeviceOnlyNotice,
                        style: AppTypography.caption.copyWith(
                          color: finance.textTertiary,
                        ),
                      );
                    },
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
                label: _isEditing
                    ? strings.actionSaveChanges
                    : strings.txnSaveNew,
                isLoading: _isSaving,
                // Never disabled on an incomplete form: a dead button
                // explains nothing, where a press that reveals what is
                // missing does.
                onPressed: _isSaving ? null : _save,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

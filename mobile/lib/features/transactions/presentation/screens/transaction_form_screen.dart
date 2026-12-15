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
import '../../domain/transaction.dart';
import '../../domain/transaction_category.dart';
import '../providers/category_providers.dart';
import '../../domain/transaction_draft.dart';
import '../../domain/transaction_validator.dart';
import '../providers/transaction_providers.dart';
import '../widgets/category_picker.dart';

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

    final methodId = existing?.paymentMethodId ?? draft?.paymentMethodId;
    _method = PaymentMethod.of(methodId);
    // Only when the id meant something this build has no word for. An
    // empty id is nobody saying, which is not an unknown method.
    _unknownMethodLabel = (_method == null && (methodId ?? '').isNotEmpty)
        ? (existing?.paymentMethodLabel ?? draft?.paymentMethodLabel)
        : null;
  }

  @override
  void dispose() {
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

  /// The currency this account records in.
  ///
  /// One per account, chosen in Preferences, rather than a picker on every
  /// entry: a person recording lunch does not want to confirm that they
  /// are still being paid in shillings. The server stores a currency per
  /// transaction regardless, so an account that starts recording in two
  /// currencies does not need a migration — only a control.
  Currency get _currency =>
      ref.read(onboardingControllerProvider).draft?.currency ?? Currency.tzs;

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
      // An edit keeps whatever the record was already in; changing it
      // would silently reinterpret the amount.
      currency: existing?.amount.currency ?? _currency,
      // Release 2 Phase G. Sent on every save, including an empty one:
      // the server reads a blank as "nobody said", so clearing a field
      // here actually clears it rather than leaving the old value.
      merchant: _merchantController.text.trim(),
      notes: _notesController.text.trim(),
      paymentMethodId: _method?.id,
      paymentMethodLabel: _method == null ? _unknownMethodLabel : null,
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

                  AmountField(
                    label: strings.txnAmount,
                    controller: _amountController,
                    // The account's currency decides how many decimals
                    // the keypad will accept: TZS has none, so a user
                    // cannot type "12,500.50" and wonder where it went.
                    currency: widget.existing?.amount.currency ?? _currency,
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

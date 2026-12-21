import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/time/clock.dart';
import '../../domain/position.dart';
import '../providers/position_providers.dart';

/// Changing one of somebody's own currencies for another.
///
/// Release 2 Phase L, §10. *TZS 2,700,000 into USD 1,000* between two
/// accounts the same person holds.
///
/// ## It asks for both amounts, not a rate
///
/// What somebody was actually given is the fact worth storing, and the
/// rate it implies is readable from the two. Asking for a rate would make
/// the stored figures depend on arithmetic done here — Rule 1 pointing
/// the wrong way — and it is the harder question besides: nobody leaves a
/// bureau knowing the rate to four decimal places, they leave knowing
/// what they handed over and what they got back.
///
/// ## The two amount fields are in different currencies
///
/// Which is the whole point of the screen, and the reason they cannot
/// share one control: each takes its decimals from its own account, so a
/// shilling field accepts no decimal point and a dollar field does.
///
/// ## It says what will be recorded, before the button
///
/// Two balanced entries, one per currency, and a third for a fee — with
/// the sentence that neither half counts as income or spending. The
/// transaction form pays the same courtesy to the four events that are
/// not earning or spending, and this is the fifth.
class CurrencyExchangeScreen extends ConsumerStatefulWidget {
  const CurrencyExchangeScreen({super.key});

  @override
  ConsumerState<CurrencyExchangeScreen> createState() =>
      _CurrencyExchangeScreenState();
}

class _CurrencyExchangeScreenState
    extends ConsumerState<CurrencyExchangeScreen> {
  String _fromId = '';
  String _toId = '';
  int _fromMinor = 0;
  int _toMinor = 0;
  int _feeMinor = 0;
  DateTime? _on;
  bool _saving = false;

  final _fromController = TextEditingController();
  final _toController = TextEditingController();
  final _feeController = TextEditingController();

  @override
  void dispose() {
    _fromController.dispose();
    _toController.dispose();
    _feeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final accounts = ref.watch(positionAccountsProvider);

    return Scaffold(
      appBar: AppTopBar(title: strings.exchangeTitle, showBack: true),
      body: SafeArea(
        child: switch (accounts) {
          AsyncError(:final error) => ErrorState(
            title: strings.exchangeTitle,
            message: apiMessage(strings, error),
            onRetry: () => ref.invalidate(financialPositionProvider),
          ),
          AsyncData(:final value) => _form(value),
          _ => const LoadingState(),
        },
      ),
    );
  }

  FinancialAccount? _byId(List<FinancialAccount> accounts, String id) {
    for (final one in accounts) {
      if (one.id == id) return one;
    }
    return null;
  }

  Currency _currencyOf(FinancialAccount? account) =>
      account?.currentBalance.currency ?? Currency.tzs;

  String _label(FinancialAccount? account) => account == null
      ? ''
      : '${account.name} · ${account.currentBalance.currency.code}';

  Widget _form(List<FinancialAccount> accounts) {
    final strings = context.strings;
    final finance = context.finance;
    final dates = DateLabels.of(context);
    final today = ref.watch(clockProvider)();

    if (accounts.length < 2) {
      return EmptyState(
        icon: AppIcons.currency,
        title: strings.exchangeNeedsTwoTitle,
        message: strings.exchangeNeedsTwoBody,
      );
    }

    final from = _byId(accounts, _fromId);
    final to = _byId(accounts, _toId);

    // Two accounts in one currency is a **transfer**, and saying so here
    // rather than sending it is the courtesy: the server refuses it with
    // the same advice, and a round trip to be told what this screen
    // already knows is a round trip nobody needed. The *rule* still lives
    // on the server, which is where it has to be.
    final sameCurrency = from != null &&
        to != null &&
        from.currentBalance.currency.code == to.currentBalance.currency.code;

    final draft = ExchangeDraft(
      fromAccountId: _fromId,
      toAccountId: _toId,
      fromMinor: _fromMinor,
      toMinor: _toMinor,
      feeMinor: _feeMinor,
      effectiveOn: _on ?? today,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.md,
        AppSpacing.screenH,
        AppSpacing.xxxl,
      ),
      children: [
        Text(
          strings.exchangeIntro,
          style: AppTypography.bodySmall.copyWith(color: finance.textSecondary),
        ),
        const SizedBox(height: AppSpacing.lg),

        AppDropdown<String>(
          label: strings.exchangeFrom,
          items: [for (final one in accounts) one.id],
          value: _fromId.isEmpty ? null : _fromId,
          itemLabel: (id) => _label(_byId(accounts, id)),
          onChanged: (id) => setState(() => _fromId = id ?? ''),
        ),
        const SizedBox(height: AppSpacing.lg),

        AmountField(
          label: strings.exchangeLeaving,
          controller: _fromController,
          currency: _currencyOf(from),
          onChangedMinorUnits: (value) =>
              setState(() => _fromMinor = value ?? 0),
        ),
        const SizedBox(height: AppSpacing.xl),

        AppDropdown<String>(
          label: strings.exchangeTo,
          items: [for (final one in accounts) one.id],
          value: _toId.isEmpty ? null : _toId,
          itemLabel: (id) => _label(_byId(accounts, id)),
          onChanged: (id) => setState(() => _toId = id ?? ''),
        ),
        const SizedBox(height: AppSpacing.lg),

        AmountField(
          label: strings.exchangeArriving,
          controller: _toController,
          currency: _currencyOf(to),
          onChangedMinorUnits: (value) => setState(() => _toMinor = value ?? 0),
        ),

        if (sameCurrency) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            strings.exchangeSameCurrency,
            style: AppTypography.caption.copyWith(color: finance.warningText),
          ),
        ],

        const SizedBox(height: AppSpacing.xl),
        AmountField(
          label: strings.exchangeFee,
          controller: _feeController,
          // The source account's currency: §10 charges a fee on the
          // account the money left.
          currency: _currencyOf(from),
          helper: strings.exchangeFeeHelper,
          onChangedMinorUnits: (value) => setState(() => _feeMinor = value ?? 0),
        ),

        const SizedBox(height: AppSpacing.xl),
        DateField(
          label: strings.exchangeOn,
          value: dates.short(_on ?? today),
          lastDate: today,
          onChanged: (picked) => setState(() => _on = picked),
        ),

        const SizedBox(height: AppSpacing.xl),
        AppCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(AppIcons.info, size: AppIconSize.sm, color: finance.infoText),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  _feeMinor > 0
                      ? strings.exchangeWillRecordWithFee
                      : strings.exchangeWillRecord,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: AppSpacing.xl),
        AppButton.primary(
          label: strings.exchangeSave,
          isLoading: _saving,
          onPressed: draft.isComplete && !sameCurrency && !_saving
              ? () => _save(draft)
              : null,
        ),
      ],
    );
  }

  Future<void> _save(ExchangeDraft draft) async {
    final strings = context.strings;
    setState(() => _saving = true);

    try {
      await ref.read(positionRepositoryProvider).exchangeCurrency(draft);
      // One invalidation: every screen in this feature reads the one
      // position, so two currencies moving reaches all of them.
      ref.invalidate(financialPositionProvider);

      if (!mounted) return;
      AppSnackbar.success(context, strings.exchangeSaved);
      Navigator.of(context).maybePop();
    } catch (error) {
      if (!mounted) return;
      AppSnackbar.error(context, apiMessageIn(context, error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/time/clock.dart';
import '../../domain/position.dart';
import '../providers/position_providers.dart';
import '../widgets/position_widgets.dart';

/// Checking the books against themselves.
///
/// Release 2 Phase J §7. The screen reports and **changes nothing** —
/// there is no *fix* button here and there must never be, because the one
/// legitimate reason this ledger disagrees with itself is a defect, and a
/// defect papered over with a balancing entry is one nobody will ever
/// find. `positionReconcileNoFix` says so on the screen, which is the
/// half a person needs rather than a comment only a developer reads.
///
/// ## Why it is a screen somebody opens and not a badge on the hub
///
/// It reads the whole history: *is anything wrong anywhere* has no answer
/// from the first fifty entries. A hub that ran this on every build would
/// pay for it on every build, so the provider is `autoDispose` and this
/// is behind a button.
class PositionChecksScreen extends ConsumerWidget {
  const PositionChecksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final found = ref.watch(positionReconciliationProvider);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.positionReconcileTitle,
        showBack: true,
      ),
      body: SafeArea(
        child: switch (found) {
          AsyncError(:final error) => ErrorState(
            title: strings.positionLoadFailed,
            message: apiMessage(strings, error),
            onRetry: () => ref.invalidate(positionReconciliationProvider),
          ),
          AsyncData(:final value) => _Report(report: value),
          _ => const LoadingState(),
        },
      ),
    );
  }
}

class _Report extends ConsumerWidget {
  const _Report({required this.report});

  final PositionReconciliation report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(positionReconciliationProvider),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenH,
          AppSpacing.md,
          AppSpacing.screenH,
          AppSpacing.xxxl,
        ),
        children: [
          Text(
            strings.positionReconcileIntro,
            style: AppTypography.bodySmall.copyWith(
              color: finance.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      report.isReconciled ? AppIcons.check : AppIcons.warning,
                      size: AppIconSize.md,
                      color: report.isReconciled
                          ? finance.successText
                          : finance.warningText,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        report.isReconciled
                            ? strings.positionReconciled
                            : strings.positionReconcileProblems(
                                report.problemCount,
                              ),
                        style: AppTypography.titleCard.copyWith(
                          color: finance.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  report.isReconciled
                      ? strings.positionReconciledBody
                      : strings.positionReconcileNoFix,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  strings.positionReconcileChecked(
                    report.entriesChecked,
                    report.ledgerAccountsChecked,
                  ),
                  style: AppTypography.caption.copyWith(
                    color: finance.textTertiary,
                  ),
                ),
              ],
            ),
          ),

          // Five lists, each a different way for a ledger to be wrong and
          // each shown only when it holds something. Merged into one
          // "problems" list they would be unreadable: what somebody does
          // about a transaction the books never heard of and about an
          // entry that does not balance are not the same thing.
          _Findings(
            title: strings.positionUnposted,
            rows: [
              for (final row in report.unpostedTransactions)
                '${row.description.isEmpty ? row.transactionId : row.description} · ${row.amount.format()}',
            ],
          ),
          _Findings(
            title: strings.positionDoubled,
            rows: report.doubledTransactions,
          ),
          _Findings(
            title: strings.positionUnbalanced,
            rows: report.unbalancedEntries,
          ),
          _Findings(
            title: strings.positionOrphaned,
            rows: report.orphanedLines,
          ),
          _Findings(
            title: strings.positionReconcileCurrencies,
            rows: report.currenciesOutOfBalance,
          ),
        ],
      ),
    );
  }
}

/// One kind of finding, or nothing at all.
class _Findings extends StatelessWidget {
  const _Findings({required this.title, required this.rows});

  final String title;
  final List<String> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final finance = context.finance;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.cardGap),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: AppTypography.titleCard.copyWith(
                color: finance.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
                child: Text(
                  row,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// What a currency was worth, on the days somebody recorded.
///
/// §8's *documented exchange rates*. Two integers rather than a decimal —
/// *1 USD = 2,550 TZS* — which is how a bureau's board reads and what
/// lets somebody check a converted figure against what they were told.
///
/// **Appended, never changed.** A rate is a fact about a date, so
/// correcting one means recording the right one for that date and both
/// are kept; `positionRatesHistory` says so, because a list that looks
/// editable and is not is worse than one that explains itself.
class ExchangeRatesScreen extends ConsumerWidget {
  const ExchangeRatesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final found = ref.watch(exchangeRatesProvider);

    return Scaffold(
      appBar: AppTopBar(title: strings.positionRatesTitle, showBack: true),
      body: SafeArea(
        child: switch (found) {
          AsyncError(:final error) => ErrorState(
            title: strings.positionLoadFailed,
            message: apiMessage(strings, error),
            onRetry: () => ref.invalidate(exchangeRatesProvider),
          ),
          AsyncData(:final value) when value.isEmpty => _NoRates(
            onAdd: () => RateSheet.record(context, ref),
          ),
          AsyncData(:final value) => _Rates(rates: value),
          _ => const LoadingState(),
        },
      ),
    );
  }
}

class _NoRates extends StatelessWidget {
  const _NoRates({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.screenH),
              child: EmptyState(
                icon: AppIcons.exchange,
                title: strings.positionRatesEmptyTitle,
                message: strings.positionRatesEmptyBody,
                actionLabel: strings.positionRateAdd,
                onAction: onAdd,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Rates extends ConsumerWidget {
  const _Rates({required this.rates});

  final List<ExchangeRate> rates;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final dates = ref.watch(dateLabelsProvider);

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.md,
              AppSpacing.screenH,
              AppSpacing.md,
            ),
            children: [
              Text(
                strings.positionRatesIntro,
                style: AppTypography.bodySmall.copyWith(
                  color: finance.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              for (final rate in rates) ...[
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${rate.from.format()} = ${rate.to.format()}',
                              style: AppTypography.titleCard.copyWith(
                                color: finance.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          AppIconButton(
                            icon: AppIcons.delete,
                            tooltip: strings.positionRateRemove,
                            onPressed: () => _remove(context, ref, rate),
                          ),
                        ],
                      ),
                      Text(
                        dates.full(rate.effectiveOn),
                        style: AppTypography.caption.copyWith(
                          color: finance.textSecondary,
                        ),
                      ),
                      if (rate.note.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          rate.note,
                          style: AppTypography.caption.copyWith(
                            color: finance.textTertiary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.cardGap),
              ],

              InlineNote(text: strings.positionRatesHistory),
            ],
          ),
        ),

        // Outside the scroll view, for D418's reason: a list that grows
        // with every rate would push the only way to add one past the
        // fold, and a `ListView` builds lazily — so the button would be
        // absent from the tree rather than merely off screen.
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.sm,
            AppSpacing.screenH,
            AppSpacing.md,
          ),
          child: AppButton.primary(
            label: strings.positionRateAdd,
            icon: AppIcons.add,
            onPressed: () => RateSheet.record(context, ref),
          ),
        ),
      ],
    );
  }

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    ExchangeRate rate,
  ) async {
    final strings = context.strings;

    try {
      await ref.read(positionRepositoryProvider).forgetRate(rate.id);
      ref.invalidate(exchangeRatesProvider);
      ref.invalidate(financialPositionProvider);
      if (context.mounted) {
        AppSnackbar.success(context, strings.positionRateRemoved);
      }
    } on Object catch (error) {
      if (context.mounted) {
        AppSnackbar.error(context, apiMessageIn(context, error));
      }
    }
  }
}

/// Recording a rate: two currencies, two figures and a date.
///
/// A sheet rather than a screen, like [RestateSheet] and for the same
/// reason: four fields, and the person is in the middle of a list they
/// want to stay in.
abstract final class RateSheet {
  const RateSheet._();

  static Future<void> record(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;
    final today = ref.read(clockProvider)();
    final dates = ref.read(dateLabelsProvider);

    // No controllers, for the reason the other two sheets in this feature
    // carry none: `AppBottomSheet.show` completes when the sheet is
    // popped and the sheet rebuilds through its exit animation, so a
    // controller disposed here is one used after disposal.
    var source = Currency.usd.code;
    var target = Currency.tzs.code;
    var fromMinor = 0;
    var toMinor = 0;
    var note = '';
    var effective = today;

    final confirmed = await AppBottomSheet.show<bool>(
      context,
      title: strings.positionRateAdd,
      child: StatefulBuilder(
        builder: (context, setState) => Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Searchable rather than a dropdown: Release 2 Phase L took
              // the catalogue from five currencies to 155, and a rate form
              // is exactly where somebody needs an unusual one.
              CurrencyField(
                label: strings.positionRateFrom,
                value: _currencyOf(source),
                onChanged: (picked) =>
                    setState(() => source = picked?.code ?? source),
              ),
              const SizedBox(height: AppSpacing.lg),
              AmountField(
                label: strings.positionRateFrom,
                currency: _currencyOf(source),
                onChangedMinorUnits: (minor) => fromMinor = minor ?? 0,
              ),
              const SizedBox(height: AppSpacing.lg),
              CurrencyField(
                label: strings.positionRateTo,
                value: _currencyOf(target),
                onChanged: (picked) =>
                    setState(() => target = picked?.code ?? target),
              ),
              const SizedBox(height: AppSpacing.lg),
              AmountField(
                label: strings.positionRateTo,
                currency: _currencyOf(target),
                onChangedMinorUnits: (minor) => toMinor = minor ?? 0,
              ),
              const SizedBox(height: AppSpacing.lg),
              DateField(
                label: strings.positionRateOn,
                value: dates.full(effective),
                // Never forward: a rate recorded for tomorrow would change
                // what today's report says tomorrow, without anybody
                // touching it.
                firstDate: DateTime(today.year - 60),
                lastDate: today,
                onChanged: (date) => setState(() => effective = date),
              ),
              const SizedBox(height: AppSpacing.lg),
              AppTextField(
                label: strings.positionRateNote,
                hint: strings.positionRateNoteHint,
                onChanged: (value) => note = value,
              ),
              const SizedBox(height: AppSpacing.lg),
              AppButton.primary(
                label: strings.positionRateAdd,
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed != true || !context.mounted) return;

    try {
      await ref
          .read(positionRepositoryProvider)
          .recordRate(
            RateDraft(
              source: source,
              target: target,
              fromMinor: fromMinor,
              toMinor: toMinor,
              effectiveOn: effective,
              note: note,
            ),
          );
      ref.invalidate(exchangeRatesProvider);
      ref.invalidate(financialPositionProvider);
      if (context.mounted) {
        AppSnackbar.success(context, strings.positionRateSaved);
      }
    } on Object catch (error) {
      if (context.mounted) {
        AppSnackbar.error(context, apiMessageIn(context, error));
      }
    }
  }

  /// The currency for [code].
  ///
  /// `Currency.byCode` since Release 2 Phase L — one lookup rather than a
  /// loop per call site, and an unknown code comes back as itself rather
  /// than wearing the shilling's symbol.
  static Currency _currencyOf(String code) => Currency.byCode(code);
}

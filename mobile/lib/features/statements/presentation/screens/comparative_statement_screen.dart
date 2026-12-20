import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../domain/statement.dart';
import '../../domain/statement_labels.dart';
import '../providers/statement_providers.dart';
import '../widgets/statement_widgets.dart';

/// One period against another (§6).
///
/// ## A missing percentage is a visible fact, not a blank
///
/// §6 asks to avoid misleading percentages when the baseline is zero or
/// unavailable, and the engine answers `null` rather than inventing one.
/// This screen's job is to make that readable: the amount is always
/// shown, the percentage is replaced by *no comparison*, and a note at
/// the foot says why. A dash on its own reads as a defect; the sentence
/// reads as the fact it is.
///
/// ## The comparison window is chosen for you, and can be overridden
///
/// The default is the same calendar unit one step back, which is what
/// people mean by *versus last time*, and for a span of whole months it
/// is the same number of months immediately before. The heading says
/// which two windows are being compared, every time, because a
/// comparison whose baseline a reader has to infer is one they will
/// misread.
class ComparativeStatementScreen extends ConsumerWidget {
  const ComparativeStatementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final request = ref.watch(statementRequestProvider);
    final found = ref.watch(comparativeStatementProvider);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.statementsComparativeTile,
        showBack: true,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.md,
            AppSpacing.screenH,
            AppSpacing.xxxl,
          ),
          children: [
            StatementPeriodSelector(period: found.value?.period),
            const SizedBox(height: AppSpacing.md),

            if (!request.isComplete)
              EmptyState(
                icon: AppIcons.calendar,
                title: strings.stmtPeriodIncomplete,
                message: strings.stmtWholeMonths,
              )
            else
              switch (found) {
                AsyncError(:final error) => ErrorState(
                  title: strings.statementsComparativeTile,
                  message: apiMessage(strings, error),
                  onRetry: () => ref.invalidate(comparativeStatementProvider),
                ),
                AsyncData(:final value) => _Comparison(report: value),
                _ => const SkeletonList(itemCount: 4),
              },
          ],
        ),
      ),
    );
  }
}

class _Comparison extends StatelessWidget {
  const _Comparison({required this.report});

  final ComparativeReport report;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;
    final dates = DateLabels.of(context);
    final comparison = report.first;

    if (comparison == null) {
      return EmptyState(
        icon: AppIcons.insights,
        title: strings.stmtNothingRecorded,
        message: strings.statementsComparativeTileBody,
      );
    }

    final against =
        '${dates.short(report.against.start)} – '
        '${dates.short(report.against.end)}';

    var withoutBaseline = 0;
    for (final change in [
      comparison.income,
      comparison.expenses,
      comparison.net,
      comparison.assets,
      comparison.liabilities,
      comparison.netWorth,
    ]) {
      if (!change.hasPercent) withoutBaseline++;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          strings.stmtAgainst(against),
          style: AppTypography.bodySmall.copyWith(
            color: finance.textSecondary,
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StatementChangeRow(
                label: strings.stmtTotalIncome,
                change: comparison.income,
              ),
              StatementChangeRow(
                label: strings.stmtTotalExpenses,
                change: comparison.expenses,
                // Spending more is the direction to notice, so growth
                // here is not coloured as good news. The figures are the
                // server's and are never flipped — only the colour reads
                // the direction.
                inverted: true,
              ),
              StatementChangeRow(
                label: strings.stmtNet,
                change: comparison.net,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StatementChangeRow(
                label: strings.stmtTotalAssets,
                change: comparison.assets,
              ),
              StatementChangeRow(
                label: strings.stmtTotalLiabilities,
                change: comparison.liabilities,
                inverted: true,
              ),
              StatementChangeRow(
                label: strings.stmtNetWorth,
                change: comparison.netWorth,
              ),
            ],
          ),
        ),

        if (comparison.incomeSections.isNotEmpty ||
            comparison.expenseSections.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          SectionHeader(title: strings.stmtBySection),
          const SizedBox(height: AppSpacing.sm),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final change in comparison.incomeSections)
                  StatementChangeRow(
                    label: StatementLabels.section(
                      strings,
                      change.key,
                      fallback: change.label,
                    ),
                    change: change,
                  ),
                for (final change in comparison.expenseSections)
                  StatementChangeRow(
                    label: StatementLabels.section(
                      strings,
                      change.key,
                      fallback: change.label,
                    ),
                    change: change,
                    inverted: true,
                  ),
              ],
            ),
          ),
        ],

        if (withoutBaseline > 0) ...[
          const SizedBox(height: AppSpacing.md),
          AppCard(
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
                    strings.stmtNoBaselineWhy,
                    style: AppTypography.bodySmall.copyWith(
                      color: finance.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../domain/statement.dart';
import '../../domain/statement_labels.dart';
import '../providers/statement_providers.dart';
import '../widgets/statement_widgets.dart';

/// The Financial Statements section (§2), and the dashboard §7 asks for.
///
/// ## Why the dashboard is the hub rather than a fifth screen
///
/// §2 asks for four things — an income statement, a statement of
/// financial position, comparative reporting and trends — and §7 asks for
/// a dashboard showing totals and charts with drill-through. A separate
/// *Trends* screen beside a hub that was only four links would have been
/// two screens where one of them had nothing to say: the hub's own job is
/// to answer *how am I doing*, and that is what §7 describes.
///
/// So the figures and the charts are here, and the four statements are
/// rows beneath them. The drill-through §7 asks for leads into §3's own
/// screens rather than a parallel set: each chart opens the income
/// statement, where a section expands to its categories and a category
/// expands to the entries behind it.
class StatementsScreen extends ConsumerWidget {
  const StatementsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final found = ref.watch(incomeStatementProvider);

    return Scaffold(
      appBar: AppTopBar(title: strings.statementsTitle, showBack: true),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async => ref.invalidate(incomeStatementProvider),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.md,
              AppSpacing.screenH,
              AppSpacing.xxxl,
            ),
            children: [
              Text(
                strings.statementsIntro,
                style: AppTypography.bodySmall.copyWith(
                  color: finance.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              StatementPeriodSelector(period: found.value?.period),
              const SizedBox(height: AppSpacing.md),

              switch (found) {
                AsyncError(:final error) => ErrorState(
                  title: strings.statementsTitle,
                  message: apiMessage(strings, error),
                  onRetry: () => ref.invalidate(incomeStatementProvider),
                ),
                AsyncData(:final value) => _Overview(report: value),
                _ => const SkeletonList(itemCount: 3),
              },

              const SizedBox(height: AppSpacing.lg),
              SectionHeader(title: strings.statementsTitle),
              const SizedBox(height: AppSpacing.sm),

              HubRow(
                icon: AppIcons.insights,
                tone: AppIconTone.income,
                title: strings.statementsIncomeTile,
                why: strings.statementsIncomeTileBody,
                onTap: () => context.push(Routes.statementsIncome),
              ),
              const SizedBox(height: AppSpacing.sm),
              HubRow(
                icon: AppIcons.netWorth,
                tone: AppIconTone.saving,
                title: strings.statementsPositionTile,
                why: strings.statementsPositionTileBody,
                onTap: () => context.push(Routes.statementsPosition),
              ),
              const SizedBox(height: AppSpacing.sm),
              HubRow(
                icon: AppIcons.history,
                tone: AppIconTone.calm,
                title: strings.statementsComparativeTile,
                why: strings.statementsComparativeTileBody,
                onTap: () => context.push(Routes.statementsComparative),
              ),
              const SizedBox(height: AppSpacing.sm),
              HubRow(
                icon: AppIcons.document,
                tone: AppIconTone.neutral,
                title: strings.statementsSavedTile,
                why: strings.statementsSavedTileBody,
                onTap: () => context.push(Routes.statementsSaved),
              ),

              const SizedBox(height: AppSpacing.md),
              Text(
                strings.stmtExportElsewhere,
                style: AppTypography.caption.copyWith(
                  color: finance.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The totals and the charts (§7).
class _Overview extends ConsumerWidget {
  const _Overview({required this.report});

  final IncomeReport report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final statement = report.first;

    if (statement == null || statement.isEmpty) {
      return EmptyState(
        icon: AppIcons.insights,
        title: strings.stmtNothingRecorded,
        message: strings.statementsIntro,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!report.isReliable) ...[
          const StatementUnreliableBanner(),
          const SizedBox(height: AppSpacing.md),
        ],

        AppCard(
          child: Column(
            children: [
              StatementFigureRow(
                label: strings.stmtTotalIncome,
                amount: statement.totalIncome,
              ),
              StatementFigureRow(
                label: strings.stmtTotalExpenses,
                amount: statement.totalExpenses,
              ),
              StatementFigureRow(
                label: statement.isSurplus
                    ? strings.stmtNetSurplus
                    : strings.stmtNetDeficit,
                amount: statement.net,
                isTotal: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        _SectionChart(
          title: strings.stmtWhereItCame,
          sections: statement.income,
          color: finance.income,
        ),
        const SizedBox(height: AppSpacing.md),
        _SectionChart(
          title: strings.stmtWhereItWent,
          sections: statement.expenses,
          color: finance.expense,
        ),

        if (report.notes.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          StatementNotes(notes: report.notes),
        ],
      ],
    );
  }
}

/// One side of the ledger as bars, with the table every chart ships.
///
/// ## The ratio is the only arithmetic here, and it is layout
///
/// Rule 1's own review heuristic says a Dart file folding over amounts is
/// a bug *unless it is laying out a chart bar*. That is exactly what
/// `ratio` is: a bar length between zero and one, derived from figures
/// the engine summed. No figure shown as a number is computed here —
/// every one of them is a `Money` that arrived finished.
class _SectionChart extends ConsumerWidget {
  const _SectionChart({
    required this.title,
    required this.sections,
    required this.color,
  });

  final String title;
  final List<StatementSection> sections;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    if (sections.isEmpty) return const SizedBox.shrink();

    var widest = 0;
    for (final section in sections) {
      final magnitude = section.total.minorUnits.abs();
      if (magnitude > widest) widest = magnitude;
    }

    // The whole card opens the income statement, rather than a button
    // under it labelled *Income statement* — which is what this was, and
    // which put that sentence on the hub twice: once here and once on
    // the row below. Two controls for one destination is a hub somebody
    // has to read twice.
    return AppCard(
      onTap: () => context.push(Routes.statementsIncome),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppTypography.titleCard),
          const SizedBox(height: AppSpacing.xs),
          Text(
            strings.stmtTrendIntro,
            style: AppTypography.caption.copyWith(
              color: context.finance.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          CategoryBreakdown(
            rows: [
              for (final section in sections)
                CategoryBreakdownRow(
                  category: StatementLabels.section(
                    strings,
                    section.key,
                    fallback: section.label,
                  ),
                  amount: section.total,
                  ratio: widest == 0
                      ? 0
                      : section.total.minorUnits.abs() / widest,
                  color: color,
                ),
            ],
          ),
        ],
      ),
    );
  }
}


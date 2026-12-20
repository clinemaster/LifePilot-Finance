import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/time/clock.dart';
import '../../domain/statement.dart';
import '../../domain/statement_labels.dart';
import '../providers/statement_providers.dart';
import '../widgets/statement_widgets.dart';

/// What was held and owed on one date (§4).
///
/// ## A date, and never a period
///
/// §4 is explicit: *do not calculate asset and liability balances by
/// simply summing transactions inside the selected reporting period.*
/// Every figure here is cumulative — the opening balance, every posting
/// since, every dated valuation — and the screen offers no period control
/// at all, which is what makes the wrong question unaskable rather than
/// merely discouraged.
///
/// ## Sections, not records
///
/// A section's lines are **records** and the server sends them without
/// names, deliberately: the section's own name is what a reader of a
/// statement needs, and a list of balances with no labels under *Land and
/// property* would be worse than the subtotal alone. The records
/// themselves live on the position screens, where they can be opened and
/// corrected.
class PositionStatementScreen extends ConsumerWidget {
  const PositionStatementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final dates = DateLabels.of(context);
    final today = ref.watch(clockProvider)();
    final asOf = ref.watch(statementAsOfProvider);
    final found = ref.watch(positionStatementProvider);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.statementsPositionTile,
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
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.stmtAsAt(
                      dates.full(found.value?.asOf ?? asOf ?? today),
                    ),
                    style: AppTypography.titleCard,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  DateField(
                    label: strings.stmtPickDate,
                    value: asOf == null ? strings.stmtToday : dates.short(asOf),
                    // **Today is the latest date offered.** A position on
                    // a day that has not happened is not a figure the
                    // ledger can answer for, and the server refuses it —
                    // so the picker does not offer it rather than letting
                    // somebody earn a refusal.
                    lastDate: today,
                    onChanged: ref.read(statementAsOfProvider.notifier).on,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),

            switch (found) {
              AsyncError(:final error) => ErrorState(
                title: strings.statementsPositionTile,
                message: apiMessage(strings, error),
                onRetry: () => ref.invalidate(positionStatementProvider),
              ),
              AsyncData(:final value) => _Statement(report: value),
              _ => const SkeletonList(itemCount: 4),
            },
          ],
        ),
      ),
    );
  }
}

class _Statement extends ConsumerWidget {
  const _Statement({required this.report});

  final PositionReport report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final statement = report.first;

    if (statement == null || statement.isEmpty) {
      return Column(
        children: [
          if (report.notes.isNotEmpty) ...[
            StatementNotes(notes: report.notes),
            const SizedBox(height: AppSpacing.md),
          ],
          EmptyState(
            icon: AppIcons.netWorth,
            title: strings.stmtNothingHeld,
            message: strings.statementsPositionTileBody,
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // `balances` can come out false, which is the only reason the
        // server sends it. A ledger that disagrees with itself says so on
        // the screen that reads it, rather than quietly reporting a net
        // worth nobody can rely on.
        if (!statement.balances || !report.isReliable) ...[
          const StatementUnreliableBanner(),
          const SizedBox(height: AppSpacing.md),
        ],

        SectionHeader(title: strings.stmtAssetsHeading),
        const SizedBox(height: AppSpacing.sm),
        AppCard(
          child: Column(
            children: [
              for (final section in statement.assets)
                StatementFigureRow(
                  label: StatementLabels.section(
                    strings,
                    section.key,
                    fallback: section.label,
                  ),
                  amount: section.total,
                ),
              StatementFigureRow(
                label: strings.stmtTotalAssets,
                amount: statement.totalAssets,
                isTotal: true,
              ),
            ],
          ),
        ),

        const SizedBox(height: AppSpacing.lg),
        SectionHeader(title: strings.stmtLiabilitiesHeading),
        const SizedBox(height: AppSpacing.sm),
        AppCard(
          child: Column(
            children: [
              for (final section in statement.liabilities)
                StatementFigureRow(
                  label: StatementLabels.section(
                    strings,
                    section.key,
                    fallback: section.label,
                  ),
                  amount: section.total,
                ),
              StatementFigureRow(
                label: strings.stmtTotalLiabilities,
                amount: statement.totalLiabilities,
                isTotal: true,
              ),
            ],
          ),
        ),

        const SizedBox(height: AppSpacing.lg),
        AppCard(
          child: StatementFigureRow(
            label: strings.stmtNetWorth,
            amount: statement.netWorth,
            isTotal: true,
          ),
        ),

        if (report.notes.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          StatementNotes(notes: report.notes),
        ],

        const SizedBox(height: AppSpacing.lg),
        AppButton.secondary(
          label: strings.stmtSaveCopy,
          icon: AppIcons.check,
          onPressed: () => _keep(context, ref),
        ),
      ],
    );
  }

  Future<void> _keep(BuildContext context, WidgetRef ref) async {
    final made = await ref
        .read(statementFilingProvider.notifier)
        .keep(kind: 'position');

    if (!context.mounted) return;
    if (made == null) {
      AppSnackbar.error(
        context,
        apiMessageIn(context, ref.read(statementFilingProvider).error),
      );
      return;
    }
    AppSnackbar.success(context, context.strings.stmtKept);
  }
}

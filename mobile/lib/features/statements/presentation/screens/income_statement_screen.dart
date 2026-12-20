import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/l10n/category_labels.dart';
import '../../domain/statement.dart';
import '../providers/statement_providers.dart';
import '../widgets/statement_widgets.dart';

/// What was earned and spent over a period (§3).
///
/// ## The three exclusions are not on this screen
///
/// §3 asks that internal transfers, loan proceeds and loan principal
/// repayments be left out of income and expense totals, and nothing here
/// filters anything: the figures are built from the **income and expense
/// ledger accounts**, and a transfer moves between two assets, a loan
/// between an asset and a liability, and a principal repayment reduces a
/// liability. None of them can reach a line on this page.
///
/// Only the **interest** part of a repayment does, which is the same
/// sentence §3 asks for, and it appears under Obligations.
class IncomeStatementScreen extends ConsumerWidget {
  const IncomeStatementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final request = ref.watch(statementRequestProvider);
    final found = ref.watch(incomeStatementProvider);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.statementsIncomeTile,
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
                  title: strings.statementsIncomeTile,
                  message: apiMessage(strings, error),
                  onRetry: () => ref.invalidate(incomeStatementProvider),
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

  final IncomeReport report;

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
            icon: AppIcons.insights,
            // A period in which nothing happened is a **statement that
            // says nothing happened**, not an error and not a page of
            // zeros: §10 forbids inventing figures, and printing every
            // category at nil would invent the shape of a year somebody
            // did not have.
            title: strings.stmtNothingRecorded,
            message: strings.statementsIncomeTileBody,
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!report.isReliable) ...[
          const StatementUnreliableBanner(),
          const SizedBox(height: AppSpacing.md),
        ],

        SectionHeader(title: strings.stmtIncomeHeading),
        const SizedBox(height: AppSpacing.sm),
        for (final section in statement.income) ...[
          StatementSectionCard(
            section: section,
            labelFor: (line) => _categoryLabel(strings, line),
            onLineTapped: (line) => _openEntries(context, line),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        AppCard(
          child: StatementFigureRow(
            label: strings.stmtTotalIncome,
            amount: statement.totalIncome,
            isTotal: true,
          ),
        ),

        const SizedBox(height: AppSpacing.lg),
        SectionHeader(title: strings.stmtExpensesHeading),
        const SizedBox(height: AppSpacing.sm),
        for (final section in statement.expenses) ...[
          StatementSectionCard(
            section: section,
            labelFor: (line) => _categoryLabel(strings, line),
            onLineTapped: (line) => _openEntries(context, line),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        AppCard(
          child: StatementFigureRow(
            label: strings.stmtTotalExpenses,
            amount: statement.totalExpenses,
            isTotal: true,
          ),
        ),

        const SizedBox(height: AppSpacing.lg),
        AppCard(
          child: StatementFigureRow(
            label: statement.isSurplus
                ? strings.stmtNetSurplus
                : strings.stmtNetDeficit,
            amount: statement.net,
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

  /// A category's name.
  ///
  /// `CategoryLabels` is the app's own catalogue over the taxonomy both
  /// sides share, and the server's label is its fallback — so a category
  /// a newer server knows still reads as words rather than as a key.
  /// Nothing new is written here: this is the same call the picker and
  /// the transaction list already make.
  String _categoryLabel(AppStrings strings, StatementLine line) =>
      CategoryLabels.of(strings, line.key, fallback: line.label);

  /// §3's drill-through: the entries behind one category.
  Future<void> _openEntries(BuildContext context, StatementLine line) =>
      AppBottomSheet.show<void>(
        context,
        title: _categoryLabel(context.strings, line),
        child: _Entries(line: line),
      );

  Future<void> _keep(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;
    final made = await ref
        .read(statementFilingProvider.notifier)
        .keep(kind: 'income');

    if (!context.mounted) return;
    if (made == null) {
      AppSnackbar.error(
        context,
        apiMessageIn(context, ref.read(statementFilingProvider).error),
      );
      return;
    }
    AppSnackbar.success(context, strings.stmtKept);
  }
}

/// The postings behind one statement line.
///
/// Each carries the reference its entry holds — `transaction:42` — so a
/// reader can go from a category total to the row that made it, which is
/// the whole of §3's *inspect the underlying transactions*.
class _Entries extends ConsumerWidget {
  const _Entries({required this.line});

  final StatementLine line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final dates = DateLabels.of(context);
    final found = ref.watch(statementPostingsProvider(line.ledgerAccountId));

    return switch (found) {
      AsyncError(:final error) => ErrorState(
        title: strings.stmtEntriesTitle,
        message: apiMessage(strings, error),
        onRetry: () =>
            ref.invalidate(statementPostingsProvider(line.ledgerAccountId)),
      ),
      AsyncData(:final value) when value.isEmpty => EmptyState(
        icon: AppIcons.transactions,
        title: strings.stmtEntriesNone,
        message: strings.statementsIncomeTileBody,
      ),
      AsyncData(:final value) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final posting in value)
            StatementFigureRow(
              label: posting.memo.isEmpty
                  ? dates.full(posting.entryDate)
                  : posting.memo,
              amount: posting.amount,
              caption: dates.short(posting.entryDate),
              onTap: posting.transactionId == null
                  ? null
                  : () => context.push(
                      Routes.transactionEdit(posting.transactionId!),
                    ),
              tapHint: strings.stmtOpenTransaction,
              trailing: posting.transactionId == null
                  ? null
                  : Icon(
                      AppIcons.chevronRight,
                      size: AppIconSize.sm,
                      color: finance.textSecondary,
                    ),
            ),
        ],
      ),
      _ => const LoadingState(),
    };
  }
}

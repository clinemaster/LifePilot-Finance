import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../domain/statement.dart';
import '../../domain/statement_labels.dart';
import '../providers/statement_providers.dart';

/// Statements somebody issued and kept (§9).
///
/// ## There is nothing here that can edit one
///
/// §9 exists to stop an issued report changing, so the list offers
/// exactly two verbs: open one, and remove the copy. Removing a copy
/// changes no figure anywhere — the ledger is untouched — which is why it
/// is allowed where editing is not.
class SavedStatementsScreen extends ConsumerWidget {
  const SavedStatementsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final found = ref.watch(savedStatementsProvider);

    return Scaffold(
      appBar: AppTopBar(title: strings.statementsSavedTile, showBack: true),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async => ref.invalidate(savedStatementsProvider),
          child: switch (found) {
            AsyncError(:final error) => ErrorState(
              title: strings.statementsSavedTile,
              message: apiMessage(strings, error),
              onRetry: () => ref.invalidate(savedStatementsProvider),
            ),
            AsyncData(:final value) when value.isEmpty => EmptyState(
              icon: AppIcons.document,
              title: strings.stmtSavedNoneTitle,
              message: strings.stmtSavedNoneBody,
            ),
            AsyncData(:final value) => ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenH,
                AppSpacing.md,
                AppSpacing.screenH,
                AppSpacing.xxxl,
              ),
              children: [
                for (final one in value) ...[
                  _SavedRow(statement: one),
                  const SizedBox(height: AppSpacing.sm),
                ],
              ],
            ),
            _ => const LoadingState(),
          },
        ),
      ),
    );
  }
}

class _SavedRow extends ConsumerWidget {
  const _SavedRow({required this.statement});

  final SavedStatement statement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final dates = DateLabels.of(context);

    final covers = statement.isPosition
        ? strings.stmtAsAt(dates.short(statement.asOf ?? statement.generatedAt))
        : '${dates.short(statement.periodStart ?? statement.generatedAt)} – '
              '${dates.short(statement.periodEnd ?? statement.generatedAt)}';

    return AppCard(
      onTap: () => context.push(Routes.statementsSavedDetail(statement.id)),
      child: Row(
        children: [
          AppIconBadge(
            icon: statement.isPosition ? AppIcons.netWorth : AppIcons.insights,
            tone: statement.isPosition
                ? AppIconTone.saving
                : AppIconTone.income,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  statement.title.isNotEmpty
                      ? statement.title
                      : (statement.isPosition
                            ? strings.statementsPositionTile
                            : strings.statementsIncomeTile),
                  style: AppTypography.titleCard,
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  covers,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
                Text(
                  strings.stmtIssuedOn(dates.short(statement.generatedAt)),
                  style: AppTypography.caption.copyWith(
                    color: finance.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            AppIcons.chevronRight,
            size: AppIconSize.sm,
            color: finance.textSecondary,
          ),
        ],
      ),
    );
  }
}

/// A kept copy beside what the same parameters say now (§9).
///
/// ## This screen is the whole of §9
///
/// It shows the figures **as issued**, the figures **as they read now**,
/// and says plainly when the two disagree. A correction posted after the
/// fact is the ordinary reason they would — a reversal is dated at the
/// *original* entry's date, so putting a March mistake right in July
/// genuinely changes what a March statement says. Nothing is frozen and
/// nothing is hidden, which is the only honest way to meet *do not allow
/// later financial activity to silently change an already issued report*:
/// the change is allowed and it is never silent.
class SavedStatementScreen extends ConsumerWidget {
  const SavedStatementScreen({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final found = ref.watch(restatedStatementProvider(id));

    return Scaffold(
      appBar: AppTopBar(title: strings.statementsSavedTile, showBack: true),
      body: SafeArea(
        child: switch (found) {
          AsyncError(:final error) => ErrorState(
            title: strings.statementsSavedTile,
            message: apiMessage(strings, error),
            onRetry: () => ref.invalidate(restatedStatementProvider(id)),
          ),
          AsyncData(:final value) => _Restated(restated: value),
          _ => const LoadingState(),
        },
      ),
    );
  }
}

class _Restated extends ConsumerWidget {
  const _Restated({required this.restated});

  final RestatedStatement restated;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final dates = DateLabels.of(context);
    final saved = restated.saved;

    final covers = saved.isPosition
        ? strings.stmtAsAt(dates.full(saved.asOf ?? saved.generatedAt))
        : '${dates.short(saved.periodStart ?? saved.generatedAt)} – '
              '${dates.short(saved.periodEnd ?? saved.generatedAt)}';

    return ListView(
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
                saved.title.isNotEmpty
                    ? saved.title
                    : (saved.isPosition
                          ? strings.statementsPositionTile
                          : strings.statementsIncomeTile),
                style: AppTypography.titleCard,
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                covers,
                style: AppTypography.bodySmall.copyWith(
                  color: finance.textSecondary,
                ),
              ),
              Text(
                strings.stmtIssuedOn(dates.full(saved.generatedAt)),
                style: AppTypography.caption.copyWith(
                  color: finance.textTertiary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        AppCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                restated.differs ? AppIcons.warning : AppIcons.check,
                size: AppIconSize.md,
                color: restated.differs
                    ? finance.warningText
                    : finance.successText,
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  restated.differs
                      ? strings.stmtOvertaken
                      : strings.stmtStillTrue,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        for (final currency in restated.issued.keys) ...[
          SectionHeader(title: currency),
          const SizedBox(height: AppSpacing.sm),
          AppCard(
            child: Column(
              children: [
                Row(
                  children: [
                    const Expanded(child: SizedBox.shrink()),
                    Expanded(
                      child: Text(
                        strings.stmtAsIssued,
                        textAlign: TextAlign.right,
                        style: AppTypography.caption.copyWith(
                          color: finance.textSecondary,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        strings.stmtReadsNow,
                        textAlign: TextAlign.right,
                        style: AppTypography.caption.copyWith(
                          color: finance.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const AppDivider(),
                for (final figure in restated.issued[currency]!.entries)
                  _FigurePair(
                    label: StatementLabels.figure(strings, figure.key),
                    issued: figure.value,
                    current: restated.current[currency]?[figure.key],
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],

        AppButton.secondary(
          label: strings.stmtForget,
          icon: AppIcons.delete,
          onPressed: () => _forget(context, ref),
        ),
      ],
    );
  }

  Future<void> _forget(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;
    final sure = await AppDialog.confirm(
      context,
      title: strings.stmtForget,
      message: strings.stmtSavedNoneBody,
      confirmLabel: strings.stmtForget,
      isDestructive: true,
    );
    if (sure != true || !context.mounted) return;

    final done = await ref
        .read(statementFilingProvider.notifier)
        .forget(restated.saved.id);

    if (!context.mounted) return;
    if (!done) {
      AppSnackbar.error(
        context,
        apiMessageIn(context, ref.read(statementFilingProvider).error),
      );
      return;
    }

    AppSnackbar.success(context, strings.stmtForgotten);
    if (context.mounted) context.pop();
  }
}

/// One figure as it was issued, beside what it says now.
///
/// The two are shown **side by side and both at full precision**, because
/// the question a reader has is *what changed and by how much* — and a
/// screen that showed only the difference would be asking them to take
/// the arithmetic on trust.
class _FigurePair extends StatelessWidget {
  const _FigurePair({
    required this.label,
    required this.issued,
    required this.current,
  });

  final String label;
  final int issued;

  /// Null where this build is reading a figure the server no longer
  /// sends for this kind of statement — a saved copy from an older or
  /// newer build. Shown as absent rather than as zero: §10's rule that
  /// missing information is never silently assumed to be nil.
  final int? current;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final changed = current != null && current != issued;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          Expanded(child: Text(label, style: AppTypography.bodyMedium)),
          Expanded(
            child: MoneyText.cents(
              issued,
              size: MoneySize.small,
              colorBySign: false,
              alignment: Alignment.centerRight,
            ),
          ),
          Expanded(
            child: current == null
                ? Text(
                    '—',
                    textAlign: TextAlign.right,
                    style: AppTypography.bodySmall.copyWith(
                      color: finance.textTertiary,
                    ),
                  )
                : MoneyText.cents(
                    current!,
                    size: MoneySize.small,
                    colorBySign: false,
                    color: changed ? finance.warningText : null,
                    alignment: Alignment.centerRight,
                  ),
          ),
        ],
      ),
    );
  }
}

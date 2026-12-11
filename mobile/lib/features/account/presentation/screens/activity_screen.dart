import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/event_labels.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/time/clock.dart';
import '../../domain/activity.dart';
import '../providers/account_providers.dart';

/// What has happened to this account.
///
/// Phase 2 Stage 31. The audit trail has been written to since Phase 1B
/// step 7, and `GET /account/activity/` has served it since Stage 13 with
/// the question it exists for written into its own documentation — *"who
/// opened my shared passport?"* Nothing in the app read it, so the answer
/// was reachable only by requesting a copy of every byte the account
/// holds, waiting for a job, and opening a JSON file.
///
/// ## One list, no filters
///
/// Fifty entries, newest first, and nothing to configure. A filter would
/// be a way to not see something, and this is the screen where **not
/// seeing something** is the failure: the row that matters is the one the
/// owner does not recognise. The two kinds that carry an address — a
/// share link being opened and a sign-in being refused — are marked, so
/// they stand out from the forty-eight rows that are the owner's own
/// doing.
class ActivityScreen extends ConsumerWidget {
  const ActivityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final history = ref.watch(accountActivityProvider);

    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      appBar: AppTopBar(
        title: strings.activityTitle,
        showBack: true,
        backgroundColor: Colors.transparent,
      ),
      body: AppBackdrop(
        child: SafeArea(
          child: switch (history) {
            AsyncLoading() => Center(
              child: LoadingState(message: strings.stateLoading),
            ),
            AsyncError(:final error) => ListView(
              padding: const EdgeInsets.all(AppSpacing.screenH),
              children: [
                const SizedBox(height: AppSpacing.xxl),
                ErrorState(
                  title: strings.activityFailed,
                  // The failure's own sentence, through the one
                  // place that words an API failure.
                  message: apiMessage(strings, error),
                  onRetry: () => ref.invalidate(accountActivityProvider),
                ),
              ],
            ),
            AsyncValue(:final value?) when value.isEmpty => ListView(
              padding: const EdgeInsets.all(AppSpacing.screenH),
              children: [
                const SizedBox(height: AppSpacing.xxl),
                EmptyState(
                  icon: AppIcons.history,
                  title: strings.activityEmptyTitle,
                  message: strings.activityEmptyBody,
                ),
              ],
            ),
            AsyncValue(:final value?) => _History(rows: value),
          },
        ),
      ),
    );
  }
}

class _History extends ConsumerWidget {
  const _History({required this.rows});

  final List<AccountEvent> rows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final today = ref.watch(clockProvider)();
    final refused = rows.where((row) => row.isRefusal).length;

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.lg,
        AppSpacing.screenH,
        AppSpacing.xxl,
      ),
      itemCount: rows.length + 1,
      separatorBuilder: (context, index) => const AppDivider(),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.activityWhy,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
                // Said once, above the list, rather than on every refused
                // row: the sentence explains what the event means and a
                // reader needs it the first time, not eleven times.
                if (refused > 0) ...[
                  const SizedBox(height: AppSpacing.md),
                  StatusIndicator(
                    label: strings.activityRefusedWhy,
                    tone: StatusTone.warning,
                  ),
                ],
              ],
            ),
          );
        }

        return _Row(event: rows[index - 1], today: today);
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.event, required this.today});

  final AccountEvent event;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final dates = DateLabels.of(context);

    final tone = event.isRefusal
        ? finance.warningText
        : event.isReveal
        ? finance.warningText
        : finance.textTertiary;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            switch (event) {
              AccountEvent(isRefusal: true) => AppIcons.warning,
              AccountEvent(isShare: true) => AppIcons.link,
              AccountEvent(isReveal: true) => AppIcons.visible,
              _ => AppIcons.history,
            },
            size: AppIconSize.sm,
            color: tone,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  // The reader's language, written from the event rather
                  // than taken from the server's English label.
                  EventLabels.of(strings, event.event, fallback: event.label),
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
                if (event.sourceAddress.isNotEmpty)
                  Text(
                    strings.activityFrom(event.sourceAddress),
                    style: AppTypography.caption.copyWith(color: tone),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Text(
            dates.rowLabel(event.at, today),
            textAlign: TextAlign.end,
            style: AppTypography.caption.copyWith(
              color: finance.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

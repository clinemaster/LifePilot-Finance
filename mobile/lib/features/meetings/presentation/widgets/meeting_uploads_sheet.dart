import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../providers/meeting_uploads.dart';

/// Meetings this phone is holding, and what is happening to them.
///
/// Release 2 Phase P, §7: *show sync status.* Two things, in one place —
/// a row on the meetings screen saying how many are waiting, and this
/// sheet saying what each one is doing and offering the two decisions only
/// the owner can make.
///
/// ## The two offers, and why only two
///
/// **Try now** shortens the wait; the queue is already going to try. It
/// exists because a backoff of five minutes looks like nothing happening,
/// and somebody who has just walked into coverage knows something the app
/// does not.
///
/// **Delete the recording** is the only path in this product that removes
/// audio the server has not confirmed, which is why it asks first and
/// says what cannot be undone. §7 forbids the app making that decision;
/// it does not forbid the owner making it, and a queue with no way out is
/// a phone that fills up.
///
/// There is deliberately no *pause* and no *send over mobile data only*.
/// Both would be settings about a queue, and the thing being queued is
/// usually one meeting that finishes in a minute.
Future<void> showWaitingMeetings(BuildContext context) =>
    AppBottomSheet.show<void>(
      context,
      title: context.strings.meetWaitingTitle,
      child: const _WaitingSheet(),
    );

/// The row that says some are waiting, for the top of the meetings list.
///
/// Draws nothing at all when nothing is waiting — not an empty state, not
/// a *0 waiting* line: a queue is a thing somebody should only ever hear
/// about when it has something in it.
class WaitingMeetingsRow extends ConsumerWidget {
  const WaitingMeetingsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting = ref.watch(meetingsAwaitingUploadProvider);
    if (waiting == 0) return const SizedBox.shrink();

    final strings = context.strings;
    final finance = context.finance;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.sm,
        AppSpacing.screenH,
        0,
      ),
      child: AppCard(
        onTap: () => showWaitingMeetings(context),
        background: finance.surfaceMuted,
        showShadow: false,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            Icon(AppIcons.upload, size: 18, color: finance.textSecondary),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Text(
                strings.meetWaitingCount(waiting),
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

class _WaitingSheet extends ConsumerWidget {
  const _WaitingSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final waiting = [
      for (final one in ref.watch(meetingUploadsProvider))
        if (one.isPending) one,
    ];

    if (waiting.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Text(
          strings.meetWaitingWhy,
          style: AppTypography.bodySmall.copyWith(
            color: finance.textSecondary,
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          child: Text(
            strings.meetWaitingWhy,
            style: AppTypography.caption.copyWith(color: finance.textTertiary),
          ),
        ),
        Flexible(
          child: ListView.separated(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            itemCount: waiting.length,
            separatorBuilder: (_, _) =>
                const SizedBox(height: AppSpacing.md),
            itemBuilder: (context, at) => _WaitingTile(upload: waiting[at]),
          ),
        ),
      ],
    );
  }
}

class _WaitingTile extends ConsumerWidget {
  const _WaitingTile({required this.upload});

  final PendingUpload upload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;

    final what = switch (upload.state) {
      UploadState.sending => strings.meetWaitingSending,
      UploadState.failed =>
        upload.error ?? strings.meetWaitingFailed,
      _ => strings.meetWaitingQueued,
    };

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            upload.title.trim().isEmpty
                ? strings.meetWaitingUntitled
                : upload.title,
            style: AppTypography.bodyMedium.copyWith(
              color: finance.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            what,
            style: AppTypography.caption.copyWith(
              color: upload.state == UploadState.failed
                  ? finance.expenseText
                  : finance.textSecondary,
            ),
          ),
          if (upload.attempts > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              strings.meetWaitingAttempts(upload.attempts),
              style: AppTypography.caption.copyWith(
                color: finance.textTertiary,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: strings.meetWaitingRetry,
                  variant: AppButtonVariant.secondary,
                  size: AppButtonSize.small,
                  // Nothing to shorten while it is in flight.
                  onPressed: upload.state == UploadState.sending
                      ? null
                      : () => ref
                            .read(meetingUploadsProvider.notifier)
                            .retry(upload.localId),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppButton(
                  label: strings.meetWaitingDelete,
                  variant: AppButtonVariant.text,
                  size: AppButtonSize.small,
                  onPressed: () => _abandon(context, ref),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _abandon(BuildContext context, WidgetRef ref) async {
    final sure = await AppDialog.confirm(
      context,
      title: context.strings.meetWaitingDelete,
      message: context.strings.meetWaitingDeleteSure,
      confirmLabel: context.strings.meetWaitingDelete,
      isDestructive: true,
    );
    if (sure != true) return;

    await ref.read(meetingUploadsProvider.notifier).abandon(upload.localId);
  }
}

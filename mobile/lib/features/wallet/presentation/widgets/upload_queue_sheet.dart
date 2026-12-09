import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../providers/upload_queue.dart';
import 'wallet_widgets.dart';

/// What is still going up, and what went wrong with what did not.
///
/// A sheet rather than a screen: it is a status, not a destination, and
/// somebody checking on a scan wants to go back to what they were doing.
///
/// The note at the bottom is load-bearing honesty. The queue keeps the
/// *record* of an interrupted upload but not the image — `QueuedUpload`
/// explains the trade — so the person has to know that closing the app
/// before a scan goes means taking it again.
abstract final class UploadQueueSheet {
  const UploadQueueSheet._();

  static Future<void> show(BuildContext context) => AppBottomSheet.show<void>(
    context,
    title: context.strings.walletUploadsTitle,
    child: const _Queue(),
  );
}

class _Queue extends ConsumerWidget {
  const _Queue();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final uploads = ref.watch(uploadQueueProvider);
    final queue = ref.read(uploadQueueProvider.notifier);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (uploads.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
              child: Text(
                strings.walletUploadNothingWaiting,
                style: AppTypography.bodySmall.copyWith(
                  color: finance.textSecondary,
                ),
              ),
            )
          else
            for (final upload in uploads)
              UploadTile(
                upload: upload,
                onRetry: () => queue.retry(upload.id),
                onDiscard: () => queue.remove(upload.id),
              ),

          const SizedBox(height: AppSpacing.md),
          Text(
            strings.walletUploadKeptNote,
            style: AppTypography.caption.copyWith(color: finance.textTertiary),
          ),

          if (uploads.any((upload) => upload.state.isFinished)) ...[
            const SizedBox(height: AppSpacing.md),
            AppButton.text(
              label: strings.walletUploadClearFinished,
              onPressed: queue.clearFinished,
            ),
          ],
        ],
      ),
    );
  }
}

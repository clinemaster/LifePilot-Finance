import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../domain/document.dart';
import '../../domain/document_file.dart';
import '../../domain/document_picker.dart';
import '../providers/upload_queue.dart';
import '../providers/wallet_providers.dart';

/// Where a scan comes from: the camera, the gallery, or a file.
///
/// ## Why a sheet and not a screen
///
/// Everything that needs a full screen here is already somebody else's: the
/// camera has its own viewfinder with its own confirm step, and the file
/// browser has its own browser. A screen of ours in between would be a
/// screen whose only content is three buttons.
///
/// ## Nothing is captured secretly and nothing is captured early
///
/// The camera opens when one of these is tapped and not before — no
/// permission is asked at launch, and a person who backs out leaves no
/// trace. The bytes go straight into the upload queue, which is where the
/// sending, the retrying and the telling-somebody live.
abstract final class CaptureSheet {
  const CaptureSheet._();

  /// Offers the three sources, and queues whatever comes back.
  ///
  /// Returns true when something was queued, so a caller can say so.
  static Future<bool> show(BuildContext context, {required Document document}) async {
    // Which face **before** which source, so the camera opens knowing what
    // it is being pointed at. Asking afterwards works too and is worse: the
    // photograph is already taken, the person has moved on, and the answer
    // becomes a form to fill in rather than part of taking it.
    //
    // Asked only where the server says the question has an answer — a
    // certificate has pages, not faces — and `document.asksForSides` is the
    // server's answer rather than a list in Dart.
    final side = document.asksForSides
        ? await _askSide(context, document)
        : ScanSide.unstated;
    if (side == null || !context.mounted) return false;

    final chosen = await AppBottomSheet.show<DocumentSource>(
      context,
      title: context.strings.walletAddScan,
      child: const _Sources(),
    );
    if (chosen == null || !context.mounted) return false;

    return _capture(context, source: chosen, document: document, side: side);
  }

  /// *Front or back?* — null when somebody closed the sheet instead.
  ///
  /// The face this document is **missing** comes first and says so, because
  /// that is what somebody adding a second scan of an ID almost always came
  /// to do. It is an order and a hint, never a restriction: nothing stops a
  /// second photograph of the front, which is a thing people do when the
  /// first one was blurred.
  static Future<ScanSide?> _askSide(
    BuildContext context,
    Document document,
  ) async {
    final missing = document.missingSides;
    final order = [
      ...ScanSide.offered.where(missing.contains),
      ...ScanSide.offered.where((side) => !missing.contains(side)),
    ];

    return AppBottomSheet.show<ScanSide>(
      context,
      title: context.strings.walletWhichSide,
      child: _Sides(order: order, missing: missing),
    );
  }

  static Future<bool> _capture(
    BuildContext context, {
    required DocumentSource source,
    required Document document,
    ScanSide side = ScanSide.unstated,
  }) async {
    final container = ProviderScope.containerOf(context);
    final strings = context.strings;

    try {
      final picked = await container.read(documentPickerProvider).pick(source);

      // Backed out. Said once, quietly, because it is not a failure — and
      // said at all because a camera that closes with no result otherwise
      // looks like a crash.
      if (picked == null) {
        if (context.mounted) AppSnackbar.info(context, strings.walletCaptureCancelled);
        return false;
      }

      container
          .read(uploadQueueProvider.notifier)
          .add(
            picked,
            documentId: document.id,
            documentTitle: document.title,
            side: side,
          );

      return true;
    } on PickFailed catch (failure) {
      if (context.mounted) {
        AppSnackbar.error(context, _explain(strings, failure.blocker));
      }
      return false;
    }
  }

  /// What a refusal means, and what the person can do about it.
  ///
  /// Each blocker gets its own sentence. A single "could not open the
  /// camera" would send somebody to a settings page when the problem was a
  /// file their cloud provider had not downloaded.
  static String _explain(AppStrings strings, PickBlocker blocker) =>
      switch (blocker) {
        PickBlocker.permissionDenied ||
        PickBlocker.permissionPermanentlyDenied => strings.walletCaptureBlocked,
        PickBlocker.noCamera => strings.walletCaptureNoCamera,
        PickBlocker.unreadable => strings.walletCaptureUnreadable,
        PickBlocker.unknown => strings.walletCaptureFailed,
      };
}

/// The two faces, the missing one first and labelled as missing.
class _Sides extends StatelessWidget {
  const _Sides({required this.order, required this.missing});

  final List<ScanSide> order;
  final List<ScanSide> missing;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    return Padding(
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
          for (final side in order) ...[
            if (side != order.first) const AppDivider(),
            _Side(
              side: side,
              label: side.label(strings),
              note: missing.contains(side) ? strings.walletScanNotUploaded : null,
            ),
          ],
        ],
      ),
    );
  }
}

class _Side extends StatelessWidget {
  const _Side({required this.side, required this.label, this.note});

  final ScanSide side;
  final String label;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return InkWell(
      onTap: () => Navigator.of(context).pop(side),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Row(
          children: [
            Icon(
              AppIcons.documentScan,
              size: AppIconSize.md,
              color: finance.textSecondary,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: AppTypography.bodyMedium),
                  if (note != null) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      note!,
                      style: AppTypography.caption.copyWith(
                        color: finance.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Icon(
              AppIcons.chevronRight,
              size: AppIconSize.sm,
              color: finance.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

class _Sources extends StatelessWidget {
  const _Sources();

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    return Padding(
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
          _Source(
            icon: AppIcons.camera,
            label: DocumentSource.camera.label(strings),
            source: DocumentSource.camera,
          ),
          const AppDivider(),
          _Source(
            icon: AppIcons.gallery,
            label: DocumentSource.gallery.label(strings),
            source: DocumentSource.gallery,
          ),
          const AppDivider(),
          _Source(
            icon: AppIcons.file,
            label: DocumentSource.files.label(strings),
            source: DocumentSource.files,
          ),
        ],
      ),
    );
  }
}

class _Source extends StatelessWidget {
  const _Source({
    required this.icon,
    required this.label,
    required this.source,
  });

  final IconData icon;
  final String label;
  final DocumentSource source;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return InkWell(
      onTap: () => Navigator.of(context).pop(source),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Row(
          children: [
            Icon(icon, size: AppIconSize.md, color: finance.textSecondary),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                label,
                style: AppTypography.bodyMedium.copyWith(
                  color: finance.textPrimary,
                ),
              ),
            ),
            Icon(
              AppIcons.chevronRight,
              size: AppIconSize.sm,
              color: finance.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

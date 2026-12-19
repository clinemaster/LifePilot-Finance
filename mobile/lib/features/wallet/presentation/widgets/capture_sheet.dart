import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../domain/document.dart';
import '../../domain/document_picker.dart';
import '../providers/upload_queue.dart';
import '../providers/wallet_providers.dart';

/// Where a scan comes from: the scanner, the camera, the gallery, or a file.
///
/// ## Why a sheet and not a screen
///
/// Everything that needs a full screen here is already somebody else's: the
/// scanner has its own viewfinder with its own review step, the camera has
/// its own confirm, and the file browser has its own browser. A screen of
/// ours in between would be a screen whose only content is four buttons.
///
/// ## Nothing is captured secretly and nothing is captured early
///
/// The camera opens when one of these is tapped and not before — no
/// permission is asked at launch, and a person who backs out leaves no
/// trace. The bytes go straight into the upload queue, which is where the
/// sending, the retrying and the telling-somebody live.
///
/// ## The scanner is first, and it can return several pages
///
/// [DocumentSource] answers "where did one file come from"; the scanner is a
/// session that finds the edges of a card, rectifies it and comes back with
/// pages, so it is a row of its own rather than a fourth source. On this
/// sheet it queues every page it hands back, in order, against the document
/// already on screen — which is what *scan the back of my licence* means
/// from a document that exists.
///
/// A phone whose scanner module is not installed says so and leaves the
/// three sources where they are, because they still work.
abstract final class CaptureSheet {
  const CaptureSheet._();

  /// Offers the sources, and queues whatever comes back.
  ///
  /// Returns true when something was queued, so a caller can say so.
  static Future<bool> show(BuildContext context, {required Document document}) async {
    final chosen = await AppBottomSheet.show<_Choice>(
      context,
      title: context.strings.walletAddScan,
      child: const _Sources(),
    );
    if (chosen == null || !context.mounted) return false;

    return chosen.source == null
        ? _scan(context, document: document)
        : _capture(context, source: chosen.source!, document: document);
  }

  /// Offers the three sources and hands back one file, queueing nothing.
  ///
  /// For the scan flow, which collects pages of its own before any document
  /// exists to attach them to. The scanner is deliberately **not** on this
  /// sheet: a screen asking for one file has its own scan button, and two
  /// routes to the same session would be two places to count pages.
  static Future<PickedDocument?> pickOne(BuildContext context) async {
    final chosen = await AppBottomSheet.show<_Choice>(
      context,
      title: context.strings.walletAddScan,
      child: const _Sources(withScanner: false),
    );
    final source = chosen?.source;
    if (source == null || !context.mounted) return null;

    final container = ProviderScope.containerOf(context);
    final strings = context.strings;

    try {
      final picked = await container.read(documentPickerProvider).pick(source);
      if (picked == null) {
        if (context.mounted) {
          AppSnackbar.info(context, strings.walletCaptureCancelled);
        }
        return null;
      }
      return picked;
    } on PickFailed catch (failure) {
      if (context.mounted) {
        AppSnackbar.error(context, explain(strings, failure.blocker));
      }
      return null;
    }
  }

  /// A scanning session, with every page it produced queued in order.
  static Future<bool> _scan(
    BuildContext context, {
    required Document document,
  }) async {
    final container = ProviderScope.containerOf(context);
    final strings = context.strings;

    final List<PickedDocument> pages;
    try {
      pages = await container
          .read(documentPickerProvider)
          .scan(
            // What the document has room for. The server refuses the
            // eleventh file; asking the scanner for the remaining nine
            // means a person is stopped by a viewfinder rather than by a
            // refusal after the work.
            pageLimit: _roomOn(document),
          );
    } on PickFailed catch (failure) {
      if (context.mounted) {
        AppSnackbar.error(context, explain(strings, failure.blocker));
      }
      return false;
    }

    // Backed out. Said once and quietly, the way a cancelled camera is.
    if (pages.isEmpty) {
      if (context.mounted) {
        AppSnackbar.info(context, strings.walletCaptureCancelled);
      }
      return false;
    }

    final queue = container.read(uploadQueueProvider.notifier);
    for (final page in pages) {
      queue.add(page, documentId: document.id, documentTitle: document.title);
    }
    return true;
  }

  /// How many more pages this document may hold.
  ///
  /// `limits.MAX_FILES_PER_DOCUMENT`, which the app spells in
  /// `ScanController.maxPages` and `tests/test_api_documents.py` holds
  /// equal to the server's.
  static int _roomOn(Document document) {
    final room = 10 - document.fileCount;
    return room < 1 ? 1 : room;
  }

  static Future<bool> _capture(
    BuildContext context, {
    required DocumentSource source,
    required Document document,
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
          );

      return true;
    } on PickFailed catch (failure) {
      if (context.mounted) {
        AppSnackbar.error(context, explain(strings, failure.blocker));
      }
      return false;
    }
  }

  /// What a refusal means, and what the person can do about it.
  ///
  /// Each blocker gets its own sentence. A single "could not open the
  /// camera" would send somebody to a settings page when the problem was a
  /// file their cloud provider had not downloaded.
  ///
  /// Public because the scan flow refuses through the same vocabulary, and
  /// a second copy of this switch is a second set of sentences for one set
  /// of states.
  static String explain(AppStrings strings, PickBlocker blocker) =>
      switch (blocker) {
        PickBlocker.permissionDenied ||
        PickBlocker.permissionPermanentlyDenied => strings.walletCaptureBlocked,
        PickBlocker.noCamera => strings.walletCaptureNoCamera,
        // Not a failure of the camera and not a dead end: the three
        // sources below the scanner all still work, which is what the
        // sentence says.
        PickBlocker.noScanner => strings.walletScanUnavailable,
        PickBlocker.unreadable => strings.walletCaptureUnreadable,
        PickBlocker.unknown => strings.walletCaptureFailed,
      };
}

/// What was tapped. A null [source] is the scanner, which is not one.
class _Choice {
  const _Choice(this.source);

  final DocumentSource? source;
}

class _Sources extends StatelessWidget {
  const _Sources({this.withScanner = true});

  final bool withScanner;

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
          if (withScanner) ...[
            _Source(
              icon: AppIcons.documentScan,
              label: strings.walletScanStart,
              choice: const _Choice(null),
            ),
            const AppDivider(),
          ],
          _Source(
            icon: AppIcons.camera,
            label: DocumentSource.camera.label(strings),
            choice: const _Choice(DocumentSource.camera),
          ),
          const AppDivider(),
          _Source(
            icon: AppIcons.gallery,
            label: DocumentSource.gallery.label(strings),
            choice: const _Choice(DocumentSource.gallery),
          ),
          const AppDivider(),
          _Source(
            icon: AppIcons.file,
            label: DocumentSource.files.label(strings),
            choice: const _Choice(DocumentSource.files),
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
    required this.choice,
  });

  final IconData icon;
  final String label;
  final _Choice choice;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return InkWell(
      onTap: () => Navigator.of(context).pop(choice),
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

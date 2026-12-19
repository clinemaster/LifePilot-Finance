import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/platform/open_link.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../domain/document_file.dart';
import '../providers/wallet_providers.dart';
import '../widgets/wallet_widgets.dart';

/// One scan: the file itself, and whatever was read out of it.
///
/// ## The preview is the page, and tapping it opens the viewer
///
/// It was an icon and the sentence *"The scan opens outside LifePilot. Use
/// Open to get a link to it."* — on the screen whose whole subject is one
/// scan. Since Release 2 Phase H it draws the page, through the same
/// `documentPageBytesProvider` the viewer uses, so the bytes are fetched
/// once and shared between the two screens while both are mounted.
///
/// Bounded in height rather than fitted to the screen, because this screen
/// is about the *text* of the scan and the image is the thing you tap to
/// see properly. `/documents/:id/view` is where zoom, rotation and paging
/// live, and sending somebody there is better than a second copy of them.
///
/// ## Reading the text is a button, never automatic
///
/// OCR is the expensive operation the directive says must stay explicit and
/// controllable. So: nobody reads a document unless asked, the state while
/// it happens is shown rather than hidden behind a spinner, and a failure
/// offers another go — while *unsupported* does not, because asking again
/// would be refused in the same words.
class DocumentFileScreen extends ConsumerStatefulWidget {
  const DocumentFileScreen({
    required this.documentId,
    required this.fileId,
    super.key,
  });

  final String documentId;
  final String fileId;

  @override
  ConsumerState<DocumentFileScreen> createState() => _DocumentFileScreenState();
}

class _DocumentFileScreenState extends ConsumerState<DocumentFileScreen> {
  /// How often this screen asks again while a reading is in flight.
  ///
  /// ## Why it asks at all
  ///
  /// The reading happens in a job the server runs when it gets to it, and
  /// the server has no way to tell a phone that it finished. Without this,
  /// a queued reading would sit on screen saying "queued" until somebody
  /// left and came back — which looks exactly like a feature that does not
  /// work.
  ///
  /// Two and a half seconds, and **only while the state is queued or
  /// running**: a screen that polled regardless would be spending somebody
  /// data on a question already answered.
  static const Duration pollEvery = Duration(seconds: 3);

  Timer? _poll;

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// Keeps asking while something is happening, and stops when it is not.
  void _followAlong(DocumentFile? file) {
    final working = file?.ocrState.isWorking ?? false;

    if (!working) {
      _poll?.cancel();
      _poll = null;
      return;
    }
    if (_poll != null) return;

    _poll = Timer.periodic(pollEvery, (_) {
      if (!mounted) return;
      ref.invalidate(documentFilesProvider(widget.documentId));
    });
  }

  String get documentId => widget.documentId;

  String get fileId => widget.fileId;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final files = ref.watch(documentFilesProvider(documentId));

    final file = switch (files) {
      AsyncData(:final value) => value.where((f) => f.id == fileId).firstOrNull,
      _ => null,
    };

    _followAlong(file);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.walletFilesTitle,
        showBack: true,
        actions: [
          if (file != null) ...[
            AppIconButton(
              icon: AppIcons.visible,
              tooltip: strings.walletViewOpen,
              onPressed: () => context.push(
                Routes.documentView(documentId, fileId: fileId),
              ),
            ),
            AppIconButton(
              icon: AppIcons.download,
              tooltip: strings.walletOpenFile,
              onPressed: () => _open(context, ref),
            ),
            AppIconButton(
              icon: AppIcons.delete,
              tooltip: strings.walletRemoveFile,
              onPressed: () => _remove(context, ref),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
        ],
      ),
      body: SafeArea(
        child: switch (files) {
          AsyncError(:final error) => ErrorState(
            message: apiMessage(strings, error),
            onRetry: () => ref.invalidate(documentFilesProvider(documentId)),
          ),
          AsyncData() when file == null => Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.screenH),
              child: EmptyState(
                icon: AppIcons.document,
                title: strings.walletGoneTitle,
                message: strings.walletGoneBody,
              ),
            ),
          ),
          AsyncData() => ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.md,
              AppSpacing.screenH,
              AppSpacing.xxxl,
            ),
            children: [
              _Preview(documentId: documentId, file: file!),
              const SizedBox(height: AppSpacing.sectionGap),
              _Reading(documentId: documentId, file: file),
            ],
          ),
          _ => const LoadingState(),
        },
      ),
    );
  }

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    try {
      final url = await ref
          .read(walletActionsProvider)
          .downloadUrl(documentId, fileId);
      if (!context.mounted) return;

      // **Opened** since Stage 21, and copied only if nothing on the
      // phone can open it. The comment that stood here said *"opening a
      // URL needs a plugin this app does not carry yet"*, which was true
      // and is the condition that has now been met — the same shape as
      // R50's "the day a provider reports one".
      //
      // The clipboard path is kept as the fallback it always should have
      // been: `openLink` says which happened.
      await openLink(context, ref, url);
    } on Object catch (error) {
      if (context.mounted) {
        AppSnackbar.error(context, apiMessageIn(context, error));
      }
    }
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;
    final confirmed = await AppDialog.confirm(
      context,
      title: strings.walletRemoveFile,
      message: strings.walletRemoveFileConfirm,
      confirmLabel: strings.walletRemoveFile,
      cancelLabel: strings.actionCancel,
      isDestructive: true,
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await ref.read(walletActionsProvider).deleteFile(documentId, fileId);
      if (context.mounted) context.pop();
    } on Object catch (error) {
      if (context.mounted) {
        AppSnackbar.error(context, apiMessageIn(context, error));
      }
    }
  }
}

class _Preview extends ConsumerWidget {
  const _Preview({required this.documentId, required this.file});

  final String documentId;
  final DocumentFile file;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;

    return AppCard(
      child: Column(
        children: [
          InkWell(
            onTap: () => context.push(
              Routes.documentView(documentId, fileId: file.id),
            ),
            borderRadius: AppRadius.smAll,
            child: Container(
              // A floor rather than a fixed height: at twice the text size
              // the words under the icon are taller than 220 and a fixed
              // box cuts them off.
              constraints: const BoxConstraints(minHeight: 220, maxHeight: 320),
              decoration: BoxDecoration(
                color: finance.surfaceMuted,
                borderRadius: AppRadius.smAll,
              ),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              child: _Page(documentId: documentId, file: file),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Text(
                  scanWeight(strings, file),
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ),
              OcrBadge(state: file.ocrState),
            ],
          ),
        ],
      ),
    );
  }
}

/// The page, or what to say instead.
///
/// A PDF is not drawn here. `pdfrx` renders one inside the viewer, which is
/// a screen that gives it the whole display; a renderer inside a 320pt box
/// on a screen whose subject is the OCR text would be weight for a thumbnail.
class _Page extends ConsumerWidget {
  const _Page({required this.documentId, required this.file});

  final String documentId;
  final DocumentFile file;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;

    if (!file.isImage || !file.isStored) return _instead(context);

    final bytes = ref.watch(
      documentPageBytesProvider(FileRef(documentId, file.id)),
    );

    return switch (bytes) {
      AsyncData(:final Uint8List value) => Image.memory(
        value,
        fit: BoxFit.cover,
        width: double.infinity,
        filterQuality: FilterQuality.medium,
        errorBuilder: (context, error, stack) => _instead(context),
      ),
      AsyncError() => _instead(context),
      _ => Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Text(
          strings.walletViewerPageOf(1, 1),
          style: AppTypography.caption.copyWith(color: finance.textTertiary),
        ),
      ),
    };
  }

  Widget _instead(BuildContext context) {
    final finance = context.finance;

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            file.isPdf ? AppIcons.pdf : AppIcons.documentScan,
            size: AppIconSize.huge,
            color: finance.textTertiary,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            file.isStored
                ? context.strings.walletPreviewUnavailable
                : context.strings.walletViewerNotStored,
            textAlign: TextAlign.center,
            style: AppTypography.caption.copyWith(color: finance.textTertiary),
          ),
        ],
      ),
    );
  }
}

/// What was read out of this scan, or the button that starts the reading.
class _Reading extends ConsumerWidget {
  const _Reading({required this.documentId, required this.file});

  final String documentId;
  final DocumentFile file;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final text = ref.watch(ocrTextProvider(FileRef(documentId, file.id)));

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            strings.walletOcrTitle,
            style: AppTypography.titleCard.copyWith(color: finance.textPrimary),
          ),
          const SizedBox(height: AppSpacing.sm),

          if (file.ocrState.isWorking)
            // Progress rather than an outcome, and no spinner that lasts
            // forever: the job may outlive this screen, and the state comes
            // back from the server next time it is opened.
            Row(
              children: [
                SizedBox(
                  width: AppIconSize.sm,
                  height: AppIconSize.sm,
                  child: CircularProgressIndicator(
                    strokeWidth: AppStroke.spinner,
                    color: finance.info,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    strings.walletOcrPending,
                    style: AppTypography.bodySmall.copyWith(
                      color: finance.textSecondary,
                    ),
                  ),
                ),
              ],
            )
          else if (text case AsyncData(value: final reading?))
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SelectableText(
                  reading.text,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                // A wrap rather than a row: at twice the text size the note
                // and the button do not share a line on any phone, and the
                // button dropping below it is better than either being cut.
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: Text(
                        // What it was read *as*, which is not necessarily
                        // the language of the app: somebody reading in
                        // Kiswahili may photograph an English certificate.
                        strings.walletOcrLanguageNote(reading.language),
                        style: AppTypography.caption.copyWith(
                          color: finance.textTertiary,
                        ),
                      ),
                    ),
                    AppButton.text(
                      label: strings.walletOcrCopy,
                      icon: AppIcons.copy,
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: reading.text),
                        );
                        if (context.mounted) {
                          AppSnackbar.success(
                            context,
                            strings.walletOcrCopied,
                          );
                        }
                      },
                    ),
                  ],
                ),
              ],
            )
          else ...[
            Text(
              file.ocrState == OcrState.unsupported
                  ? strings.walletOcrUnsupported
                  : strings.walletOcrExplain,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
            if (file.ocrState != OcrState.unsupported) ...[
              const SizedBox(height: AppSpacing.md),
              AppButton.outlined(
                label: file.ocrState.canAskAgain
                    ? strings.walletOcrReadAgain
                    : strings.walletOcrRead,
                icon: AppIcons.textRead,
                onPressed: () => _read(context, ref),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _read(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(walletActionsProvider).read(documentId, file.id);
    } on Object catch (error) {
      if (context.mounted) {
        AppSnackbar.error(context, apiMessageIn(context, error));
      }
    }
  }
}

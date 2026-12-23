import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/platform/open_link.dart';
import '../../domain/document.dart';
import '../../domain/document_file.dart';
import '../providers/wallet_providers.dart';
import '../widgets/wallet_widgets.dart';

/// Somebody's own document, on their own screen, both faces of it.
///
/// Release 2 Phase R. Until this screen the wallet could store a scan,
/// measure it, read its text and hand out a link to it, and the one thing
/// it could not do was **show** it: `document_file_screen.dart` said *the
/// scan opens outside LifePilot*, which meant looking at your own ID card
/// was a trip through a browser and a signed URL with five minutes on it.
///
/// ## Bytes, not a URL
///
/// `WalletRepository.scanBytes` is where the reasoning for that lives. The
/// short version is that it gives this screen **one code path** — a mock
/// build draws a placeholder, an API build fetches the signed link, and
/// both hand back a `Uint8List`, so `Image.memory` is the only widget here
/// — and that handing a signed URL to `Image.network` would put somebody's
/// identity document into Flutter's image cache, keyed by a capability.
///
/// The bytes are held by `scanBytesProvider`, which is `autoDispose`: a
/// photograph of a NIDA card leaves memory when this screen closes. That is
/// D123 on the reading side, and it is the reason the provider is not the
/// family `ocrTextProvider` is.
///
/// ## Why the pages are only the stored scans
///
/// A queued upload has no file id and a ticketed row has no bytes behind
/// it, so either would be a page that can only fail. They are visible on
/// the detail screen, which is where waiting belongs.
///
/// ## What this screen does not do
///
/// It does not render a PDF. The app carries no renderer — the same absence
/// `document_file_screen.dart` has always described, now narrowed to the one
/// case where it still bites — so a PDF page keeps the old sentence and the
/// link out to something that can open it.
class ScanViewerScreen extends ConsumerStatefulWidget {
  const ScanViewerScreen({
    required this.documentId,
    this.startFileId,
    super.key,
  });

  final String documentId;

  /// Which scan to open on, for somebody who tapped *Show* on one row
  /// rather than on the document. Null means the first.
  final String? startFileId;

  @override
  ConsumerState<ScanViewerScreen> createState() => _ScanViewerScreenState();
}

class _ScanViewerScreenState extends ConsumerState<ScanViewerScreen> {
  /// **Made once, in `initState`, and never replaced.**
  ///
  /// The obvious version built it on the first frame that had the list, so
  /// it could take `initialPage` — and the `PageView` then went from a null
  /// controller (its own internal one, while the files were loading) to this
  /// one. That swap leaves the view attached to a scroll position the new
  /// controller does not own, and the symptom is the whole feature failing
  /// quietly: **the viewer could not be swiped at all.** Counter stuck at
  /// *1 of 2*, no error, no exception, every test passing.
  ///
  /// Found on an emulator, and only there — the gates open this screen and
  /// check it fits, which it did. See `docs/RELEASE_2_PHASE_R.md` §7.
  final PageController _pages = PageController();

  int _at = 0;

  /// Where to open is decided once, on the first frame that has the list.
  /// Re-applying it would throw somebody back to the front of the document
  /// every time a file list refreshed under them.
  bool _placed = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _place(List<DocumentFile> scans) {
    if (_placed) return;
    _placed = true;

    final wanted = scans.indexWhere((scan) => scan.id == widget.startFileId);
    if (wanted <= 0) return;

    _at = wanted;
    // After the frame, because the `PageView` this addresses is being built
    // by the call that is running now.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pages.hasClients) _pages.jumpToPage(wanted);
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final files = ref.watch(documentFilesProvider(widget.documentId));
    final document = ref.watch(documentByIdProvider(widget.documentId)).value;

    final scans = switch (files) {
      AsyncData(:final value) => value.where((file) => file.isStored).toList(),
      _ => const <DocumentFile>[],
    };
    if (scans.isNotEmpty) _place(scans);

    return Scaffold(
      appBar: AppTopBar(
        title: document?.title ?? strings.walletFilesTitle,
        subtitle: scans.length > 1
            ? strings.walletScanCounter(_at + 1, scans.length)
            : null,
        showBack: true,
      ),
      body: SafeArea(
        child: switch (files) {
          AsyncError(:final error) => ErrorState(
            message: apiMessage(strings, error),
            onRetry: () =>
                ref.invalidate(documentFilesProvider(widget.documentId)),
          ),
          AsyncData() when scans.isEmpty => Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.screenH),
              child: EmptyState(
                icon: AppIcons.documentScan,
                title: strings.walletNoScansTitle,
                message: strings.walletNoScansBody,
              ),
            ),
          ),
          AsyncData() => Column(
            children: [
              Expanded(
                child: PageView.builder(
                  controller: _pages,
                  itemCount: scans.length,
                  onPageChanged: (at) => setState(() => _at = at),
                  itemBuilder: (context, at) => _Scan(
                    documentId: widget.documentId,
                    file: scans[at],
                  ),
                ),
              ),
              _Caption(
                document: document,
                scan: scans[_at.clamp(0, scans.length - 1)],
              ),
            ],
          ),
          _ => const LoadingState(),
        },
      ),
    );
  }
}

/// One face, fetched when its page is built and not before.
///
/// Stateful so that panning can be switched off until somebody has zoomed
/// in, which is what it means anyway: at 1x the image is `BoxFit.contain`
/// and there is nothing to pan to, so a pan at that scale is a horizontal
/// drag taken from paging for nothing. Zoomed, the drag belongs to the image
/// and paging should stop, which falls out of the same flag.
///
/// **It is not why the viewer would not swipe.** That was the first guess —
/// an `InteractiveViewer` is the inner widget and its pan competes with
/// paging — and it was wrong: with panning gated the screen still could not
/// be swiped, measured on the emulator. The cause was the `PageController`,
/// and `_ScanViewerScreenState` carries it. Worth leaving written down,
/// because the wrong explanation was plausible enough to ship.
class _Scan extends ConsumerStatefulWidget {
  const _Scan({required this.documentId, required this.file});

  final String documentId;
  final DocumentFile file;

  @override
  ConsumerState<_Scan> createState() => _ScanState();
}

class _ScanState extends ConsumerState<_Scan> {
  final TransformationController _view = TransformationController();

  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _view.addListener(_readScale);
  }

  @override
  void dispose() {
    _view
      ..removeListener(_readScale)
      ..dispose();
    super.dispose();
  }

  /// The scale is the first entry of the matrix, and a rebuild is wanted
  /// only when the answer to *is this zoomed* changes — not on every frame
  /// of a pinch.
  void _readScale() {
    final zoomed = _view.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final documentId = widget.documentId;
    final file = widget.file;

    if (file.isPdf) return _NotAnImage(documentId: documentId, file: file);

    final bytes = ref.watch(scanBytesProvider(FileRef(documentId, file.id)));

    return switch (bytes) {
      AsyncData(:final value) => InteractiveViewer(
        transformationController: _view,
        panEnabled: _zoomed,
        // A card photographed on a phone is wider than the screen it is
        // being read on, and a document number is the thing somebody came
        // here to read.
        maxScale: 6,
        child: Center(
          child: Image.memory(
            value,
            fit: BoxFit.contain,
            // Bytes that are not a picture are the one failure `scanBytes`
            // cannot report as a refusal: the fetch succeeded. Flutter's own
            // behaviour is a red exception box, which tells the person
            // holding the phone nothing.
            errorBuilder: (context, error, stack) => Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.screenH),
                child: Text(
                  strings.walletScanUnreadable,
                  textAlign: TextAlign.center,
                  style: AppTypography.bodySmall.copyWith(
                    color: context.finance.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      AsyncError(:final error) => ErrorState(
        message: apiMessage(strings, error),
        onRetry: () =>
            ref.invalidate(scanBytesProvider(FileRef(documentId, file.id))),
      ),
      _ => const LoadingState(),
    };
  }
}

/// A PDF, which this app has no renderer for.
class _NotAnImage extends ConsumerWidget {
  const _NotAnImage({required this.documentId, required this.file});

  final String documentId;
  final DocumentFile file;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.screenH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              AppIcons.pdf,
              size: AppIconSize.huge,
              color: finance.textTertiary,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              strings.walletPreviewUnavailable,
              textAlign: TextAlign.center,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton.outlined(
              label: strings.walletOpenFile,
              icon: AppIcons.download,
              onPressed: () => _open(context, ref),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    try {
      final url = await ref
          .read(walletActionsProvider)
          .downloadUrl(documentId, file.id);
      if (!context.mounted) return;
      await openLink(context, ref, url);
    } on Object catch (error) {
      if (context.mounted) {
        AppSnackbar.error(context, apiMessageIn(context, error));
      }
    }
  }
}

/// Which face this is, and which one is still to come.
class _Caption extends StatelessWidget {
  const _Caption({required this.document, required this.scan});

  final Document? document;
  final DocumentFile scan;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;
    final missing = missingSidesSentence(strings, document);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.md,
        AppSpacing.screenH,
        AppSpacing.md,
      ),
      color: finance.surfaceMuted,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // `Wrap` rather than a `Row`: the label and the weight are both
          // words, and at 2.0x text two of them do not share 320 pixels.
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xxs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (scan.side.isStated)
                AppBadge(label: scan.side.label(strings)),
              Text(
                scanWeight(strings, scan),
                style: AppTypography.caption.copyWith(
                  color: finance.textSecondary,
                ),
              ),
            ],
          ),
          if (missing != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              missing,
              style: AppTypography.caption.copyWith(
                color: finance.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

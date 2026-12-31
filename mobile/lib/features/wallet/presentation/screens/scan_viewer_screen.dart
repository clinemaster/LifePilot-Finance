import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/platform/open_link.dart';
import '../../domain/document.dart';
import '../../domain/document_file.dart';
import '../../domain/pdf_renderer.dart';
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
/// ## A PDF is drawn here too
///
/// It was not, for two phases: the app carried no renderer, so a PDF showed
/// an apology and a link out to something that could open it. It renders
/// through [PdfRenderer] now — a seam, so a widget test rasterises nothing
/// — and the apology is kept as the **fallback** for the two failures a
/// retry cannot help with: a platform with no PDF stack, and bytes that
/// will not parse.
///
/// The photograph branch is untouched. Both end up handing `Image.memory`
/// some bytes, and they differ in exactly one thing: a PDF has pages, so it
/// carries a pager of its own. A **vertical** one, deliberately — the scans
/// are paged horizontally by this screen, and two pagers on one axis would
/// be two claims on the same drag.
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

    if (file.isPdf) return _PdfScan(documentId: documentId, file: file);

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

/// A PDF, a page at a time.
///
/// The document is opened by `pdfDocumentProvider`, which is `autoDispose`,
/// so the platform handle goes back when this screen closes. **Nothing is
/// rasterised on open**: a ninety-page scan rendered up front is ninety
/// bitmaps nobody asked for, so [_PdfPage] renders the page being looked at
/// and the pages either side of it are not rendered at all. That laziness is
/// most of this feature's handling of a large PDF; the rest is the ceiling
/// `DevicePdfRenderer` puts on how many pixels it will ask for.
class _PdfScan extends ConsumerStatefulWidget {
  const _PdfScan({required this.documentId, required this.file});

  final String documentId;
  final DocumentFile file;

  @override
  ConsumerState<_PdfScan> createState() => _PdfScanState();
}

class _PdfScanState extends ConsumerState<_PdfScan> {
  /// Made once in the field initialiser and never replaced, which is the
  /// lesson `_ScanViewerScreenState` paid for: a `PageView` handed a
  /// different controller after its first frame keeps a scroll position the
  /// new controller does not own, and then stops scrolling with no error.
  final PageController _pages = PageController();

  int _at = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _goTo(int page) {
    if (_pages.hasClients) {
      _pages.animateToPage(
        page,
        duration: AppMotion.normal,
        curve: AppMotion.curve,
      );
    }
  }

  /// Whether trying again would read the same answer.
  ///
  /// Backend Stage 18's rule on this side of the wire: *try again* is
  /// offered only where it would do something. Bytes that will not parse and
  /// a platform with no PDF stack both answer identically next time, so
  /// those get the link out instead of a button that cannot help.
  static bool _isFinal(Object error) =>
      error is PdfRenderFailed &&
      (error.blocker == PdfBlocker.unsupported ||
          error.blocker == PdfBlocker.unreadable);

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final of = FileRef(widget.documentId, widget.file.id);
    final document = ref.watch(pdfDocumentProvider(of));

    return switch (document) {
      AsyncData(:final value) => Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _pages,
              // See the screen's docstring: the scans page horizontally, so
              // the pages inside one cannot.
              scrollDirection: Axis.vertical,
              itemCount: value.pageCount,
              onPageChanged: (at) => setState(() => _at = at),
              itemBuilder: (context, at) =>
                  _PdfPage(document: value, index: at),
            ),
          ),
          // One page needs no pager, and one page is the common case in a
          // wallet.
          if (value.pageCount > 1)
            _PdfPager(at: _at, count: value.pageCount, onGoTo: _goTo),
        ],
      ),
      AsyncError(:final error) when _isFinal(error) => _NotAnImage(
        documentId: widget.documentId,
        file: widget.file,
      ),
      AsyncError(:final error) => ErrorState(
        message: apiMessage(strings, error),
        onRetry: () => ref.invalidate(pdfDocumentProvider(of)),
      ),
      _ => const LoadingState(),
    };
  }
}

/// One rendered page.
///
/// Stateful, and the render is started in [didChangeDependencies] rather
/// than in `build`: the width asked for is the screen's in **device**
/// pixels, so it depends on the media query, and starting the work from a
/// build would start it again on every rebuild — where a pager's `setState`
/// rebuilds every page the view is holding.
class _PdfPage extends StatefulWidget {
  const _PdfPage({required this.document, required this.index});

  final RenderedPdf document;
  final int index;

  @override
  State<_PdfPage> createState() => _PdfPageState();
}

class _PdfPageState extends State<_PdfPage> {
  final TransformationController _view = TransformationController();

  Future<RenderedPage>? _page;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _view.addListener(_readScale);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Once. A device's pixel ratio does not change under somebody reading a
    // document, and re-rendering every page on a rotation would cost more
    // than the sharpness it bought.
    _page ??= widget.document.page(
      widget.index,
      width:
          (MediaQuery.sizeOf(context).width *
                  MediaQuery.devicePixelRatioOf(context))
              .round(),
    );
  }

  @override
  void didUpdateWidget(_PdfPage old) {
    super.didUpdateWidget(old);
    // A retry replaces the document, and `PageView` keeps this `State` for
    // the position rather than making a new one — so a page held from the
    // previous document would survive it. Harmless once the bytes have
    // arrived and an error once they have not, because the handle behind it
    // is closed.
    if (!identical(old.document, widget.document)) {
      _page = null;
      didChangeDependencies();
    }
  }

  @override
  void dispose() {
    _view
      ..removeListener(_readScale)
      ..dispose();
    super.dispose();
  }

  /// `_ScanState._readScale`'s twin, and a copy rather than something
  /// shared: the flag means *the drag belongs to the image now*, and the two
  /// take it from pagers running on different axes.
  void _readScale() {
    final zoomed = _view.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    return FutureBuilder<RenderedPage>(
      future: _page,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          // One page of ninety that would not draw. The rest of the document
          // is still readable, which is why this is said about the page
          // rather than about the viewer.
          return _CannotDraw(message: strings.walletScanUnreadable);
        }

        final page = snapshot.data;
        if (page == null) return const LoadingState();

        return InteractiveViewer(
          transformationController: _view,
          panEnabled: _zoomed,
          // The small print on a scanned certificate is what somebody came
          // here to read, which is the photograph branch's reasoning too.
          maxScale: 6,
          child: Center(
            // The page's own proportions, as reported by whatever rendered
            // it. A document stretched to the shape of a phone is a document
            // nobody can read.
            child: AspectRatio(
              aspectRatio: page.aspectRatio,
              child: Image.memory(
                page.bytes,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stack) =>
                    _CannotDraw(message: strings.walletScanUnreadable),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A page that would not draw, said in the space the page would have taken.
class _CannotDraw extends StatelessWidget {
  const _CannotDraw({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.screenH),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: AppTypography.bodySmall.copyWith(
          color: context.finance.textSecondary,
        ),
      ),
    ),
  );
}

/// Which page, and the two ways to the next one.
///
/// The buttons are not decoration. A swipe is the quick way and a screen
/// reader cannot make one reliably, so the same navigation exists as two
/// targets `AppIconButton` already sizes to [AppSpacing.minTouchTarget].
class _PdfPager extends StatelessWidget {
  const _PdfPager({
    required this.at,
    required this.count,
    required this.onGoTo,
  });

  final int at;
  final int count;
  final void Function(int page) onGoTo;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenH),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AppIconButton(
            icon: AppIcons.chevronUp,
            tooltip: strings.walletPdfPreviousPage,
            onPressed: at <= 0 ? null : () => onGoTo(at - 1),
          ),
          // `Flexible`, because a label and two buttons do not share 320
          // pixels at 2.0x text — the shape of the nine overflows Stage 32
          // found, and the reason this is not a bare `Text`.
          Flexible(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              child: Text(
                strings.walletPdfPage(at + 1, count),
                textAlign: TextAlign.center,
                style: AppTypography.caption.copyWith(
                  color: finance.textSecondary,
                ),
              ),
            ),
          ),
          AppIconButton(
            icon: AppIcons.chevronDown,
            tooltip: strings.walletPdfNextPage,
            onPressed: at >= count - 1 ? null : () => onGoTo(at + 1),
          ),
        ],
      ),
    );
  }
}

/// A PDF this device cannot draw, and the way out to something that can.
///
/// The fallback rather than the answer, since the renderer arrived: reached
/// for a platform with no PDF stack and for bytes that will not parse, both
/// of which answer the same next time and so are offered no retry.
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

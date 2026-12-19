import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/platform/open_link.dart';
import '../../domain/document_file.dart';
import '../providers/wallet_providers.dart';

/// The document itself, drawn.
///
/// ## What it replaces
///
/// Smart Wallet could store a scan, read its text, measure it, share it and
/// delete it, and the one thing it could not do was **show** it. Opening a
/// scan led to `document_file_screen`, whose preview was an icon and the
/// sentence *"The scan opens outside LifePilot. Use Open to get a link to
/// it."* So looking at your own passport meant a signed URL, a browser, and
/// five minutes before the link expired.
///
/// This is the screen that was missing. It draws every page the document
/// holds, at full resolution, and the only thing it does to the bytes is
/// lay them out.
///
/// ## Every page of the document, not one file
///
/// The route takes a **document**, because the front and the back of a card
/// are two rows in `document_file` and one thing a person came to look at.
/// Horizontal paging is the gesture people already use for photographs, and
/// `?file=` opens on a particular page so the scan list can lead here
/// without losing its place.
///
/// Only **stored** pages are shown. A ticketed row is a file somebody was
/// promised and not one they have (risk R94's distinction), so a scan still
/// going up is counted in the empty state rather than drawn as a failure.
///
/// ## The bytes, and where they are not
///
/// [documentPageBytesProvider] fetches through the same signed expiring
/// link everything else uses, holds the bytes for as long as this screen is
/// mounted, and drops them with it. Nothing is written to disk, cached
/// between sessions or shared between accounts — decision D123 applied to
/// reading, which this screen is the first thing in the app to do.
///
/// Fetching per page rather than up front is what makes a nine-page
/// certificate open at once rather than after nine transfers, and what
/// keeps a ninety-megabyte wallet out of memory.
///
/// ## Zoom, rotation and fit
///
/// `InteractiveViewer` is the zoom, and it is the framework's rather than a
/// package's: pinch, pan and double-tap over an `Image.memory` are what it
/// does, and a dependency for it would be weight for nothing.
///
/// Rotation is a [RotatedBox] and therefore **layout, not pixels**: no
/// re-encode, no quality lost, no second copy of a NIDA card in memory. It
/// swaps the child's intrinsic dimensions, so a page turned sideways is
/// fitted sideways and nothing is cropped. It is a view state and is
/// deliberately not saved: the file in the store is what the scanner
/// rectified, and a viewer must not quietly become an editor of it.
///
/// A PDF is `pdfrx`, which is the one thing here that needs a renderer: it
/// pages, zooms and scrolls within the file, so a multi-page PDF navigates
/// inside the page this screen gives it.
class DocumentViewerScreen extends ConsumerStatefulWidget {
  const DocumentViewerScreen({
    required this.documentId,
    this.initialFileId,
    super.key,
  });

  final String documentId;

  /// Which page to open on. Null is the first.
  final String? initialFileId;

  @override
  ConsumerState<DocumentViewerScreen> createState() =>
      _DocumentViewerScreenState();
}

class _DocumentViewerScreenState extends ConsumerState<DocumentViewerScreen> {
  PageController? _pages;

  /// Which page is on screen, so the counter and the arrows agree with it.
  int _at = 0;

  /// Quarter turns per file id.
  ///
  /// Per **page** and not per screen: somebody scanning a certificate
  /// sideways and its envelope upright should not have to undo one to read
  /// the other.
  final Map<String, int> _turns = {};

  /// One zoom per page, held **here** rather than inside the page.
  ///
  /// It started in `_PageState`, which is the natural home until the app
  /// bar needs *Fit to screen*: that control resets the zoom of whatever
  /// is on screen, and a page cannot be asked from above. Keyed by file
  /// id, so paging away and back finds the page as it was left.
  final Map<String, TransformationController> _zooms = {};

  TransformationController _zoomFor(String fileId) =>
      _zooms.putIfAbsent(fileId, TransformationController.new);

  /// Whether the chrome is out of the way.
  bool _bare = false;

  /// Set once, when the file list first arrives: the initial page cannot be
  /// known before the pages are.
  bool _opened = false;

  @override
  void dispose() {
    _pages?.dispose();
    for (final zoom in _zooms.values) {
      zoom.dispose();
    }
    super.dispose();
  }

  /// Opens on [DocumentViewerScreen.initialFileId] the first time the list
  /// is known, and never again — a rebuild must not drag somebody back to
  /// the page they started on.
  void _openOn(List<DocumentFile> pages) {
    if (_opened) return;
    _opened = true;

    final wanted = widget.initialFileId;
    final index = wanted == null
        ? 0
        : pages.indexWhere((page) => page.id == wanted);

    _at = index < 0 ? 0 : index;
    _pages = PageController(initialPage: _at);
  }

  @override
  Widget build(BuildContext context) {
    final files = ref.watch(documentFilesProvider(widget.documentId));

    final pages = switch (files) {
      AsyncData(:final value) => [
        for (final file in value)
          if (file.isStored) file,
      ],
      _ => const <DocumentFile>[],
    };
    if (pages.isNotEmpty) _openOn(pages);

    final controller = _pages;
    final current = pages.isEmpty
        ? null
        : pages[_at.clamp(0, pages.length - 1)];

    return PopScope(
      // **Back leaves full screen before it leaves the viewer.** With the
      // bar hidden there is no arrow, so the system gesture is the only
      // back there is — and a gesture that skipped a state would drop
      // somebody out of the document they were reading because they
      // wanted the chrome again.
      canPop: !_bare,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !mounted) return;
        setState(() => _bare = false);
      },
      child: _scaffold(context, files, pages, controller, current),
    );
  }

  Widget _scaffold(
    BuildContext context,
    AsyncValue<List<DocumentFile>> files,
    List<DocumentFile> pages,
    PageController? controller,
    DocumentFile? current,
  ) {
    final strings = context.strings;

    return Scaffold(
      // One step off the card surface, in both themes. A scan is a
      // photograph of paper, and a white page on a white ground has no
      // edge — `surfaceMuted` is the ground that gives it one without
      // introducing a colour the palette has not measured.
      backgroundColor: context.finance.surfaceMuted,
      appBar: _bare
          ? null
          : AppTopBar(
              title: strings.walletViewTitle,
              showBack: true,
              actions: [
                if (current != null) ...[
                  if (current.isImage) ...[
                    AppIconButton(
                      icon: AppIcons.rotate,
                      tooltip: strings.walletViewerRotate,
                      onPressed: () => setState(() {
                        _turns[current.id] = ((_turns[current.id] ?? 0) + 1) % 4;
                      }),
                    ),
                    // A control rather than only a double-tap. The gesture
                    // is the one people try first and the one nobody can
                    // see, and *fit to screen* is where this screen opens:
                    // somebody who has zoomed in on a signature needs a
                    // way back that does not depend on knowing a gesture.
                    AppIconButton(
                      icon: AppIcons.fit,
                      tooltip: strings.walletViewerFit,
                      onPressed: () => _zoomFor(current.id).value =
                          Matrix4.identity(),
                    ),
                  ],
                  AppIconButton(
                    icon: AppIcons.fullScreen,
                    tooltip: strings.walletViewerFullScreen,
                    onPressed: () => setState(() => _bare = true),
                  ),
                  AppIconButton(
                    icon: AppIcons.download,
                    tooltip: strings.walletViewerOpenOutside,
                    onPressed: () => _openOutside(current),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                ],
              ],
            ),
      body: SafeArea(
        // The ground reaches the notch when the chrome is gone, which is
        // what makes full screen worth having on a phone.
        top: !_bare,
        child: switch (files) {
          AsyncError(:final error) => ErrorState(
            title: strings.walletViewerFailed,
            message: apiMessage(strings, error),
            onRetry: () =>
                ref.invalidate(documentFilesProvider(widget.documentId)),
          ),
          AsyncData(:final value) when pages.isEmpty => Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.screenH),
              child: EmptyState(
                icon: AppIcons.documentScan,
                title: strings.walletViewerEmptyTitle,
                // Rows but no stored page is an upload still in flight,
                // which is a different thing from a document nobody has
                // scanned — the distinction risk R94 settled for a scan's
                // size, said here about its presence.
                message: value.isEmpty
                    ? strings.walletViewerEmptyBody
                    : strings.walletViewerNotStored,
              ),
            ),
          ),
          AsyncData() when controller != null => Stack(
            children: [
              PageView.builder(
                controller: controller,
                itemCount: pages.length,
                onPageChanged: (index) => setState(() => _at = index),
                itemBuilder: (context, index) => _Page(
                  documentId: widget.documentId,
                  file: pages[index],
                  quarterTurns: _turns[pages[index].id] ?? 0,
                  zoom: _zoomFor(pages[index].id),
                  // What a screen reader says when it reaches the page,
                  // which a tappable image otherwise has no name for —
                  // `labeledTapTargetGuideline` caught exactly that.
                  label: strings.walletViewerPageOf(index + 1, pages.length),
                  // Tapping the page is the way back out of full screen,
                  // which is the gesture every photo viewer uses and the
                  // only one that is still available when the bar is gone.
                  onTapped: () => setState(() => _bare = !_bare),
                ),
              ),
              if (pages.length > 1 || _bare)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _Chrome(
                    at: _at,
                    total: pages.length,
                    isBare: _bare,
                    onPage: (index) => controller.animateToPage(
                      index,
                      duration: AppMotion.normal,
                      curve: AppMotion.enter,
                    ),
                    onLeaveFullScreen: () => setState(() => _bare = false),
                  ),
                ),
            ],
          ),
          _ => const LoadingState(),
        },
      ),
    );
  }

  /// Hands the page's own signed link to the phone.
  ///
  /// Kept from the screen this one replaces, because it is still the
  /// answer for a file type Flutter cannot draw and for somebody who wants
  /// the scan in another app. `openLink` says which of its three things
  /// happened.
  Future<void> _openOutside(DocumentFile file) async {
    try {
      final url = await ref
          .read(walletActionsProvider)
          .downloadUrl(widget.documentId, file.id);
      if (!mounted) return;

      await openLink(context, ref, url);
    } on Object catch (error) {
      if (!mounted) return;
      AppSnackbar.error(context, apiMessageIn(context, error));
    }
  }
}

/// One page: its bytes, fetched when it is reached.
class _Page extends ConsumerStatefulWidget {
  const _Page({
    required this.documentId,
    required this.file,
    required this.quarterTurns,
    required this.zoom,
    required this.label,
    required this.onTapped,
  });

  final String documentId;
  final DocumentFile file;
  final int quarterTurns;

  /// Owned by the screen, so the app bar's *Fit to screen* can reset it.
  final TransformationController zoom;

  /// Which page this is, for a screen reader.
  final String label;

  final VoidCallback onTapped;

  @override
  ConsumerState<_Page> createState() => _PageState();
}

class _PageState extends ConsumerState<_Page> {
  TransformationController get _zoom => widget.zoom;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final ref_ = FileRef(widget.documentId, widget.file.id);
    final bytes = ref.watch(documentPageBytesProvider(ref_));

    return switch (bytes) {
      AsyncData(:final value) => _drawn(context, value),
      AsyncError(:final error) => Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenH),
          child: ErrorState(
            title: strings.walletViewerFailed,
            message: apiMessage(strings, error),
            // A download link is a five-minute capability, so being
            // refused on a document somebody left open is the ordinary
            // case rather than the edge one — the same reasoning
            // `PlaybackController` applies to a meeting's audio. Asking
            // again asks for a fresh link.
            onRetry: () => ref.invalidate(documentPageBytesProvider(ref_)),
          ),
        ),
      ),
      _ => const LoadingState(),
    };
  }

  Widget _drawn(BuildContext context, Uint8List value) {
    if (widget.file.isPdf) return _pdf(context, value);
    if (!widget.file.isImage) return _notDrawable(context);

    // **Merged**, which is the half that was wrong the first time. A
    // `Semantics` wrapper and the `GestureDetector` under it are two
    // nodes: the annotation went on one and the tap action on the other,
    // so `labeledTapTargetGuideline` still reported a tappable image with
    // no name — the same complaint, from the same place, about a fix that
    // looked right. `MergeSemantics` makes the subtree one node, so the
    // label and the action are on it together.
    //
    // The page says which page it is; the hint says what the gestures do,
    // because neither pinch nor double-tap announces itself.
    return MergeSemantics(
      child: Semantics(
        label: widget.label,
        hint: context.strings.walletViewerZoomHint,
        image: true,
        child: GestureDetector(
          onTap: widget.onTapped,
          // Back to fitted, which is the gesture people try first. The app
          // bar carries the same action for anybody who does not know it.
          onDoubleTap: () => _zoom.value = Matrix4.identity(),
          child: InteractiveViewer(
            transformationController: _zoom,
            minScale: 1,
            // Six, measured against what this is for: a 2,400px scan on a
            // 400pt-wide phone is already about 6x, so this is the point at
            // which zooming further shows the camera's grain rather than
            // the card's small print.
            maxScale: 6,
            // Room to pan a zoomed page right to its own edge.
            boundaryMargin: const EdgeInsets.all(AppSpacing.huge),
            // **`SizedBox.expand` and not `Center`.** `Center` is a loose
            // parent, so `BoxFit.contain` had nothing to contain the
            // image *to* and it drew at its intrinsic size — a 320pt page
            // in the middle of a 393pt screen, which reads as a thumbnail
            // of the document rather than the document. Seen on a device;
            // every layout sweep passed, because a picture that is too
            // small overflows nothing.
            child: SizedBox.expand(
              child: RotatedBox(
                quarterTurns: widget.quarterTurns,
                child: Image.memory(
                  value,
                  // The whole page inside the screen, and its proportions
                  // kept. `contain` is fit-to-screen, which is the state
                  // this opens in and the state a double-tap returns to.
                  fit: BoxFit.contain,
                  // Flutter would otherwise decode to the layout size and
                  // throw the rest away, which is exactly the detail
                  // somebody zooms in to read.
                  filterQuality: FilterQuality.high,
                  errorBuilder: (context, error, stack) => _notDrawable(context),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A PDF, paged and zoomed by its own renderer.
  Widget _pdf(BuildContext context, Uint8List value) => PdfViewer.data(
    value,
    // Identifies the source to the renderer's cache, and names no
    // content: two ids and a separator. Spelled without a word in it on
    // purpose — `untranslated_literals_test.dart` reads a literal holding
    // an English word as a sentence nobody translated, and it is right
    // to: it cannot know which side of the wire a string is for.
    sourceName: '${widget.documentId}/${widget.file.id}',
    params: PdfViewerParams(
      backgroundColor: context.finance.surfaceMuted,
      // Its own banner would be an English sentence from a package on a
      // Kiswahili screen, which is the defect R78 was about. This screen
      // already has a failure state worded in both languages.
      errorBannerBuilder: (context, error, stack, documentRef) =>
          _notDrawable(context),
    ),
  );

  /// What a type this build cannot draw looks like.
  ///
  /// HEIC on an older Android, a format a newer server accepts, a file
  /// whose bytes arrived corrupt. The link out is still the answer, which
  /// is what the sentence says.
  Widget _notDrawable(BuildContext context) {
    final finance = context.finance;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.screenH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              widget.file.isPdf ? AppIcons.pdf : AppIcons.document,
              size: AppIconSize.lg,
              color: finance.textTertiary,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              context.strings.walletPreviewUnavailable,
              textAlign: TextAlign.center,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The page counter, the two arrows, and the way out of full screen.
///
/// Over the page rather than beside it, because a bar taking height from a
/// document is a bar that made the document smaller to say "1 of 2".
class _Chrome extends StatelessWidget {
  const _Chrome({
    required this.at,
    required this.total,
    required this.isBare,
    required this.onPage,
    required this.onLeaveFullScreen,
  });

  final int at;
  final int total;
  final bool isBare;
  final ValueChanged<int> onPage;
  final VoidCallback onLeaveFullScreen;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final finance = context.finance;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (total > 1) ...[
              AppIconButton(
                icon: AppIcons.chevronLeft,
                tooltip: strings.walletViewerPrevious,
                color: finance.textSecondary,
                onPressed: at > 0 ? () => onPage(at - 1) : null,
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: context.colors.surface,
                  borderRadius: AppRadius.badgeAll,
                ),
                child: Text(
                  strings.walletViewerPageOf(at + 1, total),
                  style: AppTypography.caption.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ),
              AppIconButton(
                icon: AppIcons.chevronRight,
                tooltip: strings.walletViewerNext,
                color: finance.textSecondary,
                onPressed: at < total - 1 ? () => onPage(at + 1) : null,
              ),
            ],
            if (isBare)
              AppIconButton(
                icon: AppIcons.fullScreenExit,
                tooltip: strings.walletViewerLeaveFullScreen,
                color: finance.textSecondary,
                onPressed: onLeaveFullScreen,
              ),
          ],
        ),
      ),
    );
  }
}

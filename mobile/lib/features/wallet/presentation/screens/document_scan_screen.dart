import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/time/clock.dart';
import '../../domain/document_kind_labels.dart';
import '../../domain/scanned_page.dart';
import '../providers/scan_session.dart';
import '../providers/upload_queue.dart';
import '../providers/wallet_providers.dart';
import '../widgets/capture_sheet.dart';

/// Scanning a document into My Wallet.
///
/// ## The thing the wallet could not do
///
/// Filing a document used to be: open a form, name it, save it, open the
/// document you just made, press *Add a scan*, pick a source, and wait. A
/// scan was something you attached to a record that already existed — so the
/// obvious act, *point the phone at my licence and keep it*, was six steps
/// and did not start with the camera.
///
/// This is that act. Pick what it is, scan it, check the pages, confirm the
/// name, save. The document and its pages are created together, and the last
/// step offers the one thing somebody wants next: to look at it.
///
/// ## One screen, four stages, and why not four routes
///
/// The stages share a session that holds the pages, and the pages are in
/// memory only (decision D123, see [ScannedPage]). Four routes would mean
/// the pages surviving four navigations purely so a back button could land
/// between them — and *back* here has one honest meaning, which is "leave
/// without saving", asked once.
///
/// ## What it does not duplicate
///
/// The confirm step takes a name, a number, an expiry date and a reminder,
/// and nothing else. `DocumentFormScreen` is still the whole form and is one
/// tap away afterwards: the fields here are the ones worth correcting while
/// the card is still in somebody's hand, and the rest is housekeeping that
/// does not need to stand between a scan and it being safe.
class DocumentScanScreen extends ConsumerStatefulWidget {
  const DocumentScanScreen({super.key, this.kind});

  /// A kind carried in from the wallet, which skips nothing — it preselects
  /// the first stage's choice and the stage still has to be confirmed.
  final String? kind;

  @override
  ConsumerState<DocumentScanScreen> createState() => _DocumentScanScreenState();
}

class _DocumentScanScreenState extends ConsumerState<DocumentScanScreen> {
  final _title = TextEditingController();
  final _number = TextEditingController();

  @override
  void initState() {
    super.initState();
    // A fresh session per entry. The provider outlives this screen — it is
    // reached from the review step's capture, which covers the screen — so
    // without this, coming back a second time would open on the pages of
    // the first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(scanSessionProvider.notifier)
          .begin(kind: widget.kind ?? DocumentKindLabels.other);
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _number.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final session = ref.watch(scanSessionProvider);

    // A refusal is read once, where the person pressing the button is
    // looking. The session keeps it so a rebuild does not lose it before
    // the frame that shows it.
    ref.listen(scanSessionProvider, (before, after) {
      if (after.message.isNotEmpty && after.message != before?.message) {
        AppSnackbar.error(context, after.message);
      }
      if (after.note.isNotEmpty && after.note != before?.note) {
        AppSnackbar.info(context, after.note);
      }
    });

    return PopScope(
      // Nothing is saved yet and the pages are not written down, so
      // leaving loses them. Asked rather than assumed — and only while
      // there is something to lose, because a confirmation on an empty
      // session is a dialogue that teaches people to dismiss dialogues.
      canPop: !session.hasPages,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || !mounted) return;

        final leaving = await _confirmDiscard();
        // `context.mounted` and not `mounted`: this closure captures
        // `build`'s own parameter, so the State's getter is the wrong
        // object to ask and the analyzer says so.
        if (!context.mounted || !leaving) return;
        context.pop();
      },
      child: Scaffold(
        appBar: AppTopBar(
          title: strings.walletScanStart,
          // **The subtitle, not an action.** It was an action, and at 2.0x
          // text an unconstrained `Text` in that Row squeezed the title to
          // **1.3** of 320 points — no overflow and no exception, so every
          // layout sweep passed and only the contrast guideline noticed, by
          // sampling a node too narrow to hold a glyph and reporting
          // 1.00:1. That is the assistant's usage badge, defect for defect
          // (Stage 39), and `AppTopBar` has had somewhere to put this all
          // along.
          subtitle: strings.walletScanStep(_stepOf(session.stage), 4),
          showBack: true,
        ),
        body: SafeArea(
          child: switch (session.stage) {
            ScanStage.kind => _Kind(
              session: session,
              onScan: _scan,
              onPick: _pickInstead,
            ),
            ScanStage.review => _Review(
              session: session,
              onScan: _scan,
              onPick: _pickInstead,
              onNext: () {
                // Named from the kind the moment the details open, so the
                // commonest case is one tap: somebody scanning a NIDA card
                // wants it called "National ID (NIDA)".
                if (_title.text.trim().isEmpty) {
                  _title.text = DocumentKindLabels.of(
                    context.strings,
                    session.kind,
                  );
                  ref.read(scanSessionProvider.notifier).rename(_title.text);
                }
                ref.read(scanSessionProvider.notifier).goTo(ScanStage.details);
              },
            ),
            ScanStage.details => _Details(
              session: session,
              title: _title,
              number: _number,
              onBack: () =>
                  ref.read(scanSessionProvider.notifier).goTo(ScanStage.review),
              onSave: _save,
            ),
            ScanStage.saved => _Saved(session: session),
          },
        ),
      ),
    );
  }

  static int _stepOf(ScanStage stage) => switch (stage) {
    ScanStage.kind => 1,
    ScanStage.review => 2,
    ScanStage.details => 3,
    ScanStage.saved => 4,
  };

  Future<void> _scan() async {
    final strings = context.strings;

    await ref
        .read(scanSessionProvider.notifier)
        .capture(
          whenNoScanner: strings.walletScanUnavailable,
          whenFailed: strings.walletCaptureFailed,
          ifDuplicate: strings.walletScanDuplicatePage,
        );
  }

  /// The camera, the gallery or a file, for a phone with no scanner and for
  /// the PDF somebody was emailed.
  ///
  /// Reuses `CaptureSheet`'s three sources rather than offering its own, so
  /// there is one place that explains a refused permission — the sheet's
  /// `_explain`, which has a sentence per blocker.
  Future<void> _pickInstead() async {
    final strings = context.strings;
    final picked = await CaptureSheet.pickOne(context);
    if (picked == null || !mounted) return;

    ref
        .read(scanSessionProvider.notifier)
        .addPicked(picked, ifDuplicate: strings.walletScanDuplicatePage);
  }

  Future<void> _save() async {
    final strings = context.strings;
    final notifier = ref.read(scanSessionProvider.notifier)
      ..rename(_title.text)
      ..setNumber(_number.text);

    await notifier.save(
      fallbackTitle: DocumentKindLabels.of(
        strings,
        ref.read(scanSessionProvider).kind,
      ),
    );
  }

  Future<bool> _confirmDiscard() async {
    final strings = context.strings;
    final confirmed = await AppDialog.confirm(
      context,
      title: strings.walletScanDiscardTitle,
      message: strings.walletScanDiscardBody,
      confirmLabel: strings.walletScanDiscard,
      cancelLabel: strings.actionCancel,
      isDestructive: true,
    );
    return confirmed == true;
  }
}

/// Step 1 — what is being scanned.
class _Kind extends ConsumerWidget {
  const _Kind({
    required this.session,
    required this.onScan,
    required this.onPick,
  });

  final ScanSession session;
  final Future<void> Function() onScan;
  final Future<void> Function() onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final kinds = ref.watch(documentKindsProvider);

    // The kinds come from the server, so a build talking to a newer one
    // offers its tenth kind. Until they arrive the list is the one kind
    // every version has, which keeps the step usable rather than empty.
    final ids = switch (kinds) {
      AsyncData(:final value) when value.isNotEmpty => [
        for (final kind in value) kind.id,
      ],
      _ => const [DocumentKindLabels.other],
    };

    // **The buttons are outside the scroll view**, which is a layout
    // decision and not a tidy one. The kinds are a list the server sends
    // and there are nine of them today; with the scanner at the bottom of
    // the same `ListView` it sat past the fold, and a `ListView` builds
    // lazily — so the button was *absent from the widget tree* rather
    // than merely off screen, which is exactly what D418 measured on the
    // budget form. A two-pixel change to the tile height is what pushed
    // it over, and the test that caught it reported a missing widget
    // three steps away from the cause.
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.md,
              AppSpacing.screenH,
              AppSpacing.md,
            ),
            children: [
              Text(
                strings.walletScanKindTitle,
                style: AppTypography.titleSection.copyWith(
                  color: finance.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                strings.walletScanKindHint,
                style: AppTypography.bodySmall.copyWith(
                  color: finance.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              for (final id in ids) ...[
                _KindTile(
                  id: id,
                  isSelected: id == session.kind,
                  onTap: () =>
                      ref.read(scanSessionProvider.notifier).chooseKind(id),
                ),
                const SizedBox(height: AppSpacing.cardGap),
              ],

              const SizedBox(height: AppSpacing.md),
              Text(
                strings.walletScanGuidance,
                style: AppTypography.caption.copyWith(
                  color: finance.textTertiary,
                ),
              ),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.sm,
            AppSpacing.screenH,
            AppSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppButton.primary(
                label: strings.walletScanOpenScanner,
                icon: AppIcons.documentScan,
                isLoading: session.isWorking,
                onPressed: session.isWorking ? null : onScan,
              ),
              const SizedBox(height: AppSpacing.sm),
              AppButton.text(
                label: strings.walletAddScan,
                icon: AppIcons.gallery,
                onPressed: session.isWorking ? null : onPick,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _KindTile extends StatelessWidget {
  const _KindTile({
    required this.id,
    required this.isSelected,
    required this.onTap,
  });

  final String id;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final colors = context.colors;

    return AppCard(
      onTap: onTap,
      borderColor: isSelected ? colors.primary : null,
      // The whole card is the target, and a 20pt icon inside 12pt of
      // padding is 46 — two pixels under the floor, which is exactly the
      // shape `AppSpacing.cardPadding`'s own note warns about: *it is a
      // padding, not a target, and the rows that enforce the target do so
      // with their own constraints.* Measured by
      // `screen_accessibility_test.dart`, not by eye.
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: AppSpacing.minTouchTarget,
        ),
        child: Row(
          children: [
            Icon(
              AppIcons.forDocumentKind(id),
              size: AppIconSize.md,
              color: isSelected ? colors.primary : finance.textSecondary,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                DocumentKindLabels.of(context.strings, id),
                style: AppTypography.bodyMedium.copyWith(
                  color: finance.textPrimary,
                  fontWeight: isSelected
                      ? AppTypography.medium
                      : AppTypography.regular,
                ),
              ),
            ),
            if (isSelected)
              Icon(AppIcons.check, size: AppIconSize.sm, color: colors.primary),
          ],
        ),
      ),
    );
  }
}

/// Step 2 — the pages, with everything that can be done to them.
class _Review extends ConsumerWidget {
  const _Review({
    required this.session,
    required this.onScan,
    required this.onPick,
    required this.onNext,
  });

  final ScanSession session;
  final Future<void> Function() onScan;
  final Future<void> Function() onPick;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final notifier = ref.read(scanSessionProvider.notifier);
    final room = ScanController.maxPages - session.pages.length;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.md,
              AppSpacing.screenH,
              AppSpacing.md,
            ),
            children: [
              Text(
                strings.walletScanReviewTitle,
                style: AppTypography.titleSection.copyWith(
                  color: finance.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                strings.walletScanReviewHint,
                style: AppTypography.bodySmall.copyWith(
                  color: finance.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              for (final (index, page) in session.pages.indexed) ...[
                _PageTile(
                  page: page,
                  index: index,
                  total: session.pages.length,
                  onRemove: () => notifier.removePage(page.id),
                  onEarlier: index == 0
                      ? null
                      : () => notifier.movePage(page.id, earlier: true),
                  onLater: index == session.pages.length - 1
                      ? null
                      : () => notifier.movePage(page.id, earlier: false),
                ),
                const SizedBox(height: AppSpacing.cardGap),
              ],

              if (room > 0) ...[
                const SizedBox(height: AppSpacing.sm),
                AppButton.outlined(
                  // *Scan the other side* while a card is one page, which
                  // is what the second page of an ID actually is, and
                  // *Add a page* after that.
                  label: session.pages.length == 1
                      ? strings.walletScanAddBack
                      : strings.walletScanAddPage,
                  icon: AppIcons.documentScan,
                  isLoading: session.isWorking,
                  onPressed: session.isWorking ? null : onScan,
                ),
                const SizedBox(height: AppSpacing.sm),
                AppButton.text(
                  label: strings.walletFromFiles,
                  icon: AppIcons.file,
                  onPressed: session.isWorking ? null : onPick,
                ),
              ],
            ],
          ),
        ),

        // Outside the scroll view, because this is the step's one decision
        // and a person with four pages should not have to scroll past them
        // to get on.
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            0,
            AppSpacing.screenH,
            AppSpacing.md,
          ),
          child: AppButton.primary(
            label: strings.actionContinue,
            onPressed: session.hasPages ? onNext : null,
          ),
        ),
      ],
    );
  }
}

/// One page, drawn from the bytes that are still in memory.
class _PageTile extends StatelessWidget {
  const _PageTile({
    required this.page,
    required this.index,
    required this.total,
    required this.onRemove,
    required this.onEarlier,
    required this.onLater,
  });

  final ScannedPage page;
  final int index;
  final int total;
  final VoidCallback onRemove;
  final VoidCallback? onEarlier;
  final VoidCallback? onLater;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return AppCard(
      child: Row(
        children: [
          // The page itself, small. A list of filenames would be a review
          // screen that cannot be reviewed: the question this step asks is
          // *is the number readable*, and only the image answers it.
          ClipRRect(
            borderRadius: AppRadius.smAll,
            child: Container(
              width: 56,
              height: 72,
              color: finance.surfaceMuted,
              child: page.isPdf
                  ? Icon(
                      AppIcons.pdf,
                      size: AppIconSize.md,
                      color: finance.textSecondary,
                    )
                  : Image.memory(
                      page.bytes,
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.medium,
                      errorBuilder: (context, error, stack) => Icon(
                        AppIcons.document,
                        size: AppIconSize.md,
                        color: finance.textSecondary,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.walletScanPageNumber(index + 1),
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  strings.walletScanPageCount(total),
                  style: AppTypography.caption.copyWith(
                    color: finance.textTertiary,
                  ),
                ),
              ],
            ),
          ),

          if (total > 1) ...[
            AppIconButton(
              icon: AppIcons.chevronUp,
              tooltip: strings.walletScanMoveEarlier,
              size: AppIconSize.sm,
              onPressed: onEarlier,
            ),
            AppIconButton(
              icon: AppIcons.chevronDown,
              tooltip: strings.walletScanMoveLater,
              size: AppIconSize.sm,
              onPressed: onLater,
            ),
          ],
          AppIconButton(
            icon: AppIcons.delete,
            tooltip: strings.walletScanRemovePage,
            size: AppIconSize.sm,
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}

/// Step 3 — the details worth correcting now.
class _Details extends ConsumerWidget {
  const _Details({
    required this.session,
    required this.title,
    required this.number,
    required this.onBack,
    required this.onSave,
  });

  final ScanSession session;
  final TextEditingController title;
  final TextEditingController number;
  final VoidCallback onBack;
  final Future<void> Function() onSave;

  /// The same windows the form offers, all inside the server's two-year
  /// ceiling.
  static const List<int> remindOptions = [7, 14, 30, 60, 90, 180, 365];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final dates = ref.watch(dateLabelsProvider);
    final today = ref.watch(clockProvider)();
    final notifier = ref.read(scanSessionProvider.notifier);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.md,
        AppSpacing.screenH,
        AppSpacing.xxxl,
      ),
      children: [
        Text(
          strings.walletScanDetailsTitle,
          style: AppTypography.titleSection.copyWith(color: finance.textPrimary),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          strings.walletScanDetailsHint,
          style: AppTypography.bodySmall.copyWith(color: finance.textSecondary),
        ),
        const SizedBox(height: AppSpacing.md),

        // The kind, with the way back to change it. A dropdown here would
        // be a second kind picker beside the one that is step 1.
        AppCard(
          onTap: onBack,
          child: Row(
            children: [
              Icon(
                AppIcons.forDocumentKind(session.kind),
                size: AppIconSize.md,
                color: finance.textSecondary,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      DocumentKindLabels.of(strings, session.kind),
                      style: AppTypography.bodyMedium.copyWith(
                        color: finance.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      strings.walletScanPageCount(session.pages.length),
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
                color: finance.textTertiary,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        AppTextField(
          label: strings.walletTitleLabel,
          hint: strings.walletTitleHint,
          controller: title,
          isRequired: true,
          onChanged: notifier.rename,
        ),
        const SizedBox(height: AppSpacing.lg),

        AppTextField(
          label: strings.walletNumberLabel,
          controller: number,
          helper: strings.walletNumberHelper,
          onChanged: notifier.setNumber,
        ),
        const SizedBox(height: AppSpacing.lg),

        DateField(
          label: strings.walletExpiresLabel,
          value: session.expiresOn == null
              ? null
              : dates.full(session.expiresOn!),
          // Both directions, like the form's: an expiry is in the future on
          // a document being filed and in the past on one being renewed.
          firstDate: DateTime(today.year - 20),
          lastDate: DateTime(today.year + 20),
          onChanged: notifier.setExpiry,
        ),

        if (session.expiresOn != null) ...[
          const SizedBox(height: AppSpacing.lg),
          AppDropdown<int>(
            label: strings.walletRemindLabel,
            items: remindOptions,
            value: remindOptions.contains(session.remindDaysBefore)
                ? session.remindDaysBefore
                : ScanController.defaultRemindDays,
            itemLabel: strings.walletRemindDays,
            onChanged: (days) => notifier.setReminder(
              days ?? ScanController.defaultRemindDays,
            ),
          ),
        ],

        const SizedBox(height: AppSpacing.sectionGap),
        AppButton.primary(
          label: strings.walletScanSave,
          isLoading: session.isWorking,
          onPressed: session.isWorking || !session.hasPages ? null : onSave,
        ),
      ],
    );
  }
}

/// Step 4 — it is filed, and here is what to do next.
///
/// A screen rather than a snackbar, because the brief asks for a clear
/// confirmation and because this is where the useful next action is: the
/// document somebody just scanned is the document they want to look at.
class _Saved extends ConsumerWidget {
  const _Saved({required this.session});

  final ScanSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final finance = context.finance;
    final document = session.saved;
    if (document == null) return const LoadingState();

    // What is still going up, which is the honest state of the thing: the
    // record is filed and the pages are on their way. The queue is what
    // sends them, so the queue is what gets asked.
    final sending = ref
        .watch(uploadsForDocumentProvider(document.id))
        .where((upload) => !upload.state.isFinished)
        .length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.sectionGap,
        AppSpacing.screenH,
        AppSpacing.xxxl,
      ),
      children: [
        Icon(
          AppIcons.success,
          size: AppIconSize.huge,
          color: finance.successText,
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          strings.walletScanSavedTitle,
          textAlign: TextAlign.center,
          style: AppTypography.titleSection.copyWith(color: finance.textPrimary),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          strings.walletScanSavedBody(document.title),
          textAlign: TextAlign.center,
          style: AppTypography.bodySmall.copyWith(color: finance.textSecondary),
        ),
        if (sending > 0) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            strings.walletScanSendingPages(sending),
            textAlign: TextAlign.center,
            style: AppTypography.caption.copyWith(color: finance.textTertiary),
          ),
        ],

        const SizedBox(height: AppSpacing.sectionGap),
        AppButton.primary(
          label: strings.walletScanShowIt,
          icon: AppIcons.visible,
          onPressed: () =>
              context.pushReplacement(Routes.documentView(document.id)),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppButton.text(
          label: strings.walletScanDone,
          onPressed: () => context.pop(),
        ),
      ],
    );
  }
}

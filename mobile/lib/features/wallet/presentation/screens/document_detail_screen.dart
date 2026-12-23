import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/l10n/event_labels.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/time/clock.dart';
import '../../../../core/router/routes.dart';
import '../../domain/document.dart';
import '../../domain/document_event.dart';
import '../../domain/document_file.dart';
import '../../domain/document_kind_labels.dart';
import '../../domain/education_levels.dart';
import '../../domain/expiry.dart';
import '../../domain/queued_upload.dart';
import '../providers/upload_queue.dart';
import '../providers/wallet_providers.dart';
import '../widgets/capture_sheet.dart';
import '../widgets/share_sheet.dart';
import '../widgets/wallet_widgets.dart';

/// One document: what it is, when it runs out, its scans, and its links.
///
/// ## The number is hidden, and showing it is an event
///
/// What arrives with the document is `••••7781`. The full number needs a
/// second request that the server records in the owner's activity trail, so
/// this screen asks for it only when somebody presses *Show* — never on
/// build, never to populate a field they have not opened. It goes back to
/// masked when they leave, because a screen left open on a table is the
/// commonest way a number gets read by somebody else.
class DocumentDetailScreen extends ConsumerStatefulWidget {
  const DocumentDetailScreen({required this.documentId, super.key});

  final String documentId;

  @override
  ConsumerState<DocumentDetailScreen> createState() =>
      _DocumentDetailScreenState();
}

class _DocumentDetailScreenState extends ConsumerState<DocumentDetailScreen> {
  /// The revealed document, held only while this screen is on top. Never
  /// written anywhere and dropped with the widget.
  Document? _revealed;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final document = ref.watch(documentByIdProvider(widget.documentId));

    return Scaffold(
      appBar: AppTopBar(
        title: switch (document) {
          AsyncData(:final value?) => value.title,
          _ => strings.walletTitle,
        },
        showBack: true,
        actions: [
          if (document case AsyncData(value: final found?)) ...[
            AppIconButton(
              icon: AppIcons.edit,
              tooltip: strings.walletEdit,
              onPressed: () => context.push(Routes.documentEdit(found.id)),
            ),
            AppIconButton(
              icon: AppIcons.delete,
              tooltip: strings.walletDelete,
              onPressed: () => _delete(found),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
        ],
      ),
      body: SafeArea(
        child: switch (document) {
          // A detail screen opened from a stale list, or a document deleted
          // on another device. Not an error.
          AsyncData(value: null) => Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.screenH),
              child: EmptyState(
                icon: AppIcons.document,
                title: strings.walletGoneTitle,
                message: strings.walletGoneBody,
                actionLabel: strings.walletShowAll,
                onAction: () => context.pop(),
              ),
            ),
          ),
          AsyncData(value: final found?) => _Detail(
            document: _revealed?.id == found.id ? _revealed! : found,
            isRevealed: _revealed?.id == found.id,
            onReveal: () => _reveal(found),
            onHide: () => setState(() => _revealed = null),
          ),
          AsyncError(:final error) => ErrorState(
            title: strings.walletLoadFailedTitle,
            message: apiMessage(strings, error),
            onRetry: () =>
                ref.invalidate(documentByIdProvider(widget.documentId)),
          ),
          _ => const LoadingState(),
        },
      ),
    );
  }

  Future<void> _reveal(Document document) async {
    try {
      final revealed = await ref
          .read(walletActionsProvider)
          .reveal(document.id);
      if (!mounted) return;

      if (revealed == null) {
        AppSnackbar.error(context, context.strings.walletGoneTitle);
        return;
      }
      setState(() => _revealed = revealed);
    } on Object catch (error) {
      if (!mounted) return;
      // A server with no encryption key configured answers here. The
      // sentence is its own, because only it knows why.
      AppSnackbar.error(context, apiMessageIn(context, error));
    }
  }

  Future<void> _delete(Document document) async {
    final strings = context.strings;
    final confirmed = await AppDialog.confirm(
      context,
      title: strings.walletDelete,
      message: strings.walletDeleteConfirm,
      confirmLabel: strings.walletDelete,
      cancelLabel: strings.actionCancel,
      isDestructive: true,
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(walletActionsProvider).delete(document.id);
      if (!mounted) return;
      AppSnackbar.success(context, strings.walletDeleted);
      context.pop();
    } on Object catch (error) {
      if (!mounted) return;
      AppSnackbar.error(context, apiMessageIn(context, error));
    }
  }
}

class _Detail extends ConsumerWidget {
  const _Detail({
    required this.document,
    required this.isRevealed,
    required this.onReveal,
    required this.onHide,
  });

  final Document document;
  final bool isRevealed;
  final VoidCallback onReveal;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final dates = ref.watch(dateLabelsProvider);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.md,
        AppSpacing.screenH,
        AppSpacing.xxxl,
      ),
      children: [
        _Summary(document: document),
        const SizedBox(height: AppSpacing.sectionGap),

        _Facts(
          document: document,
          dates: dates,
          isRevealed: isRevealed,
          onReveal: onReveal,
          onHide: onHide,
        ),
        const SizedBox(height: AppSpacing.sectionGap),

        SectionHeader(
          title: strings.walletFilesTitle,
          actionLabel: strings.walletAddScan,
          onAction: () => CaptureSheet.show(context, document: document),
          padding: EdgeInsets.zero,
        ),
        const SizedBox(height: AppSpacing.md),
        _Files(document: document),

        const SizedBox(height: AppSpacing.sectionGap),
        SectionHeader(title: strings.walletSharesTitle, padding: EdgeInsets.zero),
        const SizedBox(height: AppSpacing.md),
        _Shares(document: document),

        const SizedBox(height: AppSpacing.sectionGap),
        SectionHeader(
          title: strings.walletActivityTitle,
          padding: EdgeInsets.zero,
        ),
        const SizedBox(height: AppSpacing.md),
        _Activity(document: document),
      ],
    );
  }
}

/// The kind, and how long is left.
class _Summary extends StatelessWidget {
  const _Summary({required this.document});

  final Document document;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return AppCard(
      child: Row(
        children: [
          Container(
            width: AppSpacing.minTouchTarget,
            height: AppSpacing.minTouchTarget,
            decoration: BoxDecoration(
              color: finance.surfaceMuted,
              borderRadius: AppRadius.smAll,
            ),
            alignment: Alignment.center,
            child: Icon(
              AppIcons.forDocumentKind(document.kind),
              size: AppIconSize.md,
              color: finance.textSecondary,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  DocumentKindLabels.of(
                    strings,
                    document.kind,
                    fallback: document.kindLabel,
                  ),
                  style: AppTypography.titleCard.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                if (document.expiryState == ExpiryState.unknown)
                  Text(
                    strings.walletExpiryNoDate,
                    style: AppTypography.bodySmall.copyWith(
                      color: finance.textSecondary,
                    ),
                  )
                else
                  ExpiryBadge(document: document),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The number, the authority, the dates and the notes.
class _Facts extends StatelessWidget {
  const _Facts({
    required this.document,
    required this.dates,
    required this.isRevealed,
    required this.onReveal,
    required this.onHide,
  });

  final Document document;
  final DateLabels dates;
  final bool isRevealed;
  final VoidCallback onReveal;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Field(
            label: strings.walletNumberLabel,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    document.hasNumber
                        ? document.documentNumber
                        : strings.walletNumberNone,
                    style: AppTypography.bodyMedium.copyWith(
                      color: document.hasNumber
                          ? finance.textPrimary
                          : finance.textTertiary,
                      // Monospaced figures so a revealed number can be read
                      // off the screen a digit at a time.
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (document.hasNumber)
                  AppButton.text(
                    label: isRevealed
                        ? strings.walletNumberHide
                        : strings.walletNumberReveal,
                    icon: isRevealed ? AppIcons.hidden : AppIcons.visible,
                    onPressed: isRevealed ? onHide : onReveal,
                  ),
              ],
            ),
          ),
          if (document.hasNumber && !isRevealed)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                // Said before they press it, not after. Somebody is
                // entitled to know that opening their own number leaves a
                // record before they decide to.
                strings.walletNumberRecorded,
                style: AppTypography.caption.copyWith(
                  color: finance.textTertiary,
                ),
              ),
            ),

          if (document.educationLevel.isNotEmpty) ...[
            const AppDivider(),
            _Field(
              label: strings.walletEducationLevel,
              child: Text(
                // The server's word wins when it sent one, which is how a
                // level this build has never heard of still reads.
                EducationLevels.of(
                  strings,
                  document.educationLevel,
                  fallback: document.educationLevelLabel,
                ),
                style: AppTypography.bodyMedium.copyWith(
                  color: finance.textPrimary,
                ),
              ),
            ),
          ],
          if (document.issuingAuthority.isNotEmpty) ...[
            const AppDivider(),
            _Field(
              label: strings.walletAuthorityLabel,
              child: Text(
                document.issuingAuthority,
                style: AppTypography.bodyMedium.copyWith(
                  color: finance.textPrimary,
                ),
              ),
            ),
          ],

          if (document.issuedOn != null) ...[
            const AppDivider(),
            _Field(
              label: strings.walletIssuedLabel,
              child: Text(
                dates.full(document.issuedOn!),
                style: AppTypography.bodyMedium.copyWith(
                  color: finance.textPrimary,
                ),
              ),
            ),
          ],

          if (document.expiresOn != null) ...[
            const AppDivider(),
            _Field(
              label: strings.walletExpiresLabel,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      dates.full(document.expiresOn!),
                      style: AppTypography.bodyMedium.copyWith(
                        color: finance.textPrimary,
                      ),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      strings.walletRemindDays(document.remindDaysBefore),
                      textAlign: TextAlign.end,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption.copyWith(
                        color: finance.textTertiary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (document.notes.isNotEmpty) ...[
            const AppDivider(),
            _Field(
              label: strings.walletNotesLabel,
              child: Text(
                document.notes,
                style: AppTypography.bodySmall.copyWith(
                  color: finance.textSecondary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.label.copyWith(
            color: context.finance.textSecondary,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        child,
      ],
    );
  }
}

/// The scans, plus whatever is still on its way up.
class _Files extends ConsumerWidget {
  const _Files({required this.document});

  final Document document;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final files = ref.watch(documentFilesProvider(document.id));
    final uploads = ref.watch(uploadsForDocumentProvider(document.id));
    final queue = ref.read(uploadQueueProvider.notifier);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // In flight first: these are the ones somebody is waiting on.
          // Everything that is not stored yet. A stored one has become a
          // real file in the list below, and showing both would count it
          // twice.
          for (final upload in uploads.where(
            (upload) => upload.state != UploadState.stored,
          ))
            UploadTile(
              upload: upload,
              onRetry: () => queue.retry(upload.id),
              onDiscard: () => queue.remove(upload.id),
            ),

          switch (files) {
            AsyncData(:final value) when value.isEmpty && uploads.isEmpty =>
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.walletNoScansTitle,
                      style: AppTypography.bodySmall.copyWith(
                        color: context.finance.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppButton.outlined(
                      label: strings.walletAddScan,
                      icon: AppIcons.camera,
                      onPressed: () =>
                          CaptureSheet.show(context, document: document),
                    ),
                  ],
                ),
              ),
            AsyncData(:final value) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final file in value)
                  _FileRow(document: document, file: file),
                if (value.any((file) => file.isStored)) ...[
                  const SizedBox(height: AppSpacing.md),
                  AppButton.outlined(
                    label: strings.walletShowScan,
                    icon: AppIcons.documentScan,
                    onPressed: () =>
                        context.push(Routes.documentScans(document.id)),
                  ),
                ],
                if (missingSidesSentence(strings, document)
                    case final sentence?) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    sentence,
                    style: AppTypography.caption.copyWith(
                      color: context.finance.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
            AsyncError(:final error) => Text(
              apiMessage(strings, error),
              style: AppTypography.bodySmall.copyWith(
                color: context.finance.expenseText,
              ),
            ),
            _ => const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Skeleton(height: 48, radius: AppRadius.sm),
            ),
          },
        ],
      ),
    );
  }
}

class _FileRow extends ConsumerWidget {
  const _FileRow({required this.document, required this.file});

  final Document document;
  final DocumentFile file;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;

    return InkWell(
      onTap: () => context.push(Routes.documentFile(document.id, file.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          children: [
            Icon(
              file.isPdf ? AppIcons.pdf : AppIcons.document,
              size: AppIconSize.md,
              color: finance.textSecondary,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    scanWeight(strings, file),
                    style: AppTypography.bodySmall.copyWith(
                      color: finance.textPrimary,
                    ),
                  ),
                  if (file.side.isStated || file.ocrState != OcrState.none) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xxs,
                      children: [
                        if (file.side.isStated)
                          AppBadge(label: file.side.label(strings)),
                        if (file.ocrState != OcrState.none)
                          OcrBadge(state: file.ocrState),
                      ],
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

/// What has happened to this document.
///
/// ## Why it is on the screen at all
///
/// The server has recorded every reveal, every scan and every link since
/// Stage 3, and a trail nobody can read protects nobody: the reason to keep
/// one is so that the person who holds the document can notice an opening
/// they did not make.
///
/// Each row is a sentence the **server** wrote, in the reader's language —
/// see `DocumentEvent`. There is no free-text column on an audit row, so
/// there is nothing here that could leak the thing being audited.
class _Activity extends ConsumerWidget {
  const _Activity({required this.document});

  final Document document;

  /// How many to show without a screen of its own. Enough to notice
  /// something, not enough to scroll past the rest of the document.
  static const int shown = 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final dates = ref.watch(dateLabelsProvider);
    final today = ref.watch(clockProvider)();
    final history = ref.watch(documentActivityProvider(document.id));

    return AppCard(
      child: switch (history) {
        AsyncData(:final value) when value.isEmpty => Text(
          strings.walletActivityEmpty,
          style: AppTypography.bodySmall.copyWith(
            color: finance.textSecondary,
          ),
        ),
        AsyncData(:final value) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final event in value.take(shown))
              _Event(event: event, dates: dates, today: today),
          ],
        ),
        AsyncError(:final error) => Text(
          apiMessage(strings, error),
          style: AppTypography.bodySmall.copyWith(color: finance.expenseText),
        ),
        _ => const Skeleton(height: 48, radius: AppRadius.sm),
      },
    );
  }
}

class _Event extends StatelessWidget {
  const _Event({required this.event, required this.dates, required this.today});

  final DocumentEvent event;
  final DateLabels dates;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          Icon(
            event.isReveal
                ? AppIcons.visible
                : event.isShare
                ? AppIcons.link
                : AppIcons.document,
            size: AppIconSize.sm,
            color: event.isReveal ? finance.warningText : finance.textTertiary,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              // **The reader's language, not the server's** (Stage 31,
              // risk R78). `event.label` is the server's English — a
              // Django enum label, with no `Accept-Language` anywhere
              // near it — so showing it put an English history on a
              // Kiswahili screen. The label is kept as the fallback for
              // an event a newer server records and this build has never
              // heard of.
              EventLabels.of(strings, event.event, fallback: event.label),
              style: AppTypography.bodySmall.copyWith(
                color: finance.textPrimary,
              ),
            ),
          ),
          Flexible(
            child: Text(
              event.sourceAddress.isEmpty
                  ? dates.rowLabel(event.at, today)
                  : '${dates.rowLabel(event.at, today)}'
                        ' · ${strings.activityFrom(event.sourceAddress)}',
              textAlign: TextAlign.end,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.caption.copyWith(
                color: finance.textTertiary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The links made for this document, and the button that makes another.
class _Shares extends ConsumerWidget {
  const _Shares({required this.document});

  final Document document;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final shares = ref.watch(documentSharesProvider(document.id));

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (shares case AsyncData(:final value)) ...[
            if (value.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: Text(
                  strings.walletSharesEmpty,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              )
            else
              for (final share in value)
                ShareRow(document: document, share: share),
          ],

          const SizedBox(height: AppSpacing.sm),
          AppButton.outlined(
            label: strings.walletShareCreate,
            icon: AppIcons.share,
            onPressed: () => ShareSheet.show(context, document: document),
          ),
        ],
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import '../../../account/domain/storage_usage.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../domain/document.dart';
import '../../domain/document_file.dart';
import '../../domain/document_kind_labels.dart';
import '../../domain/expiry.dart';
import '../../domain/queued_upload.dart';

/// How long a document has left, stated in words and colour.
///
/// The state is the **server's**, and this widget only chooses a tone for
/// it — the arithmetic lives in `backend/wallet/expiry.py` and a Dart file
/// subtracting two dates to colour this badge would be the same defect as
/// one adding two amounts.
///
/// [ExpiryState.unknown] renders nothing at all. A birth certificate has
/// nothing to say about expiry, and a grey "unknown" chip on every row that
/// never expires is noise pretending to be information.
class ExpiryBadge extends StatelessWidget {
  const ExpiryBadge({required this.document, super.key, this.compact = false});

  final Document document;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final state = document.expiryState;
    if (state == ExpiryState.unknown) return const SizedBox.shrink();

    final strings = context.strings;

    return StatusIndicator(
      // The sentence, not the state, when there is room: "Expires in 21
      // days" is what somebody needs; "Renew soon" is what it means.
      label: compact
          ? state.label(strings)
          : state.sentence(strings, document.daysUntilExpiry),
      tone: switch (state) {
        ExpiryState.valid => StatusTone.success,
        ExpiryState.expiringSoon => StatusTone.warning,
        ExpiryState.expired => StatusTone.error,
        ExpiryState.unknown => StatusTone.info,
      },
      compact: compact,
    );
  }
}

/// Whether a scan has been read, stated the same way.
class OcrBadge extends StatelessWidget {
  const OcrBadge({required this.state, super.key, this.compact = true});

  final OcrState state;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    // Nobody has asked, which is the ordinary state and not worth a chip.
    if (state == OcrState.none) return const SizedBox.shrink();

    return StatusIndicator(
      label: state.label(context.strings),
      tone: switch (state) {
        OcrState.queued || OcrState.running => StatusTone.pending,
        OcrState.done => StatusTone.success,
        OcrState.failed => StatusTone.error,
        OcrState.unsupported => StatusTone.info,
        OcrState.none => StatusTone.info,
      },
      compact: compact,
    );
  }
}

/// One document, as a row in the list.
///
/// What it shows is what somebody scans a list for: what the thing is, what
/// they called it, and whether it needs attention. The number is **not**
/// here, masked or otherwise — a list of cards showing even the last four
/// digits of nine identity numbers is a list worth stealing, and the reveal
/// is one document at a time and recorded.
class DocumentCard extends StatelessWidget {
  const DocumentCard({required this.document, required this.onTap, super.key});

  final Document document;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    // Collapsed to one line before it is measured: a note is a text area
    // and the first line of one is often blank, so `maxLines: 1` alone
    // would show an empty row for a note that plainly has words in it.
    final noted = document.notes.replaceAll(RegExp(r'\s+'), ' ').trim();

    return AppCard(
      onTap: onTap,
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
                  document.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleCard.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  // The kind, then how many scans: the two facts that tell
                  // somebody whether this row is the one they wanted.
                  '${DocumentKindLabels.of(context.strings, document.kind, fallback: document.kindLabel)}'
                  ' · ${strings.walletFileCount(document.fileCount)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
                // **What the owner wrote**, when they wrote anything.
                //
                // The note was reachable and invisible: a field on the form
                // and a row on the detail screen, with nothing in the list
                // to say a document had one. So *collect the transcript in
                // January* could only be found by opening every document
                // until it turned up.
                //
                // Only for documents that have one, so a wallet of plain
                // IDs keeps the two-line row it had, and one line only —
                // this is a hint that there is a note and roughly what it
                // says, not the note.
                if (noted.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Row(
                    children: [
                      Icon(
                        AppIcons.note,
                        size: AppIconSize.sm,
                        color: finance.textTertiary,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          noted,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption.copyWith(
                            color: finance.textTertiary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],

                if (document.expiryState != ExpiryState.unknown) ...[
                  const SizedBox(height: AppSpacing.sm),
                  ExpiryBadge(document: document),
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
    );
  }
}

/// Which kinds the list is filtered to.
///
/// The kinds come from the server, so a build talking to a newer one offers
/// its tenth kind without being rebuilt.
class KindFilterBar extends StatelessWidget {
  const KindFilterBar({
    required this.kinds,
    required this.selected,
    required this.onSelected,
    required this.onlyExpiring,
    required this.onExpiringChanged,
    super.key,
  });

  final List<DocumentKind> kinds;
  final String? selected;
  final ValueChanged<String?> onSelected;
  final bool onlyExpiring;
  final ValueChanged<bool> onExpiringChanged;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenH),
      child: Row(
        children: [
          // First, and separate from the kinds, because it answers a
          // different question: not "what kind" but "what needs doing".
          _Chip(
            label: strings.walletFilterExpiring,
            icon: AppIcons.warning,
            isSelected: onlyExpiring,
            onTap: () => onExpiringChanged(!onlyExpiring),
          ),
          const SizedBox(width: AppSpacing.sm),
          _Chip(
            label: strings.walletFilterAll,
            isSelected: selected == null,
            onTap: () => onSelected(null),
          ),
          for (final kind in kinds) ...[
            const SizedBox(width: AppSpacing.sm),
            _Chip(
              label: DocumentKindLabels.of(
                strings,
                kind.id,
                fallback: kind.label,
              ),
              isSelected: selected == kind.id,
              onTap: () => onSelected(kind.id),
            ),
          ],
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: isSelected ? finance.infoSurface : finance.surfaceMuted,
        borderRadius: AppRadius.badgeAll,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.badgeAll,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: AppIconSize.sm,
                    color: isSelected
                        ? finance.infoText
                        : finance.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                ],
                Text(
                  label,
                  style: AppTypography.bodySmall.copyWith(
                    color: isSelected ? finance.infoText : finance.textSecondary,
                    fontWeight: isSelected
                        ? AppTypography.medium
                        : AppTypography.regular,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How much of the allowance is gone.
///
/// Every figure is the server's, [StorageUsage.portionUsed] included. The
/// warning appears at four fifths, which is the server's threshold too, so
/// the meter and the refusal agree about when space is a problem.
class StorageMeter extends StatelessWidget {
  const StorageMeter({required this.usage, super.key});

  final StorageUsage usage;

  @override
  Widget build(BuildContext context) {
    // A server that does not report a quota says nothing rather than
    // drawing an empty meter, which would claim the account is unused.
    if (!usage.isKnown) return const SizedBox.shrink();

    final finance = context.finance;
    final strings = context.strings;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.walletStorageTitle,
                  style: AppTypography.label.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ),
              // Flexible: "3.4 MB of 100 MB" fits a phone at ordinary text
              // size and does not at twice it.
              Flexible(
                child: Text(
                  strings.walletStorageUsed(
                    readableBytes(strings, usage.usedBytes),
                    readableBytes(strings, usage.quotaBytes),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          AppProgressBar(
            value: usage.portionUsed,
            color: usage.isFull
                ? finance.expense
                : usage.isNearlyFull
                ? finance.warning
                : finance.info,
            semanticLabel: strings.walletStorageUsed(
              readableBytes(strings, usage.usedBytes),
              readableBytes(strings, usage.quotaBytes),
            ),
          ),
          // What the figure is counting, since Stage 14: a recording
          // spends this allowance too, so a meter on a screen full of
          // documents would otherwise invite somebody to wonder which
          // document was taking 90 MB. A line of its own rather than a
          // longer title — the title is also the semantic label, and a
          // screen reader should not have to hear the explanation every
          // time it reads the figure.
          const SizedBox(height: AppSpacing.xxs),
          Text(
            strings.walletStorageWhat,
            style: AppTypography.caption.copyWith(
              color: finance.textTertiary,
            ),
          ),
          if (usage.isFull || usage.isNearlyFull) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              usage.isFull
                  ? strings.walletStorageFull
                  : strings.walletStorageNearlyFull,
              style: AppTypography.caption.copyWith(
                color: usage.isFull ? finance.expenseText : finance.warningText,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// *The back has not been added yet*, or nothing at all.
///
/// Release 2 Phase R. Null for a document with no faces worth asking about
/// and for one that has both, which is the same answer to a screen: there is
/// nothing left to ask for. The three sentences rather than one assembled
/// from a list, because Kiswahili does not join two nouns the way English
/// does and a built-up phrase is the shape that reads as machine output.
String? missingSidesSentence(AppStrings strings, Document? document) {
  final missing = document?.missingSides ?? const <ScanSide>[];
  if (missing.isEmpty) return null;

  if (missing.length > 1) return strings.walletBothSidesMissing;

  return switch (missing.single) {
    ScanSide.front => strings.walletFrontMissing,
    ScanSide.back => strings.walletBackMissing,
    ScanSide.unstated => null,
  };
}

/// A byte count somebody can read.
///
/// ## Why this is not Rule 1's arithmetic
///
/// It is a *format*, the same as putting a thousands separator in an amount.
/// No decision is made from it and nothing is derived: the server sends
/// `byte_size` and `quota_bytes`, and every judgement about them —
/// `portion_used`, `remaining_bytes`, whether an upload is refused —
/// arrives already made. This turns one of those integers into a phrase.
///
/// Decimal megabytes, matching `quota.py`'s own arithmetic, so the meter and
/// the refusal describe the same 10 MB.
/// What a scan's size line says — which is not always a size.
///
/// Phase 2 close-out, risk **R94**, found by running the app against a real
/// server rather than by a test.
///
/// A `DocumentFile` row exists from the moment a ticket is issued, and its
/// `byteSize` until the bytes arrive is **the number the client declared**
/// when asking for the ticket. Both screens that list a scan rendered that
/// number through `readableBytes` with no condition, so an upload that
/// never happened read as a file you have — at a size nobody had measured,
/// in the same type and position as the measured one beside it.
///
/// The server distinguishes them in three fields at once (`upload_state`,
/// `is_stored`, an empty `checksum_sha256`); the app read none of them.
///
/// It is the shape risk **R50** settled for a recording's length:
/// *`measured_duration_ms` is null when the container does not say, which
/// is how a reader tells a figure from a claim.* A wallet owes its owner
/// the same distinction.
///
/// Narrow in practice — a ticketed row lives only while an upload is in
/// flight or after one was interrupted, and `retention`'s `orphan_uploads`
/// sweep removes it within a day — and wrong in the direction that matters,
/// because the thing being overstated is whether somebody still has their
/// identity document.
String scanWeight(AppStrings strings, DocumentFile file) =>
    file.isStored
        ? readableBytes(strings, file.byteSize)
        : strings.walletScanNotUploaded;

String readableBytes(AppStrings strings, int bytes) {
  if (bytes < 1024) return strings.walletBytes(bytes);
  if (bytes < 1024 * 1024) {
    return strings.walletKilobytes((bytes / 1024).round());
  }

  final megabytes = bytes / (1024 * 1024);
  // One decimal below ten, none above: "1.4 MB" is useful and "412.3 MB" is
  // three characters of noise.
  return strings.walletMegabytes(
    megabytes < 10 ? megabytes.toStringAsFixed(1) : megabytes.round().toString(),
  );
}

/// One scan on its way up, with whatever it needs from the person.
class UploadTile extends StatelessWidget {
  const UploadTile({
    required this.upload,
    required this.onRetry,
    required this.onDiscard,
    super.key,
  });

  final QueuedUpload upload;
  final VoidCallback onRetry;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          SizedBox(
            width: AppIconSize.md,
            child: upload.state == UploadState.sending
                ? SizedBox(
                    width: AppIconSize.sm,
                    height: AppIconSize.sm,
                    child: CircularProgressIndicator(
                      strokeWidth: AppStroke.spinner,
                      color: finance.info,
                    ),
                  )
                : Icon(
                    switch (upload.state) {
                      UploadState.stored => AppIcons.success,
                      UploadState.waiting => AppIcons.pending,
                      _ => AppIcons.warning,
                    },
                    size: AppIconSize.sm,
                    color: switch (upload.state) {
                      UploadState.stored => finance.successText,
                      UploadState.waiting => finance.textSecondary,
                      _ => finance.warningText,
                    },
                  ),
          ),
          const SizedBox(width: AppSpacing.md),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  upload.documentTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
                Text(
                  // The server's own sentence when there is one, because it
                  // says which rule was broken; the state otherwise.
                  upload.message.isEmpty
                      ? upload.state.label(strings)
                      : upload.message,
                  style: AppTypography.caption.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ],
            ),
          ),

          if (upload.state.canRetry && upload.hasBytes)
            AppButton.text(label: strings.walletUploadRetry, onPressed: onRetry),
          if (upload.state.isFinished)
            AppIconButton(
              icon: AppIcons.close,
              tooltip: strings.walletUploadDiscard,
              onPressed: onDiscard,
            ),
        ],
      ),
    );
  }
}

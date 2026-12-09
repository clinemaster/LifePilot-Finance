import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../wallet/domain/document.dart';
import '../../../wallet/domain/document_kind_labels.dart';
import '../../../wallet/presentation/providers/wallet_providers.dart';
import '../../../wallet/presentation/widgets/wallet_widgets.dart';
import '../providers/notes_providers.dart';

/// Attaching a wallet document to a note.
///
/// ## Why this reaches into the wallet
///
/// Decision **D73**: attachments are wallet documents and nothing else, so
/// the list to choose from is the wallet's own. This is the only place in
/// the app where one feature reads another's repository, and it is the
/// alternative to a second upload path, a second OCR path and a second
/// quota.
///
/// What it shows is the wallet's own `DocumentCard`, because a document
/// should look the same wherever it is — and because that card already
/// knows not to show a number.
abstract final class AttachSheet {
  const AttachSheet._();

  static Future<void> show(BuildContext context, {required String noteId}) =>
      AppBottomSheet.show<void>(
        context,
        title: context.strings.noteAttach,
        child: _Documents(noteId: noteId),
      );
}

class _Documents extends ConsumerWidget {
  const _Documents({required this.noteId});

  final String noteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final documents = ref.watch(documentListProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: switch (documents) {
        AsyncData(:final value) when value.hasNothingYet => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              strings.noteAttachEmptyWallet,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            AppButton.outlined(
              label: strings.walletAdd,
              icon: AppIcons.add,
              onPressed: () {
                Navigator.of(context).pop();
                context.push(Routes.documentNew);
              },
            ),
          ],
        ),
        AsyncData(:final value) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final document in value.documents.take(_shown)) ...[
              _Row(
                document: document,
                onTap: () => _attach(context, ref, document),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
          ],
        ),
        AsyncError(:final error) => Text(
          apiMessage(strings, error),
          style: AppTypography.bodySmall.copyWith(color: finance.expenseText),
        ),
        _ => const Skeleton(height: 72, radius: AppRadius.card),
      },
    );
  }

  /// How many documents a sheet offers before it is a list that wants a
  /// screen. Somebody with more than this attaches from the wallet side,
  /// which Stage 12's navigation makes the obvious route.
  static const int _shown = 8;

  Future<void> _attach(
    BuildContext context,
    WidgetRef ref,
    Document document,
  ) async {
    final strings = context.strings;
    Navigator.of(context).pop();

    try {
      await ref.read(noteActionsProvider).attach(noteId, document.id);
    } on Object catch (error) {
      if (context.mounted) {
        AppSnackbar.error(context, apiMessageIn(context, error));
      }
      return;
    }
    if (context.mounted) AppSnackbar.success(context, strings.noteSaved);
  }
}

/// One document to choose. Deliberately small: a kind, a name, and
/// whether it needs attention — never a number, masked or otherwise.
class _Row extends StatelessWidget {
  const _Row({required this.document, required this.onTap});

  final Document document;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          children: [
            Icon(
              AppIcons.forDocumentKind(document.kind),
              size: AppIconSize.md,
              color: finance.textSecondary,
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
                    style: AppTypography.bodyMedium.copyWith(
                      color: finance.textPrimary,
                    ),
                  ),
                  Text(
                    DocumentKindLabels.of(
                      strings,
                      document.kind,
                      fallback: document.kindLabel,
                    ),
                    style: AppTypography.caption.copyWith(
                      color: finance.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            ExpiryBadge(document: document, compact: true),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/locale_providers.dart';
import '../../../../core/l10n/strings.dart';
import '../../domain/document.dart';
import '../../domain/document_share.dart';
import '../providers/wallet_providers.dart';

/// Making a link somebody without an account can open.
///
/// ## What the sheet says before it makes one
///
/// That anyone holding the link can see the document until it expires, and
/// that the number is never on it. Both are true of the server's behaviour
/// rather than claims this screen makes: a share serves the *files*, and the
/// document number is not in what it serves.
///
/// ## The token exists for one moment
///
/// The server stores a hash and cannot produce the token again. So the
/// created link is shown once, with a copy button and a sentence saying so,
/// and nothing in the app writes it down. A screen that cached it "for
/// convenience" would be re-creating the secret the server deliberately
/// threw away.
abstract final class ShareSheet {
  const ShareSheet._();

  static Future<void> show(BuildContext context, {required Document document}) =>
      AppBottomSheet.show<void>(
        context,
        title: context.strings.walletShareTitle,
        child: _ShareForm(document: document),
      );
}

class _ShareForm extends ConsumerStatefulWidget {
  const _ShareForm({required this.document});

  final Document document;

  @override
  ConsumerState<_ShareForm> createState() => _ShareFormState();
}

class _ShareFormState extends ConsumerState<_ShareForm> {
  ShareDuration _duration = ShareDuration.aDay;
  bool _onceOnly = false;
  bool _isWorking = false;

  /// The created link, held for as long as this sheet is open and no longer.
  DocumentShare? _made;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final made = _made;

    if (made != null) return _Created(share: made);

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
          Text(
            strings.walletShareExplain,
            style: AppTypography.bodySmall.copyWith(
              color: finance.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),

          Text(
            strings.walletShareFor,
            style: AppTypography.label.copyWith(color: finance.textSecondary),
          ),
          const SizedBox(height: AppSpacing.sm),
          // A few spans rather than a number field: these are the answers
          // people want, and every one of them is inside the server's
          // ceiling by construction — so the picker cannot be refused.
          for (final duration in ShareDuration.values)
            _Choice(
              label: duration.label(strings),
              isSelected: _duration == duration,
              onTap: _isWorking
                  ? null
                  : () => setState(() => _duration = duration),
            ),

          const AppDivider(),
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.walletShareOnce,
                  style: AppTypography.bodyMedium.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
              ),
              Switch.adaptive(
                value: _onceOnly,
                onChanged: _isWorking
                    ? null
                    : (value) => setState(() => _onceOnly = value),
              ),
            ],
          ),

          const SizedBox(height: AppSpacing.lg),
          AppButton.primary(
            label: strings.walletShareCreate,
            icon: AppIcons.link,
            isLoading: _isWorking,
            onPressed: _isWorking ? null : _create,
          ),
        ],
      ),
    );
  }

  Future<void> _create() async {
    setState(() => _isWorking = true);

    try {
      final share = await ref.read(walletActionsProvider).share(
        widget.document.id,
        duration: _duration,
        // Absent rather than null when there is no cap, which is what the
        // server reads as "as often as you like".
        maxViews: _onceOnly ? 1 : null,
      );
      if (!mounted) return;
      setState(() {
        _made = share;
        _isWorking = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _isWorking = false);
      AppSnackbar.error(context, apiMessageIn(context, error));
    }
  }
}

/// One of the spans, tapped rather than radioed.
///
/// The check sits where a radio would, which is the pattern the rest of
/// this app uses for a short list of exclusive choices.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: Row(
            children: [
              Icon(
                isSelected ? AppIcons.success : AppIcons.pending,
                size: AppIconSize.sm,
                color: isSelected ? finance.infoText : finance.textTertiary,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  label,
                  style: AppTypography.bodyMedium.copyWith(
                    color: finance.textPrimary,
                    fontWeight: isSelected
                        ? AppTypography.medium
                        : AppTypography.regular,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The link, shown once.
class _Created extends StatelessWidget {
  const _Created({required this.share});

  final DocumentShare share;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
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
          Row(
            children: [
              Icon(
                AppIcons.success,
                size: AppIconSize.sm,
                color: finance.successText,
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                strings.walletShareCreated,
                style: AppTypography.titleCard.copyWith(
                  color: finance.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            strings.walletShareCopyNow,
            style: AppTypography.bodySmall.copyWith(
              color: finance.warningText,
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: finance.surfaceMuted,
              borderRadius: AppRadius.smAll,
            ),
            child: Text(
              share.path ?? '',
              style: AppTypography.caption.copyWith(color: finance.textPrimary),
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          AppButton.primary(
            label: strings.walletShareCopy,
            icon: AppIcons.copy,
            onPressed: () async {
              // The path, as the server gave it. Nothing here builds a URL:
              // where the server is reachable from is not something the app
              // can know, and a guessed host would produce a link that
              // works on the phone that made it and nowhere else.
              await Clipboard.setData(ClipboardData(text: share.path ?? ''));
              if (context.mounted) {
                AppSnackbar.success(context, strings.walletShareCopied);
              }
            },
          ),
        ],
      ),
    );
  }
}

/// One link in the list on the detail screen.
class ShareRow extends ConsumerWidget {
  const ShareRow({required this.document, required this.share, super.key});

  final Document document;
  final DocumentShare share;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final dates = ref.watch(dateLabelsProvider);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          Icon(
            share.isActive ? AppIcons.link : AppIcons.linkOff,
            size: AppIconSize.md,
            color: share.isActive ? finance.infoText : finance.textTertiary,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  share.state.label(strings),
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
                // The date and the count on one line of their own rather
                // than beside the state. Side by side they overflowed a
                // 393px phone in English and had no chance in Kiswahili,
                // which runs about a third longer.
                Text(
                  '${strings.walletShareExpiresAt(dates.full(share.expiresAt))}'
                  ' · ${strings.walletShareOpenedCount(share.viewCount)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (share.isActive)
            AppIconButton(
              icon: AppIcons.linkOff,
              tooltip: strings.walletShareRevoke,
              onPressed: () => _revoke(context, ref),
            ),
        ],
      ),
    );
  }

  Future<void> _revoke(BuildContext context, WidgetRef ref) async {
    final strings = context.strings;

    try {
      await ref
          .read(walletActionsProvider)
          .revokeShare(document.id, share.id);
      if (context.mounted) {
        AppSnackbar.success(context, strings.walletShareRevoked2);
      }
    } on Object catch (error) {
      if (context.mounted) {
        AppSnackbar.error(context, apiMessageIn(context, error));
      }
    }
  }
}

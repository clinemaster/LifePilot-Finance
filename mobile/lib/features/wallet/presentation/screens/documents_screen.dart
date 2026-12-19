import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../account/presentation/providers/account_providers.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/api/failure_message.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../domain/document.dart';
import '../../domain/queued_upload.dart';
import '../providers/upload_queue.dart';
import '../providers/wallet_providers.dart';
import '../widgets/upload_queue_sheet.dart';
import '../widgets/wallet_widgets.dart';

/// Everything the account holds, soonest to expire first.
///
/// ## Why that order and not alphabetical
///
/// The question that brings somebody here is usually "where is my licence",
/// and search answers that in two taps. The question they did not come with
/// is the one worth putting in front of them: *the licence expired seven
/// weeks ago*. So the list is ordered by what needs doing — the server's
/// ordering, not a sort applied here — and the renewal chip narrows it to
/// exactly that.
///
/// ## What is not on this screen
///
/// No numbers, masked or otherwise. A list showing the last four digits of
/// nine identity documents is a screenshot worth stealing, and the reveal
/// belongs on one document at a time where it can be recorded.
class DocumentsScreen extends ConsumerWidget {
  const DocumentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final page = ref.watch(documentListProvider);
    final filter = ref.watch(walletFilterProvider);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.walletTitle,
        showBack: true,
        actions: [
          const _QueueButton(),
          // **Scanning first, typing second.** The thing somebody comes to
          // My Wallet to do is put a card in it, and until this existed
          // that meant filling in a form and then attaching a photograph
          // to the record it made. The form is still here and is still one
          // tap away — the same arrangement voice-first made for a
          // transaction, where `/transactions/new` did not move and simply
          // stopped being what the button pointed at.
          AppIconButton(
            icon: AppIcons.documentScan,
            tooltip: strings.walletScanStart,
            onPressed: () => context.push(
              Routes.documentScanOfKind(
                ref.read(walletFilterProvider).kind ?? '',
              ),
            ),
          ),
          AppIconButton(
            icon: AppIcons.add,
            tooltip: strings.walletAdd,
            onPressed: () => context.push(Routes.documentNew),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenH,
                AppSpacing.md,
                AppSpacing.screenH,
                AppSpacing.md,
              ),
              child: SearchField(
                hint: strings.walletSearchHint,
                onChanged: ref.read(walletFilterProvider.notifier).search,
              ),
            ),

            // The kinds come from the server, so this bar is empty for a
            // moment on a cold start rather than showing a guessed list.
            switch (ref.watch(documentKindsProvider)) {
              AsyncData(:final value) => KindFilterBar(
                kinds: value,
                selected: filter.kind,
                onSelected: ref.read(walletFilterProvider.notifier).byKind,
                onlyExpiring: filter.expiringWithinDays != null,
                onExpiringChanged: ref
                    .read(walletFilterProvider.notifier)
                    .onlyNeedingAttention,
              ),
              _ => const SizedBox(height: AppSpacing.minTouchTarget),
            },

            const SizedBox(height: AppSpacing.md),

            Expanded(
              child: switch (page) {
                AsyncData(:final value) when value.hasNothingYet =>
                  filter.isFiltered
                      ? _NoMatches(onClear: () => ref
                            .read(walletFilterProvider.notifier)
                            .clear())
                      : const _Empty(),
                AsyncData(:final value) => _List(page: value),
                AsyncError(:final error) => ErrorState(
                  title: strings.walletLoadFailedTitle,
                  message: apiMessage(strings, error),
                  onRetry: () => ref.invalidate(documentListProvider),
                ),
                _ => const _Loading(),
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _List extends ConsumerWidget {
  const _List({required this.page});

  final DocumentPage page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usage = ref.watch(storageUsageProvider);

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(documentListProvider),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenH,
          0,
          AppSpacing.screenH,
          AppSpacing.xxxl,
        ),
        children: [
          for (final document in page.documents) ...[
            DocumentCard(
              document: document,
              onTap: () => context.push(Routes.documentDetail(document.id)),
              // **Show** goes straight to the pages, skipping the detail
              // screen. Only when there is something to show: a document
              // with no scans would offer a viewer of nothing.
              onShow: document.fileCount == 0
                  ? null
                  : () => context.push(Routes.documentView(document.id)),
            ),
            const SizedBox(height: AppSpacing.cardGap),
          ],

          // Last, not first. The meter matters when somebody is nearly out
          // of room, and putting it above the documents would make every
          // visit start with housekeeping.
          const SizedBox(height: AppSpacing.sectionGap),
          if (usage case AsyncData(:final value)) StorageMeter(usage: value),
        ],
      ),
    );
  }
}

/// How many scans are still going up, and a way into the list of them.
///
/// Only when there is something to say. A permanent badge showing zero is a
/// control that teaches people to ignore it.
class _QueueButton extends ConsumerWidget {
  const _QueueButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uploads = ref.watch(uploadQueueProvider);
    final unfinished = uploads.where((u) => !u.state.isFinished).length;
    final needsAttention = uploads.any(
      (u) => u.state == UploadState.failed || u.state == UploadState.refused,
    );

    if (uploads.isEmpty) return const SizedBox.shrink();

    return AppIconButton(
      icon: needsAttention ? AppIcons.warning : AppIcons.upload,
      tooltip: context.strings.walletUploadPending(unfinished),
      color: needsAttention ? context.finance.warningText : null,
      onPressed: () => UploadQueueSheet.show(context),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.screenH),
              child: EmptyState(
                icon: AppIcons.documentScan,
                title: context.strings.walletEmptyTitle,
                message: context.strings.walletEmptyBody,
                // The scanner, not the form. An empty wallet is the one
                // screen where the next step is unambiguous, and it used
                // to lead to a text field.
                actionLabel: context.strings.walletScanStart,
                onAction: () => context.push(Routes.documentScan),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoMatches extends StatelessWidget {
  const _NoMatches({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.screenH),
        child: EmptyState(
          icon: AppIcons.search,
          title: context.strings.walletNoMatchesTitle,
          message: context.strings.walletNoMatchesBody,
          actionLabel: context.strings.walletShowAll,
          onAction: onClear,
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return const SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.screenH),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Skeleton(height: 88, radius: AppRadius.card),
          SizedBox(height: AppSpacing.md),
          Skeleton(height: 88, radius: AppRadius.card),
          SizedBox(height: AppSpacing.md),
          Skeleton(height: 88, radius: AppRadius.card),
        ],
      ),
    );
  }
}

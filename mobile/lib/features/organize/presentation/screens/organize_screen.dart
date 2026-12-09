import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design_system/design_system.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/router/routes.dart';
import '../../../notes/presentation/providers/notes_providers.dart';
import '../../../meetings/presentation/providers/meetings_providers.dart';
import '../../../wallet/presentation/providers/wallet_providers.dart';

/// The things this product keeps that are not money.
///
/// ## Why a hub, and why now
///
/// Decision **D69** gives this an **Organize tab** in Stage 12, beside
/// Home, Finance and the Assistant. That stage rearranges navigation,
/// which is a change nobody has approved yet — so this is the same screen
/// reached from one button in the dashboard header, and Stage 12 promotes
/// it to a tab with a router change rather than new UI.
///
/// The alternative was a fifth icon in the dashboard header for every
/// module. Two is already a lot for a header, three is a toolbar, and the
/// directive asks for dashboards that are not crowded.
///
/// ## What each row says
///
/// How much is in it, and whether anything needs attention — because a
/// hub whose rows say only their own names is a menu, and a menu is one
/// more tap for no information.
class OrganizeScreen extends ConsumerWidget {
  const OrganizeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;

    return Scaffold(
      appBar: AppTopBar(title: strings.organizeTitle, showBack: true),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.md,
            AppSpacing.screenH,
            AppSpacing.xxxl,
          ),
          children: [
            Text(
              strings.organizeSubtitle,
              style: AppTypography.bodySmall.copyWith(
                color: finance.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.sectionGap),

            _Module(
              icon: AppIcons.document,
              title: strings.organizeWallet,
              why: strings.organizeWalletWhy,
              summary: _walletSummary(ref, strings),
              onTap: () => context.push(Routes.documents),
            ),
            const SizedBox(height: AppSpacing.md),

            _Module(
              icon: AppIcons.note,
              title: strings.organizeNotes,
              why: strings.organizeNotesWhy,
              summary: _notesSummary(ref, strings),
              onTap: () => context.push(Routes.notes),
            ),
            const SizedBox(height: AppSpacing.md),

            // Phase 2 Stage 11. Third and last, which is also the order
            // the modules arrived in and the order of how often somebody
            // opens them.
            _Module(
              icon: AppIcons.meeting,
              title: strings.organizeMeetings,
              why: strings.organizeMeetingsWhy,
              summary: _meetingsSummary(ref, strings),
              onTap: () => context.push(Routes.recordings),
            ),
          ],
        ),
      ),
    );
  }

  /// What the wallet row says, from figures the server worked out.
  String? _walletSummary(WidgetRef ref, AppStrings strings) =>
      switch (ref.watch(documentListProvider)) {
        AsyncData(:final value) => strings.walletFileCount(value.total),
        _ => null,
      };

  String? _notesSummary(WidgetRef ref, AppStrings strings) =>
      switch (ref.watch(noteListProvider)) {
        AsyncData(:final value) => strings.notesCount(value.total),
        _ => null,
      };

  String? _meetingsSummary(WidgetRef ref, AppStrings strings) =>
      switch (ref.watch(recordingListProvider)) {
        AsyncData(:final value) => strings.meetCount(value.total),
        _ => null,
      };
}

class _Module extends StatelessWidget {
  const _Module({
    required this.icon,
    required this.title,
    required this.why,
    required this.onTap,
    this.summary,
  });

  final IconData icon;
  final String title;
  final String why;
  final String? summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: AppSpacing.minTouchTarget,
            height: AppSpacing.minTouchTarget,
            decoration: BoxDecoration(
              color: finance.infoSurface,
              borderRadius: AppRadius.smAll,
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: AppIconSize.md, color: finance.infoText),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.titleCard.copyWith(
                    color: finance.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  why,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
                if (summary != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    summary!,
                    style: AppTypography.caption.copyWith(
                      color: finance.textTertiary,
                    ),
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
    );
  }
}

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
/// Decision **D69**, and since Stage 12 this is a **tab** beside Home,
/// Finance and the Assistant. It was the same screen before, reached from
/// one button in the dashboard header; promoting it was a router change
/// rather than new UI, and the button is gone because two ways into one
/// screen is two things to keep in step.
///
/// The alternative was a header icon per module. Two is already a lot for
/// a header, three is a toolbar, and the directive asks for dashboards
/// that are not crowded.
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
      // `showBack` stays true and draws nothing at the root of its own
      // branch: `AppTopBar` asks whether anything can be popped before
      // offering the arrow (D187), and this screen is reachable both as a
      // tab root and — from a notification or a deep link — pushed.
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

            HubRow(
              icon: AppIcons.document,
              tone: AppIconTone.forModule('documents'),
              title: strings.organizeWallet,
              why: strings.organizeWalletWhy,
              summary: _walletSummary(ref, strings),
              onTap: () => context.push(Routes.documents),
            ),
            const SizedBox(height: AppSpacing.md),

            HubRow(
              icon: AppIcons.note,
              tone: AppIconTone.forModule('notes'),
              title: strings.organizeNotes,
              why: strings.organizeNotesWhy,
              summary: _notesSummary(ref, strings),
              onTap: () => context.push(Routes.notes),
            ),
            const SizedBox(height: AppSpacing.md),

            // Phase 2 Stage 11. Third and last, which is also the order
            // the modules arrived in and the order of how often somebody
            // opens them.
            HubRow(
              icon: AppIcons.meeting,
              tone: AppIconTone.forModule('recordings'),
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

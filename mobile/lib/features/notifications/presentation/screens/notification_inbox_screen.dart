import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/time/clock.dart';
import '../../../../core/l10n/date_labels.dart';
import '../../domain/app_notification.dart';
import '../../domain/notice_wording.dart';
import '../providers/notification_providers.dart';
import '../../domain/notice_destination.dart';

/// Everything the app has told you, in one list.
///
/// ## A list, not a messaging app
///
/// Read, dismiss, and tap through to the thing it is about. No threads,
/// no replies, no filters beyond unread — a notification centre that
/// needs its own navigation is a second app nobody asked for.
class NotificationInboxScreen extends ConsumerStatefulWidget {
  const NotificationInboxScreen({super.key});

  @override
  ConsumerState<NotificationInboxScreen> createState() =>
      _NotificationInboxScreenState();
}

class _NotificationInboxScreenState
    extends ConsumerState<NotificationInboxScreen> {
  @override
  void initState() {
    super.initState();
    // Loaded on open rather than held: an inbox that was fetched an
    // hour ago is an inbox that is wrong.
    Future.microtask(() => ref.read(notificationsProvider.notifier).load());
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final state = ref.watch(notificationsProvider);
    final controller = ref.read(notificationsProvider.notifier);

    return Scaffold(
      appBar: AppTopBar(
        title: strings.navNotifications,
        showBack: true,
        onBack: () => _leave(context),
        // **One action, and it is an icon** (Stage 32). *Mark all read*
        // was a text button here, and a bar is a fixed height with a back
        // button on one side: at 2.0x text the three of them overflowed
        // the bar's own row by up to 141 pixels on a 320pt phone, which
        // is content nobody can see. It moved into the list, where it has
        // a whole line — the same answer the dashboard's two amounts got
        // in Stage 5: stacked, not side by side.
        actions: [
          AppIconButton(
            icon: AppIcons.settings,
            tooltip: strings.noticeSettingsTooltip,
            onPressed: () => context.push(Routes.settingsNotifications),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => controller.sync(quietly: false),
          child: _body(context, state, controller),
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    NotificationState state,
    NotificationController controller,
  ) {
    if (state.isLoading && state.inbox.isEmpty) {
      return Center(
        child: LoadingState(message: context.strings.stateLoading),
      );
    }

    if (state.error != null && state.inbox.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: AppSpacing.xxl),
          ErrorState(
            title: context.strings.noticeLoadFailedTitle,
            message: state.error!,
            onRetry: controller.load,
          ),
        ],
      );
    }

    if (state.inbox.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(AppSpacing.screenH),
        children: [
          const SizedBox(height: AppSpacing.xxl),
          EmptyState(
            icon: AppIcons.notifications,
            title: context.strings.noticeInboxEmptyTitle,
            message: context.strings.noticeInboxEmptyBody,
          ),
        ],
      );
    }

    final today = ref.watch(clockProvider)();

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenH,
        AppSpacing.lg,
        AppSpacing.screenH,
        AppSpacing.xxl,
      ),
      // One extra row at the top when there is something to mark, which
      // is where *mark all read* lives now.
      itemCount: state.inbox.notices.length + (state.inbox.hasUnread ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) {
        if (state.inbox.hasUnread && index == 0) {
          return Align(
            alignment: AlignmentDirectional.centerEnd,
            child: AppButton.text(
              label: context.strings.noticeMarkAllRead,
              size: AppButtonSize.small,
              onPressed: controller.markAllRead,
            ),
          );
        }

        final notice =
            state.inbox.notices[index - (state.inbox.hasUnread ? 1 : 0)];

        return _NoticeCard(
          notice: notice,
          today: today,
          onOpen: () {
            controller.markRead(notice.id);
            _openTarget(context, notice);
          },
          onDismiss: () => controller.dismiss(notice.id),
        );
      },
    );
  }

  /// Where a notice leads.
  ///
  /// A notice nobody can act on is a notice that should not have been
  /// sent, so every kind has a destination and tapping one goes there.
  /// The mapping is shared with the system tray — see
  /// `NoticeDestination` — because a notification and its inbox row are
  /// the same notice and must not lead to different places.
  void _openTarget(BuildContext context, AppNotification notice) {
    final destination = NoticeDestination.of(notice.target, notice.targetId);
    if (destination != null) context.go(destination);
  }

  void _leave(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.home);
    }
  }
}

/// One row.
class _NoticeCard extends StatelessWidget {
  const _NoticeCard({
    required this.notice,
    required this.today,
    required this.onOpen,
    required this.onDismiss,
  });

  final AppNotification notice;
  final DateTime today;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    // The words, in the language the reader is in now — not the one in
    // force when the row was written.
    final wording = NoticeWording.of(context);
    final title = wording.title(notice);
    final body = wording.body(notice);

    return Semantics(
      button: true,
      label: '$title. $body',
      child: AppCard(
        onTap: onOpen,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // An unread mark rather than a different card colour: the
            // list stays legible and the difference is still obvious.
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Container(
                width: AppSpacing.sm,
                height: AppSpacing.sm,
                decoration: BoxDecoration(
                  color: notice.isRead
                      ? Colors.transparent
                      : finance.info,
                  shape: BoxShape.circle,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTypography.titleCard.copyWith(
                      color: finance.textPrimary,
                      fontWeight: notice.isRead
                          ? FontWeight.w500
                          : FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    body,
                    style: AppTypography.bodySmall.copyWith(
                      color: finance.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    DateLabels.of(context).rowLabel(notice.createdAt, today),
                    style: AppTypography.caption.copyWith(
                      color: finance.textTertiary,
                    ),
                  ),
                ],
              ),
            ),

            AppIconButton(
              icon: AppIcons.close,
              tooltip: context.strings.noticeDismiss,
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}

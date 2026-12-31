import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/router/routes.dart';
import '../../../notifications/presentation/providers/notification_providers.dart';
import '../../../onboarding/presentation/providers/onboarding_providers.dart';
import '../../domain/greeting.dart';
import '../providers/dashboard_providers.dart';

/// Greeting, identity, and the two ways out of the dashboard.
///
/// The greeting is the one piece of warmth on a screen otherwise made of
/// figures, and it is worth the small cost: it tells the user the app knows
/// who they are before any number has to.
class DashboardHeader extends ConsumerWidget {
  const DashboardHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final strings = context.strings;
    final draft = ref.watch(onboardingControllerProvider).draft;
    final now = ref.watch(clockProvider)();

    final fullName = draft?.name.trim() ?? '';
    final firstName = fullName.isEmpty
        ? strings.greetingNameFallback
        : fullName.split(RegExp(r'\s+')).first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Navigation first, on its own line.
        //
        // It used to share the line with the greeting, which left the
        // greeting about half the screen — enough for "Good morning,
        // Amina" and not enough for "Habari ya asubuhi, Amina", which
        // arrived wrapped, elided and missing its wave. A welcome and a
        // row of buttons are different things and do not have to
        // compete for the same inches.
        Row(
          children: [
            const Spacer(),
            // **The Organize button was here until Stage 12**, which
            // gave that hub a tab of its own (D69). Two ways into one
            // screen is two things to keep in step, and the header is
            // where a dashboard the directive asks to keep uncrowded
            // gets crowded first. The tab is the way in now.
            AppIconButton(
              icon: AppIcons.insights,
              tooltip: strings.navReports,
              onPressed: () => context.push(Routes.reports),
            ),
            const SizedBox(width: AppSpacing.xs),
            const _ThemeSwitch(),
            const SizedBox(width: AppSpacing.xs),
            const _NotificationBell(),
            const SizedBox(width: AppSpacing.xs),
            Semantics(
              button: true,
              label: strings.navProfileAndSettings,
              excludeSemantics: true,
              child: InkWell(
                onTap: () => context.push(Routes.settings),
                customBorder: const CircleBorder(),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xxs),
                  child: AppAvatar(
                    label: fullName.isEmpty ? '?' : fullName,
                    size: AppSpacing.minTouchTarget,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),

        Text(
          // The wave is the only emoji in the app. It earns its place
          // by doing what a second sentence of welcome copy would, in
          // one character.
          //
          // Joined to the name with a non-breaking space: a long
          // greeting wraps on a narrow phone, and a bare wave stranded
          // on its own line looks like a rendering fault rather than a
          // flourish.
          '${strings.greetingLine(greetingFor(strings, now), firstName)}'
          '\u{00A0}👋',
          style: AppTypography.titleScreen.copyWith(
            color: finance.textPrimary,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          strings.dashboardSubtitle,
          style: AppTypography.bodyMedium.copyWith(
            color: finance.textSecondary,
          ),
        ),
      ],
    );
  }
}


/// Light or dark, in one tap, beside the bell.
///
/// ## Why it is here and not only in settings
///
/// Profile & settings has offered all three modes by name since the
/// controller existed, and that is the right place to *choose* one. It is
/// four taps from the dashboard, and the reason somebody reaches for this
/// is almost always the room they are sitting in having changed — which is
/// not a preference to go and configure, it is a thing to switch.
///
/// ## The icon names the destination
///
/// A sun in the light theme is a button most people read as *turn the
/// lights up*; a moon there is an offer. So the brightness being **rendered**
/// picks the icon and the tooltip, and the same brightness is what gets
/// toggled away from — `ThemeModeController.toggle` takes it as an argument
/// rather than reasoning from its own state, because `ThemeMode.system` on a
/// phone that is already dark would otherwise toggle to dark and look
/// broken. That docstring carries the full account.
class _ThemeSwitch extends ConsumerWidget {
  const _ThemeSwitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // What actually won, which on `system` is the device's answer and not
    // anything this app stored. Read once: the icon, the tooltip and the
    // direction of the toggle must all agree, and three reads of the theme
    // is three chances for them not to.
    final showing = Theme.of(context).brightness;
    final dark = showing == Brightness.dark;
    final strings = context.strings;

    return AppIconButton(
      icon: dark ? AppIcons.themeToLight : AppIcons.themeToDark,
      tooltip: dark ? strings.themeSwitchToLight : strings.themeSwitchToDark,
      onPressed: () => ref.read(themeModeProvider.notifier).toggle(showing),
    );
  }
}

/// The bell, and what is waiting behind it.
///
/// ## The badge only appears when it means something
///
/// A dot on a bell that leads to an empty list teaches people to ignore
/// the dot. This one is drawn from the server's own unread count, so it
/// is there when there is something to read and absent when there is
/// not.
class _NotificationBell extends ConsumerWidget {
  const _NotificationBell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = context.finance;
    final unread = ref.watch(unreadNoticeCountProvider);
    final inbox = ref.watch(notificationsProvider).inbox;

    final button = AppIconButton(
      icon: AppIcons.notifications,
      tooltip: unread == 0
          ? context.strings.navNotifications
          : context.strings.navNotificationsUnread(unread),
      onPressed: () => context.push(Routes.notifications),
    );

    if (unread == 0) return button;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        button,
        Positioned(
          right: AppSpacing.xxs,
          top: AppSpacing.xxs,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: 1,
              ),
              decoration: BoxDecoration(
                color: finance.expense,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              constraints: const BoxConstraints(minWidth: AppSpacing.md),
              child: Text(
                inbox.badge,
                textAlign: TextAlign.center,
                style: AppTypography.caption.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

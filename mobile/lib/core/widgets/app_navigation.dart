import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import '../design_system/theme/context_ext.dart';
import '../design_system/tokens/app_icon_tone.dart';
import '../design_system/tokens/app_icons.dart';
import '../design_system/tokens/app_shape.dart';
import '../design_system/tokens/app_spacing.dart';
import '../design_system/tokens/app_typography.dart';
import 'app_card.dart';
import 'app_display.dart';

/// The app bar.
///
/// Flat, on the page background rather than a raised surface: a shadowed bar
/// over a light canvas adds a horizontal band that competes with the content
/// below it. The title is left-aligned, which is easier to scan and leaves the
/// right side for at most two actions.
class AppTopBar extends StatelessWidget implements PreferredSizeWidget {
  const AppTopBar({
    required this.title,
    super.key,
    this.subtitle,
    this.actions,
    this.leading,
    this.showBack = false,
    this.onBack,
    this.backgroundColor,
  });

  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final Widget? leading;
  final bool showBack;
  final VoidCallback? onBack;

  /// Left null for the theme's own bar colour, which is what almost
  /// every screen wants. Set to transparent by a screen that paints its
  /// own canvas, so the bar does not appear as a white strip above it.
  final Color? backgroundColor;

  @override
  Size get preferredSize =>
      Size.fromHeight(subtitle == null ? kToolbarHeight : kToolbarHeight + 18);

  /// Whether the back arrow would do anything if somebody pressed it.
  ///
  /// `showBack` alone used to be enough, and stopped being enough in
  /// Stage 12: a screen reached from a hub has something to pop, and the
  /// **same screen reached by a deep link** is the root of its branch and
  /// has not. `maybePop` on the second one does nothing at all, which is
  /// an affordance that lies — so the arrow is not drawn.
  ///
  /// A screen that passes [onBack] is saying it knows where back goes
  /// without a stack, so that counts too.
  bool _backWorks(BuildContext context) =>
      showBack && (onBack != null || Navigator.of(context).canPop());

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return AppBar(
      backgroundColor: backgroundColor,
      // A bar with no colour of its own must not tint on scroll either,
      // or the canvas behind it changes as the list moves.
      scrolledUnderElevation: backgroundColor == null ? null : 0,
      leading: _backWorks(context)
          ? IconButton(
              icon: const Icon(AppIcons.back),
              tooltip: context.strings.actionBack,
              onPressed: onBack ?? () => Navigator.of(context).maybePop(),
            )
          : leading,
      automaticallyImplyLeading: _backWorks(context),
      titleSpacing: _backWorks(context) || leading != null
          ? 0
          : AppSpacing.lg,
      title: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: AppTypography.titleScreen.copyWith(
                color: finance.textPrimary,
              ),
            ),
          ),
          if (subtitle != null)
            Text(
              subtitle!,
              style: AppTypography.caption.copyWith(
                color: finance.textSecondary,
              ),
            ),
        ],
      ),
      actions: [
        ...?actions,
        const SizedBox(width: AppSpacing.sm),
      ],
    );
  }
}

/// One destination in the bottom bar.
class AppNavItem {
  const AppNavItem({required this.icon, required this.label, this.badgeCount});

  final IconData icon;
  final String label;

  /// Optional count, e.g. unreviewed transactions.
  final int? badgeCount;
}

/// Bottom navigation.
///
/// ## Why labels are always shown
///
/// Material's default hides labels for unselected destinations, which assumes
/// the user already recognises the icons. For an audience that has never used
/// a finance app, an unlabelled icon is a guess — so labels stay visible, and
/// the bar is 68px tall to fit them comfortably at a large text scale.
///
/// Three to five destinations. Beyond five, targets get too narrow for a
/// thumb and the labels truncate.
class AppBottomNav extends StatelessWidget {
  const AppBottomNav({
    required this.items,
    required this.currentIndex,
    required this.onChanged,
    super.key,
  });

  final List<AppNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    assert(
      items.length >= 2 && items.length <= 5,
      'Bottom navigation takes 2-5 destinations; got ${items.length}.',
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.finance.border)),
      ),
      child: NavigationBar(
        selectedIndex: currentIndex.clamp(0, items.length - 1),
        onDestinationSelected: onChanged,
        destinations: [
          for (final item in items)
            NavigationDestination(
              icon: item.badgeCount == null || item.badgeCount == 0
                  ? Icon(item.icon)
                  : Badge.count(
                      count: item.badgeCount!,
                      child: Icon(item.icon),
                    ),
              label: item.label,
              tooltip: item.label,
            ),
        ],
      ),
    );
  }
}

/// One row in a hub: where it goes, why you would, and how much is in it.
///
/// ## Why this is a component rather than each hub's own widget
///
/// There are two hubs — Finance and Organize — and they were written
/// three stages apart. The second one copied the first's row, which is
/// how two things that should look identical stop looking identical: a
/// padding changes on one, nobody notices, and the app has two kinds of
/// row that are nearly the same. One component, two callers.
///
/// ## The summary is the point
///
/// A hub whose rows say only their own names is a menu, and a menu is one
/// more tap for no information. [summary] is what the row knows — *three
/// budgets this month*, *12 files* — and it is always a figure the server
/// worked out, never one assembled here.
///
/// It is optional because not everything has one: a ledger and a report
/// are not collections, and a count of either would be a number with no
/// meaning rather than a useful one.
class HubRow extends StatelessWidget {
  const HubRow({
    required this.icon,
    required this.title,
    required this.why,
    required this.onTap,
    this.summary,
    this.tone = AppIconTone.brand,
    super.key,
  });

  final IconData icon;

  /// Which module this row leads to, as a colour.
  ///
  /// Defaulted to the brand so a row that does not care keeps the blue
  /// every row had before tones existed. A hub whose rows are all one
  /// colour is a list; a hub whose rows carry their module's colour is a
  /// place somebody learns the shape of.
  final AppIconTone tone;

  final String title;

  /// One line on what the section is for. Two lines at most on screen.
  final String why;

  /// What the server says is in there, or null when there is no such
  /// figure.
  final String? summary;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          // Was a hand-rolled 48px square in `infoSurface` with an
          // `infoText` glyph -- the same blue on every row of every hub.
          //
          // **40 and not 48**, which is what `AppIconBadgeSize.md`'s own
          // doc comment has always said this is for: *"the default, for
          // hub rows and settings"*. `lg` is 48 because it is the minimum
          // touch target, and that matters for a badge that **is** the
          // control; here the whole card is the target and the badge is a
          // decoration, so the larger size bought nothing but height.
          AppIconBadge(icon: icon, tone: tone, size: AppIconBadgeSize.md),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // **The count sits beside the name, not under the
                // explanation.** It was a third line of its own, which
                // made every hub row 106 points where a row without a
                // count was 86 — and the count is the one fact on the row
                // that changes, so it belongs where the eye already is.
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.titleCard.copyWith(
                          color: finance.textPrimary,
                        ),
                      ),
                    ),
                    if (summary != null) ...[
                      const SizedBox(width: AppSpacing.sm),
                      // `Flexible` on both, because the badge-and-text
                      // shape is the one Stage 32 found nine overflows
                      // of: a Row with one Expanded child and one
                      // intrinsic child overflows as soon as the
                      // intrinsic one is wider than the row.
                      Flexible(
                        child: Text(
                          summary!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption.copyWith(
                            color: finance.textTertiary,
                          ),
                        ),
                      ),
                    ],
                  ],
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

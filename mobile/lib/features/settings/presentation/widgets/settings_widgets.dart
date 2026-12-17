import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/design_system/design_system.dart';
import '../../../../core/router/routes.dart';
import '../../domain/subscription.dart';

/// Leaves a settings screen.
///
/// Normally a pop, because these are pushed over the hub. A deep link
/// straight to one has nothing underneath, so it falls back to the hub
/// rather than throwing — a user who followed a link should not be
/// stranded on a screen with no way back.
void leaveSettings(BuildContext context, {String fallback = Routes.settings}) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(fallback);
  }
}

/// One row inside a settings card.
///
/// ## Not a ListTile
///
/// `ListTile` paints its background and ink on the nearest [Material],
/// which here is behind [AppCard]'s own decorated surface — so the
/// ripple would be drawn underneath the card and never seen. This draws
/// its own.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    required this.title,
    super.key,
    this.subtitle,
    this.icon,
    this.value,
    this.trailing,
    this.onTap,
    this.isDestructive = false,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;

  /// The current setting, shown on the right of a row that opens
  /// somewhere else. A row that says "Currency" and nothing else makes
  /// the user open it to find out what it is set to.
  final String? value;

  /// A switch, or anything else that is the control itself.
  final Widget? trailing;

  final VoidCallback? onTap;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final titleColor = isDestructive
        ? finance.expenseText
        : finance.textPrimary;

    final content = Padding(
      // `sm`, like every other list row since the density pass. A
      // settings row carries a title and often a subtitle, so it is
      // already taller than the touch minimum without the padding.
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          if (icon != null) ...[
            _IconTile(icon: icon!, isDestructive: isDestructive),
            const SizedBox(width: AppSpacing.md),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.bodyLarge.copyWith(color: titleColor),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    subtitle!,
                    style: AppTypography.caption.copyWith(
                      color: finance.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          if (value != null)
            // Flexible so it gives way on a narrow phone rather than
            // overflowing, but not starved: the title used to take
            // flex 2 against this, which left "Match system" as
            // "Match syst..." on an ordinary phone.
            Flexible(
              child: Text(
                value!,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.bodySmall.copyWith(
                  color: finance.textSecondary,
                ),
              ),
            ),
          ?trailing,
          if (trailing == null && onTap != null) ...[
            const SizedBox(width: AppSpacing.xs),
            Icon(
              AppIcons.chevronRight,
              size: AppIconSize.md,
              color: finance.textTertiary,
            ),
          ],
        ],
      ),
    );

    if (onTap == null) {
      // A row whose control **is** the row — a switch — read as two
      // unrelated nodes until Phase 2 Stage 39: the title as text, and
      // the switch as a tappable node with no label at all, so a screen
      // reader announced "on, switch" and nothing about what was on.
      // Merged, it reads the way the `onTap` branch below already did
      // and the way a budget card does: one node, one sentence, the
      // state at the end.
      return MergeSemantics(child: content);
    }

    return Semantics(
      button: true,
      label: value == null ? title : '$title, $value',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.cardAll,
        child: content,
      ),
    );
  }
}

/// A row's icon, on its own tinted square.
///
/// A bare glyph in a column of grey glyphs is the hardest thing on a
/// settings screen to aim at — it has no edge, so the eye has to find
/// the text before it can find the row. The tile gives each one a shape
/// and a colour, which is what makes a long list scannable.
///
/// The tile is the accent's container under the accent's ink — read from
/// the colour scheme, so it follows whichever accent the user picked.
/// `info` would have been wrong here: that is the semantic for an
/// informational message, and these rows are not messages.
class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon, required this.isDestructive});

  final IconData icon;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final colors = context.colors;

    return Container(
      // 36 rather than 40: the glyph inside is unchanged, so this is
      // the ring around it getting thinner, not the icon shrinking.
      width: AppIconSize.xl + AppSpacing.xs,
      height: AppIconSize.xl + AppSpacing.xs,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isDestructive
            ? finance.expenseSurface
            : colors.primaryContainer,
        borderRadius: AppRadius.inputAll,
      ),
      child: Icon(
        icon,
        size: AppIconSize.md,
        color: isDestructive
            ? finance.expenseText
            : colors.onPrimaryContainer,
      ),
    );
  }
}


/// A titled card of rows, with dividers between them.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    required this.title,
    required this.rows,
    super.key,
    this.subtitle,
    this.icon,
  });

  final String title;
  final String? subtitle;

  /// Shown beside the title. Optional, so the sections that already read
  /// clearly without one are not forced to invent a glyph.
  final IconData? icon;

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon == null)
          SectionHeader(
            title: title,
            subtitle: subtitle,
            padding: EdgeInsets.zero,
          )
        else
          _SectionHeading(title: title, subtitle: subtitle, icon: icon!),
        const SizedBox(height: AppSpacing.md),
        AppCard(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.cardPadding,
            vertical: AppSpacing.xs,
          ),
          child: Column(
            children: [
              for (final row in rows) ...[
                row,
                if (row != rows.last) const AppDivider(),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A section heading with its own icon, in the accent colour.
///
/// Separate from [SectionHeader] rather than an option on it: that one is
/// used across the app with a trailing action, and a settings heading is
/// a quieter thing — an icon, a label, no action.
class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.title,
    required this.icon,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final accent = context.colors.onPrimaryContainer;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: AppIconSize.md, color: accent),
            const SizedBox(width: AppSpacing.sm),
            // header: true so heading navigation can reach it, which is
            // the whole reason a screen reader user can skim a settings
            // screen instead of walking every row.
            // Flexible, because an unbounded Text in a Row is the
            // overflow this codebase keeps rediscovering — and a
            // Kiswahili heading is routinely longer than its English
            // original.
            Flexible(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleCard.copyWith(color: accent),
                ),
              ),
            ),
          ],
        ),
        if (subtitle != null) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text(
            subtitle!,
            style: AppTypography.caption.copyWith(
              color: finance.textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}


/// A note that a control is not wired to anything yet.
///
/// Said in the interface rather than only in a changelog: a switch that
/// looks real and does nothing is the fastest way to lose a user's trust
/// in every other switch on the screen.
class PlaceholderNote extends StatelessWidget {
  const PlaceholderNote({required this.message, super.key, this.icon});

  final String message;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: finance.infoSurface,
        borderRadius: AppRadius.cardAll,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon ?? AppIcons.info,
            size: AppIconSize.sm,
            color: finance.infoText,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: AppTypography.caption.copyWith(color: finance.infoText),
            ),
          ),
        ],
      ),
    );
  }
}

/// The plan, as a card.
class PlanCard extends StatelessWidget {
  const PlanCard({required this.subscription, super.key, this.onManage});

  final Subscription subscription;
  final VoidCallback? onManage;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;
    final isPremium = subscription.isPremium;

    return AppCard(
      onTap: onManage,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.settingsYourPlan,
                  style: AppTypography.label.copyWith(
                    color: finance.textSecondary,
                  ),
                ),
              ),
              AppBadge(
                label: subscription.plan.label(context.strings),
                icon: isPremium ? AppIcons.success : AppIcons.info,
                tone: isPremium ? BadgeTone.income : BadgeTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            subscription.statusLine(context.strings),
            style: AppTypography.titleCard.copyWith(color: finance.textPrimary),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            isPremium
                ? strings.planPremiumBody
                : strings.planFreeBody,
            style: AppTypography.bodySmall.copyWith(
              color: finance.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Free against Premium, line by line.
class FeatureComparison extends StatelessWidget {
  const FeatureComparison({required this.features, super.key, this.title});

  final List<PlanFeature> features;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final strings = context.strings;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(
              title!,
              style: AppTypography.label.copyWith(color: finance.textPrimary),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          Row(
            children: [
              const Expanded(flex: 4, child: SizedBox.shrink()),
              Expanded(
                flex: 3,
                child: Text(
                  strings.planFree,
                  textAlign: TextAlign.right,
                  style: AppTypography.labelSmall.copyWith(
                    color: finance.textTertiary,
                  ),
                ),
              ),
              Expanded(
                flex: 3,
                child: Text(
                  strings.planPremium,
                  textAlign: TextAlign.right,
                  style: AppTypography.labelSmall.copyWith(
                    color: context.colors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final feature in features) ...[
            const AppDivider(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 4,
                    child: Text(
                      feature.title,
                      style: AppTypography.bodySmall.copyWith(
                        color: finance.textPrimary,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      feature.free,
                      textAlign: TextAlign.right,
                      style: AppTypography.caption.copyWith(
                        color: finance.textSecondary,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      feature.premium,
                      textAlign: TextAlign.right,
                      style: AppTypography.caption.copyWith(
                        color: feature.differs
                            ? context.colors.primary
                            : finance.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

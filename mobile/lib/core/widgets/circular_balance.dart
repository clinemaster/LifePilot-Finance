import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import '../design_system/theme/context_ext.dart';
import '../design_system/theme/finance_colors.dart';
import '../design_system/tokens/app_icons.dart';
import '../design_system/tokens/app_motion.dart';
import '../design_system/tokens/app_shape.dart';
import '../design_system/tokens/app_spacing.dart';
import '../design_system/tokens/app_typography.dart';
import '../money/money.dart';
import 'app_card.dart';
import 'app_display.dart';

/// The home screen's hero: one figure inside a thin glowing ring.
///
/// ## It is a movement, and the wording has to carry that
///
/// The reference design this comes from puts an **account balance** and
/// an account number in the ring. LifePilot has no bank connection, so
/// it can state what *moved* and never what anybody *has*: the centre
/// reads "Net this month", and [caption] says *not an account balance*
/// in both languages. Both should survive any tidy-up of this file —
/// a hero labelled "Balance" would be a claim the product cannot meet,
/// and the user would find the gap the first time they opened their
/// real bank app.
///
/// ## What the ring measures
///
/// One arc, not two: **how much of the money that moved was kept.** The
/// sweep is `|net| / max(income, |net|)`, so a month that took in
/// 1,800,000 and spent 400,000 shows a ring most of the way round, and
/// one that broke even shows almost none of it. A period that went
/// backwards draws the same arc in the expense red instead, because an
/// overspent month reading as a nearly-full accent ring would be the
/// chart lying.
///
/// An earlier version drew **two** arcs, income and spending, split by
/// proportion. It was dropped for a reason worth keeping: it needed a
/// legend to be readable at all, and the legend repeated — word for
/// word — the two cards sitting directly underneath it.
///
/// ## Rule 1
///
/// The painter divides one amount by another to get a sweep angle. That
/// is the architecture's stated exception, *"unless it is laying out a
/// chart bar"*, and it is the same arithmetic `_DonutPainter` has done
/// since Phase 02. Nothing here derives a **figure**: [net] arrives
/// already computed by the engine, the ratio never reaches the screen
/// as a number, and an arc cannot be read as a quantity.
class CircularBalanceWidget extends StatelessWidget {
  const CircularBalanceWidget({
    required this.label,
    required this.net,
    required this.income,
    required this.caption,
    required this.hidden,
    required this.onToggleHidden,
    required this.revealTooltip,
    required this.hideTooltip,
    super.key,
  });

  /// What the centre figure is — "Net this month", and its siblings.
  final String label;

  /// Income minus expenses, computed by the backend.
  final Money net;

  /// Money in over the period. Used for the arc only, never shown here.
  final Money income;

  /// The sentence that keeps the headline honest.
  final String caption;

  /// Whether figures are currently covered.
  final bool hidden;

  final VoidCallback onToggleHidden;
  final String revealTooltip;
  final String hideTooltip;

  /// How thick the ring is.
  ///
  /// Thin on purpose — the reference is a hairline with a glow, not a
  /// doughnut. Not proportional to the diameter either: a ring that
  /// scales its own stroke eats the space the figure needs at exactly
  /// the text sizes where the figure needs it most.
  static const double _thickness = 6;

  /// The gap between the ring and the content inside it.
  static const double _inset = AppSpacing.sm;

  /// The widest the ring is ever drawn.
  ///
  /// **Capped rather than filling the width, and that is not cosmetic.**
  /// A dial sized to `constraints.maxWidth` is 736 points across on the
  /// 800x600 surface every widget test runs at — taller than the whole
  /// viewport — and on a tablet it is a circle the size of a dinner
  /// plate. The first version did exactly that, and how it surfaced is
  /// the part worth keeping: not as an overflow, but as four
  /// quick-action taps that silently hit nothing, because the buttons
  /// had been pushed past the bottom of a lazily built `ListView`.
  ///
  /// **168 since the dashboard was tightened**, down from 208. Smaller
  /// is the safe direction for the defect above — it brings the quick
  /// actions further up the first screen, not further down — and the
  /// figure inside is drawn by `MoneyText`, which shrinks to the width
  /// it is given rather than overflowing it.
  static const double _maxDiameter = 168;

  /// What colour the arc is drawn in.
  ///
  /// Named rather than inlined because it is a rule and not a detail:
  /// the sweep is a **magnitude**, so without the colour switch a month
  /// that saved 900,000 and a month that overspent by 900,000 would
  /// draw exactly the same picture. Backwards periods take the expense
  /// red; everything else takes the accent's mark — the mark and not
  /// `colors.primary`, because this is a stroke with no words on it.
  static Color ringColour(Money net, FinanceColors finance) =>
      net.isNegative ? finance.expense : finance.accentMark;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ring = ringColour(net, finance);

    return AppCard(
      borderRadius: AppRadius.cardFeatureAll,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      // **No `semanticLabel` here, and that is the fix for a real
      // defect.** `AppCard` sets `excludeSemantics` whenever it is
      // given one, so the eye — which lives inside this card — was
      // swallowed along with everything else: a control that hides
      // somebody's balance, unreachable by the screen reader of the
      // person most likely to want it. The sentence now wraps the ring
      // only, and the button sits outside it with semantics of its own.
      child: Column(
        children: [
          Semantics(
            container: true,
            excludeSemantics: true,
            // The covered spelling comes from the same string
            // `MoneyText` draws, not from a parameter beside it. It was
            // a parameter until the two spellings diverged in a test —
            // one saying "......" and the other "••••••" — which is the
            // second copy of a value doing what second copies do.
            label: hidden
                ? '$label: ${context.strings.dashAmountsHidden}. $caption'
                : '$label: ${net.semanticLabel}. $caption',
            child: LayoutBuilder(
              builder: (context, constraints) {
                final diameter = math.min(constraints.maxWidth, _maxDiameter);

                // The largest square that fits inside the ring. A circle
                // is a hostile container for text that has to double in
                // size, and this is where that is faced rather than
                // hoped past: the content is measured against the
                // inscribed square and scaled down if it will not fit.
                // At 2.0x the figure still renders larger than it does
                // at 1.0x; it simply stops growing linearly. Letting it
                // overflow instead would be a layout exception the screen
                // sweeps would rightly fail on.
                final inner = (diameter / 2 - _thickness - _inset) * math.sqrt2;

                return SizedBox(
                  width: diameter,
                  height: diameter,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // The arc animates; the digits do not. A figure
                      // that counts up is showing amounts that are not
                      // true yet, and this is a screen about somebody's
                      // money — so the motion lives in the geometry,
                      // where being briefly approximate is what a chart
                      // already is.
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: _sweepFraction()),
                        duration: AppMotion.slow,
                        curve: AppMotion.enter,
                        builder: (context, value, _) => CustomPaint(
                          painter: _RingPainter(
                            fraction: value,
                            color: ring,
                            track: finance.chartTrack,
                            thickness: _thickness,
                            // The glow is the ring again, blurred and
                            // faint. Weaker in the dark theme, where a
                            // bloom on a charcoal card spreads much
                            // further for the same alpha.
                            glowAlpha: dark ? 0.28 : 0.38,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                      SizedBox(
                        width: inner,
                        height: inner,
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: SizedBox(
                              width: inner,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    label,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.caption.copyWith(
                                      color: finance.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.xxs),
                                  // No currency code under the figure.
                                  // The reference needs one because its
                                  // balance is bare digits; `MoneyText`
                                  // already renders "TSh", and on the
                                  // device the two sat an inch apart
                                  // saying the same thing two ways.
                                  // No local hidden branch any more.
                                  // `MoneyText` asks the tree, so this
                                  // covers itself along with every other
                                  // amount — and handling it here was
                                  // exactly why the two cards below the
                                  // ring stayed fully legible while the
                                  // hero went to dots.
                                  MoneyText(net, size: MoneySize.large),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                // The sentence above already carries the caption, so
                // reading it a second time would be one card announcing
                // the same clause twice.
                child: ExcludeSemantics(
                  child: Text(
                    caption,
                    textAlign: TextAlign.center,
                    style: AppTypography.caption.copyWith(
                      color: finance.textSecondary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Semantics(
                button: true,
                label: hidden ? revealTooltip : hideTooltip,
                excludeSemantics: true,
                child: IconButton(
                  onPressed: onToggleHidden,
                  tooltip: hidden ? revealTooltip : hideTooltip,
                  visualDensity: VisualDensity.compact,
                  iconSize: AppIconSize.sm,
                  icon: Icon(
                    hidden ? AppIcons.hidden : AppIcons.visible,
                    color: finance.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// How far round the ring goes.
  ///
  /// `|net| / max(income, |net|)`, which is one expression covering
  /// three cases that would otherwise each need their own: a normal
  /// month is a share of what came in; a month with no income at all
  /// and money going out is a full ring; and a period with nothing
  /// recorded is nothing drawn.
  double _sweepFraction() {
    final magnitude = net.minorUnits.abs();
    final denominator = math.max(income.minorUnits, magnitude);
    if (denominator <= 0) return 0;
    return (magnitude / denominator).clamp(0.0, 1.0);
  }
}

/// One arc, its track, and a glow.
class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.fraction,
    required this.color,
    required this.track,
    required this.thickness,
    required this.glowAlpha,
  });

  final double fraction;
  final Color color;
  final Color track;
  final double thickness;
  final double glowAlpha;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (math.min(size.width, size.height) - thickness) / 2;
    if (radius <= 0) return;

    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness,
    );

    if (fraction <= 0) return;

    const start = -math.pi / 2;
    final sweep = fraction * math.pi * 2;

    // The glow first, so the crisp arc lands on top of its own bloom
    // rather than being softened by it.
    canvas.drawArc(
      rect,
      start,
      sweep,
      false,
      Paint()
        ..color = color.withValues(alpha: glowAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness * 2.2
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );

    canvas.drawArc(
      rect,
      start,
      sweep,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction ||
      old.color != color ||
      old.track != track ||
      old.thickness != thickness ||
      old.glowAlpha != glowAlpha;
}

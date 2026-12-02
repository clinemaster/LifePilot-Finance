import 'package:material_ui/material_ui.dart';

import '../design_system/design_system.dart';

/// A soft tinted canvas with a couple of washed circles over it.
///
/// ## Why a screen would want one
///
/// The dashboard earns a plain background: it is dense, and anything
/// behind it competes with the figures. The quieter screens — settings,
/// profile, help — are a column of white cards on a near-white canvas,
/// which gives the cards almost nothing to sit against and reads as
/// unfinished rather than calm.
///
/// ## Why it is safe
///
/// Nothing drawn here carries text. The gradient steps are a wash of the
/// brand hue (see `AppColors.canvasTintTop`), the circles are
/// low-opacity white, and every card painted on top keeps its
/// full-strength surface. So this changes the mood of a screen without
/// moving a single contrast ratio — which is the only way a decorative
/// background belongs in an app that audits its colours.
///
/// ## It follows the accent
///
/// The steps in the theme are the neutral base; this tints them toward
/// whichever accent is chosen. Without that, a teal app sat on a blue
/// wash and the two argued. Nothing here carries text, so the blend
/// amount is a free choice rather than a measured one — which is the
/// only reason it can be computed instead of audited.
///
/// ## Bounded on purpose
///
/// Two circles, positioned relative to the screen's own size so they
/// land in the same place on a 5-inch phone and a tablet, and both
/// clipped to the widget. No animation: a gradient that moves is a
/// gradient the user notices twice.
class AppBackdrop extends StatelessWidget {
  const AppBackdrop({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final colors = context.colors;
    final accent = colors.primary;

    // Hued from the accent's *tint*, not the accent. Three of the six
    // accents are a step darker than a picker swatch usually is — the
    // contrast bar put them there — so blending the canvas toward the
    // accent itself drags it grey instead of colouring it.
    final hue = colors.primaryContainer;
    final top = Color.lerp(finance.canvasTintTop, hue, 0.75)!;
    final bottom = Color.lerp(
      finance.canvasTintBottom,
      Color.lerp(hue, accent, 0.16),
      0.75,
    )!;

    // Built rather than lerped: `Color.lerp` interpolates alpha too, so
    // blending a 18%-opacity wash toward an opaque accent turns the
    // circles into solid discs. The alpha is the one thing that must
    // not move.
    final bloom = accent.withValues(alpha: finance.canvasBloom.a);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Sized from the width so the circles keep their proportion
          // rather than their pixel size.
          final big = constraints.maxWidth * 0.78;
          final small = constraints.maxWidth * 0.52;

          return ClipRect(
            child: Stack(
              children: [
                Positioned(
                  top: -big * 0.45,
                  right: -big * 0.28,
                  child: _Bloom(size: big, color: bloom),
                ),
                Positioned(
                  bottom: -small * 0.35,
                  left: -small * 0.3,
                  child: _Bloom(size: small, color: bloom),
                ),
                child,
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Bloom extends StatelessWidget {
  const _Bloom({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}

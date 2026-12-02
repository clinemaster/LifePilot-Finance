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

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [finance.canvasTintTop, finance.canvasTintBottom],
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
                  child: _Bloom(size: big, color: finance.canvasBloom),
                ),
                Positioned(
                  bottom: -small * 0.35,
                  left: -small * 0.3,
                  child: _Bloom(size: small, color: finance.canvasBloom),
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

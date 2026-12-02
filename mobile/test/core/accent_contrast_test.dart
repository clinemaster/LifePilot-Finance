import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Every accent, measured rather than trusted.
///
/// The palette's own comments quote a ratio for each colour. Comments go
/// stale and colours get nudged, so the figures are recomputed here and
/// the build fails on anything that slips under the bar.
///
/// ## What the bar is, and why
///
/// `primary` is a text colour as much as a fill — the accent is used for
/// links and for figures, not only for button backgrounds — so it needs
/// 4.5:1 for normal text, not the 3:1 a non-text mark would need.
/// Contrast is symmetric, so the same measurement also covers white ink
/// sitting on the accent: a filled button's label.
///
/// This is the test that made green, orange and teal one step darker
/// than a colour picker usually shows them. They measured 3.30, 3.56 and
/// 3.74 at the lighter step — comfortably legible as a dot, and not
/// legible enough as a word.
void main() {
  /// WCAG 2.1 relative luminance.
  double luminance(Color c) {
    double channel(double value) => value <= 0.04045
        ? value / 12.92
        : math.pow((value + 0.055) / 1.055, 2.4).toDouble();

    return 0.2126 * channel(c.r) +
        0.7152 * channel(c.g) +
        0.0722 * channel(c.b);
  }

  double contrast(Color a, Color b) {
    final la = luminance(a);
    final lb = luminance(b);
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  const white = Color(0xFFFFFFFF);
  const darkSurface = AppColors.darkSurface;

  /// Normal text. Every accent is used as text somewhere.
  const textBar = 4.5;

  group('each accent on a light surface', () {
    for (final accent in AppAccent.values) {
      test('${accent.name}: the accent itself clears $textBar:1 on white', () {
        // Also the measurement for white ink on a filled button.
        expect(
          contrast(accent.color, white),
          greaterThanOrEqualTo(textBar),
          reason: '${accent.name} accent is not legible as text on white',
        );
      });

      test('${accent.name}: the pressed step outranks the accent', () {
        final plain = contrast(accent.color, white);
        final pressed = contrast(accent.dark, white);

        expect(pressed, greaterThanOrEqualTo(textBar));
        // A pressed state that is lighter than the resting state reads
        // as a control going away when you touch it.
        expect(
          pressed,
          greaterThan(plain),
          reason: '${accent.name} pressed step is lighter than resting',
        );
      });

      test('${accent.name}: its ink is legible on its own tint', () {
        expect(
          contrast(accent.dark, accent.tint),
          greaterThanOrEqualTo(textBar),
          reason: '${accent.name} tint cannot carry its own ink',
        );
      });

      test('${accent.name}: the tick on a swatch is legible', () {
        // Selection is shown with a white tick, so the tick has to be
        // visible on every swatch or the control conveys nothing.
        expect(contrast(white, accent.color), greaterThanOrEqualTo(textBar));
      });
    }
  });

  group('each accent on the dark surface', () {
    for (final accent in AppAccent.values) {
      test('${accent.name}: legible on a dark card', () {
        expect(
          contrast(accent.onDark, darkSurface),
          greaterThanOrEqualTo(textBar),
          reason: '${accent.name} is not legible on the dark surface',
        );
      });

      test('${accent.name}: its dark tint carries light ink', () {
        expect(
          contrast(AppColors.darkTextPrimary, accent.darkTint),
          greaterThanOrEqualTo(textBar),
          reason: '${accent.name} dark tint cannot carry text',
        );
      });
    }
  });

  group('the measurement itself', () {
    test('reproduces the figure the palette documents for the blue', () {
      // app_colors.dart says 5.17:1. If this drifts, the method is
      // wrong and every other figure here is suspect.
      expect(
        contrast(AppColors.accentBlue, white),
        closeTo(5.17, 0.01),
      );
    });

    test('and the one it documents for the pressed blue', () {
      expect(contrast(AppColors.accentBlueDark, white), closeTo(6.70, 0.01));
    });
  });
}

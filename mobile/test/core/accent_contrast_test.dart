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

  /// **The card an accent is actually drawn on**, not an idealised
  /// white. It was `0xFFFFFFFF`, which was the card colour until the
  /// surfaces went warm; measuring against pure white now would
  /// overstate every ratio below, and a gate reporting better numbers
  /// than the screen can deliver is the one error a contrast gate must
  /// not make.
  const white = AppColors.surface;
  const darkSurface = AppColors.darkSurface;

  /// Literal white, for the method self-checks only.
  ///
  /// These two must not be the same constant, and conflating them is a
  /// mistake this file has now made twice. The self-checks exist to
  /// prove the **arithmetic** — black on white is 21:1 by definition —
  /// so they need a fixed value that no palette change can move. The
  /// ground above is whatever ships. Point the self-checks at the
  /// palette and they stop testing the maths and start testing the
  /// design, which is the one thing they are not for.
  const pureWhite = Color(0xFFFFFFFF);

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

  /// The mark is the half that carries no words.
  ///
  /// Four of the six specified hues cannot clear 4.5:1, so they live
  /// here instead of in [AppAccent.color] — see `app_colors.dart`. A
  /// mark still has a floor: WCAG 1.4.11 asks 3:1 of a non-text mark,
  /// and the orange arrived at **3.00** against white, which is why it
  /// is the one hue that moved.
  group('each accent mark', () {
    const markBar = 3.0;

    for (final accent in AppAccent.values) {
      test('${accent.name}: the mark clears $markBar:1 on white', () {
        expect(
          contrast(accent.mark, white),
          greaterThanOrEqualTo(markBar),
          reason: '${accent.name} mark is invisible on a white card',
        );
      });

      test('${accent.name}: the mark clears $markBar:1 on the dark card', () {
        expect(
          contrast(accent.markOnDark, darkSurface),
          greaterThanOrEqualTo(markBar),
          reason: '${accent.name} mark is invisible on a dark card',
        );
      });

      test('${accent.name}: the ink is at least as dark as the mark', () {
        // The split only buys anything if `color` is the darker of the
        // two. An accent whose ink is lighter than its mark would be a
        // family that got the two the wrong way round.
        expect(
          contrast(accent.color, white),
          greaterThanOrEqualTo(contrast(accent.mark, white) - 0.001),
          reason: '${accent.name} ink is lighter than its own mark',
        );
      });
    }
  });

  group('the measurement itself', () {
    // **Literals, not palette constants.**
    //
    // These two read `AppColors.accentBlue` and `accentBlueDark` until
    // the palette moved to Ocean Blue, at which point they failed — and
    // they were right to fail, but for the wrong reason: a check on the
    // *method* that reads the thing being measured is a palette test
    // wearing a method test's name. It cannot tell "the maths broke"
    // from "the colour changed", which is the one distinction it exists
    // to make. Fixed values only from here.

    test('black on white is 21:1, the maximum the scale allows', () {
      expect(contrast(const Color(0xFF000000), pureWhite), closeTo(21.0, 0.01));
    });

    test('#767676 on white is 4.54:1, the canonical AA boundary grey', () {
      expect(contrast(const Color(0xFF767676), pureWhite), closeTo(4.54, 0.01));
    });

    test('#2563EB on white is 5.17:1', () {
      // The blue this palette used to be built around. Kept as a
      // literal because it is a known-good figure, not because the app
      // still uses it.
      expect(contrast(const Color(0xFF2563EB), pureWhite), closeTo(5.17, 0.01));
    });

    test('a colour against itself is 1:1', () {
      expect(contrast(pureWhite, pureWhite), closeTo(1.0, 0.0001));
    });
  });
}

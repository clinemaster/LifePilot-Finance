import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Every icon chip, in both themes, measured rather than trusted.
///
/// `AppIconTone` quotes twelve ratios in its doc comment and
/// `AppIconBadge` has no label parameter *because* of four of them.
/// Comments go stale and swatches get nudged, so the figures are
/// recomputed here.
///
/// ## The bar is 3:1, and that is the whole argument for the component
///
/// WCAG 1.4.11 asks 3:1 of a non-text mark; 1.4.3 asks 4.5:1 of text. A
/// glyph in a chip is a mark, so 3:1 is the floor — and four of the
/// twelve pairs sit between the two bars, which is exactly why nothing
/// in that chip is allowed to be a word. If a future change took all
/// twelve over 4.5:1 this test would say so, and only then could the
/// component safely grow a label.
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

  /// Both ends of a chip's gradient, so the check is of the whole chip
  /// rather than of one stop.
  List<Color> stopsOf(AppIconTone tone, Brightness brightness) =>
      tone.gradientOn(brightness).colors;

  for (final brightness in Brightness.values) {
    final theme = brightness == Brightness.dark ? 'dark' : 'light';

    group('$theme theme', () {
      test('every tone clears 3:1 as a mark, at every stop', () {
        for (final tone in AppIconTone.values) {
          final ink = tone.inkOn(brightness);

          for (final stop in stopsOf(tone, brightness)) {
            expect(
              contrast(ink, stop),
              greaterThan(3.0),
              reason: '$theme ${tone.name}: glyph on a gradient stop',
            );
          }
        }
      });

      test('the declared ground is the worst stop', () {
        // The rule the gradient is built on: it only ever moves the
        // ground *away* from the ink, so `groundOf` is a floor for the
        // whole chip and not a figure that holds at one end of it.
        //
        // This is the test that would catch somebody "improving" the
        // gradient by deepening it towards the ink, which is the version
        // that was measured and rejected: blending 14% toward the ink
        // put red-on-dark at 2.99:1.
        for (final tone in AppIconTone.values) {
          final ink = tone.inkOn(brightness);
          final floor = contrast(ink, tone.groundOf(brightness));

          for (final stop in stopsOf(tone, brightness)) {
            expect(
              contrast(ink, stop),
              greaterThanOrEqualTo(floor - 0.001),
              reason:
                  '$theme ${tone.name}: a gradient stop is worse than the '
                  'declared ground, so the measurement no longer bounds '
                  'the chip',
            );
          }
        }
      });
    });
  }

  test('a chip never carries text, and the measurement says why', () {
    // Not a style note: four pairs are between the two bars, so a label
    // in the tone's ink would be a mark pretending to be a word. The
    // count is asserted so that this reasoning cannot quietly stop
    // applying without somebody reading it again.
    final belowText = <String>[];

    for (final brightness in Brightness.values) {
      final theme = brightness == Brightness.dark ? 'dark' : 'light';
      for (final tone in AppIconTone.values) {
        if (tone == AppIconTone.neutral) continue;
        final ratio = contrast(tone.inkOn(brightness), tone.groundOf(brightness));
        if (ratio < 4.5) belowText.add('$theme ${tone.name}');
      }
    }

    expect(
      belowText,
      isNotEmpty,
      reason:
          'if every pair now clears 4.5:1, AppIconBadge could safely take '
          'a label — read the reasoning in app_icon_tone.dart before '
          'deleting this',
    );
  });

  test('neutral claims no meaning', () {
    // The one tone that must not read as a colour: it is for chips that
    // would otherwise imply a module they do not belong to.
    for (final brightness in Brightness.values) {
      final tone = AppIconTone.neutral;
      expect(
        tone.inkOn(brightness),
        isNot(equals(AppIconTone.brand.inkOn(brightness))),
      );
    }
  });

  test('every module names a tone that exists', () {
    // `byModule` is the one place the spread of colour across the app can
    // be read and judged, so an entry pointing at nothing would make it
    // lie about coverage.
    for (final entry in AppIconTone.byModule.entries) {
      expect(AppIconTone.values, contains(entry.value), reason: entry.key);
      expect(
        AppIconTone.forModule(entry.key),
        entry.value,
        reason: '${entry.key} does not resolve to its own tone',
      );
    }

    // And an unknown module falls back to the brand rather than throwing
    // or picking whatever is first in the enum.
    expect(AppIconTone.forModule('not-a-module'), AppIconTone.brand);
  });
}

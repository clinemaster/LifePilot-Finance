import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Every neutral in the light theme leans warm.
///
/// ## The defect this exists for
///
/// The surfaces were a cool blue-grey family and were changed to a warm
/// one. Three values did not come along, because they were the surface
/// ramp wearing different names: `chartGrid` held `border`'s exact
/// value, `chartAxis` held `borderStrong`'s, `chartTrack` held
/// `surfaceMuted`'s. The result reached a device before it reached
/// anyone's attention — the balance ring's unfilled arc was 3,316
/// pixels of cool grey sitting on a warm card.
///
/// **Not one test failed.** Every contrast pairing still passed, and
/// they were right to: the luminance had not moved. Being the wrong
/// *hue* is not being the wrong *brightness*, and nothing in this suite
/// looked at hue. That is the gap this file closes.
///
/// ## Why "neutral" is a list and not a threshold
///
/// The obvious rule — "anything near grey must be warm" — does not
/// work, and the measurement says why. `accentGreenTint` (`#F1F8F2`)
/// and `incomeSurface` (`#F0FDF4`) are within a few points of grey and
/// are *supposed* to lean green: they are the pale end of a colour that
/// means something. A chroma threshold cannot tell them from a border.
///
/// What separates them is **role**, so role is what is written down.
/// [_neutrals] are the colours that belong to no family: the page, the
/// cards, the lines between them, the ink, and the chart chrome. They
/// have no meaning to carry, so their only job is to agree with the
/// theme. Everything else is exempt by construction.
///
/// ## The dark theme is not covered, on purpose
///
/// Its palette is a cool slate family throughout and internally
/// consistent. A warm light theme beside a cool dark one is a choice,
/// not an oversight, and a gate that forced both would be asserting a
/// decision nobody has made.
void main() {
  /// Colours that belong to no hue family.
  ///
  /// Add to this when adding a neutral. The guard below fails the build
  /// if a near-grey appears in `app_colors.dart` that is neither listed
  /// here nor named after a family, so forgetting is loud.
  final neutrals = <String, Color>{
    'surface': AppColors.surface,
    'background': AppColors.background,
    'surfaceMuted': AppColors.surfaceMuted,
    'border': AppColors.border,
    'borderStrong': AppColors.borderStrong,
    'textPrimary': AppColors.textPrimary,
    'textSecondary': AppColors.textSecondary,
    'textTertiary': AppColors.textTertiary,
    'textDisabled': AppColors.textDisabled,
    'chartGrid': AppColors.chartGrid,
    'chartAxis': AppColors.chartAxis,
    'chartTrack': AppColors.chartTrack,
    'chartContext': AppColors.chartContext,
  };

  int warmth(Color c) =>
      (c.r * 255).round() - (c.b * 255).round();

  group('every light-theme neutral leans warm', () {
    neutrals.forEach((name, colour) {
      test('$name is not cool', () {
        expect(
          warmth(colour),
          greaterThanOrEqualTo(0),
          reason:
              '$name has blue exceeding red by ${-warmth(colour)}. '
              'A cool neutral on a warm page is the mismatch that put '
              '3,316 pixels of blue-grey inside the balance ring.',
        );
      });
    });

    test('and the ramp is warm enough to read as warm', () {
      // Zero would technically pass "not cool" while looking grey. The
      // ramp proper — the surfaces somebody actually sees a lot of —
      // has to commit. Pure white is the exception it cannot: it has no
      // hue to lean.
      for (final name in [
        'background',
        'surfaceMuted',
        'border',
        'borderStrong',
      ]) {
        expect(
          warmth(neutrals[name]!),
          greaterThanOrEqualTo(5),
          reason: '$name is too close to neutral grey to read as warm',
        );
      }
    });
  });

  group('the chart chrome follows the surface ramp', () {
    // These were duplicated values once, which is how they were left
    // behind. Identity rather than similarity, so they cannot drift
    // apart again without this failing.
    test('chartGrid is border', () {
      expect(AppColors.chartGrid, AppColors.border);
    });

    test('chartAxis is borderStrong', () {
      expect(AppColors.chartAxis, AppColors.borderStrong);
    });

    test('chartTrack is surfaceMuted', () {
      expect(AppColors.chartTrack, AppColors.surfaceMuted);
    });
  });

  group('the guard', () {
    /// Families whose pale end is *supposed* to carry a hue.
    const families = [
      'accent',
      'income',
      'expense',
      'savings',
      'success',
      'warning',
      'error',
      'info',
      'primary',
      'canvas',
      'onPrimary',
      'textOnDark',
      'chartSeries',
      'chartSequential',
    ];

    test('no near-grey escapes classification', () {
      final source = File(
        'lib/core/design_system/tokens/app_colors.dart',
      ).readAsStringSync();

      final declaration = RegExp(
        r'static const Color (\w+) = Color\(0x([0-9A-Fa-f]{8})\)',
      );

      final unclassified = <String>[];
      for (final match in declaration.allMatches(source)) {
        final name = match.group(1)!;
        if (name.startsWith('dark')) continue; // the other theme
        if (neutrals.containsKey(name)) continue;
        if (families.any(name.startsWith)) continue;

        final hex = match.group(2)!;
        final r = int.parse(hex.substring(2, 4), radix: 16);
        final g = int.parse(hex.substring(4, 6), radix: 16);
        final b = int.parse(hex.substring(6, 8), radix: 16);
        final chroma = [r, g, b].reduce((a, c) => a > c ? a : c) -
            [r, g, b].reduce((a, c) => a < c ? a : c);

        // A strong hue is carrying meaning and needs no listing. A
        // near-grey that belongs to nothing is a neutral somebody
        // forgot.
        if (chroma <= 20) unclassified.add('$name (#$hex, chroma $chroma)');
      }

      expect(
        unclassified,
        isEmpty,
        reason:
            'these read as neutral but are in neither table — add them '
            'to the neutrals map so their warmth is checked, or name '
            'them after the family whose hue they carry',
      );
    });
  });
}

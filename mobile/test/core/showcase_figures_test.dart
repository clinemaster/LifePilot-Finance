import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// The showcase quotes contrast ratios. This checks it is telling the truth.
///
/// ## Why this exists
///
/// The design-system showcase is the screen somebody opens to learn this
/// palette, and every swatch is captioned with a measured ratio. Those
/// captions are string literals, so they do not move when a colour does
/// — and four of them had stopped being true:
///
/// * `textSecondary` said **4.76:1**. That is its value from before
///   Phase 2 Stage 39 moved the ink; it measures 7.49.
/// * `textTertiary` said **3.46:1 — large text only**, and both halves
///   were wrong. It measures 5.42, and Stage 39 removed the large-text
///   exemption outright: `app_colors.dart` records that it had been used
///   at 12pt in a hundred and twenty places, so the exemption was the
///   part that was wrong. The showcase went on teaching a rule the
///   palette no longer had.
/// * `textPrimary` and `expenseText` drifted when the surfaces went
///   warm, by smaller margins.
///
/// Two of those survived a documented rule change by about twenty
/// stages. A caption nobody re-measures is a comment, and this project
/// already knows what happens to those.
///
/// ## What it checks
///
/// The first ratio quoted in each swatch's note, against
/// [AppColors.surface] — the card the showcase actually draws them on.
/// Notes that quote a second figure for another ground (a mark on its
/// own tint) are not checked here; `accessibility_test.dart` owns those
/// pairings, and this file is about the captions, not the palette.
void main() {
  double channel(double value) => value <= 0.04045
      ? value / 12.92
      : math.pow((value + 0.055) / 1.055, 2.4).toDouble();

  double luminance(Color c) =>
      0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);

  double contrast(Color a, Color b) {
    final la = luminance(a);
    final lb = luminance(b);
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  /// The swatches the showcase draws, by the `finance.<field>` it reads.
  final fields = <String, Color>{
    'income': AppColors.income,
    'incomeText': AppColors.incomeText,
    'expense': AppColors.expense,
    'expenseText': AppColors.expenseText,
    'savings': AppColors.savings,
    'savingsText': AppColors.savingsText,
    'warning': AppColors.warning,
    'warningText': AppColors.warningText,
    'textPrimary': AppColors.textPrimary,
    'textSecondary': AppColors.textSecondary,
    'textTertiary': AppColors.textTertiary,
    'textDisabled': AppColors.textDisabled,
  };

  test('every ratio the showcase quotes is the one it measures', () {
    final source = File(
      'lib/showcase/showcase_sections.dart',
    ).readAsStringSync();

    // color: finance.X,  name: '...',  note: 'N:1 — ...'
    final swatch = RegExp(
      r"color: finance\.(\w+),\s*\n\s*name: '[^']+',\s*\n\s*note: '([\d.]+):1",
      multiLine: true,
    );

    final wrong = <String>[];
    var checked = 0;

    for (final match in swatch.allMatches(source)) {
      final field = match.group(1)!;
      final claimed = double.parse(match.group(2)!);
      final colour = fields[field];
      if (colour == null) continue; // a swatch this test does not know

      checked++;
      final actual = contrast(colour, AppColors.surface);
      if ((actual - claimed).abs() >= 0.06) {
        wrong.add(
          '$field: the showcase says ${claimed.toStringAsFixed(2)}:1, '
          'it measures ${actual.toStringAsFixed(2)}:1',
        );
      }
    }

    expect(
      checked,
      greaterThanOrEqualTo(fields.length),
      reason:
          'the regex matched $checked swatches but the palette has '
          '${fields.length} — the showcase was reshaped and this gate '
          'stopped reading it, which is worse than it failing',
    );

    expect(
      wrong,
      isEmpty,
      reason:
          'the showcase is the screen people read to learn this palette, '
          'so a caption that drifted is teaching the wrong number',
    );
  });
}

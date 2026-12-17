import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';

/// The density decisions, as relationships rather than as numbers.
///
/// ## Why relationships and not a size
///
/// A test asserting `cardPadding == 12` says nothing a reader could not
/// get from the constant, and fails the moment somebody deliberately
/// retunes it. What is worth holding is the **shape of the design**:
/// that the gap between cards is tighter than the padding inside one,
/// that nothing pressable shrank when the paddings did, and that the
/// card radius stayed in the band this design works in.
///
/// Deliberately not a gate on measured card heights. Those depend on the
/// mock ledger, so a seeded transaction added for an unrelated reason
/// would fail it — the brittleness this project already refuses in
/// timing gates and golden files. `probe_density_test` measured the
/// before and after by hand; this keeps the decisions it was measuring.
void main() {
  group('the density tokens', () {
    test('a card is padded less than it used to be, and no less than 8', () {
      // The floor matters as much as the ceiling: below 8 the text
      // starts touching the border and "compact" becomes "cramped",
      // which is the failure mode the brief names.
      expect(AppSpacing.cardPadding, lessThanOrEqualTo(12));
      expect(AppSpacing.cardPadding, greaterThanOrEqualTo(8));
    });

    test('cards sit closer to each other than their own contents', () {
      // What makes a column of cards read as one list rather than as a
      // scatter of separate objects.
      expect(AppSpacing.cardGap, lessThan(AppSpacing.cardPadding));
    });

    test('a section break is still the largest gap on a screen', () {
      expect(AppSpacing.sectionGap, greaterThan(AppSpacing.cardGap));
      expect(AppSpacing.sectionGap, greaterThan(AppSpacing.cardPadding));
    });

    test('the card radius is in the band this design uses', () {
      expect(AppRadius.card, greaterThanOrEqualTo(12));
      expect(AppRadius.card, lessThanOrEqualTo(18));
      // And still equal to the controls'. `theme_test.dart` owns that
      // invariant; this line is here so a future density pass that
      // reaches for the radius again meets it in both places.
      expect(AppRadius.card, AppRadius.button);
    });

    test('nothing pressable shrank when the paddings did', () {
      // The one number the density pass was not allowed to touch.
      // Material and WCAG both ask 48.
      expect(AppSpacing.minTouchTarget, greaterThanOrEqualTo(48));
    });
  });

  group('no card opts out of the shared padding', () {
    /// `EdgeInsets.all(AppSpacing.xl)` and bigger, anywhere a card is
    /// drawn, is how a surface quietly keeps its old proportions while
    /// every other card gets tighter.
    ///
    /// `BalanceCard` was exactly that: it padded at `xl`, the most
    /// generous value in the scale, and survived the first pass only
    /// because nothing on the dashboard draws it any more. A component
    /// still in the showcase is still shipped.
    test('no widget under core/widgets pads a card past cardPadding', () {
      final offenders = <String>[];
      final dir = Directory('lib/core/widgets');

      for (final file in dir.listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart')) continue;
        final source = file.readAsStringSync();
        if (!source.contains('AppCard(') &&
            !source.contains('AppRadius.cardAll')) {
          continue;
        }
        for (final big in ['xl', 'xxl', 'xxxl']) {
          if (source.contains('padding: const EdgeInsets.all(AppSpacing.$big)')) {
            offenders.add('${file.path}: EdgeInsets.all(AppSpacing.$big)');
          }
        }
      }

      expect(
        offenders,
        isEmpty,
        reason:
            'a card padded past the shared value keeps its old bulk '
            'while everything around it tightens',
      );
    });
  });
}

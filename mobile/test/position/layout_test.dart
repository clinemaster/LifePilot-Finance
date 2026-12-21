import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Every position screen, at every size and text size a phone has.
///
/// Three widths crossed with three text scales, plus the longer language —
/// decision D124's method, and the one this feature most needs: a net
/// worth is a long number, a currency code sits beside it, and *Still to
/// pay* next to *TSh 11,800,000* is exactly the Row-with-one-intrinsic-
/// child shape Stage 32 found nine overflows of.
void main() {
  const sizes = <String, Size>{
    'a phone': PositionHarness.phone,
    'a small phone': PositionHarness.smallPhone,
    'a narrow tall phone': PositionHarness.narrowTall,
  };

  /// What Android's font-size setting actually offers.
  const scales = [1.0, 1.3, 2.0];

  for (final entry in sizes.entries) {
    for (final scale in scales) {
      group('${entry.key} at ${scale}x text', () {
        Future<void> check(WidgetTester tester, String route) async {
          await PositionHarness.pump(
            tester,
            route: route,
            size: entry.value,
            textScale: scale,
          );

          // An overflow is an exception, and a screen that threw one is a
          // screen with content nobody can see.
          expect(tester.takeException(), isNull, reason: route);
        }

        testWidgets('the hub', (tester) => check(tester, Routes.position));

        testWidgets(
          'the accounts',
          (tester) => check(tester, Routes.positionAccounts),
        );

        testWidgets(
          'the assets',
          (tester) => check(tester, Routes.positionAssets),
        );

        testWidgets(
          'the liabilities',
          (tester) => check(tester, Routes.positionLiabilities),
        );

        testWidgets(
          'the history',
          (tester) => check(tester, Routes.positionHistory),
        );

        // Release 2 Phase J. Both hold long sentences -- *nothing here is
        // corrected automatically* and the rate history note -- which is
        // the shape that breaks at 2.0x text.
        testWidgets(
          'checking the books',
          (tester) => check(tester, Routes.positionReconcile),
        );

        testWidgets(
          'the exchange rates',
          (tester) => check(tester, Routes.positionRates),
        );

        // Release 2 Phase L, §10. Two account pickers, two amount fields
        // in two different currencies, a fee and a date -- the densest
        // form in this feature and the one most likely to overflow.
        testWidgets(
          'exchanging currency',
          (tester) => check(tester, Routes.positionExchange),
        );

        testWidgets(
          'the setup flow',
          (tester) => check(tester, Routes.positionSetup),
        );

        testWidgets(
          'a new account',
          (tester) => check(tester, Routes.positionAccountNew),
        );

        testWidgets(
          'editing an account',
          (tester) => check(tester, Routes.positionAccountEdit('1')),
        );

        testWidgets(
          'a new asset',
          (tester) => check(tester, Routes.positionAssetNew),
        );

        testWidgets(
          'editing an asset',
          (tester) => check(tester, Routes.positionAssetEdit('3')),
        );

        testWidgets(
          'a new debt',
          (tester) => check(tester, Routes.positionLiabilityNew),
        );

        // The longest form in the feature: a lender, two amounts, a rate
        // and a repayment line, plus the restatement button an edit adds.
        testWidgets(
          'editing a debt',
          (tester) => check(tester, Routes.positionLiabilityEdit('5')),
        );
      });
    }
  }

  group('in Kiswahili, which runs longer', () {
    for (final entry in sizes.entries) {
      testWidgets('the hub and the lists fit ${entry.key}', (tester) async {
        for (final route in [
          Routes.position,
          Routes.positionAccounts,
          Routes.positionLiabilities,
          Routes.positionSetup,
        ]) {
          await PositionHarness.pump(
            tester,
            route: route,
            size: entry.value,
            locale: const Locale('sw'),
          );

          expect(tester.takeException(), isNull, reason: '$route in Kiswahili');
        }
      });
    }
  });
}

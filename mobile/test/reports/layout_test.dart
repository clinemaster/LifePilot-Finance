import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// A report with nothing in it, at an accessibility text size.
///
/// Phase 2 Stage 32. The Kiswahili sweep covers these screens with data
/// at three text scales; it cannot reach the **empty** year, because the
/// harness it uses seeds a ledger. An empty report is a real state — a
/// year somebody has not recorded anything in — and its screen is a
/// centred icon, a title and a sentence inside a box the bar and the year
/// stepper have already taken their share of.
///
/// It passes. That is worth a test rather than an assumption: the same
/// shape one Expanded away — two fixed-height loading skeletons — did
/// not, and overflowed by 27 pixels until this stage.
void main() {
  for (final route in const [Routes.reports, Routes.reportsAnnual]) {
    testWidgets('empty $route at 2.0x', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await ReportsHarness.pump(
        tester,
        route: route,
        seed: const [],
        size: const Size(320, 568),
      );
      expect(tester.takeException(), isNull, reason: route);
    });
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// The four screens before there is an account, at every size and text
/// size a phone has.
///
/// Phase 2 Stage 33, closing part of risk **R80**. These were swept at no
/// text scale at all, and they are the **first four screens anybody
/// sees** — including somebody who turned the font size up before
/// installing the app, which is exactly the person who would.
///
/// They are also the only screens in the product that cannot be reached
/// by route: each one is a step, and the step before it has to be
/// completed first. So this sweep walks the flow.
void main() {
  const sizes = <String, Size>{
    'a phone': Size(393, 851),
    'a small phone': Size(320, 568),
    'a narrow tall phone': Size(360, 780),
  };

  const scales = <double>[1.0, 1.3, 2.0];

  for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
    for (final scale in scales) {
      group('$name at ${scale}x text', () {
        testWidgets('the welcome screen', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          await OnboardingHarness.pump(tester, size: size);

          expect(tester.takeException(), isNull, reason: Routes.welcome);
        });

        testWidgets('and the three steps after it', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          final harness = await OnboardingHarness.pump(tester, size: size);

          // One walk, asserting at each step. The harness's
          // `reachPreferences` and `reachCompletion` each start from the
          // welcome screen, so calling them in sequence would sign in
          // three times — the steps are taken by hand here instead.
          await harness.signIn(tester);
          expect(
            tester.takeException(),
            isNull,
            reason: Routes.onboardingProfile,
          );

          await harness.next(tester);
          expect(
            tester.takeException(),
            isNull,
            reason: Routes.onboardingPreferences,
          );

          await harness.next(tester);
          expect(
            tester.takeException(),
            isNull,
            reason: Routes.onboardingComplete,
          );
        });
      });
    }
  }
}

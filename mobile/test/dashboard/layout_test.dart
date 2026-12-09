import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/dashboard/data/mock_dashboard_repository.dart';

import 'harness.dart';

/// The first screen of the app, at three sizes and three text scales.
///
/// ## Why this did not exist until Stage 13
///
/// Every module added in Phase 2 brought a sweep of its own — the
/// wallet's, the notepad's, Module C's — and the screens that predate
/// them never got one. So the dashboard, which is where everybody lands,
/// was the only part of the app whose layout nothing checked.
///
/// Module C's sweep found that from the outside: its harness boots the
/// real app, the app opens on the dashboard, and twenty-one of its cases
/// were failing on exceptions **the dashboard** had thrown. That was
/// recorded as **R54** in Stage 11, left alone in Stage 12 as somebody
/// else's defect, and is fixed here with the sweep that should have
/// caught it.
///
/// ## What it holds
///
/// An overflow is an exception, and a screen that threw one is a screen
/// with content nobody can see. Checked portably rather than with a
/// screenshot, for the reason `CLAUDE.md` gives: font hinting differs
/// between machines, so a golden fails on CI for reasons that have
/// nothing to do with the design.
void main() {
  const sizes = <String, Size>{
    'a small phone': Size(320, 568),
    'a phone': Size(393, 851),
    'a narrow tall phone': Size(360, 780),
  };

  /// Android's font-size setting reaches 1.3 in Display size and 2.0 with
  /// accessibility sizes on.
  const scales = <double>[1.0, 1.3, 2.0];

  for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
    for (final scale in scales) {
      group('$name at ${scale}x text', () {
        Future<void> open(
          WidgetTester tester, {
          MockDataMode data = MockDataMode.populated,
        }) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          await DashboardHarness.pump(tester, size: size, data: data);
        }

        void fits(WidgetTester tester, String what) {
          expect(tester.takeException(), isNull, reason: what);
        }

        testWidgets('the dashboard, as far as it scrolls', (tester) async {
          await open(tester);
          fits(tester, 'the top of the dashboard');

          // Every section, not only the ones above the fold: the budget
          // card and the trend legend — the two that overflowed — are
          // both further down.
          await DashboardHarness.scrollTo(tester, find.text('Recent activity'));
          fits(tester, 'the whole dashboard');
        });

        testWidgets('and an empty one', (tester) async {
          await open(tester, data: MockDataMode.empty);
          fits(tester, 'the empty dashboard');
        });
      });
    }
  }
}

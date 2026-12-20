import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/statements/data/mock_statements_repository.dart';
import 'package:lifepilot_finance/features/statements/presentation/widgets/statement_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Every statement screen, at every size and text size a phone has.
///
/// Three widths crossed with three text scales, plus the longer language
/// — decision D124's method, and the one this feature most needs. A
/// statement is the densest screen in this product: a section name beside
/// a nine-figure total, a category under it with *14 entries* beneath,
/// and a comparison row carrying two amounts and a percentage. Every one
/// of those is the Row-with-one-intrinsic-child shape Stage 32 found nine
/// overflows of.
///
/// *Mortgages and vehicle finance* is the longest label the product has,
/// and *Rehani na mikopo ya magari* is longer still — which is why the
/// Kiswahili pass is here rather than only in the shared sweep.
void main() {
  const sizes = <String, Size>{
    'a phone': StatementsHarness.phone,
    'a small phone': StatementsHarness.smallPhone,
    'a narrow tall phone': StatementsHarness.narrowTall,
  };

  /// What Android's font-size setting actually offers.
  const scales = [1.0, 1.3, 2.0];

  for (final entry in sizes.entries) {
    for (final scale in scales) {
      group('${entry.key} at ${scale}x text', () {
        Future<void> check(
          WidgetTester tester,
          String route, {
          Locale? locale,
        }) async {
          await StatementsHarness.pump(
            tester,
            route: route,
            size: entry.value,
            textScale: scale,
            locale: locale,
          );

          // An overflow is an exception, and a screen that threw one is a
          // screen with content nobody can see.
          expect(tester.takeException(), isNull, reason: route);
        }

        testWidgets('the hub', (tester) => check(tester, Routes.statements));

        testWidgets(
          'the income statement',
          (tester) => check(tester, Routes.statementsIncome),
        );

        testWidgets(
          'the position statement',
          (tester) => check(tester, Routes.statementsPosition),
        );

        testWidgets(
          'the comparative statement',
          (tester) => check(tester, Routes.statementsComparative),
        );

        testWidgets(
          'the saved statements',
          (tester) => check(tester, Routes.statementsSaved),
        );

        testWidgets(
          'one saved statement',
          (tester) => check(tester, Routes.statementsSavedDetail('1')),
        );

        // The sections expanded, which is where the longest rows are: a
        // category label, its entry count and a figure in one row.
        testWidgets('the income statement, opened up', (tester) async {
          await StatementsHarness.pump(
            tester,
            route: Routes.statementsIncome,
            size: entry.value,
            textScale: scale,
          );

          for (final card in find.byType(StatementSectionCard).evaluate()) {
            await tester.tap(find.byWidget(card.widget), warnIfMissed: false);
            await tester.pumpAndSettle();
          }

          expect(tester.takeException(), isNull);
        });

        // Kiswahili, where every section label is longer. The hub and the
        // position statement carry the two longest.
        testWidgets(
          'the hub in Kiswahili',
          (tester) => check(
            tester,
            Routes.statements,
            locale: AppLanguage.swahili.asLocale,
          ),
        );

        testWidgets(
          'the position statement in Kiswahili',
          (tester) => check(
            tester,
            Routes.statementsPosition,
            locale: AppLanguage.swahili.asLocale,
          ),
        );

        testWidgets(
          'the comparative statement in Kiswahili',
          (tester) => check(
            tester,
            Routes.statementsComparative,
            locale: AppLanguage.swahili.asLocale,
          ),
        );

        // A ledger with nothing in it. Every screen here has an empty
        // state and the dashboard's own lesson (Stage 33) is that none of
        // them had ever been drawn at the text size somebody chose.
        testWidgets('an empty ledger', (tester) async {
          await StatementsHarness.pump(
            tester,
            route: Routes.statementsIncome,
            seed: const <MockPosting>[],
            size: entry.value,
            textScale: scale,
          );

          expect(tester.takeException(), isNull);
        });

        testWidgets('a read that fails', (tester) async {
          await StatementsHarness.pump(
            tester,
            route: Routes.statements,
            brokenReads: true,
            size: entry.value,
            textScale: scale,
          );

          expect(tester.takeException(), isNull);
        });
      });
    }
  }
}

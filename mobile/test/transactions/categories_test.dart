import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/core/widgets/app_states.dart';
import 'package:lifepilot_finance/features/transactions/data/mock_category_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// The categories an account invents for itself, on screen.
///
/// Release 2 Phase E2b. The test worth reading first is
/// `records filed under it are moved where the user says`, because the
/// two-step delete is the whole product decision: never `RESTRICT`, never
/// a silent move to *Other*.
void main() {
  Future<TransactionsHarness> open(
    WidgetTester tester, {
    CategoryScenario categories = CategoryScenario.none,
    bool brokenReads = false,
  }) async {
    final harness = await TransactionsHarness.pump(
      tester,
      route: Routes.categories,
      categories: categories,
      brokenReads: brokenReads,
    );
    await tester.pumpAndSettle();
    return harness;
  }

  group('the list', () {
    testWidgets('a new account has none of its own', (tester) async {
      await open(tester);

      expect(find.text('No categories of your own'), findsOneWidget);
      // And it says what the shipped list already covers, rather than
      // leaving somebody to wonder whether the screen is broken.
      expect(find.textContaining('thirty-five'), findsOneWidget);
    });

    testWidgets('its own are listed under the side they belong to', (
      tester,
    ) async {
      await open(tester, categories: CategoryScenario.seeded);

      expect(find.text('Shule'), findsOneWidget);
      expect(find.text('Mradi'), findsOneWidget);
      expect(find.text('Expense'), findsOneWidget);
      expect(find.text('Income'), findsOneWidget);
    });

    testWidgets('a read that fails is an error somebody can retry', (
      tester,
    ) async {
      await open(tester, categories: CategoryScenario.seeded, brokenReads: true);

      // The screen that *manages* them has a real error state, which is
      // why this feature's mock takes the switch at all. A picker, by
      // contrast, falls back to the shipped list and says nothing.
      expect(find.text('Shule'), findsNothing);
      expect(find.byType(ErrorState), findsOneWidget);
    });
  });

  group('adding one', () {
    testWidgets('it appears in the list', (tester) async {
      await open(tester);

      await tester.tap(find.text('Add a category'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'Shule');
      await tester.tap(find.text('Add a category').last);
      await tester.pumpAndSettle();

      expect(find.text('Shule'), findsOneWidget);
      expect(find.text('No categories of your own'), findsNothing);
    });

    testWidgets('and in the picker on a form, behind More', (tester) async {
      final harness = await TransactionsHarness.pump(
        tester,
        route: Routes.transactionNewOfType('expense'),
        categories: CategoryScenario.seeded,
      );
      await tester.pumpAndSettle();
      expect(harness.repository, isNotNull);

      // `mine` is the last group, so it is in the sheet rather than on
      // the form -- which is D393 deliberately: an account's own must not
      // push the everyday ones off a form one category at a time.
      expect(find.text('Shule'), findsNothing);

      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();

      expect(find.text('Shule'), findsOneWidget);
    });

    testWidgets('a name the account already has is refused under the field', (
      tester,
    ) async {
      await open(tester, categories: CategoryScenario.seeded);

      await tester.tap(find.text('Add a category'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'shule');
      await tester.tap(find.text('Add a category').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('already have a category'), findsOneWidget);
      // Still open, with what they typed, so the fix is one edit away.
      expect(find.text('shule'), findsOneWidget);
    });

    testWidgets('and so is a name with nothing in it', (tester) async {
      await open(tester);

      await tester.tap(find.text('Add a category'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), '!!!');
      await tester.tap(find.text('Add a category').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('letters or numbers'), findsOneWidget);
    });
  });

  group('removing one', () {
    testWidgets('one nothing points at goes at once', (tester) async {
      await open(tester, categories: CategoryScenario.seeded);

      await tester.tap(find.byTooltip('Remove').first);
      await tester.pumpAndSettle();

      expect(find.text('Shule'), findsNothing);
      expect(find.textContaining('removed'), findsWidgets);
    });

    testWidgets('records filed under it are moved where the user says', (
      tester,
    ) async {
      await open(tester, categories: CategoryScenario.inUse);

      await tester.tap(find.byTooltip('Remove').first);
      await tester.pumpAndSettle();

      // The first request is refused, and the server's own sentence says
      // how many records are involved. The app does not count anything
      // and does not parse the number back out of the sentence.
      expect(find.text('Move these records'), findsOneWidget);
      expect(find.textContaining('3 of your records'), findsOneWidget);

      // Destinations are there to choose from.
      expect(find.text('Transport'), findsOneWidget);

      // And the category going away is **not** one of them. Counted
      // rather than scoped to a widget type: the row behind the sheet
      // still says Shule, so one occurrence means the sheet is not
      // offering it and two would mean it is.
      //
      // Scoping it by type is what the first version of this assertion
      // tried, with `find.widgetWithText(ListTile, …)` — and it can
      // never match, because the `ListTile` on screen is `material_ui`'s
      // and the one a test imports from `flutter/material.dart` is a
      // different class. Worth knowing before writing another finder
      // against this design system.
      expect(find.text('Shule'), findsOneWidget);

      await tester.tap(find.text('Transport'));
      await tester.pumpAndSettle();

      expect(find.textContaining('records moved'), findsOneWidget);
      expect(find.text('Shule'), findsNothing);
      expect(find.text('Mradi'), findsOneWidget, reason: 'the other stays');
    });

    /// The sheet the route sweep cannot reach.
    ///
    /// `test/transactions/layout_test.dart` opens `/categories` at three
    /// widths and three text scales and never opens this, because it is
    /// behind two taps and a refusal — and that is exactly where the
    /// overflow was: twenty-one destinations in a sheet, **909 pixels**
    /// past the bottom. A sweep that stops at routes would have shipped
    /// it.
    for (final size in const [Size(320, 568), Size(393, 851)]) {
      for (final scale in const [1.0, 2.0]) {
        testWidgets(
          'the destinations fit ${size.width.toInt()}px at ${scale}x text',
          (tester) async {
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );

            await TransactionsHarness.pump(
              tester,
              route: Routes.categories,
              categories: CategoryScenario.inUse,
              size: size,
            );
            await tester.pumpAndSettle();

            await tester.tap(find.byTooltip('Remove').first);
            await tester.pumpAndSettle();

            expect(find.text('Move these records'), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets('changing their mind leaves it exactly as it was', (
      tester,
    ) async {
      await open(tester, categories: CategoryScenario.inUse);

      await tester.tap(find.byTooltip('Remove').first);
      await tester.pumpAndSettle();
      expect(find.text('Move these records'), findsOneWidget);

      // Dismiss the sheet without choosing.
      Navigator.of(tester.element(find.text('Move these records'))).pop();
      await tester.pumpAndSettle();

      expect(find.text('Shule'), findsOneWidget);
    });
  });
}

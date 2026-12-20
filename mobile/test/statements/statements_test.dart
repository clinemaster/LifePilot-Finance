import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/statements/data/mock_statements_repository.dart';
import 'package:lifepilot_finance/features/statements/domain/statement.dart';
import 'package:lifepilot_finance/features/statements/presentation/providers/statement_providers.dart';
import 'package:lifepilot_finance/features/statements/presentation/widgets/statement_widgets.dart';

import 'harness.dart';

/// What the statement screens show, and what tapping them does.
///
/// Release 2 Phase K. The arithmetic is
/// `test/statements/mock_statements_repository_test.dart`; this is the
/// half that pumps a widget tree, so **nothing here awaits a repository**
/// — `Future.delayed` is scheduled on the test binding's fake clock and
/// only a pump advances it, which is a hang rather than a failure.
void main() {
  group('the hub', () {
    testWidgets('shows the period, the totals and both charts', (tester) async {
      await StatementsHarness.pump(tester);

      expect(find.byType(StatementPeriodSelector), findsOneWidget);
      expect(find.byType(CategoryBreakdown), findsNWidgets(2));
      expect(find.text('Total income'), findsOneWidget);
      expect(find.text('Total expenses'), findsOneWidget);
    });

    testWidgets('leads to each of the four statements', (tester) async {
      await StatementsHarness.pump(tester);

      // Scrolled to, because the rows sit below the dashboard and a
      // `ListView` builds lazily — a row past the viewport is **absent
      // from the widget tree** rather than merely off screen, which is
      // D391's lesson and the reason `findsWidgets` alone would be a
      // false negative here.
      for (final title in [
        'Income statement',
        'Statement of financial position',
        'Comparative',
        'Saved statements',
      ]) {
        await StatementsHarness.scrollTo(tester, find.text(title));
        expect(find.text(title), findsWidgets, reason: title);
      }
    });

    testWidgets('opens the income statement from a chart', (tester) async {
      // §7's drill-through leads into §3's own screens rather than a
      // parallel set.
      await StatementsHarness.pump(tester);
      await StatementsHarness.scrollTo(tester, find.text('Where it came from'));

      await tester.tap(find.text('Income statement').first);
      await tester.pumpAndSettle();

      expect(find.byType(StatementSectionCard), findsWidgets);
    });

    testWidgets('says where an export comes from', (tester) async {
      // §8's exports are the server's, and the app says so rather than
      // offering a button that cannot work. A sentence somebody can read
      // is the honest form of a limitation.
      await StatementsHarness.pump(tester);
      await StatementsHarness.scrollTo(
        tester,
        find.textContaining('PDF and spreadsheet'),
      );

      expect(find.textContaining('PDF and spreadsheet'), findsOneWidget);
    });

    testWidgets('shows the error state when a read fails', (tester) async {
      await StatementsHarness.pump(tester, brokenReads: true);

      expect(find.byType(ErrorState), findsOneWidget);
    });
  });

  group('the income statement', () {
    testWidgets('groups categories under their sections', (tester) async {
      await StatementsHarness.pump(tester, route: Routes.statementsIncome);

      expect(find.text('Earned income'), findsOneWidget);
      expect(find.text('Everyday spending'), findsOneWidget);
    });

    testWidgets('expands a section to its categories', (tester) async {
      await StatementsHarness.pump(tester, route: Routes.statementsIncome);

      // Collapsed to begin with: a statement that opened with nine
      // sections and forty categories showing would bury the totals that
      // are the point.
      expect(find.text('Salary'), findsNothing);

      await tester.tap(find.text('Earned income'));
      await tester.pumpAndSettle();

      expect(find.text('Salary'), findsOneWidget);
    });

    testWidgets('a category says how many entries are behind it', (
      tester,
    ) async {
      await StatementsHarness.pump(tester, route: Routes.statementsIncome);
      await tester.tap(find.text('Earned income'));
      await tester.pumpAndSettle();

      expect(find.textContaining('entries'), findsWidgets);
    });

    testWidgets('a category opens the entries behind it', (tester) async {
      // §3's *expand categories and inspect the underlying transactions*.
      await StatementsHarness.pump(tester, route: Routes.statementsIncome);

      await tester.tap(find.text('Earned income'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salary'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Salary'), findsWidgets);
    });

    testWidgets('shows the totals and the net', (tester) async {
      await StatementsHarness.pump(tester, route: Routes.statementsIncome);

      await StatementsHarness.scrollTo(tester, find.text('Total expenses'));
      expect(find.text('Total expenses'), findsOneWidget);

      await StatementsHarness.scrollTo(tester, find.text('Net surplus'));
      expect(find.text('Net surplus'), findsOneWidget);
    });

    testWidgets('a period with nothing in it says so', (tester) async {
      await StatementsHarness.pump(
        tester,
        route: Routes.statementsIncome,
        seed: const <MockPosting>[],
      );

      expect(
        find.text('Nothing was recorded for this period.'),
        findsOneWidget,
      );
    });
  });

  group('the statement of financial position', () {
    testWidgets('shows what is held, what is owed and what that leaves', (
      tester,
    ) async {
      await StatementsHarness.pump(tester, route: Routes.statementsPosition);

      expect(find.text('Total assets'), findsOneWidget);

      await StatementsHarness.scrollTo(tester, find.text('Net worth'));
      expect(find.text('Net worth'), findsOneWidget);
    });

    testWidgets('offers a date and no period at all', (tester) async {
      // §4's rule, enforced by shape: the wrong question is unaskable
      // rather than merely discouraged.
      await StatementsHarness.pump(tester, route: Routes.statementsPosition);

      expect(find.byType(DateField), findsOneWidget);
      expect(find.byType(StatementPeriodSelector), findsNothing);
    });

    testWidgets('says nothing is out of balance when nothing is', (
      tester,
    ) async {
      await StatementsHarness.pump(tester, route: Routes.statementsPosition);

      expect(find.byType(StatementUnreliableBanner), findsNothing);
    });

    testWidgets('warns when the books do not balance', (tester) async {
      await StatementsHarness.pump(
        tester,
        route: Routes.statementsPosition,
        seed: [
          MockPosting(
            entryId: 'e1',
            on: DateTime(StatementsHarness.now.year, 1, 1),
            section: 'cash',
            category: 'cash',
            minor: 500,
            ledgerAccountId: 101,
            isAsset: true,
            // No equity credit, so the equation cannot hold.
          ),
        ],
      );

      expect(find.byType(StatementUnreliableBanner), findsOneWidget);
    });
  });

  group('a comparison', () {
    testWidgets('names both windows and shows every figure', (tester) async {
      await StatementsHarness.pump(
        tester,
        route: Routes.statementsComparative,
      );

      expect(find.textContaining('against'), findsOneWidget);
      expect(find.byType(StatementChangeRow), findsWidgets);
    });

    testWidgets('shows a percentage where there is a baseline', (tester) async {
      await StatementsHarness.pump(
        tester,
        route: Routes.statementsComparative,
      );

      expect(find.textContaining('%'), findsWidgets);
    });

    testWidgets('says no comparison where there is no baseline', (
      tester,
    ) async {
      // §6, reached the way a person reaches it: January is the first
      // month of the seeded year, so the month before holds nothing.
      final harness = await StatementsHarness.pump(tester);
      harness.container
          .read(statementRequestProvider.notifier)
          .anchorOn(DateTime(StatementsHarness.now.year, 1, 15));
      harness.container.read(routerProvider).go(
        Routes.statementsComparative,
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('no comparison'), findsWidgets);
      // And the sentence that explains why, because a dash on its own
      // reads as a defect.
      await StatementsHarness.scrollTo(
        tester,
        find.textContaining('nothing in the earlier period'),
      );
      expect(
        find.textContaining('nothing in the earlier period'),
        findsOneWidget,
      );
    });
  });

  group('the filing cabinet', () {
    testWidgets('starts empty and says what saving one is for', (
      tester,
    ) async {
      await StatementsHarness.pump(tester, route: Routes.statementsSaved);

      expect(find.byType(EmptyState), findsOneWidget);
      expect(find.text('No copies saved yet'), findsOneWidget);
    });

    testWidgets('keeps a copy from the income statement', (tester) async {
      await StatementsHarness.pump(tester, route: Routes.statementsIncome);

      await StatementsHarness.scrollTo(tester, find.text('Save a copy'));
      await tester.tap(find.text('Save a copy'));
      await tester.pumpAndSettle();

      expect(find.text('Copy saved'), findsOneWidget);
    });

    testWidgets('and the copy is then in the list', (tester) async {
      final harness = await StatementsHarness.pump(
        tester,
        route: Routes.statementsIncome,
      );

      await StatementsHarness.scrollTo(tester, find.text('Save a copy'));
      await tester.tap(find.text('Save a copy'));
      await tester.pumpAndSettle();

      harness.container.read(routerProvider).go(Routes.statementsSaved);
      await tester.pumpAndSettle();

      expect(find.byType(EmptyState), findsNothing);
      expect(find.textContaining('Issued'), findsOneWidget);
    });

    testWidgets('a kept copy that still agrees says so', (tester) async {
      final harness = await StatementsHarness.pump(
        tester,
        route: Routes.statementsPosition,
      );

      await StatementsHarness.scrollTo(tester, find.text('Save a copy'));
      await tester.tap(find.text('Save a copy'));
      await tester.pumpAndSettle();

      harness.container.read(routerProvider).go(
        Routes.statementsSavedDetail('1'),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Nothing has changed since this copy was issued.'),
        findsOneWidget,
      );
      expect(find.text('As issued'), findsOneWidget);
      expect(find.text('Reads now'), findsOneWidget);
    });

    testWidgets('a copy that is no longer there is an error, not a blank', (
      tester,
    ) async {
      await StatementsHarness.pump(
        tester,
        route: Routes.statementsSavedDetail('404'),
      );

      expect(find.byType(ErrorState), findsOneWidget);
    });
  });

  group('choosing a window', () {
    testWidgets('offers the six kinds and no more', (tester) async {
      // `day` and `week` are deliberately absent: an income statement for
      // a Tuesday is a thing the arithmetic allows and nobody wants.
      await StatementsHarness.pump(tester);

      for (final label in [
        'Month',
        'Quarter',
        'Half year',
        'Year',
        'Months',
        'Exact dates',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('Day'), findsNothing);
      expect(find.text('Week'), findsNothing);
    });

    testWidgets('a month steps backwards', (tester) async {
      final harness = await StatementsHarness.pump(tester);

      await tester.tap(find.byTooltip('Earlier period'));
      await tester.pumpAndSettle();

      final request = harness.container.read(statementRequestProvider);
      expect(request.anchor!.month, 11);
    });

    testWidgets('a custom range asks for both dates before it reads', (
      tester,
    ) async {
      await StatementsHarness.pump(tester, route: Routes.statementsIncome);

      await tester.tap(find.text('Exact dates'));
      await tester.pumpAndSettle();

      expect(
        find.text('Choose both dates to see this statement.'),
        findsOneWidget,
      );
    });

    testWidgets('switching to an anchored kind drops a half-filled range', (
      tester,
    ) async {
      // A leftover edge deciding a window is the defect this prevents:
      // somebody picks a start date, changes their mind and chooses
      // *Year*, and the year must not be anchored on the date they
      // abandoned.
      final harness = await StatementsHarness.pump(tester);
      final control = harness.container.read(
        statementRequestProvider.notifier,
      );

      control.choose(StatementPeriods.custom);
      control.rangeFrom(DateTime(2024, 3, 9));
      control.choose(StatementPeriods.year, today: StatementsHarness.now);

      final request = harness.container.read(statementRequestProvider);
      expect(request.from, isNull);
      expect(request.to, isNull);
      expect(request.anchor, StatementsHarness.now);
    });

    testWidgets('the window a screen reads is the one the server resolved', (
      tester,
    ) async {
      // The heading is `report.period`, never the picker's own guess, so
      // a client and a server can never disagree about what a statement
      // covers.
      await StatementsHarness.pump(tester, route: Routes.statementsIncome);

      await tester.tap(find.text('Quarter'));
      await tester.pumpAndSettle();

      expect(find.textContaining('1 Oct'), findsOneWidget);
    });
  });

  group('what a reader is told', () {
    testWidgets('unfiled transactions are disclosed with a count', (
      tester,
    ) async {
      // §10. The seeded ledger holds two confirmed transactions naming no
      // account, which is the most actionable of the four notes.
      await StatementsHarness.pump(tester, route: Routes.statementsIncome);
      await StatementsHarness.scrollTo(
        tester,
        find.textContaining('name no account'),
      );

      expect(find.textContaining('2 recorded transactions'), findsOneWidget);
    });

    testWidgets('a valuation nobody has refreshed is disclosed', (
      tester,
    ) async {
      await StatementsHarness.pump(tester, route: Routes.statementsPosition);
      await StatementsHarness.scrollTo(
        tester,
        find.textContaining('last valued'),
      );

      expect(find.textContaining('eighteen months'), findsOneWidget);
    });
  });
}

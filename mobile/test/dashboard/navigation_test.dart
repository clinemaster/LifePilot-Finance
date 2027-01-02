import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/features/shell/presentation/main_shell.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

void main() {
  group('bottom navigation', () {
    testWidgets('offers the four destinations', (tester) async {
      await DashboardHarness.pump(tester);

      expect(find.byType(AppBottomNav), findsOneWidget);

      // The labels are translated, so the list is read through the
      // element that is actually on screen.
      final destinations = MainShell.destinations(
        tester.element(find.byType(AppBottomNav)),
      );
      // Four since Stage 12. There were five and all five were finance;
      // decision D69 folded Activity, Budgets and Goals into Finance and
      // gave the place they left to Organize, because the bar cannot
      // carry more than five and Phase 2 added three modules.
      expect(destinations, hasLength(4));

      for (final item in destinations) {
        expect(
          find.text(item.label),
          findsWidgets,
          reason: '${item.label} is missing from the bar',
        );
      }
    });

    testWidgets('starts on Home', (tester) async {
      await DashboardHarness.pump(tester);

      expect(find.textContaining('Good morning, Amina'), findsOneWidget);
    });

    for (final (label, heading) in [
      ('Finance', 'Finance'),
      ('Organize', 'Organize'),
      ('Assistant', 'Assistant'),
    ]) {
      testWidgets('$label opens its own screen', (tester) async {
        await DashboardHarness.pump(tester);

        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();

        expect(find.text(heading), findsWidgets);
        // The dashboard is gone, not merely scrolled off.
        expect(find.textContaining('Good morning, Amina'), findsNothing);
      });
    }

    // The heading is the screen's own title, which is not always the
    // label on the row: Activity opens *Transactions*. The test this
    // replaced asserted the label, and a label that is still in the
    // bottom bar matches whether or not anything navigated.
    for (final (section, heading) in [
      ('Activity', 'Transactions'),
      ('Budgets', 'Budgets'),
      ('Goals', 'Goals'),
    ]) {
      testWidgets('$section is a section of Finance, one tap in', (
        tester,
      ) async {
        // The three that used to be tabs. They are reached in two taps
        // now rather than one, which is the cost D69 accepted — and the
        // bar stays on screen, so the trade is a tap and not a dead end.
        await DashboardHarness.pump(tester);

        await tester.tap(find.text('Finance').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text(section).last);
        await tester.pumpAndSettle();

        expect(find.text(heading), findsWidgets);
        expect(find.byType(AppBottomNav), findsOneWidget);
      });
    }

    testWidgets('and a section can be left again', (tester) async {
      // A back arrow, because these are pushed inside the branch rather
      // than being its root. Without one, somebody who taps Budgets can
      // only leave by pressing the tab they are already on.
      await DashboardHarness.pump(tester);

      await tester.tap(find.text('Finance').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Budgets').last);
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('Everything about money, in one place.'), findsOneWidget);
    });

    testWidgets('the bar stays put while switching tabs', (tester) async {
      await DashboardHarness.pump(tester);

      await tester.tap(find.text('Organize').last);
      await tester.pumpAndSettle();

      expect(find.byType(AppBottomNav), findsOneWidget);
    });

    testWidgets('returning to Home brings the dashboard back', (tester) async {
      await DashboardHarness.pump(tester);

      await tester.tap(find.text('Finance').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Home').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('Good morning, Amina'), findsOneWidget);
    });

    testWidgets('each tab keeps its place when you come back', (tester) async {
      // The reason this is a StatefulShellRoute: a user who scrolls the
      // dashboard, checks Budgets and returns should not be thrown back to
      // the top.
      await DashboardHarness.pump(tester);
      await DashboardHarness.scrollTo(tester, find.text('Recent activity'));
      expect(find.textContaining('Good morning, Amina'), findsNothing);

      await tester.tap(find.text('Organize').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Home').last);
      await tester.pumpAndSettle();

      // Still scrolled down where it was left.
      expect(find.text('Recent activity'), findsOneWidget);
      expect(find.textContaining('Good morning, Amina'), findsNothing);
    });

    testWidgets('and so does a section inside Finance', (tester) async {
      // The branch remembers two levels, not one: the point of folding
      // three tabs into one would be lost if coming back to Finance
      // landed on the hub every time.
      await DashboardHarness.pump(tester);

      await tester.tap(find.text('Finance').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Goals').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Home').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finance').last);
      await tester.pumpAndSettle();

      expect(find.text('Goals'), findsWidgets);
    });
  });

  group('settings', () {
    testWidgets('opens over the shell and dismisses back', (tester) async {
      await DashboardHarness.pump(tester);

      await tester.tap(find.bySemanticsLabel('Profile and settings'));
      await tester.pumpAndSettle();
      expect(find.text('Profile & settings'), findsOneWidget);

      // Pushed over the shell, so the bar is covered rather than beside it.
      expect(find.byType(AppBottomNav), findsNothing);

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.textContaining('Good morning, Amina'), findsOneWidget);
      expect(find.byType(AppBottomNav), findsOneWidget);
    });

    testWidgets('shows the onboarding answers back to the user', (
      tester,
    ) async {
      await DashboardHarness.pump(tester);

      await tester.tap(find.bySemanticsLabel('Profile and settings'));
      await tester.pumpAndSettle();

      expect(find.text('Amina Hassan'), findsOneWidget);
      expect(find.textContaining('Tanzania · TZS'), findsOneWidget);
    });

    testWidgets('the empty-dashboard switch changes the dashboard', (
      tester,
    ) async {
      await DashboardHarness.pump(tester);

      await tester.tap(find.bySemanticsLabel('Profile and settings'));
      await tester.pumpAndSettle();
      // Review controls sit near the bottom of the hub now, and the
      // first switch there is the one this test wants — the assistant
      // has a failure control of its own below it.
      await tester.scrollUntilVisible(
        find.text('Show the empty dashboard'),
        240,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(AppSwitch).first);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('Your money journey starts here.'), findsOneWidget);
    });
  });

  group('section links', () {
    testWidgets('View all on recent activity opens the Activity tab', (
      tester,
    ) async {
      await DashboardHarness.pump(tester);
      await DashboardHarness.scrollTo(tester, find.text('Recent activity'));

      await tester.tap(
        find.descendant(
          of: find
              .ancestor(
                of: find.text('Recent activity'),
                matching: find.byType(Row),
              )
              .first,
          matching: find.text('View all'),
        ),
      );
      await tester.pumpAndSettle();

      // The screen, not the label: there is no Activity label in the bar
      // to match by accident any more.
      expect(find.text('Transactions'), findsWidgets);
    });
  });
}

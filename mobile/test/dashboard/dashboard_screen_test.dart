import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/dashboard/presentation/widgets/summary_section.dart';
import 'package:lifepilot_finance/l10n/generated/app_strings.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/features/dashboard/data/mock_dashboard_repository.dart';
import 'package:lifepilot_finance/features/dashboard/domain/dashboard_period.dart';
import 'package:lifepilot_finance/features/notifications/data/mock_notification_repository.dart';
import 'package:lifepilot_finance/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:lifepilot_finance/features/dashboard/domain/dashboard_data.dart';
import 'package:lifepilot_finance/features/dashboard/presentation/widgets/budget_overview_section.dart';
import 'package:lifepilot_finance/features/dashboard/presentation/widgets/quick_actions.dart';

import 'harness.dart';

void main() {
  group('header', () {
    testWidgets('greets by first name, with the time of day', (tester) async {
      await DashboardHarness.pump(tester, now: DateTime(2026, 11, 26, 9));

      expect(find.textContaining('Good morning, Amina'), findsOneWidget);
      expect(find.text("Here's your financial overview."), findsOneWidget);
    });

    testWidgets('the greeting follows the clock', (tester) async {
      await DashboardHarness.pump(tester, now: DateTime(2026, 11, 26, 19));

      expect(find.textContaining('Good evening, Amina'), findsOneWidget);
    });

    testWidgets('offers settings and notifications', (tester) async {
      await DashboardHarness.pump(tester);

      expect(find.bySemanticsLabel('Profile and settings'), findsOneWidget);
      expect(find.byTooltip('Notifications'), findsOneWidget);
    });

    testWidgets('notifications opens the inbox', (tester) async {
      // It used to say the feature arrived in a later phase. This is
      // that phase, so the bell leads somewhere.
      await DashboardHarness.pump(tester);

      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();

      expect(find.text('Notifications'), findsWidgets);
      expect(find.textContaining('later phase'), findsNothing);
    });

    testWidgets('the bell carries no badge when nothing is waiting', (
      tester,
    ) async {
      // A dot on a bell that leads to an empty list teaches people to
      // ignore the dot.
      await DashboardHarness.pump(tester);

      expect(find.byTooltip('Notifications'), findsOneWidget);
      expect(find.textContaining('unread'), findsNothing);
    });

    testWidgets('and carries one when something is', (tester) async {
      // **Reachable without a backend since Stage 28** (risk R48). The
      // badge is drawn from the server's unread count, and in a build
      // with no server there was no count and no inbox: this assertion
      // could only be made against a running backend, which is why the
      // only test here was the one for *nothing waiting*.
      await DashboardHarness.pump(
        tester,
        notices: MockNotificationScenario.normal,
      );

      // Four, not three: the app syncs when it opens, and the mock's
      // first finding is one more unread notice — which is the launch
      // behaviour a reviewer now sees too.
      expect(find.byTooltip('Notifications, 4 unread'), findsOneWidget);
      expect(find.text('4'), findsWidgets);
    });
  });

  group('summary', () {
    testWidgets('shows money in, money out and the net', (tester) async {
      final harness = await DashboardHarness.pump(tester);

      // Scoped to the summary, because the trend chart's legend says
      // "Income" too since the cards were renamed from "Money in" — a
      // bare `find.text` would match both and prove neither.
      final summary = find.byType(SummarySection);
      expect(
        find.descendant(of: summary, matching: find.text('Income')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summary, matching: find.text('Expenses')),
        findsOneWidget,
      );
      expect(find.text('Net this month'), findsOneWidget);

      // Asserted against the data rather than against magic strings: the
      // figures are derived from recorded transactions now, so hard-coded
      // totals would only pin the seed in place.
      final data = await harness.container.read(dashboardProvider.future);
      expect(find.text(data.income.format()), findsWidgets);
      expect(find.text(data.expenses.format()), findsWidgets);
      expect(find.text(data.net.format()), findsWidgets);
    });

    testWidgets('never calls the net a balance', (tester) async {
      // The product cannot see anyone's bank account. A hero figure
      // labelled "balance" would be a claim it has no basis for, and the
      // user would find the gap the first time they checked their bank.
      await DashboardHarness.pump(tester);

      expect(find.textContaining('Available balance'), findsNothing);
      expect(find.textContaining('Your balance'), findsNothing);
      expect(
        find.text('Income minus expenses · not an account balance'),
        findsOneWidget,
      );
    });
  });

  group('period selector', () {
    testWidgets('opens on this month', (tester) async {
      final harness = await DashboardHarness.pump(tester);

      expect(
        harness.container.read(selectedPeriodProvider).kind,
        PeriodKind.thisMonth,
      );
      expect(find.text('This month'), findsWidgets);
    });

    testWidgets('choosing the year changes the figures', (tester) async {
      final harness = await DashboardHarness.pump(tester);

      await tester.tap(find.text('This year'));
      await tester.pumpAndSettle();

      expect(
        harness.container.read(selectedPeriodProvider).kind,
        PeriodKind.thisYear,
      );
      expect(find.text('Net this year'), findsOneWidget);

      final year = await harness.container.read(dashboardProvider.future);
      expect(find.text(year.income.format()), findsWidgets);
      expect(
        year.income.minorUnits,
        greaterThan(0),
        reason: 'the year must report something',
      );
    });

    testWidgets('the chart switches form with the period', (tester) async {
      // Bars for four weeks, a line for twelve months: twenty-four bars on
      // a phone is present but not readable.
      await DashboardHarness.pump(tester);
      expect(find.byType(AppBarChart), findsOneWidget);
      expect(find.byType(AppLineChart), findsNothing);

      await tester.tap(find.text('This year'));
      await tester.pumpAndSettle();

      expect(find.byType(AppLineChart), findsOneWidget);
      expect(find.byType(AppBarChart), findsNothing);
    });
  });

  group('chart', () {
    testWidgets('renders with both series labelled', (tester) async {
      await DashboardHarness.pump(tester);

      expect(find.text('Income and spending'), findsOneWidget);
      // Scoped to the legend: the summary card above also says "Income"
      // since the cards were renamed from "Money in".
      final legend = find.byType(ChartLegendItem);
      expect(
        find.descendant(of: legend, matching: find.text('Income')),
        findsOneWidget,
      );
      expect(find.text('Spending'), findsOneWidget);
    });

    testWidgets('the figures are reachable as a table', (tester) async {
      final harness = await DashboardHarness.pump(tester);
      await DashboardHarness.scrollTo(tester, find.text('Table'));
      await tester.tap(find.text('Table'));
      await tester.pumpAndSettle();

      // Every bucket the chart drew should have a row behind the toggle.
      final data = await harness.container.read(dashboardProvider.future);
      for (final label in data.trend.labels) {
        expect(find.text(label), findsWidgets, reason: 'missing row $label');
      }
    });
  });

  group('budget', () {
    testWidgets('summarises spend against the limit', (tester) async {
      final harness = await DashboardHarness.pump(tester);
      await DashboardHarness.scrollTo(tester, find.text('Monthly budget'));

      expect(find.text('Monthly budget'), findsOneWidget);

      final data = await harness.container.read(dashboardProvider.future);
      final budget = data.budget!;

      // The limit is the one the user set, read from the budgets
      // feature, and the spending against it is the period's real
      // expenses. Asserted against the data rather than a literal so the
      // test does not have to be rewritten every time the seed moves.
      expect(find.text('of ${budget.limit.format()}'), findsOneWidget);
      expect(budget.spent.minorUnits, data.expenses.minorUnits);
      expect(find.text('${budget.remaining.format()} left'), findsOneWidget);
      expect(
        find.text(
          budget.status.label(
            AppStrings.of(tester.element(find.byType(BudgetOverviewSection)))!,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the bar agrees with the status beside it', (tester) async {
      // The card folds the budgets feature's four levels into three, so
      // it calls 77% "Close to limit" while AppProgressBar's own default
      // only turns amber at 80% — an amber label over a blue bar until
      // the colour was taken from the status.
      final harness = await DashboardHarness.pump(tester);
      await DashboardHarness.scrollTo(tester, find.text('Monthly budget'));

      final budget = (await harness.container.read(dashboardProvider.future))
          .budget!;
      final bar = tester.widget<AppProgressBar>(
        find.descendant(
          of: find.byType(BudgetOverviewSection),
          matching: find.byType(AppProgressBar),
        ),
      );
      final context = tester.element(find.byType(BudgetOverviewSection));

      expect(bar.color, switch (budget.status) {
        BudgetStatus.overBudget => context.finance.expense,
        BudgetStatus.closeToLimit => context.finance.warning,
        BudgetStatus.comfortable => context.colors.primary,
      });
    });

    testWidgets('links to the budgets tab', (tester) async {
      await DashboardHarness.pump(tester);
      await DashboardHarness.scrollTo(tester, find.text('Budget'));

      expect(find.text('Budget'), findsOneWidget);
      expect(find.text('View all'), findsWidgets);
    });
  });

  group('savings', () {
    testWidgets('shows the total, the count and two goals', (tester) async {
      await DashboardHarness.pump(tester);
      await DashboardHarness.scrollTo(tester, find.text('Savings goals'));

      expect(find.text('Set aside'), findsOneWidget);
      expect(find.text('3 goals'), findsOneWidget);
      expect(find.text('Emergency fund'), findsOneWidget);
      expect(find.text('New laptop'), findsOneWidget);
    });
  });

  group('recent activity', () {
    testWidgets('lists five transactions with their categories', (
      tester,
    ) async {
      await DashboardHarness.pump(tester);
      await DashboardHarness.scrollTo(tester, find.text('Recent activity'));

      expect(find.byType(TransactionTile), findsNWidgets(5));
      expect(find.text('Shoprite Mlimani City'), findsOneWidget);
      expect(find.text('Monthly salary'), findsOneWidget);
    });

    testWidgets('a long description truncates rather than overflows', (
      tester,
    ) async {
      await DashboardHarness.pump(tester, size: DashboardHarness.smallPhone);
      await DashboardHarness.scrollTo(tester, find.text('Recent activity'));

      expect(tester.takeException(), isNull);
    });
  });

  group('quick actions', () {
    // **Named for what it checks.** This was "offers all three, high on
    // the screen" and it never looked at a position — only that the
    // three were in the widget tree. So when the dial hero pushed the
    // actions past the fold it went on passing, while four of the taps
    // below it silently hit nothing. Placement is measured in
    // `layout_test.dart`, not asserted by a finder that cannot see it.
    testWidgets('offers all three', (tester) async {
      await DashboardHarness.pump(tester);

      expect(find.byType(QuickActions), findsOneWidget);
      expect(find.text('Add expense'), findsOneWidget);
      expect(find.text('Add income'), findsOneWidget);
      // Release 2 Phase G: the third action is the keyboard, not the
      // microphone. The first two open the microphone now, so an action
      // called "By voice" beside them would have been a third way to do
      // what the first two already do.
      expect(find.text('Type it'), findsOneWidget);
    });

    for (final (label, destination) in [
      // Two of the three land on the voice screen, which is what makes
      // this app voice-first: the default path opens a microphone, and
      // typing is the one that has to be chosen.
      ('Add expense', 'Say it'),
      ('Add income', 'Say it'),
      ('Type it', 'New transaction'),
    ]) {
      testWidgets('$label opens its screen and comes back', (tester) async {
        await DashboardHarness.pump(tester);

        // Scroll first. The hero is a ring now and the actions sit lower
        // than they did, so tapping a finder that resolves is not the
        // same as tapping something on screen: `tester.tap` takes the
        // widget's centre, and a centre below the viewport hits nothing
        // and raises nothing. That is D418's failure, and it cost four
        // tests here before anybody looked at a coordinate.
        await DashboardHarness.scrollTo(tester, find.text(label));

        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(find.text(destination), findsWidgets);

        // Pushed over the shell, so it dismisses back to the dashboard.
        await tester.pageBack();
        await tester.pumpAndSettle();

        // Scroll back up before looking for the greeting. The list had to
        // be scrolled to reach the action, and a `ListView` builds
        // lazily — so the greeting is not merely off screen on the way
        // back, it is **out of the widget tree**, and `findsOneWidget`
        // cannot tell that from having navigated somewhere else.
        await DashboardHarness.scrollBackTo(
          tester,
          find.textContaining('Good morning, Amina'),
        );
        expect(find.textContaining('Good morning, Amina'), findsOneWidget);
      });
    }

    testWidgets('each action carries its side of the ledger to the form', (
      tester,
    ) async {
      // The quick action is the whole point: pressing "Add income" and
      // landing on an expense form would make the shortcut worse than the
      // long way round. Since Release 2 Phase G the action opens the
      // microphone, so the side is carried one screen further -- through
      // the voice screen's own keyboard fallback, which is where somebody
      // who taps *Add income* and then decides to type ends up. The
      // helper under the amount is the visible proof.
      await DashboardHarness.pump(tester);

      await DashboardHarness.scrollTo(tester, find.text('Add income'));
      await tester.tap(find.text('Add income'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enter transaction manually'));
      await tester.pumpAndSettle();
      expect(find.text('How much came in'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      await DashboardHarness.scrollTo(tester, find.text('Add expense'));
      await tester.tap(find.text('Add expense'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enter transaction manually'));
      await tester.pumpAndSettle();
      expect(find.text('How much went out'), findsOneWidget);
    });

    testWidgets('the expense action opens the voice screen, ready', (
      tester,
    ) async {
      // No microphone is opened by the tap itself, which is the rule
      // `docs/VOICE.md` §8 settled: the permission is asked for the first
      // time somebody presses the button on *this* screen, never on the
      // way to it. Voice-first changed which tile leads here; it did not
      // change that.
      await DashboardHarness.pump(tester);

      await DashboardHarness.scrollTo(tester, find.text('Add expense'));
      await tester.tap(find.text('Add expense'));
      await tester.pumpAndSettle();

      expect(find.text('What did you spend or earn?'), findsOneWidget);
      expect(find.text('Tap to start'), findsOneWidget);
    });
  });

  group('empty state', () {
    testWidgets('welcomes instead of showing zeroes', (tester) async {
      await DashboardHarness.pump(tester, data: MockDataMode.empty);

      expect(find.text('Your money journey starts here.'), findsOneWidget);
      expect(
        find.textContaining('Record your first income or expense'),
        findsOneWidget,
      );
    });

    testWidgets('shows no fabricated totals', (tester) async {
      // The whole point: an empty account must not have a budget bar at 0%
      // or a net of TSh 0, both of which state something untrue.
      await DashboardHarness.pump(tester, data: MockDataMode.empty);

      expect(find.text('Income'), findsNothing);
      expect(find.text('Net this month'), findsNothing);
      expect(find.text('Monthly budget'), findsNothing);
      expect(find.byType(TransactionTile), findsNothing);
      expect(find.textContaining('TSh'), findsNothing);
    });

    testWidgets('still greets the user and offers a way in', (tester) async {
      await DashboardHarness.pump(tester, data: MockDataMode.empty);

      expect(find.textContaining('Good morning, Amina'), findsOneWidget);
      expect(find.text('Add your first expense'), findsOneWidget);
    });
  });

  group('layout', () {
    for (final (name, size) in [
      ('a normal phone', DashboardHarness.phone),
      ('a small phone', DashboardHarness.smallPhone),
    ]) {
      testWidgets('renders on $name without overflowing', (tester) async {
        await DashboardHarness.pump(tester, size: size);

        // Scroll the whole page; an overflow anywhere raises here.
        await DashboardHarness.scrollTo(tester, find.text('Recent activity'));

        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the year view also fits a small phone', (tester) async {
      await DashboardHarness.pump(tester, size: DashboardHarness.smallPhone);

      await tester.tap(find.text('This year'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });
}

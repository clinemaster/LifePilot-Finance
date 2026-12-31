import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';

import 'harness.dart';

/// Every screen, in Kiswahili, at both phone sizes.
///
/// ## Why this suite exists
///
/// Kiswahili sentences run a third longer than their English originals,
/// and a layout that fits one does not automatically fit the other. The
/// English suite tested every screen for overflow and passed; the first
/// Kiswahili render of the notification inbox overflowed its own app bar
/// by 41 pixels. Translating without this suite means shipping that
/// class of bug by default.
///
/// It asserts two things on each screen: that the layout raised no
/// exception, and that the words on it are the Kiswahili ones. The
/// second half matters because a screen that silently fell back to
/// English would pass an overflow check perfectly.
void main() {
  // Not `const` since Release 2 Phase G: `Routes.addVoiceOfType` is a
  // builder rather than a constant, as `transactionNewOfType` already
  // was, and a map holding one cannot be evaluated at compile time.
  final screens = <String, String>{
    'the dashboard': Routes.home,
    // The two hubs behind the bar's middle tabs. `organize` was swept by
    // the notepad's own file and `finance` by nothing (Stage 33).
    'the finance hub': Routes.finance,
    'the organize hub': Routes.organize,
    'transactions': Routes.transactions,
    'budgets': Routes.budgets,
    'goals': Routes.goals,
    'the assistant': Routes.assistant,
    'the assistant history': Routes.assistantHistory,
    'reports': Routes.reports,
    'the annual report': Routes.reportsAnnual,
    'the year comparison': Routes.reportsCompare,
    'settings': Routes.settings,
    'the profile': Routes.settingsProfile,
    'preferences': Routes.settingsPreferences,
    'notification settings': Routes.settingsNotifications,
    'the notification inbox': Routes.notifications,
    'security and privacy': Routes.settingsPrivacy,
    'the subscription': Routes.settingsSubscription,
    'help': Routes.settingsHelp,
    'a new transaction': Routes.transactionNew,
    'a new budget': Routes.budgetNew,
    'a new goal': Routes.goalNew,
    'the voice entry': Routes.addVoice,
    // Release 2 Phase G. The same screen with a side of the ledger
    // carried in, which is how the dashboard's two actions now open
    // it -- and the shape worth sweeping, because the review card
    // names its merchant row for the side.
    'the voice entry for a side': Routes.addVoiceOfType('expense'),
    'saying a budget': Routes.addVoiceBudget,
    'saying a goal': Routes.addVoiceGoal,
  };

  /// What Android's font-size setting actually offers.
  ///
  /// **The axis this suite was missing** (Stage 32). It swept twenty-one
  /// screens in the longer language at two widths and *one* text size,
  /// while the per-feature sweeps crossed three widths with three text
  /// sizes over four features. So the worst case in the product —
  /// Kiswahili at an accessibility text size — was covered for the
  /// wallet, the notepad, the recorder and the dashboard, and for nothing
  /// else: not the transactions, the budgets, the goals, the reports, the
  /// assistant or the settings tree.
  const scales = <double>[1.0, 1.3, 2.0];

  for (final screen in screens.entries) {
    group(screen.key, () {
      for (final (name, size) in [
        ('a phone', L10nHarness.phone),
        ('a small phone', L10nHarness.smallPhone),
      ]) {
        for (final scale in scales) {
          testWidgets('fits $name at ${scale}x text in Kiswahili', (
            tester,
          ) async {
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );

            await L10nHarness.pump(
              tester,
              language: AppLanguage.swahili,
              route: screen.value,
              size: size,
            );

            expect(tester.takeException(), isNull);

            await L10nHarness.scrollThrough(tester);
            expect(tester.takeException(), isNull);
          });
        }
      }
    });
  }

  group('and the words are actually Kiswahili', () {
    testWidgets('the four tabs', (tester) async {
      await L10nHarness.pump(tester, language: AppLanguage.swahili);

      // Four since Stage 12 (D69): Miamala, Bajeti and Malengo are
      // sections of Fedha now, and Panga has the place they left.
      for (final label in ['Mwanzo', 'Fedha', 'Panga', 'Msaidizi']) {
        expect(find.text(label), findsWidgets, reason: '$label is missing');
      }
      // And not the English ones underneath.
      expect(find.text('Home'), findsNothing);
      expect(find.text('Finance'), findsNothing);
      expect(find.text('Organize'), findsNothing);
    });

    testWidgets('the dashboard greeting and its figures', (tester) async {
      await L10nHarness.pump(tester, language: AppLanguage.swahili);

      expect(find.textContaining('Habari ya asubuhi'), findsOneWidget);
      expect(find.text('Huu ni muhtasari wa fedha zako.'), findsOneWidget);
      // "Mapato" and "Matumizi" are now both the card labels and the
      // chart legend's, so these count rather than demanding one.
      expect(find.text('Mapato'), findsWidgets);
      expect(find.text('Matumizi'), findsWidgets);
      // The shilling is still a shilling. Never converted, never
      // relabelled.
      expect(find.textContaining('TSh'), findsWidgets);
    });

    testWidgets('a transaction list, down to its category names', (
      tester,
    ) async {
      await L10nHarness.pump(tester, language: AppLanguage.swahili,
          route: Routes.transactions);

      expect(find.text('Miamala'), findsWidgets);
      expect(find.text('Mapato'), findsWidgets);
      expect(find.text('Matumizi'), findsWidgets);
      // The categories come from the ledger as ids and are named here.
      expect(find.textContaining('Chakula'), findsWidgets);
    });

    testWidgets('budgets, including the status chips', (tester) async {
      await L10nHarness.pump(tester, language: AppLanguage.swahili,
          route: Routes.budgets);

      expect(find.text('Bajeti'), findsWidgets);
      expect(find.text('Kwa makundi'), findsOneWidget);
    });

    testWidgets('the goals board', (tester) async {
      await L10nHarness.pump(tester, language: AppLanguage.swahili,
          route: Routes.goals);

      expect(find.text('Malengo'), findsWidgets);
      expect(find.text('Zilizowekwa akiba'), findsWidgets);
    });

    testWidgets('the assistant, including its suggestions', (tester) async {
      await L10nHarness.pump(tester, language: AppLanguage.swahili,
          route: Routes.assistant);

      expect(find.textContaining('Habari! Mimi ni msaidizi'), findsOneWidget);
      expect(find.text('Jaribu kuuliza'), findsOneWidget);
      // The chips are what the user sends, so they are asked in
      // Kiswahili too — the server reads both.
      expect(find.text('Nilitumia kiasi gani mwezi huu?'), findsWidgets);
    });

    testWidgets('a form, down to its validation', (tester) async {
      await L10nHarness.pump(tester, language: AppLanguage.swahili,
          route: Routes.transactionNew);

      expect(find.text('Muamala mpya'), findsOneWidget);
      expect(find.text('Kiasi'), findsWidgets);
      expect(find.text('Kundi'), findsWidgets);

      // Pressing Save on an empty form is how the errors appear. Never
      // a disabled button: a dead button explains nothing.
      await tester.tap(find.text('Hifadhi muamala'));
      await tester.pumpAndSettle();

      expect(find.text('Weka kiasi'), findsOneWidget);
      expect(find.text('Chagua kundi'), findsOneWidget);
    });

    testWidgets('the dates on the list and its headings', (tester) async {
      await L10nHarness.pump(tester, language: AppLanguage.swahili,
          route: Routes.transactions);

      // Both halves. The row label is written by a widget; the group
      // heading above it is written by the repository, which is handed
      // the language through `dateLabelsProvider` — so an English
      // "Today" over a Kiswahili "Leo" is exactly the mismatch this
      // catches.
      expect(find.text('Leo'), findsWidgets);
      expect(find.text('Jana'), findsWidgets);
      expect(find.text('Today'), findsNothing);
      expect(find.text('Yesterday'), findsNothing);
    });

    testWidgets('and a month further back is named in Kiswahili', (
      tester,
    ) async {
      // "23 Novemba", not "23 November": `intl` names the month and the
      // day-first order is ours, because that is how a date is read in
      // Tanzania in either language.
      await L10nHarness.pump(tester, language: AppLanguage.swahili,
          route: Routes.budgets);

      // The budgets screen names its month outright, which is the
      // shortest path to a formatted month in either language.
      expect(find.text('Novemba 2026'), findsOneWidget);
      expect(find.text('November 2026'), findsNothing);
    });
  });

  group('the offline assistant', () {
    testWidgets('answers a Kiswahili question in Kiswahili', (tester) async {
      // Without a server this is the assistant, so it has to read the
      // question the chips themselves ask and answer in kind. An
      // English answer under a Kiswahili chip is the half-translated
      // state in its most visible form.
      await L10nHarness.pump(
        tester,
        language: AppLanguage.swahili,
        route: Routes.assistant,
      );

      await tester.tap(find.text('Nilitumia kiasi gani mwezi huu?').first);
      await tester.pumpAndSettle();

      // The sentence names a figure, so it is matched loosely — the
      // figure comes from the ledger and the words come from the ARB.
      expect(find.textContaining('Mwezi huu umetumia'), findsOneWidget);
      expect(find.text('Matumizi ya mwezi huu'), findsOneWidget);
      expect(find.textContaining('You have spent'), findsNothing);
    });

    testWidgets('and its follow-ups are Kiswahili too', (tester) async {
      await L10nHarness.pump(
        tester,
        language: AppLanguage.swahili,
        route: Routes.assistant,
      );

      await tester.tap(find.text('Nipo ndani ya bajeti yangu?').first);
      await tester.pumpAndSettle();

      expect(find.text('Bajeti ipi inakaribia kikomo chake?'), findsWidgets);
    });
  });

  group('and switching back', () {
    testWidgets('redraws the whole app in English', (tester) async {
      final harness = await L10nHarness.pump(
        tester,
        language: AppLanguage.swahili,
      );
      expect(find.text('Mwanzo'), findsWidgets);

      harness.container
          .read(onboardingControllerProvider.notifier)
          .updateLanguage(AppLanguage.english);
      await tester.pumpAndSettle();

      expect(find.text('Home'), findsWidgets);
      expect(find.text('Mwanzo'), findsNothing);
    });
  });
}

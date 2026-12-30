import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/harness.dart';
import '../onboarding/harness.dart';

/// Every screen, against Flutter's own accessibility guidelines.
///
/// Phase 2 Stage 39.
///
/// ## The question nobody was asking
///
/// `test/accessibility_test.dart` has held this product's accessibility
/// promises since Phase 1: WCAG contrast ratios between the design
/// system's colours, a 48x48 floor on icon buttons, a screen reader's
/// sentence for an amount and for a budget card. Every one of those
/// tests mounts **one widget** and measures **one pair of colours**.
///
/// So the suite answered *does the design system meet the guidelines?*
/// and nothing answered *do the screens?* — the same shape as risk R42,
/// where `tests/test_api_refusals.py` asked whether the refusal
/// catalogue was complete and nothing asked whether the endpoints used
/// it. That one survived nineteen stages.
///
/// The first run of this file found three defects on shipped screens:
///
/// - the **welcome screen's brand mark** was an 88x88 node a screen
///   reader could find, announce as actionable, and say nothing about
///   (it carries the developer long-press for the review controls);
/// - a **notification settings switch** read as "on, switch" with no
///   label, because the row's title was a separate node;
/// - **text contrast below AA on fifteen screens, in both themes**,
///   because the ink tiers had been measured against two of the three
///   surfaces they are used on. `app_colors.dart` now carries each
///   one's **worst**-surface ratio.
///
/// ## What it checks, and why these three
///
/// `androidTapTargetGuideline`, `labeledTapTargetGuideline` and
/// `textContrastGuideline` are the framework's own, which is the point:
/// they read the **semantics tree of a laid-out screen**, which is what
/// a screen reader reads and what no isolated widget test can produce.
/// Nothing here is this project's own opinion about accessibility — the
/// opinions live in `accessibility_test.dart`.
///
/// ## The axes, and what they cost
///
/// The **small phone** only, because contrast does not vary with width
/// and a narrow screen is where a tap target gets squeezed; **1.0x and
/// 2.0x** text, because at the larger size different widgets are on
/// screen and a tap target can be squeezed by a label beside it; and
/// **both themes**, because the dark palette had the same contrast
/// defect as the light one and had never been measured on a screen at
/// all.
///
/// Three widths are the layout sweeps' business
/// (`test/core/sweep_coverage_test.dart`), and this file deliberately
/// does not repeat them.
void main() {
  /// Every destination, and how to open it.
  ///
  /// Spelled through `Routes` rather than as paths, so the gate below
  /// can read this file and fail on a destination it does not name.
  final screens = <String, String>{
    'the dashboard': Routes.home,
    'the finance hub': Routes.finance,
    'the organize hub': Routes.organize,
    'the assistant': Routes.assistant,
    'the assistant history': Routes.assistantHistory,
    'transactions': Routes.transactions,
    'a new transaction': Routes.transactionNew,
    'a new transaction of a type': Routes.transactionNewOfType('expense'),
    'editing a transaction': Routes.transactionEdit('1'),
    'budgets': Routes.budgets,
    'a new budget': Routes.budgetNew,
    'a new budget of a kind': Routes.budgetNewOfKind('category'),
    'editing a budget': Routes.budgetEdit('1'),
    'goals': Routes.goals,
    'a new goal': Routes.goalNew,
    // Release 2 Phase D.
    'my categories': Routes.categories,
    'repeating money': Routes.recurring,
    'a new repeating entry': Routes.recurringNew,
    // Both take an id, so they take one the mock seeds.
    'one repeating entry': Routes.recurringDetail('sched-rent'),
    'editing a repeating entry': Routes.recurringEdit('sched-rent'),
    'a goal': Routes.goalDetail('1'),
    'editing a goal': Routes.goalEdit('1'),
    'adding to a goal': Routes.goalContribute('1'),
    'taking from a goal': Routes.goalWithdraw('1'),
    'reports': Routes.reports,
    'the annual report': Routes.reportsAnnual,
    'the year comparison': Routes.reportsCompare,
    'the voice entry': Routes.addVoice,
    'the voice entry for a side': Routes.addVoiceOfType('expense'),
    'saying a budget': Routes.addVoiceBudget,
    'saying a goal': Routes.addVoiceGoal,
    'settings': Routes.settings,
    'the profile': Routes.settingsProfile,
    'preferences': Routes.settingsPreferences,
    'notification settings': Routes.settingsNotifications,
    'the notification inbox': Routes.notifications,
    'speech recognition': Routes.settingsSpeech,
    'security and privacy': Routes.settingsPrivacy,
    'the account activity': Routes.settingsActivity,
    'the subscription': Routes.settingsSubscription,
    'help': Routes.settingsHelp,
    // Release 2 Phase I.
    'the position hub': Routes.position,
    'position accounts': Routes.positionAccounts,
    'position assets': Routes.positionAssets,
    'position liabilities': Routes.positionLiabilities,
    'the position history': Routes.positionHistory,
    // Release 2 Phase J.
    'checking the books': Routes.positionReconcile,
    'exchange rates': Routes.positionRates,
    // Release 2 Phase L, §10.
    'exchanging currency': Routes.positionExchange,
    'setting up a position': Routes.positionSetup,
    'a new account': Routes.positionAccountNew,
    'editing an account': Routes.positionAccountEdit('1'),
    'a new asset': Routes.positionAssetNew,
    'editing an asset': Routes.positionAssetEdit('3'),
    'a new debt': Routes.positionLiabilityNew,
    'editing a debt': Routes.positionLiabilityEdit('5'),
    'documents': Routes.documents,
    'a new document': Routes.documentNew,
    'a document': Routes.documentDetail('1'),
    'editing a document': Routes.documentEdit('1'),
    'a scan': Routes.documentFile('1', '1'),
    "a document's scans": Routes.documentScans('1'),
    'notes': Routes.notes,
    'a new note': Routes.noteNew,
    'a note': Routes.noteEditor('1'),
    'folders': Routes.folders,
    'recordings': Routes.recordings,
    'the recorder': Routes.recorder,
    // Release 2 Phase N.
    'transcribing as it happens': Routes.liveTranscription,
    'a recording': Routes.recordingDetail('1'),
    'a transcript': Routes.transcript('1'),
    'the minutes': Routes.minutes('1'),
    // Release 2 Phase K. The saved detail takes an id, so it takes one
    // the mock issues -- its filing cabinet starts empty, so the id is
    // the first one a save would produce and the screen shows the
    // not-found state. That is a real state and worth checking: a
    // reader can reach it from a stale link.
    'financial statements': Routes.statements,
    'the income statement': Routes.statementsIncome,
    'the position statement': Routes.statementsPosition,
    'the comparative statement': Routes.statementsComparative,
    'saved statements': Routes.statementsSaved,
    'one saved statement': Routes.statementsSavedDetail('1'),
  };

  /// The four screens before there is a session.
  ///
  /// The app's own redirect guard will not let the signed-in harness
  /// open these, and they are reached the way a person reaches them:
  /// by tapping through. The number is how many steps in.
  final beforeSignIn = <String, (String, int)>{
    'the welcome screen': (Routes.welcome, 0),
    'the profile step': (Routes.onboardingProfile, 1),
    'the preferences step': (Routes.onboardingPreferences, 2),
    'the completion step': (Routes.onboardingComplete, 3),
  };

  /// Routes that are not a destination, or are a screen with no user.
  ///
  /// Each line is a reason, not a shrug — the convention
  /// `sweep_coverage_test.dart` keeps.
  const exempt = <String, String>{
    'onboardingPrefix': 'a path prefix, not a destination',
    'showcase':
        'the design-system gallery: a developer screen behind a '
        'long-press on the brand mark, with no user who can reach it',
  };

  /// Checks one laid-out screen against the framework's guidelines.
  Future<void> check(WidgetTester tester, String where) async {
    final handle = tester.ensureSemantics();

    await expectLater(
      tester,
      meetsGuideline(androidTapTargetGuideline),
      reason: '$where has a tap target under 48x48',
    );
    await expectLater(
      tester,
      meetsGuideline(labeledTapTargetGuideline),
      reason: '$where has something tappable a screen reader cannot name',
    );
    await expectLater(
      tester,
      meetsGuideline(textContrastGuideline),
      reason: '$where has text under the WCAG AA floor',
    );

    handle.dispose();

    // Time, and then frames. A mock answers after 250ms and some work
    // starts itself once a screen has loaded — the notepad reconciles
    // its reminders — so a read can still be in flight at teardown,
    // which the framework reports as a pending timer rather than as
    // anything to do with accessibility. `pumpAndSettle` alone does not
    // drain it: it pumps while frames are scheduled, and a bare timer
    // schedules none.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    for (final scale in [1.0, 2.0]) {
      final axes = '${theme.name}, ${scale}x text';

      for (final screen in screens.entries) {
        testWidgets('${screen.key} is accessible ($axes)', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(
            tester.platformDispatcher.clearTextScaleFactorTestValue,
          );

          await L10nHarness.pump(
            tester,
            language: AppLanguage.english,
            route: screen.value,
            size: L10nHarness.smallPhone,
            theme: theme,
          );
          await tester.pumpAndSettle();

          // A layout exception is the sweeps' subject, not this file's,
          // and leaving one pending would fail here with the wrong
          // sentence. `sweep_coverage_test.dart` is what makes sure
          // something else is looking.
          tester.takeException();

          await check(tester, '${screen.key} ($axes)');
        });
      }

      for (final screen in beforeSignIn.entries) {
        testWidgets('${screen.key} is accessible ($axes)', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(
            tester.platformDispatcher.clearTextScaleFactorTestValue,
          );

          final harness = await OnboardingHarness.pump(
            tester,
            size: L10nHarness.smallPhone,
            theme: theme,
          );

          final (_, steps) = screen.value;
          if (steps > 0) await harness.signIn(tester);
          for (var step = 1; step < steps; step++) {
            await harness.next(tester);
          }
          tester.takeException();

          await check(tester, '${screen.key} ($axes)');
        });
      }
    }
  }

  group('the gate', () {
    /// `documentDetailPattern` is how the router spells the path and
    /// `documentDetail(id)` is how a test opens it: one destination,
    /// two constants, and naming either is naming the screen.
    String destination(String route) => route.endsWith('Pattern')
        ? route.substring(0, route.length - 7)
        : route;

    late final Set<String> named;
    late final String here;

    setUpAll(() {
      final source = File('lib/core/router/routes.dart').readAsStringSync();
      named = {
        for (final match in RegExp(
          r'static (?:const )?String (\w+)',
        ).allMatches(source))
          match.group(1)!,
      };
      here = File(
        'test/core/screen_accessibility_test.dart',
      ).readAsStringSync();
    });

    test('every destination is checked, or says why not', () {
      // `Routes` is the one closed list of destinations and
      // `router_test.dart` already holds the router to it. Reading it
      // here is what stops a screen added later from being accessible
      // to nobody's knowledge.
      expect(named, isNotEmpty, reason: 'no routes found, so this proves nothing');

      final missing = <String>{};
      for (final route in named) {
        if (exempt.containsKey(route)) continue;
        final screen = destination(route);
        if (!RegExp('Routes\\.$screen\\b').hasMatch(here)) missing.add(screen);
      }

      expect(
        missing.toList()..sort(),
        isEmpty,
        reason:
            'a destination nothing checks for contrast, tap targets or '
            'screen-reader labels. Add it to `screens` (with an id the '
            'mock data has, if it takes one) or to `exempt` with the '
            'reason it has no user',
      );
    });

    test('and every exemption still names a route', () {
      for (final route in exempt.keys) {
        expect(named, contains(route), reason: '$route no longer exists');
      }
    });

    test('and both themes are checked', () {
      // The axis that was missing everywhere else: the dark palette's
      // tertiary ink measured 4.04:1 on the dark recessed surface and
      // nothing had ever drawn it on a screen.
      for (final mode in ['ThemeMode.light', 'ThemeMode.dark']) {
        expect(here, contains(mode), reason: '$mode is not swept');
      }
    });
  });
}

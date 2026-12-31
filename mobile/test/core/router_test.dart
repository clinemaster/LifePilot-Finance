import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/router/routes.dart';

/// Stage 12's acceptance gate: **every existing deep link still works.**
///
/// ## Why a table and not a loop over the source
///
/// The paths are read from `routes.dart` so that a route added later
/// cannot slip past this file — the test fails naming the constant it has
/// never heard of. But *where* each path belongs is a decision, not
/// something to derive, so the table below states it: in a tab's
/// navigation stack, or over the shell.
///
/// That distinction is the whole of the stage. D69 moved Activity,
/// Budgets, Goals and the three module lists **into** branches and left
/// every form, editor and viewer over the shell. Nothing about the paths
/// themselves changed, which is why this reads as a list of things that
/// did not break.
///
/// ## Why it matches rather than renders
///
/// `RouteConfiguration.findMatch` answers both questions this file asks —
/// does the path resolve, and is a shell in the match — without building
/// a screen. A test that pumped forty-odd screens to find out would be
/// slow enough that nobody would run it, and would fail for reasons that
/// have nothing to do with routing.
void main() {
  /// Where a path hangs.
  const inTabs = true;
  const overShell = false;

  /// Every route constant, and the stack it belongs in.
  ///
  /// Keyed by the constant's name in `Routes`, because that is what the
  /// source scan below can see.
  const expected = <String, bool>{
    // Outside the shell entirely: nobody is signed in yet.
    'welcome': overShell,
    'onboardingProfile': overShell,
    'onboardingPreferences': overShell,
    'onboardingComplete': overShell,

    // The four tabs.
    'home': inTabs,
    'finance': inTabs,
    'organize': inTabs,
    'assistant': inTabs,

    // Finance's three sections. These had a tab each until Stage 12.
    'transactions': inTabs,
    'budgets': inTabs,
    'goals': inTabs,
    // Release 2 Phase D. A list of repeating payments is a destination
    // somebody returns to, so it keeps the bottom bar.
    'recurring': inTabs,
    // Release 2 Phase I. The hub and its three lists are destinations
    // somebody returns to — "where do I stand" is a question people ask
    // again — so they keep the bar. The forms, the setup flow and the
    // history are errands and cover it.
    'position': inTabs,
    'positionAccounts': inTabs,
    'positionAssets': inTabs,
    'positionLiabilities': inTabs,

    // Organize's three module lists. These were over the shell until
    // Stage 12, reached from a button in the dashboard header.
    'documents': inTabs,
    'notes': inTabs,
    'recordings': inTabs,

    // Errands: a form, an editor, a viewer, a recorder. Each wants the
    // whole screen, so each covers the bar rather than sitting above it.
    'settings': overShell,
    'settingsProfile': overShell,
    'settingsPreferences': overShell,
    'settingsNotifications': overShell,
    'settingsSpeech': overShell,
    'settingsPrivacy': overShell,
    // The account's own history (Stage 31). A destination of its own, so
    // it covers the bar like every other settings screen.
    'settingsActivity': overShell,
    'settingsSubscription': overShell,
    'settingsHelp': overShell,
    'notifications': overShell,
    'assistantHistory': overShell,
    'transactionNew': overShell,
    'transactionEditPattern': overShell,
    'budgetNew': overShell,
    'budgetEditPattern': overShell,
    // Release 2 Phase E2. An errand: somebody adds or removes a category
    // and goes back to the form they were filling in.
    'categories': overShell,
    'recurringNew': overShell,
    'recurringDetailPattern': overShell,
    'recurringEditPattern': overShell,
    'goalNew': overShell,
    'goalDetailPattern': overShell,
    'goalEditPattern': overShell,
    'goalContributePattern': overShell,
    'goalWithdrawPattern': overShell,
    'reports': overShell,
    'reportsAnnual': overShell,
    'reportsCompare': overShell,
    // Release 2 Phase K. Reports' precedent, for the same reason: a
    // statement is opened, read and come back from, and it wants the
    // whole screen to be read on. The hub is over the shell too -- it
    // is reached from the Finance hub and from the position hub both,
    // which is the condition `/reports` already states.
    'statements': overShell,
    'statementsIncome': overShell,
    'statementsPosition': overShell,
    'statementsComparative': overShell,
    'statementsSaved': overShell,
    'statementsSavedDetailPattern': overShell,
    'addVoice': overShell,
    // Each wants the whole screen and a keyboard, like the
    // transaction one and like every form.
    'addVoiceBudget': overShell,
    'addVoiceGoal': overShell,
    'positionSetup': overShell,
    'positionHistory': overShell,
    // Release 2 Phase J. Checking the books reads the whole history and
    // wants the screen; recording a rate is a thing somebody comes back
    // from. Both errands.
    'positionReconcile': overShell,
    'positionRates': overShell,
    // Release 2 Phase L, §10. An errand: somebody records one exchange
    // and goes back to the hub.
    'positionExchange': overShell,
    'positionAccountNew': overShell,
    'positionAccountEditPattern': overShell,
    'positionAssetNew': overShell,
    'positionAssetEditPattern': overShell,
    'positionLiabilityNew': overShell,
    'positionLiabilityEditPattern': overShell,
    'documentNew': overShell,
    'documentDetailPattern': overShell,
    'documentEditPattern': overShell,
    'documentFilePattern': overShell,
    // Release 2 Phase R. Somebody's ID, full screen and pageable: a
    // bottom bar under a document being read is a bar they tap by
    // accident while pinching to zoom.
    'documentScansPattern': overShell,
    'noteNew': overShell,
    'noteEditorPattern': overShell,
    'folders': overShell,
    'recorder': overShell,
    // Release 2 Phase N. An errand, like the recorder beside it: a
    // bottom bar under a meeting being transcribed is a bar somebody
    // taps by accident.
    'liveTranscription': overShell,
    'recordingDetailPattern': overShell,
    'transcriptPattern': overShell,
    'minutesPattern': overShell,
    'showcase': overShell,
  };

  /// Not a route: a prefix the session guard compares against.
  const notARoute = {'onboardingPrefix'};

  GoRouter router() {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container.read(routerProvider);
  }

  /// Fills a pattern in, so `/documents/:id/files/:fileId` can be looked
  /// up as a path somebody could actually open.
  String filled(String path) => path
      .replaceAll(':fileId', 'f1')
      .replaceAll(':id', 'r1');

  Map<String, String> constants() {
    final source = File('lib/core/router/routes.dart').readAsStringSync();
    // `\s*` across the `=`, because a long path wraps: Release 2 Phase I
    // declared `positionLiabilityEditPattern` over two lines and this
    // walk could not see it — so the constant was unclassified and the
    // table entry for it looked *invented* instead. A route that escapes
    // this regex escapes every check in this file, which is the opposite
    // of what it is for.
    final found = RegExp(
      r"static const String (\w+)\s*=\s*'([^']+)';",
    ).allMatches(source);

    return {
      for (final match in found)
        if (!notARoute.contains(match.group(1)!))
          match.group(1)!: match.group(2)!,
    };
  }

  group('every path in Routes', () {
    test('is accounted for here, and nothing here is invented', () {
      final declared = constants().keys.toSet();
      final covered = expected.keys.toSet();

      expect(
        declared.difference(covered),
        isEmpty,
        reason:
            'A route was added without saying whether it belongs in a tab '
            'or over the shell. Add it to the table in this file.',
      );
      expect(
        covered.difference(declared),
        isEmpty,
        reason: 'These names are not in Routes any more',
      );
    });

    test('resolves to a screen', () {
      final config = router().configuration;

      for (final entry in constants().entries) {
        final match = config.findMatch(Uri.parse(filled(entry.value)));
        expect(
          match.isError,
          isFalse,
          reason: '${entry.key} (${entry.value}) resolves to nothing',
        );
      }
    });

    test('hangs in the stack the table says it does', () {
      final config = router().configuration;

      for (final entry in constants().entries) {
        final match = config.findMatch(Uri.parse(filled(entry.value)));
        final inShell = match.matches.any((one) => one is ShellRouteMatch);

        expect(
          inShell,
          expected[entry.key],
          reason: expected[entry.key]!
              ? '${entry.key} should keep the bottom bar and does not'
              : '${entry.key} should cover the bottom bar and does not',
        );
      }
    });
  });

  group('the paths a pattern could swallow', () {
    // `/documents/new` and `/documents/:id` are both real paths, and the
    // literal one has to be matched first or *add a document* opens a
    // document called "new". The same for recordings and goals. It is
    // declaration order that decides, which is invisible at the call
    // site, so it is asserted here.
    for (final (path, literal) in [
      (Routes.documentNew, 'documents'),
      (Routes.positionAccountNew, 'position accounts'),
      (Routes.positionAssetNew, 'position assets'),
      (Routes.positionLiabilityNew, 'position liabilities'),
      // `/position/setup` and `/position/history` sit beside
      // `/position/accounts` rather than under an `:id`, so nothing can
      // swallow them — but they are listed because they are the two most
      // likely to be moved under one later.
      (Routes.positionSetup, 'position'),
      (Routes.positionHistory, 'position'),
      (Routes.recorder, 'recordings'),
      (Routes.goalNew, 'goals'),
      (Routes.recurringNew, 'recurring'),
      (Routes.noteNew, 'notes'),
    ]) {
      test('$path is not read as an id', () {
        final match = router().configuration.findMatch(Uri.parse(path));

        expect(match.isError, isFalse);
        expect(
          match.pathParameters,
          isEmpty,
          reason: '$path was matched as a $literal id',
        );
      });
    }
  });

  group('the four tabs', () {
    test('are the four branches of the shell, in order', () {
      final shell = router().configuration.routes
          .whereType<StatefulShellRoute>()
          .single;

      final roots = [
        for (final branch in shell.branches)
          (branch.routes.first as GoRoute).path,
      ];

      expect(roots, [
        Routes.home,
        Routes.finance,
        Routes.organize,
        Routes.assistant,
      ]);
    });
  });
}

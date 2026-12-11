import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/harness.dart';

/// The screen that finally reads the trail.
///
/// Phase 2 Stage 31, the readable half of risk **R76**. The audit trail
/// has been written to since Phase 1B step 7 and served by
/// `GET /account/activity/` since Stage 13; until this stage the only way
/// its owner could read it was to request a copy of all their data, wait
/// for a job and open a JSON file.
void main() {
  final en = lookupAppStrings(const Locale('en'));
  final sw = lookupAppStrings(const Locale('sw'));

  testWidgets('lists what has happened, newest first', (tester) async {
    await SettingsHarness.pump(tester, route: Routes.settingsActivity);

    expect(find.text(en.activityTitle), findsWidgets);
    expect(find.text(en.eventSignedIn), findsWidgets);
    expect(find.text(en.eventShareResolved), findsOneWidget);
  });

  testWidgets('marks the refused sign-in, with where it came from', (
    tester,
  ) async {
    // The row this screen exists for. Stage 30 made the server record it;
    // this is the first place a person can see one.
    await SettingsHarness.pump(tester, route: Routes.settingsActivity);

    expect(find.text(en.eventSignInRefused), findsOneWidget);
    expect(find.text(en.activityFrom('102.68.77.14')), findsOneWidget);
    // Said once, above the list, rather than on every row.
    expect(find.text(en.activityRefusedWhy), findsOneWidget);
  });

  testWidgets('says so when nothing has been recorded', (tester) async {
    await SettingsHarness.pump(
      tester,
      route: Routes.settingsActivity,
      history: const [],
    );

    expect(find.text(en.activityEmptyTitle), findsOneWidget);
  });

  testWidgets('and says so when the read fails', (tester) async {
    // Review controls' switch (Stage 23) reaches this screen too.
    await SettingsHarness.pump(
      tester,
      route: Routes.settingsActivity,
      readsFail: true,
    );

    expect(find.text(en.activityFailed), findsOneWidget);
  });

  testWidgets('is reached from security and privacy', (tester) async {
    await SettingsHarness.pump(tester, route: Routes.settingsPrivacy);

    await SettingsHarness.scrollTo(tester, find.text(en.activityTitle));
    await tester.tap(find.text(en.activityTitle));
    await tester.pumpAndSettle();

    expect(find.text(en.eventSignInRefused), findsOneWidget);
  });

  testWidgets('in Kiswahili every row is translated', (tester) async {
    // **The regression that matters** (risk R78). The server's `label` is
    // English on both activity endpoints, so a screen that showed it put
    // an English history on a Kiswahili screen — which is what the
    // wallet's activity list did from Stage 4 until this one.
    await SettingsHarness.pump(
      tester,
      route: Routes.settingsActivity,
      locale: const Locale('sw'),
    );

    expect(find.text(sw.eventSignInRefused), findsOneWidget);
    expect(find.text(sw.eventShareResolved), findsOneWidget);
    expect(find.text(en.eventSignInRefused), findsNothing);
  });
}

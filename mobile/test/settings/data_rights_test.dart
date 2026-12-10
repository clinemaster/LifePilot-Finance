import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/account/data/mock_account_repository.dart';
import 'package:lifepilot_finance/features/account/presentation/providers/account_providers.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Taking your data, and leaving — from the screen somebody finds them on.
///
/// ## Why these are screen tests and not only repository tests
///
/// Because the risk is not in the request. `DELETE /account/` is three
/// lines; what has to be right is that nobody arrives at it by accident,
/// that the confirmation says what happens and when, that a pending
/// deletion is visible without tapping anything, and that taking it back
/// is as easy as asking for it. All four of those are screen properties.
///
/// ## The one thing asserted on the repository
///
/// That the request actually happened. A screen that showed *scheduled
/// for deletion* without having asked the server would be the worst
/// possible version of this feature, and the only way to tell from the
/// outside is `harness.account.asked`.
void main() {
  final en = lookupAppStrings(const Locale('en'));

  Future<SettingsHarness> open(
    WidgetTester tester, {
    MockAccountScenario scenario = MockAccountScenario.normal,
  }) async {
    final harness = await SettingsHarness.pump(
      tester,
      route: Routes.settingsPrivacy,
      accountScenario: scenario,
    );
    await tester.pumpAndSettle();
    return harness;
  }

  group('a copy of your data', () {
    testWidgets('can be opened, which is the whole point of having one', (
      tester,
    ) async {
      // **Risk R56.** Strategy §7 promises somebody a copy of everything
      // they own, and until Stage 21 the only way to collect it was to
      // read a signed URL off this screen and find a browser inside five
      // minutes. Most people cannot collect a promise like that.
      final harness = await open(tester);

      await SettingsHarness.scrollTo(tester, find.text(en.accountCopyTitle));
      await tester.tap(find.text(en.accountCopyTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.accountCopyAsk));
      await tester.pumpAndSettle();

      await SettingsHarness.scrollTo(tester, find.text(en.linkOpen));
      await tester.tap(find.text(en.linkOpen));
      await tester.pumpAndSettle();

      // The link that was shown is the link that was opened. A button
      // that opened anything else would hand over the wrong file.
      final url = harness.container.read(dataRightsProvider).available!.url;
      expect(harness.opener.opened, [url]);
    });

    testWidgets('is offered on the privacy screen', (tester) async {
      await open(tester);

      await SettingsHarness.scrollTo(tester, find.text(en.accountCopyTitle));
      expect(find.text(en.accountCopyTitle), findsOneWidget);
    });

    testWidgets('is prepared when asked for, and nothing before', (
      tester,
    ) async {
      final harness = await open(tester);

      await SettingsHarness.scrollTo(tester, find.text(en.accountCopyTitle));
      await tester.tap(find.text(en.accountCopyTitle));
      await tester.pumpAndSettle();

      // Opening the sheet asks for nothing: a copy of everything is the
      // most expensive read in the product, and looking is not asking.
      expect(harness.account.asked, isEmpty);

      await tester.tap(find.text(en.accountCopyAsk));
      await tester.pumpAndSettle();

      expect(harness.account.asked, contains('export'));
    });

    testWidgets('warns what is in the file before handing over the link', (
      tester,
    ) async {
      await open(tester);

      await SettingsHarness.scrollTo(tester, find.text(en.accountCopyTitle));
      await tester.tap(find.text(en.accountCopyTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.accountCopyAsk));
      await tester.pumpAndSettle();

      // The same sentence the document carries in its own header. Said
      // before somebody opens a file holding their NIDA number in plain
      // text, not inside it.
      expect(find.text(en.accountCopyWarning), findsOneWidget);
      // The link the server issues since backend Stage 17: an endpoint
      // that opens the sealed object, not the store's own path.
      expect(
        find.textContaining('/api/v1/account/export/'),
        findsOneWidget,
      );
    });

    testWidgets('waits, and says so, while the server is still building it', (
      tester,
    ) async {
      await open(tester, scenario: MockAccountScenario.exportNeverFinishes);

      await SettingsHarness.scrollTo(tester, find.text(en.accountCopyTitle));
      await tester.tap(find.text(en.accountCopyTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.accountCopyAsk));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text(en.accountCopyWorkingBody), findsOneWidget);
      // And the button is not offering to ask again while it waits.
      final button = tester.widget<AppButton>(find.byType(AppButton).last);
      expect(button.onPressed, isNull);
    });

    testWidgets('offers another go when the job failed', (tester) async {
      await open(tester, scenario: MockAccountScenario.exportFails);

      await SettingsHarness.scrollTo(tester, find.text(en.accountCopyTitle));
      await tester.tap(find.text(en.accountCopyTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.accountCopyAsk));
      await tester.pumpAndSettle();

      expect(find.text(en.accountExportFailed), findsWidgets);
      expect(find.text(en.accountCopyFailedAction), findsOneWidget);
    });
  });

  group('leaving', () {
    testWidgets('asks before anything, and says what and when', (
      tester,
    ) async {
      final harness = await open(tester);

      await SettingsHarness.scrollTo(tester, find.text(en.accountLeaveTitle));
      await tester.tap(find.text(en.accountLeaveTitle));
      await tester.pumpAndSettle();

      // What goes, and that nothing goes today. `findsWidgets`, because
      // the row underneath the dialog says the first half too.
      expect(find.textContaining('Everything goes'), findsWidgets);
      expect(find.textContaining('Nothing is deleted today'), findsOneWidget);
      // And nothing has been asked of the server yet.
      expect(harness.account.asked, isEmpty);
    });

    testWidgets('backing out of the confirmation asks for nothing', (
      tester,
    ) async {
      final harness = await open(tester);

      await SettingsHarness.scrollTo(tester, find.text(en.accountLeaveTitle));
      await tester.tap(find.text(en.accountLeaveTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.actionCancel));
      await tester.pumpAndSettle();

      expect(harness.account.asked, isEmpty);
      expect(find.text(en.accountLeaveTitle), findsOneWidget);
    });

    testWidgets('confirming schedules it and the screen says so', (
      tester,
    ) async {
      final harness = await open(tester);

      await SettingsHarness.scrollTo(tester, find.text(en.accountLeaveTitle));
      await tester.tap(find.text(en.accountLeaveTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.accountLeaveConfirm));
      await tester.pumpAndSettle();

      expect(harness.account.asked, contains('delete'));
      // The row has changed: the offer is gone and the pending state is
      // what is there, without anybody having to look for it.
      expect(find.text(en.accountLeavingTitle), findsOneWidget);
      expect(find.text(en.accountLeaveTitle), findsNothing);
    });

    testWidgets('and the pending row carries the date', (tester) async {
      await open(tester);

      await SettingsHarness.scrollTo(tester, find.text(en.accountLeaveTitle));
      await tester.tap(find.text(en.accountLeaveTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.accountLeaveConfirm));
      await tester.pumpAndSettle();

      // Fourteen days after the harness's pinned now, which is the
      // server's window mirrored by the mock.
      expect(find.textContaining('10 December 2026'), findsWidgets);
    });

    testWidgets('a pending deletion is visible on arrival', (tester) async {
      // Asked for before this screen was opened — in another session, or
      // on another device. It reads the account when it opens rather than
      // when a row is tapped, so the pending state is there to be seen
      // without touching anything.
      final harness = await open(tester);
      await harness.account.requestDeletion();

      // Away and back, which remounts the screen the way arriving does.
      harness.container.read(routerProvider).go(Routes.settings);
      await tester.pumpAndSettle();
      harness.container.read(routerProvider).go(Routes.settingsPrivacy);
      await tester.pumpAndSettle();

      await SettingsHarness.scrollTo(
        tester,
        find.text(en.accountLeavingTitle),
      );

      expect(find.text(en.accountLeavingTitle), findsOneWidget);
    });

    testWidgets('can be taken back', (tester) async {
      final harness = await open(tester);

      await SettingsHarness.scrollTo(tester, find.text(en.accountLeaveTitle));
      await tester.tap(find.text(en.accountLeaveTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.accountLeaveConfirm));
      await tester.pumpAndSettle();

      await tester.tap(find.text(en.accountLeavingTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.accountLeavingKeep).last);
      await tester.pumpAndSettle();

      expect(harness.account.asked, contains('restore'));
      expect(find.text(en.accountLeaveTitle), findsOneWidget);
      expect(find.text(en.accountLeavingTitle), findsNothing);
    });

    testWidgets('a purge that has begun says so rather than pretending', (
      tester,
    ) async {
      await open(tester, scenario: MockAccountScenario.deletionStarted);

      await SettingsHarness.scrollTo(tester, find.text(en.accountLeaveTitle));
      await tester.tap(find.text(en.accountLeaveTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.accountLeaveConfirm));
      await tester.pumpAndSettle();

      expect(find.text(en.accountDeletionStarted), findsWidgets);
    });
  });

  group('in Kiswahili', () {
    testWidgets('both rights are translated', (tester) async {
      final sw = lookupAppStrings(const Locale('sw'));
      final harness = await open(tester);
      harness.container
          .read(onboardingControllerProvider.notifier)
          .updateLanguage(AppLanguage.swahili);
      await tester.pumpAndSettle();

      await SettingsHarness.scrollTo(tester, find.text(sw.accountCopyTitle));
      expect(find.text(sw.accountCopyTitle), findsOneWidget);
      expect(find.text(sw.accountLeaveTitle), findsOneWidget);
    });
  });
}

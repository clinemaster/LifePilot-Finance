import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/app.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/design_system/design_system.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/onboarding/presentation/providers/onboarding_providers.dart';
import 'package:lifepilot_finance/features/settings/domain/subscription.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/features/settings/presentation/providers/settings_providers.dart';
import 'package:lifepilot_finance/features/settings/presentation/widgets/accent_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lifepilot_finance/core/platform/diagnostics.dart';

import 'harness.dart';

void main() {
  group('what the app noticed about itself', () {
    // Stage 50, risk R90. The record exists so that *"the reminders
    // stopped arriving"* has an answer on the device, and a record
    // nobody can reach would be the same mistake in a new place — so
    // what is tested here is the reaching, not the recording.
    setUp(failures.clear);
    tearDown(failures.clear);

    testWidgets('says how many, and shows them', (tester) async {
      noteFailure('laying a reminder', _SomethingThrew());
      await SettingsHarness.pump(tester);

      final row = find.text('Recent failures');
      await SettingsHarness.scrollTo(tester, row);
      expect(find.text('1 noticed this session'), findsOneWidget);

      await tester.tap(row);
      await tester.pumpAndSettle();

      // The label the call site wrote and the error's type, which is
      // exactly what a release log is allowed to carry.
      expect(find.textContaining('laying a reminder'), findsOneWidget);
      expect(find.textContaining('_SomethingThrew'), findsOneWidget);
    });

    testWidgets('and says so when nothing has', (tester) async {
      await SettingsHarness.pump(tester);

      final row = find.text('Recent failures');
      await SettingsHarness.scrollTo(tester, row);
      expect(find.text('Nothing has gone wrong'), findsOneWidget);

      await tester.tap(row);
      await tester.pumpAndSettle();

      expect(
        find.text('Nothing has gone wrong since the app started.'),
        findsOneWidget,
      );
    });
  });

  group('the hub', () {
    testWidgets('shows who is signed in and on which plan', (tester) async {
      await SettingsHarness.pump(tester);

      expect(find.text('Amina Hassan'), findsOneWidget);
      expect(find.text('amina.hassan@gmail.com'), findsOneWidget);
      expect(find.text('Free'), findsWidgets);
      expect(find.textContaining('Tanzania · TZS'), findsOneWidget);
    });

    testWidgets('every section is reachable from one screen', (tester) async {
      await SettingsHarness.pump(tester);

      for (final section in [
        'Preferences',
        'Notifications',
        'Security & privacy',
        'Subscription',
        'Help & support',
        'Account',
      ]) {
        await SettingsHarness.scrollTo(tester, find.text(section));
        expect(find.text(section), findsWidgets, reason: section);
      }
    });

    testWidgets('rows say what they are currently set to', (tester) async {
      // A row that says "Appearance" and nothing else makes the user
      // open it to find out what it is set to.
      await SettingsHarness.pump(tester);

      expect(find.text('English · TZS'), findsOneWidget);
      expect(find.text('Match system'), findsOneWidget);
      // Four of seven since Phase 2 Stage 8: document expiry and note
      // reminders both arrive on, because both answer a request the user
      // already made rather than asking them for one.
      expect(find.text('5 of 8 on'), findsOneWidget);
    });
  });

  group('the profile', () {
    testWidgets('opens pre-filled from the account', (tester) async {
      await SettingsHarness.pump(tester, route: Routes.settingsProfile);

      expect(find.text('Your profile'), findsOneWidget);
      expect(find.text('Amina Hassan'), findsWidgets);

      // The email card sits under the editable fields. On a demo build the
      // badge says so: the address did not come from Google, because this
      // build never asked Google anything.
      await SettingsHarness.scrollTo(tester, find.text('Demo account'));
      expect(find.text('amina.hassan@gmail.com'), findsOneWidget);
      expect(find.text('Demo account'), findsOneWidget);
    });

    testWidgets('credits Google for the email on a configured build', (
      tester,
    ) async {
      await SettingsHarness.pump(
        tester,
        route: Routes.settingsProfile,
        config: SettingsHarness.googleConfigured,
      );

      await SettingsHarness.scrollTo(tester, find.text('From Google'));
      expect(find.text('From Google'), findsOneWidget);
      expect(find.text('Demo account'), findsNothing);
    });

    testWidgets('a new name is saved and shown on the hub', (tester) async {
      final harness = await SettingsHarness.pump(tester);
      await SettingsHarness.open(tester, 'Amina Hassan');

      await tester.enterText(find.byType(TextField).first, 'Amina H. Mushi');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.text('Profile updated'), findsOneWidget);
      expect(
        harness.container.read(onboardingControllerProvider).draft!.name,
        'Amina H. Mushi',
      );
      expect(find.text('Amina H. Mushi'), findsWidgets);
    });

    testWidgets('an empty name is refused, and nothing is saved', (
      tester,
    ) async {
      final harness = await SettingsHarness.pump(
        tester,
        route: Routes.settingsProfile,
      );

      await tester.enterText(find.byType(TextField).first, '');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.text('Your profile'), findsOneWidget);
      expect(
        harness.container.read(onboardingControllerProvider).draft!.name,
        'Amina Hassan',
      );
    });

    testWidgets('a bad phone number is refused', (tester) async {
      await SettingsHarness.pump(tester, route: Routes.settingsProfile);

      await tester.enterText(find.byType(TextField).at(1), 'abc');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.text('Your profile'), findsOneWidget);
      expect(find.text('Profile updated'), findsNothing);
    });

    testWidgets('the phone number is optional', (tester) async {
      final harness = await SettingsHarness.pump(
        tester,
        route: Routes.settingsProfile,
      );

      await tester.tap(find.widgetWithText(AppButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.text('Profile updated'), findsOneWidget);
      expect(
        harness.container.read(onboardingControllerProvider).draft!.phone,
        anyOf(isNull, isEmpty),
      );
    });

    testWidgets('cancelling keeps what was there', (tester) async {
      final harness = await SettingsHarness.pump(
        tester,
        route: Routes.settingsProfile,
      );

      await tester.enterText(find.byType(TextField).first, 'Someone else');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(
        harness.container.read(onboardingControllerProvider).draft!.name,
        'Amina Hassan',
      );
    });

    testWidgets('a photo is honestly a placeholder', (tester) async {
      await SettingsHarness.pump(tester, route: Routes.settingsProfile);

      expect(find.text('Your initials, for now'), findsOneWidget);
      expect(find.textContaining('Uploading a photo arrives'), findsOneWidget);
    });
  });

  group('preferences', () {
    testWidgets('language, country, currency, timezone and theme are all '
        'there', (tester) async {
      await SettingsHarness.pump(tester, route: Routes.settingsPreferences);

      for (final label in [
        'Language',
        'Country',
        'Currency',
        'Timezone',
        'Appearance',
      ]) {
        await SettingsHarness.scrollTo(tester, find.text(label));
        expect(find.text(label), findsWidgets, reason: label);
      }
    });

    testWidgets('choosing Kiswahili changes the app, there and then', (
      tester,
    ) async {
      // The whole point of Phase 19's localisation: the choice is not a
      // stored preference waiting for translations, it is the language
      // the next frame is drawn in.
      final harness = await SettingsHarness.pump(
        tester,
        route: Routes.settingsPreferences,
      );

      expect(find.text('Preferences'), findsOneWidget);

      await tester.tap(find.text('English').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kiswahili').last);
      await tester.pumpAndSettle();

      expect(
        harness.container.read(onboardingControllerProvider).draft!.language,
        AppLanguage.swahili,
      );

      // The screen the user is standing on has already redrawn.
      expect(find.text('Mapendeleo'), findsOneWidget);
      expect(find.text('Preferences'), findsNothing);
      expect(find.text('Lugha'), findsOneWidget);

      // And the language names stay written in themselves, so a
      // speaker can still find their own.
      expect(find.text('Kiswahili'), findsWidgets);
    });

    testWidgets('and switching back to English changes it back', (
      tester,
    ) async {
      final harness = await SettingsHarness.pump(
        tester,
        route: Routes.settingsPreferences,
      );

      harness.container
          .read(onboardingControllerProvider.notifier)
          .updateLanguage(AppLanguage.swahili);
      await tester.pumpAndSettle();
      expect(find.text('Mapendeleo'), findsOneWidget);

      harness.container
          .read(onboardingControllerProvider.notifier)
          .updateLanguage(AppLanguage.english);
      await tester.pumpAndSettle();

      expect(find.text('Preferences'), findsOneWidget);
    });

    testWidgets('currency can be set to any supported one', (tester) async {
      final harness = await SettingsHarness.pump(
        tester,
        route: Routes.settingsPreferences,
      );

      await SettingsHarness.scrollTo(tester, find.text('Currency'));

      // The field shows "TZS · <name>"; the sheet's rows show the code and
      // the name as separate columns, so the row is found by its code
      // alone rather than by the field's joined label.
      await tester.tap(find.textContaining('TZS · ').last);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(SearchField), 'EUR');
      await tester.pumpAndSettle();

      await tester.tap(find.text('EUR').last);
      await tester.pumpAndSettle();

      expect(
        harness.container
            .read(onboardingControllerProvider)
            .draft!
            .currency
            .code,
        'EUR',
      );
    });

    testWidgets('changing country suggests its currency', (tester) async {
      final harness = await SettingsHarness.pump(
        tester,
        route: Routes.settingsPreferences,
      );

      // A searchable sheet since Release 2 Phase L, because the table is
      // 184 countries. Kenya is nowhere near the first screenful of an
      // alphabetical list, so the search is how a test reaches it — and
      // how a person does.
      await tester.tap(find.text('Tanzania').last);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(SearchField), 'Kenya');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Kenya').last);
      await tester.pumpAndSettle();

      final profile = harness.container
          .read(onboardingControllerProvider)
          .draft!;
      expect(profile.country.name, 'Kenya');
      expect(profile.currency.code, 'KES');
    });

    testWidgets('the timezone is saved', (tester) async {
      final harness = await SettingsHarness.pump(
        tester,
        route: Routes.settingsPreferences,
      );

      await SettingsHarness.scrollTo(tester, find.text('Timezone'));
      await tester.tap(find.textContaining('Dar es Salaam').last);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Nairobi').last);
      await tester.pumpAndSettle();

      expect(harness.container.read(timezoneProvider).city, 'Nairobi');
    });

    testWidgets('the theme changes the app, not just the setting', (
      tester,
    ) async {
      await SettingsHarness.pump(tester, route: Routes.settingsPreferences);

      await tester.drag(find.byType(ListView).last, const Offset(0, -600));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Match system').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark').last);
      await tester.pumpAndSettle();

      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.themeMode, ThemeMode.dark);
    });
  });

  group('notifications', () {
    // The screen moved: preferences live on the server now, so the
    // choice follows the account to a second device. What a phone
    // still owns is the alarm — a server cannot ring a handset — and
    // `test/notifications/` covers both halves against a fake backend.
    //
    // What is kept here is that the settings hub still leads there.
    testWidgets('the hub links to them', (tester) async {
      await SettingsHarness.pump(tester);

      expect(find.text('Notifications'), findsWidgets);
    });
  });

  group('security and privacy', () {
    testWidgets('explains the sign-in and offers no password', (tester) async {
      await SettingsHarness.pump(tester, route: Routes.settingsPrivacy);

      expect(find.text('Signed in as'), findsOneWidget);
      expect(find.text('No password to remember'), findsOneWidget);
    });

    testWidgets('a demo build says the sign-in is a stand-in', (tester) async {
      await SettingsHarness.pump(tester, route: Routes.settingsPrivacy);

      expect(find.textContaining('signs in with a stand-in'), findsOneWidget);
      expect(find.text('Demo'), findsOneWidget);
      expect(
        find.text('Your sign-in is kept in the phone keystore'),
        findsNothing,
      );
    });

    testWidgets('a configured build names Google and the keystore', (
      tester,
    ) async {
      // The one piece of security on this screen that is already real, on a
      // screen where the app lock below it is not.
      await SettingsHarness.pump(
        tester,
        route: Routes.settingsPrivacy,
        config: SettingsHarness.googleConfigured,
      );

      expect(find.text('Google'), findsOneWidget);
      expect(
        find.text('Your sign-in is kept in the phone keystore'),
        findsOneWidget,
      );
      expect(find.textContaining('signs in with a stand-in'), findsNothing);
    });

    testWidgets('the lock switches are present and inert', (tester) async {
      // A lock that looks enabled and does not lock is worse than none.
      await SettingsHarness.pump(tester, route: Routes.settingsPrivacy);

      await SettingsHarness.scrollTo(tester, find.text('Locking the app'));
      for (final switchWidget in tester.widgetList<AppSwitch>(
        find.byType(AppSwitch),
      )) {
        expect(switchWidget.onChanged, isNull);
        expect(switchWidget.value, isFalse);
      }
    });

    // **The three placeholder tests that were here are gone**, and the
    // thing they were protecting moved rather than disappearing.
    //
    // They asserted that *Export your data* and *Delete account* said
    // what they would do and then did nothing — which was the honest
    // behaviour from Stage 5 to Stage 12, while there was no endpoint
    // behind either. Stage 13 built both (strategy section 7), so the
    // sentences they looked for are gone and the tests would have been
    // asserting the lie the placeholders existed to avoid.
    //
    // `test/settings/data_rights_test.dart` is where those two controls
    // are tested now, including the properties these had — that a
    // confirmation comes first, and that backing out of it asks the
    // server for nothing.
  });

  group('the subscription', () {
    testWidgets('opens on the free plan, with no price anywhere', (
      tester,
    ) async {
      await SettingsHarness.pump(tester, route: Routes.settingsSubscription);

      expect(find.text('You are on the free plan.'), findsOneWidget);
      expect(find.textContaining('Prices are not set'), findsOneWidget);
    });

    testWidgets('compares the plans line by line', (tester) async {
      await SettingsHarness.pump(tester, route: Routes.settingsSubscription);

      await SettingsHarness.scrollTo(tester, find.text('What Premium adds'));
      expect(find.text('Assistant questions'), findsOneWidget);
      expect(find.text('20 a day'), findsOneWidget);
      expect(find.text('200 a day'), findsOneWidget);
    });

    testWidgets('says what the free plan gives, not what it lacks', (
      tester,
    ) async {
      // A table of crosses says "you are missing out" and little else.
      await SettingsHarness.pump(tester, route: Routes.settingsSubscription);

      await SettingsHarness.scrollTo(tester, find.text('On every plan'));
      expect(find.text('Unlimited'), findsWidgets);
    });

    testWidgets('upgrading is confirmed, labelled, and takes no money', (
      tester,
    ) async {
      final harness = await SettingsHarness.pump(
        tester,
        route: Routes.settingsSubscription,
      );

      await SettingsHarness.scrollTo(
        tester,
        find.text('Try Premium (review only)'),
      );
      await tester.tap(find.text('Try Premium (review only)'));
      await tester.pumpAndSettle();

      expect(find.text('Switch to Premium?'), findsOneWidget);
      expect(find.textContaining('No payment is taken'), findsOneWidget);

      await tester.tap(find.widgetWithText(AppButton, 'Switch').last);
      await tester.pumpAndSettle();

      expect(harness.container.read(subscriptionProvider).plan, Plan.premium);
      expect(
        harness.container.read(subscriptionProvider).isMockUpgrade,
        isTrue,
      );
      expect(find.text('Premium switched on for review'), findsOneWidget);
    });

    testWidgets('premium can be switched back off', (tester) async {
      final harness = await SettingsHarness.pump(
        tester,
        route: Routes.settingsSubscription,
      );
      harness.container.read(subscriptionProvider.notifier).upgrade();
      await tester.pumpAndSettle();

      await SettingsHarness.scrollTo(tester, find.text('Switch back to Free'));
      await tester.tap(find.text('Switch back to Free'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppButton, 'Switch back').last);
      await tester.pumpAndSettle();

      expect(harness.container.read(subscriptionProvider).plan, Plan.free);
    });

    testWidgets('restore purchases explains itself rather than pretending', (
      tester,
    ) async {
      await SettingsHarness.pump(tester, route: Routes.settingsSubscription);

      await SettingsHarness.scrollTo(tester, find.text('Restore purchases'));
      await tester.tap(find.text('Restore purchases'));
      await tester.pumpAndSettle();

      expect(find.textContaining('nothing to restore'), findsOneWidget);
    });

    testWidgets('the plan shows on the hub once it changes', (tester) async {
      final harness = await SettingsHarness.pump(tester);
      harness.container.read(subscriptionProvider.notifier).upgrade();
      await tester.pumpAndSettle();

      expect(find.text('Premium'), findsWidgets);
    });
  });

  group('help and support', () {
    testWidgets('offers help, contact and legal, with a version', (
      tester,
    ) async {
      await SettingsHarness.pump(tester, route: Routes.settingsHelp);

      for (final row in [
        'Help centre',
        'Common questions',
        'Contact support',
        'Send feedback',
        'Terms of service',
        'Privacy policy',
      ]) {
        await SettingsHarness.scrollTo(tester, find.text(row));
        expect(find.text(row), findsWidgets, reason: row);
      }

      await SettingsHarness.scrollTo(tester, find.text('LifePilot Finance'));
      expect(find.textContaining('Version 1.0.0'), findsOneWidget);
    });

    testWidgets('every link says it is not wired up', (tester) async {
      // A help centre link that goes nowhere is the oldest broken
      // promise in software.
      await SettingsHarness.pump(tester, route: Routes.settingsHelp);

      await SettingsHarness.open(tester, 'Help centre');

      expect(find.text('Not wired up in this build.'), findsOneWidget);
    });
  });

  group('the account', () {
    testWidgets('signing out asks first', (tester) async {
      await SettingsHarness.pump(tester);

      await SettingsHarness.open(tester, 'Sign out');

      expect(find.text('Sign out?'), findsOneWidget);
      expect(find.textContaining('stay on this device'), findsOneWidget);
    });

    testWidgets('cancelling keeps the user signed in', (tester) async {
      final harness = await SettingsHarness.pump(tester);

      await SettingsHarness.open(tester, 'Sign out');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(
        harness.container.read(onboardingControllerProvider).draft,
        isNotNull,
      );
    });
  });

  group('navigation', () {
    testWidgets('the dashboard avatar opens settings', (tester) async {
      await SettingsHarness.pump(tester, route: Routes.home);

      await tester.tap(find.bySemanticsLabel('Profile and settings'));
      await tester.pumpAndSettle();

      expect(find.text('Profile & settings'), findsOneWidget);
    });

    testWidgets('each section comes back to the hub', (tester) async {
      await SettingsHarness.pump(tester);

      await SettingsHarness.open(tester, 'Alerts and reminders');
      expect(find.text('Notifications'), findsWidgets);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(find.text('Profile & settings'), findsOneWidget);
    });
  });

  group('layout', () {
    for (final (name, size) in [
      ('a phone', SettingsHarness.phone),
      ('a small phone', SettingsHarness.smallPhone),
    ]) {
      testWidgets('the hub fits $name', (tester) async {
        await SettingsHarness.pump(tester, size: size);
        await SettingsHarness.scrollTo(tester, find.text('Delete account'));

        expect(tester.takeException(), isNull);
      });

      for (final (label, route) in [
        ('the profile', Routes.settingsProfile),
        ('preferences', Routes.settingsPreferences),
        ('notifications', Routes.settingsNotifications),
        ('security and privacy', Routes.settingsPrivacy),
        ('the subscription', Routes.settingsSubscription),
        ('help', Routes.settingsHelp),
      ]) {
        testWidgets('$label fits $name', (tester) async {
          await SettingsHarness.pump(tester, route: route, size: size);
          await tester.drag(find.byType(ListView).last, const Offset(0, -600));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('the accent colour', () {
    testWidgets('starts on green', (tester) async {
      final app = await SettingsHarness.pump(tester);

      // Spelled out rather than compared against `AppAccent.initial`,
      // which would pass whatever the default became. Moving the brand
      // should cost somebody a deliberate edit here.
      expect(app.container.read(accentProvider), AppAccent.green);
    });

    testWidgets('every accent is offered', (tester) async {
      await SettingsHarness.pump(tester);
      await SettingsHarness.scrollTo(tester, find.text('Accent colour'));

      // The six named colours, in the order the picker offers them.
      // Red is deliberately absent: it was retired as an accent when
      // Rose Pink arrived, and it survives only as the fixed swatch
      // `AppIconTone.critical` wears.
      for (final name in [
        'Emerald Green',
        'Ocean Blue',
        'Royal Purple',
        'Sunset Orange',
        'Rose Pink',
        'Teal',
      ]) {
        // Spoken labels, because the colours convey nothing to a screen
        // reader and nothing to somebody who cannot separate them.
        expect(
          find.bySemanticsLabel(RegExp('^$name')),
          findsOneWidget,
          reason: '$name is not reachable',
        );
      }
    });

    testWidgets('picking one changes the setting', (tester) async {
      final app = await SettingsHarness.pump(tester);
      await SettingsHarness.scrollTo(tester, find.text('Accent colour'));

      // **Orange, not green.** This tapped green until green became the
      // default, at which point it asserted that tapping the colour
      // already in force leaves it in force — green before, green after,
      // passing without the tap doing anything at all. A test that picks
      // the default cannot see a picker that is wired to nothing.
      await tester.tap(find.bySemanticsLabel('Sunset Orange'));
      await tester.pumpAndSettle();

      expect(app.container.read(accentProvider), AppAccent.orange);
    });

    testWidgets('and repaints the app', (tester) async {
      await SettingsHarness.pump(tester);
      await SettingsHarness.scrollTo(tester, find.text('Accent colour'));

      final before = Theme.of(
        tester.element(find.byType(AccentPicker)),
      ).colorScheme.primary;

      await tester.tap(find.bySemanticsLabel('Royal Purple'));
      await tester.pumpAndSettle();

      final after = Theme.of(
        tester.element(find.byType(AccentPicker)),
      ).colorScheme.primary;

      expect(before, AppAccent.green.color);
      expect(after, AppAccent.purple.color);
    });

    testWidgets('the chosen one is announced as chosen', (tester) async {
      await SettingsHarness.pump(tester);
      await SettingsHarness.scrollTo(tester, find.text('Accent colour'));

      // Selection is conveyed by more than colour, which is the only
      // reason a row of coloured circles is an acceptable control.
      expect(find.bySemanticsLabel('Emerald Green, selected'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Rose Pink'));
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Rose Pink, selected'), findsOneWidget);
      expect(find.bySemanticsLabel('Emerald Green, selected'), findsNothing);
    });

    testWidgets('survives a relaunch', (tester) async {
      final store = InMemoryKeyValueStore();

      final first = await SettingsHarness.pump(tester, store: store);
      await SettingsHarness.scrollTo(tester, find.text('Accent colour'));
      await tester.tap(find.bySemanticsLabel('Teal'));
      await tester.pumpAndSettle();
      expect(first.container.read(accentProvider), AppAccent.teal);

      final second = await SettingsHarness.pump(tester, store: store);

      expect(second.container.read(accentProvider), AppAccent.teal);
    });

    testWidgets('a stored value that is no longer a colour falls back', (
      tester,
    ) async {
      final store = InMemoryKeyValueStore();
      store.setString('settings.accent', 'chartreuse');

      final app = await SettingsHarness.pump(tester, store: store);

      // A renamed or removed accent must not leave the app with no
      // colour at all.
      expect(app.container.read(accentProvider), AppAccent.green);
    });

    testWidgets('a retired accent falls back to the default', (tester) async {
      final store = InMemoryKeyValueStore();
      // Not a nonsense value: 'red' was a real choice somebody could
      // have saved before Rose Pink replaced it. The fallback matters
      // more for a retired colour than for a typo, because a retired
      // one is in real installs.
      store.setString('settings.accent', 'red');

      final app = await SettingsHarness.pump(tester, store: store);

      expect(app.container.read(accentProvider), AppAccent.green);
    });

    testWidgets('the swatches are big enough to hit', (tester) async {
      await SettingsHarness.pump(tester);
      await SettingsHarness.scrollTo(tester, find.text('Accent colour'));

      for (final name in ['Emerald Green', 'Ocean Blue', 'Rose Pink']) {
        final size = tester.getSize(find.bySemanticsLabel(RegExp('^$name')));
        expect(size.width, greaterThanOrEqualTo(44));
        expect(size.height, greaterThanOrEqualTo(44));
      }
    });
  });

  group('the icons on the hub', () {
    /// Every `icon:` on the settings hub, in source order.
    ///
    /// Read from the source rather than the widget tree: the review-only
    /// rows and the sections behind them are built conditionally, and
    /// the property being protected is about what the file says, not
    /// about what one configuration happens to render.
    List<String> hubIcons() {
      final source = File(
        'lib/features/settings/presentation/settings_screen.dart',
      ).readAsStringSync();

      return RegExp(r'icon: (AppIcons\.\w+|Icons\.\w+)')
          .allMatches(source)
          .map((m) => m.group(1)!)
          .toList();
    }

    test('no icon is used twice', () {
      // A settings hub is a column of glyphs, and a repeated one tells
      // somebody scanning it that two unrelated rows are the same kind
      // of thing. Five section headings shared a glyph with the row
      // directly beneath them.
      final icons = hubIcons();
      final counts = <String, int>{};
      for (final icon in icons) {
        counts[icon] = (counts[icon] ?? 0) + 1;
      }

      final repeated = counts.entries.where((e) => e.value > 1).toList();

      expect(icons, isNotEmpty, reason: 'the regex found nothing to check');
      expect(
        repeated.map((e) => '${e.key} x${e.value}').toList(),
        isEmpty,
        reason: 'these icons appear more than once on the hub',
      );
    });

    test('every icon comes from AppIcons', () {
      // `app_icons.dart` exists to stop "add is Icons.add here and
      // Icons.add_circle there". The hub was reaching straight for
      // Icons.logout_rounded.
      expect(
        hubIcons().where((i) => i.startsWith('Icons.')).toList(),
        isEmpty,
        reason: 'name the icon in AppIcons instead of reaching for Icons.*',
      );
    });
  });
}

class _SomethingThrew implements Exception {
  @override
  String toString() => 'PlatformException(unexpected, details, null)';
}

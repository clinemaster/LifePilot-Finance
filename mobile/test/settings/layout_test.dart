import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/account/domain/activity.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Profile & settings, and everything behind it, at every size and text
/// size a phone actually has.
///
/// ## The half of the app no sweep reached
///
/// `test/wallet`, `test/notes`, `test/meetings` and `test/dashboard` have
/// swept three widths × three text scales since Stage 5 (decision D124),
/// and they found four overflows plus risk R38 on their first runs. The
/// settings tree had **two sizes at one text scale** — the `layout` group
/// in `settings_test.dart` — so the two axes that actually cause an
/// overflow were never crossed here.
///
/// That matters more than it sounds. This tree holds the longest
/// sentences in the product: the sign-in explanation, the privacy policy
/// row, the deletion warning, the copy-of-your-data status, and — since
/// Stage 31 — a history whose rows carry an **IPv6 address** beside a
/// date. A row that cannot fit is a row somebody cannot read, and the
/// accessibility text sizes are exactly where that happens.
///
/// Phase 2 Stage 32.
void main() {
  /// A sensible phone, a narrow phone, and a tall narrow one.
  const sizes = <String, Size>{
    'a phone': Size(393, 851),
    'a small phone': Size(320, 568),
    'a narrow tall phone': Size(360, 780),
  };

  /// What Android's font-size setting actually offers.
  const scales = <double>[1.0, 1.3, 2.0];

  /// Every destination in the settings tree, including the two screens
  /// that are the account's rather than the settings module's.
  const routes = <String, String>{
    'the hub': Routes.settings,
    'the profile': Routes.settingsProfile,
    'preferences': Routes.settingsPreferences,
    'speech recognition': Routes.settingsSpeech,
    'security and privacy': Routes.settingsPrivacy,
    'recent activity': Routes.settingsActivity,
    'the subscription': Routes.settingsSubscription,
    'help': Routes.settingsHelp,
  };

  for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
    for (final scale in scales) {
      group('$name at ${scale}x text', () {
        Future<void> check(WidgetTester tester, String route) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          await SettingsHarness.pump(tester, route: route, size: size);

          // An overflow is an exception during layout, which is portable
          // in a way a screenshot is not.
          expect(tester.takeException(), isNull, reason: route);
        }

        for (final (label, route) in routes.entries.map(
          (e) => (e.key, e.value),
        )) {
          testWidgets(label, (tester) => check(tester, route));
        }
      });
    }
  }

  group('in Kiswahili, which runs longer', () {
    for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
      testWidgets('every screen fits $name', (tester) async {
        for (final route in routes.values) {
          await SettingsHarness.pump(
            tester,
            route: route,
            size: size,
            locale: const Locale('sw'),
          );

          expect(tester.takeException(), isNull, reason: '$route in Kiswahili');
        }
      });
    }
  });

  group('the activity list, which is the longest rows in the tree', () {
    // Swept on its own because its rows are the only ones in this tree
    // that carry a figure the server chose: an address. IPv6 is
    // thirty-nine characters, and the sentence beside it is as long as
    // the longest event name in either language.
    for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
      for (final scale in scales) {
        testWidgets('$name at ${scale}x text, with an IPv6 address', (
          tester,
        ) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          await SettingsHarness.pump(
            tester,
            route: Routes.settingsActivity,
            size: size,
            locale: const Locale('sw'),
            history: longestRows(SettingsHarness.now),
          );

          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}

/// The worst rows this screen can be asked to draw.
///
/// The longest event sentence in either language, an **IPv6** address
/// (thirty-nine characters, which is what a phone on a mobile network
/// actually has), and a refusal — so the explanation above the list is
/// drawn too.
List<AccountEvent> longestRows(DateTime now) => [
  AccountEvent(
    event: 'sign_in_refused',
    sourceAddress: '2001:0db8:85a3:0000:0000:8a2e:0370:7334',
    at: now,
  ),
  AccountEvent(
    event: 'note_document_attached',
    targetKind: 'note',
    targetId: '4',
    at: now.subtract(const Duration(hours: 3)),
  ),
  AccountEvent(
    event: 'share_resolved',
    targetKind: 'share',
    targetId: '2',
    sourceAddress: '2001:0db8:85a3:0000:0000:8a2e:0370:7335',
    at: now.subtract(const Duration(days: 2)),
  ),
  AccountEvent(
    event: 'minutes_exported',
    targetKind: 'minutes',
    targetId: '9',
    at: now.subtract(const Duration(days: 40)),
  ),
];

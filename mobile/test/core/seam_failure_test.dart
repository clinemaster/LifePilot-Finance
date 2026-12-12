import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/app_language.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/notifications/domain/device_notifier.dart';
import 'package:material_ui/material_ui.dart';

import '../api/recording_notifier.dart';
import '../l10n/harness.dart';

/// A screen whose device seam throws.
///
/// Phase 2 Stage 46.
///
/// ## The gap
///
/// *Break every read* (Stage 23) made every **repository** read fail on
/// demand, so every list's error state became reachable. Nothing makes a
/// **device seam** fail. The six fakes all succeed, so a screen that
/// asks the tray, the microphone or the player has only ever been drawn
/// with an answer.
///
/// Three screens ask a seam from `initState`, through a
/// `Future.microtask` whose future is **discarded**. So a throw there is
/// an error with no listener, and the caller cannot catch it even in
/// principle — the controller has to.
///
/// ## What that cost
///
/// `NotificationController.refreshBlocker` did not catch, so a tray that
/// could not be reached left the screen's `blocker` at its default:
/// `NotifierBlocker.none`, whose own doc comment reads **"Nothing is
/// wrong."** The screen told the user notifications were fine when the
/// app had failed to ask — and `NotifierBlocker.unknown` did not exist,
/// though `RecorderBlocker.unknown` has since Stage 11.
///
/// ## And why no test noticed
///
/// Whether a late error is reported **depends on how long the test runs
/// after it lands**. A sweep that pumps and asserts immediately ends
/// before the error arrives and passes; one that does a little more work
/// afterwards fails. That is worse than never reporting, because it is
/// flaky by construction — and it is a candidate explanation for R65,
/// the Flutter flake nobody has reproduced.
class ThrowingNotifier extends RecordingNotifier {
  ThrowingNotifier({this.onStatus});

  final void Function()? onStatus;
  int calls = 0;

  @override
  Future<NotifierStatus> status() async {
    calls++;
    onStatus?.call();
    throw StateError('the tray is not there');
  }
}

void main() {
  final en = lookupAppStrings(const Locale('en'));

  testWidgets('the notification settings screen survives a tray that throws', (
    tester,
  ) async {
    final tray = ThrowingNotifier();

    await L10nHarness.pump(
      tester,
      language: AppLanguage.english,
      route: Routes.settingsNotifications,
      notifier: tray,
    );
    // Long enough for a late error to land while somebody is watching,
    // which is the only reliable way to see one.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(tray.calls, greaterThan(0), reason: 'the tray was never asked');
    expect(
      tester.takeException(),
      isNull,
      reason: 'the failure reached the framework instead of the controller',
    );

    // The screen is usable, and says what it does not know.
    expect(find.byType(Scaffold), findsWidgets);
    expect(find.text(en.noticeBlockedUnknown), findsOneWidget);
  });

  testWidgets('and does not claim that nothing is wrong', (tester) async {
    // The defect in one assertion. `none` means *nothing is wrong*, and
    // it was what the screen kept when the question failed.
    final tray = ThrowingNotifier();

    await L10nHarness.pump(
      tester,
      language: AppLanguage.english,
      route: Routes.settingsNotifications,
      notifier: tray,
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(find.text(en.noticeBlockedDenied), findsNothing);
    expect(find.text(en.noticeUnsupported), findsNothing);
    expect(
      find.text(en.noticeBlockedUnknown),
      findsOneWidget,
      reason: 'the only honest sentence when the tray could not be asked',
    );
  });

  testWidgets('a tray that works still says nothing about permission', (
    tester,
  ) async {
    // The property the fix must not break: the note appears when there
    // is something to say and not otherwise.
    await L10nHarness.pump(
      tester,
      language: AppLanguage.english,
      route: Routes.settingsNotifications,
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text(en.noticeBlockedUnknown), findsNothing);
  });

  group('the gate', () {
    test('a controller asked from a discarded future catches its own failure', () {
      // Structural, because the dynamic version is the thing R83 says
      // cannot be relied on: a late error is reported or not depending
      // on timing. So the rule is read from the source instead.
      //
      // Both of these are called from a `Future.microtask` in an
      // `initState` with no `catchError` and no `await`, so neither has
      // a caller that could handle a throw.
      const asked = <String, String>{
        'lib/features/notifications/presentation/providers/notification_providers.dart':
            'refreshBlocker',
        'lib/features/meetings/presentation/providers/recorder.dart': 'check',
      };

      asked.forEach((path, method) {
        final source = File(path).readAsStringSync();
        final at = source.indexOf('Future<void> $method()');
        expect(at, greaterThan(-1), reason: '$method is gone from $path');

        // The body, to the next method at the same indent.
        final rest = source.substring(at);
        final end = rest.indexOf('\n\n  ');
        final body = end == -1 ? rest : rest.substring(0, end);

        expect(
          body.contains('try {') && body.contains('catch'),
          isTrue,
          reason:
              '$method in $path is asked from a discarded future, so a '
              'throw inside it has no listener at all. It has to catch '
              'and record what it could not learn',
        );
      });
    });
  });
}

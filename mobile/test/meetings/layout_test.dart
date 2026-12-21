import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/meetings/data/mock_meetings_repository.dart';

import 'harness.dart';

/// Every screen in Module C, at three sizes and three text scales, in both
/// languages.
///
/// ## Why this instead of screenshots
///
/// Font hinting differs between machines, so a golden PNG rendered here
/// fails on CI for reasons that have nothing to do with the design. What a
/// screenshot catches best — a row that does not fit — is caught portably
/// by rendering and failing on the layout exception, which is what this
/// does. The same arrangement the wallet and the notepad use.
///
/// ## It is part of the acceptance gate
///
/// *Large text does not break the editor.* A transcript segment and a
/// minutes item are the two places in this module where a timestamp, a
/// label and a sentence share a card, and 2.0× text is where that falls
/// over. The transcript row is a `Column` for exactly that reason, and
/// this is what keeps it one.
///
/// ## Both languages, because Kiswahili runs longer
///
/// *"Everyone has been told — start recording"* becomes *"Kila mtu
/// ameambiwa — anza kurekodi"*, and the consent notice is the longest
/// block of prose in the module.
void main() {
  const sizes = <String, Size>{
    'a small phone': Size(320, 568),
    'a phone': Size(393, 851),
    'a narrow tall phone': Size(360, 780),
  };

  const scales = <double>[1.0, 1.3, 2.0];

  /// One meeting with a long name, so no row is short by accident.
  List<HeldRecording> seeded() => [
    meeting(
      id: '1',
      title: 'Bridge project kick-off with the district engineer',
      durationMs: 47 * 60 * 1000,
    ),
  ];

  for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
    for (final scale in scales) {
      group('$name at ${scale}x text', () {
        Future<MeetingsHarness> open(
          WidgetTester tester,
          String route, {
          List<HeldRecording>? seed,
          Locale? locale,
        }) async {
          // The harness applies both, after it has booted past the
          // dashboard — see its own note on why that order matters.
          return MeetingsHarness.pump(
            tester,
            route: route,
            size: size,
            textScale: scale,
            seed: seed ?? seeded(),
            locale: locale,
          );
        }

        /// An overflow is an exception, and a screen that threw one is a
        /// screen with content nobody can see.
        void fits(WidgetTester tester, String what) {
          expect(tester.takeException(), isNull, reason: what);
        }

        /// Scrolls to a row and taps it.
        ///
        /// On a 320-wide phone at 2.0× text almost nothing is above the
        /// fold, so every tap in this file has to find its row first.
        Future<void> reach(WidgetTester tester, String label) async {
          await MeetingsHarness.scrollTo(tester, find.text(label));
          await tester.tap(find.text(label).first);
          await tester.pumpAndSettle();
        }

        testWidgets('the list', (tester) async {
          await open(tester, Routes.recordings);
          fits(tester, 'the list');
        });

        testWidgets('the empty list', (tester) async {
          await open(tester, Routes.recordings, seed: []);
          fits(tester, 'the empty list');
        });

        testWidgets('the recorder', (tester) async {
          await open(tester, Routes.recorder, seed: []);
          fits(tester, 'the recorder');
        });

        testWidgets('the consent notice', (tester) async {
          await open(tester, Routes.recorder, seed: []);
          await reach(tester, 'Start recording');
          fits(tester, 'the consent notice');
        });

        testWidgets('while it is recording', (tester) async {
          await open(tester, Routes.recorder, seed: []);
          await reach(tester, 'Start recording');
          await MeetingsHarness.scrollTo(
            tester,
            find.textContaining('Everyone has been told'),
          );
          await tester.tap(find.textContaining('Everyone has been told').first);
          await tester.pumpAndSettle();
          fits(tester, 'recording');
        });

        // --- Release 2 Phase N ---------------------------------------

        testWidgets('transcribing as it happens', (tester) async {
          await open(tester, Routes.liveTranscription, seed: []);
          fits(tester, 'the live screen');
        });

        testWidgets('its consent notice, which says two things', (
          tester,
        ) async {
          // The densest text in this feature: the ordinary consent
          // notice **plus** the sentence about sending the room's words
          // to a service outside the app. If anything here overflows at
          // 2.0x it is this.
          await open(tester, Routes.liveTranscription, seed: []);
          await reach(tester, 'Start listening');
          fits(tester, 'the live consent notice');
        });

        testWidgets('while it is listening', (tester) async {
          await open(tester, Routes.liveTranscription, seed: []);
          await reach(tester, 'Start listening');
          await MeetingsHarness.scrollTo(
            tester,
            find.textContaining('Everyone has been told'),
          );
          await tester.tap(find.textContaining('Everyone has been told').first);
          // Long enough for the fake to settle several frames, so the
          // transcript being drawn is the thing measured rather than an
          // empty list.
          await tester.pump(const Duration(seconds: 1));
          await tester.pump(const Duration(milliseconds: 300));
          fits(tester, 'listening');
        });

        testWidgets('one meeting', (tester) async {
          await open(tester, Routes.recordingDetail('1'));
          fits(tester, 'one meeting');
        });

        testWidgets('the transcript', (tester) async {
          await open(tester, Routes.recordingDetail('1'));
          await reach(tester, 'Transcribe');
          await reach(tester, 'Read the transcript');
          fits(tester, 'the transcript');
        });

        testWidgets('a segment being corrected', (tester) async {
          // The gate's own case: a timestamp, a label, a field and two
          // buttons in the smallest card in the module.
          await open(tester, Routes.recordingDetail('1'));
          await reach(tester, 'Transcribe');
          await reach(tester, 'Read the transcript');
          await reach(tester, 'Habari za asubuhi, tuanze kikao.');
          fits(tester, 'a segment being corrected');
        });

        testWidgets('the minutes, with their citations', (tester) async {
          await open(tester, Routes.recordingDetail('1'));
          await reach(tester, 'Transcribe');
          await reach(tester, 'Open the minutes');
          await reach(tester, 'Draft the minutes');
          fits(tester, 'the minutes');
        });
      });
    }
  }

  group('in Kiswahili, which runs longer', () {
    for (final (name, size) in sizes.entries.map((e) => (e.key, e.value))) {
      testWidgets('the list and one meeting fit $name', (tester) async {
        for (final route in [
          Routes.recordings,
          Routes.recordingDetail('1'),
        ]) {
          await MeetingsHarness.pump(
            tester,
            route: route,
            size: size,
            locale: const Locale('sw'),
            seed: seeded(),
          );
          expect(tester.takeException(), isNull, reason: '$route at $name');
        }
      });

      testWidgets('and the consent notice fits $name', (tester) async {
        await MeetingsHarness.pump(
          tester,
          route: Routes.recorder,
          size: size,
          locale: const Locale('sw'),
          seed: [],
        );
        await MeetingsHarness.scrollTo(tester, find.text('Anza kurekodi'));
        await tester.tap(find.text('Anza kurekodi').first);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'the notice at $name');
      });
    }
  });
}

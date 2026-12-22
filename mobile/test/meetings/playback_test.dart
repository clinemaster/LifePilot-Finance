import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_player.dart';
import 'package:lifepilot_finance/features/meetings/domain/audio_player.dart';
import 'package:lifepilot_finance/features/meetings/data/mock_meetings_repository.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/playback.dart';

import 'package:lifepilot_finance/features/meetings/presentation/screens/transcript_screen.dart';

import 'harness.dart';

/// Listening to a recording.
///
/// Phase 2 Stage 19, closing risk **R55**. Until now a meeting could be
/// recorded, uploaded, transcribed, corrected word by word and approved
/// without ever being **heard** — what the app offered was the signed URL
/// in a dialogue, to copy into a browser.
///
/// The three that are gates rather than cases:
///
/// - **`nothing is fetched until somebody taps`**. The same instinct that
///   keeps `AudioRecorder.start` to one caller: a screen that began
///   streaming a ninety-minute meeting on open would spend somebody's
///   data for them.
/// - **`an expired link is replaced without the user hearing about it`**.
///   A capability lives five minutes and a meeting runs ninety, so this
///   is the ordinary case rather than the edge one.
/// - **`try again is only offered when it would work`**. Backend Stage
///   18's rule, on this side of the wire: audio the server does not have
///   will not arrive by asking twice.
void main() {
  /// One stored meeting with three lines said in it.
  ///
  /// Spelled out rather than taken from the mock's own seed, because
  /// these tests assert on **times**: a tap on 0:04 has to mean the
  /// second line, and that is only true if this file says where the
  /// lines start.
  List<HeldRecording> seeded() => [
    meeting(
      id: '1',
      title: 'Bridge project kick-off',
      durationMs: 25 * 60 * 1000,
      // Left untranscribed, and transcribed by the test: that is the
      // path a real recording takes, and the mock only holds a
      // transcript once it has been asked for one.
      said: const [
        (0, 3500, 'Habari za asubuhi, tuanze kikao.', 'Speaker 1'),
        (4000, 8500, 'The budget was agreed last week.', 'Speaker 2'),
        (9000, 12000, 'Tutakutana tena mwezi ujao.', 'Speaker 1'),
      ],
    ),
  ];

  /// Scroll a control into view, then tap it.
  ///
  /// Every tap in this file goes through here, because the bar **grows**
  /// when it loads: an unopened player draws no scrubber and an opened
  /// one does, so the control that was at the fold is below it a frame
  /// later. A bare `tap` then silently misses and the assertion fails
  /// three lines further on, which is how twenty minutes go.
  Future<void> press(WidgetTester tester, Finder what) async {
    // The harness owns this: it drags the biggest vertical scrollable
    // both ways and then calls `ensureVisible`, because a lazy list has
    // not **built** a row below the fold and `ensureVisible` alone
    // throws on an element that does not exist. The player bar sits
    // under the audio row, which on a 393-tall phone is exactly there.
    await MeetingsHarness.scrollTo(tester, what);
    await tester.tap(what, warnIfMissed: true);
    await tester.pumpAndSettle();
  }

  /// Walk from a recording to its transcript, which is where the player
  /// and the taggable lines are.
  Future<MeetingsHarness> atTranscript(
    WidgetTester tester, {
    FakeAudioPlayer? player,
  }) async {
    final harness = await MeetingsHarness.pump(
      tester,
      route: Routes.recordingDetail('1'),
      seed: seeded(),
      player: player,
    );
    await press(tester, find.text('Transcribe'));
    await press(tester, find.text('Read the transcript'));
    return harness;
  }

  group('the player bar', () {
    testWidgets('is on a stored recording, before any transcript exists', (
      tester,
    ) async {
      await MeetingsHarness.pump(
        tester,
        route: Routes.recordingDetail('1'),
        seed: seeded(),
      );

      // The question this answers is *did it actually record?*, and it
      // has to be answerable before paying to transcribe.
      await MeetingsHarness.scrollTo(tester, find.byTooltip('Play'));

      final semantics = tester.ensureSemantics();
      expect(find.byTooltip('Play'), findsOneWidget);
      // **The control is reachable by name**, which is the assertion that
      // matters and the reason this bar does not use
      // `AppCard.semanticLabel`: that one wraps the card in
      // `excludeSemantics: true`, so a card holding a play button would
      // be announced as one sentence with no button in it.
      expect(find.bySemanticsLabel('Play'), findsWidgets);
      expect(find.bySemanticsLabel('Listen to the recording'), findsWidgets);
      // And the transcript-only hint is not here, where there are no
      // lines to tap.
      expect(find.text('Tap a line to hear it.'), findsNothing);
      semantics.dispose();
    });

    testWidgets('nothing is fetched until somebody taps', (tester) async {
      final player = FakeAudioPlayer();
      await MeetingsHarness.pump(
        tester,
        route: Routes.recordingDetail('1'),
        seed: seeded(),
        player: player,
      );

      // A gate. Opening a screen is not consent to spend data, and the
      // recorder's rule — audio moves from a tap — reads the same way
      // from the listening side.
      expect(player.loaded, isEmpty);
      expect(player.now.isPlaying, isFalse);
    });

    testWidgets('a tap fetches a link, opens it and plays', (tester) async {
      final player = FakeAudioPlayer();
      await MeetingsHarness.pump(
        tester,
        route: Routes.recordingDetail('1'),
        seed: seeded(),
        player: player,
      );

      await press(tester, find.byTooltip('Play'));

      expect(player.loaded, hasLength(1));
      expect(player.now.isPlaying, isTrue);
      // The button says what it will do next, not what is happening.
      expect(find.byTooltip('Pause'), findsOneWidget);
    });

    testWidgets('and a second tap pauses without fetching again', (
      tester,
    ) async {
      final player = FakeAudioPlayer();
      await MeetingsHarness.pump(
        tester,
        route: Routes.recordingDetail('1'),
        seed: seeded(),
        player: player,
      );

      await press(tester, find.byTooltip('Play'));
      await press(tester, find.byTooltip('Pause'));

      expect(player.now.isPlaying, isFalse);
      expect(player.loaded, hasLength(1), reason: 'the link is still good');
      expect(find.byTooltip('Play'), findsOneWidget);
    });

    testWidgets('played to the end, the next tap starts it again', (
      tester,
    ) async {
      final player = FakeAudioPlayer(durationMs: 4000);
      final harness = await MeetingsHarness.pump(
        tester,
        route: Routes.recordingDetail('1'),
        seed: seeded(),
        player: player,
      );

      await press(tester, find.byTooltip('Play'));
      await player.advance(4000);
      await tester.pumpAndSettle();

      expect(find.byTooltip('Play again'), findsOneWidget);

      await press(tester, find.byTooltip('Play again'));

      // From the beginning. A button that did nothing here would read as
      // a recording that had broken.
      expect(player.now.positionMs, 0);
      expect(player.now.isPlaying, isTrue);
      harness.container.dispose();
    });
  });

  group('the transcript', () {
    testWidgets('tapping a timestamp plays from that moment', (tester) async {
      final player = FakeAudioPlayer();
      await atTranscript(tester, player: player);

      // The second line of the seeded transcript, by its clock.
      final clocks = find.textContaining(':');
      expect(clocks, findsWidgets);

      await press(tester, find.text('0:04'));

      expect(player.loaded, hasLength(1));
      expect(player.now.positionMs, 4000);
      expect(player.now.isPlaying, isTrue);
    });

    testWidgets('and still opens the editor when the row itself is tapped', (
      tester,
    ) async {
      final player = FakeAudioPlayer();
      await atTranscript(tester, player: player);

      await press(tester, find.text('Habari za asubuhi, tuanze kikao.'));

      // The two affordances do not compete: the time plays, the words
      // edit. Nothing was fetched by opening the field.
      //
      // `EditableText` rather than `TextField`: the segment's field is
      // the design system's own, and asserting on the type somebody
      // expects rather than the one on screen is how a passing test
      // starts meaning nothing.
      //
      // **Inside the row**, since Release 2 Phase P put a search field at
      // the top of this screen: *the only editable text here* stopped
      // being true, and the assertion that stopped being true was the one
      // about there being exactly one.
      expect(
        find.descendant(
          of: find.byType(SegmentRow),
          matching: find.byType(EditableText),
        ),
        findsOneWidget,
      );
      expect(find.text('Save'), findsOneWidget);
      expect(player.loaded, isEmpty);
    });

    testWidgets('says that a line can be tapped, because a time does not '
        'look like a button', (tester) async {
      await atTranscript(tester);

      expect(find.text('Tap a line to hear it.'), findsOneWidget);
    });
  });

  group('which segment is being spoken', () {
    test('is the last one that started before now', () {
      // The arithmetic on its own, because it is arithmetic: a list of
      // starts and a position, and an index or -1.
      const starts = [0, 4000, 9000];

      expect(segmentAt(starts, 0), 0);
      expect(segmentAt(starts, 3999), 0);
      expect(segmentAt(starts, 4000), 1, reason: 'the boundary belongs to it');
      expect(segmentAt(starts, 8999), 1);
      expect(segmentAt(starts, 9000), 2);
      // The last segment runs to the end of the audio: nothing says where
      // it stops.
      expect(segmentAt(starts, 90 * 60 * 1000), 2);
    });

    test('is nothing at all before the first one', () {
      expect(segmentAt(const [1000, 2000], 0), -1);
      expect(segmentAt(const [], 5000), -1);
    });
  });

  group('when it cannot play', () {
    testWidgets('an expired link is replaced without the user hearing about '
        'it', (tester) async {
      // A gate. The capability lives five minutes and a meeting runs
      // ninety, so this is the ordinary case.
      final player = FakeAudioPlayer(blocker: PlaybackBlocker.linkExpired);
      await MeetingsHarness.pump(
        tester,
        route: Routes.recordingDetail('1'),
        seed: seeded(),
        player: player,
      );

      await press(tester, find.byTooltip('Play'));

      // Two links fetched, one failure swallowed, and playing.
      expect(player.loaded, hasLength(2));
      expect(player.now.isPlaying, isTrue);
      expect(find.textContaining('ran out'), findsNothing);
    });

    testWidgets('twice is a sentence, and an offer to try again', (
      tester,
    ) async {
      final player = FakeAudioPlayer(
        blocker: PlaybackBlocker.linkExpired,
        failsOnSecondLoad: true,
      );
      await MeetingsHarness.pump(
        tester,
        route: Routes.recordingDetail('1'),
        seed: seeded(),
        player: player,
      );

      await press(tester, find.byTooltip('Play'));

      expect(player.loaded, hasLength(2));
      expect(find.textContaining('ran out'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('audio the server does not have is not worth asking twice '
        'for', (tester) async {
      // A gate, and backend Stage 18's rule on this side of the wire:
      // *try again* is offered only where it would do something.
      final player = FakeAudioPlayer(
        blocker: PlaybackBlocker.notStored,
        failsOnSecondLoad: true,
      );
      await MeetingsHarness.pump(
        tester,
        route: Routes.recordingDetail('1'),
        seed: seeded(),
        player: player,
      );

      await press(tester, find.byTooltip('Play'));

      expect(player.loaded, hasLength(1), reason: 'no retry for this one');
      expect(find.textContaining('no audio'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('a codec this phone cannot open says so', (tester) async {
      final player = FakeAudioPlayer(
        blocker: PlaybackBlocker.unsupported,
        failsOnSecondLoad: true,
      );
      await MeetingsHarness.pump(
        tester,
        route: Routes.recordingDetail('1'),
        seed: seeded(),
        player: player,
      );

      await press(tester, find.byTooltip('Play'));

      expect(find.textContaining('cannot play'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('a connection that dropped is worth another go', (
      tester,
    ) async {
      final player = FakeAudioPlayer(
        blocker: PlaybackBlocker.unreachable,
        failsOnSecondLoad: true,
      );
      await MeetingsHarness.pump(
        tester,
        route: Routes.recordingDetail('1'),
        seed: seeded(),
        player: player,
      );

      await press(tester, find.byTooltip('Play'));

      expect(find.textContaining('could not be reached'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);

      // And taking the offer works, once the fake stops refusing.
      player.blocker = null;
      await press(tester, find.text('Try again'));

      expect(player.now.isPlaying, isTrue);
      expect(find.textContaining('could not be reached'), findsNothing);
    });
  });

  group('in Kiswahili', () {
    testWidgets('the player and its refusals are translated', (tester) async {
      final player = FakeAudioPlayer(
        blocker: PlaybackBlocker.notStored,
        failsOnSecondLoad: true,
      );
      await MeetingsHarness.pump(
        tester,
        route: Routes.recordingDetail('1'),
        seed: seeded(),
        player: player,
        locale: const Locale('sw'),
      );

      await MeetingsHarness.scrollTo(tester, find.byTooltip('Sikiliza'));
      expect(find.byTooltip('Sikiliza'), findsOneWidget);

      await press(tester, find.byTooltip('Sikiliza'));

      expect(find.textContaining('Hakuna sauti'), findsOneWidget);
    });
  });
}

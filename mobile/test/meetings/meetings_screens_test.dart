import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/router/app_router.dart';
import 'package:lifepilot_finance/core/widgets/widgets.dart';
import 'package:lifepilot_finance/core/router/routes.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_recorder.dart';
import 'package:lifepilot_finance/features/meetings/data/mock_meetings_repository.dart';
import 'package:lifepilot_finance/features/meetings/domain/audio_recorder.dart';
import 'package:lifepilot_finance/features/meetings/domain/recording.dart';
import 'package:lifepilot_finance/features/meetings/presentation/widgets/meeting_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lifepilot_finance/features/meetings/presentation/screens/transcript_screen.dart';

import 'harness.dart';

/// The Meeting Recorder, through the screens somebody actually taps.
///
/// The acceptance gates in order: *a recording is visibly in progress at
/// all times*, *a transcript edit persists*, and — from Stage 10, now with
/// a screen in front of it — *every item cites a segment* and *an approved
/// minute appears in Notepad*.

void main() {
  group('the list', () {
    testWidgets('shows what the account has recorded', (tester) async {
      await MeetingsHarness.pump(tester);

      expect(find.text('Bridge project kick-off'), findsOneWidget);
      expect(find.text('NSSF registration call'), findsOneWidget);
    });

    testWidgets('an empty account is asked to record rather than told it is empty', (
      tester,
    ) async {
      await MeetingsHarness.pump(tester, seed: []);

      expect(find.text('No meetings yet'), findsOneWidget);
      expect(find.text('Record a meeting'), findsWidgets);
    });

    testWidgets('a search with no matches says the names are what is searched', (
      tester,
    ) async {
      await MeetingsHarness.pump(tester);

      await tester.enterText(find.byType(TextField).first, 'zzz');
      await tester.pumpAndSettle();

      expect(find.text('No meetings match'), findsOneWidget);
    });

    testWidgets('a failing server shows the error state', (tester) async {
      // The state nothing could reach before a mock could fail.
      await MeetingsHarness.pump(
        tester,
        scenario: MockMeetingsScenario.loadingFails,
      );

      expect(find.byType(ErrorState), findsOneWidget);
    });

    testWidgets('each row says whether it has been transcribed', (
      tester,
    ) async {
      await MeetingsHarness.pump(
        tester,
        seed: [meeting(id: '1', title: 'Board meeting')],
      );

      expect(find.byType(TranscriptionChip), findsOneWidget);
      expect(find.text('Not transcribed'), findsOneWidget);
    });

    testWidgets('and a row opens the meeting', (tester) async {
      await MeetingsHarness.pump(
        tester,
        seed: [meeting(id: '1', title: 'Board meeting')],
      );

      await tester.tap(find.text('Board meeting'));
      await tester.pumpAndSettle();

      expect(find.text('Meeting'), findsWidgets);
      expect(find.text('What was said'), findsOneWidget);
    });
  });

  group('the recorder, and the gate', () {
    testWidgets('says nothing about storage when there is room', (
      tester,
    ) async {
      await MeetingsHarness.pump(tester, route: Routes.recorder);

      // **Risk R64**, and the half that keeps it quiet. A meter on this
      // screen every time would be a figure nobody needs on the way to
      // pressing one button.
      expect(find.textContaining('nearly full'), findsNothing);
      expect(find.textContaining('no space left'), findsNothing);
    });

    testWidgets('and warns before a long meeting when it is nearly full', (
      tester,
    ) async {
      await MeetingsHarness.pump(
        tester,
        route: Routes.recorder,
        storageUsed: 0.85,
      );

      // Four fifths is the wallet's own threshold, so the two screens
      // agree about when *nearly full* starts.
      expect(find.textContaining('nearly full'), findsOneWidget);
    });

    testWidgets('and says a recording cannot be saved when it is full', (
      tester,
    ) async {
      await MeetingsHarness.pump(
        tester,
        route: Routes.recorder,
        storageUsed: 1.0,
      );

      expect(find.textContaining('no space left'), findsOneWidget);
      // The stronger sentence replaces the softer one rather than
      // joining it.
      expect(find.textContaining('nearly full'), findsNothing);
    });

    testWidgets('tapping record shows the consent notice and records nothing', (
      tester,
    ) async {
      final h = await MeetingsHarness.pump(tester, route: Routes.recorder);

      // Release 2 Phase N. Scrolled to first: the recorder form gained a
      // description field, so the button sits below the fold on a test
      // viewport — and a `ListView` builds lazily, which means a widget
      // past the viewport is **absent from the tree** rather than merely
      // off screen (D391). The screen itself is fine; the layout sweep
      // measures it at three widths and three text scales.
      await MeetingsHarness.scrollTo(tester, find.text('Start recording'));
      await tester.tap(find.text('Start recording'));
      await tester.pumpAndSettle();

      expect(find.text('Has everyone been told?'), findsOneWidget);
      // **The microphone has not been opened.**
      expect(h.recorder.startCalls, 0);
      expect(find.byType(RecordingIndicator), findsNothing);
    });

    testWidgets('the notice says what is captured, where it goes, who hears it, and how to delete it', (
      tester,
    ) async {
      // Section 8.6's third requirement, as four sentences.
      await MeetingsHarness.pump(tester, route: Routes.recorder);
      // Release 2 Phase N. Scrolled to first: the recorder form gained a
      // description field, so the button sits below the fold on a test
      // viewport — and a `ListView` builds lazily, which means a widget
      // past the viewport is **absent from the tree** rather than merely
      // off screen (D391). The screen itself is fine; the layout sweep
      // measures it at three widths and three text scales.
      await MeetingsHarness.scrollTo(tester, find.text('Start recording'));
      await tester.tap(find.text('Start recording'));
      await tester.pumpAndSettle();

      expect(find.textContaining('recorded as audio'), findsOneWidget);
      expect(find.textContaining('uploaded to your LifePilot'), findsOneWidget);
      expect(find.textContaining('Only you can hear it'), findsOneWidget);
      expect(find.textContaining('delete it at any time'), findsOneWidget);
    });

    testWidgets('confirming starts it, and the indicator appears', (
      tester,
    ) async {
      final h = await MeetingsHarness.pump(tester, route: Routes.recorder);

      // Release 2 Phase N. Scrolled to first: the recorder form gained a
      // description field, so the button sits below the fold on a test
      // viewport — and a `ListView` builds lazily, which means a widget
      // past the viewport is **absent from the tree** rather than merely
      // off screen (D391). The screen itself is fine; the layout sweep
      // measures it at three widths and three text scales.
      await MeetingsHarness.scrollTo(tester, find.text('Start recording'));
      await tester.tap(find.text('Start recording'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Everyone has been told'));
      await tester.pumpAndSettle();

      expect(h.recorder.startCalls, 1);
      expect(find.byType(RecordingIndicator), findsOneWidget);
      expect(find.text('Recording'), findsWidgets);
    });

    testWidgets('backing out of the notice records nothing', (tester) async {
      final h = await MeetingsHarness.pump(tester, route: Routes.recorder);

      // Release 2 Phase N. Scrolled to first: the recorder form gained a
      // description field, so the button sits below the fold on a test
      // viewport — and a `ListView` builds lazily, which means a widget
      // past the viewport is **absent from the tree** rather than merely
      // off screen (D391). The screen itself is fine; the layout sweep
      // measures it at three widths and three text scales.
      await MeetingsHarness.scrollTo(tester, find.text('Start recording'));
      await tester.tap(find.text('Start recording'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(h.recorder.startCalls, 0);
      // Scrolled to before asserting, for the same reason as the tap: the
      // screen is back at the top of a form that is now taller than the
      // viewport, so the button is built nowhere until the list is
      // scrolled to it.
      await MeetingsHarness.scrollTo(tester, find.text('Start recording'));
      expect(find.text('Start recording'), findsOneWidget);
    });

    testWidgets('a paused recording still shows the indicator', (
      tester,
    ) async {
      // The gate's hardest case: a paused recorder is still a recorder in
      // the room.
      await MeetingsHarness.pump(tester, route: Routes.recorder);
      // Release 2 Phase N. Scrolled to first: the recorder form gained a
      // description field, so the button sits below the fold on a test
      // viewport — and a `ListView` builds lazily, which means a widget
      // past the viewport is **absent from the tree** rather than merely
      // off screen (D391). The screen itself is fine; the layout sweep
      // measures it at three widths and three text scales.
      await MeetingsHarness.scrollTo(tester, find.text('Start recording'));
      await tester.tap(find.text('Start recording'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Everyone has been told'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pause'));
      await tester.pumpAndSettle();

      expect(find.byType(RecordingIndicator), findsOneWidget);
      expect(find.text('Paused'), findsWidgets);
      expect(find.text('Resume'), findsOneWidget);
    });

    testWidgets('the indicator follows the recording onto the list screen', (
      tester,
    ) async {
      // Which is what *at all times* means: leaving the recorder does not
      // hide that the phone is listening.
      final h = await MeetingsHarness.pump(tester, route: Routes.recorder);
      // Release 2 Phase N. Scrolled to first: the recorder form gained a
      // description field, so the button sits below the fold on a test
      // viewport — and a `ListView` builds lazily, which means a widget
      // past the viewport is **absent from the tree** rather than merely
      // off screen (D391). The screen itself is fine; the layout sweep
      // measures it at three widths and three text scales.
      await MeetingsHarness.scrollTo(tester, find.text('Start recording'));
      await tester.tap(find.text('Start recording'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Everyone has been told'));
      await tester.pumpAndSettle();

      h.container.read(routerProvider).go(Routes.recordings);
      await tester.pumpAndSettle();

      expect(find.byType(RecordingIndicator), findsWidgets);
    });

    testWidgets('a blocked microphone explains itself and offers Settings', (
      tester,
    ) async {
      await MeetingsHarness.pump(
        tester,
        route: Routes.recorder,
        recorder: FakeAudioRecorder(
          blocker: RecorderBlocker.permissionPermanentlyDenied,
        ),
      );

      expect(find.byType(MicrophoneBlockedNote), findsOneWidget);
      expect(find.text('Open Settings'), findsOneWidget);
    });

    testWidgets('and the record button is disabled while it is blocked', (
      tester,
    ) async {
      await MeetingsHarness.pump(
        tester,
        route: Routes.recorder,
        recorder: FakeAudioRecorder(blocker: RecorderBlocker.noMicrophone),
      );

      // Below the fold since the description field was added, and a
      // lazy list builds nothing it cannot see — so the widget has to be
      // scrolled to before it can be read, not merely found.
      await MeetingsHarness.scrollTo(
        tester,
        find.widgetWithText(AppButton, 'Start recording'),
      );

      final button = tester.widget<AppButton>(
        find.widgetWithText(AppButton, 'Start recording'),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('the language is asked before recording, with both offered', (
      tester,
    ) async {
      await MeetingsHarness.pump(tester, route: Routes.recorder);

      expect(find.text('Which language?'), findsOneWidget);
      expect(find.text('Both'), findsOneWidget);
      expect(find.text('Kiswahili'), findsOneWidget);
    });

    testWidgets('stopping saves it and opens what it made', (tester) async {
      final h = await MeetingsHarness.pump(tester, route: Routes.recorder);
      // Release 2 Phase N. Scrolled to first: the recorder form gained a
      // description field, so the button sits below the fold on a test
      // viewport — and a `ListView` builds lazily, which means a widget
      // past the viewport is **absent from the tree** rather than merely
      // off screen (D391). The screen itself is fine; the layout sweep
      // measures it at three widths and three text scales.
      await MeetingsHarness.scrollTo(tester, find.text('Start recording'));
      await tester.tap(find.text('Start recording'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Everyone has been told'));
      await tester.pumpAndSettle();

      // Let the clock tick. A capture the elapsed clock reports as zero is
      // deliberately thrown away — see `stopAndSave` — so a test that
      // stopped in the same frame would be testing that instead.
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.text('Stop and save'));
      await tester.pumpAndSettle();

      expect(h.meetings.asked.any((one) => one.startsWith('confirm:')), isTrue);
      // Landed on the new meeting.
      expect(find.text('What was said'), findsOneWidget);
    });
  });

  group('one meeting', () {
    testWidgets('shows the consent stamp, because it is the owner`s evidence', (
      tester,
    ) async {
      await MeetingsHarness.pump(
        tester,
        seed: [meeting(id: '1')],
        route: Routes.recordingDetail('1'),
      );

      await MeetingsHarness.scrollTo(
        tester,
        find.textContaining('You confirmed everyone was told'),
      );
      expect(find.textContaining('You confirmed everyone was told'), findsOneWidget);
    });

    testWidgets('offers to transcribe when there is audio and no transcript', (
      tester,
    ) async {
      await MeetingsHarness.pump(
        tester,
        seed: [meeting(id: '1')],
        route: Routes.recordingDetail('1'),
      );

      expect(find.text('Transcribe'), findsOneWidget);
    });

    testWidgets('and does not offer it when nothing was said', (tester) async {
      // Asking again would spend the allowance on the same answer.
      await MeetingsHarness.pump(
        tester,
        seed: [meeting(id: '1', state: TranscriptionState.unsupported)],
        route: Routes.recordingDetail('1'),
      );

      await MeetingsHarness.scrollTo(tester, find.text('No speech found'));
      expect(find.text('Transcribe'), findsNothing);
      expect(find.text('No speech found'), findsWidgets);
    });

    testWidgets('transcribing leads to a readable transcript', (tester) async {
      final h = await MeetingsHarness.pump(
        tester,
        seed: [meeting(id: '1')],
        route: Routes.recordingDetail('1'),
      );

      await tester.tap(find.text('Transcribe'));
      await tester.pumpAndSettle();

      expect(h.meetings.asked, contains('transcribe:1'));
      await MeetingsHarness.scrollTo(tester, find.text('Read the transcript'));
      expect(find.text('Read the transcript'), findsOneWidget);
    });

    testWidgets('minutes are not offered before a transcript exists', (
      tester,
    ) async {
      await MeetingsHarness.pump(
        tester,
        seed: [meeting(id: '1')],
        route: Routes.recordingDetail('1'),
      );

      await MeetingsHarness.scrollTo(tester, find.text('What was decided'));

      expect(find.textContaining('Transcribe the recording first'), findsOneWidget);
      expect(find.text('Open the minutes'), findsNothing);
    });
  });

  /// The field inside the line being corrected.
  ///
  /// **Not `find.byType(TextField).first`**, which it was until Release 2
  /// Phase P put a search field above the list: these tests then typed a
  /// correction into the search box, narrowed the transcript to nothing,
  /// and tapped *Save* over an empty list. The failure was four tests
  /// away from the change that caused it.
  final segmentField = find.descendant(
    of: find.byType(SegmentRow),
    matching: find.byType(TextField),
  );

  group('the transcript', () {
    Future<MeetingsHarness> transcribed(WidgetTester tester) async {
      final h = await MeetingsHarness.pump(
        tester,
        seed: [meeting(id: '1')],
        route: Routes.recordingDetail('1'),
      );
      await tester.tap(find.text('Transcribe'));
      await tester.pumpAndSettle();
      await MeetingsHarness.scrollTo(tester, find.text('Read the transcript'));
      await tester.tap(find.text('Read the transcript'));
      await tester.pumpAndSettle();
      return h;
    }

    testWidgets('shows every part with its time', (tester) async {
      await transcribed(tester);

      expect(find.text('Habari za asubuhi, tuanze kikao.'), findsOneWidget);
      expect(find.text('0:00'), findsOneWidget);
      expect(find.text('0:04'), findsOneWidget);
    });

    testWidgets('and says how many parts there are, in which language', (
      tester,
    ) async {
      await transcribed(tester);

      expect(find.textContaining('5 parts'), findsOneWidget);
    });

    testWidgets('an edit persists — the gate', (tester) async {
      final h = await transcribed(tester);

      await tester.tap(find.text('Habari za asubuhi, tuanze kikao.'));
      await tester.pumpAndSettle();
      await tester.enterText(
        segmentField,
        'Habari za asubuhi wote.',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      // On screen...
      expect(find.text('Habari za asubuhi wote.'), findsOneWidget);
      // ...and stored, which is what *persists* means.
      final page = await h.meetings.transcript('1');
      expect(page.segments.first.text, 'Habari za asubuhi wote.');
      expect(page.segments.first.isEdited, isTrue);
    });

    testWidgets('and says which parts a person has touched', (tester) async {
      await transcribed(tester);

      await tester.tap(find.text('Habari za asubuhi, tuanze kikao.'));
      await tester.pumpAndSettle();
      await tester.enterText(segmentField, 'Corrected.');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('edited'), findsOneWidget);
    });

    testWidgets('an empty correction is refused and the field stays open', (
      tester,
    ) async {
      await transcribed(tester);

      await tester.tap(find.text('Habari za asubuhi, tuanze kikao.'));
      await tester.pumpAndSettle();
      await tester.enterText(segmentField, '   ');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      // Still editing, because dismissing it would look like a save.
      expect(find.text('Save'), findsOneWidget);
      expect(find.textContaining('cannot be left empty'), findsOneWidget);
    });

    testWidgets('cancelling leaves the words alone', (tester) async {
      await transcribed(tester);

      await tester.tap(find.text('Habari za asubuhi, tuanze kikao.'));
      await tester.pumpAndSettle();
      await tester.enterText(segmentField, 'Not this.');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Habari za asubuhi, tuanze kikao.'), findsOneWidget);
      expect(find.text('Not this.'), findsNothing);
    });

    testWidgets('a recording with no speech says so and offers nothing', (
      tester,
    ) async {
      await MeetingsHarness.pump(
        tester,
        seed: [meeting(id: '1', state: TranscriptionState.unsupported)],
        route: Routes.transcript('1'),
      );

      expect(find.text('No transcript'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    });
  });

  group('the minutes', () {
    Future<MeetingsHarness> drafted(WidgetTester tester) async {
      final h = await MeetingsHarness.pump(
        tester,
        seed: [meeting(id: '1')],
        route: Routes.recordingDetail('1'),
      );
      await tester.tap(find.text('Transcribe'));
      await tester.pumpAndSettle();
      await MeetingsHarness.scrollTo(tester, find.text('Open the minutes'));
      await tester.tap(find.text('Open the minutes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Draft the minutes'));
      await tester.pumpAndSettle();
      return h;
    }

    testWidgets('the empty state says what the title did not', (tester) async {
      // Found by running the app: the heading read *No minutes yet* and
      // the sentence under it read *No minutes yet*. Two defects behind
      // one symptom — the screen preferred the refusal's own sentence,
      // and the **mock** was throwing the screen's title as that
      // sentence, which the server never did.
      //
      // The rule this pins is the general one: an empty state's message
      // has to add something its title did not. Asserting the two are
      // different is what survives somebody rewording either.
      final h = await MeetingsHarness.pump(
        tester,
        seed: [meeting(id: '1')],
        route: Routes.recordingDetail('1'),
      );
      await tester.tap(find.text('Transcribe'));
      await tester.pumpAndSettle();
      await MeetingsHarness.scrollTo(tester, find.text('Open the minutes'));
      await tester.tap(find.text('Open the minutes'));
      await tester.pumpAndSettle();

      expect(find.text('No minutes yet'), findsOneWidget);
      // What the button will do, which is what somebody who can draft
      // needs to know.
      expect(
        find.textContaining('pick out the decisions'),
        findsOneWidget,
        reason: 'the message repeats the title instead of adding to it',
      );
      expect(find.text('Draft the minutes'), findsOneWidget);

      h.container.dispose();
    });

    testWidgets('shows one of each kind under its own heading', (tester) async {
      await drafted(tester);

      expect(find.text('Decisions'), findsOneWidget);
      await MeetingsHarness.scrollTo(tester, find.text('Open questions'));
      expect(find.text('Action items'), findsOneWidget);
      expect(find.text('Open questions'), findsOneWidget);
    });

    testWidgets('every item shows the sentence it came from — the gate', (
      tester,
    ) async {
      await drafted(tester);

      // Every item that is built carries its citation. **Asserted per
      // section rather than all at once**, which is a correction Release
      // 2 Phase Q forced: the cards grew a review row and a priority row,
      // so scrolling to the last heading now *unbuilds* the first items —
      // a lazy `ListView` drops what has gone off the top, and the old
      // `findsNWidgets(3)` was counting a tree that no longer holds them
      // all at once. D391's lesson from the other direction.
      //
      // Checking at each heading is also the stronger statement: it says
      // *every section's items cite something*, where a total only said
      // *three citations exist somewhere*.
      for (final heading in const [
        'Decisions',
        'Action items',
        'Open questions',
      ]) {
        await MeetingsHarness.scrollTo(tester, find.text(heading));
        expect(
          find.byType(CitationLine),
          findsWidgets,
          reason: 'no citation is on screen under $heading',
        );
      }
    });

    testWidgets('and the citation carries its timestamp', (tester) async {
      await drafted(tester);

      // No scrolling: these are the first items, and scrolling to the
      // bottom is what takes them out of the tree.
      expect(find.text('0:04'), findsWidgets);
    });

    testWidgets('says plainly that a machine drafted it', (tester) async {
      await drafted(tester);

      expect(find.text('A draft'), findsOneWidget);
      expect(find.textContaining('LifePilot picked these out'), findsOneWidget);
    });

    testWidgets('an action shows who the meeting gave it to', (tester) async {
      await drafted(tester);

      await MeetingsHarness.scrollTo(tester, find.text('Action items'));
      expect(find.textContaining('Juma'), findsWidgets);
    });

    testWidgets('the summary starts empty and can be written', (tester) async {
      final h = await drafted(tester);

      await tester.enterText(find.byType(TextField).first, 'We chose Ubungo.');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final minutes = await h.meetings.minutes('1');
      expect(minutes.body, 'We chose Ubungo.');
    });

    testWidgets('an action can be marked done', (tester) async {
      final h = await drafted(tester);

      await MeetingsHarness.scrollTo(tester, find.text('Action items'));
      await tester.tap(find.text('Done').first);
      await tester.pumpAndSettle();

      final minutes = await h.meetings.minutes('1');
      expect(minutes.counts.openActions, 0);
    });

    testWidgets('approving makes a note and says so', (tester) async {
      final h = await drafted(tester);

      await MeetingsHarness.scrollTo(tester, find.text('Approve'));
      await tester.tap(find.text('Approve').last);
      await tester.pumpAndSettle();
      // The confirmation, which says what approval does.
      await tester.tap(find.text('Approve').last);
      await tester.pumpAndSettle();

      final minutes = await h.meetings.minutes('1');
      expect(minutes.isApproved, isTrue);
      expect(minutes.noteId, isNotEmpty);
    });

    testWidgets('and an approved set offers the note rather than an edit', (
      tester,
    ) async {
      await drafted(tester);

      await MeetingsHarness.scrollTo(tester, find.text('Approve'));
      await tester.tap(find.text('Approve').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approve').last);
      await tester.pumpAndSettle();

      await MeetingsHarness.scrollTo(tester, find.text('Open in Notes'));
      expect(find.text('Open in Notes'), findsOneWidget);
      expect(find.widgetWithText(AppButton, 'Approve'), findsNothing);
    });

    testWidgets('a meeting with nothing to draft says so and offers nothing', (
      tester,
    ) async {
      await MeetingsHarness.pump(
        tester,
        seed: [
          meeting(
            id: '1',
            said: const [(0, 3000, 'Nice weather today.', '')],
          ),
        ],
        route: Routes.recordingDetail('1'),
      );
      await tester.tap(find.text('Transcribe'));
      await tester.pumpAndSettle();
      await MeetingsHarness.scrollTo(tester, find.text('Open the minutes'));
      await tester.tap(find.text('Open the minutes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Draft the minutes'));
      await tester.pumpAndSettle();

      expect(find.textContaining('reads as a decision'), findsWidgets);
      expect(find.text('Draft the minutes'), findsNothing);
    });
  });

  group('in Kiswahili', () {
    testWidgets('the whole list is translated', (tester) async {
      await MeetingsHarness.pump(tester, locale: const Locale('sw'));

      expect(find.text('Mikutano'), findsWidgets);
      expect(find.text('Rekodi mkutano'), findsWidgets);
      expect(find.text('Meetings'), findsNothing);
    });

    testWidgets('and so is the consent notice', (tester) async {
      await MeetingsHarness.pump(
        tester,
        route: Routes.recorder,
        locale: const Locale('sw'),
      );

      await MeetingsHarness.scrollTo(tester, find.text('Anza kurekodi'));
      await tester.tap(find.text('Anza kurekodi'));
      await tester.pumpAndSettle();

      expect(find.text('Kila mtu ameambiwa?'), findsOneWidget);
      expect(find.textContaining('Has everyone'), findsNothing);
    });

    testWidgets('and what was said is not translated', (tester) async {
      await MeetingsHarness.pump(
        tester,
        seed: [meeting(id: '1', title: 'Board meeting')],
        locale: const Locale('sw'),
      );

      // A meeting's own name is the user's words.
      expect(find.text('Board meeting'), findsOneWidget);
    });
  });

  group('the Organize hub', () {
    testWidgets('has a third row, which opens the meetings', (tester) async {
      await MeetingsHarness.pump(tester, route: Routes.organize);

      expect(find.text('Meetings'), findsOneWidget);

      await tester.tap(find.text('Meetings'));
      await tester.pumpAndSettle();

      expect(find.text('Record a meeting'), findsWidgets);
    });
  });
}

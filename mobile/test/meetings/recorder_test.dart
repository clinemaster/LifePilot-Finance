import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_recorder.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_vault.dart';
import 'package:lifepilot_finance/features/meetings/data/mock_meetings_repository.dart';
import 'package:lifepilot_finance/features/meetings/domain/audio_recorder.dart';
import 'package:lifepilot_finance/features/meetings/domain/language_hint.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/meetings_providers.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/meeting_uploads.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/recorder.dart';

/// Capturing a meeting: the consent gate, the indicator, and the upload.
///
/// ## What this file is really protecting
///
/// *A recording is visibly in progress at all times* — the acceptance
/// gate. The indicator is drawn from `CaptureState.isLive` and from
/// nothing else, so the property to test is that **no state exists in
/// which the platform is recording and `isLive` is false**, and that
/// nothing reaches `start` except the one path that asked for consent.
///
/// Everything here runs against `FakeAudioRecorder`, which is the only way
/// to produce a refused permission, a capture of nothing, or a platform
/// that fails on stop.

final AppStrings en = lookupAppStrings(const Locale('en'));
final DateTime now = DateTime(2026, 12, 9, 11, 30);

({
  ProviderContainer container,
  FakeAudioRecorder phone,
  MockMeetingsRepository meetings,
  FakeAudioVault vault,
})
harness({
  RecorderBlocker? blocker,
  bool capturesNothing = false,
  bool failsOnStop = false,
  MockMeetingsScenario scenario = MockMeetingsScenario.normal,
  // Release 2 Phase P. A device that cannot keep the bytes at all, which
  // is the one path where this controller still uploads them itself.
  bool vaultRefuses = false,
}) {
  final phone = FakeAudioRecorder(
    blocker: blocker,
    capturesNothing: capturesNothing,
    failsOnStop: failsOnStop,
  );
  final meetings = MockMeetingsRepository(
    now: () => now,
    strings: en,
    delay: Duration.zero,
    scenario: scenario,
    recordings: [],
  );

  final vault = FakeAudioVault(refuses: vaultRefuses);

  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(() => now),
      audioRecorderProvider.overrideWithValue(phone),
      meetingsRepositoryProvider.overrideWithValue(meetings),
      audioVaultProvider.overrideWithValue(vault),
    ],
  );
  addTearDown(container.dispose);

  return (
    container: container,
    phone: phone,
    meetings: meetings,
    vault: vault,
  );
}

RecorderController controllerOf(ProviderContainer container) =>
    container.read(recorderProvider.notifier);

CaptureProgress stateOf(ProviderContainer container) =>
    container.read(recorderProvider);

void main() {
  group('nothing records without consent', () {
    test('tapping record only asks', () async {
      final h = harness();

      controllerOf(h.container).askForConsent();

      expect(stateOf(h.container).state, CaptureState.askingConsent);
      // **The point.** The microphone has not been touched.
      expect(h.phone.startCalls, 0);
      expect(h.phone.prepareCalls, 0);
      expect(stateOf(h.container).isLive, isFalse);
    });

    test('and the indicator is not showing while the notice is', () async {
      final h = harness();

      controllerOf(h.container).askForConsent();

      expect(stateOf(h.container).isLive, isFalse);
    });

    test('backing out of the notice leaves no trace', () async {
      final h = harness();
      final controller = controllerOf(h.container);

      controller.askForConsent();
      controller.consentDeclined();

      expect(stateOf(h.container).state, CaptureState.idle);
      expect(h.phone.startCalls, 0);
      expect(h.phone.asked, isNot(contains('start')));
    });

    test('confirming is the only thing that opens the microphone', () async {
      final h = harness();
      final controller = controllerOf(h.container);

      controller.askForConsent();
      await controller.consentGiven(hint: LanguageHint.mixed);

      expect(h.phone.startCalls, 1);
      expect(stateOf(h.container).state, CaptureState.recording);
    });

    test('and confirming without having asked does nothing', () async {
      // Guards the one way this could be routed around: a caller that
      // reached `consentGiven` without the notice ever being on screen.
      final h = harness();

      await controllerOf(h.container).consentGiven(hint: LanguageHint.mixed);

      expect(h.phone.startCalls, 0);
      expect(stateOf(h.container).state, CaptureState.idle);
    });

    test('permission is asked for at the moment of confirming', () async {
      final h = harness();
      final controller = controllerOf(h.container);

      controller.askForConsent();
      expect(h.phone.prepareCalls, 0);

      await controller.consentGiven(hint: LanguageHint.mixed);
      expect(h.phone.prepareCalls, 1);
    });

    test('and checking the microphone never prompts', () async {
      // Safe to call when a screen opens, which is the point: a dialogue
      // raised by opening a screen is how people learn to tap Deny.
      final h = harness();

      await controllerOf(h.container).check();

      expect(h.phone.statusCalls, 1);
      expect(h.phone.prepareCalls, 0);
    });
  });

  group('a refused microphone', () {
    test('is reported rather than recorded around', () async {
      final h = harness(blocker: RecorderBlocker.permissionDenied);
      final controller = controllerOf(h.container);

      controller.askForConsent();
      await controller.consentGiven(hint: LanguageHint.mixed);

      final state = stateOf(h.container);
      expect(state.state, CaptureState.idle);
      expect(state.blocker, RecorderBlocker.permissionDenied);
      expect(state.isLive, isFalse);
    });

    test('a permanent refusal is a different blocker, for a different offer',
        () async {
      final h = harness(
        blocker: RecorderBlocker.permissionPermanentlyDenied,
      );

      await controllerOf(h.container).check();

      expect(
        stateOf(h.container).blocker,
        RecorderBlocker.permissionPermanentlyDenied,
      );
    });

    test('and a working microphone clears it', () async {
      final h = harness(blocker: RecorderBlocker.permissionDenied);
      await controllerOf(h.container).check();
      expect(stateOf(h.container).blocker, isNotNull);

      h.phone.blocker = null;
      await controllerOf(h.container).check();

      expect(stateOf(h.container).blocker, isNull);
    });
  });

  group('while it is recording', () {
    Future<ProviderContainer> recording(
      ({
        ProviderContainer container,
        FakeAudioRecorder phone,
        MockMeetingsRepository meetings,
        FakeAudioVault vault,
      })
      h,
    ) async {
      final controller = controllerOf(h.container);
      controller.askForConsent();
      await controller.consentGiven(hint: LanguageHint.mixed, title: 'Board');
      return h.container;
    }

    test('the state says live and the clock starts at zero', () async {
      final h = harness();
      await recording(h);

      final state = stateOf(h.container);
      expect(state.isLive, isTrue);
      expect(state.elapsedMs, 0);
      expect(state.title, 'Board');
      expect(state.hint, LanguageHint.mixed);
    });

    test('the clock moves', () async {
      final h = harness();
      await recording(h);

      // Driven rather than waited for: the controller's timer is a real
      // `Timer.periodic`, and a test that slept a second per tick would
      // be a slow test for no benefit.
      await Future<void>.delayed(RecorderController.tick * 2 + const Duration(milliseconds: 100));

      expect(stateOf(h.container).elapsedMs, greaterThanOrEqualTo(1000));
    });

    test('pausing keeps the recording live and stops the clock', () async {
      final h = harness();
      await recording(h);
      await Future<void>.delayed(RecorderController.tick + const Duration(milliseconds: 100));

      final before = stateOf(h.container).elapsedMs;
      await controllerOf(h.container).pause();

      // **Still live.** A paused recorder is a recorder in the room, and
      // the indicator stays on screen.
      expect(stateOf(h.container).state, CaptureState.paused);
      expect(stateOf(h.container).isLive, isTrue);
      expect(h.phone.isPaused, isTrue);

      await Future<void>.delayed(RecorderController.tick * 2);
      expect(stateOf(h.container).elapsedMs, before);
    });

    test('and resuming starts it again from where it was', () async {
      final h = harness();
      await recording(h);
      await controllerOf(h.container).pause();
      final held = stateOf(h.container).elapsedMs;

      await controllerOf(h.container).resume();

      expect(stateOf(h.container).state, CaptureState.recording);
      expect(stateOf(h.container).elapsedMs, held);
      expect(h.phone.isPaused, isFalse);
      // One file, not parts: the platform was paused and resumed, never
      // stopped and restarted. Decision D71.
      expect(h.phone.asked, isNot(contains('stop')));
      expect(h.phone.startCalls, 1);
    });

    test('pausing twice is not two pauses', () async {
      final h = harness();
      await recording(h);

      await controllerOf(h.container).pause();
      await controllerOf(h.container).pause();

      expect(h.phone.asked.where((one) => one == 'pause').length, 1);
    });

    test('a second record tap while live does nothing', () async {
      final h = harness();
      await recording(h);

      controllerOf(h.container).askForConsent();

      expect(stateOf(h.container).state, CaptureState.recording);
      expect(h.phone.startCalls, 1);
    });
  });

  group('stopping', () {
    Future<void> record(
      ({
        ProviderContainer container,
        FakeAudioRecorder phone,
        MockMeetingsRepository meetings,
        FakeAudioVault vault,
      })
      h,
    ) async {
      final controller = controllerOf(h.container);
      controller.askForConsent();
      await controller.consentGiven(hint: LanguageHint.swahili, title: 'Board');
      await Future<void>.delayed(
        RecorderController.tick + const Duration(milliseconds: 100),
      );
    }

    test('registers the recording, uploads it, and confirms', () async {
      final h = harness();
      await record(h);

      await controllerOf(h.container).stopAndSave();

      expect(h.meetings.asked.any((one) => one.startsWith('register:')), isTrue);
      expect(h.meetings.asked.any((one) => one.startsWith('upload:')), isTrue);
      expect(h.meetings.asked.any((one) => one.startsWith('confirm:')), isTrue);
    });

    test('and the recording it made is in the list, with its consent stamp',
        () async {
      final h = harness();
      await record(h);

      await controllerOf(h.container).stopAndSave();

      final page = await h.meetings.recordings();
      expect(page.count, 1);
      expect(page.recordings.single.title, 'Board');
      expect(page.recordings.single.languageHint, LanguageHint.swahili);
      expect(page.recordings.single.isStored, isTrue);
      expect(page.recordings.single.consentAcknowledgedAt, now);
    });

    test('the elapsed clock is the duration that was sent', () async {
      // The one figure the app produces, and legitimately: the server has
      // no decoder and the phone is the only thing that knows.
      final h = harness();
      await record(h);
      final elapsed = stateOf(h.container).elapsedMs;

      await controllerOf(h.container).stopAndSave();

      final page = await h.meetings.recordings();
      expect(page.recordings.single.durationMs, elapsed);
      expect(elapsed, greaterThan(0));
    });

    test('a recorder that reports its own duration is believed instead',
        () async {
      final h = harness();
      h.phone.durationMs = 90_000;
      await record(h);

      await controllerOf(h.container).stopAndSave();

      final page = await h.meetings.recordings();
      expect(page.recordings.single.durationMs, 90_000);
    });

    test('the state ends idle with the new recording named', () async {
      final h = harness();
      await record(h);

      await controllerOf(h.container).stopAndSave();

      final state = stateOf(h.container);
      expect(state.state, CaptureState.idle);
      expect(state.isLive, isFalse);
      expect(state.savedRecordingId, isNotNull);
      expect(state.elapsedMs, 0);
    });

    test('record and stop in the same instant leaves nothing', () async {
      final h = harness(capturesNothing: true);
      final controller = controllerOf(h.container);

      controller.askForConsent();
      await controller.consentGiven(hint: LanguageHint.mixed);
      await controller.stopAndSave();

      expect(stateOf(h.container).state, CaptureState.idle);
      expect(stateOf(h.container).savedRecordingId, isNull);
      expect((await h.meetings.recordings()).count, 0);
      // And no error: somebody who changed their mind should not meet one.
      expect(stateOf(h.container).error, isNull);
      // **But it says so** (Stage 22, risk R57). Until now the screen
      // went back to its starting state with no row, no error and no
      // word, which reads as a tap that did not register — on a screen
      // whose whole job is capturing something.
      expect(stateOf(h.container).capturedNothing, isTrue);
    });

    test('and a capture that held something does not claim otherwise', () async {
      final h = harness();
      await record(h);
      await controllerOf(h.container).stopAndSave();

      // The flag is the one thing the screen turns into a sentence, so a
      // true one here would tell somebody their meeting was thrown away
      // while the row was being written.
      expect(stateOf(h.container).capturedNothing, isFalse);
      expect(stateOf(h.container).savedRecordingId, isNotNull);
    });

    test('a platform that loses the recording says so and stops', () async {
      final h = harness(failsOnStop: true);
      await record(h);

      await controllerOf(h.container).stopAndSave();

      expect(stateOf(h.container).isLive, isFalse);
      expect(stateOf(h.container).blocker, RecorderBlocker.unavailable);
      expect((await h.meetings.recordings()).count, 0);
    });
  });

  group('when the upload fails', () {
    /// Release 2 Phase P rewrote this group, because the contract changed.
    ///
    /// It used to be: an upload that fails leaves `CaptureState.failed`
    /// with the bytes in memory, and *try again* and *discard* are the two
    /// honest offers. §7 made that unacceptable — a killed process then
    /// loses the meeting — so a finished capture is handed to the upload
    /// queue, which seals it before the first request.
    ///
    /// What the recorder reports now is **kept**: nothing failed from the
    /// owner's point of view, there is nothing to retry here, and there is
    /// no row to open yet. The failure, its attempt count and the two
    /// offers live with the queue, which is where
    /// `test/meetings/upload_queue_test.dart` drives them.
    ///
    /// The old behaviour is still reachable and still tested — see the
    /// last two tests — on a device that cannot keep the bytes at all.
    Future<
      ({
        ProviderContainer container,
        FakeAudioRecorder phone,
        MockMeetingsRepository meetings,
        FakeAudioVault vault,
      })
    >
    failed({bool vaultRefuses = false}) async {
      final h = harness(
        scenario: MockMeetingsScenario.uploadFails,
        vaultRefuses: vaultRefuses,
      );
      final controller = controllerOf(h.container);
      controller.askForConsent();
      await controller.consentGiven(hint: LanguageHint.mixed, title: 'Board');
      await Future<void>.delayed(
        RecorderController.tick + const Duration(milliseconds: 100),
      );
      await controller.stopAndSave();
      return h;
    }

    test('the meeting is kept rather than lost', () async {
      final h = await failed();

      // **The sentence §7 is about.** The bytes are on the device, sealed,
      // and the queue will keep trying.
      expect(await h.vault.held(), hasLength(1));

      final waiting = h.container.read(meetingUploadsProvider).single;
      expect(waiting.state, UploadState.failed);
      expect(waiting.attempts, 1);
      expect(waiting.title, 'Board');
    });

    test('and the recorder says kept, not failed', () async {
      final h = await failed();
      final state = stateOf(h.container);

      // Nothing failed that the owner has to act on, and there is no
      // meeting to open yet — the row exists, but the audio that makes it
      // worth opening does not.
      expect(state.state, CaptureState.idle);
      expect(state.hasFailed, isFalse);
      expect(state.queuedLocalId, isNotNull);
      expect(state.savedRecordingId, isNull);
    });

    test('the row was registered once, and the queue reuses it', () async {
      final h = await failed();
      final registered = h.meetings.asked
          .where((one) => one.startsWith('register:'))
          .length;
      expect(registered, 1);

      h.meetings.scenario = MockMeetingsScenario.normal;
      final waiting = h.container.read(meetingUploadsProvider).single;
      h.container.read(meetingUploadsProvider.notifier).retry(waiting.localId);
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(
        h.container.read(meetingUploadsProvider).single.state,
        UploadState.done,
      );
      // **Not created twice.** The queue wrote the id down before any
      // bytes moved, which is the window the duplicate rule narrows.
      expect(
        h.meetings.asked.where((one) => one.startsWith('register:')).length,
        registered,
      );
      expect(await h.vault.held(), isEmpty);
    });

    test('a device that cannot keep it falls back to uploading from memory',
        () async {
      // A full disk, or a keystore that will not answer. `add` returns
      // null and this controller does what it did before Phase P.
      final h = await failed(vaultRefuses: true);

      expect(await h.vault.held(), isEmpty);
      expect(h.container.read(meetingUploadsProvider), isEmpty);
      expect(stateOf(h.container).state, CaptureState.failed);
      expect(stateOf(h.container).error, isNotNull);
    });

    test('and that one is still retryable and discardable', () async {
      final h = await failed(vaultRefuses: true);
      h.meetings.scenario = MockMeetingsScenario.normal;

      await controllerOf(h.container).retry();

      expect(stateOf(h.container).state, CaptureState.idle);
      expect(stateOf(h.container).savedRecordingId, isNotNull);
    });

    test('discarding the fallback removes the row it left behind', () async {
      // Otherwise somebody is left with an empty recording in their list
      // and no way to work out what it means.
      final h = await failed(vaultRefuses: true);

      await controllerOf(h.container).discard();

      expect((await h.meetings.recordings()).count, 0);
      expect(stateOf(h.container).state, CaptureState.idle);
    });
  });

  group('discarding while recording', () {
    test('tells the platform to throw it away', () async {
      final h = harness();
      final controller = controllerOf(h.container);
      controller.askForConsent();
      await controller.consentGiven(hint: LanguageHint.mixed);

      await controller.discard();

      expect(h.phone.discardCalls, 1);
      expect(stateOf(h.container).state, CaptureState.idle);
      expect(stateOf(h.container).isLive, isFalse);
      expect((await h.meetings.recordings()).count, 0);
    });

    test('and nothing was uploaded', () async {
      final h = harness();
      final controller = controllerOf(h.container);
      controller.askForConsent();
      await controller.consentGiven(hint: LanguageHint.mixed);

      await controller.discard();

      expect(h.meetings.asked, isEmpty);
    });
  });

  group('the one property that matters', () {
    test('every live state is one the indicator is drawn for', () {
      // `isLive` is what the indicator reads, so this is the gate as a
      // table: exactly the two states in which the platform holds the
      // microphone are the two that say so.
      final live = CaptureState.values.where((one) => one.isLive).toSet();

      expect(live, {CaptureState.recording, CaptureState.paused});
    });

    test('and only one of them runs the clock', () {
      final ticking = CaptureState.values.where((one) => one.isTicking);

      expect(ticking, [CaptureState.recording]);
    });

    test('two states hold audio that has not reached the server', () {
      final holding = CaptureState.values.where((one) => one.holdsAudio);

      expect(holding, [CaptureState.saving, CaptureState.failed]);
    });
  });
}

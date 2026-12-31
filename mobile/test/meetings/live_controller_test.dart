import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_recorder.dart';
import 'package:lifepilot_finance/core/speech/data/fake_live_recognizer.dart';
import 'package:lifepilot_finance/core/speech/domain/live_recognition.dart';
import 'package:lifepilot_finance/core/speech/domain/voice_language_support.dart';
import 'package:lifepilot_finance/core/speech/presentation/live_recognition_providers.dart';
import 'package:lifepilot_finance/features/meetings/data/mock_meetings_repository.dart';
import 'package:lifepilot_finance/features/meetings/domain/language_hint.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/live_transcription.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/meetings_providers.dart';
import 'package:lifepilot_finance/l10n/generated/app_strings.dart';

/// Driving a live meeting through the **providers**, not around them.
///
/// Release 2 Phase N, and this file exists because of a defect it would
/// have caught and did not.
///
/// `live_stream_test.dart` exercises `FakeTranscriptionStream` directly
/// and `layout_test.dart` only asks whether the screen fits. Nothing
/// drove `LiveTranscriptionController` through `transcriptionStreamProvider`
/// — so when that provider was `Provider.autoDispose` and the controller
/// took it with `ref.read`, nothing noticed that Riverpod disposed it on
/// the next microtask and closed the stream the controller had just
/// opened.
///
/// Every `await` succeeded, the screen reached `listening`, the recording
/// indicator came up, and **no words ever arrived**. It was found by
/// running the app on an emulator.
///
/// The lesson is the shape of the gap rather than the bug: a unit test of
/// a fake and a layout test of a screen can both pass over a wiring that
/// does not work.
///
/// ## Rewritten when recognition moved on-device
///
/// There is no socket now, and no server session: the recorder owns the
/// microphone and the engine is a consumer of it. So *the audio reached
/// the socket* became *the engine was fed from the same capture the
/// vault gets*, and *a server with no live transcription* became *this
/// phone has no model* — which is a better test, because the recording
/// now survives that case rather than being refused by it.
///
/// ## And this file would **not** have caught it either
///
/// Worth saying plainly, because the opposite is the tempting thing to
/// write. These tests override `transcriptionStreamProvider`, so the
/// provider's own body — which is where the defect was — never runs. A
/// test that replaces the code under suspicion cannot find a fault in it.
///
/// What this file does catch is the **behaviour** that was broken: that
/// `listening` is reached *and words arrive*, that audio actually reaches
/// the socket, and that the transcript is stored before the audio. Those
/// hold the controller to its contract whatever the provider does.
///
/// What catches a provider wired to dispose what it hands out is running
/// the app. That is what happened here, and it is why the emulator is
/// worth the ten minutes.
void main() {
  late MockMeetingsRepository repository;
  late FakeAudioRecorder recorder;
  late FakeLiveRecognizer recognizer;

  ProviderContainer containerWith({RecognitionCapability? capability}) {
    final strings = lookupAppStrings(const Locale('en'));
    repository = MockMeetingsRepository(
      now: () => DateTime(2026, 12, 21, 14, 30),
      strings: strings,
      delay: Duration.zero,
      recordings: const [],
    );
    // Given audio, because the default fake captures none — `isEmpty`
    // is true for a zero duration — and a recorder that captured nothing
    // would make the upload correctly **not** happen, which is a
    // different test from this one.
    recorder = FakeAudioRecorder(
      bytes: Uint8List.fromList(List<int>.filled(4096, 0)),
      durationMs: 61000,
    );
    recognizer = FakeLiveRecognizer(
      gap: const Duration(milliseconds: 5),
      // The embedded engine is **fed**, which is what makes the recorder
      // able to keep the audio. A fake that listened for itself would
      // test the wrong branch.
      wantsAudio: true,
      capability: capability ??
          const RecognitionCapability(
            isOnDevice: true,
            platformVersion: 34,
            languages: LanguageSupport({
              VoiceLanguage.english,
              VoiceLanguage.swahili,
            }),
          ),
    );

    return ProviderContainer(
      overrides: [
        meetingsRepositoryProvider.overrideWithValue(repository),
        audioRecorderProvider.overrideWithValue(recorder),
        // The factory shape, which is what the app uses.
        liveRecognizerProvider.overrideWithValue(() => recognizer),
        appStringsProvider.overrideWithValue(strings),
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 21, 14, 30)),
      ],
    );
  }

  Future<void> settle([int times = 40]) async {
    for (var i = 0; i < times; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  test('a live meeting reaches listening and the words arrive', () async {
    final container = containerWith();
    addTearDown(container.dispose);

    final live = container.read(liveTranscriptionProvider.notifier);

    live.askForConsent(title: 'Board meeting', hint: LanguageHint.mixed);
    expect(
      container.read(liveTranscriptionProvider).phase,
      LivePhase.askingConsent,
    );

    await live.consentGiven();
    expect(container.read(liveTranscriptionProvider).phase, LivePhase.listening);

    // **The assertion the emulator had to make for me.** Reaching
    // `listening` is not the same as working: the first version of this
    // got that far over a stream that had already been closed.
    await settle();

    final heard = container.read(liveTranscriptionProvider);
    expect(
      heard.settled,
      isNotEmpty,
      reason: 'the stream was opened and nothing ever came back',
    );
    expect(
      heard.settled.map((one) => one.text).join(' '),
      contains('Habari'),
    );

    // **No line twice.** The fake's first version appended the whole
    // prefix of its script on every tick, so the screen filled with the
    // same sentence four times — visible immediately on a device and
    // invisible to an assertion that only asked whether words arrived.
    final said = heard.settled.map((one) => one.text).toList();
    expect(
      said.toSet(),
      hasLength(said.length),
      reason: 'a line was transcribed more than once: $said',
    );
  });

  test('the microphone runs and the engine is fed from it', () async {
    final container = containerWith();
    addTearDown(container.dispose);

    final live = container.read(liveTranscriptionProvider.notifier);
    live.askForConsent(title: 'Board meeting', hint: LanguageHint.swahili);
    await live.consentGiven();
    await settle();

    // One capture, two consumers. The recorder owns it; the engine reads
    // it. That is what lets a transcription failure cost the words and
    // never the recording.
    expect(recorder.asked, contains('startStreaming'));
    expect(recognizer.phase.isCapturing, isTrue);
    expect(
      container.read(liveTranscriptionProvider).settled,
      isNotEmpty,
      reason: 'the engine was started and nothing came back',
    );
  });

  test('stopping stores the transcript and then the audio', () async {
    final container = containerWith();
    addTearDown(container.dispose);

    final live = container.read(liveTranscriptionProvider.notifier);
    live.askForConsent(title: 'Board meeting', hint: LanguageHint.english);
    await live.consentGiven();
    await settle();

    await live.stopAndSave();

    expect(container.read(liveTranscriptionProvider).phase, LivePhase.done);

    // The order matters and is asserted as an order: the transcript is
    // the thing that cannot be reconstructed, so it goes first.
    final stored = repository.asked.indexWhere(
      (one) => one.startsWith('storeDeviceTranscript'),
    );
    final upload = repository.asked.indexWhere(
      (one) => one.startsWith('upload:'),
    );
    expect(stored, isNonNegative);
    expect(
      upload,
      greaterThan(stored),
      reason: 'the audio was uploaded before the transcript was safe',
    );
  });

  test('with no model installed the meeting still records', () async {
    // **The reversal this phase is for.** This used to be *a server with
    // no live transcription says so and records nothing* — the key was
    // asked for before the microphone precisely so a refusal did not
    // leave somebody recording pointlessly.
    //
    // There is no key and no server now. A phone with no model can still
    // record perfectly well; the words simply arrive after the upload
    // instead of during. Refusing the meeting would throw away the one
    // thing that cannot be reconstructed, which is §7's whole point.
    final container = containerWith(
      capability: const RecognitionCapability.blocked(
        RecognitionBlocker.modelMissing,
      ),
    );
    addTearDown(container.dispose);

    final live = container.read(liveTranscriptionProvider.notifier);
    live.askForConsent(title: 'Board meeting', hint: LanguageHint.mixed);
    await live.consentGiven();
    await settle(5);

    final state = container.read(liveTranscriptionProvider);
    expect(state.phase, LivePhase.listening);
    expect(state.liveTextUnavailable, isTrue);
    expect(state.settled, isEmpty);

    // The microphone is open: this is a recording, just not a live
    // transcript.
    expect(recorder.asked, contains('startStreaming'));
  });

  test('a meeting with no model still saves its audio', () async {
    final container = containerWith(
      capability: const RecognitionCapability.blocked(
        RecognitionBlocker.modelMissing,
      ),
    );
    addTearDown(container.dispose);

    final live = container.read(liveTranscriptionProvider.notifier);
    live.askForConsent(title: 'Board meeting', hint: LanguageHint.english);
    await live.consentGiven();
    await settle(5);
    await live.stopAndSave();

    expect(container.read(liveTranscriptionProvider).phase, LivePhase.done);
    // Nothing was recognised, so nothing is stored as a transcript — and
    // the audio is uploaded regardless, which is the property §7 asks
    // for in so many words.
    expect(
      repository.asked.any((one) => one.startsWith('storeDeviceTranscript')),
      isFalse,
    );
    expect(repository.asked.any((one) => one.startsWith('upload:')), isTrue);
  });

  test('declining consent registers nothing at all', () async {
    final container = containerWith();
    addTearDown(container.dispose);

    final live = container.read(liveTranscriptionProvider.notifier);
    live.askForConsent(title: 'Board meeting', hint: LanguageHint.mixed);
    live.consentDeclined();

    expect(container.read(liveTranscriptionProvider).phase, LivePhase.idle);
    expect(repository.asked, isEmpty);
    expect(recorder.startCalls, 0);
  });
}

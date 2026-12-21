import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/time/clock.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_recorder.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_transcription_stream.dart';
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
  late FakeTranscriptionStream stream;

  ProviderContainer containerWith() {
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
    stream = FakeTranscriptionStream(tick: const Duration(milliseconds: 5));

    return ProviderContainer(
      overrides: [
        meetingsRepositoryProvider.overrideWithValue(repository),
        audioRecorderProvider.overrideWithValue(recorder),
        // The factory shape, which is what the app uses.
        transcriptionStreamProvider.overrideWithValue(() => stream),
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

  test('the audio is actually sent, not merely captured', () async {
    final container = containerWith();
    addTearDown(container.dispose);

    final live = container.read(liveTranscriptionProvider.notifier);
    live.askForConsent(title: 'Board meeting', hint: LanguageHint.swahili);
    await live.consentGiven();
    await settle();

    expect(recorder.asked, contains('startStreaming'));
    expect(
      stream.chunkSizes,
      isNotEmpty,
      reason: 'the microphone ran and nothing reached the socket',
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
    final finalise = repository.asked.indexWhere(
      (one) => one.startsWith('finaliseLive'),
    );
    final upload = repository.asked.indexWhere(
      (one) => one.startsWith('upload:'),
    );
    expect(finalise, isNonNegative);
    expect(
      upload,
      greaterThan(finalise),
      reason: 'the audio was uploaded before the transcript was safe',
    );
  });

  test('a server with no live transcription says so and records nothing',
      () async {
    final container = containerWith();
    addTearDown(container.dispose);

    repository.scenario = MockMeetingsScenario.liveUnavailable;

    final live = container.read(liveTranscriptionProvider.notifier);
    live.askForConsent(title: 'Board meeting', hint: LanguageHint.mixed);
    await live.consentGiven();

    final state = container.read(liveTranscriptionProvider);
    expect(state.phase, LivePhase.failed);
    expect(state.error, isNotNull);
    // Not offered as retryable: asking again will not configure a server.
    expect(state.mayRetry, isFalse);

    // And the microphone never opened, because the key was asked for
    // first — which is the whole reason it is asked for first.
    expect(recorder.startCalls, 0);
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

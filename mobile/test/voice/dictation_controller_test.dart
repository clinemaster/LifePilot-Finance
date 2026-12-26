import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_audio_recorder.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_transcription_stream.dart';
import 'package:lifepilot_finance/features/meetings/domain/audio_recorder.dart';
import 'package:lifepilot_finance/features/meetings/presentation/providers/meetings_providers.dart';
import 'package:lifepilot_finance/features/voice/data/mock_speech_repository.dart';
import 'package:lifepilot_finance/features/voice/domain/dictation.dart';
import 'package:lifepilot_finance/features/voice/domain/voice_language.dart';
import 'package:lifepilot_finance/features/voice/presentation/providers/dictation.dart';
import 'package:lifepilot_finance/features/voice/presentation/providers/voice_providers.dart';
import 'package:lifepilot_finance/l10n/generated/app_strings.dart';

/// Driving a dictation through the **providers**, not around them.
///
/// Phase 2, §11. `live_controller_test.dart`'s shape and its warning:
/// these tests override `transcriptionStreamProvider` and
/// `audioRecorderProvider`, so neither provider's own body runs — a test
/// that replaces the suspect code cannot find a fault in it. What they hold
/// is the **behaviour**: that words arrive, that pausing withholds audio,
/// that a blocked microphone never claims to be recording, and that nothing
/// heard is thrown away by a failure.
void main() {
  late FakeAudioRecorder recorder;
  late FakeTranscriptionStream stream;
  late MockSpeechRepository repository;

  /// Flipped mid-test to make a *later* call fail after an earlier one
  /// worked. `readsFail` is asked per call, so one switch cannot be on for
  /// the finish and off for the start — which is exactly the case §8 cares
  /// about: words heard, and a server that cannot be reached to store them.
  var readsBrokenNow = false;

  ProviderContainer containerWith({
    RecorderBlocker? microphoneBlocker,
    bool configured = true,
    int allowance = 50,
    bool readsFail = false,
  }) {
    final strings = lookupAppStrings(const Locale('en'));

    recorder = FakeAudioRecorder(
      bytes: Uint8List.fromList(List<int>.filled(4096, 0)),
      durationMs: 4000,
      blocker: microphoneBlocker,
    );
    stream = FakeTranscriptionStream(tick: const Duration(milliseconds: 5));
    readsBrokenNow = false;
    repository = MockSpeechRepository(
      readsFail: () => readsFail || readsBrokenNow,
      isConfigured: configured,
      allowanceLeft: allowance,
    );

    return ProviderContainer(
      overrides: [
        speechRepositoryProvider.overrideWithValue(repository),
        audioRecorderProvider.overrideWithValue(recorder),
        transcriptionStreamProvider.overrideWithValue(() => stream),
        appStringsProvider.overrideWithValue(strings),
        keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
      ],
    );
  }

  Future<void> settle([int times = 40]) async {
    for (var i = 0; i < times; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  group('starting', () {
    test('reaches listening and the words arrive', () async {
      final container = containerWith();
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      expect(
        container.read(dictationProvider).phase,
        DictationPhase.listening,
      );

      // Reaching `listening` is not the same as working, which is the
      // lesson the recorder paid an emulator session for.
      await settle();

      final heard = container.read(dictationProvider);
      expect(heard.settled, isNotEmpty, reason: 'nothing ever came back');
      expect(heard.link, DictationLink.open);
    });

    test('asks permission before it opens the microphone', () async {
      // The order that is observable from these fakes. *Socket before
      // microphone* is the other half of `start`'s sequence and these
      // fakes cannot see it — the stream does not record when it opened —
      // so what stands in for it is that audio does reach the socket at
      // all, below: a microphone opened before the socket would send its
      // first chunks into nothing.
      final container = containerWith();
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();

      expect(
        recorder.asked.indexOf('prepare'),
        lessThan(recorder.asked.indexOf('startStreaming')),
      );
    });

    test('the audio reaches the socket', () async {
      final container = containerWith();
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      // The fake microphone emits a chunk every 100ms, so a 50ms settle
      // asserts nothing — it was five ticks at first and passed for the
      // wrong reason until it did not.
      await settle(25);

      expect(stream.chunkSizes, isNotEmpty, reason: 'no audio was sent');
    });

    test('a server with no engine never opens the microphone', () async {
      final container = containerWith(configured: false);
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();

      final state = container.read(dictationProvider);
      expect(state.phase, DictationPhase.failed);
      expect(state.phase.isCapturing, isFalse);
      expect(state.error, isNotNull);
      expect(recorder.asked, isEmpty, reason: 'the microphone was opened');
    });

    test('a spent allowance is refused before the microphone too', () async {
      final container = containerWith(allowance: 0);
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();

      expect(container.read(dictationProvider).phase, DictationPhase.failed);
      expect(recorder.asked, isEmpty);
    });

    test('a refused microphone is blocked, not failed', () async {
      // §3: *do not claim recording is active when microphone access has
      // failed*. `blocked` rather than `failed` because the way out is
      // Settings, not *try again*.
      final container = containerWith(
        microphoneBlocker: RecorderBlocker.permissionPermanentlyDenied,
      );
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();

      final state = container.read(dictationProvider);
      expect(state.phase, DictationPhase.blocked);
      expect(state.phase.isCapturing, isFalse);
      expect(state.error, isNotNull);
    });

    test('a server that cannot be reached says so and keeps nothing', () async {
      final container = containerWith(readsFail: true);
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();

      final state = container.read(dictationProvider);
      expect(state.phase, DictationPhase.failed);
      expect(state.error, isNotNull);
      expect(recorder.asked, isEmpty);
    });
  });

  group('while listening', () {
    test('pausing withholds the audio and keeps the socket', () async {
      // Not `StreamSubscription.pause`, which buffers: resuming would send
      // the paused seconds in a burst and the provider would transcribe
      // exactly what the user asked it not to hear.
      final container = containerWith();
      addTearDown(container.dispose);
      final control = container.read(dictationProvider.notifier);

      await control.start();
      await settle(5);

      control.pause();
      final before = stream.chunkSizes.length;
      await settle(10);

      expect(
        stream.chunkSizes.length,
        before,
        reason: 'audio kept flowing while paused',
      );
      expect(container.read(dictationProvider).isPaused, isTrue);
      // The indicator stays up: a paused dictation still holds the
      // microphone, which is the recorder's rule and the honest one.
      expect(container.read(dictationProvider).phase.isCapturing, isTrue);

      control.resume();
      await settle(10);
      expect(stream.chunkSizes.length, greaterThan(before));
    });

    test('the language cannot be changed mid-sentence', () async {
      // The provider was told which language to listen for when the socket
      // opened; letting the picker move afterwards would show a choice the
      // engine is not acting on.
      final container = containerWith();
      addTearDown(container.dispose);
      final control = container.read(dictationProvider.notifier);

      await control.start();
      control.chooseLanguage(VoiceLanguage.english);

      expect(
        container.read(dictationProvider).language,
        isNot(VoiceLanguage.english),
      );
    });
  });

  group('stopping', () {
    test('settles with the server and takes its text', () async {
      // The server is the authority on where sentences break, because it
      // applied the same parser an uploaded recording goes through. The
      // on-screen grouping was only ever a preview.
      final container = containerWith();
      addTearDown(container.dispose);
      final control = container.read(dictationProvider.notifier);

      await control.start();
      await settle();
      await control.stop();

      final state = container.read(dictationProvider);
      expect(state.phase, DictationPhase.ready);
      expect(state.phase.mayInsert, isTrue);
      expect(state.text, isNotEmpty);
      expect(state.provisional, isEmpty);
    });

    test('a failure to store keeps the words that were heard', () async {
      // §8: *do not silently discard captured audio or transcript text*. A
      // failure to **store** a dictation is not a failure to have heard it,
      // and refusing to let somebody paste what is on their screen would be
      // the app discarding it for them.
      final container = containerWith();
      addTearDown(container.dispose);
      final control = container.read(dictationProvider.notifier);

      await control.start();
      await settle();
      expect(container.read(dictationProvider).settled, isNotEmpty);

      readsBrokenNow = true;
      await control.stop();

      final state = container.read(dictationProvider);
      expect(state.phase, DictationPhase.ready);
      expect(state.text, isNotEmpty);
      expect(state.error, isNotNull);
    });

    test('the microphone is released', () async {
      final container = containerWith();
      addTearDown(container.dispose);
      final control = container.read(dictationProvider.notifier);

      await control.start();
      await settle();
      await control.stop();

      expect(recorder.asked, contains('discard'));
    });
  });

  group('cancelling', () {
    test('throws the attempt away and closes everything', () async {
      final container = containerWith();
      addTearDown(container.dispose);
      final control = container.read(dictationProvider.notifier);

      await control.start();
      await settle();
      await control.cancel();

      final state = container.read(dictationProvider);
      expect(state.phase, DictationPhase.idle);
      expect(state.settled, isEmpty);
      expect(state.text, isEmpty);
      expect(recorder.asked, contains('discard'));
      expect(recorder.asked, contains('discard'));
    });

    test('the chosen language survives, because it is a preference', () async {
      final container = containerWith();
      addTearDown(container.dispose);
      final control = container.read(dictationProvider.notifier);

      control.chooseLanguage(VoiceLanguage.swahili);
      await control.start();
      await control.cancel();

      expect(
        container.read(dictationProvider).language,
        VoiceLanguage.swahili,
      );
    });
  });

  group('correcting', () {
    test('a later frame does not overwrite what the user typed', () async {
      // The one thing this must never do, and the reason `edited` is kept
      // apart from `settled` rather than both being one string.
      final container = containerWith();
      addTearDown(container.dispose);
      final control = container.read(dictationProvider.notifier);

      await control.start();
      await settle(5);

      control.edit('What I actually meant');
      await settle(20);

      expect(container.read(dictationProvider).text, 'What I actually meant');
    });

    test('clearing empties it without ending the attempt', () async {
      final container = containerWith();
      addTearDown(container.dispose);
      final control = container.read(dictationProvider.notifier);

      await control.start();
      await settle();
      await control.stop();
      control.clear();

      final state = container.read(dictationProvider);
      expect(state.text, isEmpty);
      expect(state.phase, DictationPhase.ready);
    });
  });

  group('the preferred language', () {
    test('a new attempt starts from the stored preference', () async {
      final store = InMemoryKeyValueStore();
      await store.setString('settings.voiceLanguage', 'swahili');

      final container = ProviderContainer(
        overrides: [
          speechRepositoryProvider.overrideWithValue(MockSpeechRepository()),
          audioRecorderProvider.overrideWithValue(FakeAudioRecorder()),
          transcriptionStreamProvider.overrideWithValue(
            () => FakeTranscriptionStream(),
          ),
          appStringsProvider.overrideWithValue(
            lookupAppStrings(const Locale('en')),
          ),
          keyValueStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);

      expect(
        container.read(dictationProvider).language,
        VoiceLanguage.swahili,
      );
    });
  });
}

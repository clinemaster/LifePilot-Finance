import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/locale_providers.dart';
import 'package:lifepilot_finance/core/speech/data/fake_live_recognizer.dart';
import 'package:lifepilot_finance/core/speech/domain/live_recognition.dart';
import 'package:lifepilot_finance/core/speech/domain/voice_language_support.dart';
import 'package:lifepilot_finance/core/speech/presentation/live_recognition_providers.dart';
import 'package:lifepilot_finance/core/storage/key_value_store.dart';
import 'package:lifepilot_finance/features/voice/domain/dictation.dart';
import 'package:lifepilot_finance/features/voice/presentation/providers/dictation.dart';
import 'package:lifepilot_finance/l10n/generated/app_strings.dart';

/// Driving a dictation through the **providers**, not around them.
///
/// Rewritten when recognition moved on-device. The old version drove a
/// socket to a paid provider and a server session; there is no socket and
/// no session now, so what it was testing — a frame arriving, a key being
/// refused, an allowance running out — describes a path that no longer
/// exists.
///
/// What carries over is the warning it was written with, and it still
/// applies: these override `liveRecognizerProvider`, so the real
/// recogniser's own body never runs. A test that replaces the suspect
/// code cannot find a fault in it. What these hold is the **behaviour**
/// around it — words arriving, a blocked microphone never claiming to
/// record, nothing heard being thrown away, and no cloud fallback when
/// the device cannot do it locally.
void main() {
  late FakeLiveRecognizer recognizer;

  ProviderContainer containerWith({
    RecognitionCapability? capability,
    List<String>? script,
    bool endsSessionBetweenLines = false,
  }) {
    final strings = lookupAppStrings(const Locale('en'));

    recognizer = FakeLiveRecognizer(
      capability:
          capability ??
          const RecognitionCapability(
            isOnDevice: true,
            platformVersion: 34,
            languages: LanguageSupport({
              VoiceLanguage.english,
              VoiceLanguage.swahili,
            }),
          ),
      script: script,
      gap: const Duration(milliseconds: 5),
      endsSessionBetweenLines: endsSessionBetweenLines,
    );

    return ProviderContainer(
      overrides: [
        liveRecognizerProvider.overrideWithValue(() => recognizer),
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
      final container = containerWith(script: const ['Buy milk and bread']);
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      expect(container.read(dictationProvider).phase, DictationPhase.listening);

      // Reaching `listening` is not the same as working, which is the
      // lesson the recorder paid an emulator session for.
      await settle();
      expect(container.read(dictationProvider).hasWords, isTrue);
      expect(container.read(dictationProvider).link, DictationLink.open);
    });

    test('English comes back as English', () async {
      final container = containerWith(
        script: const ['I spent ten thousand on lunch'],
      );
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      await settle();
      await container.read(dictationProvider.notifier).stop();

      expect(
        container.read(dictationProvider).text,
        'I spent ten thousand on lunch',
      );
    });

    test('Kiswahili comes back as Kiswahili, untranslated', () async {
      // §6: preserve the language actually spoken. Nothing here converts
      // one language into the other, and this is the test that says so.
      final container = containerWith(
        script: const ['Nimetumia elfu kumi kwa chakula'],
      );
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      await settle();
      await container.read(dictationProvider.notifier).stop();

      expect(
        container.read(dictationProvider).text,
        'Nimetumia elfu kumi kwa chakula',
      );
    });

    test('a second start while listening is ignored', () async {
      final container = containerWith();
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      final first = container.read(dictationProvider).phase;
      await container.read(dictationProvider.notifier).start();

      expect(container.read(dictationProvider).phase, first);
    });
  });

  group('what the user sees while speaking', () {
    test('a provisional tail is kept apart from settled words', () async {
      final container = containerWith(script: const ['one two three four']);
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();

      // Part way through the first utterance: a guess and nothing settled.
      await Future<void>.delayed(const Duration(milliseconds: 15));
      final midway = container.read(dictationProvider);

      expect(midway.provisional, isNotEmpty);
      expect(midway.settled, isEmpty);

      // §3: a guess is never what gets inserted.
      expect(midway.text, isEmpty);
    });

    test('no word is said twice when a guess becomes settled', () async {
      final container = containerWith(script: const ['habari yako rafiki']);
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      await settle();
      await container.read(dictationProvider.notifier).stop();

      expect(container.read(dictationProvider).text, 'habari yako rafiki');
    });
  });

  group('pausing', () {
    test('stops capturing and resuming continues the same transcript',
        () async {
      final container = containerWith(
        script: const ['first line here', 'second line here'],
      );
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      await Future<void>.delayed(const Duration(milliseconds: 40));

      container.read(dictationProvider.notifier).pause();
      expect(container.read(dictationProvider).isPaused, isTrue);

      // §3's gate: no phase but listening may claim the microphone, and a
      // paused dictation must not draw a listening indicator.
      expect(recognizer.phase.isCapturing, isFalse);

      final heard = container.read(dictationProvider).settled;
      container.read(dictationProvider.notifier).resume();
      expect(container.read(dictationProvider).isPaused, isFalse);

      await settle();
      expect(
        container.read(dictationProvider).settled.length,
        greaterThanOrEqualTo(heard.length),
      );
    });
  });

  group('stopping', () {
    test('keeps the words and releases the microphone', () async {
      final container = containerWith(script: const ['keep these words']);
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      await settle();
      await container.read(dictationProvider.notifier).stop();

      final state = container.read(dictationProvider);
      expect(state.phase, DictationPhase.ready);
      expect(state.phase.mayInsert, isTrue);
      expect(state.text, 'keep these words');
      expect(state.provisional, isEmpty);
      expect(recognizer.phase.isCapturing, isFalse);
    });

    test('says so when nothing was heard', () async {
      final container = containerWith(script: const []);
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      await settle(5);
      await container.read(dictationProvider.notifier).stop();

      final state = container.read(dictationProvider);
      expect(state.phase, DictationPhase.ready);
      expect(state.error, isNotNull);
    });
  });

  group('a session that times out mid-sentence', () {
    test('keeps what was already spoken — §5', () async {
      final container = containerWith(
        script: const ['words before the timeout'],
        endsSessionBetweenLines: true,
      );
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      await settle();
      await container.read(dictationProvider.notifier).stop();

      // Nothing was ever marked final; the engine restarted holding its
      // last guess. The words are still here.
      expect(container.read(dictationProvider).text,
          'words before the timeout');
    });
  });

  group('when the device cannot do it', () {
    test('a refused microphone is blocked and never claims to record',
        () async {
      final container = containerWith(
        capability: const RecognitionCapability.blocked(
          RecognitionBlocker.permissionDenied,
        ),
      );
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();

      final state = container.read(dictationProvider);
      expect(state.phase, DictationPhase.blocked);
      expect(state.phase.isCapturing, isFalse);
      expect(state.error, isNotNull);
      expect(state.mayRetry, isTrue);
    });

    test('a permanently refused microphone is not worth retrying', () async {
      final container = containerWith(
        capability: const RecognitionCapability.blocked(
          RecognitionBlocker.permissionPermanentlyDenied,
        ),
      );
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();

      expect(container.read(dictationProvider).mayRetry, isFalse);
    });

    test('an old platform is refused rather than sent to the cloud',
        () async {
      // §2: no hidden cloud fallback. The feature is withheld and the
      // sentence says why.
      final container = containerWith(
        capability: const RecognitionCapability.blocked(
          RecognitionBlocker.belowMinimumPlatform,
          platformVersion: 30,
        ),
      );
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();

      final state = container.read(dictationProvider);
      expect(state.phase, DictationPhase.failed);
      expect(state.phase.isCapturing, isFalse);
      expect(state.hasWords, isFalse);
    });

    test('a missing language pack is its own sentence', () async {
      final container = containerWith(
        capability: const RecognitionCapability(
          isOnDevice: true,
          platformVersion: 33,
          languages: LanguageSupport({VoiceLanguage.english}),
          blocker: RecognitionBlocker.languageUnavailable,
        ),
      );
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();

      final strings = lookupAppStrings(const Locale('en'));
      expect(
        container.read(dictationProvider).error,
        strings.dictateLanguageNotInstalled,
      );
    });
  });

  group('correcting', () {
    test('a later event does not overwrite what the user typed', () async {
      final container = containerWith(
        script: const ['first utterance', 'second utterance'],
      );
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      await Future<void>.delayed(const Duration(milliseconds: 40));

      container.read(dictationProvider.notifier).edit('my own words');
      await settle();

      expect(container.read(dictationProvider).text, 'my own words');
    });

    test('clearing empties it without ending the attempt', () async {
      final container = containerWith(script: const ['something said']);
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      await settle();

      container.read(dictationProvider.notifier).clear();

      final state = container.read(dictationProvider);
      expect(state.settled, isEmpty);
      expect(state.text, isEmpty);
      // An empty edit is a deliberate clearing and must not fall back.
      expect(state.edited, '');
    });
  });

  group('cancelling', () {
    test('throws the attempt away and closes everything', () async {
      final container = containerWith(script: const ['forget this']);
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      await settle();
      await container.read(dictationProvider.notifier).cancel();

      final state = container.read(dictationProvider);
      expect(state.phase, DictationPhase.idle);
      expect(state.hasWords, isFalse);
      expect(recognizer.phase.isCapturing, isFalse);
    });

    test('the chosen language survives, because it is a preference',
        () async {
      final container = containerWith();
      addTearDown(container.dispose);

      container
          .read(dictationProvider.notifier)
          .chooseLanguage(VoiceLanguage.swahili);
      await container.read(dictationProvider.notifier).start();
      await container.read(dictationProvider.notifier).cancel();

      expect(
        container.read(dictationProvider).language,
        VoiceLanguage.swahili,
      );
    });
  });

  group('inserting into a field', () {
    test('appends by default and never erases what is there', () async {
      final container = containerWith(script: const ['and more']);
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      await settle();
      await container.read(dictationProvider.notifier).stop();

      expect(
        container
            .read(dictationProvider.notifier)
            .textFor('existing text', InsertMode.append),
        'existing text and more',
      );
    });

    test('replace puts the dictation in place of the field', () async {
      final container = containerWith(script: const ['brand new']);
      addTearDown(container.dispose);

      await container.read(dictationProvider.notifier).start();
      await settle();
      await container.read(dictationProvider.notifier).stop();

      expect(
        container
            .read(dictationProvider.notifier)
            .textFor('existing text', InsertMode.replace),
        'brand new',
      );
    });
  });
}

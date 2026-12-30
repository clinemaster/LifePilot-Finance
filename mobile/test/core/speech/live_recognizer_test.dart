import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/speech/data/fake_live_recognizer.dart';
import 'package:lifepilot_finance/core/speech/domain/live_recognition.dart';
import 'package:lifepilot_finance/core/speech/domain/live_transcript.dart';
import 'package:lifepilot_finance/core/speech/domain/voice_language_support.dart';

/// The recogniser driven end to end into a transcript.
///
/// `live_transcript_test.dart` holds the merge rule against a table of
/// hand-written events; this holds it against the events an engine
/// actually emits, in the order it emits them. Both are wanted: the
/// table covers the awkward cases, and this covers the wiring between
/// the two halves — which is the seam the table cannot see.
Future<LiveTranscript> playOut(FakeLiveRecognizer recognizer) async {
  var transcript = LiveTranscript.empty;
  final done = recognizer.events.listen((event) {
    transcript = transcript.absorb(event);
  });

  await recognizer.start(language: VoiceLanguage.automatic);

  // The fake emits on a timer, so real time has to pass. Generous
  // enough for three scripted lines at 1ms a word.
  await Future<void>.delayed(const Duration(milliseconds: 400));

  await recognizer.stop();
  await done.cancel();
  await recognizer.dispose();
  return transcript;
}

void main() {
  group('a session that settles what it hears', () {
    test('produces each line once, with no stutter from the guesses', () async {
      final transcript = await playOut(
        FakeLiveRecognizer(gap: const Duration(milliseconds: 1)),
      );

      expect(transcript.settled, [
        'Habari ya asubuhi, tuanze mkutano',
        'The budget rises by ten per cent',
        'Juma atapeleka maombi wiki ijayo',
      ]);
      // The guesses that preceded each settled line left nothing behind.
      expect(transcript.partial, '');
    });

    test('and both languages survive, untranslated', () async {
      final transcript = await playOut(
        FakeLiveRecognizer(gap: const Duration(milliseconds: 1)),
      );

      // §6: preserve the language actually spoken. A Kiswahili line and
      // an English line come back as themselves.
      expect(transcript.text, contains('Habari ya asubuhi'));
      expect(transcript.text, contains('The budget rises'));
    });
  });

  group('a session that times out without settling', () {
    test('keeps the words anyway — §5', () async {
      final transcript = await playOut(
        FakeLiveRecognizer(
          gap: const Duration(milliseconds: 1),
          endsSessionBetweenLines: true,
        ),
      );

      // Nothing was ever marked final; every line arrived as a growing
      // guess and a restart. All three are still here.
      expect(transcript.settled, [
        'Habari ya asubuhi, tuanze mkutano',
        'The budget rises by ten per cent',
        'Juma atapeleka maombi wiki ijayo',
      ]);
      expect(transcript.sessions, 3);
    });
  });

  group('the lifecycle', () {
    test('starts idle and will not start twice', () async {
      final recognizer = FakeLiveRecognizer(
        gap: const Duration(milliseconds: 1),
      );
      expect(recognizer.phase, RecognitionPhase.idle);

      await recognizer.start(language: VoiceLanguage.english);
      expect(recognizer.phase, RecognitionPhase.listening);

      // A second start is a no-op rather than a second microphone.
      await recognizer.start(language: VoiceLanguage.english);
      expect(recognizer.phase, RecognitionPhase.listening);

      await recognizer.dispose();
    });

    test('pause stops capturing and resume continues the same transcript',
        () async {
      var transcript = LiveTranscript.empty;
      final recognizer = FakeLiveRecognizer(
        gap: const Duration(milliseconds: 1),
      );
      final listening = recognizer.events.listen((event) {
        transcript = transcript.absorb(event);
      });

      await recognizer.start(language: VoiceLanguage.swahili);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await recognizer.pause();

      expect(recognizer.phase, RecognitionPhase.paused);
      expect(recognizer.phase.isCapturing, isFalse);
      final heardBeforePause = transcript.text;
      expect(heardBeforePause, isNotEmpty);

      await recognizer.resume();
      expect(recognizer.phase.isCapturing, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 300));

      await recognizer.stop();
      await listening.cancel();
      await recognizer.dispose();

      // Nothing from before the pause was thrown away.
      expect(transcript.text.length, greaterThanOrEqualTo(
        heardBeforePause.length,
      ));
      expect(recognizer.phase, RecognitionPhase.idle);
    });

    test('only listening counts as capturing', () {
      // The listening indicator reads this and nothing else, so no screen
      // can draw one while the microphone is shut.
      expect(RecognitionPhase.listening.isCapturing, isTrue);
      for (final phase in RecognitionPhase.values.where(
        (phase) => phase != RecognitionPhase.listening,
      )) {
        expect(phase.isCapturing, isFalse, reason: '$phase must not capture');
      }
    });
  });

  group('what the device can do is reported, never assumed', () {
    test('a refused microphone is blocked and may be asked again', () async {
      final recognizer = FakeLiveRecognizer(
        capability: const RecognitionCapability.blocked(
          RecognitionBlocker.permissionDenied,
        ),
      );

      final capability = await recognizer.probe(
        language: VoiceLanguage.english,
      );

      expect(capability.isUsable, isFalse);
      expect(capability.blocker.mayBeRetried, isTrue);
      expect(recognizer.phase, RecognitionPhase.blocked);
    });

    test('a permanently refused microphone is not worth asking again',
        () async {
      final recognizer = FakeLiveRecognizer(
        capability: const RecognitionCapability.blocked(
          RecognitionBlocker.permissionPermanentlyDenied,
        ),
      );

      final capability = await recognizer.probe(
        language: VoiceLanguage.english,
      );

      expect(capability.blocker.mayBeRetried, isFalse);
    });

    test('an old platform is refused rather than quietly using the network',
        () async {
      // §2: no hidden cloud fallback. Android below 31 has no on-device
      // recogniser, so the feature is withheld instead of guessing.
      final recognizer = FakeLiveRecognizer(
        capability: const RecognitionCapability.blocked(
          RecognitionBlocker.belowMinimumPlatform,
          platformVersion: 30,
        ),
      );

      final capability = await recognizer.probe(
        language: VoiceLanguage.english,
      );

      expect(capability.isOnDevice, isFalse);
      expect(capability.isUsable, isFalse);
      expect(capability.blocker, RecognitionBlocker.belowMinimumPlatform);
      expect(recognizer.phase, RecognitionPhase.unavailable);
    });

    test('a usable device reports on-device and its installed languages',
        () async {
      final recognizer = FakeLiveRecognizer();

      final capability = await recognizer.probe(
        language: VoiceLanguage.swahili,
      );

      expect(capability.isOnDevice, isTrue);
      expect(capability.isUsable, isTrue);
      expect(
        capability.languages.answerFor(VoiceLanguage.swahili),
        LanguageAnswer.installed,
      );
    });
  });

  group('a language is claimed only where the platform listed it', () {
    test('a device that will not enumerate answers unknown, not absent', () {
      // Android 12: a real on-device recogniser and no way to ask it what
      // it knows. Offering is right; claiming would be a lie.
      const support = LanguageSupport.unknown();

      expect(
        support.answerFor(VoiceLanguage.swahili),
        LanguageAnswer.unknown,
      );
      expect(support.offerable, contains(VoiceLanguage.swahili));
      expect(support.confirmed, isEmpty);
    });

    test('a listed language is confirmed and an unlisted one is absent', () {
      const support = LanguageSupport({VoiceLanguage.english});

      expect(support.answerFor(VoiceLanguage.english).isConfirmed, isTrue);
      expect(support.answerFor(VoiceLanguage.swahili), LanguageAnswer.absent);
      expect(support.offerable, isNot(contains(VoiceLanguage.swahili)));
      expect(support.confirmed, {VoiceLanguage.english});
    });

    test('automatic rides on anything being installed at all', () {
      const nothing = LanguageSupport({});
      const something = LanguageSupport({VoiceLanguage.swahili});

      expect(
        nothing.answerFor(VoiceLanguage.automatic),
        LanguageAnswer.absent,
      );
      expect(
        something.answerFor(VoiceLanguage.automatic),
        LanguageAnswer.installed,
      );
    });
  });
}

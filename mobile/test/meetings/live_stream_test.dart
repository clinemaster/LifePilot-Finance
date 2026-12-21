/// Reading a live transcription frame.
///
/// Release 2 Phase N. `heardFrom` and `groupTokens` are pure, which is
/// the whole reason they exist: every awkward thing a provider can emit
/// is testable here without a socket, a microphone or a key.
///
/// The one thing this file does **not** test is the socket. That is
/// `DeviceTranscriptionStream`, it needs a real server to be worth
/// testing against, and no automated test in this project opens one — the
/// fake is what every harness gets, and
/// `test/core/seam_coverage_test.dart` fails the build if a harness
/// forgets it.
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/meetings/data/fake_transcription_stream.dart';
import 'package:lifepilot_finance/features/meetings/domain/transcription_stream.dart';

/// A chunk of silence of a given length.
///
/// What a test asserts about audio is that it was **sent** — the words
/// come from the fake stream, which is the other half of the same
/// pretence, so putting a tone in here would be inventing audio nobody
/// listens to.
Uint8List silence(int length) => Uint8List(length);

void main() {
  Map<String, Object?> token(
    String text, {
    int startMs = 0,
    int endMs = 200,
    bool? isFinal,
    String? speaker,
    String? language,
    double? confidence,
  }) => {
    'text': text,
    'start_ms': startMs,
    'end_ms': endMs,
    'is_final': ?isFinal,
    'speaker': ?speaker,
    'language': ?language,
    'confidence': ?confidence,
  };

  group('what settles and what does not', () {
    test('a provisional token is kept apart from a settled one', () {
      final heard = heardFrom({
        'tokens': [
          token('Habari.', isFinal: true),
          token('Bado', startMs: 2000, endMs: 2200, isFinal: false),
        ],
      });

      expect(heard.settled.map((one) => one.text), ['Habari.']);
      expect(heard.provisional.map((one) => one.text), ['Bado']);
    });

    test('only the settled ones are offered for storing', () {
      // The property that matters most: a guess the next second may
      // revise must never reach the server as a settled word.
      final heard = heardFrom({
        'tokens': [
          token('Settled.', isFinal: true),
          token('Maybe', startMs: 2000, endMs: 2200, isFinal: false),
        ],
      });

      expect(heard.settledTokens, hasLength(1));
      expect(heard.settledTokens.single['text'], 'Settled.');
    });

    test('a missing flag counts as settled', () {
      // The async transcript carries no `is_final` at all. Reading its
      // absence as provisional would drop every word of every uploaded
      // recording.
      final heard = heardFrom({
        'tokens': [token('No flag here.')],
      });

      expect(heard.settled.map((one) => one.text), ['No flag here.']);
      expect(heard.provisional, isEmpty);
    });

    test('settled words accumulate across frames and provisional ones do not', () {
      // A frame carries the current state of the **tail**, not an
      // append. A consumer that treated each as new text would print
      // every word twice.
      final first = heardFrom({
        'tokens': [
          token('One.', isFinal: true),
          token('two', startMs: 1000, endMs: 1100, isFinal: false),
        ],
      });

      final second = heardFrom({
        'tokens': [token('Two.', startMs: 1000, endMs: 1200, isFinal: true)],
      }, carried: first.settledTokens);

      expect(second.settled.map((one) => one.text), ['One.', 'Two.']);
      expect(second.provisional, isEmpty);
    });
  });

  group('grouping tokens into readable lines', () {
    test('subwords become one sentence', () {
      final heard = heardFrom({
        'tokens': [
          token('I', endMs: 100),
          token(' am', startMs: 100, endMs: 200),
          token(' fan', startMs: 200, endMs: 300),
          token('tastic.', startMs: 300, endMs: 500),
        ],
      });

      expect(heard.settled.single.text, 'I am fantastic.');
      expect(heard.settled.single.startMs, 0);
      expect(heard.settled.single.endMs, 500);
    });

    test('a change of speaker always ends a line', () {
      // Not negotiable: a line holding two voices is a line no speaker
      // label is true of.
      final heard = heardFrom({
        'tokens': [
          token('Habari', endMs: 200, speaker: '1'),
          token(' yako', startMs: 200, endMs: 400, speaker: '1'),
          token('Nzuri', startMs: 400, endMs: 600, speaker: '2'),
        ],
      });

      expect(heard.settled.map((one) => one.text), ['Habari yako', 'Nzuri']);
      expect(heard.settled.map((one) => one.speakerLabel), ['1', '2']);
    });

    test('a long silence ends a line and a short pause does not', () {
      final broken = heardFrom({
        'tokens': [
          token('First', endMs: 400),
          token(
            'Second',
            startMs: 400 + kDisplayGapMs + 1,
            endMs: 400 + kDisplayGapMs + 400,
          ),
        ],
      });
      expect(broken.settled, hasLength(2));

      final joined = heardFrom({
        'tokens': [
          token('One', endMs: 400),
          token(' two', startMs: 900, endMs: 1200),
        ],
      });
      expect(joined.settled, hasLength(1));
    });

    test('the gap matches the number the server uses', () {
      // Two constants on two sides of a wire. If they drift, the preview
      // breaks lines somewhere the stored transcript does not — visible
      // and harmless rather than wrong, which is why this is pinned here
      // and in `tests/test_soniox.py` rather than shared.
      expect(kDisplayGapMs, 1500);
    });

    test('indexes are contiguous from zero', () {
      final heard = heardFrom({
        'tokens': [
          token('One.', endMs: 200, speaker: '1'),
          token('Two.', startMs: 200, endMs: 400, speaker: '2'),
          token('Three.', startMs: 400, endMs: 600, speaker: '3'),
        ],
      });

      expect(heard.settled.map((one) => one.index), [0, 1, 2]);
    });
  });

  group('nonsense a provider can emit', () {
    test('a frame that is not a map answers nothing', () {
      for (final rubbish in <Object?>[null, '', 0, <Object?>[]]) {
        expect(heardFrom(rubbish).settled, isEmpty, reason: '$rubbish');
      }
    });

    test('a token with no text is skipped', () {
      final heard = heardFrom({
        'tokens': [
          {'start_ms': 0, 'end_ms': 100},
          {'text': null, 'start_ms': 100, 'end_ms': 200},
          token('Real.', startMs: 200, endMs: 400),
        ],
      });

      expect(heard.settled.map((one) => one.text), ['Real.']);
    });

    test('a broken timestamp becomes zero rather than raising', () {
      final heard = heardFrom({
        'tokens': [
          {'text': 'Odd.', 'start_ms': 'soon', 'end_ms': -5},
        ],
      });

      expect(heard.settled.single.startMs, 0);
      expect(heard.settled.single.endMs, 0);
    });

    test('a carried list survives a rubbish frame', () {
      // The frame is dropped, not the transcript: twenty minutes of
      // somebody's meeting must not be lost because one frame was
      // malformed.
      final carried = [token('Kept.')];
      expect(heardFrom('not json', carried: carried).settledTokens, carried);
    });
  });

  group('an error frame', () {
    test('is recognised by either field they send', () {
      expect(isErrorFrame({'error_code': 401}), isTrue);
      expect(isErrorFrame({'error_type': 'unauthorized'}), isTrue);
    });

    test('and an ordinary frame is not one', () {
      expect(isErrorFrame({'tokens': <Object?>[]}), isFalse);
      expect(isErrorFrame(null), isFalse);
    });
  });

  group('the fake, which is what every test and review build gets', () {
    test('refuses when it is told to, before anything is sent', () async {
      final stream = FakeTranscriptionStream(scenario: LiveScenario.refuses);

      await expectLater(
        stream.open(url: 'wss://x', apiKey: 'k', config: const {}),
        throwsA(
          isA<StreamFailed>().having(
            (one) => one.blocker,
            'blocker',
            StreamBlocker.refused,
          ),
        ),
      );
      expect(stream.chunkSizes, isEmpty);
    });

    test('says a refused key is worth another go and a provider error is not', () {
      const refused = StreamFailed(StreamBlocker.refused);
      const provider = StreamFailed(StreamBlocker.providerError);

      expect(refused.mayBeRetried, isTrue);
      expect(provider.mayBeRetried, isFalse);
    });

    test('emits nothing until audio arrives', () async {
      final stream = FakeTranscriptionStream();
      await stream.open(url: 'wss://x', apiKey: 'k', config: const {});

      // A provider that has heard nothing has nothing to say, which is
      // the real behaviour and the one a screen has to draw.
      final frames = <HeardSoFar>[];
      stream.heard.listen(frames.add);
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(frames, isEmpty);
      await stream.close();
    });

    test('speaks a bilingual meeting with two voices', () async {
      final stream = FakeTranscriptionStream(
        tick: const Duration(milliseconds: 10),
      );
      await stream.open(url: 'wss://x', apiKey: 'k', config: const {});

      final frames = <HeardSoFar>[];
      stream.heard.listen(frames.add);

      stream.send(silence(32));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await stream.finish();

      expect(frames, isNotEmpty);
      final last = frames.last;
      final said = last.settled.map((one) => one.text).join(' ');

      // Both languages, because that is the case this product is for and
      // the one most likely to look wrong.
      expect(said, contains('Habari'));
      expect(said, contains('bridge'));
      expect(
        last.settled.map((one) => one.speakerLabel).toSet(),
        containsAll(<String>['1', '2']),
      );
    });

    test('records the chunks it was handed', () async {
      final stream = FakeTranscriptionStream();
      await stream.open(url: 'wss://x', apiKey: 'k', config: const {});

      stream.send(silence(64));
      stream.send(silence(32));

      expect(stream.chunkSizes, [64, 32]);
      await stream.close();
    });
  });
}

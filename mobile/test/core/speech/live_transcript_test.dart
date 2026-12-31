import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/speech/domain/live_recognition.dart';
import 'package:lifepilot_finance/core/speech/domain/live_transcript.dart';

/// The rule the whole of live transcription rests on: a provisional
/// result replaces, a settled result appends.
///
/// These are a table of cases over a pure value, the way
/// `wallet/expiry.py` and `recurrence.py` are tested, because every
/// awkward case here is a shape the engine can produce and none of them
/// needs a microphone to reproduce.
RecognitionEvent guess(String text) =>
    RecognitionEvent(text: text, isFinal: false);

RecognitionEvent settled(String text) =>
    RecognitionEvent(text: text, isFinal: true);

void main() {
  group('a provisional result replaces rather than accumulating', () {
    test('because appending every guess is how a transcript stutters', () {
      final transcript = LiveTranscript.empty
          .absorb(guess('I spent'))
          .absorb(guess('I spent ten'))
          .absorb(guess('I spent ten thousand'));

      expect(transcript.text, 'I spent ten thousand');
      expect(transcript.settled, isEmpty);
    });

    test('and the guess is not kept once the engine settles', () {
      final transcript = LiveTranscript.empty
          .absorb(guess('I spent ten'))
          .absorb(settled('I spent ten thousand shillings'));

      expect(transcript.partial, '');
      expect(transcript.settled, ['I spent ten thousand shillings']);
      expect(transcript.text, 'I spent ten thousand shillings');
    });
  });

  group('a settled result appends', () {
    test('one entry per utterance, in order', () {
      final transcript = LiveTranscript.empty
          .absorb(settled('Habari ya asubuhi'))
          .absorb(settled('Tuanze mkutano'));

      expect(transcript.settled, ['Habari ya asubuhi', 'Tuanze mkutano']);
      expect(transcript.text, 'Habari ya asubuhi Tuanze mkutano');
    });

    test('but settled silence adds nothing', () {
      // Android emits an empty final result when a session ends with
      // nothing spoken. An empty entry would put a double space in the
      // middle of somebody's sentence.
      final transcript = LiveTranscript.empty
          .absorb(settled('Tuanze'))
          .absorb(settled('   '));

      expect(transcript.settled, ['Tuanze']);
      expect(transcript.text, 'Tuanze');
    });

    test('and settled silence drops the guess that preceded it', () {
      final transcript = LiveTranscript.empty
          .absorb(guess('mmm'))
          .absorb(settled(''));

      expect(transcript.isEmpty, isTrue);
    });

    test('and the engine delivering the same text twice is not two turns', () {
      final transcript = LiveTranscript.empty
          .absorb(settled('Ndiyo'))
          .absorb(settled('Ndiyo'));

      expect(transcript.settled, ['Ndiyo']);
    });
  });

  group('a session boundary loses nothing', () {
    test('an unsettled guess is promoted, because nothing else will', () {
      // The engine timed out mid-sentence. The session that would have
      // settled these words is over.
      final transcript = LiveTranscript.empty
          .absorb(settled('Tumekubaliana'))
          .absorb(guess('bajeti itaongezwa'))
          .endSession();

      expect(transcript.settled, ['Tumekubaliana', 'bajeti itaongezwa']);
      expect(transcript.partial, '');
      expect(transcript.sessions, 1);
    });

    test('an empty guess promotes nothing but still counts the restart', () {
      final transcript =
          LiveTranscript.empty.absorb(settled('Tumekubaliana')).endSession();

      expect(transcript.settled, ['Tumekubaliana']);
      expect(transcript.sessions, 1);
    });

    test('a guess repeating the last settled line is not promoted twice', () {
      final transcript = LiveTranscript.empty
          .absorb(settled('Ndiyo'))
          .absorb(guess('Ndiyo'))
          .endSession();

      expect(transcript.settled, ['Ndiyo']);
    });

    test(
      'words settled before an interruption survive it — §5, the whole point',
      () {
        var transcript = LiveTranscript.empty
            .absorb(settled('Kipengele cha kwanza'))
            .absorb(settled('Kipengele cha pili'));

        // Three restarts in a row, as a phone that keeps timing out in a
        // quiet room would produce.
        transcript = transcript.endSession().endSession().endSession();

        expect(transcript.settled, [
          'Kipengele cha kwanza',
          'Kipengele cha pili',
        ]);
        expect(transcript.sessions, 3);
      },
    );

    test('and a long meeting keeps every utterance', () {
      var transcript = LiveTranscript.empty;

      // Ninety minutes of short utterances with a restart after each,
      // which is the shape of the worst case rather than a round number.
      for (var i = 0; i < 400; i++) {
        transcript = transcript.absorb(settled('utterance $i')).endSession();
      }

      expect(transcript.settled, hasLength(400));
      expect(transcript.settled.first, 'utterance 0');
      expect(transcript.settled.last, 'utterance 399');
      expect(transcript.sessions, 400);
    });
  });

  group('an edit survives the next utterance', () {
    test('because a correction is applied to the settled half', () {
      final corrected = LiveTranscript.empty
          .absorb(settled('I spent ten thousand'))
          .replacedWith(['I spent twelve thousand']);

      final after = corrected.absorb(settled('on lunch'));

      expect(after.settled, ['I spent twelve thousand', 'on lunch']);
    });

    test('and an edit drops blank lines rather than storing them', () {
      final transcript = LiveTranscript.empty.replacedWith([
        'Kwanza',
        '   ',
        'Pili',
      ]);

      expect(transcript.settled, ['Kwanza', 'Pili']);
    });
  });

  test('clearing keeps the restart count and nothing else', () {
    final transcript = LiveTranscript.empty
        .absorb(settled('Habari'))
        .endSession()
        .cleared();

    expect(transcript.isEmpty, isTrue);
    expect(transcript.sessions, 1);
  });
}

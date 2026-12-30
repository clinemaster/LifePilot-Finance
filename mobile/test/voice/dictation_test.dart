import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/voice/domain/dictation.dart';
import 'package:lifepilot_finance/features/voice/domain/speech_session.dart';
import 'package:lifepilot_finance/features/voice/domain/voice_language.dart';

/// Dictation's rules, with no microphone, no socket and no widget.
///
/// Phase 2, §11's *transcript reconciliation tests*. Everything here is a
/// table of cases over pure functions — `joinDictation` and the two getters
/// a screen renders from — because these are the rules a
/// regression would be quietest in: a field that gains a duplicated sentence
/// or loses what somebody typed still looks like a field.
void main() {
  group('joining dictated text onto a field', () {
    test('appends to what is already there, with a space', () {
      expect(
        joinDictation('Lunch at', 'Kariakoo', InsertMode.append),
        'Lunch at Kariakoo',
      );
    });

    test('does not double a space the field already ends with', () {
      expect(
        joinDictation('Lunch at  ', 'Kariakoo', InsertMode.append),
        'Lunch at Kariakoo',
      );
    });

    test('appending into an empty field is just the dictation', () {
      expect(joinDictation('', 'Kariakoo', InsertMode.append), 'Kariakoo');
    });

    test('replace puts the dictation in place of what is there', () {
      expect(
        joinDictation('Lunch at', 'Kariakoo', InsertMode.replace),
        'Kariakoo',
      );
    });

    test('nothing dictated leaves the field exactly as it was', () {
      // §3's *do not erase existing text*, in the one case where erasing
      // would be silent: a cancelled dictation that reached `insert`
      // anyway must not blank somebody's note.
      expect(joinDictation('Lunch at', '', InsertMode.append), 'Lunch at');
      expect(joinDictation('Lunch at', '   ', InsertMode.replace), 'Lunch at');
    });

    test('a newline in the field is kept and not collapsed', () {
      // The field's own text is never reformatted: somebody who typed two
      // paragraphs gets two paragraphs plus a sentence, not one block.
      expect(
        joinDictation('First line\nSecond', 'Third', InsertMode.append),
        'First line\nSecond Third',
      );
    });
  });

  // The group that read a provider's frame lived here. It is gone with
  // the socket: a frame was a vendor's wire shape, and the merge rule it
  // tested — settled apart from provisional, no word twice — is held by
  // `test/core/speech/live_transcript_test.dart` against the engine's own
  // events instead.

  group('what would go into the field', () {
    test('provisional words are never in it', () {
      // The rule §3 and Phase 1's §7 both rest on: a guess the next second
      // may revise must not be treated as settled, and putting one in
      // somebody's note is exactly that.
      const state = DictationState(
        settled: 'Nimelipia umeme',
        provisional: 'elfu',
      );

      expect(state.text, 'Nimelipia umeme');
    });

    test('a correction wins over the transcript', () {
      const state = DictationState(
        settled: 'Nimelipia umeme',
        edited: 'Nimelipia umeme elfu ishirini',
      );

      expect(state.text, 'Nimelipia umeme elfu ishirini');
    });

    test('clearing it to nothing is honoured rather than falling back', () {
      // The difference between *they accepted what was heard* and *they
      // cleared it*, which is why `edited` is nullable rather than empty by
      // default: a fallback here would re-insert a transcript somebody
      // deliberately emptied.
      const state = DictationState(settled: 'Nimelipia umeme', edited: '');

      expect(state.text, isEmpty);
    });

    test('a half-finished dictation still knows it has something to lose', () {
      const state = DictationState(provisional: 'Nime');

      expect(state.text, isEmpty);
      expect(state.hasSomethingToLose, isTrue);
    });
  });

  group('the listening indicator', () {
    test('is true for listening and for nothing else', () {
      // §3's *do not claim recording is active when microphone access has
      // failed*, as a property of the enum rather than of a widget: no
      // other phase can make the dot appear, however a screen is wired.
      for (final phase in DictationPhase.values) {
        expect(
          phase.isCapturing,
          phase == DictationPhase.listening,
          reason: '$phase',
        );
      }
    });

    test('text may only be inserted once there is a settled transcript', () {
      for (final phase in DictationPhase.values) {
        expect(phase.mayInsert, phase == DictationPhase.ready, reason: '$phase');
      }
    });
  });

  group('what the server will take', () {
    test('automatic is unknown, not an empty string', () {
      // The server's vocabulary has four values where a recogniser's has
      // two, and omitting the hint is how an engine is told to detect.
      expect(VoiceLanguage.automatic.speechHint, 'unknown');
      expect(VoiceLanguage.swahili.speechHint, 'sw');
      expect(VoiceLanguage.english.speechHint, 'en');
    });

    test('a server that named no languages is not assumed to refuse any', () {
      const capability = SpeechCapability(isAvailable: true);

      for (final one in VoiceLanguage.values) {
        expect(capability.offers(one), isTrue, reason: '$one');
      }
    });

    test('a server that named some is believed', () {
      const capability = SpeechCapability(
        isAvailable: true,
        languages: ['en'],
      );

      expect(capability.offers(VoiceLanguage.english), isTrue);
      expect(capability.offers(VoiceLanguage.swahili), isFalse);
    });

    test('a spent allowance is not availability', () {
      const capability = SpeechCapability(isAvailable: true, remainingToday: 0);

      expect(capability.isAvailable, isTrue);
      expect(capability.hasAllowanceLeft, isFalse);
    });
  });
}

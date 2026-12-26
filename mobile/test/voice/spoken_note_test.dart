import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/voice/domain/interpreted.dart';
import 'package:lifepilot_finance/features/voice/domain/voice_extraction.dart';
import 'package:lifepilot_finance/features/voice/domain/voice_language.dart';
import 'package:lifepilot_finance/features/voice/data/mock_voice_repository.dart';

/// Speaking a note, and what a spoken sentence turns out to be about.
///
/// Phase 3, §§2, 4 and 5. The **routing** is what these hold: that each
/// sentence reaches the intent it belongs to, and that a reading with a
/// reminder in it carries a time somebody can act on.
///
/// The server's own reading is held by `tests/test_intent.py` and
/// `tests/test_spoken_notes.py` — forty sentences in two languages between
/// them. What a Dart test can add is the other half: that the **mock**
/// agrees with the server about where a sentence goes, because a build with
/// no backend is the build this product is reviewed in, and a mock that
/// routed a reminder to the transaction screen would make that review
/// worthless.
void main() {
  final repository = MockVoiceRepository(
    now: () => DateTime(2026, 12, 16, 9, 30),
  );

  Future<Interpreted> read(String sentence) => repository.interpret(
    VoiceTranscript(text: sentence, language: VoiceLanguage.automatic),
  );

  group('the mock routes a sentence the way the server does', () {
    // Each of these is in `tests/test_intent.py`'s corpus with the same
    // answer. Held on both sides for `tests/test_api_categories.py`'s
    // reason: a mock quietly disagreeing with the server is worse than no
    // mock, because every screen is then reviewed against behaviour that
    // does not ship.
    for (final (sentence, intent) in const [
      ('Remind me to submit the report on Monday', SpokenIntent.reminder),
      ('Nikumbushe kuwasilisha ripoti', SpokenIntent.reminder),
      ('Create a note about the new business idea', SpokenIntent.note),
      ('Remember that I spoke to my manager', SpokenIntent.note),
      ('I spent 45,000 shillings on fuel', SpokenIntent.transaction),
      ('Set a budget of fifty thousand for transport', SpokenIntent.budget),
      ('I want to save 2 million shillings', SpokenIntent.goal),
      ('How much did I spend this month', SpokenIntent.question),
      ('Habari za asubuhi', SpokenIntent.unknown),
    ]) {
      test(sentence, () async {
        expect((await read(sentence)).intent, intent);
      });
    }
  });

  group('what comes back', () {
    test('a note carries a title and every word that was said', () async {
      final answer = await read('Create a note about the new business idea');

      expect(answer.note, isNotNull);
      expect(answer.note!.body, 'Create a note about the new business idea');
      expect(answer.hasDraft, isTrue);
    });

    test('a transaction comes back as the reading the screens already draw',
        () async {
      final answer = await read('I spent 45,000 shillings on fuel');

      expect(answer.transaction, isNotNull);
      expect(answer.hasDraft, isTrue);
    });

    test('a question carries no draft at all', () async {
      // §11: the assistant answers it, through its own endpoint and its own
      // allowance. Nothing is read out of it here — a reader would find an
      // amount in "how much did I spend".
      final answer = await read('How much did I spend this month');

      expect(answer.hasDraft, isFalse);
      expect(answer.intent.isDraft, isFalse);
      expect(answer.transaction, isNull);
      expect(answer.note, isNull);
    });

    test('a sentence it cannot place keeps the words', () async {
      final answer = await read('Habari za asubuhi');

      expect(answer.transcription, 'Habari za asubuhi');
      expect(answer.hasDraft, isFalse);
    });
  });

  group('when a reminder fires', () {
    test('a day with no hour becomes nine in the morning', () {
      // A **product** decision rather than a reading: the server
      // deliberately did not invent an hour, and somewhere has to choose
      // one before a notification can be laid. Nine is the start of a
      // working day, and the confirmation screen shows it.
      const draft = SpokenNoteDraft(
        title: 'Submit the report',
        body: 'Remind me to submit the report on Monday',
        remindOn: null,
      );

      expect(draft.remindWhen, isNull, reason: 'no day, no reminder');

      final onMonday = SpokenNoteDraft(
        title: draft.title,
        body: draft.body,
        remindOn: DateTime(2026, 12, 21),
      );

      expect(onMonday.remindWhen, DateTime(2026, 12, 21, 9));
    });

    test('an hour that was said is the hour that is used', () {
      final draft = SpokenNoteDraft(
        title: 'Call John',
        body: 'Remind me to call John tomorrow at ten in the morning',
        remindOn: DateTime(2026, 12, 17),
        remindAt: const Duration(hours: 10),
      );

      expect(draft.remindWhen, DateTime(2026, 12, 17, 10));
    });

    test('a note with no day has no reminder', () {
      const draft = SpokenNoteDraft(title: 'An idea', body: 'An idea');

      expect(draft.hasReminder, isFalse);
      expect(draft.remindWhen, isNull);
    });
  });

  group('the intent vocabulary', () {
    test('an intent this build does not know is unknown, not an error', () {
      // Additive, like every other unknown value in this app: a newer
      // server that learns a seventh intent must not crash an older build.
      expect(SpokenIntent.fromWire('something_new'), SpokenIntent.unknown);
      expect(SpokenIntent.fromWire(null), SpokenIntent.unknown);
    });

    test('only the six readings are drafts', () {
      for (final one in SpokenIntent.values) {
        expect(
          one.isDraft,
          one != SpokenIntent.question && one != SpokenIntent.unknown,
          reason: '$one',
        );
      }
    });
  });
}

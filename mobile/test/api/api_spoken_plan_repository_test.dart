import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/date_labels.dart';
import 'package:lifepilot_finance/features/budgets/domain/budget.dart';
import 'package:lifepilot_finance/features/voice/data/api_voice_repository.dart';
import 'package:lifepilot_finance/features/voice/domain/voice_extraction.dart';
import 'package:lifepilot_finance/features/voice/domain/voice_language.dart';
import 'package:lifepilot_finance/features/voice/domain/voice_repository.dart';

import 'fake_backend.dart';

/// The contract between the two plan screens and the readers on the
/// server: text out, a suggestion in, and no arithmetic on either side.
///
/// Three things here are not shared with the transaction reader's test,
/// and each is a decision the server made that this side has to agree
/// with rather than re-derive:
///
/// - **`month: null` means a budget that stands every month**, not a
///   missing field. Defaulting it to the current month in the mapping
///   would quietly turn every spoken budget into a one-month one.
/// - **`target_date: null` is not a gap.** A goal with no date is a goal
///   all the same, so unlike a transaction's date it is never filled in
///   with today.
/// - **A goal's name is *placed*, not certain**, and the app reads that
///   from `confidence.name` rather than inferring it from the name being
///   non-empty.
final DateTime today = DateTime(2026, 12, 14, 9, 15);

ApiVoiceRepository repositoryOver(FakeBackend backend) =>
    ApiVoiceRepository(
      client: backend.apiClient(),
      now: () => today,
      // §3's currency. The server prefers one named in the sentence over
      // this, so a fixed code here still exercises both paths.
      currency: () => 'TZS',
    );

VoiceTranscript spoken(
  String text, {
  VoiceLanguage language = VoiceLanguage.automatic,
}) => VoiceTranscript(text: text, language: language);

void main() {
  group('what a budget reading sends', () {
    test('the transcript, the device date, and its own path', () async {
      final backend = FakeBackend()..write(wireSpokenBudget(), status: 200);

      await repositoryOver(
        backend,
      ).extractBudget(spoken('Bajeti ya chakula laki tatu kwa mwezi'));

      final posted = backend.lastWrite;
      expect(posted.method, 'POST');
      expect(posted.url.path, '/api/v1/voice/budgets/extract/');
      expect(
        backend.lastWriteBody['transcription'],
        'Bajeti ya chakula laki tatu kwa mwezi',
      );
      expect(backend.lastWriteBody['today'], '2026-12-14');
    });

    test('a chosen language, and nothing when it is automatic', () async {
      final backend = FakeBackend()..write(wireSpokenBudget(), status: 200);
      final repository = repositoryOver(backend);

      await repository.extractBudget(
        spoken('Bajeti ya chakula', language: VoiceLanguage.swahili),
      );
      expect(backend.lastWriteBody['language'], 'sw');

      await repository.extractBudget(spoken('Food budget 300,000'));
      expect(backend.lastWriteBody.containsKey('language'), isFalse);
    });

    test('nothing at all for an empty transcript', () async {
      final backend = FakeBackend()..write(wireSpokenBudget(), status: 200);

      await expectLater(
        repositoryOver(backend).extractBudget(spoken('   ')),
        throwsA(isA<VoiceFailure>()),
      );
      expect(backend.requests, isEmpty);
    });
  });

  group('what a budget reading returns', () {
    test('the limit, the category and the month', () async {
      final backend = FakeBackend()
        ..write(
          wireSpokenBudget(
            amount: 300000,
            category: 'food',
            categoryLabel: 'Food',
            month: '2026-12',
          ),
          status: 200,
        );

      final read = await repositoryOver(
        backend,
      ).extractBudget(spoken('Bajeti ya chakula laki tatu mwezi huu'));

      expect(read.draft.kind, BudgetKind.category);
      expect(read.draft.limitMinorUnits, 300000);
      expect(read.draft.categoryId, 'food');
      expect(read.draft.categoryLabel, 'Food');
      expect(read.draft.month, '2026-12');
      expect(read.isReadyToSave, isTrue);
    });

    test('a null month stays null, meaning every month', () async {
      final backend = FakeBackend()
        ..write(wireSpokenBudget(month: null), status: 200);

      final read = await repositoryOver(
        backend,
      ).extractBudget(spoken('Bajeti ya chakula laki tatu kwa mwezi'));

      expect(read.draft.month, isNull);
      expect(read.isUncertainAbout(VoiceField.month), isFalse);
      expect(read.isReadyToSave, isTrue);
    });

    test('an overall budget carries no category', () async {
      final backend = FakeBackend()
        ..write(
          wireSpokenBudget(
            budgetType: 'overall',
            category: null,
            categoryLabel: null,
            amount: 2000000,
          ),
          status: 200,
        );

      final read = await repositoryOver(
        backend,
      ).extractBudget(spoken('My total monthly budget is 2 million'));

      expect(read.draft.kind, BudgetKind.overall);
      expect(read.draft.categoryId, isNull);
      expect(read.isReadyToSave, isTrue);
    });

    test('a sentence with no category is still a category budget', () async {
      final backend = FakeBackend()
        ..write(
          wireSpokenBudget(
            category: null,
            categoryLabel: null,
            uncertain: ['category'],
            questions: {'category': 'Please choose a category.'},
          ),
          status: 200,
        );

      final read = await repositoryOver(
        backend,
      ).extractBudget(spoken('Budget 200,000'));

      // D403: not a third kind of budget — a category one whose category
      // has still to be chosen.
      expect(read.draft.kind, BudgetKind.category);
      expect(read.draft.categoryId, isNull);
      expect(read.isUncertainAbout(VoiceField.category), isTrue);
      expect(read.isReadyToSave, isFalse);
      expect(read.needsReview, [VoiceField.category]);
    });

    test('an unreadable budget_type falls back to a category one', () async {
      final backend = FakeBackend()
        ..write(wireSpokenBudget(budgetType: 'sideways'), status: 200);

      final read = await repositoryOver(
        backend,
      ).extractBudget(spoken('Bajeti ya chakula'));

      expect(read.draft.kind, BudgetKind.category);
    });
  });

  group('what a goal reading returns', () {
    test('the name, the target and the deadline', () async {
      final backend = FakeBackend()..write(wireSpokenGoal(), status: 200);

      final read = await repositoryOver(
        backend,
      ).extractGoal(spoken('Save two million for a car within 12 months'));

      expect(read.draft.name, 'a car');
      expect(read.draft.targetMinorUnits, 2000000);
      expect(read.draft.targetDate, DateTime(2027, 12, 14));
      expect(read.isReadyToSave, isTrue);
    });

    test('a null target_date stays null, and is not today', () async {
      final backend = FakeBackend()
        ..write(wireSpokenGoal(targetDate: null), status: 200);

      final read = await repositoryOver(
        backend,
      ).extractGoal(spoken('Save 400,000 for the pikipiki'));

      // A transaction's date defaults to today when the server does not
      // say. A goal's deadline must not: "when I can" is a real answer.
      expect(read.draft.targetDate, isNull);
      expect(read.isUncertainAbout(VoiceField.deadline), isFalse);
      expect(read.isReadyToSave, isTrue);
    });

    test('a found name is placed rather than certain', () async {
      final backend = FakeBackend()..write(wireSpokenGoal(), status: 200);

      final read = await repositoryOver(
        backend,
      ).extractGoal(spoken('Save two million for a car'));

      expect(read.nameWasPlaced, isTrue);
      expect(read.isUncertainAbout(VoiceField.name), isFalse);
      // Placed and still saveable: the screen marks the field, it does
      // not block the button.
      expect(read.isReadyToSave, isTrue);
    });

    test('and placed is read from the server, not guessed', () async {
      final backend = FakeBackend()
        ..write(
          wireSpokenGoal(
            name: 'Emergency fund',
            // A server that called the name certain is believed, even
            // though the name is non-empty — this class does no
            // reasoning of its own.
            uncertain: [],
          )..['confidence'] = {
            'overall': 'high',
            'name': 'high',
            'target': 'high',
            'deadline': 'high',
          },
          status: 200,
        );

      final read = await repositoryOver(
        backend,
      ).extractGoal(spoken('Save 500,000 for an emergency fund'));

      expect(read.draft.name, 'Emergency fund');
      expect(read.nameWasPlaced, isFalse);
    });

    test('a sentence that named nothing asks for a name', () async {
      final backend = FakeBackend()
        ..write(
          wireSpokenGoal(
            name: '',
            targetDate: null,
            uncertain: ['name'],
            questions: {'name': 'Please check what this goal is called.'},
          ),
          status: 200,
        );

      final read = await repositoryOver(
        backend,
      ).extractGoal(spoken('Save two hundred thousand'));

      expect(read.draft.name, '');
      expect(read.isUncertainAbout(VoiceField.name), isTrue);
      expect(read.isReadyToSave, isFalse);
      expect(
        read.questionFor(VoiceField.name, DateLabels.fallback.strings),
        'Please check what this goal is called.',
      );
    });

    test('a deadline that was said and not placed is marked', () async {
      final backend = FakeBackend()
        ..write(
          wireSpokenGoal(targetDate: null, uncertain: ['deadline']),
          status: 200,
        );

      final read = await repositoryOver(
        backend,
      ).extractGoal(spoken('Save 2 million for a car, eventually'));

      expect(read.draft.targetDate, isNull);
      expect(read.isUncertainAbout(VoiceField.deadline), isTrue);
      // The target is fine, so this is still saveable — the date is
      // optional, and the mark is there to be looked at.
      expect(read.isReadyToSave, isTrue);
    });
  });

  group('refusals reach the user as sentences', () {
    for (final (label, path, read) in [
      (
        'a budget',
        '/api/v1/voice/budgets/extract/',
        (ApiVoiceRepository r) => r.extractBudget(spoken('something')),
      ),
      (
        'a goal',
        '/api/v1/voice/goals/extract/',
        (ApiVoiceRepository r) => r.extractGoal(spoken('something')),
      ),
    ]) {
      test('$label: a field refusal shows the field sentence', () async {
        final backend = FakeBackend()
          ..write({
            'transcription': ['There is nothing here to read.'],
          }, status: 400);

        await expectLater(
          read(repositoryOver(backend)),
          throwsA(
            isA<VoiceFailure>().having(
              (failure) => failure.message,
              'message',
              'There is nothing here to read.',
            ),
          ),
        );
        expect(backend.lastWrite.url.path, path);
      });

      test('$label: an unreachable server says so, not a status code', () async {
        final backend = FakeBackend.unreachable();

        await expectLater(
          read(repositoryOver(backend)),
          throwsA(
            isA<VoiceFailure>().having(
              (failure) => failure.message,
              'message',
              isNot(contains('500')),
            ),
          ),
        );
      });
    }
  });

  group('neither of them is a transaction reader', () {
    test('the three readings use three paths', () async {
      final backend = FakeBackend()
        ..write(wireExtraction(), status: 200)
        ..write(wireSpokenBudget(), status: 200)
        ..write(wireSpokenGoal(), status: 200);
      final repository = repositoryOver(backend);

      await repository.extract(spoken('I spent ten thousand on food'));
      final first = backend.lastWrite.url.path;
      await repository.extractBudget(spoken('Food budget 300,000'));
      final second = backend.lastWrite.url.path;
      await repository.extractGoal(spoken('Save 400,000 for a car'));
      final third = backend.lastWrite.url.path;

      expect({first, second, third}.length, 3);
    });
  });
}

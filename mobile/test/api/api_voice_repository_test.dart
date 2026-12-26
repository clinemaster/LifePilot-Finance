import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/date_labels.dart';
import 'package:lifepilot_finance/features/transactions/domain/transaction.dart';
import 'package:lifepilot_finance/features/voice/data/api_voice_repository.dart';
import 'package:lifepilot_finance/features/voice/domain/voice_extraction.dart';
import 'package:lifepilot_finance/features/voice/domain/voice_language.dart';
import 'package:lifepilot_finance/features/voice/domain/voice_repository.dart';

import 'fake_backend.dart';

/// The contract between the voice screen and the reader on the server:
/// text out, a suggestion in, and no arithmetic on either side.
final DateTime today = DateTime(2026, 11, 26, 15, 30);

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
  test('the account currency is sent with the sentence', () async {
    // Phase 3, §3: *do not assume all spoken amounts are in TZS.* The
    // server has taken a `currency` since Release 2 Phase L and this app
    // sent none, so a Kenyan account's "I spent forty five thousand" came
    // back as shillings whatever the profile said. What the sentence names
    // still wins server-side; this is only about what the profile
    // contributes when the sentence names nothing.
    //
    // `wireExtraction()` rather than a hand-written body: the first version
    // of this test spelled one out and got `questions` wrong, which is the
    // drift `tests/test_app_contract.py` exists to catch.
    final backend = FakeBackend()..write(wireExtraction(), status: 200);

    final repository = ApiVoiceRepository(
      client: backend.apiClient(),
      now: () => today,
      currency: () => 'KES',
    );

    await repository.extract(spoken('I spent forty five thousand'));

    expect(backend.lastBody['currency'], 'KES');
  });

  group('what it sends', () {
    test('the transcript and the device date', () async {
      final backend = FakeBackend()..write(wireExtraction(), status: 200);

      await repositoryOver(
        backend,
      ).extract(spoken('I spent ten thousand shillings on food'));

      final posted = backend.lastWrite;
      expect(posted.method, 'POST');
      expect(posted.url.path, '/api/v1/voice/transactions/extract/');
      expect(
        backend.lastWriteBody['transcription'],
        'I spent ten thousand shillings on food',
      );
      expect(backend.lastWriteBody['today'], '2026-11-26');
    });

    test('a chosen language goes as its subtag', () async {
      final backend = FakeBackend()..write(wireExtraction(), status: 200);

      await repositoryOver(backend).extract(
        spoken('nimetumia elfu kumi', language: VoiceLanguage.swahili),
      );

      expect(backend.lastWriteBody['language'], 'sw');
    });

    test('automatic sends none, and lets the server decide', () async {
      final backend = FakeBackend()..write(wireExtraction(), status: 200);

      await repositoryOver(backend).extract(spoken('nimetumia elfu kumi'));

      expect(backend.lastWriteBody.containsKey('language'), isFalse);
    });

    test('no audio is ever posted', () async {
      final backend = FakeBackend()..write(wireExtraction(), status: 200);

      await repositoryOver(backend).extract(spoken('I spent ten thousand'));

      // The phone's own recogniser turned speech into words; only the
      // words travel. Nothing here can carry a recording.
      for (final key in backend.lastWriteBody.keys) {
        expect(key, isNot(anyOf('audio', 'recording', 'file', 'sample')));
      }
      expect(backend.lastWriteBody.values.whereType<List>(), isEmpty);
    });

    test('an empty transcript is refused without a round trip', () async {
      final backend = FakeBackend();

      await expectLater(
        repositoryOver(backend).extract(spoken('   ')),
        throwsA(isA<VoiceFailure>()),
      );
      expect(backend.requests, isEmpty);
    });
  });

  group('what it reads back', () {
    test('every field arrives worked out', () async {
      final backend = FakeBackend()
        ..write(
          wireExtraction(
            type: 'expense',
            amount: 45000,
            category: 'transport',
            categoryLabel: 'Transport',
            date: '2026-11-25',
            description: 'Mafuta',
          ),
          status: 200,
        );

      final extraction = await repositoryOver(
        backend,
      ).extract(spoken('nimenunua mafuta kwa elfu arobaini na tano'));

      final draft = extraction.draft;
      expect(draft.type, TransactionType.expense);
      // 45,000 was worked out in Python. Nothing here multiplied
      // anything by a thousand.
      expect(draft.magnitudeMinorUnits, 45000);
      expect(draft.categoryId, 'transport');
      expect(draft.categoryLabel, 'Transport');
      expect(draft.date, DateTime(2026, 11, 25));
      expect(draft.description, 'Mafuta');
    });

    test('income comes back on the other side of the ledger', () async {
      final backend = FakeBackend()
        ..write(
          wireExtraction(type: 'income', category: 'salary', amount: 1000000),
          status: 200,
        );

      final extraction = await repositoryOver(
        backend,
      ).extract(spoken('nimepokea mshahara wa milioni moja'));

      expect(extraction.draft.type, TransactionType.income);
      expect(extraction.draft.magnitudeMinorUnits, 1000000);
    });

    test('the uncertain fields are the server verdict', () async {
      final backend = FakeBackend()
        ..write(
          wireExtraction(
            amount: null,
            category: null,
            categoryLabel: null,
            uncertain: ['amount', 'category'],
          ),
          status: 200,
        );

      final extraction = await repositoryOver(
        backend,
      ).extract(spoken('nimelipia umeme leo'));

      expect(extraction.isUncertainAbout(VoiceField.amount), isTrue);
      expect(extraction.isUncertainAbout(VoiceField.category), isTrue);
      expect(extraction.isUncertainAbout(VoiceField.type), isFalse);
      // And it is therefore not ready to save.
      expect(extraction.isReadyToSave, isFalse);
    });

    test('a missing amount is null, never zero', () async {
      final backend = FakeBackend()
        ..write(
          wireExtraction(amount: null, uncertain: ['amount']),
          status: 200,
        );

      final extraction = await repositoryOver(
        backend,
      ).extract(spoken('nimelipia umeme leo'));

      // Zero would be a figure the user might not look twice at.
      expect(extraction.draft.magnitudeMinorUnits, isNull);
    });

    test('the questions come from the server', () async {
      final backend = FakeBackend()
        ..write(
          wireExtraction(
            amount: null,
            uncertain: ['amount'],
            questions: {'amount': 'How much was it?'},
          ),
          status: 200,
        );

      final extraction = await repositoryOver(
        backend,
      ).extract(spoken('nimelipia umeme'));

      expect(extraction.questionFor(VoiceField.amount, DateLabels.fallback.strings), 'How much was it?');
    });

    test('a field with no sentence falls back to the app wording', () async {
      final backend = FakeBackend()
        ..write(wireExtraction(uncertain: ['date']), status: 200);

      final extraction = await repositoryOver(
        backend,
      ).extract(spoken('last week I spent ten thousand'));

      expect(
        extraction.questionFor(VoiceField.date, DateLabels.fallback.strings),
        VoiceField.date.question(DateLabels.fallback.strings),
      );
    });

    test('warnings are carried, not dropped', () async {
      final backend = FakeBackend()
        ..write(
          wireExtraction(warnings: ['Please check which currency you meant.']),
          status: 200,
        );

      final extraction = await repositoryOver(
        backend,
      ).extract(spoken('I spent fifty dollars and ten pounds'));

      expect(extraction.warnings, ['Please check which currency you meant.']);
    });

    test('the language the server read is reported back', () async {
      final backend = FakeBackend()
        ..write(wireExtraction(language: 'sw'), status: 200);

      final extraction = await repositoryOver(
        backend,
      ).extract(spoken('nimetumia elfu kumi kwa chakula'));

      expect(extraction.transcript.language, VoiceLanguage.swahili);
    });

    test('whether the text left the server is disclosed', () async {
      final backend = FakeBackend()
        ..write(wireExtraction(textLeftServer: true), status: 200);

      final extraction = await repositoryOver(
        backend,
      ).extract(spoken('I spent ten thousand'));

      expect(extraction.textLeftServer, isTrue);
    });

    test('the default reader keeps the text on the server', () async {
      final backend = FakeBackend()..write(wireExtraction(), status: 200);

      final extraction = await repositoryOver(
        backend,
      ).extract(spoken('I spent ten thousand'));

      expect(extraction.textLeftServer, isFalse);
    });
  });

  group('failures', () {
    test('a refusal surfaces the sentence the server wrote', () async {
      final backend = FakeBackend()
        ..write({
          'transcription': ['There is nothing here to read.'],
        }, status: 400);

      await expectLater(
        repositoryOver(backend).extract(spoken('...')),
        throwsA(
          predicate(
            (e) => '$e'.contains('nothing here to read'),
            'carries the reason',
          ),
        ),
      );
    });

    test('an unreachable server offers the keyboard', () async {
      final backend = FakeBackend.unreachable();

      await expectLater(
        repositoryOver(backend).extract(spoken('I spent ten thousand')),
        throwsA(
          predicate(
            (e) => '$e'.contains('type the transaction instead'),
            'tells the user what they can still do',
          ),
        ),
      );
    });

    test('a reader that is not configured is not fatal', () async {
      final backend = FakeBackend()
        ..write({
          'detail': 'Voice extraction is not configured on this server.',
        }, status: 503);

      await expectLater(
        repositoryOver(backend).extract(spoken('I spent ten thousand')),
        throwsA(isA<Exception>()),
      );
    });
  });
}

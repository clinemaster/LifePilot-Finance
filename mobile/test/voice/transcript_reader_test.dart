import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/budgets/domain/budget.dart';
import 'package:lifepilot_finance/features/transactions/domain/transaction.dart';
import 'package:lifepilot_finance/features/transactions/domain/transaction_category.dart';
import 'package:lifepilot_finance/features/voice/data/transcript_reader.dart';
import 'package:lifepilot_finance/features/voice/domain/spoken_plan.dart';
import 'package:lifepilot_finance/features/voice/domain/voice_extraction.dart';
import 'package:lifepilot_finance/features/voice/domain/voice_language.dart';

final DateTime today = DateTime(2026, 11, 26, 15, 30);

VoiceExtraction read(
  String text, {
  VoiceLanguage language = VoiceLanguage.swahili,
}) => TranscriptReader.read(
  VoiceTranscript(text: text, language: language),
  today,
);

SpokenBudget readBudget(
  String text, {
  VoiceLanguage language = VoiceLanguage.swahili,
  DateTime? now,
}) => TranscriptReader.readBudget(
  VoiceTranscript(text: text, language: language),
  now ?? today,
);

SpokenGoal readGoal(
  String text, {
  VoiceLanguage language = VoiceLanguage.swahili,
  DateTime? now,
}) => TranscriptReader.readGoal(
  VoiceTranscript(text: text, language: language),
  now ?? today,
);

void main() {
  group('which way the money went', () {
    for (final sentence in [
      'Nimetumia shilingi elfu kumi kwa chakula',
      'Nimelipa elfu tano ya nauli',
      'Nimenunua groceries kwa elfu arobaini na tano',
      'I spent ten thousand shillings on food',
      'I paid five thousand for transport',
    ]) {
      test('"$sentence" is money out', () {
        expect(read(sentence).draft.type, TransactionType.expense);
      });
    }

    for (final sentence in [
      'Nimepokea mshahara wa milioni moja',
      'I received one million shillings as salary',
    ]) {
      test('"$sentence" is money in', () {
        expect(read(sentence).draft.type, TransactionType.income);
      });
    }

    test('a sentence with no verb leaves the side unknown', () {
      // Kiswahili carries the direction in the verb, so without one
      // there is nothing to read — and guessing "expense" because most
      // transactions are would be a guess about someone's money.
      final extraction = read('elfu kumi chakula');

      expect(extraction.draft.type, isNull);
      expect(extraction.isUncertainAbout(VoiceField.type), isTrue);
    });
  });

  group('amounts', () {
    for (final (sentence, expected) in [
      // Kiswahili puts the scale word first: "thousand ten" is 10,000.
      ('Nimetumia shilingi elfu kumi kwa chakula', 10000),
      ('Nimelipa elfu tano ya nauli', 5000),
      ('Leo nimelipia umeme shilingi elfu ishirini', 20000),
      ('Nimenunua groceries kwa elfu arobaini na tano', 45000),
      ('Nimepokea mshahara wa milioni moja', 1000000),
      ('Nimetumia laki mbili kwa kodi', 200000),
      ('Nimelipa mia tano ya chai', 500),
      // English puts it last.
      ('I spent ten thousand shillings on food', 10000),
      ('I paid five thousand for transport', 5000),
      ('I received one million shillings as salary', 1000000),
      ('I paid twenty thousand for electricity today', 20000),
      ('I spent forty-five thousand on groceries', 45000),
      // Digits, however they were written down.
      ('Nimetumia 10000 kwa chakula', 10000),
      ('I spent 45,000 on groceries', 45000),
    ]) {
      test('"$sentence" is $expected', () {
        expect(read(sentence).draft.magnitudeMinorUnits, expected);
      });
    }

    test('a sentence with no amount leaves it empty and marked', () {
      // The one field that must never be guessed: a wrong category is a
      // tap to fix, a wrong amount is wrong money.
      final extraction = read('Nimelipia umeme leo');

      expect(extraction.draft.magnitudeMinorUnits, isNull);
      expect(extraction.isUncertainAbout(VoiceField.amount), isTrue);
      expect(extraction.isReadyToSave, isFalse);
    });

    test('a correction changes the amount', () {
      // The whole point of letting someone edit the transcript.
      expect(
        read('Nimetumia elfu kumi kwa chakula').draft.magnitudeMinorUnits,
        10000,
      );
      expect(
        read('Nimetumia elfu ishirini kwa chakula').draft.magnitudeMinorUnits,
        20000,
      );
    });
  });

  group('categories', () {
    for (final (sentence, id) in [
      ('Nimetumia elfu kumi kwa chakula', 'food'),
      ('Nimelipa elfu tano ya nauli', 'transport'),
      ('Leo nimelipia umeme elfu ishirini', 'utilities'),
      ('Nimelipa laki tatu ya kodi', 'housing'),
      ('Nimetumia elfu kumi kwa dawa', 'health'),
      ('I spent ten thousand on food', 'food'),
      ('I paid five thousand for transport', 'transport'),
      ('I paid twenty thousand for electricity', 'utilities'),
    ]) {
      test('"$sentence" files under $id', () {
        expect(read(sentence).draft.categoryId, id);
      });
    }

    test('income words map to income categories', () {
      final extraction = read('Nimepokea mshahara wa milioni moja');

      expect(extraction.draft.categoryId, 'salary');
      expect(extraction.draft.type, TransactionType.income);
    });

    test('a category word from the wrong side is not used', () {
      // "Salary" in a sentence about spending says nothing about where
      // the money went.
      final extraction = read('Nimetumia elfu kumi kwa mshahara');

      expect(extraction.draft.categoryId, isNull);
      expect(extraction.isUncertainAbout(VoiceField.category), isTrue);
    });

    test('an unrecognised thing leaves the category for the user', () {
      final extraction = read('Nimetumia elfu kumi kwa kitu fulani');

      expect(extraction.draft.categoryId, isNull);
      expect(extraction.needsReview, contains(VoiceField.category));
    });

    test("the user's own word becomes the description", () {
      // "Groceries" is more use in the list than "Food", which the
      // category already says.
      final extraction = read('Nimenunua groceries kwa elfu arobaini');

      // The key, not a name: the review screen writes the name in
      // whichever language the user reads.
      expect(extraction.draft.categoryId, 'food');
      expect(extraction.draft.description, 'Groceries');
    });

    test('a word that only repeats the category is not a description', () {
      expect(read('I spent ten thousand on food').draft.description, '');
    });
  });

  group('dates', () {
    test('leo and today are today', () {
      expect(
        read('Leo nimelipia umeme elfu ishirini').draft.date,
        DateTime(2026, 11, 26),
      );
      expect(
        read('I paid twenty thousand for electricity today').draft.date,
        DateTime(2026, 11, 26),
      );
    });

    test('jana and yesterday are the day before', () {
      expect(
        read('Jana nimetumia elfu kumi kwa chakula').draft.date,
        DateTime(2026, 11, 25),
      );
      expect(
        read('Yesterday I spent ten thousand on food').draft.date,
        DateTime(2026, 11, 25),
      );
    });

    test('juzi is two days back', () {
      expect(
        read('Juzi nimelipa elfu tano ya nauli').draft.date,
        DateTime(2026, 11, 24),
      );
    });

    test('no mention of a day means today, and is not flagged', () {
      final extraction = read('Nimetumia elfu kumi kwa chakula');

      expect(extraction.draft.date, DateTime(2026, 11, 26));
      expect(extraction.isUncertainAbout(VoiceField.date), isFalse);
    });

    test('a day named but not pinned down is flagged, not assumed', () {
      // "Last week" is a real thing to say and an impossible thing to
      // file, so it is asked about rather than quietly filed as today.
      final extraction = read('Wiki iliyopita nimetumia elfu kumi kwa chakula');

      expect(extraction.isUncertainAbout(VoiceField.date), isTrue);
      expect(extraction.draft.date, DateTime(2026, 11, 26));
    });
  });

  group('the whole sentence', () {
    test('a complete one needs no review', () {
      final extraction = read('Nimetumia shilingi elfu kumi kwa chakula');

      expect(extraction.draft.type, TransactionType.expense);
      expect(extraction.draft.magnitudeMinorUnits, 10000);
      expect(extraction.draft.categoryId, 'food');
      expect(extraction.uncertain, isEmpty);
      expect(extraction.isReadyToSave, isTrue);
    });

    test('an incomplete one is never ready to save', () {
      for (final sentence in [
        'Nimelipia umeme leo',
        'elfu kumi chakula',
        'Nimetumia elfu kumi',
      ]) {
        expect(
          read(sentence).isReadyToSave,
          isFalse,
          reason: '"$sentence" should need review',
        );
      }
    });

    test('nothing at all is all unknown rather than a default transaction', () {
      final extraction = read('');

      expect(extraction.draft.type, isNull);
      expect(extraction.draft.magnitudeMinorUnits, isNull);
      expect(extraction.draft.categoryId, isNull);
      expect(extraction.isReadyToSave, isFalse);
    });

    test('a mixed-language sentence is read the same way', () {
      // Mixing English nouns into Kiswahili is the normal case in the
      // launch market, not an edge one.
      final extraction = read('Nimelipa elfu kumi kwa transport');

      expect(extraction.draft.type, TransactionType.expense);
      expect(extraction.draft.magnitudeMinorUnits, 10000);
      expect(extraction.draft.categoryId, 'transport');
    });

    test('amounts are positive magnitudes, whichever way the money went', () {
      // The sign is the type's job, exactly as on the form — a draft
      // never carries a signed amount.
      for (final sentence in [
        'Nimetumia elfu kumi kwa chakula',
        'Nimepokea mshahara wa milioni moja',
      ]) {
        expect(
          read(sentence).draft.magnitudeMinorUnits,
          greaterThan(0),
          reason: sentence,
        );
      }
    });
  });

  group('every spoken word points somewhere a picker offers', () {
    test('no keyword files under a retired category', () {
      // The class rather than the case, and it has already fired once:
      // ten of these pointed at `bills` after Phase E retired that id,
      // so this reader filed a category no picker could show back — on
      // the one screen whose whole purpose is to be corrected.
      //
      // This is the **third** keyword map over one taxonomy.
      // `categorize.py` and `voice._CATEGORY_WORDS` are the other two,
      // and `tests/test_api_voice_plans.py` holds those.
      final stranded = <String, String>{};

      TranscriptReader.categoryWords.forEach((word, id) {
        final found =
            TransactionCategories.find(id, TransactionType.expense) ??
            TransactionCategories.find(id, TransactionType.income);
        if (found == null || found.retired) stranded[word] = id;
      });

      expect(
        stranded,
        isEmpty,
        reason:
            'a spoken word maps to a category no picker offers, so a form '
            'cannot show it back to the user',
      );
    });
  });

  group('who it was paid to', () {
    // Release 2 Phase G, and this reader is held to the server's by
    // `tests/test_api_payment_details.py` — the markers and the lookahead
    // are compared across the two. What is checked here is the behaviour
    // those settings produce, because a mock that reads a sentence
    // differently from the server makes every screen reviewed in a build
    // with no backend reviewed against something that does not ship.

    test('a capitalised name after a marker is the merchant', () {
      expect(read('Nimetumia elfu tano kwa mafuta kutoka Puma').draft.merchant,
          'Puma');
      expect(
        read('I paid 50,000 for groceries at Shoppers Supermarket').draft.merchant,
        'Shoppers Supermarket',
      );
    });

    test('a common noun after a marker is not', () {
      // Risk R113's five, which a word list could never have finished
      // enumerating. All of them produced a merchant before the capital
      // letter was the rule.
      for (final sentence in [
        'I spent 50,000 at the end of the month on food',
        'I get 5,000 from time to time',
        'I spent 20,000 on lunch at work',
        'I spent 10,000 on transport to town',
        'Nimetumia elfu tano kwa nauli kutoka nyumbani',
      ]) {
        expect(read(sentence).draft.merchant, '', reason: sentence);
      }
    });

    test('nobody named one, so there is nothing to ask about', () {
      final extraction = read('Nimetumia elfu ishirini kwa chakula');

      expect(extraction.draft.merchant, '');
      expect(extraction.uncertain, isNot(contains(VoiceField.description)));
    });

    test('a name survives a payment method being taken out first', () {
      // The defect the forty-sentence corpus missed, because sentences
      // people say do not cross two features on purpose: the method's
      // words leave before the merchant is read, and the capitals have to
      // leave with them or they point at the wrong word.
      final extraction = read('I spent 15,000 on fuel at Puma using cash');

      expect(extraction.draft.merchant, 'Puma');
      expect(extraction.draft.paymentMethodId, 'cash');
    });

    test('a name behind an associative particle is reached', () {
      // R114. A common noun, a particle that carries no meaning of its
      // own, and the name -- "duka la Kariakoo", "shule ya Mlimani".
      expect(
        read('Nimenunua nguo kwenye duka la Kariakoo').draft.merchant,
        'Kariakoo',
      );
      expect(
        read('Nimelipa ada kwenye shule ya Mlimani').draft.merchant,
        'Mlimani',
      );
    });

    test('but the step does not reach into the next clause', () {
      // English's "of" is deliberately not a particle, and it is what
      // stops this reaching a capital further along.
      expect(
        read('I spent 50,000 at the end of the month on food').draft.merchant,
        '',
      );
      expect(read('Nimelipa kwa elfu tano Puma').draft.merchant, '');
    });

    test('a lowercase name reads as no merchant, not a wrong one', () {
      expect(read('I spent 15,000 on fuel at puma').draft.merchant, '');
    });
  });

  group('budgets', () {
    for (final (sentence, limit, category) in [
      ('Bajeti ya chakula laki tatu kwa mwezi', 300000, 'food'),
      ('Weka bajeti ya elfu hamsini kwa usafiri', 50000, 'transport'),
      ('Bajeti ya umeme elfu arobaini kwa mwezi', 40000, 'utilities'),
      ('Bajeti ya kodi laki nne mwezi huu', 400000, 'housing'),
    ]) {
      test('$sentence is $limit on $category', () {
        final spoken = readBudget(sentence);
        expect(spoken.draft.limitMinorUnits, limit);
        expect(spoken.draft.categoryId, category);
      });
    }

    test('a span never joins the limit', () {
      // The defect this ordering exists for: a duration is numbers, and
      // the amount reader adds up the number groups it finds.
      expect(
        readBudget('Weka bajeti ya laki tatu kwa miezi sita')
            .draft
            .limitMinorUnits,
        300000,
      );
    });

    test('a qualified month is a month, not a count of months', () {
      final spoken = readBudget('Bajeti ya kodi laki nne mwezi huu');

      expect(spoken.draft.limitMinorUnits, 400000);
      expect(spoken.draft.month, '2026-11');
    });

    test('silence about the month means every month', () {
      final spoken = readBudget('Bajeti ya chakula laki tatu kwa mwezi');

      expect(spoken.draft.month, isNull);
      expect(spoken.isUncertainAbout(VoiceField.month), isFalse);
    });

    test('next month is read', () {
      expect(
        readBudget('Bajeti ya chakula laki tatu mwezi ujao').draft.month,
        '2026-12',
      );
    });

    test('jumla makes it an overall budget with no category', () {
      final spoken = readBudget('Bajeti ya jumla ya milioni mbili kwa mwezi');

      expect(spoken.draft.kind, BudgetKind.overall);
      expect(spoken.draft.categoryId, isNull);
      expect(spoken.isUncertainAbout(VoiceField.category), isFalse);
    });

    test('no category named is a category budget that asks', () {
      final spoken = readBudget('Weka bajeti ya laki mbili');

      expect(spoken.draft.kind, BudgetKind.category);
      expect(spoken.draft.categoryId, isNull);
      expect(spoken.isUncertainAbout(VoiceField.category), isTrue);
      expect(spoken.isReadyToSave, isFalse);
    });
  });

  group('goals', () {
    for (final (sentence, name, target) in [
      ('Nataka kuweka akiba laki tano kwa ajili ya gari', 'gari', 500000),
      ('Lengo la milioni mbili kwa ajili ya nyumba', 'nyumba', 2000000),
      ('Kuweka akiba laki tano kwa ada ya shule', 'ada ya shule', 500000),
    ]) {
      test('$sentence is $name for $target', () {
        final spoken = readGoal(sentence);
        expect(spoken.draft.name.toLowerCase(), name);
        expect(spoken.draft.targetMinorUnits, target);
      });
    }

    test('a name keeps the middle of the phrase and loses the edges', () {
      // Edges only. *ya* is structural in front of an amount and part of
      // the phrase inside a name, and a word list applied anywhere in
      // the sentence cannot tell those apart.
      expect(
        readGoal('Kuweka akiba laki tano kwa ada ya shule').draft.name,
        'ada ya shule',
      );
    });

    test('a name is never invented', () {
      const sentence = 'Nataka kuweka akiba laki tano kwa ajili ya gari';
      final words = readGoal(sentence).draft.name.toLowerCase().split(' ');
      for (final word in words) {
        expect(sentence.toLowerCase(), contains(word));
      }
    });

    test('a sentence that named nothing leaves it empty and asks', () {
      final spoken = readGoal('Kuweka akiba ya laki tano');

      expect(spoken.draft.name, '');
      expect(spoken.isUncertainAbout(VoiceField.name), isTrue);
      expect(spoken.nameWasPlaced, isFalse);
      expect(spoken.isReadyToSave, isFalse);
    });

    test('a found name is placed, and still saveable', () {
      final spoken = readGoal(
        'Nataka kuweka akiba laki tano kwa ajili ya gari',
      );

      expect(spoken.nameWasPlaced, isTrue);
      expect(spoken.isUncertainAbout(VoiceField.name), isFalse);
      expect(spoken.isReadyToSave, isTrue);
    });

    for (final (span, expected) in [
      ('kwa miezi sita', '2027-05-26'),
      ('kwa mwaka mmoja', '2027-11-26'),
      ('kwa miaka miwili', '2028-11-26'),
      ('kwa miezi minane', '2027-07-26'),
      ('ndani ya miezi kumi na mbili', '2027-11-26'),
    ]) {
      test('$span is a deadline of $expected', () {
        final read = readGoal('Nataka kuweka akiba laki tano kwa gari $span');
        expect(
          read.draft.targetDate?.toIso8601String().substring(0, 10),
          expected,
        );
      });
    }

    test('a month-end anchor is clamped into its month', () {
      final read = readGoal(
        'Nataka kuweka akiba laki tano kwa gari kwa mwezi mmoja',
        now: DateTime(2027, 1, 31),
      );

      expect(
        read.draft.targetDate?.toIso8601String().substring(0, 10),
        '2027-02-28',
      );
    });

    test('a rhythm is not a deadline', () {
      final read = readGoal(
        'Nataka kuweka akiba elfu hamsini kila mwezi kwa ajili ya bima',
      );

      expect(read.draft.targetDate, isNull);
      expect(read.isUncertainAbout(VoiceField.deadline), isFalse);
    });

    test('silence about a deadline is not uncertainty', () {
      final read = readGoal(
        'Nataka kuweka akiba laki tano kwa ajili ya gari',
      );

      expect(read.draft.targetDate, isNull);
      expect(read.isUncertainAbout(VoiceField.deadline), isFalse);
      expect(read.isReadyToSave, isTrue);
    });

    test('but one that was said and not placed is', () {
      final read = readGoal(
        'Nataka kuweka akiba laki tano kwa ajili ya gari, baadaye',
      );

      expect(read.draft.targetDate, isNull);
      expect(read.isUncertainAbout(VoiceField.deadline), isTrue);
      expect(read.draft.name.toLowerCase(), isNot(contains('baadaye')));
    });

    test('a span never joins the target', () {
      expect(
        readGoal('Nataka kuweka akiba laki tano kwa gari kwa miezi sita')
            .draft
            .targetMinorUnits,
        500000,
      );
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/date_labels.dart';
import 'package:lifepilot_finance/features/onboarding/domain/profile_validator.dart';

void main() {
  group('name validation', () {
    test('accepts an ordinary name', () {
      expect(ProfileValidator.name(DateLabels.fallback.strings, 'Amina Hassan'), isNull);
    });

    test('accepts names with marks and non-Latin scripts', () {
      // The letter check uses a Unicode property, not A-Z. Getting this
      // wrong would reject a large share of the launch market's names.
      expect(ProfileValidator.name(DateLabels.fallback.strings, 'Zoë'), isNull);
      expect(ProfileValidator.name(DateLabels.fallback.strings, 'Søren'), isNull);
      expect(ProfileValidator.name(DateLabels.fallback.strings, '李雷'), isNull);
    });

    test('rejects empty and whitespace-only input', () {
      expect(ProfileValidator.name(DateLabels.fallback.strings, ''), isNotNull);
      expect(ProfileValidator.name(DateLabels.fallback.strings, null), isNotNull);
      expect(ProfileValidator.name(DateLabels.fallback.strings, '   '), isNotNull);
    });

    test('rejects a single character', () {
      expect(ProfileValidator.name(DateLabels.fallback.strings, 'A'), isNotNull);
    });

    test('rejects input with no letter at all', () {
      // The field arrives pre-filled and then gets edited, so "123" is a
      // realistic way to end up with a technically-non-empty name.
      expect(ProfileValidator.name(DateLabels.fallback.strings, '123'), isNotNull);
      expect(ProfileValidator.name(DateLabels.fallback.strings, '...'), isNotNull);
    });

    test('rejects a name past the length limit', () {
      expect(ProfileValidator.name(DateLabels.fallback.strings, 'a' * 61), isNotNull);
      expect(ProfileValidator.name(DateLabels.fallback.strings, 'a' * 60), isNull);
    });

    test('measures length after trimming', () {
      expect(ProfileValidator.name(DateLabels.fallback.strings, '  Jo  '), isNull);
    });
  });

  group('phone validation', () {
    test('empty is valid, because the field is optional', () {
      // The flow promises this field can be skipped. A validator that
      // disagreed would strand the user on a screen whose Continue never
      // enables.
      expect(ProfileValidator.phone(DateLabels.fallback.strings, ''), isNull);
      expect(ProfileValidator.phone(DateLabels.fallback.strings, null), isNull);
      expect(ProfileValidator.phone(DateLabels.fallback.strings, '   '), isNull);
    });

    test('accepts a Tanzanian number in the formats people type', () {
      expect(ProfileValidator.phone(DateLabels.fallback.strings, '+255712345678'), isNull);
      expect(ProfileValidator.phone(DateLabels.fallback.strings, '+255 712 345 678'), isNull);
      expect(ProfileValidator.phone(DateLabels.fallback.strings, '0712-345-678'), isNull);
      expect(ProfileValidator.phone(DateLabels.fallback.strings, '(0712) 345 678'), isNull);
    });

    test('accepts international numbers', () {
      expect(ProfileValidator.phone(DateLabels.fallback.strings, '+44 20 7946 0958'), isNull);
      expect(ProfileValidator.phone(DateLabels.fallback.strings, '+1 415 555 2671'), isNull);
    });

    test('rejects letters', () {
      expect(ProfileValidator.phone(DateLabels.fallback.strings, 'call me'), isNotNull);
      expect(ProfileValidator.phone(DateLabels.fallback.strings, '+255 712 ABC 678'), isNotNull);
    });

    test('rejects numbers outside plausible length', () {
      expect(ProfileValidator.phone(DateLabels.fallback.strings, '12345'), isNotNull);
      expect(ProfileValidator.phone(DateLabels.fallback.strings, '1234567890123456'), isNotNull);
    });

    test('a plus is only allowed at the front', () {
      expect(ProfileValidator.phone(DateLabels.fallback.strings, '255+712345678'), isNotNull);
    });
  });

  group('canSubmitProfile', () {
    test('passes with a valid name and no phone', () {
      expect(
        ProfileValidator.canSubmitProfile(name: 'Amina', phone: null),
        isTrue,
      );
    });

    test('passes with a valid name and a valid phone', () {
      expect(
        ProfileValidator.canSubmitProfile(
          name: 'Amina',
          phone: '+255712345678',
        ),
        isTrue,
      );
    });

    test('fails on a bad name even when the phone is fine', () {
      expect(
        ProfileValidator.canSubmitProfile(name: '', phone: '+255712345678'),
        isFalse,
      );
    });

    test('fails on a bad phone even when the name is fine', () {
      expect(
        ProfileValidator.canSubmitProfile(name: 'Amina', phone: 'nope'),
        isFalse,
      );
    });
  });
}

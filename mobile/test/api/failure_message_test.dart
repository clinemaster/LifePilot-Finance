import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/api/api_client.dart';
import 'package:lifepilot_finance/core/api/failure_message.dart';
import 'package:lifepilot_finance/core/l10n/date_labels.dart';
import 'package:lifepilot_finance/l10n/generated/app_strings.dart';
import 'package:material_ui/material_ui.dart';

/// What a failure says to the person holding the phone.
///
/// Screens used to interpolate the exception itself, so a dropped
/// connection reached the user as "ApiUnreachable: Could not reach
/// LifePilot." The class name was on nine screens and was found by
/// opening the app on a device, not by any of 1,300 tests. These are
/// the tests that would have.
void main() {
  final en = DateLabels.fallback.strings;
  final sw = lookupAppStrings(const Locale('sw'));

  group('a failure reads as a sentence', () {
    test('and never as a class name', () {
      const failures = [
        ApiUnreachable(),
        ApiUnauthorized(),
        ApiNotFound(),
        ApiBroken(),
      ];

      for (final failure in failures) {
        final message = apiMessage(en, failure);

        expect(
          message,
          isNot(contains(failure.runtimeType.toString())),
          reason: '$message leaks its type',
        );
        expect(message, isNot(contains(':')));
        expect(message.trim(), isNotEmpty);
      }
    });

    test('the type is still there for a log', () {
      // `toString` keeps it, because that is what a log wants.
      expect(
        const ApiUnreachable().toString(),
        startsWith('ApiUnreachable:'),
      );
    });

    test('a rejection speaks with the server\'s own words', () {
      // The server knows which field was wrong, and answers in the
      // language `Accept-Language` asked for. Re-writing it here would
      // throw that away.
      const rejection = ApiRejected(
        'That is more than this goal holds.',
        errors: {'amount_minor': 'That is more than this goal holds.'},
      );

      expect(apiMessage(en, rejection), 'That is more than this goal holds.');
      expect(apiMessage(sw, rejection), 'That is more than this goal holds.');
    });

    test('and anything unforeseen still produces copy', () {
      // A parse that threw, a bug. There is one useful thing to say,
      // and it is that it is not the user's fault.
      expect(apiMessage(en, StateError('boom')), isNotEmpty);
      expect(apiMessage(en, StateError('boom')), isNot(contains('boom')));
      expect(apiMessage(en, null), isNotEmpty);
    });
  });

  group('and it reads in the user\'s language', () {
    test('every generic failure differs between the two', () {
      const failures = [
        ApiUnreachable(),
        ApiUnauthorized(),
        ApiNotFound(),
        ApiBroken(),
      ];

      for (final failure in failures) {
        expect(
          apiMessage(sw, failure),
          isNot(apiMessage(en, failure)),
          reason: '${failure.runtimeType} is English in both languages',
        );
      }
    });

    test('an unreachable server says so in Kiswahili', () {
      expect(
        apiMessage(sw, const ApiUnreachable()),
        contains('Hatukuweza kufikia LifePilot'),
      );
    });
  });
}

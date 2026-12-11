import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/event_labels.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/features/account/data/mock_account_repository.dart';
import 'package:lifepilot_finance/features/account/domain/activity.dart';
import 'package:material_ui/material_ui.dart';

/// What has happened to this account, and the words for it.
///
/// Phase 2 Stage 31. Two things were wrong, and they were the same thing
/// twice: the server's `label` is **English** on both activity endpoints,
/// and the app treated it as translated. So the wallet's activity list
/// showed an English history on a Kiswahili screen (risk **R78**), and the
/// account's whole trail — which holds *a sign-in was refused* — had no
/// screen at all (the readable half of **R76**).
void main() {
  final en = lookupAppStrings(const Locale('en'));
  final sw = lookupAppStrings(const Locale('sw'));
  final now = DateTime(2026, 12, 11, 9, 30);

  group('the words', () {
    test('every event this build knows is written in both languages', () {
      // The Python side holds the other half: that the app knows every
      // event the server can send (`tests/test_audit.py::TestTheWords`).
      for (final event in const [
        'signed_in',
        'sign_in_refused',
        'account_created',
        'document_revealed',
        'share_resolved',
        'note_created',
        'recording_created',
        'minutes_approved',
        'export_downloaded',
        'deletion_cancelled',
      ]) {
        final english = EventLabels.known(en, event);
        final kiswahili = EventLabels.known(sw, event);

        expect(english, isNotNull, reason: event);
        expect(kiswahili, isNotNull, reason: event);
        expect(english, isNotEmpty);
        // The defect this closes was an English sentence on a Kiswahili
        // screen, so the two differing is the property.
        expect(kiswahili, isNot(english), reason: event);
      }
    });

    test('this build writes the words even when the server sent some', () {
      // The opposite of `DocumentKindLabels`, deliberately: a document
      // kind is localised on the server, an audit event never is.
      final written = EventLabels.of(
        sw,
        'document_revealed',
        fallback: 'Document number revealed',
      );

      expect(written, sw.eventDocumentRevealed);
      expect(written, isNot('Document number revealed'));
    });

    test('an event from a newer server reads as the sentence it sent', () {
      expect(
        EventLabels.of(en, 'transcript_summarised', fallback: 'Summarised'),
        'Summarised',
      );
    });

    test('and as itself when neither side has words', () {
      // Poor reading, and honest: it is what the server falls back to.
      expect(EventLabels.of(en, 'transcript_summarised'), 'transcript_summarised');
    });
  });

  group('the account history', () {
    MockAccountRepository repository({
      List<AccountEvent> Function()? documentEvents,
      bool readsFail = false,
    }) => MockAccountRepository(
      now: () => now,
      strings: en,
      delay: Duration.zero,
      readsFail: () => readsFail,
      documentEvents: documentEvents ?? () => const [],
    );

    test('is newest first, and holds the refusal', () async {
      final history = await repository().activity();

      expect(history, isNotEmpty);
      for (var index = 1; index < history.length; index++) {
        expect(
          history[index].at.isAfter(history[index - 1].at),
          isFalse,
          reason: 'row $index is newer than the one above it',
        );
      }

      final refused = history.where((row) => row.isRefusal);
      expect(refused, hasLength(1));
      // The address is the point of that entry — it is the only thing
      // the owner can act on.
      expect(refused.single.sourceAddress, isNotEmpty);
    });

    test('merges what the wallet recorded, as the server does', () async {
      // Stage 31 wires this the way Stage 27 wired the meter: the account
      // asks each feature what it holds. Without it, revealing a number
      // in a mock build would appear on the document screen and nowhere
      // else, which is the behaviour of a history that is not one.
      final history = await repository(
        documentEvents: () => [
          AccountEvent(
            event: 'document_revealed',
            targetKind: 'document',
            targetId: '1',
            at: now,
          ),
        ],
      ).activity();

      expect(history.first.isReveal, isTrue);
      expect(history.first.targetId, '1');
    });

    test('honours the limit it was given', () async {
      final history = await repository().activity(limit: 3);

      expect(history, hasLength(3));
    });

    test('and fails the read when the switch says so', () async {
      // Review controls' one switch (Stage 23): the error state on this
      // screen is reachable in a build with no backend.
      await expectLater(
        repository(readsFail: true).activity(),
        throwsA(isA<Object>()),
      );
    });
  });
}

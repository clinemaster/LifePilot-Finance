import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/features/meetings/domain/audio_recorder.dart';
import 'package:lifepilot_finance/features/meetings/domain/language_hint.dart';
import 'package:lifepilot_finance/features/meetings/domain/meetings_repository.dart';
import 'package:lifepilot_finance/features/meetings/domain/minutes.dart';
import 'package:lifepilot_finance/features/meetings/domain/recording.dart';
import 'package:lifepilot_finance/features/meetings/domain/transcript.dart';
import 'package:lifepilot_finance/features/meetings/presentation/widgets/meeting_widgets.dart';

/// Module C's pure Dart: the states, the hints, and the one thing the app
/// is allowed to work out for itself.
///
/// No widgets, no providers, no microphone.

final AppStrings en = lookupAppStrings(const Locale('en'));
final AppStrings sw = lookupAppStrings(const Locale('sw'));

Recording recording({
  TranscriptionState state = TranscriptionState.none,
  bool stored = true,
  TranscriptSummary? transcript,
  MinutesSummary? minutes,
  int durationMs = 1_500_000,
}) => Recording(
  id: '1',
  title: 'Board meeting',
  source: RecordingSource.device,
  startedAt: DateTime(2026, 12, 9, 14, 30),
  durationMs: durationMs,
  languageHint: LanguageHint.mixed,
  consentAcknowledgedAt: DateTime(2026, 12, 9, 14, 29),
  transcriptionState: state,
  hasAudio: stored,
  uploadState: stored ? AudioUploadState.stored : AudioUploadState.ticketed,
  transcript: transcript,
  minutes: minutes,
);

void main() {
  group('what a transcription state means', () {
    test('two of them mean keep asking', () {
      final working = TranscriptionState.values.where((one) => one.isWorking);

      expect(working, [
        TranscriptionState.queued,
        TranscriptionState.running,
      ]);
    });

    test('and two of them mean asking again could help', () {
      final retryable = TranscriptionState.values.where(
        (one) => one.mayBeRetried,
      );

      expect(retryable, [TranscriptionState.none, TranscriptionState.failed]);
    });

    test('*nothing was said* is not one of them', () {
      // The distinction the whole screen turns on: offering *try again*
      // for this would spend somebody's allowance on the same answer.
      expect(TranscriptionState.unsupported.mayBeRetried, isFalse);
      expect(TranscriptionState.unsupported.isWorking, isFalse);
    });

    test('and neither is a transcript that is already done', () {
      expect(TranscriptionState.done.mayBeRetried, isFalse);
    });

    test('every state has a label in both languages', () {
      for (final state in TranscriptionState.values) {
        expect(state.label(en), isNotEmpty);
        expect(state.label(sw), isNotEmpty);
        expect(state.label(en), isNot(state.label(sw)), reason: state.name);
      }
    });

    test('an unknown state from a newer server reads as none', () {
      // Rather than blanking a row: a server that grows a seventh state
      // should not make an older build show nothing about a recording.
      expect(TranscriptionState.fromName('pondering'), TranscriptionState.none);
      expect(TranscriptionState.fromName(null), TranscriptionState.none);
    });
  });

  group('when a recording can be worked on', () {
    test('transcribing needs stored audio and a state that can move', () {
      expect(recording().mayBeTranscribed, isTrue);
      expect(recording(stored: false).mayBeTranscribed, isFalse);
      expect(
        recording(state: TranscriptionState.done).mayBeTranscribed,
        isFalse,
      );
      expect(
        recording(state: TranscriptionState.unsupported).mayBeTranscribed,
        isFalse,
      );
      expect(
        recording(state: TranscriptionState.failed).mayBeTranscribed,
        isTrue,
      );
    });

    test('drafting needs a transcript and no minutes yet', () {
      const summary = TranscriptSummary(id: 't1', segmentCount: 12);

      expect(recording().mayBeDrafted, isFalse);
      expect(recording(transcript: summary).mayBeDrafted, isTrue);
      expect(
        recording(
          transcript: summary,
          minutes: const MinutesSummary(id: 'm1', state: 'draft'),
        ).mayBeDrafted,
        isFalse,
      );
    });

    test('an approved set of minutes says so', () {
      expect(
        recording(
          minutes: const MinutesSummary(id: 'm1', state: 'approved'),
        ).minutesApproved,
        isTrue,
      );
      expect(
        recording(
          minutes: const MinutesSummary(id: 'm1', state: 'draft'),
        ).minutesApproved,
        isFalse,
      );
      // No minutes is not approved minutes.
      expect(recording().minutesApproved, isFalse);
    });
  });

  group('the language hint', () {
    test('there are four and the default is unknown', () {
      expect(LanguageHint.values.length, 4);
      expect(LanguageHint.initial, LanguageHint.unknown);
    });

    test('mixed is offered first', () {
      // The most common honest answer here, and a list that opened with
      // English would make the Kiswahili speaker scroll past it.
      expect(LanguageHint.offered.first, LanguageHint.mixed);
      expect(LanguageHint.offered.length, LanguageHint.values.length);
    });

    test('each one reads from the wire and back', () {
      for (final hint in LanguageHint.values) {
        expect(LanguageHint.fromWire(hint.wire), hint);
        expect(LanguageHint.fromWire(hint.wire.toUpperCase()), hint);
        expect(LanguageHint.fromWire('  ${hint.wire} '), hint);
      }
    });

    test('and anything else becomes unknown rather than throwing', () {
      expect(LanguageHint.fromWire('sw-TZ'), LanguageHint.unknown);
      expect(LanguageHint.fromWire(null), LanguageHint.unknown);
      expect(LanguageHint.fromWire(''), LanguageHint.unknown);
    });

    test('every hint has a label and a reason in both languages', () {
      for (final hint in LanguageHint.values) {
        expect(hint.label(en), isNotEmpty);
        expect(hint.label(sw), isNotEmpty);
        expect(hint.why(en), isNotEmpty);
        expect(hint.why(sw), isNotEmpty);
      }
    });

    test('a found language reads as itself when it is not one of the two', () {
      // A provider reporting `fr` has reported something true, and
      // showing *not recorded* for it would be the app hiding what it
      // was told.
      expect(foundLanguageLabel(en, 'fr'), 'FR');
      expect(foundLanguageLabel(en, 'sw'), en.meetLanguageSwahili);
      expect(foundLanguageLabel(en, ''), en.meetLanguageNotRecorded);
      expect(foundLanguageLabel(en, '  EN '), en.meetLanguageEnglish);
    });
  });

  group('a transcript page', () {
    TranscriptPage page({List<TranscriptSegment>? segments, int? next}) =>
        TranscriptPage(
          recordingId: '1',
          transcriptId: 't1',
          segments: segments ??
              const [
                TranscriptSegment(
                  index: 0,
                  startMs: 0,
                  endMs: 2500,
                  text: 'Habari za asubuhi.',
                ),
                TranscriptSegment(
                  index: 1,
                  startMs: 2500,
                  endMs: 5000,
                  text: 'Tuanze kikao.',
                ),
              ],
          count: 2,
          nextOffset: next,
        );

    test('where speech ends is read off the last segment', () {
      // **Not** derived from the recording's duration: a meeting whose
      // last minute is silence transcribes shorter than it runs.
      expect(page().spokenToMs, 5000);
      expect(page(segments: const []).spokenToMs, 0);
    });

    test('replacing a segment keeps the rest in order', () {
      final changed = page().withSegment(
        const TranscriptSegment(
          index: 0,
          startMs: 0,
          endMs: 2500,
          text: 'Habari za asubuhi wote.',
          isEdited: true,
        ),
      );

      expect(changed.segments.map((one) => one.index), [0, 1]);
      expect(changed.segments.first.text, 'Habari za asubuhi wote.');
      expect(changed.segments.last.text, 'Tuanze kikao.');
    });

    test('and marks the whole transcript edited', () {
      expect(page().wasEdited, isFalse);

      final changed = page().withSegment(
        const TranscriptSegment(
          index: 0,
          startMs: 0,
          endMs: 1,
          text: 'Corrected.',
          isEdited: true,
        ),
      );

      expect(changed.wasEdited, isTrue);
    });

    test('appending a page keeps what was already read', () {
      final more = TranscriptPage(
        recordingId: '1',
        transcriptId: 't1',
        segments: const [
          TranscriptSegment(index: 2, startMs: 5000, endMs: 7000, text: 'More.'),
        ],
        count: 3,
      );

      final joined = page(next: 2).withMore(more);

      expect(joined.segments.length, 3);
      expect(joined.segments.map((one) => one.index), [0, 1, 2]);
      expect(joined.hasMore, isFalse);
    });
  });

  group('minutes', () {
    MinutesItem item({
      String id = 'i1',
      ItemKind kind = ItemKind.action,
      ItemState state = ItemState.open,
    }) => MinutesItem(
      id: id,
      kind: kind,
      text: 'Juma to send the quotation.',
      state: state,
      source: const ItemSource(
        segmentIndex: 2,
        startMs: 9000,
        endMs: 14000,
        text: 'Action for Juma to send the quotation.',
      ),
    );

    Minutes minutes({String state = 'draft', List<MinutesItem>? items}) =>
        Minutes(
          id: 'm1',
          recordingId: '1',
          state: state,
          body: '',
          counts: const MinutesCounts(action: 1, total: 1, openActions: 1),
          items: items ?? [item()],
        );

    test('a draft may be edited and an approved set may not', () {
      expect(minutes().isEditable, isTrue);
      expect(minutes(state: 'approved').isEditable, isFalse);
      expect(minutes(state: 'approved').isApproved, isTrue);
    });

    test('the kinds read in a fixed order', () {
      expect(ItemKind.readingOrder, [
        // Release 2 Phase Q put two above them, for §2's topics and
        // points. The last three keep the order Phase 2 gave them, so an
        // existing set of minutes reads exactly as it did — which is the
        // half worth pinning, and which `tests/test_api_recordings.py`
        // holds against the server's own order.
        ItemKind.topic,
        ItemKind.point,
        ItemKind.decision,
        ItemKind.action,
        ItemKind.risk,
      ]);
    });

    test('items are grouped by kind without being counted', () {
      final held = minutes(
        items: [
          item(id: 'i1', kind: ItemKind.decision),
          item(id: 'i2'),
          item(id: 'i3'),
        ],
      );

      expect(held.ofKind(ItemKind.decision).length, 1);
      expect(held.ofKind(ItemKind.action).length, 2);
      expect(held.ofKind(ItemKind.risk), isEmpty);
    });

    test('the counts come from the server and not from the list', () {
      // Deliberately inconsistent: the payload says two actions and
      // carries one item, and `counts` is what a screen draws. Rule 1 —
      // the figure is the server's, and a client that recounted would be
      // holding a second copy of the rule.
      const counts = MinutesCounts(action: 2, total: 2, openActions: 2);
      final held = Minutes(
        id: 'm1',
        recordingId: '1',
        state: 'draft',
        body: '',
        counts: counts,
        items: [item()],
      );

      expect(held.counts.action, 2);
      expect(held.items.length, 1);
      expect(held.counts.of(ItemKind.action), 2);
    });

    test('every kind and state has a label in both languages', () {
      for (final kind in ItemKind.values) {
        expect(kind.label(en), isNotEmpty);
        expect(kind.heading(en), isNotEmpty);
        expect(kind.label(sw), isNotEmpty);
        expect(kind.heading(sw), isNotEmpty);
      }
      for (final state in ItemState.values) {
        expect(state.label(en), isNotEmpty);
        expect(state.label(sw), isNotEmpty);
      }
    });

    test('dropped is a state, not a deletion', () {
      // An action somebody decided not to do is part of the record.
      expect(ItemState.values, contains(ItemState.dropped));
      expect(item(state: ItemState.dropped).state, ItemState.dropped);
    });

    test('an item edit sends only what changed', () {
      const edit = ItemEdit(id: '11', state: ItemState.done);

      expect(edit.toJson(), {'id': 11, 'state': 'done'});
    });

    test('and an id that is not a number goes as written', () {
      // The server's ids are integers; the mock's are strings like
      // `i1_2`. Sending whichever it was handed means one `ItemEdit`
      // serves both, rather than a mock that cannot be driven through
      // the same code the real one is.
      const edit = ItemEdit(id: 'i1_2', state: ItemState.done);

      expect(edit.toJson()['id'], 'i1_2');
    });

    test('and can clear a due date, which null cannot say on its own', () {
      const cleared = ItemEdit(id: 'i1', clearDue: true);
      const untouched = ItemEdit(id: 'i1');

      expect(cleared.toJson(), containsPair('due_on', null));
      expect(untouched.toJson().containsKey('due_on'), isFalse);
    });

    test('a due date is sent as a day and not a timestamp', () {
      final edit = ItemEdit(id: 'i1', dueOn: DateTime(2026, 12, 18, 9, 30));

      expect(edit.toJson()['due_on'], '2026-12-18');
    });

    test('an item without a name says so rather than inventing one', () {
      expect(item().hasResponsible, isFalse);
      expect(
        item().copyWith(responsibleName: 'Juma Said').hasResponsible,
        isTrue,
      );
    });
  });

  group('the clocks a widget draws', () {
    test('a stopwatch under an hour has no hours in it', () {
      expect(clockLabel(0), '0:00');
      expect(clockLabel(9000), '0:09');
      expect(clockLabel(754000), '12:34');
    });

    test('and past an hour it does', () {
      expect(clockLabel(3723000), '1:02:03');
    });

    test('a negative figure is drawn as zero rather than as nonsense', () {
      expect(clockLabel(-5000), '0:00');
    });

    test('a length reads as a length and not as a time of day', () {
      // `47:00` in a list reads as a quarter to midnight.
      expect(lengthLabel(en, 25 * 60000), isNot(contains(':')));
      expect(lengthLabel(en, 25 * 60000), contains('25'));
      expect(lengthLabel(en, 3723000), contains('1'));
      expect(lengthLabel(en, 9000), contains('9'));
    });

    test('and in both languages', () {
      expect(lengthLabel(sw, 25 * 60000), isNot(lengthLabel(en, 25 * 60000)));
    });
  });

  group('the refusal codes a screen acts on', () {
    test('two mean keep asking', () {
      expect(MeetingCode.meansWaiting(MeetingCode.transcriptionPending), isTrue);
      expect(MeetingCode.meansWaiting(MeetingCode.minutesPending), isTrue);
      expect(MeetingCode.meansWaiting(MeetingCode.nothingSpoken), isFalse);
      expect(MeetingCode.meansWaiting(''), isFalse);
    });

    test('two mean the answer will never change', () {
      expect(MeetingCode.meansNever(MeetingCode.nothingSpoken), isTrue);
      expect(MeetingCode.meansNever(MeetingCode.nothingToDraft), isTrue);
      expect(MeetingCode.meansNever(MeetingCode.noTranscript), isFalse);
    });

    test('two mean the day is spent', () {
      expect(
        MeetingCode.meansOutOfAllowance(MeetingCode.transcriptionLimit),
        isTrue,
      );
      expect(
        MeetingCode.meansOutOfAllowance(MeetingCode.minutesLimit),
        isTrue,
      );
      expect(MeetingCode.meansOutOfAllowance(''), isFalse);
    });

    test('an unrecognised code means show the sentence and offer nothing', () {
      for (final code in ['', 'something.new', 'wallet.ocr.unavailable']) {
        expect(MeetingCode.meansWaiting(code), isFalse);
        expect(MeetingCode.meansNever(code), isFalse);
        expect(MeetingCode.meansOutOfAllowance(code), isFalse);
      }
    });
  });

  group('the capture seam', () {
    test('a blocked microphone names which refusal it was', () {
      const blocked = RecorderStatus.blocked(
        RecorderBlocker.permissionPermanentlyDenied,
      );

      expect(blocked.canRecord, isFalse);
      expect(blocked.isBlocked, isTrue);
      expect(blocked.blocker, RecorderBlocker.permissionPermanentlyDenied);
    });

    test('there are four different refusals and not one boolean', () {
      // Each is a different sentence and a different next step: asking
      // again, opening Settings, or nothing at all.
      expect(RecorderBlocker.values.length, greaterThanOrEqualTo(4));
      expect(
        RecorderBlocker.values,
        containsAll([
          RecorderBlocker.permissionDenied,
          RecorderBlocker.permissionPermanentlyDenied,
          RecorderBlocker.noMicrophone,
        ]),
      );
    });

    test('an empty capture says so rather than being uploaded', () {
      final nothing = CapturedAudio(
        bytes: Uint8List(0),
        contentType: 'audio/mp4',
        durationMs: 0,
      );

      expect(nothing.isEmpty, isTrue);
      expect(nothing.byteSize, 0);
    });
  });
}

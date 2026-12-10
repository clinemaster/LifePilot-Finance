import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/l10n/strings.dart';
import 'package:lifepilot_finance/features/meetings/data/mock_meetings_repository.dart';
import 'package:lifepilot_finance/features/meetings/domain/language_hint.dart';
import 'package:lifepilot_finance/features/meetings/domain/meetings_repository.dart';
import 'package:lifepilot_finance/features/meetings/domain/minutes.dart';
import 'package:lifepilot_finance/features/meetings/domain/recording.dart';

/// The mock plays the server, **including its refusals**.
///
/// A mock quietly disagreeing with the server is worse than no mock,
/// because every screen is then reviewed against behaviour that does not
/// ship. So this file holds the mock to the rules the real endpoints
/// enforce, and `tests/test_api_recordings.py` holds its *numbers* to the
/// server's by reading this Dart.
///
/// The refusal **codes** matter as much as the sentences here: four of
/// them make a screen do something different, and a mock that answered
/// every failure with the same thing would mean the *keep polling* and
/// *stop asking* paths were never reviewed.

final AppStrings en = lookupAppStrings(const Locale('en'));

MockMeetingsRepository mock({
  List<HeldRecording>? recordings,
  MockMeetingsScenario scenario = MockMeetingsScenario.normal,
}) => MockMeetingsRepository(
  now: () => DateTime(2026, 12, 9, 11, 30),
  strings: en,
  delay: Duration.zero,
  scenario: scenario,
  recordings: recordings,
);

HeldRecording held({
  String id = '1',
  bool stored = true,
  TranscriptionState state = TranscriptionState.none,
  List<(int, int, String, String)>? said,
  String title = 'Board meeting',
}) => HeldRecording(
  id: id,
  title: title,
  stored: stored,
  transcriptionState: state,
  said: said,
);

void main() {
  group('registering a recording', () {
    test('needs consent, and says why in a sentence about people', () async {
      final repository = mock(recordings: []);

      await expectLater(
        repository.register(
          consentAcknowledged: false,
          durationMs: 60000,
          languageHint: LanguageHint.mixed,
        ),
        throwsA(
          isA<MeetingsUnavailable>()
              .having((e) => e.code, 'code', 'meetings.consent.required')
              .having((e) => e.message, 'message', contains('recorded')),
        ),
      );
    });

    test('and nothing is written when it is refused', () async {
      final repository = mock(recordings: []);

      try {
        await repository.register(
          consentAcknowledged: false,
          durationMs: 60000,
          languageHint: LanguageHint.mixed,
        );
      } on MeetingsUnavailable {
        // Expected.
      }

      expect((await repository.recordings()).count, 0);
      expect(repository.asked, isEmpty);
    });

    test('consent is refused before anything else is', () async {
      // The server's order, and it matters: a recording refused for want
      // of consent must not be refused for something else first, or the
      // client fixes the other thing and tries again.
      final repository = mock(recordings: []);

      await expectLater(
        repository.register(
          consentAcknowledged: false,
          // Also too long, which is the other refusal this could have
          // met.
          durationMs: 200 * 60 * 1000,
          languageHint: LanguageHint.mixed,
        ),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            'meetings.consent.required',
          ),
        ),
      );
    });

    test('the server stamps the consent time, not the caller', () async {
      final repository = mock(recordings: []);

      final made = await repository.register(
        consentAcknowledged: true,
        durationMs: 60000,
        languageHint: LanguageHint.swahili,
      );

      expect(made.consentAcknowledgedAt, DateTime(2026, 12, 9, 11, 30));
    });

    test('an unnamed recording gets a date-stamped name', () async {
      final repository = mock(recordings: []);

      final made = await repository.register(
        consentAcknowledged: true,
        durationMs: 60000,
        languageHint: LanguageHint.mixed,
        startedAt: DateTime(2026, 12, 9, 14, 30),
      );

      // The server's shape exactly: an identifier, not a sentence, so it
      // is the same in both languages.
      expect(made.title, 'Meeting 2026-12-09 14:30');
    });

    test('a new recording has no audio yet, which is not an error', () async {
      final repository = mock(recordings: []);

      final made = await repository.register(
        consentAcknowledged: true,
        durationMs: 60000,
        languageHint: LanguageHint.mixed,
      );

      expect(made.hasAudio, isFalse);
      expect(made.isStored, isFalse);
      expect(made.transcriptionState, TranscriptionState.none);
    });
  });

  group('the audio ticket', () {
    test('refuses more than ninety minutes, before any bytes move', () async {
      final repository = mock(recordings: [held(stored: false)]);

      await expectLater(
        repository.ticketFor(
          '1',
          contentType: 'audio/mp4',
          byteSize: 1024,
          durationMs: 91 * 60 * 1000,
        ),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.message,
            'message',
            contains('90'),
          ),
        ),
      );
    });

    test('and allows exactly ninety', () async {
      final repository = mock(recordings: [held(stored: false)]);

      final ticket = await repository.ticketFor(
        '1',
        contentType: 'audio/mp4',
        byteSize: 1024,
        durationMs: MockMeetingsRepository.maxDurationMs,
      );

      expect(ticket.uploadUrl, isNotEmpty);
    });

    test('refuses a recording of nothing', () async {
      final repository = mock(recordings: [held(stored: false)]);

      await expectLater(
        repository.ticketFor(
          '1',
          contentType: 'audio/mp4',
          byteSize: 1024,
          durationMs: 0,
        ),
        throwsA(isA<MeetingsUnavailable>()),
      );
    });

    test('accepts the two types decision D72 settled', () async {
      for (final kind in MockMeetingsRepository.acceptedTypes) {
        final repository = mock(recordings: [held(stored: false)]);

        final ticket = await repository.ticketFor(
          '1',
          contentType: kind,
          byteSize: 1024,
          durationMs: 60000,
        );

        expect(ticket.contentType, kind);
      }
    });

    test('and refuses anything that is not audio', () async {
      for (final kind in ['image/jpeg', 'application/pdf', 'audio/mpeg']) {
        final repository = mock(recordings: [held(stored: false)]);

        await expectLater(
          repository.ticketFor(
            '1',
            contentType: kind,
            byteSize: 1024,
            durationMs: 60000,
          ),
          throwsA(
            isA<MeetingsUnavailable>().having(
              (e) => e.code,
              'code',
              'meetings.audio.type.unsupported',
            ),
          ),
          reason: kind,
        );
      }
    });

    test('refuses a second audio file on one recording', () async {
      final repository = mock(recordings: [held()]);

      await expectLater(
        repository.ticketFor(
          '1',
          contentType: 'audio/mp4',
          byteSize: 1024,
          durationMs: 60000,
        ),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            'meetings.audio.already_stored',
          ),
        ),
      );
    });

    test('and refuses audio bigger than the store allows', () async {
      final repository = mock(recordings: [held(stored: false)]);

      await expectLater(
        repository.ticketFor(
          '1',
          contentType: 'audio/wav',
          byteSize: 200 * 1024 * 1024,
          durationMs: 60000,
        ),
        throwsA(isA<MeetingsUnavailable>()),
      );
    });
  });

  group('transcription', () {
    test('needs audio', () async {
      final repository = mock(recordings: [held(stored: false)]);

      await expectLater(
        repository.transcribe('1'),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            'meetings.audio.not_stored',
          ),
        ),
      );
    });

    test('produces a transcript with times and indexes', () async {
      final repository = mock(recordings: [held()]);

      await repository.transcribe('1');
      final page = await repository.transcript('1');

      expect(page.segments, isNotEmpty);
      expect(page.segments.map((one) => one.index), [0, 1, 2, 3, 4]);
      expect(page.segments.first.startMs, 0);
      expect(page.segments.first.durationMs, greaterThan(0));
      expect(page.provider, 'local');
    });

    test('a recording never asked about says so with a 404-ish code', () async {
      final repository = mock(recordings: [held()]);

      await expectLater(
        repository.transcript('1'),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            'meetings.transcription.nothing',
          ),
        ),
      );
    });

    test('*nothing was said* carries the code that means stop', () async {
      final repository = mock(
        recordings: [held()],
        scenario: MockMeetingsScenario.nothingSpoken,
      );

      await repository.transcribe('1');

      await expectLater(
        repository.transcript('1'),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            MeetingCode.nothingSpoken,
          ),
        ),
      );
    });

    test('a server with no engine refuses and leaves the state failed', () async {
      final repository = mock(
        recordings: [held()],
        scenario: MockMeetingsScenario.transcriptionUnavailable,
      );

      await expectLater(
        repository.transcribe('1'),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            'meetings.transcription.unavailable',
          ),
        ),
      );

      final recording = await repository.recording('1');
      expect(recording.transcriptionState, TranscriptionState.failed);
      // The audio is kept: it is somebody's meeting.
      expect(recording.isStored, isTrue);
    });

    test('an account with no room left is refused before any bytes move', () async {
      // Stage 14, risk R51. The server checks the allowance at the
      // ticket, so the mock does too — and the two refusals a reviewer
      // has to be able to tell apart are this one and the daily
      // transcription ceiling below: *delete something* against *come
      // back tomorrow*.
      final repository = mock(
        recordings: [held(stored: false)],
        scenario: MockMeetingsScenario.outOfSpace,
      );

      await expectLater(
        repository.ticketFor(
          '1',
          contentType: 'audio/mp4',
          byteSize: 2048,
          durationMs: 60_000,
        ),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            'storage.quota.exceeded',
          ),
        ),
      );
    });

    test('the day`s allowance refuses with the code a screen reads', () async {
      final repository = mock(
        recordings: [held()],
        scenario: MockMeetingsScenario.outOfAllowance,
      );

      await expectLater(
        repository.transcribe('1'),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            MeetingCode.transcriptionLimit,
          ),
        ),
      );
    });
  });

  group('editing a segment', () {
    Future<MockMeetingsRepository> transcribed() async {
      final repository = mock(recordings: [held()]);
      await repository.transcribe('1');
      return repository;
    }

    test('stores the correction and marks it edited', () async {
      final repository = await transcribed();

      final changed = await repository.editSegment('t1', 0, 'Corrected.');

      expect(changed.text, 'Corrected.');
      expect(changed.isEdited, isTrue);

      // And it persisted: the next read has it.
      final page = await repository.transcript('1');
      expect(page.segments.first.text, 'Corrected.');
      expect(page.wasEdited, isTrue);
    });

    test('collapses whitespace the way the server does', () async {
      final repository = await transcribed();

      final changed = await repository.editSegment(
        't1',
        0,
        '  Habari\n\n  za   asubuhi. ',
      );

      expect(changed.text, 'Habari za asubuhi.');
    });

    test('refuses an empty correction', () async {
      final repository = await transcribed();

      await expectLater(
        repository.editSegment('t1', 0, '   '),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            'meetings.transcript.segment.empty',
          ),
        ),
      );
    });

    test('refuses one past the ceiling', () async {
      final repository = await transcribed();

      await expectLater(
        repository.editSegment(
          't1',
          0,
          'x' * (MockMeetingsRepository.maxSegmentCharacters + 1),
        ),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            'meetings.transcript.segment.too_long',
          ),
        ),
      );
    });

    test('a segment that does not exist is a refusal and not a crash', () async {
      final repository = await transcribed();

      await expectLater(
        repository.editSegment('t1', 99, 'Nowhere.'),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            'meetings.transcript.segment.unknown',
          ),
        ),
      );
    });
  });

  group('drafting the minutes', () {
    Future<MockMeetingsRepository> transcribed({
      MockMeetingsScenario scenario = MockMeetingsScenario.normal,
      List<(int, int, String, String)>? said,
    }) async {
      final repository = mock(
        recordings: [held(said: said)],
        scenario: MockMeetingsScenario.normal,
      );
      await repository.transcribe('1');
      repository.scenario = scenario;
      return repository;
    }

    test('needs a transcript, and says so with the code for that', () async {
      final repository = mock(recordings: [held()]);

      await expectLater(
        repository.draftMinutes('1'),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            MeetingCode.noTranscript,
          ),
        ),
      );
    });

    test('finds one of each kind in a meeting that has them', () async {
      final repository = await transcribed();

      final drafted = await repository.draftMinutes('1');

      expect(drafted, isNotNull);
      expect(drafted!.counts.decision, 1);
      expect(drafted.counts.action, 1);
      expect(drafted.counts.risk, 1);
      expect(drafted.counts.total, 3);
      expect(drafted.counts.openActions, 1);
    });

    test('and every item cites the segment it came from', () async {
      // The rule the whole feature rests on, and the mock has to honour
      // it or the review screen is reviewed against something that
      // cannot happen.
      final repository = await transcribed();

      final drafted = await repository.draftMinutes('1');

      for (final item in drafted!.items) {
        expect(item.source.text, isNotEmpty);
        expect(item.source.segmentIndex, greaterThanOrEqualTo(0));
        // Extractive: the item **is** the segment.
        expect(item.text, item.source.text);
      }
    });

    test('an action gets the name the meeting gave it', () async {
      final repository = await transcribed();

      final drafted = await repository.draftMinutes('1');
      final action = drafted!.items.firstWhere(
        (one) => one.kind == ItemKind.action,
      );

      expect(action.responsibleName, 'Juma');
    });

    test('the body is left empty for the reviewer', () async {
      final repository = await transcribed();

      final drafted = await repository.draftMinutes('1');

      expect(drafted!.body, isEmpty);
      expect(drafted.state, 'draft');
      expect(drafted.provider, 'local');
    });

    test('items read in order: decisions, actions, then risks', () async {
      final repository = await transcribed();

      final drafted = await repository.draftMinutes('1');

      expect(drafted!.items.map((one) => one.kind), [
        ItemKind.decision,
        ItemKind.action,
        ItemKind.risk,
      ]);
    });

    test('ordinary talk is not an item', () async {
      final repository = await transcribed(
        said: const [
          (0, 3000, 'Habari za asubuhi.', ''),
          (3000, 6000, 'Nice weather today.', ''),
        ],
      );

      final drafted = await repository.draftMinutes('1');

      // Nothing announced itself, so nothing was written — which the
      // server answers as *nothing reads as a decision*.
      expect(drafted, isNull);
    });

    test('asking twice does not draft twice', () async {
      final repository = await transcribed();

      final first = await repository.draftMinutes('1');
      final again = await repository.draftMinutes('1');

      expect(again!.id, first!.id);
      expect(
        repository.asked.where((one) => one.startsWith('draft:')).length,
        1,
      );
    });

    test('the day`s allowance refuses with its own code', () async {
      final repository = await transcribed(
        scenario: MockMeetingsScenario.outOfAllowance,
      );

      await expectLater(
        repository.draftMinutes('1'),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            MeetingCode.minutesLimit,
          ),
        ),
      );
    });
  });

  group('correcting and approving', () {
    Future<(MockMeetingsRepository, Minutes)> drafted() async {
      final repository = mock(recordings: [held()]);
      await repository.transcribe('1');
      final minutes = await repository.draftMinutes('1');
      return (repository, minutes!);
    }

    test('the body can be written and read back', () async {
      final (repository, minutes) = await drafted();

      final changed = await repository.editMinutes(
        minutes.id,
        body: '## What happened\n\nWe chose Ubungo.',
      );

      expect(changed.body, '## What happened\n\nWe chose Ubungo.');
      expect((await repository.minutes('1')).body, changed.body);
    });

    test('an item can be corrected and is marked edited', () async {
      final (repository, minutes) = await drafted();
      final item = minutes.items.first;

      final changed = await repository.editMinutes(
        minutes.id,
        items: [ItemEdit(id: item.id, text: 'Corrected by a person.')],
      );

      final found = changed.items.firstWhere((one) => one.id == item.id);
      expect(found.text, 'Corrected by a person.');
      expect(found.isEdited, isTrue);
      // The citation survives: a client cannot move it.
      expect(found.source.text, item.source.text);
    });

    test('marking an action done moves the open count', () async {
      final (repository, minutes) = await drafted();
      final action = minutes.items.firstWhere(
        (one) => one.kind == ItemKind.action,
      );

      final changed = await repository.editMinutes(
        minutes.id,
        items: [ItemEdit(id: action.id, state: ItemState.done)],
      );

      expect(changed.counts.openActions, 0);
    });

    test('an empty item is refused', () async {
      final (repository, minutes) = await drafted();

      await expectLater(
        repository.editMinutes(
          minutes.id,
          items: [ItemEdit(id: minutes.items.first.id, text: '  ')],
        ),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            'meetings.minutes.item.empty',
          ),
        ),
      );
    });

    test('an item that is not in these minutes is refused', () async {
      final (repository, minutes) = await drafted();

      await expectLater(
        repository.editMinutes(
          minutes.id,
          items: [const ItemEdit(id: 'nowhere', text: 'x')],
        ),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            'meetings.minutes.item.unknown',
          ),
        ),
      );
    });

    test('approving stamps them and makes a note', () async {
      final (repository, minutes) = await drafted();

      final approval = await repository.approve(minutes.id);

      expect(approval.minutes.isApproved, isTrue);
      expect(approval.minutes.approvedAt, isNotNull);
      expect(approval.noteId, isNotEmpty);
      expect(approval.wasAlreadyApproved, isFalse);
    });

    test('approving twice returns the same note', () async {
      final (repository, minutes) = await drafted();

      final first = await repository.approve(minutes.id);
      final again = await repository.approve(minutes.id);

      expect(again.noteId, first.noteId);
      expect(again.wasAlreadyApproved, isTrue);
      expect(
        repository.asked.where((one) => one.startsWith('approve:')).length,
        1,
      );
    });

    test('an approved set refuses an edit', () async {
      final (repository, minutes) = await drafted();
      await repository.approve(minutes.id);

      await expectLater(
        repository.editMinutes(minutes.id, body: 'Changed my mind.'),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            'meetings.minutes.already_approved',
          ),
        ),
      );
    });

    test('and the recording row says so afterwards', () async {
      final (repository, minutes) = await drafted();
      await repository.approve(minutes.id);

      final recording = await repository.recording('1');

      expect(recording.minutesApproved, isTrue);
      expect(recording.minutes!.noteId, isNotEmpty);
    });
  });

  group('the list', () {
    test('is newest meeting first', () async {
      final repository = mock();

      final page = await repository.recordings();

      expect(page.recordings.length, 3);
      for (var i = 0; i < page.recordings.length - 1; i++) {
        expect(
          page.recordings[i].startedAt.isAfter(page.recordings[i + 1].startedAt),
          isTrue,
        );
      }
    });

    test('searches titles only, which is what the server does', () async {
      final repository = mock(
        recordings: [
          held(id: '1', title: 'Bridge project'),
          held(id: '2', title: 'NSSF call', said: const [
            (0, 3000, 'We agreed about the bridge.', ''),
          ]),
        ],
      );
      await repository.transcribe('2');

      final found = await repository.recordings(search: 'bridge');

      // The second meeting *says* bridge and is not a match: a transcript
      // is not searched, because showing a hit means quoting somebody
      // else's words in a list.
      expect(found.count, 1);
      expect(found.recordings.single.id, '1');
    });

    test('filters by transcription state', () async {
      final repository = mock(
        recordings: [held(id: '1'), held(id: '2')],
      );
      await repository.transcribe('1');

      final done = await repository.recordings(
        state: TranscriptionState.done,
      );

      expect(done.count, 1);
      expect(done.recordings.single.id, '1');
    });

    test('a deleted recording leaves the list and is not destroyed', () async {
      final repository = mock(recordings: [held(id: '1'), held(id: '2')]);

      await repository.delete('1');

      expect((await repository.recordings()).count, 1);
      // Still readable by id, which is what a soft delete means.
      expect((await repository.recording('1')).isDeleted, isTrue);
    });

    test('the failing scenario makes the list error, as a real one can',
        () async {
      final repository = mock(scenario: MockMeetingsScenario.loadingFails);

      await expectLater(
        repository.recordings(),
        throwsA(isA<MeetingsUnavailable>()),
      );
    });
  });

  group('the upload', () {
    test('records what it was given, so a test can tell it happened',
        () async {
      final repository = mock(recordings: [held(stored: false)]);
      final ticket = await repository.ticketFor(
        '1',
        contentType: 'audio/mp4',
        byteSize: 512,
        durationMs: 60000,
      );

      await repository.upload(ticket, Uint8List(512));
      await repository.confirm('1');

      expect(repository.asked, contains('upload:1:512'));
      expect(repository.asked, contains('confirm:1'));
      expect((await repository.recording('1')).isStored, isTrue);
    });

    test('and can be made to fail, which a screen has to handle', () async {
      final repository = mock(
        recordings: [held(stored: false)],
        scenario: MockMeetingsScenario.uploadFails,
      );
      final ticket = await repository.ticketFor(
        '1',
        contentType: 'audio/mp4',
        byteSize: 512,
        durationMs: 60000,
      );

      await expectLater(
        repository.upload(ticket, Uint8List(512)),
        throwsA(isA<MeetingsUnavailable>()),
      );
    });
  });

  group('the export', () {
    test('holds the minutes and their timestamps', () async {
      final repository = mock(recordings: [held()]);
      await repository.transcribe('1');
      await repository.draftMinutes('1');

      final document = await repository.export('1');

      expect(document, contains('# Board meeting'));
      expect(document, contains('Action for Juma'));
      expect(document, contains('[9000]'));
    });

    test('leaves the transcript out unless asked', () async {
      final repository = mock(recordings: [held()]);
      await repository.transcribe('1');
      await repository.draftMinutes('1');

      final without = await repository.export('1');
      final with_ = await repository.export('1', withTranscript: true);

      expect(without, isNot(contains('Asanteni sana')));
      expect(with_, contains('Asanteni sana'));
    });

    test('a meeting with no minutes still exports', () async {
      final repository = mock(recordings: [held()]);

      final document = await repository.export('1');

      expect(document, contains('# Board meeting'));
      expect(document, contains(en.meetNothingDrafted));
    });
  });

  test('a recording that is not there is a refusal and not a crash', () async {
    final repository = mock(recordings: []);

    await expectLater(
      repository.recording('999'),
      throwsA(
        isA<MeetingsUnavailable>().having(
          (e) => e.code,
          'code',
          'meetings.recording.unknown',
        ),
      ),
    );
  });
}

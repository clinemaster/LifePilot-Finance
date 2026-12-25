import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/features/meetings/data/api_meetings_repository.dart';
import 'package:lifepilot_finance/features/meetings/domain/language_hint.dart';
import 'package:lifepilot_finance/features/meetings/domain/meetings_repository.dart';
import 'package:lifepilot_finance/features/meetings/domain/minutes.dart';
import 'package:lifepilot_finance/features/meetings/domain/recording.dart';

import '../api/fake_backend.dart';

/// Translation only: what comes off the wire, and what goes onto it.
///
/// Every figure arrives finished — `duration_ms`, a segment's own
/// `duration_ms`, the minutes' `counts` — so what is checked here is that
/// the repository **reads** them rather than working any of them out, and
/// that a refusal arrives with the code a screen acts on.

ApiMeetingsRepository repositoryOver(FakeBackend backend) =>
    ApiMeetingsRepository(client: backend.apiClient());

Map<String, Object?> wireRecording({
  int id = 7,
  String state = 'done',
  bool withTranscript = true,
  bool withMinutes = false,
  String minutesState = 'draft',
}) => {
  'id': id,
  'title': 'Board meeting',
  'source': 'device',
  'started_at': '2026-12-09T14:30:00Z',
  'duration_ms': 2730000,
  'language_hint': 'mixed',
  'consent_acknowledged_at': '2026-12-09T14:29:58Z',
  'has_audio': true,
  'upload_state': 'stored',
  'content_type': 'audio/mp4',
  'byte_size': 18204416,
  'checksum_sha256': 'abc',
  'transcription_state': state,
  'transcript': withTranscript
      ? {
          // An int, like every other primary key — Stage 29 corrected
          // six fixtures that said `String` and missed this one, because
          // the gate could not see inside a nested map until Stage 37.
          'id': 3,
          'language': 'sw',
          'provider': 'local',
          'has_speaker_labels': false,
          'was_truncated': false,
          'segment_count': 412,
          'character_count': 38104,
          'confidence': null,
          'was_edited': true,
          'created_at': '2026-12-09T15:00:00Z',
          'edited_at': '2026-12-09T15:20:00Z',
        }
      : null,
  'minutes': withMinutes
      ? {
          'id': 9,
          'state': minutesState,
          'provider': 'local',
          'language': 'sw',
          'counts': {
            'decision': 1,
            'action': 2,
            'risk': 1,
            'total': 4,
            'open_actions': 2,
          },
          'generated_at': '2026-12-09T15:02:00Z',
          'approved_at': minutesState == 'approved'
              ? '2026-12-09T15:30:00Z'
              : null,
          'note_id': minutesState == 'approved' ? 14 : null,
        }
      : null,
  'created_at': '2026-12-09T14:30:00Z',
  'updated_at': '2026-12-09T15:00:00Z',
  'deleted_at': null,
};

Map<String, Object?> wireSegment({int index = 0, bool edited = false}) => {
  'index': index,
  'start_ms': 9000,
  'end_ms': 14000,
  'duration_ms': 5000,
  'speaker_label': 'S1',
  'text': 'Action for Juma to send the quotation.',
  'is_edited': edited,
};

Map<String, Object?> wireMinutes({String state = 'draft'}) => {
  'id': 9,
  'recording_id': 7,
  'state': state,
  'body': 'We chose Ubungo.',
  'provider': 'local',
  'model': 'extractive',
  'language': 'sw',
  'generated_at': '2026-12-09T15:02:00Z',
  'approved_at': state == 'approved' ? '2026-12-09T15:30:00Z' : null,
  'note_id': state == 'approved' ? 14 : null,
  'counts': {
    'decision': 1,
    'action': 1,
    'risk': 0,
    'total': 2,
    'open_actions': 1,
  },
  'items': [
    {
      'id': 11,
      'kind': 'action',
      'text': 'Juma to send the quotation.',
      'responsible_name': 'Juma',
      'due_on': '2026-12-18',
      'state': 'open',
      'is_edited': false,
      'source': {
        'segment_index': 2,
        'start_ms': 9000,
        'end_ms': 14000,
        'speaker_label': '',
        'text': 'Action for Juma to send the quotation.',
      },
    },
    {
      'id': 12,
      'kind': 'decision',
      'text': 'Use the Ubungo supplier.',
      'responsible_name': '',
      'due_on': null,
      'state': 'open',
      'is_edited': true,
      'source': {
        'segment_index': 1,
        'start_ms': 4000,
        'end_ms': 9000,
        'speaker_label': '',
        'text': 'So we agreed to use the Ubungo supplier.',
      },
    },
  ],
  'updated_at': '2026-12-09T15:10:00Z',
};

void main() {
  group('a recording off the wire', () {
    test('every figure is read and none is worked out', () async {
      final backend = FakeBackend()..endpoint('recordings/7', wireRecording());

      final recording = await repositoryOver(backend).recording('7');

      expect(recording.durationMs, 2730000);
      expect(recording.byteSize, 18204416);
      expect(recording.languageHint, LanguageHint.mixed);
      expect(recording.transcriptionState, TranscriptionState.done);
      expect(recording.source, RecordingSource.device);
      expect(recording.isStored, isTrue);
    });

    test('the consent stamp arrives and is kept', () async {
      final backend = FakeBackend()..endpoint('recordings/7', wireRecording());

      final recording = await repositoryOver(backend).recording('7');

      expect(recording.consentAcknowledgedAt.toUtc(), DateTime.utc(2026, 12, 9, 14, 29, 58));
    });

    test('the transcript summary comes as a summary, not as segments', () async {
      final backend = FakeBackend()..endpoint('recordings/7', wireRecording());

      final recording = await repositoryOver(backend).recording('7');

      expect(recording.transcript, isNotNull);
      expect(recording.transcript!.segmentCount, 412);
      expect(recording.transcript!.language, 'sw');
      expect(recording.transcript!.wasEdited, isTrue);
    });

    test('and so does the minutes summary, with the server`s counts', () async {
      final backend = FakeBackend()
        ..endpoint('recordings/7', wireRecording(withMinutes: true));

      final recording = await repositoryOver(backend).recording('7');

      expect(recording.minutes, isNotNull);
      expect(recording.minutes!.total, 4);
      expect(recording.minutes!.openActions, 2);
      expect(recording.minutesApproved, isFalse);
    });

    test('an approved set carries its note', () async {
      final backend = FakeBackend()
        ..endpoint(
          'recordings/7',
          wireRecording(withMinutes: true, minutesState: 'approved'),
        );

      final recording = await repositoryOver(backend).recording('7');

      expect(recording.minutesApproved, isTrue);
      expect(recording.minutes!.noteId, '14');
      expect(recording.minutes!.hasNote, isTrue);
    });

    test('a recording with no transcript and no minutes says so', () async {
      final backend = FakeBackend()
        ..endpoint(
          'recordings/7',
          wireRecording(state: 'none', withTranscript: false),
        );

      final recording = await repositoryOver(backend).recording('7');

      expect(recording.hasTranscript, isFalse);
      expect(recording.hasMinutes, isFalse);
      expect(recording.mayBeTranscribed, isTrue);
      expect(recording.mayBeDrafted, isFalse);
    });

    test('a state this build has never heard of reads as none', () async {
      final backend = FakeBackend()
        ..endpoint('recordings/7', wireRecording(state: 'pondering'));

      final recording = await repositoryOver(backend).recording('7');

      expect(recording.transcriptionState, TranscriptionState.none);
    });
  });

  group('registering one', () {
    test('sends the consent flag, always, and the hint', () async {
      final backend = FakeBackend()..endpoint('recordings', wireRecording());

      await repositoryOver(backend).register(
        consentAcknowledged: true,
        title: 'Board meeting',
        durationMs: 60000,
        languageHint: LanguageHint.swahili,
      );

      final sent = backend.lastWriteBody;
      expect(sent['consent_acknowledged'], true);
      expect(sent['language_hint'], 'sw');
      expect(sent['duration_ms'], 60000);
      expect(sent['source'], 'device');
    });

    test('and sends it even when it is false', () async {
      // A client that left it out when somebody declined would be asking
      // the server to guess.
      final backend = FakeBackend()..endpoint('recordings', wireRecording());

      try {
        await repositoryOver(backend).register(
          consentAcknowledged: false,
          durationMs: 60000,
          languageHint: LanguageHint.mixed,
        );
      } on Object {
        // The fake answers 200 here; what matters is what was sent.
      }

      expect(backend.lastWriteBody['consent_acknowledged'], false);
    });

    test('a blank title is left out rather than sent empty', () async {
      // The server fills in a date-stamped one, and an empty string would
      // override that with nothing.
      final backend = FakeBackend()..endpoint('recordings', wireRecording());

      await repositoryOver(backend).register(
        consentAcknowledged: true,
        title: '   ',
        durationMs: 60000,
        languageHint: LanguageHint.mixed,
      );

      expect(backend.lastWriteBody.containsKey('title'), isFalse);
    });
  });

  group('the transcript', () {
    test('segments arrive with their own duration', () async {
      final backend = FakeBackend()
        ..endpoint('recordings/7/transcript', {
          'recording_id': 7,
          'transcript': {
            'id': '3',
            'language': 'sw',
            'provider': 'local',
            'segment_count': 1,
            'character_count': 37,
            'was_edited': false,
          },
          'count': 1,
          'limit': 500,
          'offset': 0,
          'next_offset': null,
          'results': [wireSegment()],
        });

      final page = await repositoryOver(backend).transcript('7');

      expect(page.transcriptId, '3');
      expect(page.segments.single.durationMs, 5000);
      expect(page.segments.single.speakerLabel, 'S1');
      expect(page.count, 1);
      expect(page.hasMore, isFalse);
    });

    test('an edit sends the text and nothing else', () async {
      final backend = FakeBackend()
        ..endpoint('transcripts/3/segments/0', wireSegment(edited: true));

      final changed = await repositoryOver(
        backend,
      ).editSegment('3', 0, 'Corrected.');

      expect(backend.lastWriteBody.keys, ['text']);
      expect(changed.isEdited, isTrue);
    });
  });

  group('the minutes', () {
    test('every item arrives with the sentence it came from', () async {
      final backend = FakeBackend()
        ..endpoint('recordings/7/minutes', wireMinutes());

      final minutes = await repositoryOver(backend).minutes('7');

      expect(minutes.items.length, 2);
      for (final item in minutes.items) {
        expect(item.source.text, isNotEmpty);
        expect(item.source.startMs, greaterThanOrEqualTo(0));
      }
    });

    test('and the counts are the server`s', () async {
      final backend = FakeBackend()
        ..endpoint('recordings/7/minutes', wireMinutes());

      final minutes = await repositoryOver(backend).minutes('7');

      expect(minutes.counts.total, 2);
      expect(minutes.counts.openActions, 1);
      expect(minutes.counts.of(ItemKind.action), 1);
    });

    test('a due date reads as a date and an absent one as null', () async {
      final backend = FakeBackend()
        ..endpoint('recordings/7/minutes', wireMinutes());

      final minutes = await repositoryOver(backend).minutes('7');

      final action = minutes.items.firstWhere(
        (one) => one.kind == ItemKind.action,
      );
      final decision = minutes.items.firstWhere(
        (one) => one.kind == ItemKind.decision,
      );

      expect(action.dueOn, isNotNull);
      expect(decision.dueOn, isNull);
      expect(decision.isEdited, isTrue);
    });

    test('an approved set is not editable', () async {
      final backend = FakeBackend()
        ..endpoint('recordings/7/minutes', wireMinutes(state: 'approved'));

      final minutes = await repositoryOver(backend).minutes('7');

      expect(minutes.isApproved, isTrue);
      expect(minutes.isEditable, isFalse);
      expect(minutes.noteId, '14');
    });

    test('an edit sends only the fields that changed', () async {
      final backend = FakeBackend()
        ..endpoint('minutes/9', wireMinutes());

      await repositoryOver(backend).editMinutes(
        '9',
        items: [const ItemEdit(id: '11', state: ItemState.done)],
      );

      final sent = backend.lastWriteBody;
      expect(sent.containsKey('body'), isFalse);
      expect(sent['items'], [
        {'id': 11, 'state': 'done'},
      ]);
    });

    test('approving reads the note it made', () async {
      final backend = FakeBackend()
        ..endpoint('minutes/9/approve', {
          'minutes': wireMinutes(state: 'approved'),
          'note_id': 14,
          'already_approved': false,
        });

      final approval = await repositoryOver(backend).approve('9');

      expect(approval.noteId, '14');
      expect(approval.wasAlreadyApproved, isFalse);
      expect(approval.minutes.isApproved, isTrue);
    });

    test('and a second approval says it was already done', () async {
      final backend = FakeBackend()
        ..endpoint('minutes/9/approve', {
          'minutes': wireMinutes(state: 'approved'),
          'note_id': 14,
          'already_approved': true,
        });

      final approval = await repositoryOver(backend).approve('9');

      expect(approval.wasAlreadyApproved, isTrue);
      expect(approval.noteId, '14');
    });
  });

  group('a refusal', () {
    test('carries the code the server sent', () async {
      // The whole reason `backend/api/errors.py` started sending it: four
      // of these make a screen do something different, and reading prose
      // to tell them apart would be a second copy of the catalogue.
      final backend = FakeBackend()
        ..endpoint(
          'recordings/7/transcript',
          {
            'detail': 'This recording is still being transcribed.',
            'code': 'meetings.transcription.pending',
          },
          status: 409,
        );

      await expectLater(
        repositoryOver(backend).transcript('7'),
        throwsA(
          isA<MeetingsUnavailable>()
              .having(
                (e) => e.code,
                'code',
                MeetingCode.transcriptionPending,
              )
              .having((e) => e.message, 'message', contains('still being')),
        ),
      );
    });

    test('and a 404 carries one too', () async {
      final backend = FakeBackend()
        ..endpoint(
          'recordings/7/minutes',
          {
            'detail': 'Nothing in this recording reads as a decision.',
            'code': 'meetings.minutes.nothing',
          },
          status: 404,
        );

      await expectLater(
        repositoryOver(backend).minutes('7'),
        throwsA(
          isA<MeetingsUnavailable>().having(
            (e) => e.code,
            'code',
            MeetingCode.nothingToDraft,
          ),
        ),
      );
    });

    test('a refusal with no code still shows its sentence', () async {
      // Which is every field-keyed 400: those name a field instead, and
      // the empty code means *show it and offer nothing special*.
      final backend = FakeBackend()
        ..endpoint(
          'recordings/7/audio',
          {'duration_ms': ['A recording can be 90 minutes at most.']},
          status: 400,
        );

      await expectLater(
        repositoryOver(backend).ticketFor(
          '7',
          contentType: 'audio/mp4',
          byteSize: 1024,
          durationMs: 99999999,
        ),
        throwsA(
          isA<MeetingsUnavailable>()
              .having((e) => e.code, 'code', '')
              .having((e) => e.message, 'message', contains('90 minutes')),
        ),
      );
    });
  });

  // The player resolves a path itself; the *browser* does not, and
  // `recording_detail_screen` hands this same link to `openLink`. See
  // `ApiClient.absolute`.
  group('an audio link', () {
    test('comes back absolute, though the server sent a path', () async {
      final backend = FakeBackend()
        ..endpoint('recordings/7/audio/download/', const {
          'url': '/api/v1/files/abc/',
          'expires_in_seconds': 300,
        });

      expect(
        await repositoryOver(backend).audioUrl('7'),
        'https://ledger.example/api/v1/files/abc/',
      );
    });

    test('keeps an object store\'s own URL exactly as it arrived', () async {
      const presigned =
          'https://bucket.s3.eu-west-1.amazonaws.com/7/abc?X-Amz-Signature=d';
      final backend = FakeBackend()
        ..endpoint('recordings/7/audio/download/', const {'url': presigned});

      expect(await repositoryOver(backend).audioUrl('7'), presigned);
    });

    test('stays empty when the server sent none', () async {
      final backend = FakeBackend()
        ..endpoint('recordings/7/audio/download/', const <String, Object?>{});

      expect(await repositoryOver(backend).audioUrl('7'), '');
    });
  });

  group('the export', () {
    test('asks for a format and reads the file as text', () async {
      // `getText`, because the server answers `text/markdown` and every
      // other method here decodes JSON.
      final backend = FakeBackend()
        ..endpoint('recordings/7/export', '# Board meeting\n');

      final document = await repositoryOver(backend).export('7');

      expect(backend.lastUri.queryParameters['format'], 'md');
      expect(document, contains('Board meeting'));
    });

    test('and asks for the transcript only when told to', () async {
      final backend = FakeBackend()
        ..endpoint('recordings/7/export', '# Board meeting\n');

      await repositoryOver(backend).export('7');
      expect(backend.lastUri.queryParameters.containsKey('transcript'), isFalse);

      await repositoryOver(backend).export('7', withTranscript: true);
      expect(backend.lastUri.queryParameters['transcript'], 'true');
    });
  });
}

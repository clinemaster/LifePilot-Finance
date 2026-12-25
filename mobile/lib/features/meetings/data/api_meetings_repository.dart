import 'dart:typed_data';

import '../../../core/api/api_client.dart';
import '../domain/language_hint.dart';
import '../domain/live.dart';
import '../domain/meetings_repository.dart';
import '../domain/minutes.dart';
import '../domain/recording.dart';
import '../domain/transcript.dart';

/// Meetings, from the server.
///
/// ## Translation only
///
/// Every figure arrives finished: `duration_ms`, each segment's
/// `duration_ms`, the minutes' `counts`. Nothing here computes one, and a
/// `+` or `-` over any of them in this file would be the defect Rule 1
/// exists to prevent — `test/meetings/architecture_test.dart` fails the
/// build for it.
///
/// ## Why the refusal codes are read here
///
/// Most of this app treats a refusal as a sentence and shows it. Four of
/// Module C's are different, because they need a different **action** and
/// not a different sentence:
///
/// | code | what the screen does |
/// |---|---|
/// | `meetings.transcription.pending` | keeps polling |
/// | `meetings.transcription.nothing` | stops, and offers nothing |
/// | `meetings.minutes.pending` | keeps polling |
/// | `meetings.minutes.no_transcript` | offers *transcribe first* |
///
/// The code comes **down the wire** beside the sentence, which
/// `backend/api/errors.py` started sending in this stage for exactly this.
/// The first version of this file matched on phrases from the sentence in
/// both languages, which is a second copy of the refusal catalogue living
/// in Dart — the one thing `CLAUDE.md` says no interface may hold.
///
/// The sentence is still the server's. The app never writes its own
/// version of a refusal; it only reads which of them happened.
///
/// ## The upload is three requests
///
/// Ticket, bytes, confirm (decision D18). The bytes go through
/// `ApiClient.putBytes`, which sends **no credential**: the ticket's URL
/// may point at an object store, and the signed token in the path is the
/// authorisation.
class ApiMeetingsRepository implements MeetingsRepository {
  const ApiMeetingsRepository({required this.client});

  final ApiClient client;

  static const String _recordings = '/recordings/';
  static const String _minutes = '/minutes/';

  // --- recordings ---------------------------------------------------------

  @override
  Future<RecordingPage> recordings({
    int limit = 50,
    int offset = 0,
    String search = '',
    TranscriptionState? state,
    MeetingStatus? status,
    DateTime? startedAfter,
    DateTime? startedBefore,
  }) async {
    final body = await client.get(
      _recordings,
      query: {
        'limit': '$limit',
        if (offset > 0) 'offset': '$offset',
        if (search.trim().isNotEmpty) 'search': search.trim(),
        if (state != null) 'transcription_state': state.wire,
        if (status != null) 'status': status.wire,
        if (startedAfter != null) 'started_after': _day(startedAfter),
        if (startedBefore != null) 'started_before': _day(startedBefore),
      },
    );

    return RecordingPage(
      recordings: [for (final row in _rows(body['results'])) _recordingFrom(row)],
      count: _int(body['count']),
      total: _int(body['total_count']),
      nextOffset: body['next_offset'] is int ? body['next_offset'] as int : null,
    );
  }

  /// `YYYY-MM-DD`, which is what the server's date parameters take.
  ///
  /// Written out rather than `toIso8601String().substring(0, 10)`: the
  /// substring is right and reads like a guess, and this is the only
  /// place in the app that sends a bare date.
  static String _day(DateTime when) =>
      '${when.year.toString().padLeft(4, '0')}-'
      '${when.month.toString().padLeft(2, '0')}-'
      '${when.day.toString().padLeft(2, '0')}';

  @override
  Future<MeetingStats> stats() async {
    final body = await client.get('${_recordings}summary/');
    final counts = body['by_status'];

    return MeetingStats(
      total: _int(body['total']),
      totalDurationMs: _int(body['total_duration_ms']),
      awaitingTranscription: _int(body['awaiting_transcription']),
      completed: _int(body['completed']),
      byStatus: counts is Map
          ? {
              for (final entry in counts.entries)
                '${entry.key}': entry.value is int ? entry.value as int : 0,
            }
          : const {},
    );
  }

  @override
  Future<Recording> recording(String id) async =>
      _recordingFrom(await client.get('$_recordings$id/'));

  @override
  Future<Recording> register({
    required bool consentAcknowledged,
    String title = '',
    required int durationMs,
    required LanguageHint languageHint,
    RecordingSource source = RecordingSource.device,
    DateTime? startedAt,
    String description = '',
  }) async {
    final body = await client.post(_recordings, {
      // Sent as it is, always — including `false`. A client that left it
      // out when somebody declined would be asking the server to guess,
      // and the server's answer to a guess is the same refusal either way.
      'consent_acknowledged': consentAcknowledged,
      if (title.trim().isNotEmpty) 'title': title.trim(),
      // Release 2 Phase N. Omitted when blank, so a client that has
      // nothing to say sends nothing — which the server reads as *nobody
      // was asked* rather than as an empty answer.
      if (description.trim().isNotEmpty) 'description': description.trim(),
      'duration_ms': durationMs,
      'language_hint': languageHint.wire,
      'source': source.wire,
      if (startedAt != null)
        'started_at': startedAt.toUtc().toIso8601String(),
    });

    return _recordingFrom(body);
  }

  @override
  Future<Recording> rename(
    String id, {
    String? title,
    LanguageHint? hint,
  }) async {
    // `?` omits the entry when the value is null, which is what a
    // partial update wants: an absent key means *leave this alone*.
    final body = await client.patch('$_recordings$id/', {
      'title': ?title,
      'language_hint': ?hint?.wire,
    });

    return _recordingFrom(body);
  }

  @override
  Future<void> delete(String id) => client.delete('$_recordings$id/');

  // --- the audio ----------------------------------------------------------

  @override
  Future<AudioTicket> ticketFor(
    String id, {
    required String contentType,
    required int byteSize,
    required int durationMs,
  }) async {
    final body = await _refusing(
      () => client.post('$_recordings$id/audio/', {
        'content_type': contentType,
        'byte_size': byteSize,
        'duration_ms': durationMs,
      }),
    );

    return AudioTicket(
      recordingId: id,
      uploadUrl: '${body['upload_url'] ?? ''}',
      contentType: '${body['content_type'] ?? contentType}',
      maxBytes: _int(body['max_bytes']),
    );
  }

  @override
  Future<void> upload(AudioTicket ticket, Uint8List bytes) => client.putBytes(
    ticket.uploadUrl,
    bytes: bytes,
    contentType: ticket.contentType,
  );

  @override
  Future<Recording> confirm(String id) async =>
      _recordingFrom(await client.post('$_recordings$id/audio/confirm/', const {}));

  @override
  Future<String> audioUrl(String id) async {
    final body = await client.get('$_recordings$id/audio/download/');
    // Absolute: this goes to the player *and* to the phone's browser, and
    // a path with no host can be opened by neither. See `ApiClient.absolute`.
    final signed = '${body['url'] ?? ''}';
    if (signed.isEmpty) return signed;
    return client.absolute(signed).toString();
  }

  // --- transcription ------------------------------------------------------

  @override
  Future<Recording> transcribe(String id) async {
    final body = await _refusing(
      () => client.post('$_recordings$id/transcribe/', const {}),
    );

    // Both shapes: a 202 answers `{job, recording}` and a 200 for work
    // already done answers `{recording}`. Reading the inner key keeps the
    // caller from having to know which it got.
    final inner = body['recording'];
    return _recordingFrom(inner is Map ? inner.cast<String, Object?>() : body);
  }

  @override
  Future<TranscriptPage> transcript(
    String id, {
    int limit = 500,
    int offset = 0,
    String search = '',
  }) async {
    final body = await _refusing(
      () => client.get(
        '$_recordings$id/transcript/',
        query: {
          'limit': '$limit',
          if (offset > 0) 'offset': '$offset',
          if (search.trim().isNotEmpty) 'search': search.trim(),
        },
      ),
    );

    final summary = body['transcript'];
    final held = summary is Map ? summary.cast<String, Object?>() : const {};

    return TranscriptPage(
      recordingId: '${body['recording_id'] ?? id}',
      transcriptId: '${held['id'] ?? ''}',
      segments: [for (final row in _rows(body['results'])) _segmentFrom(row)],
      count: _int(body['count']),
      language: '${held['language'] ?? ''}',
      provider: '${held['provider'] ?? ''}',
      hasSpeakerLabels: held['has_speaker_labels'] == true,
      wasTruncated: held['was_truncated'] == true,
      characterCount: _int(held['character_count']),
      wasEdited: held['was_edited'] == true,
      nextOffset: body['next_offset'] is int ? body['next_offset'] as int : null,
      totalCount: _int(body['total_count']),
    );
  }

  @override
  Future<TranscriptSegment> editSegment(
    String transcriptId,
    int index,
    String text,
  ) async {
    final body = await _refusing(
      () => client.patch('/transcripts/$transcriptId/segments/$index/', {
        'text': text,
      }),
    );

    return _segmentFrom(body);
  }

  // --- Release 2 Phase N --------------------------------------------------

  @override
  Future<Recording> describe(
    String id, {
    String? description,
    DateTime? endedAt,
    bool clearEndedAt = false,
    CapturePhase? capturePhase,
    bool? archived,
    int? durationMs,
  }) async {
    final body = await _refusing(
      () => client.patch('$_recordings$id/', {
        'duration_ms': ?durationMs,
        'description': ?description,
        // Two different requests, and the wire tells them apart the only
        // way JSON can: a key that is absent means *leave it*, and a key
        // whose value is null means *there is no end time*.
        if (clearEndedAt)
          'ended_at': null
        else if (endedAt != null)
          'ended_at': endedAt.toUtc().toIso8601String(),
        if (capturePhase != null) 'capture_state': capturePhase.wire,
        'archived': ?archived,
      }),
    );

    return _recordingFrom(body);
  }

  @override
  Future<(LiveSession, LiveStream)> startLive(String recordingId) async {
    final body = await _refusing(
      () => client.post('$_recordings$recordingId/live/', const {}),
    );

    final session = body['session'];
    final stream = body['stream'];
    if (session is! Map || stream is! Map) {
      // A 201 that names no session is worse than a refusal: the caller
      // would carry an empty id into the finalise.
      throw const MeetingsUnavailable('');
    }

    return (
      _liveSessionFrom(session.cast<String, Object?>()),
      _liveStreamFrom(stream.cast<String, Object?>()),
    );
  }

  @override
  Future<List<LiveSession>> liveSessions(String recordingId) async {
    final body = await _refusing(
      () => client.get('$_recordings$recordingId/live/'),
    );

    return [for (final row in _rows(body['results'])) _liveSessionFrom(row)];
  }

  @override
  Future<LiveSession> markLive(
    String sessionId, {
    required LiveSessionState state,
    String? failureCode,
  }) async {
    final body = await _refusing(
      () => client.patch('/live/$sessionId/', {
        'state': state.wire,
        'failure_code': ?failureCode,
      }),
    );

    return _liveSessionFrom(body);
  }

  @override
  Future<Recording> finaliseLive(
    String sessionId, {
    required List<Map<String, Object?>> tokens,
    int claimedAudioMs = 0,
  }) async {
    await _refusing(
      () => client.post('/live/$sessionId/finalise/', {
        // Untouched. The server's parser is the authority on where a
        // sentence breaks — see `HeardSoFar.settled`.
        'tokens': tokens,
        'claimed_audio_ms': claimedAudioMs,
      }),
    );

    // The finalise answers with the session and a transcript summary, not
    // the recording — so the recording is re-read, because every screen
    // after this shows one and a summary is not one.
    return recording(await _recordingIdOf(sessionId));
  }

  /// Which meeting a session belongs to.
  ///
  /// One request, and only on the finalise path. The alternative was for
  /// the caller to hold the recording id alongside the session id for the
  /// length of a meeting, which is two identifiers for one thing — the
  /// mistake `segment_payload` avoids by addressing a segment by index.
  Future<String> _recordingIdOf(String sessionId) async {
    final body = await _refusing(() => client.get('/live/$sessionId/'));
    return '${body['recording_id'] ?? ''}';
  }

  @override
  Future<List<SpeakerVoice>> speakers(String recordingId) async {
    final body = await _refusing(
      () => client.get('$_recordings$recordingId/speakers/'),
    );

    return [
      for (final row in _rows(body['results']))
        SpeakerVoice(
          label: '${row['label'] ?? ''}',
          name: '${row['name'] ?? ''}',
        ),
    ];
  }

  @override
  Future<SpeakerVoice> nameSpeaker(
    String recordingId, {
    required String label,
    required String name,
  }) async {
    final body = await _refusing(
      () => client.put('$_recordings$recordingId/speakers/$label/', {
        'name': name,
      }),
    );

    return SpeakerVoice(
      label: '${body['label'] ?? label}',
      name: '${body['name'] ?? ''}',
    );
  }

  @override
  Future<SegmentHistory> segmentHistory(String transcriptId, int index) async {
    final body = await _refusing(
      () => client.get('/transcripts/$transcriptId/segments/$index/revisions/'),
    );

    return SegmentHistory(
      transcriptId: '${body['transcript_id'] ?? transcriptId}',
      index: _int(body['index']),
      current: '${body['current'] ?? ''}',
      isEdited: body['is_edited'] == true,
      revisions: [
        for (final row in _rows(body['results']))
          SegmentRevision(
            index: _int(row['index']),
            source: '${row['source'] ?? 'person'}',
            text: '${row['text'] ?? ''}',
            createdAt: _time(row['created_at']),
          ),
      ],
    );
  }

  LiveSession _liveSessionFrom(Map<String, Object?> row) => LiveSession(
    id: '${row['id'] ?? ''}',
    recordingId: '${row['recording_id'] ?? ''}',
    state: LiveSessionState.fromName(row['state'] as String?),
    expiresAt: _time(row['expires_at']) ?? DateTime.now(),
    provider: '${row['provider'] ?? ''}',
    clientReferenceId: '${row['client_reference_id'] ?? ''}',
    requestedAt: _time(row['requested_at']),
    startedAt: _time(row['started_at']),
    finishedAt: _time(row['finished_at']),
    claimedAudioMs: _int(row['claimed_audio_ms']),
    segmentCount: _int(row['segment_count']),
    failureCode: row['failure_code'] == null
        ? null
        : '${row['failure_code']}',
  );

  LiveStream _liveStreamFrom(Map<String, Object?> row) {
    final how = row['authorization'];
    final auth = how is Map ? how.cast<String, Object?>() : const {};
    final config = row['config'];
    final protocols = auth['protocols'];

    return LiveStream(
      sessionId: '${row['session_id'] ?? ''}',
      websocketUrl: '${row['websocket_url'] ?? ''}',
      apiKey: '${row['api_key'] ?? ''}',
      expiresAt: _time(row['expires_at']) ?? DateTime.now(),
      // Passed through as the server built it. Nothing here reads a key
      // out of it or adds one to it: the provider refuses a key sent in
      // the start message from 15 January 2027.
      config: config is Map ? config.cast<String, Object?>() : const {},
      authHeader: '${auth['header'] ?? ''}',
      protocols: protocols is List
          ? [for (final one in protocols) '$one']
          : const [],
      inStartMessage: auth['in_start_message'] == true,
      maxSessionDurationSeconds: _int(row['max_session_duration_seconds']),
    );
  }

  // --- minutes ------------------------------------------------------------

  @override
  Future<Minutes?> draftMinutes(String recordingId) async {
    final body = await _refusing(
      () => client.post('$_recordings$recordingId/minutes/', const {}),
    );

    // Null while a job is still running, which is the ordinary answer to
    // a 202: there is nothing to draw yet and the caller polls.
    final inner = body['minutes'];
    if (inner is! Map) return null;
    return _minutesFrom(inner.cast<String, Object?>());
  }

  @override
  Future<Minutes> minutes(String recordingId) async => _minutesFrom(
    await _refusing(() => client.get('$_recordings$recordingId/minutes/')),
  );

  @override
  Future<Minutes> editMinutes(
    String minutesId, {
    String? body,
    List<ItemEdit> items = const [],
  }) async {
    final answer = await _refusing(
      () => client.patch('$_minutes$minutesId/', {
        'body': ?body,
        if (items.isNotEmpty)
          'items': [for (final edit in items) edit.toJson()],
      }),
    );

    return _minutesFrom(answer);
  }

  @override
  Future<Approval> approve(String minutesId) async {
    final body = await _refusing(
      () => client.post('$_minutes$minutesId/approve/', const {}),
    );

    final inner = body['minutes'];

    return Approval(
      minutes: _minutesFrom(
        inner is Map ? inner.cast<String, Object?>() : const {},
      ),
      noteId: '${body['note_id'] ?? ''}',
      wasAlreadyApproved: body['already_approved'] == true,
    );
  }

  @override
  Future<String> export(
    String recordingId, {
    ExportFormat format = ExportFormat.markdown,
    bool withTranscript = false,
  }) => client.getText(
    '$_recordings$recordingId/export/',
    query: {
      'format': format.wire,
      if (withTranscript) 'transcript': 'true',
    },
  );

  // --- reading the wire ---------------------------------------------------

  Recording _recordingFrom(Map<String, Object?> row) {
    final summary = row['transcript'];
    final held = summary is Map ? summary.cast<String, Object?>() : null;
    final drafted = row['minutes'];
    final brief = drafted is Map ? drafted.cast<String, Object?>() : null;

    return Recording(
      id: '${row['id'] ?? ''}',
      title: '${row['title'] ?? ''}',
      source: RecordingSource.fromName(row['source'] as String?),
      startedAt: _time(row['started_at']) ?? DateTime.now(),
      durationMs: _int(row['duration_ms']),
      languageHint: LanguageHint.fromWire(row['language_hint'] as String?),
      // Never null from a server that wrote the row — the column cannot
      // be — so a fallback here is defence against a payload from
      // somewhere else rather than a case that happens.
      consentAcknowledgedAt:
          _time(row['consent_acknowledged_at']) ?? DateTime.now(),
      transcriptionState: TranscriptionState.fromName(
        row['transcription_state'] as String?,
      ),
      // Release 2 Phase N. `status` is the server's own derivation and
      // the app does not recompute it — see `MeetingStatus`.
      description: '${row['description'] ?? ''}',
      endedAt: _time(row['ended_at']),
      archivedAt: _time(row['archived_at']),
      capturePhase: CapturePhase.fromName(row['capture_state'] as String?),
      status: MeetingStatus.fromName(row['status'] as String?),
      hasAudio: row['has_audio'] == true,
      uploadState: AudioUploadState.fromName(row['upload_state'] as String?),
      contentType: '${row['content_type'] ?? ''}',
      byteSize: _int(row['byte_size']),
      checksum: '${row['checksum_sha256'] ?? ''}',
      transcript: held == null ? null : _summaryFrom(held),
      minutes: brief == null ? null : _minutesSummaryFrom(brief),
      createdAt: _time(row['created_at']),
      updatedAt: _time(row['updated_at']),
      deletedAt: _time(row['deleted_at']),
    );
  }

  TranscriptSummary _summaryFrom(Map<String, Object?> row) => TranscriptSummary(
    id: '${row['id'] ?? ''}',
    language: '${row['language'] ?? ''}',
    provider: '${row['provider'] ?? ''}',
    hasSpeakerLabels: row['has_speaker_labels'] == true,
    wasTruncated: row['was_truncated'] == true,
    segmentCount: _int(row['segment_count']),
    characterCount: _int(row['character_count']),
    confidence: row['confidence'] is num
        ? (row['confidence'] as num).toDouble()
        : null,
    wasEdited: row['was_edited'] == true,
    editedAt: _time(row['edited_at']),
    sendsFileOffsite: row['sends_file_offsite'] == true,
  );

  MinutesSummary _minutesSummaryFrom(Map<String, Object?> row) {
    final counts = row['counts'];
    final held = counts is Map ? counts.cast<String, Object?>() : const {};

    return MinutesSummary(
      id: '${row['id'] ?? ''}',
      state: '${row['state'] ?? 'draft'}',
      provider: '${row['provider'] ?? ''}',
      language: '${row['language'] ?? ''}',
      total: _int(held['total']),
      openActions: _int(held['open_actions']),
      generatedAt: _time(row['generated_at']),
      approvedAt: _time(row['approved_at']),
      noteId: row['note_id'] == null ? null : '${row['note_id']}',
    );
  }

  TranscriptSegment _segmentFrom(Map<String, Object?> row) => TranscriptSegment(
    index: _int(row['index']),
    startMs: _int(row['start_ms']),
    endMs: _int(row['end_ms']),
    durationMs: _int(row['duration_ms']),
    speakerLabel: '${row['speaker_label'] ?? ''}',
    speakerName: '${row['speaker_name'] ?? ''}',
    text: '${row['text'] ?? ''}',
    isEdited: row['is_edited'] == true,
    // Absent counts as settled: a stored transcript carries nothing
    // provisional, and reading a missing flag as `false` would draw every
    // line of every uploaded transcript as though it might still change.
    isFinal: row['is_final'] != false,
  );

  Minutes _minutesFrom(Map<String, Object?> row) {
    final counts = row['counts'];
    final held = counts is Map ? counts.cast<String, Object?>() : const {};

    return Minutes(
      id: '${row['id'] ?? ''}',
      recordingId: '${row['recording_id'] ?? ''}',
      state: '${row['state'] ?? 'draft'}',
      body: '${row['body'] ?? ''}',
      // Release 2 Phase Q. §2's short summary beside the detailed one.
      summary: '${row['summary'] ?? ''}',
      counts: MinutesCounts(
        topic: _int(held['topic']),
        point: _int(held['point']),
        decision: _int(held['decision']),
        action: _int(held['action']),
        risk: _int(held['risk']),
        total: _int(held['total']),
        openActions: _int(held['open_actions']),
        unreviewed: _int(held['unreviewed']),
      ),
      items: [for (final item in _rows(row['items'])) _itemFrom(item)],
      provider: '${row['provider'] ?? ''}',
      model: '${row['model'] ?? ''}',
      language: '${row['language'] ?? ''}',
      generatedAt: _time(row['generated_at']),
      approvedAt: _time(row['approved_at']),
      noteId: row['note_id'] == null ? null : '${row['note_id']}',
      updatedAt: _time(row['updated_at']),
    );
  }

  MinutesItem _itemFrom(Map<String, Object?> row) {
    final source = row['source'];
    final cited = source is Map ? source.cast<String, Object?>() : const {};

    return MinutesItem(
      id: '${row['id'] ?? ''}',
      kind: ItemKind.fromName(row['kind'] as String?),
      text: '${row['text'] ?? ''}',
      responsibleName: '${row['responsible_name'] ?? ''}',
      dueOn: _time(row['due_on']),
      state: ItemState.fromName(row['state'] as String?),
      isEdited: row['is_edited'] == true,
      // Release 2 Phase Q. §4's description and topic, §5's priority, and
      // the review status both ask for.
      detail: '${row['detail'] ?? ''}',
      topic: '${row['topic'] ?? ''}',
      priority: ItemPriority.fromName(row['priority'] as String?),
      review: ItemReview.fromName(row['review'] as String?),
      // Not optional, and not defended against: the server drops an item
      // whose citation it could not resolve, so one without a `source` is
      // a server that changed its contract rather than a case to handle.
      source: ItemSource(
        segmentIndex: _int(cited['segment_index']),
        startMs: _int(cited['start_ms']),
        endMs: _int(cited['end_ms']),
        speakerLabel: '${cited['speaker_label'] ?? ''}',
        text: '${cited['text'] ?? ''}',
      ),
    );
  }

  /// Runs one request and turns a refusal into one of ours, code included.
  ///
  /// The code is whatever the server sent. Nothing here interprets it:
  /// `MeetingCode` holds the four the screens act on, and an unrecognised
  /// one means *show the sentence and offer nothing special*, which is
  /// right for every refusal this app has no separate action for.
  Future<Map<String, dynamic>> _refusing(
    Future<Map<String, dynamic>> Function() request,
  ) async {
    try {
      return await request();
    } on ApiRejected catch (rejected) {
      throw MeetingsUnavailable(rejected.message, code: rejected.code);
    } on ApiNotFound catch (missing) {
      throw MeetingsUnavailable(missing.message, code: missing.code);
    }
  }

  static List<Map<String, Object?>> _rows(Object? value) => [
    if (value is List)
      for (final row in value)
        if (row is Map) row.cast<String, Object?>(),
  ];

  static int _int(Object? value) => switch (value) {
    final int number => number,
    final num number => number.round(),
    final String text => int.tryParse(text) ?? 0,
    _ => 0,
  };

  static DateTime? _time(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value)?.toLocal();
  }
}

import 'dart:typed_data';

import '../../../core/l10n/strings.dart';

import '../../../core/api/api_client.dart';
import '../../../core/review/broken_reads.dart';
import '../domain/language_hint.dart';
import '../domain/live.dart';
import '../domain/transcription_stream.dart';
import '../domain/meetings_repository.dart';
import '../domain/minutes.dart';
import '../domain/recording.dart';
import '../domain/transcript.dart';

/// Which awkward state a mock build is playing.
///
/// Every list in this app has an error state, and a mock that cannot reach
/// one means every screen is reviewed against behaviour that does not ship.
/// `MockNotesScenario` learned that in Stage 7; this has it from the start.
enum MockMeetingsScenario {
  normal,

  /// The **server** refuses the list, with its own sentence.
  ///
  /// Kept beside Review controls' *break every read* switch (Stage 23)
  /// rather than replaced by it, because the two are different states: a
  /// refusal the server worded and a connection that is not there. The
  /// notepad's and the wallet's own scenarios *were* replaced, because
  /// what they produced was `ApiUnreachable` — the same thing the switch
  /// produces, from two more places.
  loadingFails,

  /// Every transcription refuses with *this server cannot transcribe yet* —
  /// which is what a real deployment with no Whisper binary does, and the
  /// most likely thing a reviewer will meet.
  transcriptionUnavailable,

  /// Release 2 Phase N. Live transcription is not configured, which is
  /// what **every** deployment answers until somebody sets a key — so it
  /// is the first thing a reviewer should be able to see, and it is a
  /// different sentence from `transcriptionUnavailable`: that one says
  /// *this recording cannot be transcribed*, and this one says *you can
  /// still record and transcribe afterwards*.
  liveUnavailable,

  /// The day's live allowance is spent. Counted separately from
  /// `outOfAllowance` because the server counts the two separately — a
  /// person who transcribes their uploads should not find they can no
  /// longer record.
  liveOutOfAllowance,

  /// The recording holds no speech. A 409 that means *stop asking*.
  nothingSpoken,

  /// The day's allowance is spent.
  outOfAllowance,

  /// Nothing in the transcript reads as a decision or an action.
  nothingToDraft,

  /// The upload fails after the ticket. Reachable only with a fake
  /// recorder, and the reason the recorder controller has a retry.
  uploadFails,

  /// The account's storage allowance is spent, so the ticket is refused
  /// before any bytes move (Stage 14, risk R51). Distinct from
  /// [outOfAllowance], which is the *daily transcription* ceiling: one
  /// means *delete something*, the other means *come back tomorrow*.
  outOfSpace,
}

/// One recording, as a test or a seed describes it.
class HeldRecording {
  HeldRecording({
    required this.id,
    this.title = 'Board meeting',
    this.source = RecordingSource.device,
    DateTime? startedAt,
    this.durationMs = 25 * 60 * 1000,
    this.languageHint = LanguageHint.mixed,
    DateTime? consentAt,
    this.stored = true,
    this.ticketed = false,
    this.transcriptionState = TranscriptionState.none,
    this.said,
    this.minutesState,
    this.deletedAt,
    // --- Release 2 Phase N ---------------------------------------------
    this.description = '',
    this.endedAt,
    this.archivedAt,
    this.capturePhase = CapturePhase.captured,
    this.transcriptProvider = 'local',
    this.transcriptSendsOffsite = false,
  }) : startedAt = startedAt ?? DateTime(2026, 12, 9, 14, 30),
       consentAcknowledgedAt =
           consentAt ?? startedAt ?? DateTime(2026, 12, 9, 14, 29);

  final String id;
  String title;
  final RecordingSource source;
  final DateTime startedAt;
  int durationMs;
  LanguageHint languageHint;
  final DateTime consentAcknowledgedAt;
  bool stored;

  /// Whether a ticket has been issued and the bytes have not arrived.
  ///
  /// Release 2 Phase O. Distinct from `!stored`, which is also true of a
  /// meeting that never asked for a ticket at all.
  bool ticketed;
  TranscriptionState transcriptionState;

  // --- Release 2 Phase N ---------------------------------------------

  String description;
  DateTime? endedAt;
  DateTime? archivedAt;

  /// `captured` by default, which is what every seeded meeting is and
  /// what every row written before this phase was.
  CapturePhase capturePhase;

  /// Which engine produced the transcript, and whether the audio left the
  /// server to do it.
  ///
  /// Two fields on the *recording* rather than on a transcript object,
  /// because this mock has no transcript row — it keys segments on the
  /// recording — and these are the two things the summary carries that a
  /// live transcript differs from an uploaded one by.
  String transcriptProvider;
  bool transcriptSendsOffsite;

  /// What was said, as `(startMs, endMs, text, speaker)`.
  ///
  /// Given rather than generated so a test can put a decision in a meeting
  /// and see it come out as one — which is what makes the drafting worth
  /// testing at all.
  List<(int, int, String, String)>? said;

  /// `draft`, `approved`, or null for a meeting nobody has drafted.
  String? minutesState;

  DateTime? deletedAt;
}

/// The meetings server, played locally.
///
/// ## What it is for
///
/// The same thing every other mock here is for: the module stays
/// reviewable without a backend, and every state worth seeing is
/// reachable. For this module that matters more than usual, because the
/// states are expensive to reach for real — a transcription needs a
/// Whisper binary, and a 429 needs ten of them in a day.
///
/// ## It plays the refusals too
///
/// Including their **codes**, because the screens act on four of them. A
/// mock that answered every failure with the same thing would mean the
/// *keep polling* and *stop asking* paths were never reviewed, and those
/// are the two a user actually notices.
///
/// ## Where the numbers come from
///
/// The ceilings below mirror the server's, and
/// `tests/test_api_recordings.py` reads this file to keep them in step — a
/// mock quietly disagreeing with the server is worse than no mock, because
/// every screen is then reviewed against behaviour that does not ship.
class MockMeetingsRepository implements MeetingsRepository {
  MockMeetingsRepository({
    required this.now,
    required this.strings,
    this.delay = const Duration(milliseconds: 220),
    this.scenario = MockMeetingsScenario.normal,
    List<HeldRecording>? recordings,
    this.readsFail = readsWork,
    this.writesFail = readsWork,
  }) {
    _held.addAll(recordings ?? _seeded());
  }

  /// Whether a read should fail, asked **at the moment of the read**.
  ///
  /// Review controls' one switch (Stage 23, risk R72), so the error state
  /// every list has is reachable in a build with no backend. A callback
  /// rather than a flag on the instance for the reason `now` is one: the
  /// answer can change without this object being rebuilt, and rebuilding
  /// it would throw away the seeded data somebody is looking at.
  final bool Function() readsFail;

  /// Whether a **write** should fail, asked at the moment of the write.
  ///
  /// Release 2 Phase P. `readsFail` is Review controls' switch and is
  /// about reads by name and by intent — every list in the app has an
  /// error state, and that switch is how a reviewer reaches them.
  ///
  /// §7 added a state that switch cannot produce: *there is no network at
  /// all*, where registering a recording fails before any byte of audio
  /// moves. That is the condition the upload queue exists for, and
  /// `test/meetings/upload_queue_test.dart` is what drives it.
  ///
  /// Defaults to never, so every existing caller is untouched — the same
  /// shape, and the same reason, as `readsFail`.
  final bool Function() writesFail;

  final DateTime Function() now;
  final AppStrings strings;
  final Duration delay;

  MockMeetingsScenario scenario;

  // --- the server's own numbers -------------------------------------------

  /// `lifepilot_api.storage.MAX_DURATION_MS` — decision D72.
  static const int maxDurationMs = 90 * 60 * 1000;

  /// `lifepilot_api.storage.MAX_BYTES`, the audio half.
  static const Map<String, int> maxFileBytes = {
    'audio/mp4': 150 * 1024 * 1024,
    'audio/wav': 150 * 1024 * 1024,
  };

  /// `meetings.limits.MAX_RECORDINGS_PER_ACCOUNT`.
  static const int maxRecordings = 1000;

  /// `meetings.limits.MAX_SEGMENT_CHARACTERS`.
  static const int maxSegmentCharacters = 2000;

  /// `meetings.limits.MAX_ITEM_CHARACTERS`.
  static const int maxItemCharacters = 300;

  /// `meetings.limits.MAX_TITLE`.
  static const int maxTitle = 160;

  /// `LIFEPILOT_TRANSCRIPTION_DAILY_LIMIT` and its minutes twin.
  static const int dailyLimit = 10;

  static Set<String> get acceptedTypes => maxFileBytes.keys.toSet();

  final List<HeldRecording> _held = [];
  final Map<String, Minutes> _minutes = {};
  final Map<String, List<TranscriptSegment>> _segments = {};

  /// Recordings a drafting job has already run on and written nothing for.
  ///
  /// The server knows this from the job row — a `SUCCEEDED` minutes job
  /// with no `Minutes` to show for it is *nothing in this reads as a
  /// decision*, and it answers 409 rather than the 404 that means nobody
  /// has asked. Without remembering it here, the mock offered **Draft the
  /// minutes** again the moment a draft came back empty, which is the one
  /// thing that screen must never do: the answer will not change, and the
  /// button would spend somebody's allowance to say so twice.
  final Set<String> _foundNothing = {};

  // --- Release 2 Phase N --------------------------------------------------

  /// Live sessions, newest last, keyed by their own id.
  final Map<String, LiveSession> _live = {};

  /// What the owner calls each voice, per recording. **Per recording**,
  /// which is the server's rule and the one worth reproducing: an alias
  /// that leaked between meetings would be the voice matching this
  /// product refuses to do.
  final Map<String, Map<String, String>> _aliases = {};

  /// Every version of a sentence, keyed `recordingId:index`. Written
  /// lazily on the first edit, exactly as the server writes it.
  final Map<String, List<SegmentRevision>> _revisions = {};

  /// `meetings.limits.MAX_SEGMENT_REVISIONS`.
  static const int maxSegmentRevisions = 50;

  /// `LIFEPILOT_LIVE_DAILY_LIMIT`.
  static const int liveDailyLimit = 10;

  int _nextId = 100;

  /// What was asked of it, for a test that wants to know an upload happened
  /// rather than only that a screen changed.
  final List<String> asked = [];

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
    if (readsFail()) throw const ApiUnreachable();
    await _wait();
    _failIfAsked();

    final live = _held.where((one) => one.deletedAt == null).toList()
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));

    var found = live;
    final words = search.trim().toLowerCase();
    if (words.isNotEmpty) {
      // Titles only, which is what the server searches — see
      // `docs/MEETINGS.md` section 8 on why a transcript is not searched.
      found = found
          .where((one) => one.title.toLowerCase().contains(words))
          .toList();
    }
    if (state != null) {
      found = found.where((one) => one.transcriptionState == state).toList();
    }

    // Release 2 Phase P, §3. The server filters on the **derived**
    // status, so this does too — through `_recordingOf`, which is the
    // same derivation every row on the screen already went through.
    // Asking the row itself would be a second answer to the question
    // `status.of` exists to answer once.
    if (status != null) {
      found = found
          .where((one) => _recordingOf(one).status == status)
          .toList();
    }
    if (startedAfter != null) {
      final from = DateTime(
        startedAfter.year,
        startedAfter.month,
        startedAfter.day,
      );
      found = found.where((one) => !one.startedAt.isBefore(from)).toList();
    }
    if (startedBefore != null) {
      // The whole of the day somebody picked, which is what a person
      // who chooses the 5th means. The server's `__date__lte` does the
      // same thing in SQL.
      final until = DateTime(
        startedBefore.year,
        startedBefore.month,
        startedBefore.day,
      ).add(const Duration(days: 1));
      found = found.where((one) => one.startedAt.isBefore(until)).toList();
    }

    final page = found.skip(offset).take(limit).toList();

    return RecordingPage(
      recordings: [for (final one in page) _recordingOf(one)],
      count: found.length,
      total: live.length,
      nextOffset: offset + limit < found.length ? offset + limit : null,
    );
  }

  @override
  Future<MeetingStats> stats() async {
    if (readsFail()) throw const ApiUnreachable();
    await _wait();

    // The server's arithmetic, in the server's order — `overview.py`
    // reads a status for every row and counts the four figures from the
    // same pass. A mock that counted some other way is a mock a reviewer
    // cannot trust, and `tests/test_api_recordings.py` holds the two
    // together.
    final live = _held.where((one) => one.deletedAt == null).toList();
    final counts = <String, int>{};
    var duration = 0;
    var awaiting = 0;
    var completed = 0;

    for (final held in live) {
      final one = _recordingOf(held);
      counts[one.status.wire] = (counts[one.status.wire] ?? 0) + 1;
      if (one.durationMs > 0) duration += one.durationMs;

      if (one.transcriptionState == TranscriptionState.done) {
        completed += 1;
      } else if (one.hasAudio &&
          one.transcriptionState != TranscriptionState.unsupported &&
          one.transcriptionState != TranscriptionState.queued &&
          one.transcriptionState != TranscriptionState.running) {
        awaiting += 1;
      }
    }

    return MeetingStats(
      total: live.length,
      totalDurationMs: duration,
      awaitingTranscription: awaiting,
      completed: completed,
      byStatus: counts,
    );
  }

  @override
  Future<Recording> recording(String id) async {
    if (readsFail()) throw const ApiUnreachable();
    await _wait();
    return _recordingOf(_find(id));
  }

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
    if (writesFail()) throw const ApiUnreachable();
    await _wait();

    // The server's first check, and in the same order: a recording that
    // was going to be refused for want of consent must not be refused for
    // anything else first.
    if (!consentAcknowledged) {
      throw MeetingsUnavailable(
        strings.meetConsentRequired,
        code: 'meetings.consent.required',
      );
    }

    if (_held.where((one) => one.deletedAt == null).length >= maxRecordings) {
      throw MeetingsUnavailable(
        strings.meetTooManyRecordings(maxRecordings),
        code: 'meetings.recording.too_many',
      );
    }

    final began = startedAt ?? now();
    final held = HeldRecording(
      id: '${_nextId++}',
      title: title.trim().isEmpty ? _defaultTitle(began) : title.trim(),
      source: source,
      startedAt: began,
      durationMs: durationMs,
      languageHint: languageHint,
      description: description.trim(),
      // The server stamps this, which is the whole point of it, so the
      // mock does too — and never from a value a caller passed.
      consentAt: now(),
      stored: false,
    );

    _held.add(held);
    asked.add('register:${held.id}');
    return _recordingOf(held);
  }

  @override
  Future<Recording> rename(
    String id, {
    String? title,
    LanguageHint? hint,
  }) async {
    await _wait();
    final held = _find(id);

    if (title != null) {
      final settled = title.trim();
      held.title = settled.isEmpty ? _defaultTitle(held.startedAt) : settled;
    }
    if (hint != null) held.languageHint = hint;

    return _recordingOf(held);
  }

  @override
  Future<void> delete(String id) async {
    await _wait();
    _find(id).deletedAt = now();
  }

  // --- the audio ----------------------------------------------------------

  @override
  Future<AudioTicket> ticketFor(
    String id, {
    required String contentType,
    required int byteSize,
    required int durationMs,
  }) async {
    if (writesFail()) throw const ApiUnreachable();
    await _wait();
    final held = _find(id);

    if (held.stored) {
      throw MeetingsUnavailable(
        strings.meetAudioAlreadyStored,
        code: 'meetings.audio.already_stored',
      );
    }

    // The account's allowance, checked before the duration for the
    // reason the server checks it there: a meeting that will not fit is
    // a reason to free some space, where a ninety-one-minute one is a
    // reason to record less.
    if (scenario == MockMeetingsScenario.outOfSpace) {
      throw MeetingsUnavailable(
        strings.meetNoSpace,
        code: 'storage.quota.exceeded',
      );
    }

    // Ninety minutes, checked **here**: before any bytes move, which is
    // the only moment refusing is cheap.
    if (durationMs > maxDurationMs) {
      throw MeetingsUnavailable(
        strings.meetTooLong(maxDurationMs ~/ 60000),
        code: 'storage.file.duration.too_long',
      );
    }
    if (durationMs <= 0) {
      throw MeetingsUnavailable(
        strings.meetNothingRecorded,
        code: 'storage.file.empty',
      );
    }

    final ceiling = maxFileBytes[contentType];
    if (ceiling == null) {
      throw MeetingsUnavailable(
        strings.meetNotAudio(contentType),
        code: 'meetings.audio.type.unsupported',
      );
    }
    if (byteSize > ceiling) {
      throw MeetingsUnavailable(
        strings.meetAudioTooBig(ceiling ~/ (1024 * 1024)),
        code: 'storage.file.too_large',
      );
    }

    held.durationMs = durationMs;
    // Phase O. A ticket makes a row `ticketed`, which is the only thing
    // that does — the server sets both together in one save.
    held.ticketed = true;
    return AudioTicket(
      recordingId: id,
      uploadUrl: '/files/upload/mock-${held.id}/',
      contentType: contentType,
      maxBytes: ceiling,
    );
  }

  @override
  Future<void> upload(AudioTicket ticket, Uint8List bytes) async {
    if (writesFail()) throw const ApiUnreachable();
    await _wait();
    asked.add('upload:${ticket.recordingId}:${bytes.length}');

    if (scenario == MockMeetingsScenario.uploadFails) {
      throw MeetingsUnavailable(strings.meetUploadFailed);
    }
  }

  @override
  Future<Recording> confirm(String id) async {
    if (writesFail()) throw const ApiUnreachable();
    await _wait();
    final held = _find(id);
    held.stored = true;
    held.ticketed = false;
    asked.add('confirm:$id');
    return _recordingOf(held);
  }

  @override
  Future<String> audioUrl(String id) async {
    await _wait();
    final held = _find(id);
    if (!held.stored) {
      throw MeetingsUnavailable(
        strings.meetAudioMissing,
        code: 'meetings.audio.not_stored',
      );
    }
    return 'https://example.invalid/mock-audio/${held.id}.m4a';
  }

  // --- transcription ------------------------------------------------------

  @override
  Future<Recording> transcribe(String id) async {
    await _wait();
    final held = _find(id);

    if (!held.stored) {
      throw MeetingsUnavailable(
        strings.meetAudioMissing,
        code: 'meetings.audio.not_stored',
      );
    }

    asked.add('transcribe:$id');

    switch (scenario) {
      case MockMeetingsScenario.transcriptionUnavailable:
        held.transcriptionState = TranscriptionState.failed;
        throw MeetingsUnavailable(
          strings.meetTranscribeUnavailable,
          code: 'meetings.transcription.unavailable',
        );
      case MockMeetingsScenario.outOfAllowance:
        throw MeetingsUnavailable(
          strings.meetTranscribeLimit(dailyLimit),
          code: MeetingCode.transcriptionLimit,
        );
      case MockMeetingsScenario.nothingSpoken:
        held.transcriptionState = TranscriptionState.unsupported;
        return _recordingOf(held);
      default:
        break;
    }

    // The inline runner, played: by the time this returns the work is
    // done, which is what the default `LIFEPILOT_JOB_RUNNER` does.
    held.transcriptionState = TranscriptionState.done;
    _segments[id] = _transcriptOf(held);
    return _recordingOf(held);
  }

  @override
  Future<TranscriptPage> transcript(
    String id, {
    int limit = 500,
    int offset = 0,
    String search = '',
  }) async {
    await _wait();
    final held = _find(id);
    final rows = _segments[id];

    if (rows == null) {
      // The four answers, and the codes that tell them apart. A client
      // that could not would either spin forever or give up on something
      // that is coming.
      if (held.transcriptionState.isWorking) {
        throw MeetingsUnavailable(
          strings.meetTranscribePending,
          code: MeetingCode.transcriptionPending,
        );
      }
      if (held.transcriptionState == TranscriptionState.unsupported) {
        throw MeetingsUnavailable(
          strings.meetNothingSpoken,
          code: MeetingCode.nothingSpoken,
        );
      }
      if (held.transcriptionState == TranscriptionState.failed) {
        throw MeetingsUnavailable(
          strings.meetTranscribeFailed,
          code: 'meetings.transcription.failed',
        );
      }
      throw MeetingsUnavailable(
        strings.meetNotTranscribedYet,
        code: 'meetings.transcription.nothing',
      );
    }

    // Release 2 Phase P, §8. Case-folded containment, which is what
    // `casefold()` does on the server — a mock that matched differently
    // would make every review of this screen a review of behaviour that
    // does not ship.
    final words = search.trim().toLowerCase();
    final found = words.isEmpty
        ? rows
        : [
            for (final one in rows)
              if (one.text.toLowerCase().contains(words)) one,
          ];

    final page = found.skip(offset).take(limit).toList();

    return TranscriptPage(
      recordingId: id,
      transcriptId: 't$id',
      segments: page,
      count: found.length,
      totalCount: rows.length,
      language: held.languageHint == LanguageHint.english ? 'en' : 'sw',
      provider: 'local',
      characterCount: rows.fold(0, (sum, one) => sum + one.text.length),
      wasEdited: rows.any((one) => one.isEdited),
      nextOffset: offset + limit < rows.length ? offset + limit : null,
    );
  }

  @override
  Future<TranscriptSegment> editSegment(
    String transcriptId,
    int index,
    String text,
  ) async {
    await _wait();

    final id = transcriptId.startsWith('t')
        ? transcriptId.substring(1)
        : transcriptId;
    final rows = _segments[id];
    if (rows == null) {
      throw MeetingsUnavailable(
        strings.meetTranscriptMissing,
        code: 'meetings.transcript.unknown',
      );
    }

    final at = rows.indexWhere((one) => one.index == index);
    if (at < 0) {
      throw MeetingsUnavailable(
        strings.meetSegmentMissing,
        code: 'meetings.transcript.segment.unknown',
      );
    }

    // The server's two refusals, in the server's order.
    final settled = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ');
    if (settled.isEmpty) {
      throw MeetingsUnavailable(
        strings.meetSegmentEmpty,
        code: 'meetings.transcript.segment.empty',
      );
    }
    if (settled.length > maxSegmentCharacters) {
      throw MeetingsUnavailable(
        strings.meetSegmentTooLong(maxSegmentCharacters),
        code: 'meetings.transcript.segment.too_long',
      );
    }

    final changed = rows[at].copyWith(text: settled, isEdited: true);
    rows[at] = changed;
    asked.add('editSegment:$id:$index');
    return changed;
  }

  // --- minutes ------------------------------------------------------------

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
    await _wait();
    final held = _find(id);

    if (durationMs != null) held.durationMs = durationMs;

    if (description != null) held.description = description;
    if (clearEndedAt) {
      held.endedAt = null;
    } else if (endedAt != null) {
      held.endedAt = endedAt;
    }
    if (capturePhase != null) held.capturePhase = capturePhase;
    if (archived != null) {
      // The server stamps the time and does not move it on a second
      // identical request — *when was this filed away* has one answer.
      if (archived) {
        held.archivedAt ??= now();
      } else {
        held.archivedAt = null;
      }
    }

    asked.add('describe:$id');
    return _recordingOf(held);
  }

  @override
  Future<(LiveSession, LiveStream)> startLive(String recordingId) async {
    await _wait();
    final held = _find(recordingId);

    if (scenario == MockMeetingsScenario.liveUnavailable) {
      throw MeetingsUnavailable(
        strings.liveUnavailable,
        code: MeetingCode.liveUnavailable,
      );
    }
    if (scenario == MockMeetingsScenario.liveOutOfAllowance ||
        _live.length >= liveDailyLimit) {
      throw MeetingsUnavailable(
        strings.meetTranscribeLimit(liveDailyLimit),
        code: MeetingCode.liveLimit,
      );
    }

    asked.add('startLive:$recordingId');

    final id = '${_nextId++}';
    final session = LiveSession(
      id: id,
      recordingId: held.id,
      state: LiveSessionState.requested,
      expiresAt: now().add(const Duration(minutes: 10)),
      provider: 'soniox',
      clientReferenceId: 'lp-mock-$id',
      requestedAt: now(),
    );
    _live[id] = session;

    // A key shaped like the real one and worth nothing. The mock is the
    // one place in this app a reviewer sees this flow, so the **shape**
    // has to be right — a client that only ever saw an empty string here
    // would not be exercising the code that carries one.
    return (
      session,
      LiveStream(
        sessionId: id,
        websocketUrl: 'wss://stt-rt.example.invalid/transcribe-websocket',
        apiKey: 'snx_temp_mock_not_a_real_key',
        expiresAt: session.expiresAt,
        config: {
          'model': 'stt-rt-v6',
          'audio_format': 'auto',
          'enable_speaker_diarization': true,
          'enable_language_identification': true,
          // Only a real language code travels. `mixed` and `unknown`
          // are not language codes, and sending one would be inventing a
          // parameter value — the server omits the key for both.
          if (held.languageHint == LanguageHint.english ||
              held.languageHint == LanguageHint.swahili)
            'language_hints': [held.languageHint.wire],
        },
        authHeader: 'Authorization: Bearer <api_key>',
        protocols: const ['soniox-api-key', '<api_key>'],
        maxSessionDurationSeconds: maxDurationMs ~/ 1000,
      ),
    );
  }

  @override
  Future<List<LiveSession>> liveSessions(String recordingId) async {
    await _wait();
    if (readsFail()) throw const ApiUnreachable();
    _find(recordingId);

    return [
      for (final one in _live.values)
        if (one.recordingId == recordingId) one,
    ].reversed.toList();
  }

  @override
  Future<LiveSession> markLive(
    String sessionId, {
    required LiveSessionState state,
    String? failureCode,
  }) async {
    await _wait();
    final standing = _live[sessionId];
    if (standing == null) {
      throw MeetingsUnavailable(
        strings.liveKeyRefused,
        code: 'meetings.live.unknown',
      );
    }
    if (!standing.isOpen) {
      throw MeetingsUnavailable(
        strings.liveKeyRefused,
        code: MeetingCode.liveClosed,
      );
    }

    final moved = LiveSession(
      id: standing.id,
      recordingId: standing.recordingId,
      state: state,
      expiresAt: standing.expiresAt,
      provider: standing.provider,
      clientReferenceId: standing.clientReferenceId,
      requestedAt: standing.requestedAt,
      startedAt: state == LiveSessionState.streaming
          ? now()
          : standing.startedAt,
      finishedAt: state == LiveSessionState.failed ? now() : null,
      claimedAudioMs: standing.claimedAudioMs,
      segmentCount: standing.segmentCount,
      failureCode: failureCode,
    );
    _live[sessionId] = moved;
    asked.add('markLive:$sessionId:${state.wire}');
    return moved;
  }

  @override
  Future<Recording> finaliseLive(
    String sessionId, {
    required List<Map<String, Object?>> tokens,
    int claimedAudioMs = 0,
  }) async {
    await _wait();
    final standing = _live[sessionId];
    if (standing == null) {
      throw MeetingsUnavailable(
        strings.liveKeyRefused,
        code: 'meetings.live.unknown',
      );
    }
    if (standing.state == LiveSessionState.finished ||
        standing.state == LiveSessionState.failed) {
      throw MeetingsUnavailable(
        strings.liveKeyRefused,
        code: MeetingCode.liveClosed,
      );
    }

    // The same reading the server does: group the settled tokens, and
    // refuse a stream that produced no words. `groupTokens` is the
    // display grouping rather than the server's own — which is honest for
    // a mock, because what it is standing in for is a *stored* transcript
    // and the shape is what a screen is reviewed against.
    final settled = [
      for (final token in tokens)
        if (token['is_final'] != false) token,
    ];
    final heard = groupTokens(settled);

    if (heard.isEmpty) {
      throw MeetingsUnavailable(
        strings.liveNothingHeard,
        code: MeetingCode.liveNothing,
      );
    }

    final held = _find(standing.recordingId);
    _segments[held.id] = heard;
    held.transcriptionState = TranscriptionState.done;
    // The one fact that tells a live transcript from an uploaded one.
    held.transcriptProvider = 'soniox';
    held.transcriptSendsOffsite = true;

    _live[sessionId] = LiveSession(
      id: standing.id,
      recordingId: standing.recordingId,
      state: LiveSessionState.finished,
      expiresAt: standing.expiresAt,
      provider: standing.provider,
      clientReferenceId: standing.clientReferenceId,
      requestedAt: standing.requestedAt,
      startedAt: standing.startedAt,
      finishedAt: now(),
      claimedAudioMs: claimedAudioMs,
      segmentCount: heard.length,
    );

    asked.add('finaliseLive:$sessionId');
    return _recordingOf(held);
  }

  @override
  Future<List<SpeakerVoice>> speakers(String recordingId) async {
    await _wait();
    if (readsFail()) throw const ApiUnreachable();

    final held = _find(recordingId);
    final rows = _segments[held.id];
    if (rows == null) {
      throw MeetingsUnavailable(
        strings.meetTranscriptMissing,
        code: 'meetings.transcript.unknown',
      );
    }

    // Read from the segments, never trusted from a caller — the server's
    // rule, and what makes an invented label a refusal rather than a row.
    final labels = <String>{
      for (final one in rows)
        if (one.speakerLabel.isNotEmpty) one.speakerLabel,
    }.toList()..sort();

    final named = _aliases[held.id] ?? const <String, String>{};
    return [
      for (final label in labels)
        SpeakerVoice(label: label, name: named[label] ?? ''),
    ];
  }

  @override
  Future<SpeakerVoice> nameSpeaker(
    String recordingId, {
    required String label,
    required String name,
  }) async {
    await _wait();
    final voices = await speakers(recordingId);

    if (!voices.any((one) => one.label == label)) {
      throw MeetingsUnavailable(
        strings.speakerUnnamed(label),
        code: MeetingCode.speakerUnknown,
      );
    }

    final tidied = name.trim();
    final named = _aliases.putIfAbsent(recordingId, () => {});
    if (tidied.isEmpty) {
      // Clearing a name removes the row, which is what the server does
      // and what a person clearing a field means.
      named.remove(label);
    } else {
      named[label] = tidied;
    }

    asked.add('nameSpeaker:$recordingId:$label');
    return SpeakerVoice(label: label, name: tidied);
  }

  @override
  Future<SegmentHistory> segmentHistory(String transcriptId, int index) async {
    await _wait();
    if (readsFail()) throw const ApiUnreachable();

    // The mock keys a transcript on its recording, which is what
    // `transcript()` hands back as `transcriptId` — one id, not two.
    final rows = _segments[transcriptId];
    if (rows == null || index >= rows.length) {
      throw MeetingsUnavailable(
        strings.meetTranscriptMissing,
        code: 'meetings.transcript.segment.unknown',
      );
    }

    final standing = rows[index];
    return SegmentHistory(
      transcriptId: transcriptId,
      index: index,
      current: standing.text,
      isEdited: standing.isEdited,
      revisions: List.unmodifiable(
        _revisions['$transcriptId:$index'] ?? const <SegmentRevision>[],
      ),
    );
  }

  @override
  Future<Minutes?> draftMinutes(String recordingId) async {
    await _wait();
    final held = _find(recordingId);

    final existing = _minutes[recordingId];
    if (existing != null) return existing;

    if (_segments[recordingId] == null) {
      throw MeetingsUnavailable(
        strings.meetNeedsTranscriptFirst,
        code: MeetingCode.noTranscript,
      );
    }

    if (scenario == MockMeetingsScenario.outOfAllowance) {
      throw MeetingsUnavailable(
        strings.meetMinutesLimit(dailyLimit),
        code: MeetingCode.minutesLimit,
      );
    }

    asked.add('draft:$recordingId');

    final drafted = _draftFrom(recordingId, _segments[recordingId]!);
    if (drafted == null || scenario == MockMeetingsScenario.nothingToDraft) {
      // Nothing was written, which is what the server does: the job
      // succeeded and the answer is *there are no minutes in this*. Noted
      // down, because that is what the job row would have recorded.
      _foundNothing.add(recordingId);
      return null;
    }

    _minutes[recordingId] = drafted;
    held.minutesState = 'draft';
    return drafted;
  }

  @override
  Future<Minutes> minutes(String recordingId) async {
    await _wait();
    final held = _find(recordingId);
    final found = _minutes[recordingId];

    if (found == null) {
      if (scenario == MockMeetingsScenario.nothingToDraft ||
          _foundNothing.contains(recordingId)) {
        throw MeetingsUnavailable(
          strings.meetNothingToDraft,
          code: MeetingCode.nothingToDraft,
        );
      }
      if (_segments[recordingId] == null) {
        throw MeetingsUnavailable(
          strings.meetNeedsTranscriptFirst,
          code: MeetingCode.noTranscript,
        );
      }
      throw MeetingsUnavailable(
        // **A sentence of its own, not the screen's title.**
        //
        // This threw `meetNoMinutesYet` — the heading the empty state
        // already shows — so a mock build drew *"No minutes yet"* above
        // *"No minutes yet"*. The server never did that: its sentence for
        // this code is a fuller one, and a mock quietly saying something
        // different from the server is the thing that makes a screen
        // reviewable against behaviour that does not ship.
        strings.meetNoMinutesDrafted,
        // Not `.nothing`, which means *the engine looked and found
        // nothing*. Nobody has asked yet, and that is an offer to make.
        code: 'meetings.minutes.none',
      );
    }

    // Keeps the row and the summary in step, the way the server does by
    // reading one table twice.
    held.minutesState = found.state;
    return found;
  }

  @override
  Future<Minutes> editMinutes(
    String minutesId, {
    String? body,
    List<ItemEdit> items = const [],
  }) async {
    await _wait();

    final entry = _minutesEntry(minutesId);
    var found = entry.value;

    if (found.isApproved) {
      throw MeetingsUnavailable(
        strings.meetAlreadyApproved,
        code: 'meetings.minutes.already_approved',
      );
    }

    if (body != null) found = found.copyWith(body: body);

    var changed = [...found.items];
    for (final edit in items) {
      final at = changed.indexWhere((one) => one.id == edit.id);
      if (at < 0) {
        throw MeetingsUnavailable(
          strings.meetItemMissing,
          code: 'meetings.minutes.item.unknown',
        );
      }

      if (edit.text != null) {
        final settled = edit.text!
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .join(' ');
        if (settled.isEmpty) {
          throw MeetingsUnavailable(
            strings.meetItemEmpty,
            code: 'meetings.minutes.item.empty',
          );
        }
        if (settled.length > maxItemCharacters) {
          throw MeetingsUnavailable(
            strings.meetItemTooLong(maxItemCharacters),
            code: 'meetings.minutes.item.too_long',
          );
        }
      }

      changed[at] = changed[at].copyWith(
        text: edit.text,
        kind: edit.kind,
        responsibleName: edit.responsibleName,
        dueOn: edit.dueOn,
        clearDue: edit.clearDue,
        state: edit.state,
        // Release 2 Phase Q. §4's description and topic, §5's priority,
        // and the review status.
        detail: edit.detail,
        topic: edit.topic,
        priority: edit.priority,
        review: edit.review,
        // **Not for a review on its own.** Confirming that a model got
        // something right is not a person having written it, and
        // `is_edited` is what a reader uses to tell those apart — which
        // is the whole of §11. The server draws the same line.
        isEdited: changed[at].isEdited ||
            edit.text != null ||
            edit.detail != null ||
            edit.topic != null ||
            edit.responsibleName != null,
      );
    }

    found = found.copyWith(items: changed, counts: _countsOf(changed));
    _minutes[entry.key] = found;
    asked.add('editMinutes:$minutesId');
    return found;
  }

  @override
  Future<Approval> approve(String minutesId) async {
    await _wait();

    final entry = _minutesEntry(minutesId);
    final found = entry.value;

    if (found.isApproved) {
      // The same approval, not a second one. The note it made is the
      // answer, which is what makes a retry safe.
      return Approval(
        minutes: found,
        noteId: found.noteId ?? '',
        wasAlreadyApproved: true,
      );
    }

    final approved = found.copyWith(
      state: 'approved',
      approvedAt: now(),
      noteId: 'n${entry.key}',
    );
    _minutes[entry.key] = approved;
    _find(entry.key).minutesState = 'approved';
    asked.add('approve:$minutesId');

    return Approval(
      minutes: approved,
      noteId: approved.noteId!,
      wasAlreadyApproved: false,
    );
  }

  @override
  Future<String> export(
    String recordingId, {
    ExportFormat format = ExportFormat.markdown,
    bool withTranscript = false,
  }) async {
    await _wait();
    final held = _find(recordingId);
    final found = _minutes[recordingId];
    asked.add('export:$recordingId:${format.wire}');

    // Deliberately **not** the server's renderer reimplemented: this is a
    // stand-in document so a reviewer can see the share sheet work, and a
    // second renderer here would be a second document to keep in step.
    // `docs/MEETINGS.md` section 16 is the real one.
    final lines = <String>[
      '# ${held.title}',
      '',
      '${strings.meetHeld}: ${held.startedAt}',
      '',
      if (found == null)
        strings.meetNothingDrafted
      else ...[
        if (found.body.trim().isNotEmpty) ...[found.body, ''],
        for (final kind in ItemKind.readingOrder)
          if (found.ofKind(kind).isNotEmpty) ...[
            '## ${kind.heading(strings)}',
            '',
            for (final item in found.ofKind(kind))
              '- ${item.text} [${item.source.startMs}]',
            '',
          ],
      ],
      if (withTranscript) ...[
        '## ${strings.meetTranscript}',
        '',
        for (final one in _segments[recordingId] ?? const <TranscriptSegment>[])
          '[${one.startMs}] ${one.text}',
      ],
    ];

    return '${lines.join('\n').trimRight()}\n';
  }

  // --- building what it hands back ----------------------------------------

  /// The one status to show, derived the way the **server** derives it.
  ///
  /// Release 2 Phase N. This is a second copy of `meetings/status.py`'s
  /// `of()`, and it is deliberate rather than an oversight: an API build
  /// reads `status` off the payload and never computes it, so this exists
  /// only so that a build with **no backend** shows the same thing. A
  /// mock that left it at the default would draw every seeded meeting as
  /// `completed`, including the ones seeded mid-upload — and every screen
  /// would then be reviewed against a state that cannot happen.
  ///
  /// The cost is the one this project always pays for a mock that
  /// reproduces a server rule, and it is paid the same way:
  /// `tests/test_api_recordings.py` reads **both sides** and fails if the
  /// two disagree about any combination. A mock quietly disagreeing with
  /// the server is worse than no mock.
  ///
  /// The clause order is the server's — worst news first.
  MeetingStatus _statusOf(HeldRecording held) {
    if (held.deletedAt != null) return MeetingStatus.deleted;
    if (held.archivedAt != null) return MeetingStatus.archived;

    if (held.capturePhase == CapturePhase.recording) {
      return MeetingStatus.recording;
    }
    if (held.capturePhase == CapturePhase.draft && !held.stored) {
      return MeetingStatus.draft;
    }

    // Phase O: only a real ticket means uploading. A meeting with no
    // audio is not waiting for any — see `UploadState.NONE`.
    if (held.ticketed && !held.stored) return MeetingStatus.uploading;

    if (held.transcriptionState.isWorking) return MeetingStatus.processing;
    if (held.transcriptionState == TranscriptionState.failed) {
      return MeetingStatus.failed;
    }

    // `unsupported` is **not** a failure: ninety minutes of a microphone
    // in a bag is a complete meeting that holds no speech.
    return MeetingStatus.completed;
  }

  Recording _recordingOf(HeldRecording held) {
    final rows = _segments[held.id];
    final drafted = _minutes[held.id];

    return Recording(
      id: held.id,
      title: held.title,
      source: held.source,
      startedAt: held.startedAt,
      durationMs: held.durationMs,
      languageHint: held.languageHint,
      consentAcknowledgedAt: held.consentAcknowledgedAt,
      transcriptionState: held.transcriptionState,
      // --- Release 2 Phase N -------------------------------------------
      description: held.description,
      endedAt: held.endedAt,
      archivedAt: held.archivedAt,
      capturePhase: held.capturePhase,
      status: _statusOf(held),
      hasAudio: held.stored,
      // Release 2 Phase O. `none` and not `ticketed` for a row with no
      // audio: a seeded meeting has never asked for a ticket, and the
      // server's default says so since that phase.
      uploadState: held.stored
          ? AudioUploadState.stored
          : AudioUploadState.none,
      contentType: held.stored ? 'audio/mp4' : '',
      byteSize: held.stored ? 18204416 : 0,
      transcript: rows == null
          ? null
          : TranscriptSummary(
              id: 't${held.id}',
              language: held.languageHint == LanguageHint.english ? 'en' : 'sw',
              provider: held.transcriptProvider,
              segmentCount: rows.length,
              characterCount: rows.fold(0, (sum, one) => sum + one.text.length),
              wasEdited: rows.any((one) => one.isEdited),
              hasSpeakerLabels: rows.any((one) => one.speakerLabel.isNotEmpty),
              sendsFileOffsite: held.transcriptSendsOffsite,
            ),
      minutes: drafted == null
          ? null
          : MinutesSummary(
              id: drafted.id,
              state: drafted.state,
              provider: drafted.provider,
              language: drafted.language,
              total: drafted.counts.total,
              openActions: drafted.counts.openActions,
              generatedAt: drafted.generatedAt,
              approvedAt: drafted.approvedAt,
              noteId: drafted.noteId,
            ),
      createdAt: held.startedAt,
      updatedAt: held.startedAt,
      deletedAt: held.deletedAt,
    );
  }

  List<TranscriptSegment> _transcriptOf(HeldRecording held) {
    final said = held.said ?? _defaultSaid;

    return [
      for (var index = 0; index < said.length; index++)
        TranscriptSegment(
          index: index,
          startMs: said[index].$1,
          endMs: said[index].$2,
          durationMs: said[index].$2 - said[index].$1,
          text: said[index].$3,
          speakerLabel: said[index].$4,
        ),
    ];
  }

  /// A meeting with one of each kind in it, plus ordinary talk.
  static const List<(int, int, String, String)> _defaultSaid = [
    (0, 4000, 'Habari za asubuhi, tuanze kikao.', ''),
    (4000, 9000, 'So we agreed to use the Ubungo supplier.', ''),
    (9000, 14000, 'Action for Juma to send the quotation.', ''),
    (14000, 19000, 'The problem is the permit may not arrive in time.', ''),
    (19000, 23000, 'Asanteni sana, tuonane wiki ijayo.', ''),
  ];

  /// The extractive drafter, played — cues in both languages, and every
  /// item citing the segment it **is**.
  ///
  /// A short list rather than `meetings/cues.py` transcribed: this exists
  /// so a reviewer sees items with citations on a screen, and the server's
  /// list is the authority. `test/meetings/architecture_test.dart` is what
  /// stops a screen growing its own.
  Minutes? _draftFrom(String recordingId, List<TranscriptSegment> rows) {
    const decisions = ['we agreed', 'we decided', 'tumeamua', 'tumekubaliana'];
    const actions = ['action for', 'will send', 'nitafuatilia', 'atatuma'];
    const risks = ['the problem is', 'the risk is', 'tatizo ni', 'changamoto ni'];

    final items = <MinutesItem>[];
    var nextId = 1;

    for (final row in rows) {
      final said = row.text.toLowerCase();
      // Action before decision, which is the server's precedence: an
      // action with nobody assigned is the thing that gets forgotten.
      final kind = actions.any(said.contains)
          ? ItemKind.action
          : decisions.any(said.contains)
          ? ItemKind.decision
          : risks.any(said.contains)
          ? ItemKind.risk
          : null;
      if (kind == null) continue;

      items.add(
        MinutesItem(
          id: 'i${recordingId}_${nextId++}',
          kind: kind,
          text: row.text,
          responsibleName: kind == ItemKind.action ? _nameIn(row.text) : '',
          source: ItemSource(
            segmentIndex: row.index,
            startMs: row.startMs,
            endMs: row.endMs,
            speakerLabel: row.speakerLabel,
            text: row.text,
          ),
        ),
      );
    }

    if (items.isEmpty) return null;

    items.sort(
      (a, b) => ItemKind.readingOrder
          .indexOf(a.kind)
          .compareTo(ItemKind.readingOrder.indexOf(b.kind)),
    );

    return Minutes(
      id: 'm$recordingId',
      recordingId: recordingId,
      state: 'draft',
      // Empty, like the server's: only somebody who was there can say
      // what the meeting was about.
      body: '',
      counts: _countsOf(items),
      items: items,
      provider: 'local',
      model: 'extractive',
      language: 'sw',
      generatedAt: now(),
    );
  }

  static String _nameIn(String text) {
    const markers = ['action for', 'assigned to', 'jukumu la', 'hatua ya'];
    final said = text.toLowerCase();

    for (final marker in markers) {
      final at = said.indexOf(marker);
      if (at < 0) continue;
      final after = text.substring(at + marker.length).trim().split(' ');
      final named = after
          .take(2)
          .map((word) => word.replaceAll(RegExp(r'[,.;:!?]'), ''))
          .where((word) => word.isNotEmpty && word[0] == word[0].toUpperCase())
          .toList();
      if (named.isNotEmpty) return named.join(' ');
    }
    return '';
  }

  /// The server's figures, computed the server's way.
  ///
  /// A mock quietly disagreeing with the server is worse than no mock,
  /// because every screen is then reviewed against behaviour that does
  /// not ship — and `tests/test_api_minutes.py` reads both sides of this
  /// one.
  static MinutesCounts _countsOf(List<MinutesItem> items) => MinutesCounts(
    topic: items.where((one) => one.kind == ItemKind.topic).length,
    point: items.where((one) => one.kind == ItemKind.point).length,
    decision: items.where((one) => one.kind == ItemKind.decision).length,
    action: items.where((one) => one.kind == ItemKind.action).length,
    risk: items.where((one) => one.kind == ItemKind.risk).length,
    total: items.length,
    openActions: items
        .where((one) => one.kind == ItemKind.action && one.state == ItemState.open)
        .length,
    // Release 2 Phase Q. How much of this draft nobody has checked —
    // §11's figure.
    unreviewed: items.where((one) => one.needsReview).length,
  );

  // --- the small shared pieces --------------------------------------------

  HeldRecording _find(String id) {
    for (final one in _held) {
      if (one.id == id) return one;
    }
    throw MeetingsUnavailable(
      strings.meetRecordingMissing,
      code: 'meetings.recording.unknown',
    );
  }

  MapEntry<String, Minutes> _minutesEntry(String minutesId) {
    for (final entry in _minutes.entries) {
      if (entry.value.id == minutesId) return entry;
    }
    throw MeetingsUnavailable(
      strings.meetMinutesMissing,
      code: 'meetings.minutes.unknown',
    );
  }

  String _defaultTitle(DateTime began) {
    // The server's shape exactly — an identifier, the same in both
    // languages, because a localised name would be a word written by the
    // server. Held to it by `tests/test_api_recordings.py`.
    final day =
        '${began.year.toString().padLeft(4, '0')}-'
        '${began.month.toString().padLeft(2, '0')}-'
        '${began.day.toString().padLeft(2, '0')}';
    final clock =
        '${began.hour.toString().padLeft(2, '0')}:'
        '${began.minute.toString().padLeft(2, '0')}';
    return 'Meeting $day $clock';
  }

  /// How many bytes of audio this recorder is holding, for the account's
  /// own meter (Stage 27, risk R63).
  ///
  /// The server has counted recordings against the allowance since Stage
  /// 14 and the app's mock meter counted only documents, so a reviewer
  /// could upload meetings all day and watch the meter not move — the
  /// behaviour that stage built, unreviewable.
  ///
  /// The per-recording figure is the same 18 MB the payload reports for a
  /// stored recording, which is roughly ninety minutes at the recorder's
  /// own bitrate.
  int bytesHeld() => _held
      .where((held) => held.deletedAt == null && held.stored)
      .fold(0, (sum, _) => sum + storedBytesEach);

  /// What one stored recording weighs in this mock.
  static const int storedBytesEach = 18204416;

  Future<void> _wait() =>
      delay == Duration.zero ? Future.value() : Future.delayed(delay);

  void _failIfAsked() {
    if (scenario == MockMeetingsScenario.loadingFails) {
      throw MeetingsUnavailable(strings.meetLoadFailed);
    }
  }

  List<HeldRecording> _seeded() {
    final today = now();

    return [
      HeldRecording(
        id: '1',
        title: 'Bridge project kick-off',
        startedAt: today.subtract(const Duration(days: 1, hours: 3)),
        durationMs: 47 * 60 * 1000,
        languageHint: LanguageHint.mixed,
        transcriptionState: TranscriptionState.none,
      ),
      HeldRecording(
        id: '2',
        title: 'NSSF registration call',
        startedAt: today.subtract(const Duration(days: 6)),
        durationMs: 18 * 60 * 1000,
        languageHint: LanguageHint.swahili,
        transcriptionState: TranscriptionState.none,
      ),
      HeldRecording(
        id: '3',
        title: 'Supplier review',
        startedAt: today.subtract(const Duration(days: 14)),
        durationMs: 62 * 60 * 1000,
        languageHint: LanguageHint.english,
        source: RecordingSource.upload,
        transcriptionState: TranscriptionState.none,
      ),
    ];
  }
}

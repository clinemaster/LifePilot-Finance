import 'dart:typed_data';

import '../../../core/speech/domain/live_transcript.dart';

import 'language_hint.dart';
import 'minutes.dart';
import 'live.dart';
import 'recording.dart';
import 'transcript.dart';

/// The refusal codes a screen does something **different** about.
///
/// Every other refusal in this product needs one thing from a client:
/// show the sentence. These four need a different *screen*, and naming
/// them here is what keeps the switch statements from spelling strings.
///
/// They are the server's own codes, sent beside the sentence by
/// `backend/api/errors.py`, and `tests/test_api_recordings.py` reads this
/// list against `src/lifepilot/refusals.py` so a renamed code cannot go
/// unnoticed on this side.
abstract final class MeetingCode {




  /// That voice is not in this transcript.
  static const String speakerUnknown = 'meetings.speaker.unknown';

  /// This line has been corrected as many times as it may be.
  static const String historyFull = 'meetings.transcript.segment.history_full';

  const MeetingCode._();

  /// Still being transcribed. Keep polling.
  static const String transcriptionPending = 'meetings.transcription.pending';

  /// There is no speech in the recording. Stop, and offer nothing — asking
  /// again would spend somebody's allowance on the same answer.
  static const String nothingSpoken = 'meetings.transcription.nothing';

  /// Still being drafted. Keep polling.
  static const String minutesPending = 'meetings.minutes.pending';

  /// Nothing in the recording reads as a decision or an action.
  static const String nothingToDraft = 'meetings.minutes.nothing';

  /// Minutes were asked for before a transcription. Offer that instead.
  static const String noTranscript = 'meetings.minutes.no_transcript';

  /// The day's allowance is spent. A sentence with a number in it, and
  /// nothing to do but wait — so the screen shows it and hides the button
  /// rather than leaving one that cannot work.
  static const String transcriptionLimit = 'meetings.transcription.limit';
  static const String minutesLimit = 'meetings.minutes.limit';

  /// This meeting already has a transcript.
  ///
  /// Not a failure of the recording, and the one a client that retried
  /// after a timeout will meet — so the recorder treats it as *stored*
  /// rather than as something to report.
  static const String transcriptExists = 'meetings.transcript.exists';

  /// Nothing was recognised, so there is nothing to keep. The recording
  /// stands.
  static const String transcriptNothing = 'meetings.transcript.nothing';

  // The live-session codes lived here — unavailable, limit, closed,
  // nothing, unknown. All five went with the endpoints that raised them
  // when recognition moved on-device: there is no session to be refused,
  // closed or out of allowance. `tests/test_api_recordings.py` holds this
  // list equal to `refusals.py`, which is what caught them still being
  // declared after the server had dropped them.

  /// Whether a client should keep asking after seeing [code].
  static bool meansWaiting(String code) =>
      code == transcriptionPending || code == minutesPending;

  /// Whether asking again could ever produce a different answer.
  static bool meansNever(String code) =>
      code == nothingSpoken || code == nothingToDraft;

  /// Whether the transcript is already where the caller wanted it.
  ///
  /// `exists` is a success from the caller's point of view: a retry after
  /// a timeout meets it, and reporting a failure over a stored transcript
  /// would be the app arguing with the server about something that went
  /// right.
  static bool meansAlreadyStored(String code) => code == transcriptExists;

  /// Whether the answer is *you have had enough for today*.
  static bool meansOutOfAllowance(String code) =>
      code == transcriptionLimit || code == minutesLimit;
}

/// The server could not answer, and this is what to say about it.
///
/// Carries a sentence the server already wrote in the reader's language —
/// the same shape every other repository in this app uses, because *a rule
/// is enforced once and worded twice* and the second wording is the
/// server's job.
class MeetingsUnavailable implements Exception {
  const MeetingsUnavailable(this.message, {this.code = ''});

  final String message;

  /// The refusal code, where there was one. Screens switch on this for the
  /// handful of cases that need a different *action* rather than a
  /// different sentence — a transcript that is not ready offers waiting,
  /// one that never will offers nothing.
  final String code;

  @override
  String toString() => 'MeetingsUnavailable($code): $message';
}

/// What to send the bytes to.
///
/// The middle step of the ticket (decision D18): the row exists, the store
/// is expecting bytes at [uploadUrl], and nothing has been uploaded yet.
class AudioTicket {
  const AudioTicket({
    required this.recordingId,
    required this.uploadUrl,
    required this.contentType,
    required this.maxBytes,
  });

  final String recordingId;
  final String uploadUrl;
  final String contentType;

  /// The ceiling the store declared. Shown when something is refused, so
  /// the sentence has a number in it.
  final int maxBytes;
}

/// Everything the app can ask about meetings.
///
/// Two implementations, as every feature here has: `ApiMeetingsRepository`
/// translates, and `MockMeetingsRepository` plays the server **including
/// its refusals** so the module is reviewable without a backend. Both move
/// together, and `tests/test_api_recordings.py` reads the Dart to keep the
/// mock's limits honest.
abstract class MeetingsRepository {
  /// The account's recordings, newest meeting first.
  Future<RecordingPage> recordings({
    int limit,
    int offset,
    String search,
    TranscriptionState? state,
    // Release 2 Phase P, §3. The filters the sheet offers.
    //
    // [status] is the **derived** status a row shows, which is what
    // somebody filtering a list means; [state] is the narrower question
    // about transcription alone and is kept for the callers that ask it.
    //
    // The two dates are whole days against `started_at` — when the
    // meeting happened, not when its row was written — and both bounds
    // are inclusive.
    MeetingStatus? status,
    DateTime? startedAfter,
    DateTime? startedBefore,
  });

  /// What the account's meetings add up to.
  ///
  /// Release 2 Phase P, §3. Unfiltered on purpose: a total that moved
  /// when somebody typed in the search box would not be a total.
  Future<MeetingStats> stats();

  Future<Recording> recording(String id);

  /// Register a recording. **Does not start one** — there is no endpoint
  /// that opens a microphone, and capture begins from a tap on the phone.
  ///
  /// [consentAcknowledged] must be true or the server refuses: no
  /// recording exists without somebody having confirmed that everyone in
  /// the room was told. The *time* is stamped by the server, because
  /// evidence written by the party being evidenced is not evidence.
  Future<Recording> register({
    required bool consentAcknowledged,
    String title,
    required int durationMs,
    required LanguageHint languageHint,
    RecordingSource source,
    DateTime? startedAt,
    // Release 2 Phase N. Optional, and sent only when it is not blank —
    // a client from before this phase sends nothing and the server reads
    // that as *nobody was asked*.
    String description,
  });

  Future<Recording> rename(String id, {String? title, LanguageHint? hint});

  /// Change what this phase added, and nothing the owner cannot change.
  ///
  /// Release 2 Phase N. Separate from [rename] rather than widening it,
  /// because that method is *what a meeting is called* and this is *what
  /// it was and where it is filed* — and a method with seven optional
  /// parameters is one where a caller eventually passes the wrong null.
  ///
  /// Every parameter is optional and `null` means **leave it**. Clearing
  /// a value that may legitimately be empty needs its own flag, which is
  /// why [clearEndedAt] exists: *nobody said when it ended* and *do not
  /// touch the end time* are different requests.
  Future<Recording> describe(
    String id, {
    String? description,
    DateTime? endedAt,
    bool clearEndedAt,
    CapturePhase? capturePhase,
    bool? archived,
    // Release 2 Phase O. A live meeting's length is not known when its
    // row is registered, so this is the only moment it can be written —
    // a device recording declares its length at ticket time instead.
    int? durationMs,
  });

  // --- the transcript, §5 ------------------------------------------------

  /// Store a transcript the **device** produced.
  ///
  /// The only way a transcript reaches the server from a live meeting
  /// since recognition moved on-device. It replaced a provider session —
  /// mint a key, open a socket, hand back the provider's own tokens —
  /// and the shape changed with it: these are settled sentences this app
  /// recognised itself, not a vendor's wire format the server takes
  /// apart again.
  ///
  /// Times are **milliseconds**, which is the unit every other boundary
  /// in this product uses.
  ///
  /// Throws [MeetingsUnavailable] with `MeetingCode.transcriptExists`
  /// where one is already stored — which a client that retried after a
  /// timeout will meet, and which is not a failure of the recording.
  Future<Recording> storeDeviceTranscript(
    String recordingId, {
    required List<TranscriptLine> lines,
    required String language,
  });

  // --- speakers, §7 -------------------------------------------------------

  /// Every voice this transcript tells apart, and its name where there is
  /// one.
  Future<List<SpeakerVoice>> speakers(String recordingId);

  /// Put a name to a voice, or clear it with an empty [name].
  ///
  /// Scoped to one meeting by the server, deliberately — see
  /// `SpeakerVoice`.
  Future<SpeakerVoice> nameSpeaker(
    String recordingId, {
    required String label,
    required String name,
  });

  // --- what a sentence used to say, §6 -------------------------------------

  /// Every version of one line, oldest first.
  Future<SegmentHistory> segmentHistory(String transcriptId, int index);

  Future<void> delete(String id);

  /// Ask for somewhere to put the audio.
  ///
  /// [durationMs] is required and is checked **here**, before any bytes
  /// move: ninety minutes is the ceiling and refusing after 150 MB has
  /// crossed a mobile connection is refusing at the one moment it is
  /// expensive.
  Future<AudioTicket> ticketFor(
    String id, {
    required String contentType,
    required int byteSize,
    required int durationMs,
  });

  /// Send the bytes to a ticket's URL.
  Future<void> upload(AudioTicket ticket, Uint8List bytes);

  /// Tell the server the bytes arrived. The figures become the store's.
  Future<Recording> confirm(String id);

  /// A signed, expiring URL for the audio.
  Future<String> audioUrl(String id);

  /// Ask for a transcription. Explicit, and the only thing that starts
  /// one.
  Future<Recording> transcribe(String id);

  /// One page of the transcript.
  ///
  /// Throws [MeetingsUnavailable] with a code when there is none, because
  /// *wait*, *nothing was said* and *it failed* are three different
  /// answers and a client told the wrong one does the wrong thing.
  /// One page of the transcript, optionally narrowed to lines holding
  /// [search].
  ///
  /// Release 2 Phase P, §8. **The server does the matching**, because a
  /// segment is encrypted at rest and a client that could search it would
  /// be a client holding a field key. The hits keep their own `index`, so
  /// a line found by searching is corrected exactly where it was found.
  Future<TranscriptPage> transcript(
    String id, {
    int limit,
    int offset,
    String search,
  });

  /// Correct one segment. Text only: the times are the audio's.
  Future<TranscriptSegment> editSegment(
    String transcriptId,
    int index,
    String text,
  );

  /// Ask for minutes. Explicit, and the only thing that drafts them.
  Future<Minutes?> draftMinutes(String recordingId);

  /// The minutes for a recording, or a coded refusal saying why not.
  Future<Minutes> minutes(String recordingId);

  /// Correct the body, the items, or both.
  Future<Minutes> editMinutes(
    String minutesId, {
    String? body,
    List<ItemEdit> items,
  });

  /// Sign them off. Writes a note, and is idempotent — a second call
  /// returns the same note rather than a second copy of somebody's
  /// minutes in their Notepad.
  Future<Approval> approve(String minutesId);

  /// The whole record as a document.
  ///
  /// Returns the text rather than writing a file: what to do with it is
  /// the platform's business and a repository has no business touching a
  /// filesystem.
  Future<String> export(
    String recordingId, {
    ExportFormat format,
    bool withTranscript,
  });
}

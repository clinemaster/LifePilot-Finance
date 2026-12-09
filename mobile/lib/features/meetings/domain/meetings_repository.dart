import 'dart:typed_data';

import 'language_hint.dart';
import 'minutes.dart';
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

  /// Whether a client should keep asking after seeing [code].
  static bool meansWaiting(String code) =>
      code == transcriptionPending || code == minutesPending;

  /// Whether asking again could ever produce a different answer.
  static bool meansNever(String code) =>
      code == nothingSpoken || code == nothingToDraft;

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
  });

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
  });

  Future<Recording> rename(String id, {String? title, LanguageHint? hint});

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
  Future<TranscriptPage> transcript(String id, {int limit, int offset});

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

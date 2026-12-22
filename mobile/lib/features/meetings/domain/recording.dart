import '../../../core/l10n/strings.dart';
import 'language_hint.dart';

/// Where the audio came from.
///
/// Worth showing because the two have different trust: a file the phone
/// captured has a duration this product measured, and an uploaded one has a
/// duration somebody's software claimed. It is also what answers *"was this
/// meeting recorded here, or sent to me?"*
enum RecordingSource {
  device,
  upload;

  static RecordingSource fromName(String? value) =>
      value == 'upload' ? RecordingSource.upload : RecordingSource.device;

  String get wire => name;

  String label(AppStrings strings) => switch (this) {
    RecordingSource.device => strings.meetRecordedHere,
    RecordingSource.upload => strings.meetUploaded,
  };
}

/// Where the audio is between being promised and being there.
///
/// The same three the wallet's files use, and deliberately the same words:
/// the two-step ticket is one mechanism and a reader should not have to
/// learn it twice.
enum AudioUploadState {
  /// Nothing has been asked for.
  ///
  /// Release 2 Phase O. The state of a recording between consent and its
  /// first byte, and the **final** state of a live meeting whose audio
  /// was not kept — which is what made this necessary: `ticketed` was
  /// the default and therefore meant both *waiting for bytes* and
  /// *nothing was ever asked for*, so a finished live meeting told its
  /// owner it was uploading, permanently.
  none,

  ticketed,
  stored,
  orphaned;

  static AudioUploadState fromName(String? value) => switch (value) {
    'stored' => AudioUploadState.stored,
    'orphaned' => AudioUploadState.orphaned,
    'ticketed' => AudioUploadState.ticketed,
    // Anything else, including a server older than Phase O that sends
    // nothing, reads as `none` — which is what an unticketed row is.
    _ => AudioUploadState.none,
  };

  String get wire => name;
}

/// What the device last told the server it was doing.
///
/// Release 2 Phase N. The server cannot tell a meeting somebody is talking
/// into right now from one registered and abandoned — both have consent,
/// no bytes and no ticket — so the client says, and this is what it says.
///
/// `captured` is what every recording made before this existed was, which
/// is why it is the fallback: a reading that guessed `draft` would turn
/// every old meeting into one somebody never finished.
///
/// **Not `CaptureState`**, which already exists in
/// `presentation/providers/recorder.dart` and is a different thing: that
/// one is the recorder screen's own state machine — idle, asking for
/// consent, paused, saving — and lives for as long as a screen does. This
/// is a column on a row, and it is the three values the server stores.
/// Two types with one name in one feature is how somebody eventually
/// reads the wrong docstring.
enum CapturePhase {
  /// Registered and consented, nothing captured.
  draft,

  /// Being talked into now.
  recording,

  /// Capture finished. Says nothing about whether the bytes arrived.
  captured;

  static CapturePhase fromName(String? value) => switch (value) {
    'draft' => CapturePhase.draft,
    'recording' => CapturePhase.recording,
    _ => CapturePhase.captured,
  };

  String get wire => name;
}

/// The one state a meeting should be shown as.
///
/// Release 2 Phase N, and **the server derives this** — `meetings/status.py`
/// reads the three state columns plus the two timestamps and answers one of
/// these. The app does not compute it, which is Rule 1 applied to something
/// that is not a figure: a second derivation here could disagree with the
/// one that ships, and the one on screen would be the wrong one.
///
/// Read from `status` on the payload. The three state fields are still
/// there and still useful — each answers a narrower question — but a list
/// row shows this.
enum MeetingStatus {
  /// Registered, nothing captured. Resumable.
  draft,

  /// Being recorded now.
  recording,

  /// Bytes promised and not yet there.
  uploading,

  /// Something is listening to it.
  processing,

  /// Capture done, bytes there, nothing pending.
  completed,

  /// The upload was lost, or transcribing failed.
  failed,

  /// Filed away by the owner.
  archived,

  /// In the bin, awaiting the retention sweep.
  deleted;

  static MeetingStatus fromName(String? value) => switch (value) {
    'draft' => MeetingStatus.draft,
    'recording' => MeetingStatus.recording,
    'uploading' => MeetingStatus.uploading,
    'processing' => MeetingStatus.processing,
    'failed' => MeetingStatus.failed,
    'archived' => MeetingStatus.archived,
    'deleted' => MeetingStatus.deleted,
    _ => MeetingStatus.completed,
  };

  String get wire => name;

  /// Whether this meeting is in the middle of something.
  ///
  /// What a list uses to decide whether to keep asking, and deliberately
  /// **not** `recording`: a meeting being talked into is not waiting on
  /// this server for anything.
  bool get isBusy =>
      this == MeetingStatus.uploading || this == MeetingStatus.processing;

  String label(AppStrings strings) => switch (this) {
    MeetingStatus.draft => strings.meetStatusDraft,
    MeetingStatus.recording => strings.meetStatusRecording,
    MeetingStatus.uploading => strings.meetStatusUploading,
    MeetingStatus.processing => strings.meetStatusProcessing,
    MeetingStatus.completed => strings.meetStatusCompleted,
    MeetingStatus.failed => strings.meetStatusFailed,
    MeetingStatus.archived => strings.meetStatusArchived,
    MeetingStatus.deleted => strings.meetStatusDeleted,
  };
}

/// Whether anything has listened to this recording yet.
///
/// Six, and the two at the end are the pair a client has to tell apart:
/// `failed` means asking again may work, `unsupported` means it will not.
/// A screen that offered *Try again* for both would be lying about one of
/// them.
enum TranscriptionState {
  /// Nobody has asked. The ordinary state of most recordings, and not a
  /// gap waiting to be filled — transcription is explicit because it
  /// costs money.
  none,
  queued,
  running,
  done,
  failed,

  /// Nothing to transcribe: silence, music, ninety minutes of a microphone
  /// in a bag.
  unsupported;

  static TranscriptionState fromName(String? value) => switch (value) {
    'queued' => TranscriptionState.queued,
    'running' => TranscriptionState.running,
    'done' => TranscriptionState.done,
    'failed' => TranscriptionState.failed,
    'unsupported' => TranscriptionState.unsupported,
    _ => TranscriptionState.none,
  };

  String get wire => name;

  /// Whether a client should keep asking.
  bool get isWorking =>
      this == TranscriptionState.queued || this == TranscriptionState.running;

  /// Whether asking again could produce a different answer.
  ///
  /// `unsupported` is deliberately **not** here: the audio holds no
  /// speech, and offering to try again would spend somebody's allowance
  /// on the same answer.
  bool get mayBeRetried =>
      this == TranscriptionState.none || this == TranscriptionState.failed;

  String label(AppStrings strings) => switch (this) {
    TranscriptionState.none => strings.meetNotTranscribed,
    TranscriptionState.queued => strings.meetTranscribeWaiting,
    TranscriptionState.running => strings.meetTranscribeRunning,
    TranscriptionState.done => strings.meetTranscribed,
    TranscriptionState.failed => strings.meetTranscribeFailed,
    TranscriptionState.unsupported => strings.meetNothingSpoken,
  };
}

/// What a list row needs to know about a transcript. Not the words.
class TranscriptSummary {
  const TranscriptSummary({
    required this.id,
    this.language = '',
    this.provider = '',
    this.hasSpeakerLabels = false,
    this.wasTruncated = false,
    this.segmentCount = 0,
    this.characterCount = 0,
    this.confidence,
    this.wasEdited = false,
    this.editedAt,
    this.sendsFileOffsite = false,
  });

  final String id;

  /// What the provider **found**, which may differ from the recording's
  /// hint. That is information rather than an error: the hint was a guess
  /// and the audio is the evidence.
  final String language;

  final String provider;
  final bool hasSpeakerLabels;

  /// A ceiling was reached and the end is missing. Shown, because a reader
  /// is entitled to know the transcript stops early.
  final bool wasTruncated;

  final int segmentCount;
  final int characterCount;
  final double? confidence;

  /// Whether a person has corrected a segment. Shown for the same reason
  /// an item's own flag is: a reader deciding whether to trust a sentence
  /// should know whether a human or a model wrote it.
  final bool wasEdited;
  final DateTime? editedAt;

  /// Whether the audio **left this server** to produce this transcript.
  ///
  /// Release 2 Phase N. The server reads it from the provider seam and
  /// puts it on the payload, so a reader does not have to look a provider
  /// name up in a table to answer *was my meeting sent somewhere*.
  ///
  /// False for every transcript made before Phase M, which is the honest
  /// reading: they all came from an engine running on that machine.
  final bool sendsFileOffsite;
}

/// What a list row needs to know about a set of minutes.
///
/// Counts and state, never the items — a page of recordings must not carry
/// forty items and their citations per row. The review screen asks for the
/// whole thing when somebody opens it.
class MinutesSummary {
  const MinutesSummary({
    required this.id,
    required this.state,
    this.provider = '',
    this.language = '',
    this.total = 0,
    this.openActions = 0,
    this.generatedAt,
    this.approvedAt,
    this.noteId,
  });

  final String id;

  /// `draft` or `approved`.
  final String state;

  final String provider;
  final String language;

  /// The server's counts. Nothing here folds over items to get them.
  final int total;
  final int openActions;

  final DateTime? generatedAt;
  final DateTime? approvedAt;

  /// The note approval made, if it made one.
  final String? noteId;

  bool get isApproved => state == 'approved';

  bool get hasNote => noteId != null && noteId!.isNotEmpty;
}

/// One meeting.
///
/// Every figure here is the server's, including [durationMs] — the app
/// formats it and never works it out from two timestamps. The one clock the
/// app owns is the one ticking while capture is live, which is the device's
/// own business and belongs to `RecorderController`.
class Recording {
  const Recording({
    required this.id,
    required this.title,
    required this.source,
    required this.startedAt,
    required this.durationMs,
    required this.languageHint,
    required this.consentAcknowledgedAt,
    required this.transcriptionState,
    this.description = '',
    this.endedAt,
    this.archivedAt,
    this.capturePhase = CapturePhase.captured,
    this.status = MeetingStatus.completed,
    this.hasAudio = false,
    this.uploadState = AudioUploadState.ticketed,
    this.contentType = '',
    this.byteSize = 0,
    this.checksum = '',
    this.transcript,
    this.minutes,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String title;
  final RecordingSource source;

  /// When the meeting began, which is not when the row was created: a
  /// recording may be registered after the fact.
  final DateTime startedAt;

  final int durationMs;
  final LanguageHint languageHint;

  /// When the person recording confirmed everyone had been told.
  ///
  /// On the payload because it is the owner's own evidence about their own
  /// recording — and a column that exists to be shown is one a client can
  /// read. Never editable.
  final DateTime consentAcknowledgedAt;

  final TranscriptionState transcriptionState;

  // --- Release 2 Phase N ---------------------------------------------

  /// What the meeting was for, in the owner's own words. Blank is
  /// ordinary: somebody taps record in a meeting that has already
  /// started and writes nothing.
  final String description;

  /// When the meeting finished, where somebody said.
  ///
  /// **Not** `startedAt + durationMs`. The audio's length is not the
  /// meeting's — somebody stops recording before the room empties, and
  /// sometimes starts after it filled — and the server keeps the two as
  /// separate facts for that reason. Null where nobody said.
  final DateTime? endedAt;

  /// When the owner filed this away. Null for a meeting in the list.
  final DateTime? archivedAt;

  /// What the device last told the server it was doing.
  final CapturePhase capturePhase;

  /// The one state to show, **derived by the server**.
  ///
  /// See `MeetingStatus`: the app does not compute this, because a second
  /// derivation could disagree with the one that ships.
  final MeetingStatus status;

  final bool hasAudio;
  final AudioUploadState uploadState;
  final String contentType;
  final int byteSize;
  final String checksum;

  final TranscriptSummary? transcript;

  /// Set once minutes exist for this meeting, so a list row can say
  /// whether they are signed off without a request per row.
  final MinutesSummary? minutes;

  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;

  bool get isArchived => archivedAt != null;

  bool get isStored => uploadState == AudioUploadState.stored && hasAudio;

  /// Whether this meeting was transcribed as it happened.
  ///
  /// Read from the transcript's provider rather than from a flag of its
  /// own, because that is the fact — a live transcript and an uploaded
  /// one differ by which engine produced them and by nothing else on this
  /// row. `sendsFileOffsite` on the summary is what a reader needs beside
  /// it, and both come from the server.
  bool get hasRemoteTranscript => transcript?.sendsFileOffsite ?? false;

  bool get hasTranscript => transcript != null;

  bool get hasMinutes => minutes != null;

  bool get minutesApproved => minutes?.isApproved ?? false;

  /// Whether minutes may be asked for.
  ///
  /// There has to be a transcript, because that is what they are drawn
  /// from — the server refuses otherwise with a sentence saying so, and a
  /// button that earned that refusal would be a button that should have
  /// been a different button.
  bool get mayBeDrafted => hasTranscript && !hasMinutes;

  /// Whether transcription may be asked for.
  ///
  /// Both halves: there has to be audio, and the state has to be one that
  /// asking again could change. A button that was enabled without the
  /// first would spend a tap on a 409.
  bool get mayBeTranscribed => isStored && transcriptionState.mayBeRetried;

  Recording copyWith({
    String? title,
    String? description,
    LanguageHint? languageHint,
    TranscriptionState? transcriptionState,
    CapturePhase? capturePhase,
    MeetingStatus? status,
    DateTime? endedAt,
    bool clearEndedAt = false,
    DateTime? archivedAt,
    bool clearArchivedAt = false,
    TranscriptSummary? transcript,
    MinutesSummary? minutes,
    DateTime? deletedAt,
    bool clearDeleted = false,
  }) => Recording(
    id: id,
    title: title ?? this.title,
    description: description ?? this.description,
    source: source,
    startedAt: startedAt,
    // Null is a real value for both of these — *nobody said when it
    // ended*, *this is not filed away* — so each needs an explicit clear
    // rather than being indistinguishable from "leave it alone".
    endedAt: clearEndedAt ? null : (endedAt ?? this.endedAt),
    archivedAt: clearArchivedAt ? null : (archivedAt ?? this.archivedAt),
    capturePhase: capturePhase ?? this.capturePhase,
    status: status ?? this.status,
    durationMs: durationMs,
    languageHint: languageHint ?? this.languageHint,
    consentAcknowledgedAt: consentAcknowledgedAt,
    transcriptionState: transcriptionState ?? this.transcriptionState,
    hasAudio: hasAudio,
    uploadState: uploadState,
    contentType: contentType,
    byteSize: byteSize,
    checksum: checksum,
    transcript: transcript ?? this.transcript,
    minutes: minutes ?? this.minutes,
    createdAt: createdAt,
    updatedAt: updatedAt,
    deletedAt: clearDeleted ? null : (deletedAt ?? this.deletedAt),
  );

  // **No `==` on identity alone.**
  //
  // An id-only `==` is tempting on a model like this and is wrong for one
  // held as provider state: Riverpod compares the old value with the new
  // one and notifies nobody when they are equal, so a recording whose
  // transcription state had just changed from `none` to `done` compared
  // **equal** to itself and the screen kept drawing *Not transcribed*.
  //
  // Found by a test that tapped *Transcribe*, saw the provider hold the
  // new state, and watched the screen show the old one. Default identity
  // equality is what a provider wants: a new instance is new state.
}

/// One page of recordings.
/// What the account's meetings add up to.
///
/// Release 2 Phase P, §3. Four figures and the breakdown behind them,
/// every one of them calculated by the server — `meetings/overview.py` —
/// because a screen does not do arithmetic over records it has only one
/// page of.
///
/// `byStatus` is keyed on the **derived** status every row already
/// carries, so the filter chips and these counts cannot disagree.
class MeetingStats {
  const MeetingStats({
    required this.total,
    required this.totalDurationMs,
    required this.awaitingTranscription,
    required this.completed,
    this.byStatus = const {},
  });

  static const MeetingStats none = MeetingStats(
    total: 0,
    totalDurationMs: 0,
    awaitingTranscription: 0,
    completed: 0,
  );

  final int total;
  final int totalDurationMs;

  /// Audio is there and nothing has listened to it yet. See
  /// `meetings/overview.py` for why a failed transcription is in this
  /// figure and an unsupported one is not.
  final int awaitingTranscription;

  final int completed;

  final Map<String, int> byStatus;

  int countOf(MeetingStatus status) => byStatus[status.wire] ?? 0;
}

class RecordingPage {
  const RecordingPage({
    required this.recordings,
    required this.count,
    required this.total,
    this.nextOffset,
  });

  static const RecordingPage empty = RecordingPage(
    recordings: [],
    count: 0,
    total: 0,
  );

  final List<Recording> recordings;

  /// How many match the filter.
  final int count;

  /// How many the account has at all, which is what tells an empty filter
  /// result apart from an empty account — two different screens.
  final int total;

  final int? nextOffset;

  bool get isEmpty => recordings.isEmpty;

  bool get hasMore => nextOffset != null;
}

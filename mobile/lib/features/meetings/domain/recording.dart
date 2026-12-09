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
  ticketed,
  stored,
  orphaned;

  static AudioUploadState fromName(String? value) => switch (value) {
    'stored' => AudioUploadState.stored,
    'orphaned' => AudioUploadState.orphaned,
    _ => AudioUploadState.ticketed,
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

  bool get isStored => uploadState == AudioUploadState.stored && hasAudio;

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
    LanguageHint? languageHint,
    TranscriptionState? transcriptionState,
    TranscriptSummary? transcript,
    MinutesSummary? minutes,
    DateTime? deletedAt,
    bool clearDeleted = false,
  }) => Recording(
    id: id,
    title: title ?? this.title,
    source: source,
    startedAt: startedAt,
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

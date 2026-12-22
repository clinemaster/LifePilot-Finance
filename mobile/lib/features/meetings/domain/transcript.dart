/// One stretch of somebody talking.
///
/// [index] is contiguous from zero within a transcript and is how a segment
/// is addressed back to the server — `PATCH /transcripts/{id}/segments/{index}/`.
/// The app holds the index and never a database id, because holding two
/// identifiers for one row is how the wrong one gets sent.
class TranscriptSegment {
  const TranscriptSegment({
    required this.index,
    required this.startMs,
    required this.endMs,
    required this.text,
    this.durationMs = 0,
    this.speakerLabel = '',
    this.isEdited = false,
    this.isFinal = true,
    this.speakerName = '',
  });

  final int index;

  /// Milliseconds from the start of the audio. The server's figures;
  /// nothing here subtracts them.
  final int startMs;
  final int endMs;

  /// Also the server's, which is why a widget never computes
  /// `endMs - startMs`. Formatting it as `0:09` is layout; deriving it is
  /// not.
  final int durationMs;

  /// `S1`, or blank where the provider cannot tell voices apart. **Never a
  /// person**: nothing in this product works out who `S1` is, because a
  /// voice is biometric data.
  final String speakerLabel;

  /// What the **owner** calls that voice, where they have said.
  ///
  /// Release 2 Phase N, and the distinction from `speakerLabel` above is
  /// the whole point: the label is the provider telling us *who spoke
  /// when*, and this is the owner telling us a name they already knew.
  /// Nothing is inferred and nothing is matched — see `SpeakerVoice`.
  ///
  /// Blank rather than null, so a widget has one shape to render. The
  /// label stays beside it: an alias is a note about a label, never a
  /// replacement for it.
  final String speakerName;

  final String text;

  /// Whether a person has corrected this one.
  final bool isEdited;

  /// Whether the words have settled.
  ///
  /// A live transcription emits a token twice — once as a guess the next
  /// second of audio may revise, and again once it has settled. `true`
  /// for everything in a stored transcript, because nothing in one was
  /// ever provisional, and meaningful only while a stream is open.
  final bool isFinal;

  TranscriptSegment copyWith({
    String? text,
    bool? isEdited,
    bool? isFinal,
    String? speakerName,
  }) => TranscriptSegment(
        index: index,
        startMs: startMs,
        endMs: endMs,
        durationMs: durationMs,
        isFinal: isFinal ?? this.isFinal,
        speakerName: speakerName ?? this.speakerName,
        speakerLabel: speakerLabel,
        text: text ?? this.text,
        isEdited: isEdited ?? this.isEdited,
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

/// A transcript, as one page of segments plus what is known about the whole.
///
/// Paged because a ninety-minute meeting is over a thousand segments, and
/// the page is large (500) for the opposite reason: a transcript is read as
/// a whole, and a client scrolling it in fifty-segment pages would make
/// twenty-five requests to draw one screen's worth of scrollbar.
class TranscriptPage {
  const TranscriptPage({
    required this.recordingId,
    required this.transcriptId,
    required this.segments,
    required this.count,
    this.language = '',
    this.provider = '',
    this.hasSpeakerLabels = false,
    this.wasTruncated = false,
    this.characterCount = 0,
    this.wasEdited = false,
    this.nextOffset,
    this.totalCount = 0,
  });

  final String recordingId;
  final String transcriptId;
  final List<TranscriptSegment> segments;

  /// How many segments match, which is not how many are on this page.
  final int count;

  /// How many lines the transcript has at all.
  ///
  /// Release 2 Phase P, §8. What tells *no line matches your search* apart
  /// from *this transcript is empty* — the same pair `RecordingPage.total`
  /// exists for, and the same two screens.
  final int totalCount;

  final String language;
  final String provider;
  final bool hasSpeakerLabels;
  final bool wasTruncated;
  final int characterCount;
  final bool wasEdited;

  final int? nextOffset;

  bool get isEmpty => segments.isEmpty;

  bool get hasMore => nextOffset != null;

  /// Where the speech ends, which is **not** how long the audio is: a
  /// recording whose last minute is silence transcribes shorter than it
  /// runs. Read off the last segment the server sent rather than
  /// calculated from anything.
  int get spokenToMs => segments.isEmpty ? 0 : segments.last.endMs;

  TranscriptPage withSegment(TranscriptSegment replacement) => TranscriptPage(
    recordingId: recordingId,
    transcriptId: transcriptId,
    segments: [
      for (final segment in segments)
        if (segment.index == replacement.index) replacement else segment,
    ],
    count: count,
    language: language,
    provider: provider,
    hasSpeakerLabels: hasSpeakerLabels,
    wasTruncated: wasTruncated,
    characterCount: characterCount,
    // A replaced segment is always an edit, so this is true from the
    // moment one lands rather than on the next fetch.
    wasEdited: wasEdited || replacement.isEdited,
    nextOffset: nextOffset,
  );

  TranscriptPage withMore(TranscriptPage next) => TranscriptPage(
    recordingId: recordingId,
    transcriptId: transcriptId,
    segments: [...segments, ...next.segments],
    count: next.count,
    language: language,
    provider: provider,
    hasSpeakerLabels: hasSpeakerLabels,
    wasTruncated: wasTruncated,
    characterCount: next.characterCount,
    wasEdited: wasEdited || next.wasEdited,
    nextOffset: next.nextOffset,
    totalCount: next.totalCount,
  );
}

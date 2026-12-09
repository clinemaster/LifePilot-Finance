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

  /// `S1`, or blank where the provider cannot tell voices apart — which is
  /// most of them. **Never a person**: nothing in this product works out
  /// who `S1` is, because a voice is biometric data.
  final String speakerLabel;

  final String text;

  /// Whether a person has corrected this one.
  final bool isEdited;

  TranscriptSegment copyWith({String? text, bool? isEdited}) =>
      TranscriptSegment(
        index: index,
        startMs: startMs,
        endMs: endMs,
        durationMs: durationMs,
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
  });

  final String recordingId;
  final String transcriptId;
  final List<TranscriptSegment> segments;

  /// How many segments the transcript has in total, which is not how many
  /// are on this page.
  final int count;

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
  );
}

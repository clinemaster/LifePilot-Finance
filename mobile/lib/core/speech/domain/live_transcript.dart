import 'live_recognition.dart';

/// One settled utterance, and when it was said.
///
/// ## Where the times come from, honestly
///
/// Not from the engine. Android's recogniser reports no timings at all,
/// and the embedded one reports them per token rather than per line. So
/// these are measured by the caller's own clock: **the moment a line
/// settled**, relative to the start of the recording, with the line
/// treated as spanning from the end of the one before it.
///
/// That is coarser than word-level timing and it is the truth rather
/// than a guess dressed up — which matters because Stage 10's minutes
/// cite a segment, and a citation into a fabricated timeline points
/// somewhere nobody said anything.
class TranscriptLine {
  const TranscriptLine({
    required this.text,
    this.startMs = 0,
    this.endMs = 0,
  });

  final String text;
  final int startMs;
  final int endMs;

  Map<String, Object?> get wire => {
    'text': text,
    'start_ms': startMs,
    'end_ms': endMs,
  };
}

/// What has been heard so far, as a value.
///
/// ## The problem this type exists for
///
/// A recogniser revises itself. While somebody is talking it emits a
/// stream of guesses — "I spent", "I spent ten", "I spent ten thousand" —
/// and then exactly one settled result for that utterance. Append every
/// event and the transcript reads *I spent I spent ten I spent ten
/// thousand*. §5 of the directive asks for that not to happen, and the
/// rule that prevents it is the only rule here: **a provisional result
/// replaces, a settled result appends.**
///
/// ## The seam, which is the part that is not obvious
///
/// Android's recogniser is not continuous. It ends its own session on
/// silence, and a ninety-minute meeting is therefore dozens of sessions
/// stitched together. Two things go wrong at a stitch and both are
/// handled here:
///
/// * A session can end **without** settling its last guess — the engine
///   times out, or errors, after somebody has already said something.
///   Dropping the provisional text there loses real words, so
///   [endSession] promotes it. This is the honest reading of §5's *do
///   not allow a temporary interruption to erase previously finalized
///   content*: what was spoken is kept.
/// * Promoting it and *then* receiving a settled result for the same
///   words would say everything twice. It cannot happen, because a
///   session that has ended sends nothing more — which is why
///   [endSession] is a separate call the engine wrapper makes, rather
///   than something inferred from a gap in the events.
///
/// ## Why the settled text is a list
///
/// One entry per settled utterance, which is the natural unit the engine
/// already produces and the unit a meeting transcript is stored in
/// (`meetings/segments.py` assigns the indexes everything else addresses
/// a segment by). Keeping them apart here means Phase 3 can hand them
/// over as segments without re-splitting a blob of text on punctuation
/// the engine never promised to emit.
class LiveTranscript {
  const LiveTranscript({
    this.lines = const [],
    this.partial = '',
    this.sessions = 0,
  });

  /// The settled utterances with their spans.
  ///
  /// Kept beside [settled] rather than replacing it: almost every reader
  /// wants the words, and only the one that sends them to the server
  /// wants the times. One list, two views of it.
  final List<TranscriptLine> lines;

  /// Nothing heard yet.
  static const LiveTranscript empty = LiveTranscript();

  /// Utterances the engine has settled on, oldest first. Never rewritten.
  List<String> get settled => [for (final line in lines) line.text];

  /// The engine's current guess at what is being said **now**.
  ///
  /// Shown so somebody can see they are being heard, and never treated
  /// as the answer — the same distinction `SpeechResult.isFinal` already
  /// draws for one-shot recognition.
  final String partial;

  /// How many recogniser sessions have been stitched together.
  ///
  /// Not shown to anybody. It is here because a restart is the one event
  /// that can lose words, so a test that wants to prove words survived a
  /// restart needs to be able to say one happened.
  final int sessions;

  /// Everything, as one piece of text.
  ///
  /// Settled utterances joined with a single space, then the current
  /// guess. Joining with a space rather than a newline because an
  /// utterance is a breath, not a paragraph — and because somebody
  /// dictating a note expects a sentence, not a list.
  String get text {
    final parts = [...settled, if (partial.isNotEmpty) partial];
    return parts.join(' ');
  }

  /// Just the part that will not change again.
  String get settledText => settled.join(' ');

  bool get isEmpty => lines.isEmpty && partial.isEmpty;
  bool get isNotEmpty => !isEmpty;

  /// Takes one thing the engine said.
  ///
  /// Blank events are ignored rather than appended: Android emits an
  /// empty final result when a session ends with nothing spoken, and an
  /// empty entry in [settled] would put a double space in the middle of
  /// somebody's sentence.
  LiveTranscript absorb(RecognitionEvent event, {int atMs = 0}) {
    if (event.endsSession) return endSession(atMs: atMs);

    final said = event.text.trim();

    if (!event.isFinal) {
      // A provisional result replaces the last one. It never accumulates,
      // which is what stops the stutter this class exists to prevent.
      return LiveTranscript(lines: lines, partial: said, sessions: sessions);
    }

    if (said.isEmpty) {
      // Settled silence. The guess that preceded it, if any, was wrong
      // about there being words, so it goes too.
      return LiveTranscript(lines: lines, sessions: sessions);
    }

    // A settled result that merely repeats the one before it inside the
    // same session is the engine delivering twice, not somebody saying
    // it twice: within one session the text is cumulative, so a genuine
    // repetition arrives as *longer* text, never as the same text again.
    // Across sessions it is left alone — "Ndiyo. Ndiyo." is a thing
    // people say.
    if (lines.isNotEmpty && lines.last.text == said) {
      return LiveTranscript(lines: lines, sessions: sessions);
    }

    return LiveTranscript(
      lines: [...lines, _spanning(said, atMs)],
      sessions: sessions,
    );
  }

  /// The engine's session ended; another is about to begin.
  ///
  /// Promotes whatever was still provisional, because the session that
  /// would have settled it is over and nothing else ever will. This is
  /// the call that makes a restart lossless.
  LiveTranscript endSession({int atMs = 0}) {
    final held = partial.trim();

    if (held.isEmpty) {
      return LiveTranscript(lines: lines, sessions: sessions + 1);
    }

    // The same guard as above, for the same reason: a session whose last
    // guess equals the previous settled utterance is the engine
    // repeating itself across the boundary.
    if (lines.isNotEmpty && lines.last.text == held) {
      return LiveTranscript(lines: lines, sessions: sessions + 1);
    }

    return LiveTranscript(
      lines: [...lines, _spanning(held, atMs)],
      sessions: sessions + 1,
    );
  }

  /// Replaces the settled text wholesale, keeping nothing provisional.
  ///
  /// What an edit does. §5 asks that the user be able to correct what was
  /// heard, and a correction has to survive the next utterance arriving —
  /// so it is applied to [settled], which is the half that is never
  /// rewritten by the engine.
  LiveTranscript replacedWith(List<String> edited) => LiveTranscript(
    lines: [
      for (final line in edited)
        if (line.trim().isNotEmpty) TranscriptLine(text: line.trim()),
    ],
    sessions: sessions,
  );

  /// Throws everything away. What leaving a screen does.
  LiveTranscript cleared() => LiveTranscript(sessions: sessions);

  /// A line running from where the last one ended to now.
  TranscriptLine _spanning(String text, int atMs) => TranscriptLine(
    text: text,
    startMs: lines.isEmpty ? 0 : lines.last.endMs,
    endMs: atMs,
  );
}

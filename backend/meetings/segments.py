"""Turning whatever a provider said into segments somebody can cite.

Phase 2 Stage 9, and the module where most of this stage's actual thinking
is. No Django — decision D67's division — which is what lets every awkward
case below be tested as a table rather than through an HTTP request and a
transcription engine.

## Why provider output needs normalising at all

A transcript in this product is not a wall of text. Stage 10 extracts
decisions and action items from it, and **every extracted item cites the
segment it came from** (`source_segment_id`) so that a reviewer can tap it
and hear the sentence. That citation is the only thing standing between an
AI-drafted action item and an unverifiable claim — the assistant's existing
rule, *a provider may word figures it was given and may not introduce one*,
becomes here *a provider may summarise segments it was given, and every
extracted item points at one*.

Which puts load-bearing requirements on a segment that providers do not
reliably meet:

- **It must be short enough to be evidence.** A citation into one segment
  holding the whole meeting points at everything, which is the same as
  pointing at nothing. Whisper-family models do occasionally emit that.
- **Indexes must be contiguous from zero**, because the API addresses a
  segment by index (`PATCH /transcripts/{id}/segments/{index}/`) and a gap
  is a 404 on something that exists.
- **Times must be sane.** A segment ending before it starts cannot be
  played back, and `end < start` comes out of real engines on silence.
- **Order must be by time.** A provider is allowed to return out of order;
  a transcript read top to bottom is not.

So nothing here trusts the provider's shape. It takes whatever came and
produces something the rest of the product can rely on.

## Truncating rather than refusing

Every ceiling in this module is reached by **cutting and saying so**, never
by throwing the transcript away. Ninety minutes of somebody's meeting is
not worth losing because its last four minutes would not fit, and
`Transcript.was_truncated` is how a reader is told the end is missing.

The one exception is a segment that is *too long*, which is **split** and
not cut, because the words are there and the only problem is where the
boundaries fell.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from . import limits


@dataclass(frozen=True, slots=True)
class Segment:
    """One stretch of somebody talking.

    [index] is contiguous from zero within a transcript and is how the API
    addresses this segment. [speaker_label] is blank where the provider
    cannot tell voices apart, which is most of them — see `limits.py` on
    why nothing here tries to work out *who* `S1` is.
    """

    index: int
    start_ms: int
    end_ms: int
    text: str
    speaker_label: str = ""

    @property
    def duration_ms(self) -> int:
        return self.end_ms - self.start_ms


@dataclass(frozen=True, slots=True)
class Transcribed:
    """A whole transcript, as a provider's output made usable.

    [language] is what the provider *found*, which is allowed to disagree
    with the hint it was given — see `languages.py`.

    [was_truncated] means a ceiling was reached and the end is missing. It
    is on the transcript rather than inferred from a count, because a
    reader has to be told, and "exactly ten thousand segments" is not
    evidence of anything on its own.
    """

    segments: tuple[Segment, ...] = ()
    language: str = ""
    has_speaker_labels: bool = False
    was_truncated: bool = False
    #: Free for a provider to report; never shown as a figure anybody acts
    #: on. A confidence is a property of a model's guess, not of the
    #: meeting.
    confidence: float | None = None

    @property
    def character_count(self) -> int:
        return sum(len(segment.text) for segment in self.segments)

    @property
    def duration_ms(self) -> int:
        """Where the last segment ends, which is not the audio's length.

        A recording whose final minute is silence transcribes shorter than
        it is. `Recording.duration_ms` is the audio; this is the speech.
        """
        return self.segments[-1].end_ms if self.segments else 0


@dataclass
class _Raw:
    """One segment as a provider gave it, before anything is believed."""

    start_ms: int
    end_ms: int
    text: str
    speaker_label: str = ""
    extra: dict = field(default_factory=dict)


# --- the normaliser -------------------------------------------------------


def normalise(
    raw,
    *,
    language: str = "",
    has_speaker_labels: bool = False,
    confidence: float | None = None,
) -> Transcribed:
    """Whatever a provider said, as segments the product can rely on.

    [raw] is an iterable of `(start_ms, end_ms, text, speaker_label)`
    four-tuples or `_Raw`-shaped objects. Order does not matter; neither
    does index, because this assigns them.

    The order of operations below is deliberate and each step depends on
    the one before:

    1. **Clean each one** — a usable time pair and stripped text. Dropped
       if there is nothing left to read, because an empty segment is a
       citation target with no evidence in it.
    2. **Sort by time**, then by text, so the result is stable for two
       segments starting in the same millisecond. A transcript that
       reordered itself between two runs over the same audio would make
       Stage 10's citations point somewhere else on a retry.
    3. **Split anything too long**, before counting, so that the ceiling
       counts the segments that will actually exist.
    4. **Cut at the ceilings**, and say so.
    5. **Index contiguously from zero**, last, because every earlier step
       can change how many there are.
    """
    cleaned = [cleaned_one for cleaned_one in map(_clean, raw) if cleaned_one]

    cleaned.sort(key=lambda one: (one.start_ms, one.end_ms, one.text))

    split: list[_Raw] = []
    for one in cleaned:
        split.extend(_split(one))

    kept, truncated = _within_the_ceilings(split)

    segments = tuple(
        Segment(
            index=position,
            start_ms=one.start_ms,
            end_ms=one.end_ms,
            text=one.text,
            speaker_label=one.speaker_label,
        )
        for position, one in enumerate(kept)
    )

    return Transcribed(
        segments=segments,
        language=(language or "").strip().lower(),
        # Claimed by the provider **and** evidenced by the output. A
        # provider that says it labels speakers and then labels none has
        # produced an unlabelled transcript, and the flag is what a client
        # draws a speaker column from.
        has_speaker_labels=bool(has_speaker_labels)
        and any(one.speaker_label for one in segments),
        was_truncated=truncated,
        confidence=confidence,
    )


def _clean(one) -> _Raw | None:
    """One segment, with its times made sane and its text stripped.

    None for a segment with nothing readable in it.
    """
    if isinstance(one, _Raw):
        start, end, text, label = one.start_ms, one.end_ms, one.text, one.speaker_label
    else:
        start, end, text, *rest = tuple(one) + ("",)
        label = rest[0] if rest else ""

    start_ms = _milliseconds(start)
    end_ms = _milliseconds(end)
    # A segment ending before it starts is a real thing engines emit on
    # silence. Collapsed to a zero-length segment at its start rather than
    # dropped: the words were spoken somewhere, and the start is the half
    # that is usually right.
    if end_ms < start_ms:
        end_ms = start_ms

    settled = _one_line(text)
    if not settled:
        return None

    return _Raw(start_ms=start_ms, end_ms=end_ms, text=settled, speaker_label=_label(label))


def _split(one: _Raw) -> list[_Raw]:
    """One segment as however many fit under `MAX_SEGMENT_CHARACTERS`.

    Split on whitespace where there is any, so a word is not cut in half,
    and the time is divided in proportion to the characters — which is a
    guess, and the honest kind: the alternative is every piece claiming the
    whole span, so a citation into the third piece would play from the
    beginning.
    """
    ceiling = limits.MAX_SEGMENT_CHARACTERS
    if len(one.text) <= ceiling:
        return [one]

    pieces = _chunks(one.text, ceiling)
    total = sum(len(piece) for piece in pieces)
    span = one.end_ms - one.start_ms

    out: list[_Raw] = []
    consumed = 0
    for piece in pieces:
        start = one.start_ms + (span * consumed // total if total else 0)
        consumed += len(piece)
        end = one.start_ms + (span * consumed // total if total else 0)
        out.append(
            _Raw(
                start_ms=start,
                end_ms=max(start, end),
                text=piece,
                speaker_label=one.speaker_label,
            )
        )
    return out


def _chunks(text: str, ceiling: int) -> list[str]:
    """[text] in pieces of at most [ceiling], broken at spaces where it can be."""
    out: list[str] = []
    rest = text
    while len(rest) > ceiling:
        window = rest[:ceiling]
        cut = window.rfind(" ")
        # No space in the whole window: one very long token, and cutting
        # mid-token is better than letting it through.
        if cut <= 0:
            cut = ceiling
        out.append(rest[:cut].strip())
        rest = rest[cut:].strip()
    if rest:
        out.append(rest)
    return [piece for piece in out if piece]


def _within_the_ceilings(ordered: list[_Raw]) -> tuple[list[_Raw], bool]:
    """As many as fit under both ceilings, and whether anything was cut."""
    kept: list[_Raw] = []
    characters = 0

    for one in ordered:
        if len(kept) >= limits.MAX_SEGMENTS:
            return kept, True
        if characters + len(one.text) > limits.MAX_TRANSCRIPT_CHARACTERS:
            return kept, True
        kept.append(one)
        characters += len(one.text)

    return kept, False


# --- editing ---------------------------------------------------------------


class SegmentRefused(Exception):
    """An edit that cannot be stored, with a code the edge words."""

    def __init__(self, code: str, field_name: str = "text", /, **params: object) -> None:
        self.code = code
        self.field = field_name
        self.params = params
        super().__init__(code)


def edited(text: object) -> str:
    """One segment's text as a person has corrected it.

    The directive asks for *editable timestamped transcripts*, and this is
    the rule for what an edit may be. Two refusals and one silent fix:

    - **Empty is refused.** Deleting a segment's words would leave a
      citation target with nothing in it, and Stage 10's items cite
      segments. Somebody who wants a stretch gone can mark it rather than
      hollow it out — and nothing in this stage deletes a segment, which
      is why that is a refusal and not a feature.
    - **Too long is refused**, rather than split as a provider's output is.
      A person typing past the ceiling should be told while they are
      typing; silently splitting what somebody wrote into two segments
      would renumber everything after it and move every citation.
    - **Newlines and runs of space are collapsed**, because a segment is a
      line in a transcript. That is a fix and not a refusal: nobody means
      anything by a double space.
    """
    settled = _one_line(text)
    if not settled:
        raise SegmentRefused("meetings.transcript.segment.empty")
    if len(settled) > limits.MAX_SEGMENT_CHARACTERS:
        raise SegmentRefused(
            "meetings.transcript.segment.too_long",
            characters=limits.MAX_SEGMENT_CHARACTERS,
        )
    return settled


# --- whisper-shaped output -------------------------------------------------


def from_whisper(payload: object) -> Transcribed:
    """A whisper-family JSON document, as a transcript.

    The shape every engine in that family writes, and the reason this
    parser is here rather than in `transcribe.py`: it is a pure function of
    a dict, so every malformed thing a model can emit is testable without
    a model.

    ```json
    {
      "text": "...",
      "language": "sw",
      "segments": [
        {"id": 0, "start": 0.0, "end": 3.24, "text": " Habari za asubuhi."}
      ]
    }
    ```

    Times are **seconds as floats** and become milliseconds, which is the
    unit every boundary in this product uses — the same argument as Rule 2
    about money, applied to time: one unit, integer, everywhere, so that
    nothing has to remember which side of a boundary it is on.

    A payload with no segments but a `text` becomes **one** segment
    spanning nothing, rather than nothing at all. Some engines answer that
    way for very short audio, and a transcript with words in it is worth
    more than an empty one that is better shaped.
    """
    if not isinstance(payload, dict):
        return Transcribed()

    language = str(payload.get("language") or "").strip().lower()
    rows = payload.get("segments")

    if not isinstance(rows, list) or not rows:
        whole = _one_line(payload.get("text"))
        if not whole:
            return Transcribed(language=language)
        return normalise([(0, 0, whole, "")], language=language)

    raw = []
    labelled = False
    for row in rows:
        if not isinstance(row, dict):
            continue
        # `speaker` is not in whisper's own output; diarising wrappers add
        # it under that name, and reading it costs nothing on a payload
        # that has none.
        label = _label(row.get("speaker") or row.get("speaker_label") or "")
        if label:
            labelled = True
        raw.append(
            (
                _seconds_to_ms(row.get("start")),
                _seconds_to_ms(row.get("end")),
                row.get("text"),
                label,
            )
        )

    return normalise(raw, language=language, has_speaker_labels=labelled)


def from_soniox(payload: object, *, finals_only: bool = True) -> Transcribed:
    """Soniox's tokens, grouped into segments.

    Release 2 Phase M. The shape both of that provider's APIs answer in —
    the async `GET /v1/transcriptions/{id}/transcript` and every real-time
    response frame — which is why one parser serves both:

    ```json
    {"tokens": [
      {"text": "Habari", "start_ms": 600, "end_ms": 760,
       "confidence": 0.97, "is_final": true, "speaker": "1",
       "language": "sw"}
    ]}
    ```

    ## A token is not a segment, and that is the whole of this function

    Soniox emits **subwords** — `"fan"`, `"tastic"`, `" you"` — where
    whisper emits sentences. Every other part of this product addresses a
    *segment*: `TranscriptSegment.index` is what the API patches, and
    Stage 10's minutes cite one as evidence. A citation into a subword
    points at nothing, so the tokens have to be grouped before anything
    else in this product can use them.

    Grouping breaks on the first of three things, in this order:

    1. **The speaker changes.** Not negotiable — a segment holding two
       voices is a segment no speaker label is true of.
    2. **A gap in the audio** longer than `_GAP_MS`. Somebody stopping for
       a second and a half is the end of a sentence far more often than it
       is a pause inside one, and it is the only boundary available in a
       stream with no punctuation guarantee.
    3. **Sentence-ending punctuation**, where the token carries it. This
       is last because it is the least reliable: Soniox punctuates well in
       English and a transcript in Kiswahili may arrive with very little.

    `normalise` still has the final word on ordering, splitting and the
    ceilings, so a provider that emitted one enormous token is handled by
    the code that already handles that.

    ## Non-final tokens are dropped by default

    `is_final: false` means *this may still change* — the token is a guess
    that later audio can revise. Keeping one would write a provisional
    word into a stored transcript as though it were settled, and the whole
    point of the flag is that it is not. The live path passes
    `finals_only=False` for the on-screen draft, which is the one place a
    word that might change is still worth showing.
    """
    if isinstance(payload, dict):
        rows = payload.get("tokens")
    elif isinstance(payload, list):
        rows = payload
    else:
        return Transcribed()

    if not isinstance(rows, list):
        return Transcribed()

    tokens = [token for token in rows if isinstance(token, dict)]
    if finals_only:
        # `is_final` **absent** counts as final: the async transcript does
        # not carry the flag at all, because everything in it has settled
        # by the time it is fetched. Reading a missing flag as provisional
        # would drop every word of every uploaded recording.
        tokens = [one for one in tokens if one.get("is_final", True)]

    if not tokens:
        return Transcribed(language=_language_of(rows))

    grouped: list[tuple[int, int, str, str]] = []
    labelled = False

    text: list[str] = []
    label = ""
    start = 0
    end = 0
    open_group = False

    def close() -> None:
        joined = "".join(text).strip()
        if joined:
            grouped.append((start, end, joined, label))

    for one in tokens:
        piece = one.get("text")
        if not isinstance(piece, str) or not piece:
            continue

        speaker = _label(one.get("speaker") or "")
        if speaker:
            labelled = True

        began = _milliseconds(one.get("start_ms"))
        finished = _milliseconds(one.get("end_ms"))

        if open_group and (
            speaker != label or began - end > _GAP_MS
        ):
            close()
            open_group = False

        if not open_group:
            text = []
            label = speaker
            start = began
            end = finished
            open_group = True

        text.append(piece)
        # The furthest point reached, not the last token's end: tokens are
        # ordered by `normalise` and not necessarily by the provider, and a
        # segment that ended before it started is a duration of nonsense.
        end = max(end, finished)

        if piece.rstrip().endswith((".", "?", "!", "。", "؟")):
            close()
            open_group = False

    if open_group:
        close()

    return normalise(
        grouped,
        language=_language_of(tokens),
        has_speaker_labels=labelled,
        confidence=_mean_confidence(tokens),
    )


#: How long a silence has to be before it ends a segment.
#:
#: A second and a half. Short enough that a speaker's turn does not become
#: one paragraph, long enough that the pause between two words in the same
#: clause does not split it. Measured in nothing — it is a judgement, and
#: it is a constant so that `tests/test_soniox_tokens.py` can state it.
_GAP_MS = 1_500


def _language_of(tokens: object) -> str:
    """The language the tokens agree on, or blank where they disagree.

    Soniox reports a language **per token** when language identification
    is on, and a meeting held in two languages genuinely has no single
    answer. Blank is the honest value there: `Recording.language_hint`
    already carries `mixed`, and a transcript claiming `sw` for a
    conversation that was half English would be a worse answer than none.
    """
    if not isinstance(tokens, list):
        return ""
    found = {
        str(one.get("language")).strip().lower()
        for one in tokens
        if isinstance(one, dict) and one.get("language")
    }
    return found.pop() if len(found) == 1 else ""


def _mean_confidence(tokens: list) -> float | None:
    """The average of whatever confidences the tokens carry.

    None where none of them says, which is different from zero. Stored as
    provenance and never acted on — `Transcript.confidence` already says
    why: a confidence is a property of a model's guess, not of the meeting.
    """
    scores = []
    for one in tokens:
        value = one.get("confidence")
        if isinstance(value, (int, float)) and not isinstance(value, bool):
            scores.append(float(value))
    return sum(scores) / len(scores) if scores else None


# --- the small shared pieces ----------------------------------------------


def _one_line(text: object) -> str:
    """[text] stripped, with every run of whitespace collapsed to one space."""
    if text is None:
        return ""
    return " ".join(str(text).split())


def _label(value: object) -> str:
    """A speaker label, trimmed to something that fits a column."""
    return _one_line(value)[: limits.MAX_SPEAKER_LABEL]


def _milliseconds(value: object) -> int:
    """A non-negative integer millisecond count, from anything.

    Zero for nonsense, rather than raising: a provider that emitted a
    broken timestamp has still produced words worth keeping, and a
    transcript starting at zero is wrong in a way somebody can see and fix.
    """
    try:
        settled = int(value)
    except (TypeError, ValueError):
        return 0
    return max(0, settled)


def _seconds_to_ms(value: object) -> int:
    """Whisper's float seconds as integer milliseconds."""
    try:
        return max(0, int(round(float(value) * 1000)))
    except (TypeError, ValueError):
        return 0

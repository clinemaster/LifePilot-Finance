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



def from_device(payload: object) -> Transcribed:
    """A transcript the **device** produced, as segments.

    Phase 3 of the on-device speech work. Recognition happens on the
    phone now, so the words arrive already settled rather than as a
    provider's token stream — and this is the parser for that shape.

    ```json
    {
      "language": "en",
      "segments": [
        {"text": "Habari za asubuhi", "start_ms": 0, "end_ms": 1240}
      ]
    }
    ```

    ## Why times are milliseconds here and seconds in `from_whisper`

    Because the client is ours. A whisper document is somebody else's
    format and its floats have to be converted; this one is a contract
    between two halves of this product, so it uses the unit every other
    boundary here uses. Rule 2's argument about money, applied to time:
    one unit, integer, everywhere, so nothing has to remember which side
    of a wire it is on.

    ## What it refuses to take on trust

    Everything. A client-supplied transcript is **untrusted input** in a
    way a provider's answer is not — it arrives over an authenticated
    request, but nothing stops a client sending a thousand segments of
    nonsense, overlapping times, or a megabyte of text. So it goes
    through the same [normalise] every other parser does, which sorts,
    splits what is too long, cuts at `limits`, and indexes from zero.
    The ceilings are the product's, not the client's.

    A speaker label is read where one is sent, and nothing invents one:
    the on-device engine does no diarization, so in practice these are
    empty and `has_speaker_labels` comes out false. That is the honest
    answer rather than a column of *Speaker 1*.
    """
    if not isinstance(payload, dict):
        return Transcribed()

    language = str(payload.get("language") or "").strip().lower()
    rows = payload.get("segments")

    if not isinstance(rows, list) or not rows:
        return Transcribed(language=language)

    raw = []
    labelled = False
    for row in rows:
        if not isinstance(row, dict):
            continue
        label = _label(row.get("speaker_label") or row.get("speaker") or "")
        if label:
            labelled = True
        raw.append(
            (
                _milliseconds(row.get("start_ms")),
                _milliseconds(row.get("end_ms")),
                row.get("text"),
                label,
            )
        )

    return normalise(raw, language=language, has_speaker_labels=labelled)


# `_GAP_MS`, `_language_of` and `_mean_confidence` lived here. All three
# read a provider's token stream — a per-token language, a per-token
# confidence, a gap between two tokens — and nothing produces one any
# more: the device sends settled sentences. Removed rather than kept
# against a future provider, because a helper nothing calls is a helper
# nobody maintains, and `normalise` is what a new parser would reach for.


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

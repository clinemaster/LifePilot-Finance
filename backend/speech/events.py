"""Reconciling what a speech engine said with what it had already said.

Phase 1 of the shared speech engine, §7. No Django and no provider: four
dataclasses and one function, so every rule here is tested as a **table of
cases** the way `wallet/expiry.py` and `recurrence.py` are.

## The problem this solves, in one paragraph

A real-time engine does not emit a transcript; it emits **the current state
of the tail of one**. A token arrives marked `is_final: false`, meaning *this
may still change*, and later audio can revise it, replace it or remove it
altogether. A consumer that appended every frame would print every word two
or three times; one that replaced everything on every frame would throw away
settled text. The engine this was shaped against documented both halves:
non-final tokens "may change, disappear, or be replaced", and a final token
"will never change in future responses".

So this module holds one rule above all the others, and it is §7's last
sentence: **a finalised event is never rewritten.** Everything else follows
from it.

## The five rules

1. **A final event is immutable.** Once a sequence number carries settled
   text, nothing replaces it — not a later frame, not a revision, not the
   same words arriving twice. `_ALREADY_FINAL` and `_BEFORE_WATERMARK` are
   the two ways an incoming event meets one and loses.
2. **Provisional events are the tail, and the tail is replaced whole.**
   Every provisional row above the watermark is retired on each frame and
   the new tail written in its place. This is what stops the duplication a
   naive append produces, and it is why `retire` exists beside `write`.
3. **Sequence numbers are contiguous and assigned here**, never by a client.
   A client that chose them could skip, repeat or reorder them, and the
   sequence is what §7 asks a consumer to reconcile against.
4. **Order is by the audio, not by arrival.** Incoming events are sorted on
   `start_ms` before anything is assigned, so a provider that sends two
   frames out of order cannot produce a transcript that reads out of order.
5. **Nothing empty is stored.** A token of whitespace is a token, not a
   thing somebody said.

## What a drop does not carry

`dropped` counts reasons and holds **no text**. The transcription rule in
`meetings/transcribe.py` — never the words, in any log — applies with more
force here, because this is the module whose counts are the natural thing to
log when a session looks wrong.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from dataclasses import dataclass, field

#: An incoming event duplicating one that has already settled.
ALREADY_FINAL = "already_final"

#: An incoming event covering audio that has already settled. A provider
#: revising settled words is a provider contradicting its own promise, and
#: rule 1 says the stored version wins.
BEFORE_WATERMARK = "before_watermark"

#: Two identical events in one frame.
DUPLICATE = "duplicate"

#: Nothing but whitespace.
EMPTY = "empty"

#: Every reason, so a caller can report a breakdown without inventing keys.
REASONS = (ALREADY_FINAL, BEFORE_WATERMARK, DUPLICATE, EMPTY)


@dataclass(frozen=True, slots=True)
class Heard:
    """One stretch of speech as a provider has just described it.

    Deliberately not the provider's own token: `start_ms`/`end_ms` and a
    speaker label are what every engine in this seam has in common, and a
    field only one engine has would be a field the next provider has to fake.
    """

    start_ms: int
    end_ms: int
    text: str
    speaker: str = ""
    language: str = ""
    confidence: float | None = None
    is_final: bool = False


@dataclass(frozen=True, slots=True)
class Event:
    """One stored event, as the pure layer sees it.

    The same shape going in and coming out, so a reconciliation's output can
    be fed back in as the next frame's `existing` — which is exactly what a
    session does, and what makes the whole thing testable without a row.
    """

    sequence: int
    start_ms: int
    end_ms: int
    text: str
    speaker: str = ""
    language: str = ""
    confidence: float | None = None
    is_final: bool = False


@dataclass(frozen=True, slots=True)
class Reconciliation:
    """What to do about a frame.

    [write] is in sequence order and is complete: a caller writes these and
    nothing else. [retire] names the provisional sequences to remove first —
    always the whole tail, never part of it, because a tail is revised as a
    unit.
    """

    write: tuple[Event, ...] = ()
    retire: tuple[int, ...] = ()
    dropped: Mapping[str, int] = field(default_factory=dict)
    final_watermark_ms: int = 0
    next_sequence: int = 0

    @property
    def settled(self) -> tuple[Event, ...]:
        """The events in [write] that will not change again."""
        return tuple(one for one in self.write if one.is_final)

    @property
    def provisional(self) -> tuple[Event, ...]:
        return tuple(one for one in self.write if not one.is_final)


def reconcile(
    existing: Sequence[Event], incoming: Sequence[Heard]
) -> Reconciliation:
    """What a frame of [incoming] means, given what is already [existing].

    `existing` may hold both settled and provisional events; only the
    settled ones constrain anything, which is rule 2.
    """
    settled = sorted(
        (one for one in existing if one.is_final), key=lambda one: one.sequence
    )
    provisional = [one for one in existing if not one.is_final]

    # Two watermarks, and the difference between them is subtle enough to
    # have been a defect: `protected` is where the **already stored** settled
    # audio ends and is what rule 1 is enforced against; `watermark` tracks
    # everything settled including this frame's own, and is only reported.
    #
    # Advancing one watermark as the frame was walked meant that two people
    # talking over each other lost a line: the first speaker's "Ndiyo" at
    # 0-400ms moved the mark to 400, and the second speaker's "Ndiyo" across
    # the same moment was then dropped as a revision of settled audio. It is
    # not a revision — nothing had settled when the frame arrived — and
    # overlapping speech is ordinary in a meeting. Within one frame, two
    # events are told apart by the fingerprint below, which includes the
    # speaker; across frames, `protected` is what nothing may rewrite.
    protected = max((one.end_ms for one in settled), default=0)
    watermark = protected
    sequence = (settled[-1].sequence + 1) if settled else 0

    dropped = dict.fromkeys(REASONS, 0)

    # Rule 4. Sorted on the audio's clock, with the text as the last key so
    # that two events starting at the same millisecond are at least stable
    # between runs rather than left to the order a dict happened to have.
    ordered = sorted(
        incoming, key=lambda one: (one.start_ms, one.end_ms, one.text)
    )

    write: list[Event] = []
    seen: set[tuple[int, int, str, str]] = {
        (one.start_ms, one.end_ms, one.text, one.speaker) for one in settled
    }

    for one in ordered:
        text = (one.text or "").strip()
        if not text:
            dropped[EMPTY] += 1
            continue

        fingerprint = (one.start_ms, one.end_ms, text, one.speaker)
        if fingerprint in seen:
            # A settled event arriving again is rule 1; the same event twice
            # inside one frame is rule 5. They are counted apart because the
            # first is ordinary and the second says something about the
            # provider.
            settled_already = _is_settled(settled, fingerprint)
            dropped[ALREADY_FINAL if settled_already else DUPLICATE] += 1
            continue

        if one.end_ms <= protected:
            # Audio that has already settled, described differently. The
            # stored version wins: §7 asks that finalised segments be
            # preserved, and "preserved" has to mean against the provider
            # too or it means nothing.
            dropped[BEFORE_WATERMARK] += 1
            continue

        seen.add(fingerprint)
        write.append(
            Event(
                sequence=sequence,
                start_ms=one.start_ms,
                end_ms=one.end_ms,
                text=text,
                speaker=one.speaker,
                language=one.language,
                confidence=one.confidence,
                is_final=one.is_final,
            )
        )
        sequence += 1
        if one.is_final:
            watermark = max(watermark, one.end_ms)

    return Reconciliation(
        write=tuple(write),
        # Rule 2: the whole provisional tail, whatever the frame contained.
        # A frame holding nothing but finals still retires it, because the
        # words it was guessing at have now settled.
        retire=tuple(sorted(one.sequence for one in provisional)),
        dropped=dropped,
        final_watermark_ms=watermark,
        next_sequence=sequence,
    )


def _is_settled(
    settled: Sequence[Event], fingerprint: tuple[int, int, str, str]
) -> bool:
    return any(
        (one.start_ms, one.end_ms, one.text, one.speaker) == fingerprint
        for one in settled
    )


def transcript_of(events: Sequence[Event], *, finals_only: bool = True) -> str:
    """The text of [events], in order, as one string.

    §10's *return finalized text to the calling application*. Joined with a
    single space and nothing cleverer: punctuation is the provider's job and
    a module that tidied it would be a second opinion about what was said.
    """
    wanted = [one for one in events if one.is_final or not finals_only]
    wanted.sort(key=lambda one: one.sequence)
    return " ".join(one.text for one in wanted if one.text).strip()

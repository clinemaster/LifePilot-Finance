"""Answering a question about a meeting, from the meetings themselves.

Release 2 Phase Q, §8 of the Phase 3 directive. The fifth module in this
package, and it is here for the reason the other four are: it reads across
several apps — recordings, transcripts, minutes, speaker aliases — it is
not HTTP, and Rule 3 keeps the engine unable to see Django at all.

`meetings/questions.py` decides **which** question was asked. This decides
**what the answer is made of**, and the deciding constraint is the next
section.

## Every claim carries its evidence

The assistant's oldest rule is *a provider may word figures it was given
and may not introduce one*, enforced by `assistant.verify` checking a
model's prose against the figures the tools produced. Stage 10 restated it
for minutes as *a provider may summarise segments it was given, and every
extracted item points at one*.

Here it becomes: **every line of an answer names the meeting and the
moment it came from.** `Cited` is that shape, and nothing in this module
produces a sentence without one — so §8's *where possible, link answers to
transcript segments and timestamps* is a property of the data structure
rather than a thing a wording function remembers to do.

## What this module does not do

**It composes no prose.** With no model configured — which is this
server's shipped state, and R5/R13/R49's open question — the answer a
client shows is assembled from these citations by the edge, in the
reader's language, exactly as a refusal is. A model provider, if one is
ever configured, is handed the same citations and is checked against them.

That is the same bargain every default in this product makes, and it is
why there is no `_compose` here waiting for an engine: a module that
wrote plausible prose from a rule would be the thing §11 forbids.

## Ownership is structural

Every read starts from `Recording.objects.owned_by(owner)`, the manager
with no unscoped accessor, and everything else is reached through it — the
transcript through the recording, the items through the minutes, the
aliases through the recording. §8's *the assistant must use only the
meetings the authenticated user is authorized to access* is therefore not
a filter this module remembers to apply.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from meetings import encrypted
from meetings import minutes as minutes_rules
from meetings import questions

#: How many meetings one question reads.
#:
#: Every field it looks at is encrypted, so this is the same cost
#: `api.recordings.RecordingSearch` bounds — see that view on why the
#: ceiling is stated in the answer rather than hidden.
MAX_MEETINGS = 20

#: How many lines one answer may cite.
#:
#: Twelve, because an answer is read and not scrolled. A question that
#: genuinely has forty answers is one where the honest reply is *"forty
#: things were decided; here are the first twelve"*, which `more` carries.
MAX_CITATIONS = 12

#: How many segments of one meeting a speaker question reads.
MAX_SEGMENTS = 400


@dataclass(frozen=True, slots=True)
class Cited:
    """One thing that was said, and where.

    [at_ms] is a position in the recording, so a client can offer to play
    from it — which is what makes a citation checkable rather than
    decorative, and is the same affordance a transcript line already has.
    """

    recording_id: int
    recording_title: str
    text: str
    at_ms: int = 0
    segment_index: int | None = None
    speaker: str = ""
    kind: str = ""


@dataclass
class Gathered:
    """Everything an answer is allowed to be made of."""

    intent: str
    citations: list[Cited] = field(default_factory=list)

    #: Meetings read, and whether that was all of them.
    considered: int = 0
    complete: bool = True

    #: How many citations were dropped for being past `MAX_CITATIONS`.
    #:
    #: Returned rather than hidden, because *"and eleven more"* is a true
    #: sentence and a silently truncated list is not.
    more: int = 0

    #: The name a speaker question asked about, where it named one.
    speaker: str = ""

    def add(self, one: Cited) -> None:
        if len(self.citations) >= MAX_CITATIONS:
            self.more += 1
            return
        self.citations.append(one)

    @property
    def found_anything(self) -> bool:
        return bool(self.citations)


def gather(question: str, *, owner, recording_id: int | None = None) -> Gathered:
    """What this question can be answered with, and nothing else.

    [recording_id] narrows to one meeting, which is what a question asked
    *from* a meeting's screen means. Without it the question is about
    every meeting the account has, newest first.
    """
    from meetings.models import Minutes, Recording, Transcript, TranscriptSegment

    intent = questions.intent_of(question)
    found = Gathered(intent=intent or "")
    if intent is None:
        return found

    rows = Recording.objects.owned_by(owner).filter(deleted_at__isnull=True)
    if recording_id is not None:
        rows = rows.filter(pk=recording_id)

    page = list(rows.order_by("-started_at")[:MAX_MEETINGS])
    found.considered = len(page)
    found.complete = rows.count() <= MAX_MEETINGS

    if intent == questions.SPEAKER:
        found.speaker = questions.speaker_in(question)

    for recording in page:
        if intent == questions.SPEAKER:
            _from_transcript(found, recording, Transcript, TranscriptSegment)
            continue

        minutes = (
            Minutes.objects.owned_by(recording.owner_id)
            .filter(recording=recording)
            .first()
        )
        if minutes is None:
            continue

        if intent == questions.SUMMARY:
            _from_summaries(found, recording, minutes)
            continue

        _from_items(found, recording, minutes, intent)

    return found


def _from_summaries(found: Gathered, recording, minutes) -> None:
    """The summaries, which are what *summarize the meeting* means.

    **Not a summary of the summaries.** Where somebody has written one,
    that is the answer; where nobody has, the honest reply is that there
    is none — and the caller says so rather than this module composing one
    out of the items, which would be a different document presented as a
    summary.
    """
    for text in (
        encrypted.short_summary(minutes),
        encrypted.summary(minutes),
    ):
        if text.strip():
            found.add(
                Cited(
                    recording_id=recording.pk,
                    recording_title=recording.title,
                    text=text.strip(),
                    kind=questions.SUMMARY,
                )
            )
            # The short one if there is one, the detailed one otherwise.
            # Both would be the same meeting described twice.
            return


#: Which kinds of item answer which question.
#:
#: `FOLLOW_UP` and `ACTIONS` both read actions and are **not** the same
#: question: one asks what exists, the other what is left. The difference
#: is the state filter below, not the kind.
_KINDS: dict[str, tuple[str, ...]] = {
    questions.DECISIONS: (minutes_rules.DECISION,),
    questions.ACTIONS: (minutes_rules.ACTION,),
    questions.FOLLOW_UP: (minutes_rules.ACTION,),
    questions.OPEN_MATTERS: (minutes_rules.RISK, minutes_rules.ACTION),
    questions.TOPICS: (minutes_rules.TOPIC, minutes_rules.POINT),
}


def _from_items(found: Gathered, recording, minutes, intent: str) -> None:
    """The extracted items that answer this question."""
    kinds = _KINDS.get(intent, ())
    if not kinds:
        return

    only_open = intent in (questions.FOLLOW_UP, questions.OPEN_MATTERS)

    rows = (
        minutes.items.select_related("source_segment")
        .filter(kind__in=kinds)
        .order_by("kind", "index")
    )

    for item in rows:
        # A rejected item is not an answer. Somebody read it and said it
        # was wrong, and repeating it back would be the product arguing
        # with them — the same rule the search follows.
        if item.review == minutes_rules.REJECTED:
            continue
        if only_open and item.state != minutes_rules.OPEN:
            continue

        found.add(
            Cited(
                recording_id=recording.pk,
                recording_title=recording.title,
                text=encrypted.statement(item),
                at_ms=item.source_segment.start_ms,
                segment_index=item.source_segment.index,
                speaker=encrypted.responsible(item),
                kind=item.kind,
            )
        )


def _from_transcript(found: Gathered, recording, Transcript, TranscriptSegment) -> None:
    """What one person said, matched against the names the owner wrote.

    The alias, never an account. This product does not resolve *"Juma"* to
    a user, so a speaker question is answered against the names the owner
    themselves put to the voices — and a meeting where they have named
    nobody answers nothing, which is the truth about it.
    """
    from meetings.models import SpeakerAlias

    wanted = found.speaker.casefold()
    if not wanted:
        return

    labels = [
        alias.label
        for alias in SpeakerAlias.objects.filter(recording=recording)
        if wanted in encrypted.speaker(alias).casefold()
    ]
    if not labels:
        return

    transcript = Transcript.objects.filter(recording=recording).first()
    if transcript is None:
        return

    rows = TranscriptSegment.objects.filter(
        transcript=transcript, speaker_label__in=labels
    ).order_by("index")

    read = list(rows[:MAX_SEGMENTS])
    if len(read) == MAX_SEGMENTS and rows.count() > MAX_SEGMENTS:
        found.complete = False

    for segment in read:
        found.add(
            Cited(
                recording_id=recording.pk,
                recording_title=recording.title,
                text=encrypted.said(segment),
                at_ms=segment.start_ms,
                segment_index=segment.index,
                speaker=found.speaker,
                kind=questions.SPEAKER,
            )
        )

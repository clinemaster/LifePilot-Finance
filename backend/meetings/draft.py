"""Drafting minutes from a transcript, and the job that does it.

Phase 2 Stage 10. The **sixth** provider seam in this project and shaped
exactly like the five before it — `api.extraction`, `api.assistant`,
`lifepilot_api.storage`, `wallet.ocr`, `meetings.transcribe` — because the
point of a seam is that the next one is recognisable: a Protocol, named
classes, a `PROVIDERS` map, and a `provider()` factory that fails loudly
on a name it does not know.

## The rule this seam inherits

The assistant's, generalised: *a provider may word figures it was given
and may not introduce one* becomes

> **a provider may summarise segments it was given, and every extracted
> item points at one.**

And it is not enforced by asking nicely. A provider returns items with a
segment **index**, `minutes.resolve` throws away every one whose citation
is missing or outside the transcript, and only what survives reaches a
table. A model that invents a deadline can do so; a model that invents
*where the deadline was said* cannot get it past this.

How often that happens is counted (`Drafted.uncited`) and logged, because
*how often a model fabricates a citation* is the single number that
decides whether a provider is fit to use — and a number nobody records is
a question nobody can answer.

## Nothing is drafted unless somebody asks

Transcribing does not draft minutes. `POST .../minutes/` does. The third
time this product has made that choice (OCR, transcription, and now this),
and the reason is the same each time and strongest here: drafting is the
only operation that sends a **whole meeting's words** to whatever is
configured to read them.

## The default writes nothing it was not told

`local` is extractive. It does not compose prose: it picks sentences out
of the transcript that announce themselves as decisions, actions or
concerns (`cues.py`, in both languages), labels them, and cites the
segment each one *is*.

That is a weaker feature than a language model summarising a meeting, and
it is a real one — the same bargain every other default in this project
makes. It is also the only kind of draft whose citations cannot be wrong,
because an extractive item **is** a segment: the thing `minutes.resolve`
checks is true by construction rather than by trust.

What it will miss is written down rather than hidden: a decision reached
by everybody nodding is a decision no cue phrase can see. The honest claim
for `local` is *the minutes it drafts are a start*, and
`docs/MEETINGS.md` says so.

## No language model is in the map

Deliberately absent rather than stubbed, the same decision as `s3` in the
storage map, `celery` in the runner map and the cloud engine missing from
the transcription one. Here the stakes are the highest in the product: a
drafting provider is handed **the whole transcript of a meeting**, which
is the most sensitive text this product holds and contains other people's
words. Which model may read it, and what its terms allow, is **R5, R13 and
R49** — and `sends_text_offsite` is on the Protocol so that the day one
arrives, the answer is on the row rather than in somebody's memory.

## What is logged

A provider, a duration, how many items came out, and how many were thrown
away for a bad citation. **Never a word of the minutes and never a word of
the transcript.**
"""

from __future__ import annotations

import logging
import time
from typing import Protocol

from django.conf import settings
from django.db import transaction
from django.utils import timezone

from jobs.models import Kind
from jobs.registry import JobFailed, JobInterrupted, register
from lifepilot import refusals

from . import cues, minutes as rules
from . import encrypted
from .models import (
    Minutes,
    MinutesItem,
    Recording,
    Transcript,
    TranscriptSegment,
)

log = logging.getLogger(__name__)

#: How long one draft may take before the attempt is abandoned.
#:
#: The extractive provider is milliseconds. This ceiling is for the one
#: that is not here yet: a language model on a ninety-minute transcript is
#: tens of seconds, and a worker held forever is a queue that has stopped.
TIMEOUT_SECONDS = 5 * 60

#: What a draft costs, in `ProcessingJob.cost_units`.
#:
#: **Segments**, not minutes. Transcription is billed by the minute of
#: audio because that is what it reads; a drafting provider reads the
#: *transcript*, so what it is billed for is its length. A ninety-minute
#: meeting of two people talking fast costs more to summarise than ninety
#: minutes of silence, and the cost column should say so.
COST_IS_SEGMENTS = True


class MinutesUnavailable(Exception):
    """This server cannot draft minutes at all.

    A server problem rather than a property of the transcript: configuring
    the missing piece and retrying will work.
    """

    def __init__(
        self, code: str = "meetings.minutes.unavailable", /, **params: object
    ) -> None:
        self.code = code
        self.params = params
        self.message = refusals.written(code, refusals.ENGLISH, **params)
        super().__init__(self.message)


class NothingToDraft(Exception):
    """The transcript was read and nothing in it is minutes.

    A property of the transcript, so retrying will not help. A recording
    of somebody's commute has no decisions in it, and saying so is better
    than producing an empty document that looks like a failure.
    """


class MinutesProvider(Protocol):
    """Anything that can turn a transcript into minutes."""

    #: Reported on the row so a reviewer can tell which engine drafted it.
    #: Never a key, a model identifier or a URL.
    name: str

    #: Which of its models, where it has more than one. Blank otherwise.
    model: str

    #: Whether the transcript leaves this server to be summarised.
    #: Disclosed, because handing a meeting's whole text to a third party
    #: is the owner's decision to understand.
    sends_text_offsite: bool

    def draft(self, segments, *, language: str) -> rules.Drafted:
        """Minutes, or `NothingToDraft`, or `MinutesUnavailable`.

        [segments] is an ordered sequence of `(index, start_ms, text,
        speaker_label)` — the transcript as the provider sees it, with the
        index being what every item it returns must cite.

        A provider that cannot work in [language] must say so
        (`MinutesUnavailable`) rather than drafting in another one: a
        Kiswahili meeting summarised in English is a document the people
        who were in the room cannot check.
        """


class ExtractiveDrafter:
    """Sentences the meeting said about itself, labelled and cited.

    In-process, no credential, nothing leaves the server, and **no prose
    is composed**. Every item is a segment, so every citation is exact by
    construction.

    ## The body is a count, not a summary

    A paragraph saying *"this meeting produced three decisions and two
    actions"* is true and useless, so that is not what the body is. It is
    left **empty** and the reviewer writes it — which is the honest
    division of labour: this provider can find what was said, and only a
    person who was there can say what the meeting was about.

    An empty body is also what makes the review screen obviously a draft.
    """

    name = "local"
    model = "extractive"
    sends_text_offsite = False

    def draft(self, segments, *, language: str) -> rules.Drafted:
        found: list[dict] = []

        for index, _start_ms, text, _speaker in segments:
            kind = cues.kind_of(text)
            if kind is None:
                continue
            found.append(
                {
                    "kind": kind,
                    "text": text,
                    "source_index": index,
                    "responsible_name": (
                        cues.responsible_in(text) if kind == rules.ACTION else ""
                    ),
                }
            )

        if not found:
            raise NothingToDraft("no sentence in this transcript announces itself")

        items, uncited = rules.resolve(found, segment_count=len(segments))
        if not items:
            # Cannot happen with this provider — every citation is a real
            # index — and is handled rather than asserted, because the
            # next provider in this map will not have that property.
            raise NothingToDraft("nothing survived the citation check")

        return rules.Drafted(
            body="",
            items=items,
            provider=self.name,
            model=self.model,
            language=language,
            uncited=uncited,
        )


#: Every engine this server knows how to draft with.
#:
#: One entry. See the module docstring on why a language model is
#: deliberately absent rather than stubbed, and why that absence is R5,
#: R13 and R49 rather than an oversight.
PROVIDERS: dict[str, type] = {ExtractiveDrafter.name: ExtractiveDrafter}


def provider() -> MinutesProvider:
    """The configured drafter.

    An unknown name is a configuration mistake and fails here rather than
    falling back: a server quietly summarising meetings with something
    other than what it was told to use is worse than one that says it
    cannot.
    """
    configured = getattr(
        settings, "LIFEPILOT_MINUTES_PROVIDER", ExtractiveDrafter.name
    )
    built = PROVIDERS.get(configured)
    if built is None:
        raise MinutesUnavailable()
    return built()


# --- the job --------------------------------------------------------------


@register(Kind.MINUTES)
def draft_the_minutes(job) -> None:
    """Draft one meeting's minutes. Idempotent, owner-scoped, and quiet.

    The four obligations from `jobs/registry.py`:

    **Idempotent.** Minutes that already exist are left alone, and an
    **approved** set is never touched at all — a note has been made from
    it and people may have acted on it. Checked by looking for the output,
    not by trusting a state.

    **Owner-scoped.** The recording is found through `job.owner_id`, so a
    job carrying somebody else's `target_id` finds nothing rather than
    summarising their meeting into this account's minutes.

    **Loud about failure, in a code.** `JobFailed` carries a refusal code
    and the edge words it in the reader's language.

    **Quiet.** Counts and a duration. Not a word of the minutes, and not a
    word of the transcript.
    """
    recording = _recording_for(job)
    if recording is None:
        log.info("Job %s: the recording is gone; nothing to draft", job.pk)
        return

    existing = Minutes.objects.owned_by(job.owner_id).filter(
        recording=recording
    ).first()
    if existing is not None:
        # Already drafted. An approved set especially: re-drafting one
        # would replace text somebody signed off and a note was made
        # from, which is the one thing this job must never do.
        log.info("Job %s: minutes already exist; nothing to do", job.pk)
        return

    transcript = Transcript.objects.filter(recording=recording).first()
    if transcript is None:
        # Nothing to summarise. A failure rather than a silent return:
        # somebody asked for this and is waiting for an answer.
        raise JobFailed("meetings.minutes.no_transcript")

    rows = list(
        TranscriptSegment.objects.filter(transcript=transcript).order_by("index")
    )
    if not rows:
        raise JobFailed("meetings.minutes.no_transcript")

    segments = [
        (one.index, one.start_ms, encrypted.said(one), one.speaker_label)
        for one in rows
    ]

    engine = provider()
    started = time.monotonic()

    try:
        drafted = engine.draft(segments, language=transcript.language)
    except MinutesUnavailable as unavailable:
        raise JobFailed(unavailable.code, **unavailable.params) from None
    except NothingToDraft as nothing:
        # The *job* succeeded — it read the transcript and the answer is
        # "there are no minutes in this" — and retrying will not help.
        # Nothing is written, so `GET /minutes/` answers 404 and the
        # client can tell this apart from a failure.
        log.info("Job %s: nothing to draft (%s)", job.pk, nothing)
        return
    except Exception:
        # Unknown cause, so another attempt is worth making — the one
        # shape of failure in this handler that is not a statement about
        # the transcript.
        log.exception("Job %s: drafting failed", job.pk)
        raise JobInterrupted("meetings.minutes.failed") from None

    written = _store(recording, transcript, drafted, rows)
    _charge(job, engine, len(rows))

    log.info(
        "Job %s: drafted %d item(s) from %d segment(s) with %s in %.1fs"
        " (%d uncited and dropped)",
        job.pk,
        written.items.count(),
        len(rows),
        engine.name,
        time.monotonic() - started,
        drafted.uncited,
    )


def _store(recording, transcript, drafted, rows) -> Minutes:
    """Write the minutes and their items, all of it or none of it.

    One transaction, because a set of minutes claiming five decisions with
    two rows behind it is worse than no minutes: a reader would act on
    what they could see and never learn the rest were lost.

    The segment index each item cites is turned into a **row** here, which
    is the one place that translation happens — `minutes.resolve` has
    already guaranteed the index is real, so this cannot raise a
    `KeyError` on a well-behaved path, and `.get` is used anyway because a
    provider is not a well-behaved path by assumption.
    """
    by_index = {one.index: one for one in rows}

    def _sealed_body(text: str) -> dict:
        cipher, key_id = encrypted.write(text)
        return {"body_cipher": cipher, "body_key_id": key_id, "body": ""}

    def _sealed_item(text: str, name: str) -> dict:
        text_cipher, text_key = encrypted.write(text)
        name_cipher, name_key = encrypted.write(name)
        return {
            "text_cipher": text_cipher,
            "text_key_id": text_key,
            "text": "",
            "responsible_cipher": name_cipher,
            "responsible_key_id": name_key,
            "responsible_name": "",
        }


    with transaction.atomic():
        written = Minutes.objects.create_for(
            recording.owner_id,
            recording=recording,
            state=rules.DRAFT,
            **_sealed_body(drafted.body),
            provider=drafted.provider,
            model=drafted.model,
            language=drafted.language or transcript.language,
            generated_at=timezone.now(),
        )

        per_kind: dict[str, int] = {}
        made = []
        for item in rules.ordered(drafted.items):
            segment = by_index.get(item.source_index)
            if segment is None:  # pragma: no cover - resolve guarantees this
                continue
            position = per_kind.get(item.kind, 0)
            per_kind[item.kind] = position + 1
            made.append(
                MinutesItem(
                    minutes=written,
                    kind=item.kind,
                    **_sealed_item(item.text, item.responsible_name),
                    due_on=item.due_on,
                    state=item.state,
                    source_segment=segment,
                    index=position,
                )
            )
        MinutesItem.objects.bulk_create(made)

    return written


def _charge(job, engine, segment_count: int) -> None:
    """Record what this cost, in segments of transcript.

    Not minutes of audio: a drafting provider reads the transcript, not
    the recording, so its length is what it is billed for. See
    `COST_IS_SEGMENTS`.
    """
    job.provider = engine.name
    job.cost_units = segment_count
    job.save(update_fields=["provider", "cost_units"])


def _recording_for(job) -> Recording | None:
    """The recording this job is about, reached through its owner."""
    if job.target_kind != "recording" or not job.target_id:
        return None
    return (
        Recording.objects.owned_by(job.owner_id)
        .filter(pk=job.target_id, deleted_at__isnull=True)
        .first()
    )

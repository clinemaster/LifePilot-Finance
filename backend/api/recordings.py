"""The Smart Meeting Recorder over HTTP — recordings and transcripts.

Phase 2 Stage 9. Thin, like every other view module here: it parses, calls
`meetings`, and turns the result into JSON. It holds no SQL, no arithmetic
and no rule about what a recording *is* — `meetings.consent`,
`meetings.languages`, `meetings.segments` and `meetings.limits` hold those,
and none of the four imports Django so they can be tested as tables.

## There is no endpoint that starts recording, and there must never be one

The directive on Module C prohibits covert recording, and §8.6 implements
that as four things rather than a checkbox. The fourth is an **absence**:
*no background start, no scheduled start, and no API that begins a
recording.* Capture starts from a tap on a phone and from nowhere else.

`POST /recordings/` registers a recording the device has already made or is
making. It opens no microphone, because there is no microphone here. That
absence is a thing to keep rather than a feature to add later, and
`tests/test_api_recordings.py` is where it is kept: it reads this module's
own URL table and fails on a path that looks like a start.

## Consent is the first thing every create does

Before the title, before the language, before anything. A recording cannot
exist without an acknowledged notice — `consent_acknowledged_at` is `NOT
NULL` with no default, so this is enforced twice over, in the view for a
sentence somebody can read and in the schema because *a schema constraint
outlives a UI intention*.

The server stamps the time. A client-supplied one would let a recording
claim consent was given last March, and evidence written by the party being
evidenced is not evidence.

## Transcription is explicit, costed and polled

`POST .../transcribe/` is the only thing that ever starts it. Confirming an
upload does not, exactly as with OCR, and for a stronger reason: ninety
minutes of audio is ninety minutes of billing (**R5**). The answer is a
**202** with a job reference, because the answer is not ready and holding
the request open for twenty minutes of Whisper would be pretending
otherwise.

`cost_units` on the job is **minutes of audio**, which is what makes
*"expensive AI operations explicit and controllable by the user"*
measurable rather than a sentiment.

## Another account's recording is a 404

Never a 403, which would confirm it exists. `Recording.objects` has no
unscoped accessor, so a lookup is `owned_by(request.user)` or it raises.

## What is logged

That a recording was registered, that transcription was asked for, and
counts. **Never a transcript, never a segment, never a title.** A meeting
holds other people's words, which makes this the strictest case of a rule
this project already had.
"""

from __future__ import annotations

import logging

from rest_framework import serializers
from rest_framework import status as http
from rest_framework.response import Response
from rest_framework.views import APIView

from audit import trail
from audit.models import Event
from jobs import queue
from jobs.models import Kind, ProcessingJob, State
from lifepilot_api import quota, storage
from lifepilot_api.storage import StorageRefused
from meetings import encrypted
from django.db import transaction as db_transaction
from django.db.models import Q

from meetings import consent, languages, limits, overview, revisions
from meetings import minutes as minutes_rules
from meetings import search as meeting_search
from meetings import transcribe
from jobs.registry import JobFailed
from meetings import segments
from meetings import status as meeting_status
from meetings.models import (
    Recording,
    Source,
    Transcript,
    TranscriptSegment,
    TranscriptionState,
    UploadState,
)

from . import language
from .errors import detail, refusal, refused
from .jobs_views import payload as jobs_payload
from .serializers import Refusing, validated as _read
from .views import BadRequest, _date_param, _int_param

log = logging.getLogger(__name__)

#: What a list page holds, and the most it may be asked for.
DEFAULT_LIMIT = 50
MAX_LIMIT = 200

#: How many segments one transcript request returns.
#:
#: Bigger than a document page because a transcript is read as a whole: a
#: client scrolling a ninety-minute meeting in fifty-segment pages would
#: make twenty-five requests to draw one screen's worth of scrollbar.
SEGMENT_LIMIT = 500
MAX_SEGMENT_LIMIT = 2_000

#: How a list may be ordered. An unrecognised value is a 400, not silence.
ORDERINGS = {
    "-started_at": ("-started_at", "-id"),
    "started_at": ("started_at", "id"),
    "-created_at": ("-created_at", "-id"),
    "created_at": ("created_at", "id"),
    "title": ("title", "id"),
    "-title": ("-title", "-id"),
}


# --- payloads -------------------------------------------------------------


def recording_payload(recording: Recording, *, transcript=None, minutes=None) -> dict:
    """One recording, with every derived value computed here.

    Rule 1 generalised, which in this feature means `duration_ms` is the
    server's figure and the app formats it. A Dart file dividing
    milliseconds into minutes and seconds is laying out a label, which is
    allowed; one deciding from two timestamps how long a meeting was is
    not.

    `consent_acknowledged_at` is **in the payload**. It is the owner's own
    evidence about their own recording, and a column that exists to be
    shown is a column a client can read.
    """
    return {
        "id": recording.pk,
        "title": recording.title,
        "description": recording.description,
        "source": recording.source,
        "started_at": recording.started_at.isoformat(timespec="seconds"),
        # Null where nobody said, which is every row written before Phase M
        # and every meeting still running. Deliberately not derived from
        # `started_at + duration_ms` -- see `models.Recording.ended_at` on
        # why the audio's length is not the meeting's.
        "ended_at": (
            recording.ended_at.isoformat(timespec="seconds")
            if recording.ended_at
            else None
        ),
        "duration_ms": recording.duration_ms,
        # Null when the container did not say — see `meetings/audio.py`.
        # On the payload so a client can tell a measured length from a
        # declared one, which is the difference between a figure and a
        # claim.
        "measured_duration_ms": recording.measured_duration_ms,
        "language_hint": recording.language_hint,
        "consent_acknowledged_at": recording.consent_acknowledged_at.isoformat(
            timespec="seconds"
        ),
        # The audio: whether there is any, what it is, and how big. No key
        # — a storage key is the server's business and a client that held
        # one would be a client that could be asked for one.
        "has_audio": recording.has_audio,
        "upload_state": recording.upload_state,
        "content_type": recording.content_type,
        "byte_size": recording.byte_size,
        "checksum_sha256": recording.checksum_sha256,
        "transcription_state": recording.transcription_state,
        # Phase M, section 4. What the device says it is doing, and the
        # one status a client should actually show -- `status` is
        # **derived** from the three state columns plus the two
        # timestamps, by `meetings/status.py`, which is the only thing
        # that decides. A client showing anything else is reading a column
        # that answers a narrower question than it looks like it does.
        "capture_state": recording.capture_state,
        "status": recording.status,
        "archived_at": (
            recording.archived_at.isoformat(timespec="seconds")
            if recording.archived_at
            else None
        ),
        # A summary rather than the segments: a list of recordings must not
        # carry a thousand segments per row.
        "transcript": transcript_summary(transcript) if transcript else None,
        # The same again for the minutes, added in Stage 11 because a list
        # that cannot say *these are signed off* makes somebody open every
        # row to find out. Counts and state, never the items — a page of
        # recordings must not carry forty items per row either.
        "minutes": minutes_summary(minutes) if minutes else None,
        "created_at": recording.created_at.isoformat(timespec="seconds"),
        "updated_at": recording.updated_at.isoformat(timespec="seconds"),
        "deleted_at": (
            recording.deleted_at.isoformat(timespec="seconds")
            if recording.deleted_at
            else None
        ),
    }


def transcript_summary(transcript: Transcript) -> dict:
    """What a list row needs to know about a transcript. Not the words."""
    return {
        "id": transcript.pk,
        "language": transcript.language,
        "provider": transcript.provider,
        "has_speaker_labels": transcript.has_speaker_labels,
        "was_truncated": transcript.was_truncated,
        "segment_count": transcript.segment_count,
        "character_count": transcript.character_count,
        "confidence": transcript.confidence,
        "was_edited": transcript.was_edited,
        # Phase M. Which engine's words these are, and whether the audio
        # left this server to produce them. On the summary rather than
        # only on the provider's name, because *was this meeting sent
        # somewhere* is a question about the transcript a reader should
        # not have to look a provider name up in a table to answer.
        "sends_file_offsite": _offsite(transcript.provider),
        "created_at": transcript.created_at.isoformat(timespec="seconds"),
        "edited_at": (
            transcript.edited_at.isoformat(timespec="seconds")
            if transcript.edited_at
            else None
        ),
    }


def speaker_names(recording) -> dict[str, str]:
    """What the owner calls each voice in [recording], by label.

    Decrypted here, which is where every other value in this module is
    decrypted and the only place a transcript is read out to a client.
    Empty for a recording nobody has named anybody in, which is most of
    them.
    """
    from meetings.models import SpeakerAlias

    return {
        alias.label: encrypted.speaker(alias)
        for alias in SpeakerAlias.objects.filter(recording=recording)
    }


def _offsite(provider_name: str) -> bool:
    """Whether the engine that produced a transcript sends audio away.

    Read from the seam's own `PROVIDERS` map rather than from a list here,
    so a provider added later is answered for without anybody remembering
    this function exists. Unknown names answer **False**, which is the
    honest reading: every transcript written before Phase M came from
    `local`, and a name this build does not know is a transcript from a
    server we cannot speak for.
    """
    from meetings.transcribe import PROVIDERS

    built = PROVIDERS.get(provider_name)
    if built is None:
        return False
    return bool(getattr(built, "sends_file_offsite", False))


def minutes_summary(minutes) -> dict:
    """What a list row needs to know about a set of minutes.

    Phase 2 Stage 11. Deliberately **not** `minutes_views.minutes_payload`,
    which carries every item and its citation: that is what a review screen
    needs and forty times more than a list row does.

    Importing the counts from there rather than recomputing them, because
    *how many actions are still open* is one question with one answer, and
    this module having its own version of it is the duplication Rule 1 is
    about.
    """
    from .minutes_views import _counts

    rows = list(minutes.items.all())

    return {
        "id": minutes.pk,
        "state": minutes.state,
        "provider": minutes.provider,
        "language": minutes.language,
        "counts": _counts(rows),
        "generated_at": minutes.generated_at.isoformat(timespec="seconds"),
        "approved_at": (
            minutes.approved_at.isoformat(timespec="seconds")
            if minutes.approved_at
            else None
        ),
        "note_id": minutes.note_id,
    }


def segment_payload(segment: TranscriptSegment, *, speakers: dict | None = None) -> dict:
    """One stretch of somebody talking.

    `index` and not the database id, because that is how a client addresses
    it back — `PATCH /transcripts/{id}/segments/{index}/` — and a client
    holding two identifiers for one row will eventually send the wrong one.
    """
    return {
        "index": segment.index,
        "start_ms": segment.start_ms,
        "end_ms": segment.end_ms,
        "duration_ms": segment.duration_ms,
        "speaker_label": segment.speaker_label,
        # Decrypted here, which is the only place a transcript is read
        # out to a client. `encrypted.said` is the one place that knows
        # how (Stage 15).
        "text": encrypted.said(segment),
        "is_edited": segment.is_edited,
        # Phase M, section 6. Whether the words have settled. Always true
        # for an uploaded transcript -- nothing in one was ever
        # provisional -- and meaningful only on a live one.
        "is_final": segment.is_final,
        # What the owner calls this voice, where they have said. Blank
        # rather than absent, so a client has one shape to render; the
        # label is still there beside it, because an alias is the owner's
        # note about a label and never a replacement for it.
        "speaker_name": speakers.get(segment.speaker_label, "") if speakers else "",
    }


# --- what a client may send -----------------------------------------------


class RecordingWrite(Refusing):
    """Registering a recording, or renaming one.

    `consent_acknowledged` is a **flag** and not a timestamp — see
    `meetings/consent.py` on why the server stamps the time. It is
    deliberately not `required` here: a missing one and a `false` one are
    the same refusal, and `consent.stamp` words it once.
    """

    title = serializers.CharField(
        max_length=limits.MAX_TITLE, required=False, allow_blank=True
    )
    description = serializers.CharField(
        max_length=limits.MAX_DESCRIPTION, required=False, allow_blank=True
    )
    source = serializers.ChoiceField(choices=Source.choices, required=False)
    started_at = serializers.DateTimeField(required=False)
    ended_at = serializers.DateTimeField(required=False, allow_null=True)
    duration_ms = serializers.IntegerField(required=False, min_value=0)
    language_hint = serializers.CharField(max_length=8, required=False, allow_blank=True)

    #: Phase M, section 4. What the device says it is doing. A
    #: `CharField` checked against `status.CAPTURE_STATES` rather than a
    #: `ChoiceField`, so the refusal is this product's own coded sentence
    #: in the reader's language instead of DRF's English list -- the rule
    #: `api/serializers.py` exists to enforce.
    capture_state = serializers.CharField(
        max_length=16, required=False, allow_blank=True
    )

    #: Filing a meeting away, or taking it back out. A flag and not a
    #: timestamp, for `consent_acknowledged`'s reason: the server stamps
    #: the time, because a client that chose it could file a meeting away
    #: last year.
    archived = serializers.BooleanField(required=False)

    #: Deliberately **not** `BooleanField`, and this is the one place in
    #: the module where the choice of field is load-bearing.
    #:
    #: DRF's `BooleanField` is generous: it reads `"False"`, `0` and `"no"`
    #: as false and a good deal else as true, which is a second, hidden
    #: copy of the rule in `meetings/consent.py` — and the two would
    #: eventually disagree about whether somebody consented. `JSONField`
    #: passes the value through as the client sent it (a JSON `true`, or
    #: the string `"true"` from a form-encoded client) and `consent.given`
    #: is the only thing that decides. It is also why `given` is not
    #: `bool(...)`: the string `"false"` is truthy in Python, and a client
    #: sending it would have its user recorded having declined.
    consent_acknowledged = serializers.JSONField(required=False)


class AudioTicketWrite(Refusing):
    """Asking for somewhere to put the audio.

    `duration_ms` is **required**, unlike a document file's figures. It is
    the whole of this stage's acceptance gate: a ninety-minute ceiling is
    only useful if it is checked *before* 150 MB crosses a mobile
    connection, and at ticket time the only thing that knows the length is
    the client that recorded it.
    """

    content_type = serializers.CharField(max_length=60)
    byte_size = serializers.IntegerField(min_value=1)
    duration_ms = serializers.IntegerField(min_value=1)
    checksum_sha256 = serializers.CharField(
        max_length=64, required=False, allow_blank=True
    )


class SegmentWrite(Refusing):
    """Correcting one segment.

    Text only. The times are the audio's and a person editing a word did
    not change when it was said — a client that could move a timestamp
    could make a citation point at the wrong sentence, which is the one
    thing Stage 10's `source_segment_id` exists to prevent.
    """

    text = serializers.CharField(max_length=limits.MAX_SEGMENT_CHARACTERS + 1)


# --- helpers --------------------------------------------------------------




def _mine(request):
    """This account's recordings, not in the bin."""
    return Recording.objects.owned_by(request.user).filter(deleted_at__isnull=True)


def _mine_including_deleted(request):
    return Recording.objects.owned_by(request.user)


def _found(request, pk: int, *, include_deleted: bool = False):
    rows = _mine_including_deleted(request) if include_deleted else _mine(request)
    return rows.filter(pk=pk).first()


def _transcripts_for(recordings) -> dict[int, Transcript]:
    """One query for a page's transcripts, not one per row."""
    ids = [recording.pk for recording in recordings]
    if not ids:
        return {}
    return {
        transcript.recording_id: transcript
        for transcript in Transcript.objects.filter(recording_id__in=ids)
    }


def _minutes_for(request, recordings) -> dict:
    """One query for a page's minutes, with their items prefetched.

    `prefetch_related` because `minutes_summary` counts the items: without
    it a page of fifty recordings is fifty-one queries, which is the
    `_counts` version of the N+1 the transcripts above avoid.
    """
    ids = [recording.pk for recording in recordings]
    if not ids:
        return {}

    from meetings.models import Minutes

    return {
        minutes.recording_id: minutes
        for minutes in Minutes.objects.owned_by(request.user)
        .filter(recording_id__in=ids, deleted_at__isnull=True)
        .prefetch_related("items")
    }


def _audit(event: str, request, target_id: object, *, kind: str = "recording") -> None:
    trail.record(
        event,
        user_id=request.user.pk,
        target_kind=kind,
        target_id=target_id,
        request=request,
    )


def _default_title(started_at) -> str:
    """What to call a recording nobody named.

    A date and a time, in ISO order, because this is an **identifier** and
    not a sentence: a localised "Mkutano wa 9 Desemba" would be a word
    written by the server, which is the one thing `LOCALIZATION.md` says an
    interface may not do. The app is free to draw something friendlier from
    `started_at`, which is on the payload for exactly that.
    """
    return f"Meeting {started_at.date().isoformat()} {started_at.strftime('%H:%M')}"


def _daily_limit() -> int:
    from django.conf import settings as django_settings

    return int(getattr(django_settings, "LIFEPILOT_TRANSCRIPTION_DAILY_LIMIT", 10))


def _transcriptions_today(owner) -> int:
    """How many transcriptions this account has asked for since midnight.

    Counted from the job table rather than a column somebody has to keep,
    the same way OCR's allowance and the assistant's are counted. A cost
    ceiling, not a product tier — and a much lower number than OCR's fifty,
    because a transcription is minutes of billing where a reading is
    seconds of CPU.
    """
    from datetime import timedelta

    from django.utils import timezone as django_timezone

    midnight = django_timezone.localtime().replace(
        hour=0, minute=0, second=0, microsecond=0
    )
    return (
        ProcessingJob.objects.owned_by(owner)
        .filter(kind=Kind.TRANSCRIPTION, requested_at__gte=midnight)
        .filter(requested_at__lt=midnight + timedelta(days=1))
        .count()
    )


# --- filtering by the status a row shows ----------------------------------

#: No audio, in either spelling a column can hold it.
_NO_AUDIO = Q(storage_key__isnull=True) | Q(storage_key="")


def _status_clause(status: str) -> Q:
    """The rows whose derived status is [status].

    Release 2 Phase P, §3. **This is a second expression of
    `meetings.status.of` and that is the thing to be careful about.** It
    exists because the first one is a Python function over one row, and a
    list endpoint has to filter and paginate in SQL — deriving a status
    for every row to count a page would be the summary endpoint's
    trade-off, which is wrong for a list that may be long.

    What makes the duplication safe is not care, which is what the
    docstring would have said: it is
    `tests/test_api_recordings.py::TestFilteringByStatus`, which builds a
    row for **every combination** of the three state columns and both
    flags, asks for each status in turn, and fails unless the ids that
    come back are exactly the rows whose payload says that status. A
    clause that drifts from `of()` fails that test rather than quietly
    hiding somebody's meeting from a filter.

    The clauses are in `of()`'s order and each later one excludes every
    earlier one, because `of()` returns on the first match and a `WHERE`
    clause has no first.
    """
    live = Q(deleted_at__isnull=True, archived_at__isnull=True)
    recording = Q(capture_state=meeting_status.RECORDING)
    draft = Q(capture_state=meeting_status.DRAFT) & _NO_AUDIO

    # What is left once capture has had its say.
    settled = live & ~recording & ~draft
    orphaned = Q(upload_state=UploadState.ORPHANED)
    ticketed = Q(upload_state=UploadState.TICKETED)
    uploaded = settled & ~orphaned & ~ticketed

    return {
        meeting_status.DELETED: Q(deleted_at__isnull=False),
        meeting_status.ARCHIVED: Q(deleted_at__isnull=True)
        & Q(archived_at__isnull=False),
        meeting_status.RECORDING: live & recording,
        meeting_status.DRAFT: live & ~recording & draft,
        meeting_status.UPLOADING: settled & ~orphaned & ticketed,
        meeting_status.PROCESSING: uploaded
        & Q(transcription_state__in=("queued", "running")),
        meeting_status.FAILED: (settled & orphaned)
        | (uploaded & Q(transcription_state=TranscriptionState.FAILED)),
        meeting_status.COMPLETED: uploaded
        & ~Q(
            transcription_state__in=(
                "queued",
                "running",
                TranscriptionState.FAILED,
            )
        ),
    }[status]


# --- the endpoints --------------------------------------------------------


class RecordingList(APIView):
    """`GET` and `POST /api/v1/recordings/`.

    `POST` registers a recording. It does **not** start one — see the
    module docstring — and it refuses without an acknowledged consent
    notice before it looks at anything else.
    """

    def get(self, request):
        params = request.query_params
        try:
            limit = _int_param(
                params, "limit", DEFAULT_LIMIT, minimum=1, maximum=MAX_LIMIT
            )
            offset = _int_param(params, "offset", 0, minimum=0, maximum=1_000_000)
        except BadRequest as error:
            return refused(request, error)

        include_deleted = params.get("include_deleted", "").lower() in (
            "1",
            "true",
            "yes",
        )
        # Asking for the bin *is* asking to see it. Without this the two
        # parameters contradict each other and the answer is an empty list
        # for a filter the client was offered — and it is decided here,
        # where the queryset is chosen, rather than later: replacing
        # `rows` further down would discard whichever filters had already
        # been applied to it.
        if (params.get("status") or "").strip().lower() == meeting_status.DELETED:
            include_deleted = True
        rows = _mine_including_deleted(request) if include_deleted else _mine(request)
        unfiltered_total = rows.count()

        hint = params.get("language_hint")
        if hint:
            if not languages.is_valid(hint):
                return refusal(
                    request, "language_hint", "meetings.language.unknown", hint=hint
                )
            rows = rows.filter(language_hint=hint.strip().lower())

        state = params.get("transcription_state")
        if state:
            if state not in TranscriptionState.values:
                return refusal(request, "transcription_state", "field.invalid")
            rows = rows.filter(transcription_state=state)

        # Release 2 Phase P, §3. The **derived** status, which is what a
        # row shows and therefore what somebody filtering a list means.
        # `transcription_state` above is kept: it is a narrower question
        # and a client from before this phase asks it.
        wanted = (params.get("status") or "").strip().lower()
        if wanted:
            if wanted not in meeting_status.STATUSES:
                return refusal(
                    request,
                    "status",
                    "meetings.status.unknown",
                    status=wanted,
                    options=", ".join(meeting_status.STATUSES),
                )
            rows = rows.filter(_status_clause(wanted))

        # Release 2 Phase P, §3. Two half-open bounds on **`started_at`**,
        # which is when the meeting happened rather than when its row was
        # written — the second is an audit fact and the first is the one
        # somebody is looking for.
        #
        # A date and not a time: a filter offered as *from* and *to* in a
        # sheet with a date picker cannot express an hour, and accepting
        # one here would be an interface the app has no way to use.
        # `started_before` is **inclusive of its whole day**, because a
        # person who picks the 5th means the 5th.
        try:
            after = _date_param(params, "started_after")
            before = _date_param(params, "started_before")
        except BadRequest as error:
            return refused(request, error)

        if after is not None:
            rows = rows.filter(started_at__date__gte=after)
        if before is not None:
            rows = rows.filter(started_at__date__lte=before)

        # Release 2 Phase Q, §10: *filters for … outstanding action items*.
        #
        # A `WHERE` clause over a **state**, which is in the clear — the
        # words of an action are encrypted and its state is not, which is
        # what makes this one of §10's filters the database can answer.
        outstanding = (params.get("open_actions") or "").lower() in (
            "1",
            "true",
            "yes",
        )
        if outstanding:
            rows = rows.filter(
                minutes__items__kind=minutes_rules.ACTION,
                minutes__items__state=minutes_rules.OPEN,
            ).exclude(
                minutes__items__review=minutes_rules.REJECTED
            ).distinct()

        search = (params.get("search") or "").strip()
        if search:
            # The title only. A transcript is **not** searched here, and
            # that is deliberate for this stage: searching one means
            # deciding how a hit is shown, which means quoting somebody
            # else's words in a list. Stage 10 or later, with that thought
            # done properly.
            for word in search.split():
                rows = rows.filter(title__icontains=word)

        ordering = (params.get("ordering") or "-started_at").strip()
        if ordering not in ORDERINGS:
            return refusal(
                request,
                "ordering",
                "query.ordering.unknown",
                order=ordering,
                options=", ".join(sorted(ORDERINGS)),
            )

        count = rows.count()
        page = list(rows.order_by(*ORDERINGS[ordering])[offset : offset + limit])
        transcripts = _transcripts_for(page)
        drafted = _minutes_for(request, page)

        return Response(
            {
                "count": count,
                "total_count": unfiltered_total,
                "limit": limit,
                "offset": offset,
                "next_offset": (offset + limit) if offset + limit < count else None,
                "results": [
                    recording_payload(
                        recording,
                        transcript=transcripts.get(recording.pk),
                        minutes=drafted.get(recording.pk),
                    )
                    for recording in page
                ],
            }
        )

    def post(self, request):
        from django.utils import timezone

        sent = _read(RecordingWrite, request)

        # **First.** Before the title, before the language, before the
        # count. A recording that was going to be refused for want of
        # consent must not be refused for anything else first, because the
        # client would fix the other thing and try again.
        try:
            acknowledged_at = consent.stamp(
                sent.get("consent_acknowledged"), now=timezone.now()
            )
        except consent.ConsentRequired as required:
            return refusal(request, required.field, required.code)

        hint = sent.get("language_hint")
        if hint and not languages.is_valid(hint):
            return refusal(
                request, "language_hint", "meetings.language.unknown", hint=hint
            )

        held = Recording.objects.owned_by(request.user).count()
        if held >= limits.MAX_RECORDINGS_PER_ACCOUNT:
            return refusal(
                request,
                "title",
                "meetings.recording.too_many",
                count=limits.MAX_RECORDINGS_PER_ACCOUNT,
            )

        # Phase M. Checked here rather than by a `ChoiceField`, so the
        # sentence is this product's own and comes back in the language
        # that asked -- `api/serializers.py`'s rule.
        capture = (sent.get("capture_state") or "").strip().lower()
        if capture and not meeting_status.is_capture_state(capture):
            return refusal(
                request, "capture_state", "meetings.capture.unknown", state=capture
            )

        started_at = sent.get("started_at") or timezone.now()
        title = (sent.get("title") or "").strip() or _default_title(started_at)

        recording = Recording.objects.create_for(
            request.user,
            title=title,
            description=(sent.get("description") or "").strip(),
            source=sent.get("source") or Source.DEVICE,
            started_at=started_at,
            ended_at=sent.get("ended_at"),
            duration_ms=int(sent.get("duration_ms") or 0),
            language_hint=languages.normalised(hint),
            consent_acknowledged_at=acknowledged_at,
            # A client that says nothing is a client from before this
            # phase, and `captured` is the truth about what those send:
            # they register a recording they have already finished making.
            capture_state=capture or meeting_status.DEFAULT_CAPTURE,
        )

        _audit(Event.RECORDING_CREATED, request, recording.pk)
        # The id and the consent stamp. Never the title: a meeting's name
        # says who was in it.
        log.info(
            "recording %s registered (%s, consent at %s)",
            recording.pk,
            recording.source,
            acknowledged_at.isoformat(timespec="seconds"),
        )

        return Response(
            recording_payload(recording), status=http.HTTP_201_CREATED
        )


class RecordingSummary(APIView):
    """`GET /api/v1/recordings/summary/`.

    Release 2 Phase P, §3. The four figures the app's meetings section
    shows above its list, and the breakdown by derived status behind them.

    **The engine's rule applies even though these are not money.** A
    figure a screen shows is calculated by the server, and the arithmetic
    is `meetings.overview.summarise` — which imports no Django and is
    tested as a table. This view reads four columns per row and hands them
    over.

    It deliberately takes **no filter parameters**. A total that moved
    when somebody typed in the search box would not be a total, and §3
    asks for *how many meetings there are*, not *how many match*. The list
    endpoint already says how many matched, in `count` beside
    `total_count`.
    """

    def get(self, request):
        rows = _mine(request).values(
            "capture_state",
            "upload_state",
            "transcription_state",
            "storage_key",
            "archived_at",
            "duration_ms",
        )

        return Response(
            overview.summarise(
                {
                    # `has_audio` and `is_archived` are properties on the
                    # model and this is a `values()` query, which does not
                    # build one. Spelled out here rather than dropping to
                    # instances for two booleans: a list page of full
                    # `Recording` objects to count them is the shape that
                    # makes a summary endpoint slower than the list it
                    # summarises.
                    "capture_state": row["capture_state"],
                    "upload_state": row["upload_state"],
                    "transcription_state": row["transcription_state"],
                    "has_audio": bool(row["storage_key"]),
                    "is_archived": row["archived_at"] is not None,
                    "is_deleted": False,
                    "duration_ms": row["duration_ms"],
                }
                for row in rows
            )
        )


class RecordingSearch(APIView):
    """`GET /api/v1/recordings/search/?q=…`.

    Release 2 Phase Q, §10: search across meeting titles, transcript
    content, speaker names, topics, decisions and action items.

    ## Why this is not the list endpoint with another parameter

    Because of what it costs. Everything §10 asks to search except the
    title is **encrypted at rest**, so none of it can be a `WHERE` clause
    — the words have to be decrypted before they can be matched, which is
    the exact inverse of a note's body being in the clear so that search
    can work (D128).

    That makes this the most expensive read in the product: one decrypt
    per segment, per item, per alias, for every meeting it considers. The
    ordinary list is asked for on every screen and has to stay cheap, so
    the cost lives behind its own path where a reader of `urls.py` can see
    it.

    ## What bounds it

    `MAX_MEETINGS` meetings, newest first, and `limits.MAX_SEGMENTS_READ`
    segments within each. Both are stated in the response — `considered`
    and `complete` — because a search that silently stopped looking would
    answer *not found* about a meeting that is there, which is the one
    answer a search must never give wrongly.

    A narrower `status`, `language_hint` or date filter makes it cheaper
    *and* more complete: fewer meetings considered means fewer of them cut
    off by the ceiling.

    ## Ownership

    `_mine(request)` is `Recording.objects.owned_by`, the manager with no
    unscoped accessor, and everything else is reached through it — the
    transcript through the recording, the items through the minutes, the
    aliases through the recording. §10's *all search results must enforce
    user ownership* is therefore structural rather than a filter this view
    remembers to apply.
    """

    #: How many meetings one search reads.
    #:
    #: Fifty, which at D72's ceiling is a great deal of decryption, and
    #: the figure is here rather than in `limits.py` because it is about
    #: **this request's** budget and not about what a meeting may be.
    MAX_MEETINGS = 50

    #: How many segments of one meeting are read.
    #:
    #: A ninety-minute meeting is of the order of a thousand segments, and
    #: fifty of those is fifty thousand decrypts for one keystroke. Two
    #: hundred is the first part of each meeting, which is where a title
    #: and an agenda are, and `complete` says when a meeting was cut off.
    MAX_SEGMENTS = 200

    def get(self, request):
        wanted = meeting_search.terms(request.query_params.get("q"))
        if not wanted:
            # Not a refusal: an empty search box is not a mistake, and a
            # 400 here would make a client have to special-case the state
            # every search screen starts in.
            return Response(
                {
                    "query": "",
                    "results": [],
                    "count": 0,
                    "considered": 0,
                    "complete": True,
                }
            )

        rows = _mine(request)

        hint = request.query_params.get("language_hint")
        if hint:
            if not languages.is_valid(hint):
                return refusal(
                    request, "language_hint", "meetings.language.unknown", hint=hint
                )
            rows = rows.filter(language_hint=hint.strip().lower())

        wanted_status = (request.query_params.get("status") or "").strip().lower()
        if wanted_status:
            if wanted_status not in meeting_status.STATUSES:
                return refusal(
                    request,
                    "status",
                    "meetings.status.unknown",
                    status=wanted_status,
                    options=", ".join(meeting_status.STATUSES),
                )
            rows = rows.filter(_status_clause(wanted_status))

        try:
            after = _date_param(request.query_params, "started_after")
            before = _date_param(request.query_params, "started_before")
        except BadRequest as error:
            return refused(request, error)
        if after is not None:
            rows = rows.filter(started_at__date__gte=after)
        if before is not None:
            rows = rows.filter(started_at__date__lte=before)

        page = list(rows.order_by("-started_at")[: self.MAX_MEETINGS])
        complete = rows.count() <= self.MAX_MEETINGS

        found = []
        for recording in page:
            hit, whole = self._look(recording, wanted)
            complete = complete and whole
            if hit is None:
                continue
            found.append(
                {
                    "recording": recording_payload(recording),
                    "where": hit.where(),
                    "excerpt": hit.excerpt,
                }
            )

        return Response(
            {
                "query": " ".join(wanted),
                "results": found,
                "count": len(found),
                #: How many meetings were read. With `complete`, this is
                #: what tells a reader *nothing matches* apart from *this
                #: looked at fifty of your meetings*.
                "considered": len(page),
                "complete": complete,
            }
        )

    def _look(self, recording, wanted):
        """Every part of one meeting, decrypted and matched.

        Returns the hit and whether the whole meeting was read. The second
        is not a detail: a search that stopped at two hundred segments and
        said *not found* would be wrong in the way that matters most.
        """
        hit = meeting_search.Found()
        whole = True

        for term in meeting_search.look(recording.title, wanted):
            hit.note(meeting_search.TITLE, term, recording.title)

        transcript = Transcript.objects.filter(recording=recording).first()
        if transcript is not None:
            rows = TranscriptSegment.objects.filter(
                transcript=transcript
            ).order_by("index")
            read = list(rows[: self.MAX_SEGMENTS])
            if len(read) == self.MAX_SEGMENTS and rows.count() > self.MAX_SEGMENTS:
                whole = False
            for segment in read:
                said = encrypted.said(segment)
                for term in meeting_search.look(said, wanted):
                    hit.note(meeting_search.TRANSCRIPT, term, said)

        for label, name in speaker_names(recording).items():
            for term in meeting_search.look(name, wanted):
                hit.note(meeting_search.SPEAKERS, term, name)
            for term in meeting_search.look(label, wanted):
                hit.note(meeting_search.SPEAKERS, term, label)

        from meetings.models import Minutes

        # `owned_by`, not `filter`: `Minutes` carries an owner of its own
        # (section 7.1) and its manager has no unscoped queryset — which
        # caught the first version of this line rather than letting it
        # read across accounts. The owner comes off the recording, which
        # `_mine` has already scoped.
        minutes = Minutes.objects.owned_by(recording.owner_id).filter(
            recording=recording
        ).first()
        if minutes is not None:
            for text in (
                encrypted.summary(minutes),
                encrypted.short_summary(minutes),
            ):
                for term in meeting_search.look(text, wanted):
                    hit.note(meeting_search.SUMMARY, term, text)

            for item in minutes.items.all():
                # A rejected item is not in the minutes and must not come
                # back from a search of them: somebody read it and said it
                # was wrong, and finding a meeting *because* of it would
                # be the product arguing with them.
                if item.review == minutes_rules.REJECTED:
                    continue

                where = {
                    minutes_rules.DECISION: meeting_search.DECISIONS,
                    minutes_rules.ACTION: meeting_search.ACTIONS,
                    minutes_rules.TOPIC: meeting_search.TOPICS,
                    minutes_rules.POINT: meeting_search.TOPICS,
                    minutes_rules.RISK: meeting_search.DECISIONS,
                }.get(item.kind, meeting_search.DECISIONS)

                for text in (
                    encrypted.statement(item),
                    encrypted.detail(item),
                    encrypted.responsible(item),
                ):
                    for term in meeting_search.look(text, wanted):
                        hit.note(where, term, text)

        return (hit if hit.is_match(wanted) else None), whole


class RecordingDetail(APIView):
    """`GET`, `PATCH` and `DELETE /api/v1/recordings/{id}/`."""

    def get(self, request, pk: int):
        recording = _found(request, pk, include_deleted=True)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        transcript = Transcript.objects.filter(recording=recording).first()
        return Response(
            recording_payload(
                recording,
                transcript=transcript,
                minutes=_minutes_for(request, [recording]).get(recording.pk),
            )
        )

    def patch(self, request, pk: int):
        from django.utils import timezone

        recording = _found(request, pk)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        sent = _read(RecordingWrite, request, partial=True)

        # Consent is **not** re-asked on a rename, and the stamp is not
        # editable. A recording that exists was consented to once; asking
        # again to change its name would be theatre, and letting a client
        # rewrite the stamp would destroy the only thing it is for.
        fields = []

        if "title" in sent:
            title = (sent.get("title") or "").strip()
            recording.title = title or _default_title(recording.started_at)
            fields.append("title")

        if "language_hint" in sent:
            hint = sent.get("language_hint")
            if hint and not languages.is_valid(hint):
                return refusal(
                    request, "language_hint", "meetings.language.unknown", hint=hint
                )
            recording.language_hint = languages.normalised(hint)
            fields.append("language_hint")

        # --- Phase M ------------------------------------------------------

        if "description" in sent:
            recording.description = (sent.get("description") or "").strip()
            fields.append("description")

        if "duration_ms" in sent:
            # Release 2 Phase O. A **live** meeting's length is not known
            # when its row is registered — the row exists before the
            # first word — so unlike a device recording, which declares
            # its length at ticket time, this is the only moment the
            # figure can be written.
            #
            # Checked against D72's ceiling anyway: this path has no
            # ticket behind it, so `storage.check_duration` would
            # otherwise never run on a live meeting at all.
            declared = int(sent.get("duration_ms") or 0)
            try:
                storage.check_duration(declared)
            except StorageRefused as too_long:
                return refused(request, too_long)
            recording.duration_ms = declared
            fields.append("duration_ms")

        if "ended_at" in sent:
            # Null is a real value here -- *I do not know when it ended*
            # -- so `allow_null` on the field and no `or` on this line.
            recording.ended_at = sent.get("ended_at")
            fields.append("ended_at")

        if "capture_state" in sent:
            capture = (sent.get("capture_state") or "").strip().lower()
            if not meeting_status.is_capture_state(capture):
                return refusal(
                    request, "capture_state", "meetings.capture.unknown", state=capture
                )
            recording.capture_state = capture
            fields.append("capture_state")

        if "archived" in sent:
            # The server stamps the time, for `consent_acknowledged`'s
            # reason: a client that chose it could file a meeting away
            # last year. Setting it twice does not move the stamp --
            # *when was this archived* has one answer and re-sending the
            # same flag is not a new one.
            wanted = bool(sent.get("archived"))
            if wanted and recording.archived_at is None:
                recording.archived_at = timezone.now()
                fields.append("archived_at")
            elif not wanted and recording.archived_at is not None:
                recording.archived_at = None
                fields.append("archived_at")

        if fields:
            recording.touch()
            recording.save(update_fields=[*fields, "updated_at"])
            _audit(Event.RECORDING_UPDATED, request, recording.pk)

        transcript = Transcript.objects.filter(recording=recording).first()
        return Response(
            recording_payload(
                recording,
                transcript=transcript,
                minutes=_minutes_for(request, [recording]).get(recording.pk),
            )
        )

    def delete(self, request, pk: int):
        from django.utils import timezone

        recording = _found(request, pk)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        # Soft, like every other delete in this product: *"someone who
        # deletes a meeting by mistake has a worse day than someone who
        # cannot find it."* The bytes go when the purge sweep runs, which
        # is where a deletion actually completes.
        recording.deleted_at = timezone.now()
        recording.touch()
        recording.save(update_fields=["deleted_at", "updated_at"])

        _audit(Event.RECORDING_DELETED, request, recording.pk)
        return Response(status=http.HTTP_204_NO_CONTENT)


class RecordingAudio(APIView):
    """`POST /api/v1/recordings/{id}/audio/` — a ticket for the bytes.

    The same two-step as everything else in this product (decision D18):
    this issues a ticket and does **not** receive bytes, which is why 150
    MB of audio does not occupy a WSGI worker for the length of a mobile
    transfer.

    **This is where the ninety-minute ceiling is enforced**, from what the
    client says, because this is the only moment refusing is cheap. The
    gate for Stage 9 was exactly that: *a 90-minute file is refused at
    ticket time.*

    **And where the account's allowance is**, since Stage 14. It was not
    before, which is risk R51: the quota summed the wallet's files and
    nothing else, so this endpoint would issue a ticket for 150 MB of
    audio to an account whose hundred megabytes were already spent — a
    thousand times over, if asked a thousand times. The rule is the
    wallet's rule and the code is the same one (`storage.quota.exceeded`),
    because it is one rule about one allowance.
    """

    def post(self, request, pk: int):
        recording = _found(request, pk)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        if recording.is_stored:
            # One recording, one audio file. A second would be a second
            # meeting wearing the first one's consent stamp.
            return detail(
                request, "meetings.audio.already_stored", http.HTTP_409_CONFLICT
            )

        sent = _read(AudioTicketWrite, request)

        kind = str(sent["content_type"]).split(";")[0].strip().lower()
        if kind not in storage.audio_types():
            # Checked here and not left to the ticket, because the ticket's
            # allow-list is the **store's** — which legitimately holds
            # scans and PDFs as well — and an `image/jpeg` sailed into a
            # meeting's audio slot before this existed. The set is derived
            # from that same list rather than written out again.
            return refusal(
                request,
                "content_type",
                "meetings.audio.type.unsupported",
                kind=kind or "that",
            )

        # Before the ticket and before the duration, because this is the
        # refusal somebody can do something about: a meeting that will not
        # fit is a reason to free some space, where a ninety-one-minute
        # one is a reason to record less. Both are cheap here and
        # expensive after the upload.
        used = quota.used_by(request.user)
        limit = quota.configured_quota()
        if not quota.fits(used, int(sent["byte_size"]), limit):
            return refusal(
                request,
                "byte_size",
                "storage.quota.exceeded",
                megabytes=quota.remaining(used, limit) // (1024 * 1024),
            )

        try:
            # Checked before the ticket, so that a ninety-one-minute
            # meeting is refused now rather than after the upload.
            duration_ms = storage.check_duration(int(sent["duration_ms"]))
            ticket = storage.provider().ticket(
                owner_id=request.user.pk,
                content_type=str(sent["content_type"]),
                byte_size=int(sent["byte_size"]),
            )
        except StorageRefused as refused_file:
            return detail(
                request,
                refused_file.code,
                http.HTTP_400_BAD_REQUEST,
                **refused_file.params,
            )

        recording.storage_key = ticket.key
        recording.content_type = ticket.content_type
        recording.byte_size = int(sent["byte_size"])
        recording.duration_ms = duration_ms
        recording.checksum_sha256 = (sent.get("checksum_sha256") or "").strip().lower()
        recording.upload_state = UploadState.TICKETED
        recording.touch()
        recording.save(
            update_fields=[
                "storage_key",
                "content_type",
                "byte_size",
                "duration_ms",
                "checksum_sha256",
                "upload_state",
                "updated_at",
            ]
        )

        payload = recording_payload(recording)
        payload.update(ticket.as_dict())
        return Response(payload, status=http.HTTP_201_CREATED)


class RecordingAudioConfirm(APIView):
    """`POST /api/v1/recordings/{id}/audio/confirm/`.

    The third step. The figures become the **store's** rather than the
    client's, for the reason the wallet's confirm gives: the ticket's
    `byte_size` came from the client and the upload endpoint is generic, so
    the only authoritative size and checksum are derived from what is
    actually there. The quota is charged from it.

    **And the duration is measured here**, as of Stage 16 — which is the
    day this docstring promised and the risk (R50) it was describing.

    No decoder was needed in the end: an ISO-BMFF container declares its
    length in `moov/mvhd` and a WAV declares it in `fmt ` and `data`, so
    `meetings/audio.py` reads it from the header while the bytes are
    already being walked for the checksum. A file that does not say keeps
    the client's figure, and the row records which it is.

    `storage.check_duration` is still the single place the **rule** lives.
    What changed is what it is given: evidence instead of a claim.
    """

    def post(self, request, pk: int):
        recording = _found(request, pk)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )
        if not recording.has_audio:
            return detail(
                request, "meetings.audio.not_stored", http.HTTP_409_CONFLICT
            )

        if recording.is_stored:
            # Confirming twice is the ordinary consequence of a client
            # retrying, and it is not an error: the row is already right.
            return Response(recording_payload(recording))

        store = storage.provider()
        try:
            measured = _measure(
                store,
                recording.storage_key,
                owner_id=request.user.pk,
                content_type=recording.content_type,
            )
        except StorageRefused as unavailable:
            if unavailable.code == "storage.file.missing":
                # The bytes never arrived. The row stays `ticketed` so the
                # orphan sweep can deal with it, and the client is told the
                # one thing it can act on.
                return detail(
                    request, "meetings.audio.not_stored", http.HTTP_409_CONFLICT
                )
            return detail(
                request,
                unavailable.code,
                http.HTTP_400_BAD_REQUEST,
                **unavailable.params,
            )

        declared = recording.checksum_sha256
        if declared and declared != measured["checksum_sha256"]:
            return refusal(
                request, "checksum_sha256", "meetings.audio.checksum.mismatch"
            )

        # **The ceiling, enforced on the file rather than on a claim**
        # (Stage 16, risk R50). Until now `duration_ms` was whatever the
        # client sent and D72's ninety minutes was checked against it, so
        # a three-hour meeting declared as sixty seconds passed every
        # check: the byte ceiling does not catch it either, because three
        # hours at the recorder's own bitrate is about 43 MB.
        #
        # The bytes are refused rather than kept. The alternative is a
        # store holding a file the rules say may not be there, and the
        # owner can record again inside the limit — which is a better
        # answer than a recording nothing may ever be done with.
        found = measured["duration_ms"]
        if found is not None:
            try:
                storage.check_duration(found)
            except StorageRefused as too_long:
                store.delete(recording.storage_key, owner_id=request.user.pk)
                recording.storage_key = None
                recording.upload_state = UploadState.ORPHANED
                recording.touch()
                recording.save(
                    update_fields=[
                        "storage_key",
                        "upload_state",
                        "updated_at",
                    ]
                )
                return detail(
                    request,
                    too_long.code,
                    http.HTTP_400_BAD_REQUEST,
                    **too_long.params,
                )

            # The measurement replaces the claim, because every figure
            # downstream — the cost of transcribing it, the length on
            # screen — should be the one that came from the file.
            recording.duration_ms = found
            recording.measured_duration_ms = found

        recording.byte_size = measured["byte_size"]
        recording.checksum_sha256 = measured["checksum_sha256"]
        recording.upload_state = UploadState.STORED
        # Still `none`. Confirming an upload deliberately does not start
        # transcription — asking for it does. That absence is how the most
        # expensive operation in the product stays the owner's choice.
        recording.transcription_state = TranscriptionState.NONE
        recording.touch()
        recording.save(
            update_fields=[
                "byte_size",
                "checksum_sha256",
                "duration_ms",
                "measured_duration_ms",
                "upload_state",
                "transcription_state",
                "updated_at",
            ]
        )

        return Response(recording_payload(recording))


def _measure(store, key: str, *, owner_id: int, content_type: str = "") -> dict:
    """The store's own figures for what is actually there.

    Three figures now, not two: Stage 16 added `duration_ms`, read from
    the container's own header while the bytes are already being walked
    for the checksum. `None` when the file does not say — which is a real
    answer and not a zero, because the caller keeps the client's figure in
    that case and has to be able to tell the two apart.
    """
    import hashlib
    import io

    from meetings import audio

    digest = hashlib.sha256()
    size = 0
    head = b""

    with store.open(key, owner_id=owner_id) as handle:
        while True:
            chunk = handle.read(1024 * 1024)
            if not chunk:
                break
            if len(head) < audio.MAX_HEADER_BYTES:
                head += chunk[: audio.MAX_HEADER_BYTES - len(head)]
            size += len(chunk)
            digest.update(chunk)

    return {
        "byte_size": size,
        "checksum_sha256": digest.hexdigest(),
        "duration_ms": audio.measure(io.BytesIO(head), content_type),
    }


class RecordingAudioDownload(APIView):
    """`GET /api/v1/recordings/{id}/audio/download/`.

    Answers with a **signed, expiring URL** rather than the bytes:
    streaming 150 MB through a WSGI worker occupies it for the length of a
    mobile download, which is decision D18 read backwards.

    Audited. An owner asking *"what has been taken out of my account"*
    means the audio as well as the row, and a meeting recording is the
    thing in this product most worth knowing that about.
    """

    def get(self, request, pk: int):
        recording = _found(request, pk)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )
        if not recording.is_stored:
            return detail(
                request, "meetings.audio.not_stored", http.HTTP_409_CONFLICT
            )

        store = storage.provider()
        try:
            url = store.url(recording.storage_key, owner_id=request.user.pk)
        except StorageRefused as unavailable:
            return detail(
                request,
                unavailable.code,
                http.HTTP_409_CONFLICT,
                **unavailable.params,
            )

        _audit(Event.RECORDING_DOWNLOADED, request, recording.pk)
        return Response(
            {
                "url": url,
                "content_type": recording.content_type,
                "byte_size": recording.byte_size,
                "duration_ms": recording.duration_ms,
                "expires_in_seconds": storage.DEFAULT_TTL,
            }
        )


class RecordingTranscribe(APIView):
    """`POST /api/v1/recordings/{id}/transcribe/`.

    ## The only thing that ever starts transcription

    Confirming an upload does not. That absence is how the most expensive
    operation in the product stays under the owner's control — the
    directive's *"make expensive AI operations explicit and controllable by
    the user"*, implemented as a trigger that has to be pulled rather than
    a setting that can be forgotten.

    **202**, with the job, because the answer is not ready: Whisper on a
    ninety-minute meeting is minutes to tens of minutes. The client polls
    `GET /jobs/{id}/`, which tells it when to ask again.

    Asking twice is one job: the key is derived from the work, so a second
    request returns the first job with a **200** rather than paying for the
    same audio twice. That matters more here than it did for OCR — a
    repeated transcription is a repeated bill.
    """

    def post(self, request, pk: int):
        recording = _found(request, pk)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )
        if not recording.is_stored:
            return detail(
                request, "meetings.audio.not_stored", http.HTTP_409_CONFLICT
            )

        already = Transcript.objects.filter(recording=recording).first()
        if already is not None:
            # Transcribed already. Returning the summary rather than
            # queueing a job that would find the same thing and stop —
            # which would also charge for it.
            return Response(
                {"recording": recording_payload(recording, transcript=already)}
            )

        spent = _transcriptions_today(request.user)
        if spent >= _daily_limit():
            return detail(
                request,
                "meetings.transcription.limit",
                http.HTTP_429_TOO_MANY_REQUESTS,
                count=spent,
            )

        # Asked before enqueueing rather than inferred from the row after,
        # because `enqueue` returns the same shape whether it created the
        # job or found it.
        key = queue.key_for(Kind.TRANSCRIPTION, "recording", recording.pk)
        asked_before = (
            ProcessingJob.objects.owned_by(request.user)
            .filter(idempotency_key=key)
            .exists()
        )

        # `queued` is written **before** enqueueing, and the order is the
        # whole of it: the `inline` runner does the work inside `enqueue`,
        # so a state written afterwards would overwrite the terminal one
        # the handler had just set, and a transcribed recording would
        # report `queued` for ever.
        previous = recording.transcription_state
        if previous in (TranscriptionState.NONE, TranscriptionState.FAILED):
            recording.transcription_state = TranscriptionState.QUEUED
            recording.save(update_fields=["transcription_state"])

        try:
            job = queue.enqueue(
                owner=request.user,
                kind=Kind.TRANSCRIPTION,
                target_kind="recording",
                target_id=recording.pk,
            )
        except queue.JobRefused as refused_job:
            # A kind with no handler, which on a correctly built server
            # cannot happen — `meetings.apps.ready` registers it. Put the
            # state back: a recording marked `queued` with nothing queued
            # would leave a client waiting for an answer nobody is
            # producing.
            recording.transcription_state = previous
            recording.save(update_fields=["transcription_state"])
            return detail(
                request,
                refused_job.code,
                http.HTTP_503_SERVICE_UNAVAILABLE,
                **refused_job.params,
            )

        if asked_before:
            # Asking again has to *do* something. `enqueue` is idempotent,
            # so it handed back the job that already exists — and one
            # sitting at `queued` on a deployment whose runner has no
            # worker standing by is a job nothing will pick up.
            if job.state == State.FAILED:
                job = queue.retry(job)
            elif job.state == State.QUEUED:
                queue.submit(job)
            job.refresh_from_db()

        _audit(Event.TRANSCRIPTION_REQUESTED, request, recording.pk)

        recording.refresh_from_db()
        transcript = Transcript.objects.filter(recording=recording).first()
        body = {
            "job": jobs_payload(job, tongue=language.requested(request)),
            "recording": recording_payload(recording, transcript=transcript),
        }
        # 200 only when nothing was started: work already in flight.
        running = asked_before and job.state == State.RUNNING
        return Response(
            body, status=http.HTTP_200_OK if running else http.HTTP_202_ACCEPTED
        )


class DeviceTranscriptWrite(Refusing):
    """What a device may send as a transcript.

    Deliberately thin. The shape is checked here so a malformed body is a
    400 in the reader's language; **what is in it** is checked by
    `segments.from_device`, which applies the product's own ceilings. A
    serializer that tried to validate segment text would be a second copy
    of rules that already exist in a framework-free module.
    """

    language = serializers.CharField(required=False, allow_blank=True, max_length=8)
    segments = serializers.ListField(
        child=serializers.DictField(),
        allow_empty=True,
        # A ceiling on the *list* rather than on what survives it. A
        # client sending a million rows should be refused before anything
        # walks them, and `limits` decides how many are kept after.
        max_length=limits.MAX_SEGMENTS * 4,
    )
    claimed_audio_ms = serializers.IntegerField(required=False, min_value=0)


class RecordingTranscript(APIView):
    """`GET` and `POST /api/v1/recordings/{id}/transcript/`.

    The segments, paged. **409 while it is still running**, with
    `Retry-After`, because *"wait"* and *"there is nothing to wait for"* are
    different answers and a client told the wrong one does the wrong thing
    about it.
    """

    def get(self, request, pk: int):
        recording = _found(request, pk, include_deleted=True)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        params = request.query_params
        try:
            limit = _int_param(
                params, "limit", SEGMENT_LIMIT, minimum=1, maximum=MAX_SEGMENT_LIMIT
            )
            offset = _int_param(params, "offset", 0, minimum=0, maximum=1_000_000)
        except BadRequest as error:
            return refused(request, error)

        transcript = Transcript.objects.filter(recording=recording).first()
        if transcript is None:
            return self._why_not(request, recording)

        rows = TranscriptSegment.objects.filter(transcript=transcript).order_by("index")

        # Release 2 Phase P, §8: *allow the user to search within the
        # transcript.*
        #
        # **This cannot be a `WHERE` clause and that is the whole
        # design.** A segment's text is encrypted at rest (Stage 15,
        # closing R49) and a database cannot match what it cannot read —
        # which is the exact inverse of D128's reason for keeping a note's
        # body in the clear.
        #
        # So the words are matched after they are decrypted, here, on the
        # server. Three things follow and all three are deliberate:
        #
        # - **The whole transcript is read**, not the page. A search that
        #   only looked at the page somebody was on would miss the line
        #   they were looking for and say it does not exist.
        # - **The cost is one decrypt per segment**, which is what serving
        #   the export already does for the same transcript, bounded by
        #   D72's ninety minutes.
        # - **It stays on the server.** Decrypting in the app would mean
        #   shipping a field key to a phone, and matching only what the
        #   app had downloaded would mean the first point again.
        #
        # `index` is preserved, so a hit addresses back the same way any
        # other line does and the owner can correct it where they found it.
        words = (params.get("search") or "").strip().casefold()
        if words:
            found = [
                segment
                for segment in rows
                if words in encrypted.said(segment).casefold()
            ]
            count = len(found)
            page = found[offset : offset + limit]
        else:
            count = rows.count()
            page = list(rows[offset : offset + limit])

        # One query for the whole page's aliases, not one per segment:
        # there are at most fifteen voices in a meeting and up to five
        # hundred segments on a page, so the dictionary is tiny and the
        # alternative is the N+1 `_transcripts_for` exists to avoid.
        named = speaker_names(recording)

        return Response(
            {
                "recording_id": recording.pk,
                "transcript": transcript_summary(transcript),
                "count": count,
                "limit": limit,
                "offset": offset,
                "next_offset": (offset + limit) if offset + limit < count else None,
                # Release 2 Phase P. How many lines the transcript has at
                # all, which is what tells *no line matches* apart from
                # *there is nothing here* — the meetings list carries
                # `total_count` beside `count` for the same reason.
                "total_count": transcript.segment_count,
                "results": [
                    segment_payload(segment, speakers=named) for segment in page
                ],
            }
        )

    @staticmethod
    def _why_not(request, recording):
        """There is no transcript, and the state says why.

        Four different answers, because a client that cannot tell *wait*
        from *never* either spins forever or gives up on something that is
        coming.
        """
        if recording.transcription_state in TranscriptionState.in_flight():
            answer = detail(
                request, "meetings.transcription.pending", http.HTTP_409_CONFLICT
            )
            # Longer than the wallet's three seconds: transcription is
            # minutes, and a client polling every three would make four
            # hundred requests for one answer.
            answer["Retry-After"] = "15"
            return answer
        if recording.transcription_state == TranscriptionState.UNSUPPORTED:
            return detail(
                request, "meetings.transcription.nothing", http.HTTP_409_CONFLICT
            )
        if recording.transcription_state == TranscriptionState.FAILED:
            return detail(
                request, "meetings.transcription.failed", http.HTTP_409_CONFLICT
            )
        # Never asked for. A 404 rather than a 409: there is nothing here,
        # as opposed to something that is not ready.
        return detail(
            request, "meetings.transcription.nothing", http.HTTP_404_NOT_FOUND
        )


    def post(self, request, pk: int):
        recording = _found(request, pk)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        if Transcript.objects.filter(recording=recording).exists():
            return refusal(request, "segments", "meetings.transcript.exists")

        sent = _read(DeviceTranscriptWrite, request)

        heard = segments.from_device(
            {
                "language": sent.get("language") or "",
                "segments": sent.get("segments") or [],
            }
        )

        if not heard.segments:
            # Not a failure — a microphone in a bag records perfectly and
            # says nothing. The recording stands; there is just no
            # transcript behind it.
            return refusal(request, "segments", "meetings.transcript.nothing")

        try:
            transcript = transcribe._store(
                recording, heard, provider_name="on-device"
            )
        except JobFailed as unstorable:
            # `_store` raises a **coded** refusal — a server with
            # no field key cannot keep a transcript — and reading `.code`
            # rather than `str(...)` is what keeps the sentence in the
            # reader's language instead of an English message landing
            # where a code belongs.
            code = unstorable.code or "meetings.transcript.unstorable"
            log.warning("a device transcript could not be stored: %s", code)
            return detail(
                request, code, http.HTTP_503_SERVICE_UNAVAILABLE, **unstorable.params
            )

        _audit(Event.TRANSCRIPTION_REQUESTED, request, recording.pk)

        return Response(
            {"transcript": transcript_summary(transcript)},
            status=http.HTTP_201_CREATED,
        )

class TranscriptSegmentDetail(APIView):
    """`PATCH /api/v1/transcripts/{id}/segments/{index}/`.

    The directive asks for *editable timestamped transcripts*, and this is
    the edit. Text only — the times are the audio's, and a client that
    could move a timestamp could make Stage 10's citation point at the
    wrong sentence.

    Addressed by `index` rather than by a segment id, because the index is
    what a client already has from the transcript payload, and holding two
    identifiers for one row is how the wrong one gets sent.
    """

    def patch(self, request, transcript_id: int, index: int):
        from django.utils import timezone

        transcript = self._found(request, transcript_id)
        if transcript is None:
            return detail(
                request, "meetings.transcript.unknown", http.HTTP_404_NOT_FOUND
            )

        segment = TranscriptSegment.objects.filter(
            transcript=transcript, index=index
        ).first()
        if segment is None:
            return detail(
                request,
                "meetings.transcript.segment.unknown",
                http.HTTP_404_NOT_FOUND,
            )

        sent = _read(SegmentWrite, request, partial=True)

        try:
            # The rule lives in `meetings.segments`, which imports no
            # Django: empty is refused, too long is refused, and whitespace
            # is collapsed because a segment is a line in a transcript.
            text = segments.edited(sent.get("text"))
        except segments.SegmentRefused as refused_edit:
            return refusal(
                request, refused_edit.field, refused_edit.code, **refused_edit.params
            )

        if text != encrypted.said(segment):
            was = encrypted.said(segment)
            try:
                cipher, key_id = encrypted.write(text)
            except encrypted.FieldCryptUnavailable:
                # A server with no field key cannot keep a correction
                # either, and saying so is the wallet's answer to the
                # same situation — not a 500, and not a quiet plaintext
                # write that would undo Stage 15 one edit at a time.
                return detail(
                    request,
                    "meetings.transcript.unstorable",
                    http.HTTP_503_SERVICE_UNAVAILABLE,
                )

            # Phase M, section 6. The previous version is written
            # **before** the segment is overwritten and in one transaction
            # with it, which is the whole of what this phase added to this
            # endpoint: before it, an edit set `is_edited` and the
            # original was gone.
            #
            # `was` is passed rather than re-read, because this handler
            # has already decrypted it and doing so twice is a decryption
            # nobody needed.
            try:
                with db_transaction.atomic():
                    revisions.record(segment, text=text, was=was)
                    segment.text_cipher = cipher
                    segment.text_key_id = key_id
                    segment.text = ""
                    segment.is_edited = True
                    segment.save(
                        update_fields=[
                            "text_cipher",
                            "text_key_id",
                            "text",
                            "is_edited",
                        ]
                    )
            except revisions.TooManyRevisions:
                return refusal(
                    request,
                    "text",
                    "meetings.transcript.segment.history_full",
                )

            # The transcript's own figure moves with it: a client drawing a
            # character count from a stale row would be drawing a figure
            # wrong by however much somebody typed. Adjusted by the
            # difference rather than recounted, because recounting means
            # reading a thousand segments back to answer a question this
            # request already knows the answer to.
            transcript.character_count = max(
                0, transcript.character_count - len(was) + len(text)
            )
            transcript.edited_at = timezone.now()
            transcript.save(update_fields=["character_count", "edited_at"])

            _audit(
                Event.TRANSCRIPT_EDITED,
                request,
                transcript.pk,
                kind="transcript",
            )

        return Response(segment_payload(segment))

    @staticmethod
    def _found(request, transcript_id: int):
        """One transcript, reached through a recording the caller owns.

        Through the recording and never directly: `Transcript` has no owner
        column by §7.1's division, so this join *is* the authorization. A
        lookup by `pk` alone would return somebody else's meeting.
        """
        return (
            Transcript.objects.filter(pk=transcript_id)
            .filter(
                recording__in=Recording.objects.owned_by(request.user).filter(
                    deleted_at__isnull=True
                )
            )
            .first()
        )

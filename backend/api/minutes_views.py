"""Minutes over HTTP: draft, review, approve, export.

Phase 2 Stage 10. Thin, like every other view module here: it parses,
calls `meetings`, and turns the result into JSON — or, for an export, into
a file. It holds no SQL, no arithmetic and no rule about what minutes
*are*: `meetings.minutes`, `meetings.cues` and `meetings.export` hold
those, and none of the three imports Django.

## Four things happen here, and the order is the feature

```
POST   /recordings/{id}/minutes/     draft    202 + a job
GET    /minutes/{id}/                review   the draft, with its citations
PATCH  /minutes/{id}/                correct  body and items; not items' existence
POST   /minutes/{id}/approve/        sign off creates a note, once
GET    /recordings/{id}/export/      keep     md or txt, the whole record
```

**Review before approve is the whole shape of the feature.** The directive
asks for *review-and-approve*, and what that means in practice is that
nothing a model wrote becomes a record until a person has read it — so
there is no endpoint that drafts and approves in one call, and there must
never be one. A client that wants one is a client that wants to skip the
reading.

## Every item carries its citation out to the client

`source` on an item payload is the segment: its index, its start time and
**its text**. Not just an id, because the point of the citation is that a
reviewer can check it, and a client that had to make a second request per
item to show *"this is what was said"* would show it for none of them.

## Approval creates a note, and it is idempotent

`POST /minutes/{id}/approve/` writes a `notes.Note` with
`source=minutes`, points the minutes at it, and stamps `approved_at`. A
second call returns the **same note** rather than making another: a client
retrying a request whose answer it never received must not leave somebody
with two copies of their minutes in the Notepad.

## Another account's minutes are a 404

Never a 403, which would confirm they exist. `Minutes.objects` has no
unscoped accessor, so a lookup is `owned_by(request.user)` or it raises.
"""

from __future__ import annotations

import logging

from rest_framework import serializers
from rest_framework import status as http
from rest_framework.negotiation import DefaultContentNegotiation
from rest_framework.response import Response
from rest_framework.views import APIView

from audit import trail
from audit.models import Event
from jobs import queue
from jobs.models import Kind, ProcessingJob, State
from meetings import encrypted
from meetings import export as exporter
from meetings import minutes as rules
from meetings.models import (
    MeetingNote,
    Minutes,
    MinutesItem,
    Recording,
    Transcript,
    TranscriptSegment,
)

from . import language
from .negotiation import IgnoreTheFormatQuery
from .errors import detail, refusal, refused
from .jobs_views import payload as jobs_payload
from .serializers import Refusing, validated as _read
from .views import BadRequest, _int_param

log = logging.getLogger(__name__)


# --- payloads -------------------------------------------------------------


def minutes_payload(minutes: Minutes, *, items=None) -> dict:
    """One set of minutes, with its items and their evidence."""
    rows = items if items is not None else list(
        minutes.items.select_related("source_segment").all()
    )

    return {
        "id": minutes.pk,
        "recording_id": minutes.recording_id,
        "state": minutes.state,
        #: §2's two shapes. `body` is the detailed summary and has been
        #: since Stage 10; `summary` is the short one, added in Phase Q.
        #: Both are the reviewer's to write — the shipped provider leaves
        #: both empty, which is what makes a draft look like a draft.
        "body": encrypted.summary(minutes),
        "summary": encrypted.short_summary(minutes),
        "provider": minutes.provider,
        "model": minutes.model,
        "language": minutes.language,
        "generated_at": minutes.generated_at.isoformat(timespec="seconds"),
        "approved_at": (
            minutes.approved_at.isoformat(timespec="seconds")
            if minutes.approved_at
            else None
        ),
        #: The note approval made. A client can open it in the Notepad,
        #: which is what makes *"an approved minute appears in Notepad"*
        #: something the user can see rather than a database fact.
        "note_id": minutes.note_id,
        "counts": _counts(rows),
        "items": [item_payload(row) for row in rows],
        "updated_at": minutes.updated_at.isoformat(timespec="seconds"),
    }


def item_payload(item: MinutesItem) -> dict:
    """One item, and the segment it came from.

    `source` carries the segment's **text** and not only its index. The
    citation exists so a reviewer can check the claim, and a client that
    needed a second request per item to show what was said would show it
    for none of them.
    """
    segment = item.source_segment

    return {
        "id": item.pk,
        "kind": item.kind,
        "text": encrypted.statement(item),
        "responsible_name": encrypted.responsible(item),
        "due_on": item.due_on.isoformat() if item.due_on else None,
        "state": item.state,
        #: Release 2 Phase Q. §4's description and related topic, §5's
        #: priority, and the review status both ask for.
        #:
        #: `review` is **not** `state`: one says whether a person has
        #: checked the item, the other what happened to the thing it
        #: describes. A client that showed one as the other would lose
        #: exactly what §11 is about.
        "detail": encrypted.detail(item),
        "topic": encrypted.topic(item),
        "priority": item.priority,
        "review": item.review,
        "is_edited": item.is_edited,
        "source": {
            "segment_index": segment.index,
            "start_ms": segment.start_ms,
            "end_ms": segment.end_ms,
            "speaker_label": segment.speaker_label,
            "text": encrypted.said(segment),
        },
    }


def _counts(rows) -> dict:
    """How many of each kind, and how many are still open.

    Computed here because Rule 1 says the server computes a figure, and a
    client folding over items to count them is the Dart-side defect that
    rule exists to name.
    """
    counts = {kind: 0 for kind in rules.KINDS}
    open_actions = 0
    unreviewed = 0
    for row in rows:
        counts[row.kind] = counts.get(row.kind, 0) + 1
        if row.kind == rules.ACTION and row.state == rules.OPEN:
            open_actions += 1
        if row.review == rules.PENDING:
            unreviewed += 1
    counts["total"] = len(rows)
    counts["open_actions"] = open_actions
    #: Release 2 Phase Q. How much of this draft nobody has checked, which
    #: is the figure §11 exists for: a reader is entitled to know how much
    #: of what they are looking at is still a model's unverified output.
    counts["unreviewed"] = unreviewed
    return counts


# --- what a client may send -----------------------------------------------


class MinutesWrite(Refusing):
    """Correcting the draft.

    `items` takes **edits to existing items**, each naming one by `id`.
    There is deliberately no way to create one — see `meetings/minutes.py`
    on why an item without a citation would be the one row a reader
    cannot check.
    """

    body = serializers.CharField(required=False, allow_blank=True, trim_whitespace=False)
    #: §2's short summary. Release 2 Phase Q.
    summary = serializers.CharField(
        required=False, allow_blank=True, trim_whitespace=False
    )
    items = serializers.ListField(required=False, child=serializers.DictField())


class KeepWrite(Refusing):
    """What to file into the Notepad, and which line if it is an excerpt."""

    keep = serializers.CharField(max_length=16)
    source_index = serializers.IntegerField(required=False, min_value=0)


class ItemWrite(Refusing):
    """One item's correction. Not its citation, and not its existence."""

    id = serializers.IntegerField()
    text = serializers.CharField(
        required=False, max_length=rules.MAX_ITEM_CHARACTERS + 1
    )
    kind = serializers.CharField(required=False, max_length=16)
    responsible_name = serializers.CharField(
        required=False, allow_blank=True, max_length=rules.MAX_RESPONSIBLE_NAME
    )
    due_on = serializers.DateField(required=False, allow_null=True)
    state = serializers.CharField(required=False, max_length=16)
    #: Release 2 Phase Q. §4's description and topic, §5's priority, and
    #: the review status §4 and §5 both ask for.
    detail = serializers.CharField(
        required=False,
        allow_blank=True,
        trim_whitespace=False,
        max_length=rules.MAX_DETAIL_CHARACTERS + 1,
    )
    topic = serializers.CharField(
        required=False, allow_blank=True, max_length=rules.MAX_TOPIC_CHARACTERS + 1
    )
    priority = serializers.CharField(required=False, max_length=16)
    review = serializers.CharField(required=False, max_length=16)


# --- helpers --------------------------------------------------------------




def _my_recording(request, pk: int, *, include_deleted: bool = False):
    rows = Recording.objects.owned_by(request.user)
    if not include_deleted:
        rows = rows.filter(deleted_at__isnull=True)
    return rows.filter(pk=pk).first()


def _my_minutes(request, pk: int):
    return (
        Minutes.objects.owned_by(request.user)
        .filter(pk=pk, deleted_at__isnull=True)
        .first()
    )


def _audit(event: str, request, target_id: object, *, kind: str = "minutes") -> None:
    trail.record(
        event,
        user_id=request.user.pk,
        target_kind=kind,
        target_id=target_id,
        request=request,
    )


#: How many lines after the one somebody picked go into an excerpt.
#:
#: Four, with one before. An excerpt of a single sentence is rarely what
#: *relevant transcript excerpt* means — the line before is usually the
#: question it answers — and a page of transcript pasted into a note is
#: the transcript again, which is one tap away already.
EXCERPT_LINES = 4

LF = chr(10)


def _daily_limit() -> int:
    from django.conf import settings as django_settings

    return int(getattr(django_settings, "LIFEPILOT_MINUTES_DAILY_LIMIT", 10))


def _drafts_today(owner) -> int:
    """How many drafts this account has asked for since midnight.

    Counted from the job table, the way every other allowance in this
    product is. A cost ceiling, not a product tier.
    """
    from datetime import timedelta

    from django.utils import timezone as django_timezone

    midnight = django_timezone.localtime().replace(
        hour=0, minute=0, second=0, microsecond=0
    )
    return (
        ProcessingJob.objects.owned_by(owner)
        .filter(kind=Kind.MINUTES, requested_at__gte=midnight)
        .filter(requested_at__lt=midnight + timedelta(days=1))
        .count()
    )


# --- drafting -------------------------------------------------------------


class RecordingMinutes(APIView):
    """`POST` and `GET /api/v1/recordings/{id}/minutes/`.

    ## `POST` is the only thing that ever drafts

    Transcribing does not. The third time this product has made that
    choice — OCR, transcription, and now this — and the strongest case
    for it: drafting is the one operation that hands a **whole meeting's
    words** to whatever is configured to read them.

    **202** with the job, because the answer is not ready. Asking twice is
    one job, so a second request returns the first rather than paying for
    the same transcript twice.
    """

    def post(self, request, pk: int):
        recording = _my_recording(request, pk)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        already = Minutes.objects.owned_by(request.user).filter(
            recording=recording, deleted_at__isnull=True
        ).first()
        if already is not None:
            # Drafted already. Returning them rather than queueing a job
            # that would find them and stop — which would also charge for
            # it, and which for an **approved** set would be an attempt to
            # replace text somebody signed off.
            return Response({"minutes": minutes_payload(already)})

        if not Transcript.objects.filter(recording=recording).exists():
            # Minutes come from the transcript, so this is an order-of-
            # operations problem the client can fix, and the sentence says
            # how: transcribe first.
            return detail(
                request, "meetings.minutes.no_transcript", http.HTTP_409_CONFLICT
            )

        spent = _drafts_today(request.user)
        if spent >= _daily_limit():
            return detail(
                request,
                "meetings.minutes.limit",
                http.HTTP_429_TOO_MANY_REQUESTS,
                count=spent,
            )

        key = queue.key_for(Kind.MINUTES, "recording", recording.pk)
        asked_before = (
            ProcessingJob.objects.owned_by(request.user)
            .filter(idempotency_key=key)
            .exists()
        )

        try:
            job = queue.enqueue(
                owner=request.user,
                kind=Kind.MINUTES,
                target_kind="recording",
                target_id=recording.pk,
            )
        except queue.JobRefused as refused_job:
            return detail(
                request,
                refused_job.code,
                http.HTTP_503_SERVICE_UNAVAILABLE,
                **refused_job.params,
            )

        if asked_before:
            # Asking again has to *do* something: a job sitting at
            # `queued` on a deployment whose runner has no worker standing
            # by is a job nothing will pick up.
            if job.state == State.FAILED:
                job = queue.retry(job)
            elif job.state == State.QUEUED:
                queue.submit(job)
            job.refresh_from_db()

        _audit(
            Event.MINUTES_REQUESTED, request, recording.pk, kind="recording"
        )

        drafted = Minutes.objects.owned_by(request.user).filter(
            recording=recording
        ).first()
        body = {
            "job": jobs_payload(job, tongue=language.requested(request)),
            "minutes": minutes_payload(drafted) if drafted else None,
        }
        running = asked_before and job.state == State.RUNNING
        return Response(
            body, status=http.HTTP_200_OK if running else http.HTTP_202_ACCEPTED
        )

    def get(self, request, pk: int):
        """The minutes for this recording, or why there are none.

        Four answers, the same shape the transcript endpoint gives, and
        for the same reason: a client that cannot tell *wait* from *never*
        either spins forever or gives up on something that is coming.
        """
        recording = _my_recording(request, pk, include_deleted=True)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        found = Minutes.objects.owned_by(request.user).filter(
            recording=recording, deleted_at__isnull=True
        ).first()
        if found is not None:
            return Response(minutes_payload(found))

        job = (
            ProcessingJob.objects.owned_by(request.user)
            .filter(kind=Kind.MINUTES, target_kind="recording", target_id=recording.pk)
            .order_by("-requested_at")
            .first()
        )
        if job is not None and job.state in (State.QUEUED, State.RUNNING):
            answer = detail(
                request, "meetings.minutes.pending", http.HTTP_409_CONFLICT
            )
            answer["Retry-After"] = "5"
            return answer
        if job is not None and job.state == State.FAILED:
            return detail(
                request,
                job.failure_code or "meetings.minutes.failed",
                http.HTTP_409_CONFLICT,
            )
        if job is not None and job.state == State.SUCCEEDED:
            # The job ran and wrote nothing: there is nothing in this
            # recording that reads as minutes. Retrying will not help, and
            # a 409 says that where a 404 would invite a retry.
            return detail(
                request, "meetings.minutes.nothing", http.HTTP_409_CONFLICT
            )

        # Never asked for, which is a different answer from *the engine
        # looked and found nothing*: this one is an offer to make, and a
        # client reading the code has to be able to tell them apart.
        return detail(request, "meetings.minutes.none", http.HTTP_404_NOT_FOUND)


# --- review and correct ---------------------------------------------------


class MinutesRedraft(APIView):
    """`POST /api/v1/recordings/{id}/minutes/regenerate/`.

    Release 2 Phase Q, for §2's *regenerate*.

    ## What it keeps, and why that is not a compromise

    §2 asks for regeneration and §11 asks that user edits be preserved,
    and a redraft that discarded a reviewer's afternoon would satisfy the
    first by breaking the second. `rules.survives_a_redraft` is the
    answer: every item a person has **edited, confirmed or rejected**
    stays exactly as it is, and the untouched ones go.

    The two summaries follow the same rule for the same reason — whichever
    of them holds text a person wrote is left alone, and an empty one is
    replaced by whatever the new draft offers. The shipped provider offers
    nothing for either, so on this server a redraft never overwrites a
    summary at all.

    ## It is a new job, not a second endpoint for an old one

    Drafting is the one operation that hands a whole meeting's words to
    whatever is configured to read them, so a redraft is charged, counted
    against the same daily allowance and queued the same way. Asking for
    one twice is two drafts in the ledger, which is what a cost ceiling
    has to be able to see.

    **Refused once the minutes are approved**, which is `Minutes.state`'s
    existing promise: a set of minutes somebody signed off is never
    re-drafted, because a note has been made from it and people may have
    acted on it.
    """

    def post(self, request, pk: int):
        recording = _my_recording(request, pk)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        existing = Minutes.objects.owned_by(request.user).filter(
            recording=recording
        ).first()
        if existing is None:
            # Nothing to regenerate. Not an error about this endpoint — the
            # client should have asked for a draft — and saying so with the
            # same code the GET uses keeps one answer for one situation.
            return detail(
                request, "meetings.minutes.none", http.HTTP_404_NOT_FOUND
            )

        if existing.is_approved:
            return detail(
                request,
                "meetings.minutes.already_approved",
                http.HTTP_409_CONFLICT,
            )

        if _drafts_today(request.user) >= _daily_limit():
            return refusal(
                request,
                "recording_id",
                "meetings.minutes.limit",
                count=_daily_limit(),
            )

        kept = [
            one
            for one in existing.items.all()
            if rules.survives_a_redraft(one)
        ]

        # **Nothing is passed to the job**, and that is not a
        # simplification. `ProcessingJob` holds ids, states, counts and
        # times and no content, by the same rule that keeps the audit
        # trail free of free text — so there is nowhere to put a list of
        # item ids, and inventing a column for one would be a worse
        # answer than the right one: the handler sees the old rows and
        # the new draft, so the handler decides what survives.
        # **Its own idempotency key, and the reason is the whole endpoint.**
        #
        # `enqueue`'s default key is the work — kind, target kind, target
        # id — and it exists so that *a retry of the request is not a
        # retry of the work*. A regeneration is the one request in this
        # product for which that is exactly backwards: asking again **is**
        # asking for the work to happen again, so the default key returned
        # the finished draft's job and nothing ran. Measured, not
        # reasoned: the first version of this answered 202 and changed
        # nothing.
        #
        # The key carries `generated_at`, so two taps before anything runs
        # are still one redraft — which is right, and is what the default
        # key was protecting — while a tap after one completes is a new
        # request, because the draft it was about no longer exists.
        try:
            job = queue.enqueue(
                owner=request.user,
                kind=Kind.MINUTES,
                target_kind="recording",
                target_id=recording.pk,
                idempotency_key=(
                    f"minutes:redraft:{existing.pk}:"
                    f"{existing.generated_at.isoformat()}"
                ),
            )
        except queue.JobRefused as refused_job:
            return detail(
                request,
                refused_job.code,
                http.HTTP_503_SERVICE_UNAVAILABLE,
                **refused_job.params,
            )

        # Asking again has to *do* something, which is `RecordingMinutes`'
        # lesson: a job sitting at `queued` on a deployment whose runner
        # has no worker standing by looks like a slow server.
        queue.submit(job)

        _audit(Event.MINUTES_REQUESTED, request, existing.pk)

        return Response(
            {
                "job": jobs_payload(job, tongue=language.requested(request)),
                #: How much of the current draft a person has invested in,
                #: so a client can say *"four of your items will be kept"*
                #: before anybody taps rather than afterwards.
                "keeping": len(kept),
            },
            status=http.HTTP_202_ACCEPTED,
        )


class MinutesDetail(APIView):
    """`GET` and `PATCH /api/v1/minutes/{id}/`.

    `PATCH` corrects the body and the items. It cannot create an item and
    cannot change an item's citation — the first because an item with no
    evidence is the one row a reader cannot check, the second because a
    client that could move a citation could make it point at a sentence
    that says something else.

    **An approved set of minutes is read-only.** A note has been made from
    it and people may have acted on it; silently changing the text behind
    that would mean the note and the minutes said different things with
    nothing to say which was signed off.
    """

    def get(self, request, pk: int):
        minutes = _my_minutes(request, pk)
        if minutes is None:
            return detail(
                request, "meetings.minutes.unknown", http.HTTP_404_NOT_FOUND
            )
        return Response(minutes_payload(minutes))

    def patch(self, request, pk: int):
        minutes = _my_minutes(request, pk)
        if minutes is None:
            return detail(
                request, "meetings.minutes.unknown", http.HTTP_404_NOT_FOUND
            )

        if minutes.is_approved:
            return detail(
                request,
                "meetings.minutes.already_approved",
                http.HTTP_409_CONFLICT,
            )

        sent = _read(MinutesWrite, request, partial=True)
        touched = False

        if "summary" in sent:
            try:
                cipher, key_id = encrypted.write(rules.body_of(sent["summary"]))
                minutes.summary_cipher = cipher
                minutes.summary_key_id = key_id
                minutes.summary = ""
            except encrypted.FieldCryptUnavailable:
                return detail(
                    request,
                    "meetings.transcript.unstorable",
                    http.HTTP_503_SERVICE_UNAVAILABLE,
                )
            except rules.MinutesRefused as refused_summary:
                return refusal(
                    request,
                    refused_summary.field,
                    refused_summary.code,
                    **refused_summary.params,
                )
            touched = True

        if "body" in sent:
            try:
                cipher, key_id = encrypted.write(rules.body_of(sent["body"]))
                minutes.body_cipher = cipher
                minutes.body_key_id = key_id
                minutes.body = ""
            except encrypted.FieldCryptUnavailable:
                return detail(
                    request,
                    "meetings.transcript.unstorable",
                    http.HTTP_503_SERVICE_UNAVAILABLE,
                )
            except rules.MinutesRefused as refused_body:
                return refusal(
                    request,
                    refused_body.field,
                    refused_body.code,
                    **refused_body.params,
                )
            touched = True

        for raw in sent.get("items") or []:
            answer = self._correct(request, minutes, raw)
            if answer is not None:
                return answer
            touched = True

        if touched:
            minutes.touch()
            minutes.save(
                update_fields=[
                    "body_cipher",
                    "body_key_id",
                    "body",
                    "summary_cipher",
                    "summary_key_id",
                    "summary",
                    "updated_at",
                ]
            )
            _audit(Event.MINUTES_EDITED, request, minutes.pk)

        return Response(minutes_payload(minutes))

    @staticmethod
    def _correct(request, minutes, raw):
        """One item's correction, or a refusal.

        Returns None when the edit was applied, so the caller can tell
        *refused* from *done* without a sentinel.
        """
        # **Not** `partial=True`. Every field on `ItemWrite` except `id`
        # is already optional, so partial added nothing except making `id`
        # optional too — and `id` is not a field being changed, it is the
        # key saying *which row*. Without it this answered 500 to a
        # request that is merely wrong, which is also how a client would
        # have discovered that items cannot be created: by crashing the
        # server rather than by being told.
        form = ItemWrite(
            data=raw if isinstance(raw, dict) else {},
            context={"language": language.requested(request)},
        )
        form.is_valid(raise_exception=True)
        changes = form.validated_data

        item = minutes.items.filter(pk=changes["id"]).first()
        if item is None:
            return detail(
                request, "meetings.minutes.item.unknown", http.HTTP_404_NOT_FOUND
            )

        fields = []
        try:
            if "text" in changes:
                cipher, key_id = encrypted.write(
                    rules.edited_item_text(changes["text"])
                )
                item.text_cipher = cipher
                item.text_key_id = key_id
                item.text = ""
                fields += ["text_cipher", "text_key_id", "text"]
            if "kind" in changes:
                item.kind = rules.checked_kind(changes["kind"])
                fields.append("kind")
            if "state" in changes:
                item.state = rules.checked_state(changes["state"])
                fields.append("state")
            if "review" in changes:
                item.review = rules.checked_review(changes["review"])
                fields.append("review")
            if "priority" in changes:
                item.priority = rules.checked_priority(changes["priority"])
                fields.append("priority")
            if "detail" in changes:
                cipher, key_id = encrypted.write(rules.detail_of(changes["detail"]))
                item.detail_cipher = cipher
                item.detail_key_id = key_id
                item.detail = ""
                fields += ["detail_cipher", "detail_key_id", "detail"]
            if "topic" in changes:
                cipher, key_id = encrypted.write(rules.topic_of(changes["topic"]))
                item.topic_cipher = cipher
                item.topic_key_id = key_id
                item.topic = ""
                fields += ["topic_cipher", "topic_key_id", "topic"]
        except encrypted.FieldCryptUnavailable:
            return detail(
                request,
                "meetings.transcript.unstorable",
                http.HTTP_503_SERVICE_UNAVAILABLE,
            )
        except rules.MinutesRefused as refused_item:
            return refusal(
                request,
                refused_item.field,
                refused_item.code,
                **refused_item.params,
            )

        if "responsible_name" in changes:
            name = " ".join(str(changes["responsible_name"]).split())[
                : rules.MAX_RESPONSIBLE_NAME
            ]
            try:
                cipher, key_id = encrypted.write(name)
            except encrypted.FieldCryptUnavailable:
                return detail(
                    request,
                    "meetings.transcript.unstorable",
                    http.HTTP_503_SERVICE_UNAVAILABLE,
                )
            item.responsible_cipher = cipher
            item.responsible_key_id = key_id
            item.responsible_name = ""
            fields += [
                "responsible_cipher",
                "responsible_key_id",
                "responsible_name",
            ]
        if "due_on" in changes:
            item.due_on = changes["due_on"]
            fields.append("due_on")

        if fields:
            item.is_edited = True
            item.save(update_fields=[*fields, "is_edited"])
        return None


# --- approval -------------------------------------------------------------


class RecordingToNote(APIView):
    """`POST /api/v1/recordings/{id}/notes/`.

    Release 2 Phase Q, §7 of the Phase 3 directive: save a meeting's
    summary, its decisions and discussion notes, or an excerpt of its
    transcript, into the Notepad.

    ## It reuses the Notepad rather than resembling it

    §7 says *reuse existing note creation, folders, tags, attachments and
    search functionality*, and the way to actually do that is to write a
    `Note` — the same row the notepad screen lists, with the same folder,
    the same tags and the same search. Nothing here is a second kind of
    note. The only thing added is a **link**, `MeetingNote`, so the
    Notepad can stay a place that knows nothing about meetings.

    `source=minutes` on the note is Stage 6's field doing its job: a
    reader is entitled to know that what they are looking at was generated
    from a recording rather than typed.

    ## Retrying does not leave two copies

    §7 asks for that explicitly, and the answer is a unique constraint on
    `(recording, keep, source_segment)` rather than an idempotency key:
    the triple **is** *the same thing saved twice*. A second call finds the
    row and rewrites the note it points at, which is the answer
    `MinutesApprove` already gives for minutes.

    What that means in practice: saving the summary twice updates one
    note, and saving two different lines of the transcript makes two.

    ## Approved minutes are not one of the three

    They already have a path — approval writes the note — so a second one
    would be two answers to *where did these minutes go*, and the first is
    the one the owner signed.
    """

    def post(self, request, pk: int):
        from django.db import transaction

        recording = _my_recording(request, pk)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        sent = _read(KeepWrite, request)
        try:
            keep = rules.checked_keep(sent.get("keep"))
        except rules.MinutesRefused as refused_keep:
            return refusal(
                request,
                refused_keep.field,
                refused_keep.code,
                **refused_keep.params,
            )

        built = self._text_for(request, recording, keep, sent)
        if not isinstance(built, tuple):
            return built
        title, body, segment = built

        if not body.strip():
            # Nothing to save. A refusal rather than an empty note,
            # because an empty note in somebody's Notepad is worse than
            # being told there was nothing to file: they would go looking
            # for the thing it was supposed to hold.
            return refusal(request, "keep", "meetings.note.nothing")

        from notes.models import Note, Source

        with transaction.atomic():
            link = MeetingNote.objects.filter(
                recording=recording, keep=keep, source_segment=segment
            ).first()

            if link is None:
                note = Note.objects.create_for(
                    request.user,
                    title=title,
                    body=body,
                    source=Source.MINUTES,
                )
                MeetingNote.objects.create(
                    recording=recording,
                    note=note,
                    keep=keep,
                    source_segment=segment,
                )
                created = True
            else:
                # The same thing saved again. Rewritten rather than
                # duplicated, and rewritten rather than left alone: a
                # summary somebody has since edited is what they want in
                # the Notepad, not the one from before.
                note = link.note
                note.title = title
                note.body = body
                note.save(update_fields=["title", "body"])
                created = False

        _audit(
            Event.NOTE_UPDATED if not created else Event.NOTE_CREATED,
            request,
            note.pk,
            kind="note",
        )

        return Response(
            {
                "note_id": note.pk,
                "keep": keep,
                "already_saved": not created,
            },
            status=http.HTTP_201_CREATED if created else http.HTTP_200_OK,
        )

    def _text_for(self, request, recording, keep, sent):
        """The title and body to file, or a refusal.

        Returns a `(title, body, segment)` triple, or a `Response`. The
        odd shape keeps every refusal at the caller rather than raising
        three kinds of exception through one function.
        """
        strings_language = language.requested(request)

        if keep == rules.EXCERPT_NOTE:
            transcript = Transcript.objects.filter(recording=recording).first()
            if transcript is None:
                return detail(
                    request,
                    "meetings.transcription.nothing",
                    http.HTTP_404_NOT_FOUND,
                )

            index = sent.get("source_index")
            segment = TranscriptSegment.objects.filter(
                transcript=transcript, index=index
            ).first()
            if segment is None:
                return refusal(
                    request, "source_index", "meetings.segment.unknown"
                )

            # The line, and the lines around it. An excerpt of one
            # sentence is rarely what somebody means by *relevant
            # transcript excerpt* — the sentence before it is usually the
            # question it answers.
            span = list(
                TranscriptSegment.objects.filter(
                    transcript=transcript,
                    index__gte=max(0, (index or 0) - 1),
                    index__lte=(index or 0) + EXCERPT_LINES,
                ).order_by("index")
            )
            body = LF.join(encrypted.said(one) for one in span)
            return (recording.title, body, segment)

        minutes = Minutes.objects.owned_by(request.user).filter(
            recording=recording
        ).first()
        if minutes is None:
            return detail(
                request, "meetings.minutes.none", http.HTTP_404_NOT_FOUND
            )

        if keep == rules.SUMMARY_NOTE:
            short = encrypted.short_summary(minutes)
            long_form = encrypted.summary(minutes)
            body = LF.join(one for one in (short, long_form) if one.strip())
            return (recording.title, body, None)

        rows = [
            one
            for one in minutes.items.select_related("source_segment").all()
            # A rejected item is not in the minutes, so it is not in a note
            # made from them. Somebody read it and said it was wrong.
            if one.review != rules.REJECTED
        ]
        # The **export** renderer, which is what `MinutesApprove` uses and
        # for its reason: two renderers would be two documents that drift,
        # and a note made from a meeting should say what a downloaded file
        # says.
        body = exporter.render(
            fmt=exporter.MARKDOWN,
            title=recording.title,
            started_at=recording.started_at.isoformat(timespec="seconds"),
            duration_ms=recording.duration_ms,
            language=minutes.language,
            body="",
            items=[_line_of(one) for one in rules.ordered(rows)],
            state=minutes.state,
            approved_at="",
            tongue=strings_language,
        )
        return (recording.title, body, None)


class MinutesApprove(APIView):
    """`POST /api/v1/minutes/{id}/approve/`.

    Signs the minutes off and **writes a note**, which is the gate for
    this stage: *an approved minute appears in Notepad.*

    ## Why a note and not a third place to look

    Decision D73 settled that the Notepad is where somebody's own writing
    lives, and minutes are writing somebody has now taken responsibility
    for. A separate "approved minutes" list would be a second inbox for
    documents, searchable by different rules, reachable from a different
    screen — and the one thing a person wants to do with approved minutes
    is find them later, which is what the Notepad already does.

    The note carries `source=minutes`, so a reader can tell it came from a
    recording rather than being typed (`notes.models.Source`, named in
    Stage 6 for exactly this).

    ## Idempotent, and that is not a nicety

    A second call returns the **same note**. A client retrying a request
    whose answer it never received must not leave somebody with two copies
    of their minutes in the Notepad — and unlike most retries, this one
    writes into a feature the user browses, so the duplicate would be
    visible and confusing rather than merely wrong.
    """

    def post(self, request, pk: int):
        from django.db import transaction
        from django.utils import timezone

        minutes = _my_minutes(request, pk)
        if minutes is None:
            return detail(
                request, "meetings.minutes.unknown", http.HTTP_404_NOT_FOUND
            )

        if minutes.is_approved:
            # The same approval, not a second one. The note it made is the
            # answer, which is what makes a retry safe.
            return Response(
                {
                    "minutes": minutes_payload(minutes),
                    "note_id": minutes.note_id,
                    "already_approved": True,
                }
            )

        rows = list(minutes.items.select_related("source_segment").all())

        with transaction.atomic():
            note = self._note_for(request, minutes, rows)
            minutes.state = rules.APPROVED
            minutes.approved_at = timezone.now()
            minutes.note = note
            minutes.touch()
            minutes.save(
                update_fields=["state", "approved_at", "note", "updated_at"]
            )

        _audit(Event.MINUTES_APPROVED, request, minutes.pk)
        _audit(Event.NOTE_CREATED, request, note.pk, kind="note")
        # Ids and a count. Never the title, which names a meeting, and
        # never a line of what it says.
        log.info(
            "minutes %s approved into note %s (%d items)",
            minutes.pk,
            note.pk,
            len(rows),
        )

        return Response(
            {
                "minutes": minutes_payload(minutes, items=rows),
                "note_id": note.pk,
                "already_approved": False,
            },
            status=http.HTTP_201_CREATED,
        )

    @staticmethod
    def _note_for(request, minutes, rows):
        """The note these minutes become.

        Rendered with the **export** renderer, in Markdown, so that the
        note and a downloaded file say the same thing — two renderers
        would be two documents that drift. The headings are written in the
        language the approver is reading in, which is the right choice
        here and not elsewhere: this is a document being *authored* now,
        by a person, in front of them.
        """
        from notes.models import Note, Source

        recording = minutes.recording
        body = exporter.render(
            fmt=exporter.MARKDOWN,
            title=recording.title,
            started_at=recording.started_at.isoformat(timespec="seconds"),
            duration_ms=recording.duration_ms,
            language=minutes.language,
            body=encrypted.summary(minutes),
            items=[_line_of(row) for row in rows],
            state=rules.APPROVED,
            approved_at="",
            tongue=language.requested(request),
        )

        return Note.objects.create_for(
            request.user,
            title=recording.title,
            body=body,
            source=Source.MINUTES,
        )


def _line_of(item: MinutesItem) -> exporter.Line:
    """One item, in the shape the renderer wants."""
    return exporter.Line(
        kind=item.kind,
        text=encrypted.statement(item),
        at_ms=item.source_segment.start_ms,
        responsible_name=encrypted.responsible(item),
        due_on=item.due_on,
        state=item.state,
    )


# --- export ---------------------------------------------------------------



class RecordingExport(APIView):
    """`GET /api/v1/recordings/{id}/export/?format=md|txt&transcript=true`.

    The record as a file. Markdown or plain text — decision **D78**: PDF
    adds a rendering dependency and waits until somebody wants it.

    The transcript is **off by default**. An export is the document
    somebody forwards, and ninety minutes of verbatim speech attached to a
    one-page summary is how other people's words end up in an email thread
    nobody meant to send them to. Asking for it is a deliberate act.

    Audited, for the reason downloading the audio is: an owner asking
    *"what has been taken out of my account"* means the document too — and
    this is the thing most likely to be sent to somebody who was not in
    the room.
    """

    #: See `IgnoreTheFormatQuery`. `?format=` is this endpoint's
    #: parameter, not DRF's.
    content_negotiation_class = IgnoreTheFormatQuery

    def get(self, request, pk: int):
        from django.http import HttpResponse

        recording = _my_recording(request, pk, include_deleted=True)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        fmt = (request.query_params.get("format") or exporter.MARKDOWN).strip().lower()
        if fmt not in exporter.FORMATS:
            return refusal(
                request,
                "format",
                "meetings.export.format.unsupported",
                format=fmt or "that",
                options=", ".join(exporter.FORMATS),
            )

        wants_transcript = (
            request.query_params.get("transcript", "").lower()
            in ("1", "true", "yes")
        )

        minutes = Minutes.objects.owned_by(request.user).filter(
            recording=recording, deleted_at__isnull=True
        ).first()
        rows = (
            list(minutes.items.select_related("source_segment").all())
            if minutes
            else []
        )

        spoken = []
        if wants_transcript:
            transcript = Transcript.objects.filter(recording=recording).first()
            if transcript is not None:
                spoken = [
                    exporter.Spoken(
                        at_ms=one.start_ms,
                        speaker_label=one.speaker_label,
                        text=encrypted.said(one),
                    )
                    for one in TranscriptSegment.objects.filter(
                        transcript=transcript
                    ).order_by("index")
                ]

        document = exporter.render(
            fmt=fmt,
            title=recording.title,
            started_at=recording.started_at.isoformat(timespec="seconds"),
            duration_ms=recording.duration_ms,
            language=(minutes.language if minutes else recording.language_hint),
            body=(encrypted.summary(minutes) if minutes else ""),
            items=[_line_of(row) for row in rows],
            state=(minutes.state if minutes else rules.DRAFT),
            approved_at=(
                minutes.approved_at.isoformat(timespec="seconds")
                if minutes and minutes.approved_at
                else ""
            ),
            segments=spoken,
            tongue=language.requested(request),
        )

        _audit(Event.MINUTES_EXPORTED, request, recording.pk, kind="recording")

        answer = HttpResponse(
            document.encode("utf-8"), content_type=exporter.CONTENT_TYPES[fmt]
        )
        name = exporter.filename_for(
            title=recording.title,
            started_at=recording.started_at.isoformat(timespec="seconds"),
            fmt=fmt,
        )
        # `attachment` and a sanitised name: the title is the user's own
        # words and a header is not the place to find out what is in them.
        answer["Content-Disposition"] = f'attachment; filename="{name}"'
        return answer

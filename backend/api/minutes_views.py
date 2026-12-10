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
    Minutes,
    MinutesItem,
    Recording,
    Transcript,
    TranscriptSegment,
)

from . import language
from .errors import detail, refusal, refused
from .jobs_views import payload as jobs_payload
from .serializers import Refusing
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
        "body": encrypted.summary(minutes),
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
    for row in rows:
        counts[row.kind] = counts.get(row.kind, 0) + 1
        if row.kind == rules.ACTION and row.state == rules.OPEN:
            open_actions += 1
    counts["total"] = len(rows)
    counts["open_actions"] = open_actions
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
    items = serializers.ListField(required=False, child=serializers.DictField())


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


# --- helpers --------------------------------------------------------------


def _read(form_class, request, *, partial: bool = False):
    """One validated form, or a refusal already in the right language.

    The same helper `notes_views` and `recordings` use: the language goes
    in the context so `Refusing` can word a length limit, and DRF's own
    refusals are **raised** rather than returned, because
    `Response(form.errors)` skips the handler that turns DRF's `required`
    into this project's catalogue and answers a Kiswahili client in
    English.
    """
    form = form_class(
        data=request.data if isinstance(request.data, dict) else {},
        partial=partial,
        context={"language": language.requested(request)},
    )
    form.is_valid(raise_exception=True)
    return form.validated_data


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


class _IgnoreTheFormatQuery(DefaultContentNegotiation):
    """Let `?format=` mean the export's format and not DRF's renderer.

    DRF's `URL_FORMAT_OVERRIDE` is `"format"`, so it reads that query
    parameter before a view runs and raises **404** for a value that is
    not one of its renderers. `?format=pdf` therefore answered *"that
    recording does not exist"* — a worse answer than the refusal this
    endpoint exists to give — and `?format=json` selected DRF's JSON
    renderer and never reached the view at all.

    Overridden here and **not** globally: turning the setting off would
    change how every other endpoint negotiates, and this is the one view
    in the product that answers with a raw `HttpResponse` and uses no
    renderer, so there is nothing for negotiation to decide.

    Found by `tests/test_api_minutes.py`, which asserted a 400 for five
    formats that are not supported and got a 404 for four of them.
    """

    def select_renderer(self, request, renderers, format_suffix=None):
        return renderers[0], renderers[0].media_type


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

    #: See `_IgnoreTheFormatQuery`. `?format=` is this endpoint's
    #: parameter, not DRF's.
    content_negotiation_class = _IgnoreTheFormatQuery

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

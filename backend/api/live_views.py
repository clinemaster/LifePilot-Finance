"""Live transcription, the voices in a meeting, and what a sentence used to say.

Release 2 Phase M's HTTP surface. Its own module rather than more of
`api/recordings.py`, which is `minutes_views.py`'s precedent: that file is
already 1,300 lines and holds the recording, its audio and its transcript,
and three endpoints about a credential have nothing to do with any of it.

Everything here is scoped to the authenticated owner by the same two
mechanisms as the rest of the service — `IsAccountOwner` from the settings
default, and `Recording.objects.owned_by` for the row — so a recording
belonging to somebody else is a 404 and not a 403. Phase 1B step 5's rule:
a stranger learns nothing from the difference between *not yours* and *not
there*.

## The three things this module is careful about

**A key is a credential, not a figure.** `POST .../live/` is the only
endpoint in this product that answers with something a client can
authenticate elsewhere with. It is throttled on its own scope, charged
against a daily allowance, audited, and the key it returns is never
written down.

**A finalised transcript arrives from a client.** It is the one transcript
in the product this server did not fetch itself, which is inherent in a
direct stream. `segments.from_soniox` and `segments.normalise` apply the
same ceilings, splits and `is_final` filter as an uploaded one, and the
session row records that it came from a live stream, so a reader can tell
the two apart.

**A speaker alias is the owner naming a voice.** Not identification. See
`meetings/models.py`'s `SpeakerAlias`, which is where that boundary is
written down, and `limits.MAX_SPEAKER_LABEL`, which has said so since
Stage 9.
"""

from __future__ import annotations

import logging

from django.utils import timezone
from rest_framework import serializers
from rest_framework import status as http
from rest_framework.response import Response
from rest_framework.views import APIView

from audit.models import Event
from jobs.registry import JobFailed
from meetings import encrypted, limits, live, revisions, soniox
from meetings.models import (
    LiveSession,
    LiveState,
    Recording,
    Transcript,
    TranscriptSegment,
)

from .errors import detail, refusal
from .recordings import _audit, _found, transcript_summary
from .serializers import Refusing, validated as _read
from .throttling import LiveSessionThrottle

log = logging.getLogger(__name__)


# --- payloads -------------------------------------------------------------


def session_payload(session: LiveSession) -> dict:
    """One live session, as a record of having asked.

    **No key**, ever, in any state. The key is returned exactly once, by
    `RecordingLive.post`, from the provider's own answer — it is never
    stored, so there is nothing here to leak.
    """
    return {
        "id": session.pk,
        "recording_id": session.recording_id,
        "state": session.state,
        "provider": session.provider,
        # The provider's own tracking id, so an owner querying a bill can
        # match a line on it to a row here. Opaque and holding nothing
        # about the meeting.
        "client_reference_id": session.client_reference_id,
        "expires_at": session.expires_at.isoformat(timespec="seconds"),
        "requested_at": session.requested_at.isoformat(timespec="seconds"),
        "started_at": (
            session.started_at.isoformat(timespec="seconds")
            if session.started_at
            else None
        ),
        "finished_at": (
            session.finished_at.isoformat(timespec="seconds")
            if session.finished_at
            else None
        ),
        # Named for the claim it is: the audio never passed through this
        # server, so this is what the client said and not what was
        # measured. See `meetings/live.py`.
        "claimed_audio_ms": session.claimed_audio_ms,
        "segment_count": session.segment_count,
        "failure_code": session.failure_code or None,
        "is_open": session.is_open,
    }


def revision_payload(one: dict) -> dict:
    """One version of one sentence."""
    return {
        "index": one["index"],
        "source": one["source"],
        "text": one["text"],
        "created_at": one["created_at"].isoformat(timespec="seconds"),
    }


# --- what a client may send -----------------------------------------------


class LiveStateWrite(Refusing):
    """Telling the server how a live session is going.

    Two states and no more: a client may say it has started streaming and
    may say it failed. It may **not** say `finished` — that is what
    `POST .../finalise/` means, and a client that could set the state
    directly could mark a session finished with no transcript behind it.
    """

    state = serializers.ChoiceField(choices=[LiveState.STREAMING, LiveState.FAILED])
    failure_code = serializers.CharField(max_length=60, required=False, allow_blank=True)


class FinaliseWrite(Refusing):
    """Handing back what the provider streamed.

    `tokens` is the provider's own token list, passed through untouched
    for `segments.from_soniox` to read. A `JSONField` because its shape is
    the provider's and not this product's — validating each token here
    would be a second copy of that parser, and the parser already treats
    everything in it as untrusted.
    """

    tokens = serializers.JSONField()
    claimed_audio_ms = serializers.IntegerField(required=False, min_value=0)


class SpeakerWrite(Refusing):
    """Naming one of the voices.

    The label is in the URL, so this carries only the name. An empty name
    **removes** the alias rather than storing a blank one, which is what a
    person clearing a field means — and a blank encrypted value would be
    a row that costs a decryption to discover it says nothing.
    """

    name = serializers.CharField(
        max_length=limits.MAX_SPEAKER_NAME, required=False, allow_blank=True
    )


# --- helpers --------------------------------------------------------------


def _live_limit() -> int:
    from django.conf import settings as django_settings

    return int(getattr(django_settings, "LIFEPILOT_LIVE_DAILY_LIMIT", 10))


def _sessions_today(owner) -> int:
    """How many live sessions this account has started since midnight.

    Counted from the rows rather than from a column somebody has to keep,
    which is how every other allowance in this product is counted
    (`_transcriptions_today`, OCR's, the assistant's). A failed mint
    counts: the request reached the provider, and an allowance that only
    counted successes would let a client in a retry loop spend nothing
    while hammering a paid endpoint.
    """
    from datetime import timedelta

    midnight = timezone.localtime().replace(
        hour=0, minute=0, second=0, microsecond=0
    )
    return (
        LiveSession.objects.owned_by(owner)
        .filter(requested_at__gte=midnight)
        .filter(requested_at__lt=midnight + timedelta(days=1))
        .count()
    )


def _session_for(request, pk: int) -> LiveSession | None:
    """One of this account's live sessions, or None."""
    return (
        LiveSession.objects.owned_by(request.user)
        .select_related("recording")
        .filter(pk=pk)
        .first()
    )


def _labels_in(transcript: Transcript) -> set[str]:
    """Every speaker label this transcript actually uses.

    Read from the segments rather than trusted from the client, because an
    alias for a voice that is not in the meeting is a row that can never
    be shown and a label a client invented is a label that would sit in
    the table for ever.
    """
    return {
        label
        for label in TranscriptSegment.objects.filter(transcript=transcript)
        .values_list("speaker_label", flat=True)
        .distinct()
        if label
    }


# --- the endpoints --------------------------------------------------------


class RecordingLive(APIView):
    """`GET` and `POST /api/v1/recordings/{id}/live/`.

    `POST` mints a key and answers with it **once**. `GET` lists the
    sessions this recording has had, which is §5's *track transcription
    requests and their statuses*.
    """

    throttle_classes = [LiveSessionThrottle]

    def get(self, request, pk: int):
        recording = _found(request, pk, include_deleted=True)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        rows = (
            LiveSession.objects.owned_by(request.user)
            .filter(recording=recording)
            .order_by("-requested_at")
        )
        return Response(
            {
                "recording_id": recording.pk,
                "count": rows.count(),
                "results": [session_payload(one) for one in rows],
            }
        )

    def post(self, request, pk: int):
        recording = _found(request, pk)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        # The provider has to be one that can do this at all. `local` is a
        # CLI on this machine and has no socket to offer, so asking it for
        # a live key is a configuration answer rather than a failure of
        # the request — and the sentence says the owner can still record
        # and transcribe afterwards, which is true and is what they need
        # to hear before a meeting starts.
        if not soniox.configured_key():
            return detail(
                request,
                "meetings.live.unavailable",
                http.HTTP_503_SERVICE_UNAVAILABLE,
            )

        spent = _sessions_today(request.user)
        allowed = _live_limit()
        if spent >= allowed:
            return refusal(
                request, "recording_id", "meetings.live.limit", count=allowed
            )

        try:
            session, key = live.start(recording)
        except soniox.SonioxRefused as refused_mint:
            # Their text goes to the log; the owner gets the catalogue's
            # sentence. `live.start` has already written a failed row.
            log.warning(
                "a live key could not be minted for recording %s: %s",
                recording.pk,
                refused_mint,
            )
            return detail(
                request,
                "meetings.live.unavailable",
                http.HTTP_503_SERVICE_UNAVAILABLE,
            )

        _audit(Event.LIVE_TRANSCRIPTION_STARTED, request, recording.pk)

        # The id and the expiry. **Never the key**, which is the one line
        # in this module where that matters most: a log is the first place
        # a credential leaks from, and this one is written on every single
        # live meeting.
        log.info(
            "a live session %s was issued for recording %s, expiring %s",
            session.pk,
            recording.pk,
            session.expires_at.isoformat(timespec="seconds"),
        )

        return Response(
            {
                "session": session_payload(session),
                # The only time this is ever sent.
                "stream": live.start_payload(session, key),
            },
            status=http.HTTP_201_CREATED,
        )


class LiveSessionDetail(APIView):
    """`GET` and `PATCH /api/v1/live/{id}/`."""

    def get(self, request, pk: int):
        session = _session_for(request, pk)
        if session is None:
            return detail(request, "meetings.live.unknown", http.HTTP_404_NOT_FOUND)
        return Response(session_payload(session))

    def patch(self, request, pk: int):
        session = _session_for(request, pk)
        if session is None:
            return detail(request, "meetings.live.unknown", http.HTTP_404_NOT_FOUND)

        if not session.is_open:
            return refusal(request, "state", "meetings.live.closed")

        sent = _read(LiveStateWrite, request, partial=True)
        wanted = sent.get("state")

        if wanted == LiveState.STREAMING:
            live.mark_streaming(session)
        elif wanted == LiveState.FAILED:
            live.fail(
                session,
                code=(sent.get("failure_code") or "meetings.live.unavailable"),
            )

        return Response(session_payload(session))


class LiveSessionFinalise(APIView):
    """`POST /api/v1/live/{id}/finalise/`.

    The client hands back the settled tokens and this stores them as the
    recording's transcript. Its own endpoint rather than a `state` a
    client could PATCH, because *finished* is a claim with a transcript
    behind it and the two must not be settable apart.
    """

    def post(self, request, pk: int):
        session = _session_for(request, pk)
        if session is None:
            return detail(request, "meetings.live.unknown", http.HTTP_404_NOT_FOUND)

        # An expired key is still finalisable, deliberately: the stream
        # ran, the words exist on the device, and refusing them because a
        # clock passed would throw away a meeting somebody recorded. What
        # is refused is finalising **twice**, which would replace a stored
        # transcript with a second copy of itself.
        if session.state in (LiveState.FINISHED, LiveState.FAILED):
            return refusal(request, "state", "meetings.live.closed")

        sent = _read(FinaliseWrite, request)

        try:
            transcript = live.finalise(
                session,
                tokens=sent.get("tokens"),
                claimed_audio_ms=int(sent.get("claimed_audio_ms") or 0),
            )
        except JobFailed as unstorable:
            # `transcribe._store` is shared with the job that transcribes
            # an uploaded recording, and it raises `JobFailed` carrying a
            # **refusal code** — so the code is read off the exception
            # rather than guessed here, and a new one it learns to raise
            # is worded without this view changing.
            #
            # The first version of this block caught
            # `FieldCryptUnavailable`, which `_store` catches itself and
            # never lets out: a server with no field key answered **500**
            # to a finalise instead of refusing. Found by
            # `tests/test_api_live.py`, which is why that test asserts the
            # status and the code rather than only that it did not store
            # anything.
            # `.code`, not `str(...)`: the exception renders its English
            # sentence as its message and carries the code beside it, the
            # same shape `TranscriptionUnavailable` has. Sending the
            # message would put an English sentence where a code belongs
            # and `errors.detail` would then fail to word it at all.
            code = unstorable.code or "meetings.transcript.unstorable"
            log.warning("a live transcript could not be stored: %s", code)
            return detail(
                request, code, http.HTTP_503_SERVICE_UNAVAILABLE, **unstorable.params
            )

        if transcript is None or transcript.segment_count == 0:
            # Not a failure of the session — a microphone in a bag streams
            # perfectly and says nothing — so the row is finished and the
            # client is told there were no words.
            return refusal(request, "tokens", "meetings.live.nothing")

        _audit(Event.TRANSCRIPTION_REQUESTED, request, session.recording_id)

        return Response(
            {
                "session": session_payload(session),
                "transcript": transcript_summary(transcript),
            },
            status=http.HTTP_201_CREATED,
        )


class RecordingSpeakers(APIView):
    """`GET /api/v1/recordings/{id}/speakers/`.

    Every voice the transcript tells apart, and what the owner calls each
    one where they have said.
    """

    def get(self, request, pk: int):
        recording = _found(request, pk, include_deleted=True)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        transcript = Transcript.objects.filter(recording=recording).first()
        if transcript is None:
            return detail(
                request, "meetings.transcript.unknown", http.HTTP_404_NOT_FOUND
            )

        from meetings.models import SpeakerAlias

        named = {
            alias.label: encrypted.speaker(alias)
            for alias in SpeakerAlias.objects.filter(recording=recording)
        }

        return Response(
            {
                "recording_id": recording.pk,
                # The ceiling is the provider's own, not one chosen here
                # — see `limits.MAX_SPEAKERS`.
                "max_speakers": limits.MAX_SPEAKERS,
                "results": [
                    {"label": label, "name": named.get(label, "")}
                    for label in sorted(_labels_in(transcript))
                ],
            }
        )


class RecordingSpeakerDetail(APIView):
    """`PUT` and `DELETE /api/v1/recordings/{id}/speakers/{label}/`."""

    def put(self, request, pk: int, label: str):
        recording = _found(request, pk)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        transcript = Transcript.objects.filter(recording=recording).first()
        if transcript is None:
            return detail(
                request, "meetings.transcript.unknown", http.HTTP_404_NOT_FOUND
            )

        if label not in _labels_in(transcript):
            return refusal(
                request, "label", "meetings.speaker.unknown", label=label
            )

        sent = _read(SpeakerWrite, request, partial=True)
        name = " ".join((sent.get("name") or "").split())

        from meetings.models import SpeakerAlias

        if not name:
            # Clearing a name removes the row. See `SpeakerWrite`.
            SpeakerAlias.objects.filter(recording=recording, label=label).delete()
            return Response({"label": label, "name": ""})

        try:
            cipher, key_id = encrypted.write(name)
        except encrypted.FieldCryptUnavailable:
            return detail(
                request,
                "meetings.transcript.unstorable",
                http.HTTP_503_SERVICE_UNAVAILABLE,
            )

        SpeakerAlias.objects.update_or_create(
            recording=recording,
            label=label,
            defaults={
                "name_cipher": cipher,
                "name_key_id": key_id,
                "updated_at": timezone.now(),
            },
        )

        # The label, never the name. A name is the personal data this row
        # exists to hold, and a log is not where it goes.
        _audit(Event.SPEAKER_NAMED, request, recording.pk)

        return Response({"label": label, "name": name})

    def delete(self, request, pk: int, label: str):
        recording = _found(request, pk)
        if recording is None:
            return detail(
                request, "meetings.recording.unknown", http.HTTP_404_NOT_FOUND
            )

        from meetings.models import SpeakerAlias

        SpeakerAlias.objects.filter(recording=recording, label=label).delete()
        return Response(status=http.HTTP_204_NO_CONTENT)


class SegmentRevisions(APIView):
    """`GET /api/v1/transcripts/{id}/segments/{index}/revisions/`.

    What this sentence has said, oldest first, revision zero being the
    machine's. §6's *original machine-generated transcript* is this
    endpoint's first row.
    """

    def get(self, request, transcript_id: int, index: int):
        transcript = (
            Transcript.objects.filter(
                recording__in=Recording.objects.owned_by(request.user)
            )
            .filter(pk=transcript_id)
            .first()
        )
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

        history = revisions.history(segment)

        return Response(
            {
                "transcript_id": transcript.pk,
                "index": segment.index,
                # The words as they stand, so a client has the whole story
                # from one request rather than having to hold the segment
                # payload beside this one.
                "current": encrypted.said(segment),
                "is_edited": segment.is_edited,
                # Empty for a segment nobody has corrected, which a reader
                # should take as *one version, the current one* rather
                # than as no words. `count` says the same thing in a
                # number a client can render.
                "count": len(history),
                "results": [revision_payload(one) for one in history],
            }
        )

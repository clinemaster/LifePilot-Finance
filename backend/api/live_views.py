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
from meetings import encrypted, limits, revisions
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

def revision_payload(one: dict) -> dict:
    """One version of one sentence."""
    return {
        "index": one["index"],
        "source": one["source"],
        "text": one["text"],
        "created_at": one["created_at"].isoformat(timespec="seconds"),
    }


# --- what a client may send -----------------------------------------------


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

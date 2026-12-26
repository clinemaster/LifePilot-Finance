"""The shared speech engine's HTTP surface.

Phase 1, §9. Its own module rather than more of `api/voice.py`, which holds
the three *extraction* endpoints: those read a sentence somebody has already
produced and suggest a transaction, a budget or a goal from it. This module
produces the sentence. Two different jobs behind one word, and keeping them
apart is what stops §10's prohibition from eroding — **nothing here creates
anything**, and a module that also held `VoiceExtract` would be one import
away from being asked to.

## What this module may not do, which is most of it

§10 and §14, and they are worth stating at the top because every one of them
is an absence somebody could helpfully add:

- **No business record.** This returns text. It does not create a
  transaction, an income, a task or a note, and it does not call anything
  that does. The user reviews what was heard and posts it themselves, which
  is the separation `api/voice.py` calls the whole safety property of the
  feature.
- **No AI interpretation.** Speech recognition and understanding are
  separate capabilities and this authorisation covers the first.
- **No credential in a response that is not the one that minted it**, and
  none in any log. `session_payload` has no key field in any state, because
  there is no column for it to come from.
- **No transcript to a third party.** The only thing that leaves this server
  is the audio, from the device, to the engine the owner's deployment chose.

## Ownership, the same two mechanisms as everything else

`IsAccountOwner` from the settings default, and `SpeechSession.objects
.owned_by` for the row — so somebody else's session is a **404 and not a
403**. Phase 1B step 5's rule: a stranger learns nothing from the difference
between *not yours* and *not there*.
"""

from __future__ import annotations

import logging
from datetime import timedelta

from django.utils import timezone
from rest_framework import serializers
from rest_framework import status as http
from rest_framework.response import Response
from rest_framework.views import APIView

from audit.models import Event
from meetings import languages
from speech import engine, sessions
from speech.models import (
    SessionState,
    SessionType,
    SpeechSession,
    TranscriptionState,
)

from .errors import detail, refusal
from .recordings import _audit
from .serializers import Refusing, validated as _read
from .throttling import SpeechSessionThrottle

log = logging.getLogger(__name__)

#: How many sessions one list answers with. See `SpeechSessions.get`.
MOST_RECENT = 100


# --- payloads -------------------------------------------------------------


def session_payload(session: SpeechSession) -> dict:
    """One session, as a record of having asked.

    **No credential**, in any state. See the module note.

    `claimed_audio_ms` and `duration_ms` sit beside each other deliberately
    and a client must not confuse them: the first is what the client said it
    streamed, the second is what this server measured between two timestamps
    it wrote itself. When they disagree, the second is the fact.
    """
    return {
        "id": session.pk,
        "session_type": session.session_type,
        "state": session.state,
        "transcription_state": session.transcription_state,
        "provider": session.provider,
        # What the owner said, and what the engine found. Both, because
        # they are allowed to disagree and the disagreement is information:
        # a session hinted `en` that came back `sw` says the hint was a
        # guess and the audio is the evidence.
        "language_hint": session.language_hint or None,
        "detected_language": session.detected_language or None,
        "client_reference_id": session.client_reference_id,
        "expires_at": (
            session.expires_at.isoformat(timespec="seconds")
            if session.expires_at
            else None
        ),
        "created_at": session.created_at.isoformat(timespec="seconds"),
        "started_at": (
            session.started_at.isoformat(timespec="seconds")
            if session.started_at
            else None
        ),
        "ended_at": (
            session.ended_at.isoformat(timespec="seconds")
            if session.ended_at
            else None
        ),
        "claimed_audio_ms": session.claimed_audio_ms,
        "duration_ms": session.duration_ms,
        "credential_count": session.credential_count,
        "interruption_count": session.interruption_count,
        "event_count": session.event_count,
        "final_event_count": session.final_event_count,
        "failure_code": session.failure_code or None,
        "is_open": session.is_open,
    }


def event_payload(one) -> dict:
    """One transcript event, as §7's shape."""
    return {
        "sequence": one.sequence,
        "start_ms": one.start_ms,
        "end_ms": one.end_ms,
        "text": one.text,
        "speaker": one.speaker or None,
        "is_final": one.is_final,
        "language": one.language or None,
        "confidence": one.confidence,
    }


# --- what a client may send -----------------------------------------------


class SessionWrite(Refusing):
    """Asking for a session.

    `language` takes the four hints `meetings/languages.py` has carried since
    Stage 9 — `en`, `sw`, `mixed`, `unknown` — rather than two, because §8's
    automatic detection is `unknown` and a bilingual sentence is `mixed`.
    Defaulting to `unknown` is what keeps the common Kiswahili case from
    being the one that needs configuring.
    """

    session_type = serializers.ChoiceField(
        choices=SessionType.values, default=SessionType.VOICE_INPUT
    )
    language = serializers.ChoiceField(
        choices=list(languages.HINTS), required=False, allow_blank=True
    )


class StateWrite(Refusing):
    """Telling the server how a session is going.

    Four states and no more. A client may **not** say `completed` — that is
    what `POST .../finish/` means, and a client that could set the state
    directly could mark a session finished with nothing stored. Phase M's
    rule, kept.
    """

    state = serializers.ChoiceField(
        choices=list(sessions.STATES_A_CLIENT_MAY_REPORT)
    )
    failure_code = serializers.CharField(
        max_length=60, required=False, allow_blank=True
    )


class EventsWrite(Refusing):
    """A frame of whatever the engine just said.

    `tokens` is the engine's own output, passed through untouched for the
    provider adapter to read. A `JSONField` because its shape is the
    provider's and not this product's: validating each token here would be a
    second copy of that parser, and the parser already treats everything in
    it as untrusted.
    """

    tokens = serializers.JSONField()
    claimed_audio_ms = serializers.IntegerField(required=False, min_value=0)


class FinishWrite(Refusing):
    """Ending a session, with or without one last frame."""

    tokens = serializers.JSONField(required=False)
    claimed_audio_ms = serializers.IntegerField(required=False, min_value=0)


# --- helpers --------------------------------------------------------------


def _limit_for(session_type: str) -> int:
    from django.conf import settings as django_settings

    if session_type == SessionType.MEETING_RECORDING:
        return int(getattr(django_settings, "LIFEPILOT_LIVE_DAILY_LIMIT", 10))
    return int(getattr(django_settings, "LIFEPILOT_VOICE_SESSION_DAILY_LIMIT", 50))


def _started_today(owner, session_type: str) -> int:
    """How many sessions of this kind the account has started since midnight.

    Counted from the rows rather than from a column somebody has to keep,
    which is how every other allowance in this product is counted. **Per
    type**, because §6 says not to mix the two: a person who dictated forty
    expenses should not find they can no longer record a meeting.

    A session that failed counts. The request reached the provider, and an
    allowance that only counted successes would let a client in a retry loop
    spend nothing while hammering a paid endpoint.
    """
    midnight = timezone.localtime().replace(hour=0, minute=0, second=0, microsecond=0)
    return (
        SpeechSession.objects.owned_by(owner)
        .filter(session_type=session_type)
        .filter(created_at__gte=midnight)
        .filter(created_at__lt=midnight + timedelta(days=1))
        .count()
    )


def _session_for(request, pk: int) -> SpeechSession | None:
    return SpeechSession.objects.owned_by(request.user).filter(pk=pk).first()


def _unknown(request):
    return detail(request, "speech.session.unknown", http.HTTP_404_NOT_FOUND)


# --- the endpoints ---------------------------------------------------------


class SpeechSessions(APIView):
    """`GET` and `POST /api/v1/speech/sessions/`.

    `POST` creates a session and issues **no credential** — that is
    `.../start/`, one request later. Two steps rather than one because §6
    asks for a `created` state and because a row that exists before the
    provider is called is what makes a failed credential visible to the
    person whose allowance paid for it.
    """

    def get(self, request):
        rows = SpeechSession.objects.owned_by(request.user).order_by("-created_at")

        kind = request.query_params.get("session_type")
        if kind:
            if kind not in SessionType.values:
                return refusal(request, "session_type", "field.invalid_choice", input=kind)
            rows = rows.filter(session_type=kind)

        # Bounded rather than paginated, and the bound is honest rather than
        # arbitrary: `LIFEPILOT_RETAIN_SPEECH_DAYS` keeps a finished session
        # seven days and the daily allowance is fifty, so the table cannot
        # hold much more than four hundred rows for one account however
        # heavily it is used. `count` is the whole figure, so a client can
        # tell a truncated list from a complete one — which is what a
        # paginator would be for, and the day somebody needs one,
        # `api/recordings.py` has the `limit`/`offset` shape to copy.
        return Response(
            {
                "count": rows.count(),
                "results": [session_payload(one) for one in rows[:MOST_RECENT]],
            }
        )

    def post(self, request):
        sent = _read(SessionWrite, request)
        kind = sent.get("session_type") or SessionType.VOICE_INPUT

        # Asked before anything is written, so somebody is not handed a
        # session that can never be started. It is a configuration answer
        # rather than a failure of the request, and the sentence says what
        # they can do instead.
        if not engine.available():
            return detail(
                request, "speech.unavailable", http.HTTP_503_SERVICE_UNAVAILABLE
            )

        spent = _started_today(request.user, kind)
        allowed = _limit_for(kind)
        if spent >= allowed:
            return refusal(request, "session_type", "speech.session.limit", count=allowed)

        session = sessions.create(
            request.user,
            session_type=kind,
            language_hint=sent.get("language"),
        )
        return Response(session_payload(session), status=http.HTTP_201_CREATED)


class SpeechSessionDetail(APIView):
    """`GET` and `PATCH /api/v1/speech/sessions/{id}/`."""

    def get(self, request, pk: int):
        session = _session_for(request, pk)
        if session is None:
            return _unknown(request)
        return Response(session_payload(session))

    def patch(self, request, pk: int):
        session = _session_for(request, pk)
        if session is None:
            return _unknown(request)

        sent = _read(StateWrite, request, partial=True)
        wanted = sent.get("state")
        if not wanted:
            return Response(session_payload(session))

        try:
            sessions.report(
                session,
                state=wanted,
                failure_code=sent.get("failure_code") or "",
            )
        except sessions.StateRefused as refused_move:
            return refusal(request, "state", refused_move.code, state=wanted)

        return Response(session_payload(session))


class SpeechSessionStart(APIView):
    """`POST /api/v1/speech/sessions/{id}/start/`.

    The **only** endpoint in this module that answers with something a client
    can authenticate elsewhere with. Throttled on its own scope, charged
    against the allowance at creation, audited, and the credential it returns
    is never written down.

    It is also how §4's *recover from interruption* is served: an
    `interrupted` session may be started again, which mints a second
    credential, counts it, and moves the session to `reconnecting`. There is
    no separate resume endpoint, because resuming **is** starting — a
    provider cannot reattach to a socket that has gone, so the honest
    operation is the same one.
    """

    throttle_classes = [SpeechSessionThrottle]

    def post(self, request, pk: int):
        session = _session_for(request, pk)
        if session is None:
            return _unknown(request)

        if session.state in SessionState.settled_states():
            return refusal(request, "state", "speech.session.closed")

        try:
            stream = sessions.start(session)
        except sessions.StateRefused as refused_move:
            return refusal(request, "state", refused_move.code, state=session.state)
        except engine.SpeechUnavailable as refused_mint:
            # Their text goes to the log; the owner gets the catalogue's
            # sentence. `sessions.start` has already written a failed row.
            log.warning(
                "a speech credential could not be minted for session %s: %s",
                session.pk,
                refused_mint,
            )
            return detail(
                request,
                getattr(refused_mint, "code", "speech.unavailable"),
                http.HTTP_503_SERVICE_UNAVAILABLE,
            )

        _audit(
            Event.LIVE_TRANSCRIPTION_STARTED,
            request,
            session.pk,
            kind="speech_session",
        )

        return Response(
            {
                "session": session_payload(session),
                # The only time this is ever sent.
                "stream": stream,
            },
            status=http.HTTP_201_CREATED,
        )


class SpeechSessionEvents(APIView):
    """`GET` and `POST /api/v1/speech/sessions/{id}/events/`.

    `POST` is §7's reconciliation: a frame of the engine's own output goes
    in, and what comes back is a **summary** — how much was stored, how much
    settled, what was dropped and why — never the words. A client already has
    the words; it is the one that sent them.

    `GET` is §9's *retrieve transcript segments*. `?finals_only=true` is the
    narrower read, and it is what a caller wanting the transcript rather than
    the live tail should ask for.
    """

    def get(self, request, pk: int):
        session = _session_for(request, pk)
        if session is None:
            return _unknown(request)

        finals_only = str(request.query_params.get("finals_only", "")).lower() in (
            "1",
            "true",
            "yes",
        )
        found = sessions.events_of(session, finals_only=finals_only)
        return Response(
            {
                "session_id": session.pk,
                "transcription_state": session.transcription_state,
                "count": len(found),
                "results": [event_payload(one) for one in found],
                # §10. The settled text, which is what a caller actually
                # wants and what it would otherwise assemble itself —
                # wrongly, the first time somebody joined provisional events
                # into it.
                "text": sessions.transcript(session),
            }
        )

    def post(self, request, pk: int):
        session = _session_for(request, pk)
        if session is None:
            return _unknown(request)

        sent = _read(EventsWrite, request)

        try:
            heard = engine.provider().heard_from(sent.get("tokens"))
        except engine.SpeechUnavailable:
            # The engine that produced these tokens is no longer configured.
            # The words are still the client's and nothing is lost by
            # refusing: it can send them again when the server is fixed.
            return detail(
                request, "speech.unavailable", http.HTTP_503_SERVICE_UNAVAILABLE
            )

        try:
            summary = sessions.record(
                session,
                heard=heard,
                claimed_audio_ms=sent.get("claimed_audio_ms"),
            )
        except sessions.StateRefused as refused_write:
            if refused_write.code == "speech.transcript.unstorable":
                log.warning(
                    "speech events could not be stored for session %s: %s",
                    session.pk,
                    refused_write.code,
                )
                return detail(
                    request, refused_write.code, http.HTTP_503_SERVICE_UNAVAILABLE
                )
            if refused_write.code == "speech.events.raced":
                # **409 and not 400**, because the request was not wrong: two
                # frames reconciled against the same state and the
                # uniqueness constraint refused the second. The client
                # should send it again, and a 400 would tell it the opposite
                # — that there is something to fix about what it sent.
                return detail(request, refused_write.code, http.HTTP_409_CONFLICT)
            return refusal(request, "tokens", refused_write.code, state=session.state)

        return Response(
            {"session": session_payload(session), "reconciled": summary},
            status=http.HTTP_201_CREATED,
        )


class SpeechSessionFinish(APIView):
    """`POST /api/v1/speech/sessions/{id}/finish/`.

    Ends the session and answers with the finalised text — §10's *return
    finalized text to the calling application*, and the last thing this
    engine does with it. What the caller does next is its own request to an
    endpoint that validates everything again, on its own account.

    One endpoint rather than *store* then *end*, because a client's last
    frame and the end of the session are one event: two requests would let
    them be sent apart, which is how a session ends up `completed` with its
    final sentence missing.
    """

    def post(self, request, pk: int):
        session = _session_for(request, pk)
        if session is None:
            return _unknown(request)

        if session.state in SessionState.settled_states():
            return refusal(request, "state", "speech.session.closed")

        sent = _read(FinishWrite, request, partial=True)

        heard = []
        if sent.get("tokens") is not None:
            try:
                heard = engine.provider().heard_from(sent.get("tokens"))
            except engine.SpeechUnavailable:
                return detail(
                    request, "speech.unavailable", http.HTTP_503_SERVICE_UNAVAILABLE
                )

        try:
            sessions.complete(
                session,
                heard=heard,
                claimed_audio_ms=sent.get("claimed_audio_ms"),
            )
        except sessions.StateRefused as refused_finish:
            if refused_finish.code == "speech.transcript.unstorable":
                log.warning(
                    "a speech session could not be completed: %s", refused_finish.code
                )
                return detail(
                    request, refused_finish.code, http.HTTP_503_SERVICE_UNAVAILABLE
                )
            return refusal(request, "state", refused_finish.code)

        return Response(
            {
                "session": session_payload(session),
                "text": sessions.transcript(session),
                # Said rather than left to be inferred from an empty string:
                # a microphone in a bag streams perfectly and says nothing,
                # and that is a real outcome rather than a failure.
                "nothing_spoken": session.transcription_state
                == TranscriptionState.EMPTY,
            }
        )


class SpeechUsage(APIView):
    """`GET /api/v1/speech/usage/`.

    §9's *retrieve session usage*, and the question a screen asks **before**
    opening a microphone: can this server do speech at all, does the audio
    leave the deployment, and how much of today's allowance is left.

    `sends_audio_offsite` is on the Protocol and reaches the client here
    because sending somebody's voice to a third party is a thing they are
    entitled to understand before it happens — `meetings/transcribe.py`'s
    rule, and the reason that field exists at all.
    """

    def get(self, request):
        try:
            engine_in_use = engine.provider()
        except engine.SpeechUnavailable:
            engine_in_use = None

        per_type = {}
        for kind in SessionType.values:
            allowed = _limit_for(kind)
            spent = _started_today(request.user, kind)
            per_type[kind] = {
                "started_today": spent,
                "daily_limit": allowed,
                "remaining": max(0, allowed - spent),
                "ceiling_seconds": sessions.ceiling_seconds(kind),
            }

        return Response(
            {
                "available": engine_in_use is not None,
                "provider": engine_in_use.name if engine_in_use else None,
                "sends_audio_offsite": (
                    bool(engine_in_use.sends_audio_offsite) if engine_in_use else False
                ),
                "detects_language": (
                    bool(engine_in_use.detects_language) if engine_in_use else False
                ),
                "languages": list(languages.HINTS),
                "sessions": per_type,
            }
        )

"""The life of a speech session: start it, stream to it, recover it, end it.

Phase 1, §4 and §6. Everything a caller does to a session goes through a verb
here — `jobs/queue.py`'s arrangement, and for its reason: a view that wrote
the model directly would be a second place that knew which transitions are
legal, and the first thing to go out of step is the one nobody watches.

## The server knows less than the row suggests

Worth stating before the verbs, because it shapes all of them. The audio goes
from the device **straight to the provider** — `meetings/live.py` sets out
why there is no relay and that reasoning is unchanged, down to this backend
still being WSGI. So:

- This server knows it issued a credential.
- It knows what the client *told* it afterwards.
- It knows nothing about what crossed the wire.

`claimed_audio_ms` is named for the claim it is, and the figure a bill is
checked against is the provider's own usage log, keyed on
`client_reference_id`. Every state from `active` onwards is a report, not an
observation, and `STATES_A_CLIENT_MAY_REPORT` is the list of the ones a
client is allowed to assert.

## What is legal, and what is refused

`TRANSITIONS` is the whole state machine on one screen. Two refusals come out
of it and both matter:

- **A settled session never reopens.** `completed`, `failed` and `cancelled`
  are terminal, so a late frame from a client that did not notice cannot add
  words to a transcript somebody has already been handed.
- **A client may not say `completed`.** That is what `complete()` means, and
  it has a transcript behind it. A client that could set the state directly
  could mark a session finished with nothing stored — which is
  `LiveSessionFinalise`'s rule from Phase M, kept.
"""

from __future__ import annotations

import logging

from django.db import IntegrityError, transaction
from django.utils import timezone

from meetings import languages

from . import engine, events as reconciliation, stored
from .models import (
    SessionState,
    SessionType,
    SpeechSession,
    TranscriptEvent,
    TranscriptionState,
)

log = logging.getLogger(__name__)


#: How long one dictation may run.
#:
#: Two minutes. Not a guess dressed as a constant: the longest thing anybody
#: says to this product in one breath is a sentence with an amount, a
#: merchant and a date in it, and `voice.py` has been reading those since
#: Release 2 Phase F. A ceiling is what stops a phone in somebody's pocket
#: streaming to a paid engine until the battery goes, and for dictation it
#: can be short enough to make that cheap.
VOICE_INPUT_CEILING_SECONDS = 120


def ceiling_seconds(session_type: str) -> int:
    """The longest a session of [session_type] may run.

    A meeting takes `storage.MAX_DURATION_MS` and not a number of its own,
    because D72's ninety minutes is *the longest meeting this product
    accepts* and a live stream is a meeting. Two ceilings would eventually
    disagree and the one that is wrong is whichever a reader did not check.
    """
    if session_type == SessionType.MEETING_RECORDING:
        from lifepilot_api import storage

        return max(1, int(storage.MAX_DURATION_MS / 1000))
    return VOICE_INPUT_CEILING_SECONDS


#: The states a credential may be issued for.
#:
#: Four, and each for a different reason. `created` is the ordinary first
#: one. `connecting` is a **retry**: a client that never saw the answer to
#: its first request has to be able to ask again, and refusing it would
#: strand a session nobody could start. `interrupted` and `reconnecting` are
#: §4's *recover from interruption*.
#:
#: `active` is deliberately absent. A session with audio flowing already has
#: a credential, so a client asking for a second one is reporting an
#: interruption without saying so — and saying so is what keeps
#: `interruption_count` an honest figure rather than a guess.
STATES_A_CREDENTIAL_MAY_BE_ISSUED_FOR = (
    SessionState.CREATED,
    SessionState.CONNECTING,
    SessionState.INTERRUPTED,
    SessionState.RECONNECTING,
)


#: Which states a client is allowed to assert about its own session.
#:
#: Not `completed` (that is `complete()`, which has a transcript behind it)
#: and not `created` (a session does not go back to not having been asked
#: for).
STATES_A_CLIENT_MAY_REPORT = (
    SessionState.ACTIVE,
    SessionState.INTERRUPTED,
    SessionState.FAILED,
    SessionState.CANCELLED,
)


#: The state machine, as *from* → *the states it may move to*.
#:
#: Spelled out rather than inferred from a rule, because the rules are not
#: uniform: an interrupted session may be reconnected but a failed one may
#: not, and a reconnecting session goes back to `active` rather than to
#: `connecting`.
TRANSITIONS: dict[str, tuple[str, ...]] = {
    SessionState.CREATED: (
        SessionState.CONNECTING,
        SessionState.FAILED,
        SessionState.CANCELLED,
    ),
    SessionState.CONNECTING: (
        SessionState.ACTIVE,
        SessionState.INTERRUPTED,
        SessionState.COMPLETED,
        SessionState.FAILED,
        SessionState.CANCELLED,
    ),
    SessionState.ACTIVE: (
        SessionState.INTERRUPTED,
        SessionState.COMPLETED,
        SessionState.FAILED,
        SessionState.CANCELLED,
    ),
    SessionState.INTERRUPTED: (
        SessionState.RECONNECTING,
        SessionState.COMPLETED,
        SessionState.FAILED,
        SessionState.CANCELLED,
    ),
    SessionState.RECONNECTING: (
        SessionState.ACTIVE,
        SessionState.INTERRUPTED,
        SessionState.COMPLETED,
        SessionState.FAILED,
        SessionState.CANCELLED,
    ),
    # Terminal, all three. Listed with empty tuples rather than left out, so
    # that a reader can see the machine is complete and a test can walk it.
    SessionState.COMPLETED: (),
    SessionState.FAILED: (),
    SessionState.CANCELLED: (),
}


class StateRefused(Exception):
    """A transition the state machine does not allow.

    Carries the refusal code the edge words, so a view does not decide what
    an illegal move is called.
    """

    def __init__(self, *, code: str = "speech.session.closed"):
        super().__init__(code)
        self.code = code


def may_move(session: SpeechSession, to: str) -> bool:
    return to in TRANSITIONS.get(session.state, ())


# --- starting -------------------------------------------------------------


def create(owner, *, session_type: str, language_hint: object = None) -> SpeechSession:
    """A session row, before any credential exists.

    Created and then started, in two steps, which is deliberate: §6 asks for
    a `created` state, and a row that exists before a provider is called is
    what makes a failed credential *visible* to the person whose allowance
    paid for it. `meetings/live.py` learned the same thing the same way.
    """
    kind = session_type if session_type in SessionType.values else SessionType.VOICE_INPUT
    return SpeechSession.objects.create_for(
        owner,
        session_type=kind,
        state=SessionState.CREATED,
        transcription_state=TranscriptionState.PENDING,
        language_hint=languages.normalised(language_hint),
    )


def start(session: SpeechSession) -> dict:
    """Mint a credential and hand back what the client needs to connect.

    Returns the **stream payload**, which is the only time a credential is
    ever sent and is never stored — `SpeechSession` has no column for it and
    must never have one.

    Deliberately **not** `transaction.atomic`: a failed mint has to leave a
    `failed` row behind, and an atomic block would roll it back on the way
    out through the raise. That is `meetings/live.py`'s lesson, where the
    function promised a visible failed session in its own docstring and an
    `@transaction.atomic` above it delivered nothing.
    """
    if session.state not in STATES_A_CREDENTIAL_MAY_BE_ISSUED_FOR:
        raise StateRefused()

    engine_in_use = engine.provider()
    reference = session.client_reference_id or engine_in_use.reference()
    ceiling = ceiling_seconds(session.session_type)

    session.provider = engine_in_use.name
    session.client_reference_id = reference
    session.save(update_fields=["provider", "client_reference_id"])

    try:
        credential = engine_in_use.credential(
            ceiling_seconds=ceiling, reference=reference
        )
    except engine.SpeechUnavailable as refused:
        log.warning(
            "a speech credential could not be minted for session %s: %s",
            session.pk,
            refused,
        )
        fail(session, code=getattr(refused, "code", "speech.unavailable"))
        raise

    expires_at = _expiry_from(credential, fallback=timezone.now())

    resumed = session.state in (SessionState.INTERRUPTED, SessionState.RECONNECTING)
    session.state = SessionState.RECONNECTING if resumed else SessionState.CONNECTING
    session.expires_at = expires_at
    session.credential_count += 1
    if session.started_at is None:
        session.started_at = timezone.now()
    session.save(
        update_fields=[
            "state",
            "expires_at",
            "credential_count",
            "started_at",
        ]
    )

    # The id and the expiry. **Never the credential**, which is the one line
    # in this module where that matters most: a log is the first place a
    # credential leaks from, and this one is written on every session.
    log.info(
        "a speech credential was issued for session %s (%s), expiring %s",
        session.pk,
        session.session_type,
        expires_at.isoformat(timespec="seconds"),
    )

    return stream_payload(session, credential, engine_in_use)


def stream_payload(session: SpeechSession, credential: dict, engine_in_use) -> dict:
    """What the client needs to open the stream, and nothing it does not.

    `authorization` says *how* to send the key rather than leaving the app to
    work it out, because the engine that shaped this deprecated the start
    message's `api_key`
    field on **15 January 2027** and a client that sends it there is refused
    from that date. Telling the app the mechanism is the difference between
    this working in February and not.
    """
    return {
        "session_id": session.pk,
        "provider": engine_in_use.name,
        "sends_audio_offsite": bool(engine_in_use.sends_audio_offsite),
        "websocket_url": engine_in_use.websocket_url(),
        "api_key": credential.get("api_key", ""),
        "expires_at": (
            session.expires_at.isoformat(timespec="seconds")
            if session.expires_at
            else None
        ),
        "authorization": {
            "header": "Authorization: Bearer <api_key>",
            "protocols": ["<scheme>", "<api_key>"],
            "in_start_message": False,
        },
        "config": engine_in_use.stream_config(
            language=languages.for_provider(session.language_hint),
            session_type=session.session_type,
        ),
        "max_session_duration_seconds": ceiling_seconds(session.session_type),
    }


def _expiry_from(credential: dict, *, fallback):
    """Their expiry, or our own arithmetic where it is unreadable.

    Never raises on a malformed answer: a credential that works and an
    expiry this server could not parse is still a usable session, and
    refusing it over a date format would throw away something the owner can
    use.
    """
    from datetime import timedelta
    from datetime import timezone as clock

    from django.utils.dateparse import parse_datetime

    from .engine import KEY_LIFETIME_SECONDS

    stated = credential.get("expires_at")
    if isinstance(stated, str):
        parsed = parse_datetime(stated)
        if parsed is not None:
            if timezone.is_naive(parsed):
                parsed = timezone.make_aware(parsed, clock.utc)
            return parsed
    return fallback + timedelta(seconds=KEY_LIFETIME_SECONDS)


# --- what a client reports -------------------------------------------------


def report(session: SpeechSession, *, state: str, failure_code: str = "") -> SpeechSession:
    """The client says how it is going.

    One verb for the four states a client may assert, because they differ in
    what they record and not at all in who is allowed to say them.
    """
    if state not in STATES_A_CLIENT_MAY_REPORT:
        raise StateRefused(code="speech.session.state.refused")
    if not may_move(session, state):
        raise StateRefused()

    if state == SessionState.ACTIVE:
        return mark_active(session)
    if state == SessionState.INTERRUPTED:
        return mark_interrupted(session)
    if state == SessionState.CANCELLED:
        return cancel(session)
    return fail(session, code=failure_code or "speech.unavailable")


def mark_active(session: SpeechSession) -> SpeechSession:
    """Audio is flowing — a claim, and the row says so by being `active`."""
    session.state = SessionState.ACTIVE
    if session.started_at is None:
        session.started_at = timezone.now()
    session.save(update_fields=["state", "started_at"])
    return session


def mark_interrupted(session: SpeechSession) -> SpeechSession:
    """The connection dropped, and the words so far are worth keeping.

    §4's *recover from interruption*. Counted, because a session that
    reconnects five times is a session somebody is having a bad time with
    and that is worth being able to see without reading a log.
    """
    session.state = SessionState.INTERRUPTED
    session.interruption_count += 1
    session.save(update_fields=["state", "interruption_count"])
    log.info("speech session %s was interrupted", session.pk)
    return session


def cancel(session: SpeechSession) -> SpeechSession:
    """The person stopped it.

    Not a failure, and the distinction is deliberate: a dictation somebody
    thought better of is the ordinary case, and filing it under *things that
    went wrong* would make the failure count meaningless.
    """
    session.state = SessionState.CANCELLED
    session.ended_at = timezone.now()
    session.save(update_fields=["state", "ended_at"])
    return session


def fail(session: SpeechSession, *, code: str) -> SpeechSession:
    session.state = SessionState.FAILED
    session.failure_code = (code or "")[:60]
    session.ended_at = timezone.now()
    session.save(update_fields=["state", "failure_code", "ended_at"])
    return session


# --- the words --------------------------------------------------------------


def record(session: SpeechSession, *, heard, claimed_audio_ms: int | None = None) -> dict:
    """Reconcile a frame of [heard] into this session's events.

    Returns a summary — counts and the reconciliation's drops — never the
    words. What a caller does with the text is read back through
    `transcript(...)`, which is the one function that decrypts.

    ## The transaction starts below the refusals, deliberately

    An earlier version had `@transaction.atomic` on the whole function, and
    that is `meetings/live.py`'s defect in a new place: the no-field-keys
    branch writes `transcription_state = failed` so the owner can see **why**
    their words were not kept, and an atomic block rolls that write back on
    the way out through the raise. The function would then have promised a
    visible explanation and delivered nothing.

    What does need to be atomic is the write — the retire and the rows that
    replace it are one fact — so the block is around that and nothing else.
    """
    if session.state in SessionState.settled_states():
        raise StateRefused()

    if not stored.available():
        # A server with no field keys refuses rather than storing plaintext.
        # `speech/stored.py` sets out why; the edge words this code. Outside
        # the transaction below, so the row keeps this.
        set_transcription_state(session, TranscriptionState.FAILED)
        raise StateRefused(code="speech.transcript.unstorable")

    with transaction.atomic():
        return _reconcile_into(session, heard, claimed_audio_ms)


def _reconcile_into(
    session: SpeechSession, heard, claimed_audio_ms: int | None
) -> dict:
    """The write half of `record`, inside its transaction."""
    existing = _as_events(
        TranscriptEvent.objects.filter(session=session).order_by("sequence")
    )
    settled = reconciliation.reconcile(existing, heard)

    if settled.retire:
        TranscriptEvent.objects.filter(
            session=session, sequence__in=settled.retire, is_final=False
        ).delete()

    try:
        for one in settled.write:
            TranscriptEvent.objects.update_or_create(
                session=session,
                sequence=one.sequence,
                defaults={
                    "start_ms": one.start_ms,
                    "end_ms": one.end_ms,
                    "speaker": one.speaker,
                    "is_final": one.is_final,
                    "language": one.language,
                    "confidence": one.confidence,
                    **stored.sealed(one.text),
                },
            )
    except IntegrityError as collided:
        # Two frames reconciled against the same state and both claimed a
        # sequence. The constraint is the backstop and it did its job — this
        # turns its answer into something a client can act on instead of a
        # 500, because the right response is *send that frame again*: the
        # next reconciliation reads the row the other frame wrote and either
        # drops the duplicate or continues past it.
        #
        # Unlikely rather than impossible: one phone streams one session, and
        # a retry of the *same* frame is dropped as a duplicate long before
        # it reaches here. What produces it is two different frames at once.
        log.info("a speech frame raced another for session %s", session.pk)
        raise StateRefused(code="speech.events.raced") from collided

    detected = next(
        (one.language for one in settled.write if one.language), ""
    )
    _recount(session, detected_language=detected, claimed_audio_ms=claimed_audio_ms)

    return {
        "stored": len(settled.write),
        "settled": len(settled.settled),
        "provisional": len(settled.provisional),
        "retired": len(settled.retire),
        "dropped": dict(settled.dropped),
        "event_count": session.event_count,
        "final_event_count": session.final_event_count,
    }


def _as_events(rows) -> list[reconciliation.Event]:
    """Stored rows as the pure layer's events.

    The text is **decrypted** here, which is the one place a reconciliation
    needs it: duplicate prevention compares what was said, and a comparison
    of ciphertexts would never match — Fernet is randomised, so the same
    sentence sealed twice is two different byte strings. Worth stating,
    because *compare the ciphers* is the obvious optimisation and it would
    silently disable rule 1.
    """
    return [
        reconciliation.Event(
            sequence=row.sequence,
            start_ms=row.start_ms,
            end_ms=row.end_ms,
            text=stored.said(row),
            speaker=row.speaker,
            language=row.language,
            confidence=row.confidence,
            is_final=row.is_final,
        )
        for row in rows
    ]


def events_of(session: SpeechSession, *, finals_only: bool = False) -> list:
    """This session's events, in order, decrypted."""
    rows = TranscriptEvent.objects.filter(session=session)
    if finals_only:
        rows = rows.filter(is_final=True)
    return _as_events(rows.order_by("sequence"))


def transcript(session: SpeechSession, *, finals_only: bool = True) -> str:
    """The finalised text, as one string.

    §10's *return finalized text to the calling application*, and the
    default is `finals_only` for the reason the flag exists: a provisional
    word handed to a caller as though it were settled is the one thing §7
    forbids.
    """
    return reconciliation.transcript_of(
        events_of(session, finals_only=finals_only), finals_only=finals_only
    )


def _recount(
    session: SpeechSession,
    *,
    detected_language: str = "",
    claimed_audio_ms: int | None = None,
) -> None:
    """Bring the counters and the transcription state back in step.

    Counted from the rows rather than incremented, because `record` both
    writes and retires and an increment would drift the first time a tail
    shrank.
    """
    rows = TranscriptEvent.objects.filter(session=session)
    session.event_count = rows.count()
    session.final_event_count = rows.filter(is_final=True).count()

    if session.event_count == 0:
        session.transcription_state = TranscriptionState.PENDING
    elif session.final_event_count == session.event_count:
        session.transcription_state = TranscriptionState.SETTLED
    else:
        session.transcription_state = TranscriptionState.PARTIAL

    fields = ["event_count", "final_event_count", "transcription_state"]

    if detected_language and not session.detected_language:
        session.detected_language = detected_language[:10]
        fields.append("detected_language")

    if claimed_audio_ms is not None:
        session.claimed_audio_ms = max(0, int(claimed_audio_ms))
        fields.append("claimed_audio_ms")

    session.save(update_fields=fields)


def set_transcription_state(session: SpeechSession, state: str) -> SpeechSession:
    session.transcription_state = state
    session.save(update_fields=["transcription_state"])
    return session


# --- ending -----------------------------------------------------------------


def complete(
    session: SpeechSession, *, heard=None, claimed_audio_ms: int | None = None
) -> SpeechSession:
    """Finish the session, storing any last frame first.

    One verb rather than *store* then *finish*, because a client's last
    frame and the end of the session are one event and two endpoints would
    let them be sent apart — which is how a session ends up `completed` with
    its final sentence missing.

    A session that produced nothing still completes. A microphone in a bag
    streams perfectly and says nothing, and that is a real outcome rather
    than a failure — `transcription_state` is `empty` and says so.
    """
    if session.state in SessionState.settled_states():
        raise StateRefused()

    if heard:
        record(session, heard=heard, claimed_audio_ms=claimed_audio_ms)
    elif claimed_audio_ms is not None:
        _recount(session, claimed_audio_ms=claimed_audio_ms)

    session.state = SessionState.COMPLETED
    session.ended_at = timezone.now()
    if session.event_count == 0:
        session.transcription_state = TranscriptionState.EMPTY
    elif session.final_event_count == session.event_count:
        session.transcription_state = TranscriptionState.SETTLED

    session.save(update_fields=["state", "ended_at", "transcription_state"])

    log.info(
        "speech session %s completed with %d events (%d settled)",
        session.pk,
        session.event_count,
        session.final_event_count,
    )
    return session


def expire_stale() -> int:
    """Cancel sessions whose credential stopped working, and answer how many.

    A session nobody closed is the **ordinary** consequence of an app being
    killed mid-sentence, not an error — so this is a tidy-up and not an
    alarm, and it writes `cancelled` rather than `failed` for the reason
    `cancel()` gives. Bulk, across accounts, and it reaches no provider:
    expiry is a property of a timestamp this server already holds.

    A `created` session has no credential and therefore no expiry, so it is
    never swept here. That is deliberate: it costs nothing, it holds no
    words, and the row is the only evidence that somebody's allowance was
    spent on a request that never got a key.
    """
    overdue = SpeechSession.across_accounts.filter(
        state__in=SessionState.open_states(),
        expires_at__isnull=False,
        expires_at__lt=timezone.now(),
    )
    closed = overdue.update(state=SessionState.CANCELLED, ended_at=timezone.now())
    if closed:
        log.info("%d speech sessions were abandoned and closed", closed)
    return closed

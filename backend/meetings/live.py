"""Live transcription, which this server arranges and does not carry out.

Release 2 Phase M, §5. The audio goes from the device **straight to the
provider**; what happens here is that a short-lived key is minted, a row
is written saying it was, and a finished transcript is taken back.

## Why the audio does not come through this server

The obvious design is a relay: the app streams to LifePilot, LifePilot
streams to Soniox. It was considered and is the wrong trade here, for a
reason that is about this deployment rather than about taste.

This backend is **WSGI** (`lifepilot_api/wsgi.py`). A relay needs a
long-lived bidirectional connection, which means ASGI, an ASGI server, a
channel layer, and a second process in every deployment — infrastructure
this product does not have and whose absence nothing else is waiting on.
§1 of the directive says not to introduce a parallel architecture
unnecessarily, and a second server process to carry bytes we would
immediately forward is the definition of that.

What the relay would buy is control of the bytes, and it is worth naming
what is given up: with a direct stream, **this server never holds the
live audio**, so a live meeting is not stored unless the client also
uploads it. That is a real limitation and it is in §10's report, not
hidden here.

## The key is temporary, single-use and session-capped

Three properties, and each closes something:

- **Temporary** (`expires_in_seconds`) — a key copied off a phone stops
  working within the hour.
- **Single use** (`single_use`) — it opens one connection. A key lifted
  from a client cannot be used beside the owner's own session.
- **Session capped** (`max_session_duration_seconds`) — the connection is
  dropped at the ceiling this product already enforces on a recording,
  so a stream nobody closes cannot bill indefinitely.

The server's own key never leaves the server, which is §5's *never expose
secret API credentials in Flutter*, and Soniox's own guide says the same
thing in the same words: *"Never embed a long-lived API key in a browser
or mobile app. Have your backend mint a temporary API key."*

**Nothing writes the minted key down.** `LiveSession` has no column for
it. A row holding one would turn a single database read into provider
credentials and undo all three properties above.

## What is tracked, and what cannot be

§5 asks that transcription requests and their statuses be tracked.
`LiveSession` is that, and it is honest about its own limits: this server
knows it issued a key, knows what the client *told* it afterwards, and
knows nothing at all about what crossed the wire. `claimed_audio_ms` is
named for the claim it is. The figure a bill is checked against is the
provider's own usage log, keyed on `client_reference_id`.
"""

from __future__ import annotations

import logging

from django.db import transaction
from django.utils import timezone

from lifepilot_api import storage

from . import languages, segments, soniox
from .models import LiveSession, LiveState, Recording

log = logging.getLogger(__name__)

#: How long a minted key stays usable before it is ever connected.
#:
#: Ten minutes. Long enough for somebody to be handed a key, read the
#: consent notice and press record; short enough that a key captured from
#: a log or a crash report is useless by the time anybody reads it. Their
#: ceiling is 3,600 and taking it would be taking an hour of exposure for
#: no gain.
KEY_LIFETIME_SECONDS = 10 * 60


def session_ceiling_seconds() -> int:
    """The longest one live connection may run.

    `storage.MAX_DURATION_MS` and not a number of its own, because D72's
    ninety minutes is *the longest meeting this product accepts* and a
    live stream is a meeting. Two ceilings would eventually disagree, and
    the one that is wrong is whichever a reader did not check.
    """
    return max(1, int(storage.MAX_DURATION_MS / 1000))


def start_payload(session: LiveSession, key: dict) -> dict:
    """What the client needs to open the stream, and nothing it does not.

    The config block is **built here** rather than left to the app, which
    is Rule 1's instinct applied to a provider request: what this product
    asks a transcription engine for — diarization on, language
    identification on, this model — is a decision about the product, and
    an app that assembled it could ask for something different per
    platform or per release.

    `authorization` says *how* to send the key, because Soniox deprecates
    the `api_key` field of the start message on **15 January 2027** and a
    client that sends it there is refused from that date. Telling the app
    the mechanism rather than leaving it to guess is the difference
    between this working in February and not.
    """
    return {
        "session_id": session.pk,
        "provider": session.provider,
        "websocket_url": soniox.realtime_url(),
        "api_key": key["api_key"],
        "expires_at": session.expires_at.isoformat(timespec="seconds"),
        # Either header or protocols list, never both, and never in the
        # start message — their rule, carried through so the app does not
        # have to read their migration note.
        "authorization": {
            "header": "Authorization: Bearer <api_key>",
            "protocols": ["soniox-api-key", "<api_key>"],
            "in_start_message": False,
        },
        "config": {
            "model": soniox.realtime_model(),
            # Their own value for *work it out from the bytes*. The app
            # records m4a or PCM depending on platform and this server
            # does not need to know which.
            "audio_format": "auto",
            "enable_speaker_diarization": True,
            "enable_language_identification": True,
            # The *resolved* hint, which is `en`, `sw` or nothing at
            # all: `mixed` and `unknown` both become None, and omitting
            # the key is how a provider is told to detect rather than
            # assume. Sending `"mixed"` would be sending a language code
            # that is not one.
            **(
                {"language_hints": [resolved]}
                if (resolved := languages.for_provider(session.recording.language_hint))
                else {}
            ),
        },
        "max_session_duration_seconds": session_ceiling_seconds(),
    }


def start(recording: Recording, *, client=None) -> tuple[LiveSession, dict]:
    """Mint a key for [recording] and record that we did.

    The row is written **before** the key is minted and saved again after,
    so a mint that fails leaves a `failed` session rather than nothing: a
    request that cost the owner an allowance slot and produced no key is a
    thing they are entitled to see in their own history.

    **Deliberately not `transaction.atomic`**, and that is the one thing
    to know before changing it. An atomic block would roll the `failed`
    row back on the way out through the raise — so the function would
    promise a visible failed session in the paragraph above and deliver
    nothing, which is the shape of defect that is worst: documented,
    tested by nobody, and discovered by a person wondering where their
    allowance went.

    Raises `soniox.SonioxRefused` where the provider would not issue one.
    """
    reference = soniox.reference_id()
    now = timezone.now()

    session = LiveSession.objects.create_for(
        recording.owner,
        recording=recording,
        provider=soniox.Soniox.name,
        client_reference_id=reference,
        state=LiveState.REQUESTED,
        requested_at=now,
        # Overwritten the moment the key comes back with its real expiry.
        # Not nullable, because a session with no expiry is a session the
        # sweep cannot close.
        expires_at=now,
    )

    built = client or soniox.Client()
    try:
        key = built.temporary_key(
            expires_in_seconds=KEY_LIFETIME_SECONDS,
            max_session_duration_seconds=session_ceiling_seconds(),
            client_reference_id=reference,
        )
    except soniox.SonioxRefused:
        session.state = LiveState.FAILED
        session.failure_code = "meetings.live.unavailable"
        session.finished_at = timezone.now()
        session.save(update_fields=["state", "failure_code", "finished_at"])
        raise

    # Their `expires_at` is the authority rather than our arithmetic: the
    # key stops working when they say it does, and a row that disagreed
    # would have the sweep closing live sessions early.
    session.expires_at = _expiry_from(key, fallback=now)
    session.save(update_fields=["expires_at"])

    log.info(
        "a live transcription key was issued for recording %s (session %s)",
        recording.pk,
        session.pk,
    )
    return session, key


def _expiry_from(key: dict, *, fallback) -> object:
    """Their `expires_at`, or our own arithmetic where it is unreadable.

    Never raises on a malformed answer: a key that works and an expiry
    this server could not parse is still a usable session, and refusing
    it would throw away something the owner can use over a date format.
    """
    from datetime import timedelta
    from datetime import timezone as clock

    from django.utils.dateparse import parse_datetime

    stated = key.get("expires_at")
    if isinstance(stated, str):
        parsed = parse_datetime(stated)
        if parsed is not None:
            # `datetime.timezone.utc`, not `django.utils.timezone.utc`:
            # the latter was removed in Django 5 and this server runs 6.
            # Their timestamps carry a `Z`, so this branch is for a future
            # answer that does not.
            if timezone.is_naive(parsed):
                parsed = timezone.make_aware(parsed, clock.utc)
            return parsed

    return fallback + timedelta(seconds=KEY_LIFETIME_SECONDS)


def mark_streaming(session: LiveSession) -> LiveSession:
    """The client says audio is flowing.

    A claim, and the row says so by being `streaming` rather than
    anything stronger. It exists because the difference between *a key
    was issued and nothing happened* and *a meeting was being recorded
    and the app died* is the difference between a bill to query and a
    transcript to go looking for.
    """
    if session.state == LiveState.REQUESTED:
        session.state = LiveState.STREAMING
        session.started_at = timezone.now()
        session.save(update_fields=["state", "started_at"])
    return session


@transaction.atomic
def finalise(session: LiveSession, *, tokens: object, claimed_audio_ms: int = 0):
    """Store what the client streamed, as this recording's transcript.

    The client hands back the **settled** tokens it received. That is the
    one place in this product where a transcript's words arrive from a
    client rather than from a provider this server called, and three
    things make it safe enough to do:

    - `segments.from_soniox` drops anything `is_final: false`, so a
      provisional guess cannot be stored as settled.
    - `segments.normalise` applies every ceiling and split that an
      uploaded transcript goes through — same code, no second path.
    - The transcript records `provider` as the engine that produced it
      and the session row records that it came from a live stream, so a
      reader can tell the two apart.

    What it cannot do is prove the words came from Soniox rather than from
    a client that made them up. That is inherent in a direct stream —
    the server was not on the wire — and it is in §10's report. The owner
    is the only person who can write to their own transcript anyway, and
    they can already edit every segment by hand.
    """
    from .transcribe import _store  # the one writer; see its docstring

    heard = segments.from_soniox(tokens)

    # Replaces rather than adds, which is `Transcript`'s own rule: one
    # per recording, so nothing has to decide which of two answers the
    # minutes were drawn from.
    existing = getattr(session.recording, "transcript", None)
    if existing is not None:
        existing.delete()

    transcript = _store(session.recording, heard, provider_name=session.provider)

    session.state = LiveState.FINISHED
    session.finished_at = timezone.now()
    session.segment_count = len(heard.segments)
    session.claimed_audio_ms = max(0, int(claimed_audio_ms or 0))
    session.save(
        update_fields=[
            "state",
            "finished_at",
            "segment_count",
            "claimed_audio_ms",
        ]
    )

    log.info(
        "a live session finished: %d segments stored for recording %s",
        len(heard.segments),
        session.recording_id,
    )
    return transcript


def fail(session: LiveSession, *, code: str) -> LiveSession:
    """The client reports that the stream did not work."""
    session.state = LiveState.FAILED
    session.failure_code = code[:60]
    session.finished_at = timezone.now()
    session.save(update_fields=["state", "failure_code", "finished_at"])
    return session


def expire_stale() -> int:
    """Close sessions whose key has stopped working, and answer how many.

    A session nobody closed is the **ordinary** consequence of an app
    being killed mid-meeting, not an error — so this is a tidy-up and not
    an alarm. It is bulk, across accounts, and reaches no provider:
    expiry is a property of a timestamp this server already holds.

    Called by `run_jobs` beside the two job sweeps, for the same reason
    they are: a row that says `streaming` for ever would make the live
    history unreadable and the allowance wrong.
    """
    overdue = LiveSession.across_accounts.filter(
        state__in=LiveState.open_states(), expires_at__lt=timezone.now()
    )
    closed = overdue.update(state=LiveState.EXPIRED, finished_at=timezone.now())
    if closed:
        log.info("%d live transcription sessions were abandoned and closed", closed)
    return closed

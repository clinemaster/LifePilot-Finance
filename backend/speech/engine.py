"""The speech recognition seam: a Protocol, named classes, a map, a factory.

Phase 1, §4. The **eighth** provider seam in this project and shaped like the
seven before it — voice extraction, the assistant, storage, OCR,
transcription, minutes, exchange rates — because the point of a seam is that
the next one is recognisable. A Protocol, named classes, a `PROVIDERS` map,
and a `provider()` that fails loudly rather than quietly falling back.

## What a provider is asked for here, and what it is not

This seam is about **arranging** recognition, not performing it. The audio
goes from the device straight to the provider under a credential this server
mints (`meetings/live.py` explains why there is no relay, and that reasoning
is unchanged), so a provider here answers three questions:

- can you do real time at all, and what does the client need to connect;
- what configuration should the client ask for, for *this* kind of session;
- do you send the audio offsite.

It does **not** take bytes. Transcribing a file that already exists is the
other seam — `meetings/transcribe.py`, which has done it since Stage 9 — and
duplicating it here would be the second copy §14 forbids. `transcribes_files`
on the Protocol is how a caller asks whether the same provider can do both,
so a future phase can route a post-recording transcription without this
module growing a file path.

## Why no view may name an engine

§4 says so, and the reason is the one every seam in this project exists
for: the day an engine is evaluated, the work must be writing one class
and adding one line to a map — not finding every screen and endpoint that
named the last one. `api/speech_views.py` asks `engine.provider()` and
nothing else.

That rule paid for itself here. The one provider this seam ever had was
removed wholesale when recognition moved on-device, and no view changed.

## Nothing is implemented, and that is the state it ships in

The phone recognises speech itself, so there is no work for a server-side
engine to do and none is configured. A deployment that has not been told
otherwise answers `speech.unavailable`, which is honest rather than a
fallback. The seam stays for the shape — see `configured_name`.
"""

from __future__ import annotations

import logging
from typing import Protocol

from django.conf import settings

log = logging.getLogger(__name__)


class SpeechUnavailable(Exception):
    """No engine can be arranged.

    Carries a refusal code because the edge has to word this in the
    reader's language, like every other refusal in this product.
    """

    def __init__(self, message: str = "", *, code: str = "speech.unavailable"):
        super().__init__(message or code)
        self.code = code


class SpeechProvider(Protocol):
    """What a speech recognition engine has to be able to answer.

    Every member is read by `sessions.py` and by nothing else, which is what
    keeps a provider's own vocabulary out of the HTTP layer.
    """

    #: The name in `PROVIDERS`, and what a session row records.
    name: str

    #: Whether the audio leaves this deployment. Carried on the Protocol
    #: rather than looked up per provider, because `meetings/transcribe.py`
    #: established that sending a room full of people's voices to somebody
    #: else is a decision the owner is entitled to understand before it
    #: happens -- and it reaches the client.
    sends_audio_offsite: bool

    #: Whether this engine can be streamed to at all.
    supports_realtime: bool

    #: Whether it can also transcribe a file that already exists, through
    #: the other seam. Asked, never assumed.
    transcribes_files: bool

    #: Whether it can work the language out rather than being told. §8's
    #: automatic detection, and a provider that cannot must say so: being
    #: told nothing and guessing English is how a Kiswahili meeting becomes
    #: confident nonsense.
    detects_language: bool

    def configured(self) -> bool:
        """Whether this deployment has what this provider needs."""
        ...

    def credential(
        self,
        *,
        ceiling_seconds: int,
        reference: str,
    ) -> dict:
        """A short-lived credential for one client connection.

        Must never return the server's own key, and the result must never
        be written to a row or a log. Raises `SpeechUnavailable` where one
        cannot be issued.
        """
        ...

    def stream_config(self, *, language: str | None, session_type: str) -> dict:
        """What the client should ask the engine for.

        Built here rather than in the app, which is Rule 1's instinct
        applied to a provider request: what this product asks a
        transcription engine for is a decision about the product, and an
        app that assembled it could ask for something different per
        platform or per release.
        """
        ...

    def websocket_url(self) -> str:
        """Where the client connects."""
        ...

    def reference(self) -> str:
        """An id for one connection, which the engine echoes back.

        Used to tie a row to a connection without the row holding a
        credential. Listed here because `sessions.start` calls it — it
        was missing from this Protocol for a phase, and the only thing
        that noticed was a stub implementation failing with an
        `AttributeError`. A Protocol that omits a member the code calls
        cannot be implemented from its own documentation.
        """
        ...

    def reference(self) -> str:
        """An opaque id tying a session row to the engine's usage log."""
        ...

    def heard_from(self, payload: object) -> list:
        """A frame of this engine's own output, as `events.Heard`.

        **The one place a provider's wire format is understood.** Everything
        above this line in the stack — `sessions.record`, the views, the
        reconciliation — speaks in `Heard`, which is why §4's *do not couple
        the global voice-input interface to a provider's classes* is a
        property of the code rather than a promise: the payload stops here.

        Must treat everything in the payload as untrusted. A live frame
        arrives from a client, which is inherent in a direct stream.
        """
        ...


#: Every engine this server will speak to, by name.
#:
#: Populated at the bottom of `providers.py`, which is imported here rather
#: than the other way round so that a provider can import the Protocol
#: without a cycle.
#: How long a minted credential stays usable before it is ever connected.
#:
#: Ten minutes: long enough to be handed a key, read a consent notice and
#: press record; short enough that a key captured from a log or a crash
#: report is useless by the time anybody reads it.
#:
#: **On the seam rather than on a provider**, which is where it moved when
#: the one provider was removed. It was never a vendor's number — it is
#: this product's answer to *how long may a credential live* — and a
#: constant that leaves with an implementation is a decision nobody
#: notices losing.
KEY_LIFETIME_SECONDS = 10 * 60

PROVIDERS: dict[str, type] = {}


def configured_name() -> str:
    """Which engine to arrange recognition with.

    **Empty by default since recognition moved on-device.** The one
    provider this seam ever had sent a microphone to a third party, and
    the device does the work now — so a server that has not been told
    otherwise offers nothing rather than reaching for a vendor.

    The seam itself is kept. It is the shape every other provider seam in
    this project has, and the day somebody needs server-mediated
    recognition again, the place to put it is here.
    """
    return str(getattr(settings, "LIFEPILOT_SPEECH_PROVIDER", "") or "")


def provider() -> SpeechProvider:
    """The configured engine, or `SpeechUnavailable`.

    Two different failures, worded the same way to a client and apart in the
    log, because one is a typo and the other is a missing credential:

    - a name nobody implemented, which is a deployment that will never work;
    - a name that is implemented and has nothing to work with, which is a
      deployment one environment variable away from working.
    """
    wanted = configured_name()
    if not wanted:
        # Nothing configured, which is the default. Not an error in the
        # log: it is the ordinary state of every deployment now.
        raise SpeechUnavailable("no speech provider is configured")

    built = PROVIDERS.get(wanted)
    if built is None:
        log.error(
            "LIFEPILOT_SPEECH_PROVIDER is %r, which is not one of %s",
            wanted,
            sorted(PROVIDERS),
        )
        raise SpeechUnavailable(f"no speech provider named {wanted!r}")

    engine = built()
    if not engine.configured():
        log.warning("the %s speech provider is not configured on this server", wanted)
        raise SpeechUnavailable(f"{wanted} is not configured")
    return engine


def available() -> bool:
    """Whether a session could be started right now.

    A question an endpoint asks before it charges somebody an allowance
    slot, so it answers rather than raising.
    """
    try:
        provider()
    except SpeechUnavailable:
        return False
    return True

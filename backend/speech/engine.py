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

## Why the global voice input must not see a Soniox class

§4 says so, and the reason is the one every seam in this project exists for:
the day a second engine is evaluated, the work must be writing one class and
adding one line to a map — not finding every screen and endpoint that named
the first one. `api/speech_views.py` never imports `providers.py`; it asks
`engine.provider()`.

## One provider ships, and it is the one that was already assessed

`soniox` is the only engine in this product that has been through the
assessment R5 and R13 are about, and it arrived in Release 2 Phase M for the
meeting recorder. There is no `local` option here, which is the honest
difference from the transcription seam: a whisper CLI can transcribe a file
on this machine, and nothing in-process can hand a phone a socket to stream
into. A server with no provider configured answers
`speech.unavailable` — *record it and transcribe it afterwards* — rather
than pretending.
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
        """An opaque id tying a session row to the engine's usage log."""
        ...

    def heard_from(self, payload: object) -> list:
        """A frame of this engine's own output, as `events.Heard`.

        **The one place a provider's wire format is understood.** Everything
        above this line in the stack — `sessions.record`, the views, the
        reconciliation — speaks in `Heard`, which is why §4's *do not couple
        the global voice-input interface to Soniox-specific classes* is a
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
PROVIDERS: dict[str, type] = {}


def configured_name() -> str:
    return str(getattr(settings, "LIFEPILOT_SPEECH_PROVIDER", "soniox") or "soniox")


def provider() -> SpeechProvider:
    """The configured engine, or `SpeechUnavailable`.

    Two different failures, worded the same way to a client and apart in the
    log, because one is a typo and the other is a missing credential:

    - a name nobody implemented, which is a deployment that will never work;
    - a name that is implemented and has nothing to work with, which is a
      deployment one environment variable away from working.
    """
    from . import providers  # noqa: F401  (registers the map)

    wanted = configured_name()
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

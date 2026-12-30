"""A speech engine that exists only for the tests.

## Why this is here rather than in `backend/speech/providers.py`

Nothing ships a provider any more. Recognition happens on the device, so
the seam's `PROVIDERS` map is empty and a server answers
`speech.unavailable` — which is the behaviour the product wants and the
behaviour most of these tests assert.

But the session machinery around the seam is still real and still
load-bearing: a row per request, a daily allowance, finalised events that
are never rewritten, and the cross-account rules `test_isolation.py`
walks. Deleting those tests because no vendor ships would be throwing
away the checks and keeping the code.

So this registers a provider for the length of a test. It is the thing a
seam is **for**: `api/speech_views.py` never names an engine, so a stub
registered into the map is indistinguishable from a real one, and the
tests exercise the same path a future provider would take.

It reaches no network and mints nothing secret.
"""

from __future__ import annotations

from uuid import uuid4

import pytest

from speech.engine import PROVIDERS
from speech.events import Heard


class StubSpeech:
    """A provider that answers plausibly and contacts nothing."""

    name = "stub"

    #: False, and it reaches the client. The one claim on this Protocol
    #: that is a promise to a person rather than a fact about a vendor —
    #: so a stub that said True would be teaching the tests to accept a
    #: sentence the product must not show without reason.
    sends_audio_offsite = False
    supports_realtime = True
    transcribes_files = False
    detects_language = True

    def configured(self) -> bool:
        return True

    def credential(self, *, ceiling_seconds: int, reference: str) -> dict:
        # Shaped like a real one and worth nothing. `expires_at` is what
        # `sessions.py` reads; the key is a visible placeholder so that a
        # row or a log that somehow carried it would be obvious rather
        # than mistakable for a secret.
        return {
            "api_key": "<stub-key-not-a-secret>",
            "expires_at": None,
            "reference_id": reference,
            "ceiling_seconds": ceiling_seconds,
        }

    def stream_config(self, *, language: str | None, session_type: str) -> dict:
        return {
            "model": "stub-rt",
            "language": language or "auto",
            "session_type": session_type,
        }

    def websocket_url(self) -> str:
        return "wss://speech.invalid/stream"

    def reference(self) -> str:
        """An id for one connection, which the provider echoes back.

        Called by `sessions.start` and **not on the Protocol** in
        `engine.py` — which this stub found by failing with an
        `AttributeError` rather than by anybody reading both files. A
        Protocol that does not list every member the code calls is a
        Protocol that cannot be implemented from its own documentation.
        """
        # Opaque, and prefixed the way this product's references are:
        # it reaches an engine's usage log, so it must say nothing about
        # the account, the language or the person.
        return f"lp-{uuid4().hex[:12]}"

    def heard_from(self, payload: object) -> list:
        """A frame of this engine's output, as `events.Heard`.

        The one place a provider's wire format is understood, so the stub
        defines the simplest one that could exist: a list of
        `{"text": ..., "is_final": ...}`. Everything above this speaks
        `Heard`, which is what lets a stub stand in for a vendor at all.

        Treats the payload as untrusted, like a real one must: a live
        frame arrives from a client.
        """
        # The **token list**, not the whole body: `speech_views` passes
        # `sent.get("tokens")`. Worth stating, because a stub that took
        # the body would silently read nothing and every event would be
        # dropped with no error anywhere — which is exactly how this was
        # found.
        rows = payload
        if not isinstance(rows, list):
            return []

        heard = []
        for row in rows:
            if not isinstance(row, dict):
                continue
            text = str(row.get("text") or "")
            if not text.strip():
                continue
            heard.append(
                Heard(
                    text=text,
                    is_final=bool(row.get("is_final")),
                    start_ms=int(row.get("start_ms") or 0),
                    end_ms=int(row.get("end_ms") or 0),
                    speaker=str(row.get("speaker") or ""),
                    # Reported per token where the engine detects one.
                    # `sessions.record` reads it to fill
                    # `detected_language`, which is the field §8's
                    # automatic detection is visible in.
                    language=str(row.get("language") or ""),
                )
            )
        return heard


@pytest.fixture
def speech_engine(settings_override):
    """A configured speech provider, for the length of one test.

    Registers into `PROVIDERS` and takes itself back out, so a test that
    wants the *unconfigured* answer — which is every deployment's real
    one — simply does not ask for this fixture.
    """
    PROVIDERS[StubSpeech.name] = StubSpeech
    try:
        with settings_override(LIFEPILOT_SPEECH_PROVIDER=StubSpeech.name):
            yield StubSpeech
    finally:
        PROVIDERS.pop(StubSpeech.name, None)

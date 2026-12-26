"""Soniox, as this seam's one engine.

Phase 1, §5. Every name here was checked against `docs.soniox.com` on
**2026-12-26** and none was invented — the table is in
`docs/SPEECH_PHASE_1_ASSESSMENT.md` §2, and `meetings/soniox.py` carries the
same discipline from Release 2 Phase M.

## This class performs no HTTP of its own

`meetings.soniox.Client` already mints temporary keys, against the documented
`POST /v1/auth/temporary-api-key`, with the retry policy, the timeout, the
status classification and the *never log the key* rule that took a phase to
get right. §14 forbids duplicating existing services, so this adapter calls
it. The import direction is `speech` → `meetings.soniox` and nothing goes the
other way, so there is no cycle; when the recorder migrates onto this app
(Phase 2) the client moves here with it and the direction inverts.

## The two session types ask for different things

§6 says not to mix them, and this is where that stops being a slogan:

- **Diarization is for meetings.** A meeting is the multi-speaker case by
  definition and Stage 10's minutes cite a speaker. One person dictating an
  expense is not two people, and asking an engine to tell apart voices that
  are all the same voice is asking for labels nobody wants.
- **Endpoint detection is for dictation.** Soniox finalises pending tokens
  when it detects that speech has stopped. For four seconds of *"nimelipia
  umeme elfu ishirini"* that is the difference between a settled sentence
  and a provisional one that never settles, because nothing more is coming.
  For a ninety-minute meeting it would finalise at every pause, which is not
  wrong but is not what that path needs.
- **Language identification is for both**, always. It is what makes a
  bilingual answer possible at all, and §8's automatic detection rests on
  it.
"""

from __future__ import annotations

from meetings import segments
from meetings import soniox as provider_client

from .engine import PROVIDERS, SpeechUnavailable
from .events import Heard
from .models import SessionType

#: How long a minted credential stays usable before it is ever connected.
#:
#: Ten minutes, which is `meetings/live.py`'s figure and deliberately the
#: same one: long enough to be handed a key, read a consent notice and press
#: record; short enough that a key captured from a log or a crash report is
#: useless by the time anybody reads it.
KEY_LIFETIME_SECONDS = 10 * 60


class Soniox:
    """The engine the meeting recorder already uses, offered to voice input."""

    name = "soniox"

    #: True, and it reaches the client. The owner is entitled to know that
    #: their voice leaves this deployment before they press a microphone.
    sends_audio_offsite = True

    supports_realtime = True

    #: Through `meetings/transcribe.py`, which is the seam that takes bytes.
    #: Asked here so a future phase can route a post-recording transcription
    #: without this module learning what a file is.
    transcribes_files = True

    detects_language = True

    def configured(self) -> bool:
        """Whether this server holds a key to mint credentials with."""
        return bool(provider_client.configured_key())

    def credential(self, *, ceiling_seconds: int, reference: str) -> dict:
        """One short-lived, single-use, session-capped key.

        The three properties are the provider's own documented fields and
        each closes something: it stops working within the hour, it opens
        one connection, and the connection is dropped at this product's own
        ceiling so a stream nobody closes cannot bill indefinitely.
        """
        try:
            answered = provider_client.Client().temporary_key(
                expires_in_seconds=KEY_LIFETIME_SECONDS,
                max_session_duration_seconds=max(1, int(ceiling_seconds)),
                client_reference_id=reference,
            )
        except provider_client.SonioxRefused as refused:
            # Their text goes to the caller's log; the owner gets the
            # catalogue's sentence. Never the key, which is not in the
            # exception anyway -- stated because this is the one place in
            # this module where a credential and an error meet.
            raise SpeechUnavailable(str(refused)) from refused

        if not answered.get("api_key"):
            raise SpeechUnavailable("soniox issued no temporary key")
        return answered

    def stream_config(self, *, language: str | None, session_type: str) -> dict:
        """What the client asks for when it opens the socket."""
        dictation = session_type == SessionType.VOICE_INPUT

        config: dict = {
            "model": provider_client.realtime_model(),
            # Their own value for *work it out from the bytes*. The app
            # records m4a or PCM depending on platform and this server does
            # not need to know which.
            "audio_format": "auto",
            "enable_speaker_diarization": not dictation,
            "enable_language_identification": True,
            # Finalise when the speaker stops. See the module note.
            "enable_endpoint_detection": dictation,
        }
        if language:
            # The *resolved* hint, which is `en`, `sw` or nothing at all:
            # `mixed` and `unknown` both become None upstream, and omitting
            # the key is how an engine is told to detect rather than assume.
            config["language_hints"] = [language]
        return config

    def websocket_url(self) -> str:
        return provider_client.realtime_url()

    def reference(self) -> str:
        """An opaque id tying a row here to the provider's usage log."""
        return provider_client.reference_id()

    def heard_from(self, payload: object) -> list[Heard]:
        """One frame of tokens, grouped into events.

        ## This does not parse tokens, and that is the point

        Soniox emits **subwords** — `"fan"`, `"tastic"`, `" you"` — and
        grouping them into readable stretches is 200 lines of careful work
        that already exists: `meetings.segments.from_soniox`, which breaks on
        a speaker change, then a gap longer than `_GAP_MS`, then sentence
        punctuation, in that order. Writing a second grouper here would be
        the duplication §14 forbids, and worse, it would be a *different*
        grouper — so the same meeting would read differently depending on
        which endpoint stored it.

        ## Why it is parsed twice

        `from_soniox` answers with settled segments or with all of them, and
        this needs both: the settled ones are what may be stored for ever,
        and the rest are the provisional tail. A segment is provisional here
        if it ends after the last settled millisecond — which is exactly the
        watermark `events.reconcile` then applies, deliberately, so that a
        provider disagreeing with itself about `is_final` cannot write a
        provisional word into settled text.
        """
        settled = segments.from_soniox(payload, finals_only=True)
        everything = segments.from_soniox(payload, finals_only=False)

        watermark = max((one.end_ms for one in settled.segments), default=0)
        language = settled.language or everything.language

        heard = [
            Heard(
                start_ms=one.start_ms,
                end_ms=one.end_ms,
                text=one.text,
                speaker=one.speaker_label,
                language=language,
                confidence=settled.confidence,
                is_final=True,
            )
            for one in settled.segments
        ]
        heard.extend(
            Heard(
                start_ms=one.start_ms,
                end_ms=one.end_ms,
                text=one.text,
                speaker=one.speaker_label,
                language=language,
                confidence=everything.confidence,
                is_final=False,
            )
            for one in everything.segments
            if one.end_ms > watermark
        )
        return heard


PROVIDERS[Soniox.name] = Soniox

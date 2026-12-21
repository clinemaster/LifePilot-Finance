"""Soniox, as a transcription provider and nothing more.

Release 2 Phase M, §5. The **first cloud provider in any of this
project's seven seams**, which is why this module is longer in its
reasoning than in its code: every other provider that ships runs
in-process and sends nothing anywhere, and `transcribe.py` has said since
Stage 9 that a name this server accepted and then honoured *by sending a
meeting to a third party nobody had assessed* would be worse than one it
could not honour at all.

So the assessment is the precondition, not this file. What this file does
is make the seam's existing promises true of a provider that does send the
audio offsite:

- `sends_file_offsite = True`, which the Protocol has carried since Stage 9
  for exactly this day and which the API already surfaces to the client.
  Sending a room full of people's voices to somebody else is a decision the
  owner is entitled to understand before it happens.
- **The audio does not stay there.** `listen` deletes the uploaded file and
  the transcription from Soniox before it returns, in a `finally`. Their
  own documentation says files are kept thirty days and must be deleted by
  the caller; thirty days of somebody's meeting on a third party's disk is
  not a thing this product gets to shrug at, and the limits (1,000 files,
  2,000 transcriptions) would stop working within a fortnight besides.
- **Never the words, in any log.** `transcribe.py`'s rule, unchanged: what
  is logged is the provider, how long it took, how many segments came out
  and how many minutes went in.

## What was verified against the documentation, and when

Checked 2026-12-21 against `docs.soniox.com`. §5 says not to invent
parameters, so every name below came from a page rather than from memory:

| Thing | Value |
|---|---|
| Base | `https://api.soniox.com` |
| Upload | `POST /v1/files`, multipart, field `file`, answers `{"id": ...}` |
| Create | `POST /v1/transcriptions` with `file_id`, answers `{"id": ...}` |
| Poll | `GET /v1/transcriptions/{id}` -> `status` in `queued`/`processing`/`completed`/`error` |
| Fetch | `GET /v1/transcriptions/{id}/transcript` -> `{"tokens": [...]}` |
| Auth | `Authorization: Bearer <key>` |
| Model | `stt-async-v6` (v5 retires 2027-02-01) |
| Token | `text`, `start_ms`, `end_ms`, `confidence`, `is_final`, `speaker`, `language` |
| Diarization | `enable_speaker_diarization: true`, up to 15 speakers |
| Kiswahili | `sw`, officially supported |
| Formats | auto-detected; includes the `m4a` and `wav` this product stores |

**Kiswahili being supported is not Kiswahili being good**, and risk R16
narrows rather than closes. Stage 9 wrote that the feature's value rests
entirely on that quality and that nothing could settle it without real
meeting audio in both languages. A vendor's language table is a claim
about coverage; it is not a measurement of accuracy on Tanzanian meeting
audio, and nobody here has made one.

## Why the file goes up rather than a link going out

The async API also takes `audio_url`, which would save this server from
relaying 150 MB. It needs a **publicly reachable** URL, and this
product's store is private by design (`docs/STORAGE.md`) — the signed
links it issues are five-minute capabilities for one owner, not public
addresses. Handing one to a third party would either not work or would
mean making somebody's meeting publicly fetchable for as long as the
transcription took. So the bytes are uploaded, which is slower, costs the
worker bandwidth, and is the only one of the two that is honest about who
can reach the audio.
"""

from __future__ import annotations

import json
import logging
import mimetypes
import secrets
import shutil
import tempfile
import time
import urllib.error
import urllib.request
import uuid

from django.conf import settings

from . import segments

log = logging.getLogger(__name__)

#: Where the service lives. Overridable so a test never reaches the real
#: one — `tests/test_soniox.py` points it at a fake — and so a project in
#: a different region can be configured without a code change.
DEFAULT_BASE_URL = "https://api.soniox.com"

#: The real-time socket. This server never opens it; it is handed to the
#: client with a temporary key. Here rather than in `live.py` so that one
#: module holds everything this provider's shape depends on.
DEFAULT_REALTIME_URL = "wss://stt-rt.soniox.com/transcribe-websocket"

#: The models, as of the table above. Named constants because the v5 pair
#: retires on 2027-02-01 and a string buried in a request body is a string
#: nobody finds on the day it stops working.
DEFAULT_ASYNC_MODEL = "stt-async-v6"
DEFAULT_REALTIME_MODEL = "stt-rt-v6"

#: How long one HTTP call may take. Not the transcription's budget, which
#: is `transcribe.timeout_for` and is measured in the length of the audio
#: — this bounds a single request, and the upload is the only one of them
#: that is ever large.
CALL_TIMEOUT_SECONDS = 120
UPLOAD_TIMEOUT_SECONDS = 900

#: How often the transcription is asked whether it is done.
#:
#: Three seconds, and a job that polls is a worker that is not doing
#: anything else — which is acceptable because the alternative, webhooks,
#: needs a publicly reachable callback URL this deployment does not have.
#: `webhook_url` is in their API and is the better answer the day this
#: server has an address worth giving out; §10 records that as outstanding.
POLL_SECONDS = 3

#: HTTP statuses worth trying again, from their error reference: 429 is
#: the documented rate limit and the 5xx family is the documented transient
#: class. Everything else is a statement about the request, and repeating
#: a request that was wrong the first time is how a provider ends up
#: billing twice for nothing.
RETRYABLE_STATUSES = frozenset({408, 429, 500, 502, 503, 504})

#: How many times one call is attempted, and the backoff between tries.
MAX_ATTEMPTS = 4
BACKOFF_SECONDS = (1, 3, 8)


class SonioxRefused(Exception):
    """One call to Soniox did not work.

    [retryable] is the provider's own classification rather than a guess:
    `transcribe.py` already draws the line between a failure worth another
    attempt and one that is a statement about the work, and this carries
    the answer up to it.
    """

    def __init__(self, message: str, *, retryable: bool = False, status: int = 0):
        super().__init__(message)
        self.retryable = retryable
        self.status = status


def configured_key() -> str:
    """The server's own key, or empty.

    Read through `settings` on every call rather than captured at import,
    so a deployment that sets it does not need a restart and a test can
    override it. Never logged, never returned to a client, and never
    written to a row — see `models.LiveSession`.
    """
    return str(getattr(settings, "LIFEPILOT_SONIOX_API_KEY", "") or "")


def base_url() -> str:
    return str(
        getattr(settings, "LIFEPILOT_SONIOX_BASE_URL", "") or DEFAULT_BASE_URL
    ).rstrip("/")


def realtime_url() -> str:
    return str(
        getattr(settings, "LIFEPILOT_SONIOX_REALTIME_URL", "") or DEFAULT_REALTIME_URL
    )


def async_model() -> str:
    return str(
        getattr(settings, "LIFEPILOT_SONIOX_ASYNC_MODEL", "") or DEFAULT_ASYNC_MODEL
    )


def realtime_model() -> str:
    return str(
        getattr(settings, "LIFEPILOT_SONIOX_REALTIME_MODEL", "")
        or DEFAULT_REALTIME_MODEL
    )


def reference_id() -> str:
    """An opaque identifier tying one request to the provider's usage log.

    Random, and holding nothing: not the owner's address, not the
    recording's title, not its id. A reference that encoded any of those
    would put a fact about somebody's meeting into a third party's logs
    for the convenience of reconciling a bill.
    """
    return f"lp-{uuid.uuid4().hex}"


class Client:
    """The REST calls, and nothing that knows what a meeting is.

    Separate from the provider below so that every HTTP behaviour — the
    retries, the timeouts, the error classification — is testable against
    a fake server without a recording, a transcript or a database.
    """

    def __init__(self, api_key: str = "", *, url: str = "", timeout: int = 0):
        self._key = api_key or configured_key()
        self._url = (url or base_url()).rstrip("/")
        self._timeout = timeout or CALL_TIMEOUT_SECONDS

    # --- the one place a request is made ---------------------------------

    def _request(
        self,
        method: str,
        path: str,
        *,
        payload: dict | None = None,
        body: object = None,
        content_type: str = "",
        length: int = 0,
        timeout: int = 0,
    ) -> dict:
        """One call, retried where the provider says it is worth retrying.

        Returns the decoded body, or `{}` for a response with none — a
        `DELETE` answers 204, and a caller that had to tell an empty
        success from a failure by parsing would get it wrong.
        """
        if not self._key:
            raise SonioxRefused("no api key is configured")

        last: SonioxRefused | None = None
        for attempt in range(MAX_ATTEMPTS):
            try:
                return self._once(
                    method,
                    path,
                    payload=payload,
                    body=body,
                    content_type=content_type,
                    length=length,
                    timeout=timeout,
                )
            except SonioxRefused as refused:
                last = refused
                # A body that is a file can only be read once, so a retry
                # would send an empty upload. Rewinding is the caller's to
                # offer and none of them do, which is deliberate: an
                # upload that failed half way is re-driven by the job, and
                # the job is the thing that knows whether it may.
                if not refused.retryable or body is not None:
                    raise
                if attempt == MAX_ATTEMPTS - 1:
                    raise
                time.sleep(BACKOFF_SECONDS[min(attempt, len(BACKOFF_SECONDS) - 1)])

        raise last if last else SonioxRefused("no attempt was made")

    def _once(
        self,
        method: str,
        path: str,
        *,
        payload: dict | None,
        body: object,
        content_type: str,
        length: int,
        timeout: int,
    ) -> dict:
        data = body
        headers = {"Authorization": f"Bearer {self._key}"}

        if payload is not None:
            data = json.dumps(payload).encode("utf-8")
            headers["Content-Type"] = "application/json"
        if content_type:
            headers["Content-Type"] = content_type
        if length:
            headers["Content-Length"] = str(length)

        request = urllib.request.Request(
            f"{self._url}{path}", data=data, headers=headers, method=method
        )

        try:
            with urllib.request.urlopen(
                request, timeout=timeout or self._timeout
            ) as answer:
                raw = answer.read()
        except urllib.error.HTTPError as failed:
            # The provider's own message is read for the log and never for
            # a client: it is English, written for an engineer, and a
            # refusal this product shows is worded from `refusals.py` in
            # the reader's language.
            detail = self._reason(failed)
            retryable = failed.code in RETRYABLE_STATUSES
            log.warning(
                "soniox answered %s to %s %s%s",
                failed.code,
                method,
                path,
                " (will retry)" if retryable else "",
            )
            raise SonioxRefused(
                detail, retryable=retryable, status=failed.code
            ) from None
        except urllib.error.URLError as unreachable:
            # No status, so nothing to classify on — and a network that is
            # down is the definition of worth trying again.
            raise SonioxRefused(
                f"soniox is unreachable: {type(unreachable).__name__}", retryable=True
            ) from None
        except TimeoutError:
            raise SonioxRefused("soniox did not answer in time", retryable=True) from None

        if not raw:
            return {}
        try:
            decoded = json.loads(raw)
        except ValueError:
            raise SonioxRefused("soniox answered something that is not JSON") from None
        return decoded if isinstance(decoded, dict) else {"data": decoded}

    @staticmethod
    def _reason(failed: urllib.error.HTTPError) -> str:
        """Their error text, for the log. Truncated, and never shown."""
        try:
            body = failed.read().decode("utf-8", "replace")
        except Exception:  # noqa: BLE001 - a failed read must not mask the status
            return f"HTTP {failed.code}"
        try:
            parsed = json.loads(body)
            if isinstance(parsed, dict):
                body = str(
                    parsed.get("message") or parsed.get("error") or parsed
                )
        except ValueError:
            pass
        return f"HTTP {failed.code}: {body[:200]}"

    # --- the calls -------------------------------------------------------

    def upload(self, handle, *, content_type: str = "") -> str:
        """Put the audio there, and answer with its id.

        The multipart envelope is built **into a temporary file** rather
        than into memory. 150 MB of somebody's meeting in a worker's heap
        is 150 MB that machine cannot use for anything else, which is the
        argument `LocalWhisper` already makes for copying in chunks — and
        a file lets `Content-Length` be exact without a second copy.
        """
        boundary = f"----lifepilot{secrets.token_hex(16)}"
        filename = f"meeting{self._suffix(content_type)}"

        prologue = (
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="file"; filename="{filename}"\r\n'
            f"Content-Type: {content_type or 'application/octet-stream'}\r\n\r\n"
        ).encode("utf-8")
        epilogue = f"\r\n--{boundary}--\r\n".encode("utf-8")

        with tempfile.TemporaryFile(prefix="lifepilot-soniox-") as envelope:
            envelope.write(prologue)
            handle.seek(0)
            shutil.copyfileobj(handle, envelope, length=1024 * 1024)
            envelope.write(epilogue)
            length = envelope.tell()
            envelope.seek(0)

            answered = self._request(
                "POST",
                "/v1/files",
                body=envelope,
                content_type=f"multipart/form-data; boundary={boundary}",
                length=length,
                timeout=UPLOAD_TIMEOUT_SECONDS,
            )

        file_id = str(answered.get("id") or "")
        if not file_id:
            raise SonioxRefused("soniox accepted the upload and named no file")
        return file_id

    @staticmethod
    def _suffix(content_type: str) -> str:
        """A filename extension, only so the upload has a plausible name.

        Soniox detects the format from the bytes, so this decides nothing
        — which is why a type nobody guessed falls back to `.audio` rather
        than refusing. `storage.put` is what actually validated this file.
        """
        guessed = mimetypes.guess_extension(content_type or "") or ""
        return guessed if guessed else ".audio"

    def create_transcription(self, config: dict) -> str:
        answered = self._request("POST", "/v1/transcriptions", payload=config)
        transcription_id = str(answered.get("id") or "")
        if not transcription_id:
            raise SonioxRefused("soniox started a transcription and named no id")
        return transcription_id

    def transcription(self, transcription_id: str) -> dict:
        return self._request("GET", f"/v1/transcriptions/{transcription_id}")

    def transcript(self, transcription_id: str) -> dict:
        return self._request(
            "GET", f"/v1/transcriptions/{transcription_id}/transcript"
        )

    def delete_transcription(self, transcription_id: str) -> None:
        self._request("DELETE", f"/v1/transcriptions/{transcription_id}")

    def delete_file(self, file_id: str) -> None:
        self._request("DELETE", f"/v1/files/{file_id}")

    def temporary_key(
        self,
        *,
        expires_in_seconds: int,
        max_session_duration_seconds: int,
        client_reference_id: str = "",
    ) -> dict:
        """A short-lived key for a client to stream with.

        `usage_type` is `transcribe_websocket` and `single_use` is true,
        which together are what make this safe to hand to a phone: the key
        opens one connection, for one meeting, and stops working whether
        or not the app remembers to close it.
        """
        payload = {
            "usage_type": "transcribe_websocket",
            "expires_in_seconds": expires_in_seconds,
            "max_session_duration_seconds": max_session_duration_seconds,
            "single_use": True,
        }
        if client_reference_id:
            payload["client_reference_id"] = client_reference_id

        answered = self._request("POST", "/v1/auth/temporary-api-key", payload=payload)
        if not answered.get("api_key"):
            raise SonioxRefused("soniox issued no temporary key")
        return answered


def transcription_config(
    *,
    language: str | None,
    file_id: str = "",
    audio_url: str = "",
    client_reference_id: str = "",
    model: str = "",
) -> dict:
    """The body of a create-transcription request.

    A pure function of its arguments, so that what this product asks for
    is readable and testable without a network — which matters more here
    than anywhere else in the module, because these flags are what decide
    whether a transcript has speakers in it.

    `language_hints` is **omitted** where the hint is `None`, which is what
    `mixed` and `unknown` become. The Protocol says a provider given None
    must detect rather than assume, and language identification is how
    this one does: pinning a hint on a meeting held in two languages is
    how a model is told the wrong one and produces confident nonsense.
    """
    config: dict = {
        "model": model or async_model(),
        # Asked for always. A meeting is the multi-speaker case by
        # definition, and a transcript that cannot say who spoke is one
        # Stage 10's minutes cannot cite properly.
        "enable_speaker_diarization": True,
        # So `segments._language_of` has something to read, and so a
        # bilingual meeting is recorded as bilingual rather than as
        # whichever language won.
        "enable_language_identification": True,
    }
    if language:
        config["language_hints"] = [language]
    if file_id:
        config["file_id"] = file_id
    if audio_url:
        config["audio_url"] = audio_url
    if client_reference_id:
        config["client_reference_id"] = client_reference_id
    return config


class Soniox:
    """Soniox's async API, as this project's transcription provider.

    The seventh implementation across six seams and the first that sends
    anything anywhere. Shaped like `LocalWhisper`: a name, a disclosure,
    and one `listen`.
    """

    name = "soniox"

    #: **True**, and the first provider in this product for which it is.
    #: The Protocol has carried this since Stage 9 so that the client can
    #: be told; `api/recordings.py` puts it on the payload.
    sends_file_offsite = True

    def __init__(self, client: Client | None = None):
        # Injected for the tests, which is the whole reason `Client` is a
        # class. `provider()` builds one with no arguments.
        self._client = client

    def listen(self, handle, *, content_type: str, language: str | None):
        """Upload, transcribe, fetch, and take the audio back down again.

        Raises what the seam already knows how to word:
        `TranscriptionUnavailable` where this server has no key or the
        service is unreachable, and `NothingSpoken` where the audio
        genuinely holds no words.
        """
        # Imported here rather than at module scope because `transcribe`
        # imports this module to build its `PROVIDERS` map, and a pair of
        # modules importing each other at import time is a circular import
        # that fails on the first request rather than at startup.
        from .transcribe import NothingSpoken, TranscriptionUnavailable

        if not configured_key():
            # The code is the whole argument: `TranscriptionUnavailable`
            # words itself from `refusals.py`, so a provider cannot leak
            # its own English into a sentence somebody reads.
            log.warning("soniox was asked for and LIFEPILOT_SONIOX_API_KEY is not set")
            raise TranscriptionUnavailable("meetings.transcription.unavailable")

        client = self._client or Client()
        reference = reference_id()
        started = time.monotonic()

        file_id = ""
        transcription_id = ""
        try:
            file_id = client.upload(handle, content_type=content_type)
            transcription_id = client.create_transcription(
                transcription_config(
                    language=language,
                    file_id=file_id,
                    client_reference_id=reference,
                )
            )
            self._await(client, transcription_id)
            payload = client.transcript(transcription_id)
        except SonioxRefused as refused:
            # Their text goes to the log; the owner gets the catalogue's
            # sentence in their own language.
            log.warning("soniox could not transcribe a recording: %s", refused)
            raise TranscriptionUnavailable("meetings.transcription.unavailable") from None
        finally:
            # **Always.** A meeting left on a third party's disk is the
            # thing this block exists to prevent, and it runs whether the
            # transcription succeeded, failed, or timed out. Each removal
            # is independent: failing to delete the file must not stop the
            # transcription being deleted.
            self._remove(client, transcription_id=transcription_id, file_id=file_id)

        heard = segments.from_soniox(payload)
        if not heard.segments:
            raise NothingSpoken("soniox found no speech in the audio")

        log.info(
            "soniox transcribed a recording in %.1fs: %d segments, language %r",
            time.monotonic() - started,
            len(heard.segments),
            heard.language or "undeclared",
        )
        return heard

    # --- the waiting -----------------------------------------------------

    def _await(self, client: Client, transcription_id: str) -> None:
        """Poll until it is done, or until the budget runs out.

        The budget is `transcribe.timeout_for`, which scales with the
        audio's own length — Stage 45's rule, and it applies to a provider
        on somebody else's hardware for the same arithmetic reason it
        applied to one on ours.
        """
        from .transcribe import timeout_for

        # `None` is the ceiling's budget and that is deliberate here: the
        # audio's length is known to the job, not to this method, and
        # Stage 45's rule is that an unmeasurable file gets the most this
        # product would ever allow rather than the least.
        deadline = time.monotonic() + timeout_for(None)
        while True:
            state = client.transcription(transcription_id)
            status = str(state.get("status") or "")

            if status == "completed":
                return
            if status == "error":
                # Their message goes to the log and not to the owner.
                log.warning(
                    "soniox could not transcribe: %s",
                    str(state.get("error_message") or "no reason given")[:200],
                )
                raise SonioxRefused("soniox could not transcribe this recording")

            if time.monotonic() >= deadline:
                raise SonioxRefused("soniox did not finish in time", retryable=True)

            time.sleep(POLL_SECONDS)

    @staticmethod
    def _remove(client: Client, *, transcription_id: str, file_id: str) -> None:
        """Take both sides down, and never fail the job for it.

        A transcript that was produced and stored is worth more than a
        tidy remote account, so a failed deletion is logged loudly and
        swallowed. It is logged loudly because the consequence is real:
        their file limit is 1,000 and a product that leaks one file per
        meeting stops transcribing after a thousand meetings, with
        somebody's audio sitting there in the meantime.
        """
        for label, remove, value in (
            ("transcription", client.delete_transcription, transcription_id),
            ("file", client.delete_file, file_id),
        ):
            if not value:
                continue
            try:
                remove(value)
            except SonioxRefused as refused:
                log.error(
                    "a soniox %s was not deleted and is still there: %s",
                    label,
                    refused,
                )
            except Exception:  # noqa: BLE001 - cleanup never fails the job
                log.exception("a soniox %s was not deleted", label)

"""Soniox, against a fake transport and never against the real service.

Release 2 Phase M, §5 and §9. **No test in this file makes a paid
request**, and that is structural rather than a convention: every one of
them replaces `urllib.request.urlopen` inside `meetings.soniox`, and
`test_nothing_here_can_reach_the_real_service` fails the build if a
request ever escapes to a host that is not the fake's.

## What is being tested, and what cannot be

What can be: the request bodies this product sends, the retry
classification, the parsing of their token format, and — the one that
matters most — that the audio is **taken back down** whatever happens.

What cannot: whether their model is any good, and whether their Kiswahili
is any good. That is risk **R16**, it is unchanged by this phase, and a
vendor's language table is a claim about coverage rather than a
measurement of accuracy on Tanzanian meeting audio.
"""

from __future__ import annotations

import io
import json
import sys
import urllib.error
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "backend"))

from meetings import segments, soniox  # noqa: E402


# --- the fake transport ---------------------------------------------------


class Answer:
    """One canned HTTP response."""

    def __init__(self, payload=None, *, status: int = 200, raw: bytes | None = None):
        self.status = status
        self._raw = raw if raw is not None else json.dumps(payload or {}).encode()

    def read(self) -> bytes:
        return self._raw

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False


class Failure(urllib.error.HTTPError):
    """One canned HTTP failure, with a body their API would send."""

    def __init__(self, status: int, message: str = "no"):
        super().__init__(
            url="https://fake.invalid",
            code=status,
            msg=message,
            hdrs=None,
            fp=io.BytesIO(json.dumps({"message": message}).encode()),
        )


class FakeTransport:
    """Stands in for `urlopen`, recording what was asked of it."""

    def __init__(self, *answers):
        self.answers = list(answers)
        self.calls: list[dict] = []

    def __call__(self, request, timeout=None):
        body = request.data
        # A file-like body (the multipart upload) is recorded by length
        # rather than content: holding a copy of the audio in a test is
        # the thing the production code goes to trouble to avoid.
        if hasattr(body, "read"):
            shape = {"streamed": True}
        elif body:
            try:
                shape = {"json": json.loads(body)}
            except ValueError:
                shape = {"bytes": len(body)}
        else:
            shape = {}

        self.calls.append(
            {
                "method": request.method,
                "url": request.full_url,
                "headers": dict(request.headers),
                **shape,
            }
        )

        if not self.answers:
            raise AssertionError(f"nothing left to answer {request.method} {request.full_url}")

        answered = self.answers.pop(0)
        if isinstance(answered, Exception):
            raise answered
        return answered

    def paths(self) -> list[str]:
        return [f"{one['method']} {one['url'].split('fake.invalid')[-1]}" for one in self.calls]


@pytest.fixture
def transport(monkeypatch):
    """Replaces the transport and nothing else."""

    def install(*answers):
        fake = FakeTransport(*answers)
        monkeypatch.setattr(soniox.urllib.request, "urlopen", fake)
        # No real sleeping: the retry tests would otherwise take twelve
        # seconds each to prove something about arithmetic.
        monkeypatch.setattr(soniox.time, "sleep", lambda _seconds: None)
        return fake

    return install


@pytest.fixture
def configured(settings_override):
    """A key and a base URL that is not theirs."""
    with settings_override(
        LIFEPILOT_SONIOX_API_KEY="test-key",
        LIFEPILOT_SONIOX_BASE_URL="https://fake.invalid",
    ):
        yield


def audio():
    """A file-like holding something that is not really audio.

    Nothing in this module decodes it — `storage.put` is what validated
    the file, and the provider is handed a handle.
    """
    return io.BytesIO(b"\x00\x00\x00\x18ftypM4A " + b"\x00" * 64)


# --- the whole async path -------------------------------------------------


class TestTheAsyncPath:
    def test_it_uploads_transcribes_fetches_and_cleans_up(self, transport, configured):
        fake = transport(
            Answer({"id": "file-1"}),
            Answer({"id": "job-1"}),
            Answer({"status": "completed"}),
            Answer(
                {
                    "tokens": [
                        {"text": "Habari", "start_ms": 0, "end_ms": 500, "is_final": True, "speaker": "1"},
                        {"text": " za asubuhi.", "start_ms": 500, "end_ms": 1200, "is_final": True, "speaker": "1"},
                    ]
                }
            ),
            Answer(status=204, raw=b""),
            Answer(status=204, raw=b""),
        )

        heard = soniox.Soniox().listen(audio(), content_type="audio/mp4", language="sw")

        assert [one.text for one in heard.segments] == ["Habari za asubuhi."]
        assert heard.segments[0].speaker_label == "1"

        assert fake.paths() == [
            "POST /v1/files",
            "POST /v1/transcriptions",
            "GET /v1/transcriptions/job-1",
            "GET /v1/transcriptions/job-1/transcript",
            "DELETE /v1/transcriptions/job-1",
            "DELETE /v1/files/file-1",
        ]

    def test_the_audio_is_taken_back_down_even_when_it_fails(
        self, transport, configured
    ):
        """The property this provider exists to keep.

        Their files are kept thirty days and must be deleted by the
        caller. A meeting left on a third party's disk because a
        transcription failed is exactly the thing the `finally` is for,
        and it is the one behaviour here worth a test of its own.
        """
        from meetings.transcribe import TranscriptionUnavailable

        fake = transport(
            Answer({"id": "file-2"}),
            Answer({"id": "job-2"}),
            Answer({"status": "error", "error_message": "their words, not ours"}),
            Answer(status=204, raw=b""),
            Answer(status=204, raw=b""),
        )

        with pytest.raises(TranscriptionUnavailable):
            soniox.Soniox().listen(audio(), content_type="audio/mp4", language=None)

        assert "DELETE /v1/transcriptions/job-2" in fake.paths()
        assert "DELETE /v1/files/file-2" in fake.paths()

    def test_a_failed_deletion_does_not_fail_the_transcription(
        self, transport, configured
    ):
        """A transcript that was produced is worth more than a tidy
        remote account. Logged loudly, swallowed."""
        # Enough failures for both deletions to exhaust their retries: a
        # 500 is in the transient family, so a `DELETE` genuinely is
        # attempted `MAX_ATTEMPTS` times before it gives up. Discovered
        # by this test rather than assumed, which is the point of it.
        fake = transport(
            Answer({"id": "file-3"}),
            Answer({"id": "job-3"}),
            Answer({"status": "completed"}),
            Answer({"tokens": [{"text": "Yes.", "start_ms": 0, "end_ms": 400, "is_final": True}]}),
            *[Failure(500, "cannot delete") for _ in range(soniox.MAX_ATTEMPTS * 2)],
        )

        heard = soniox.Soniox().listen(audio(), content_type="audio/mp4", language="en")

        assert [one.text for one in heard.segments] == ["Yes."]
        # Both deletions were attempted and both gave up, and the
        # transcript survived all of it.
        assert fake.paths().count("DELETE /v1/transcriptions/job-3") == (
            soniox.MAX_ATTEMPTS
        )
        assert fake.paths().count("DELETE /v1/files/file-3") == soniox.MAX_ATTEMPTS

    def test_audio_with_no_speech_is_not_a_failure(self, transport, configured):
        """`NothingSpoken`, which the seam turns into `unsupported` — a
        property of the file, so retrying will not help."""
        from meetings.transcribe import NothingSpoken

        transport(
            Answer({"id": "file-4"}),
            Answer({"id": "job-4"}),
            Answer({"status": "completed"}),
            Answer({"tokens": []}),
            Answer(status=204, raw=b""),
            Answer(status=204, raw=b""),
        )

        with pytest.raises(NothingSpoken):
            soniox.Soniox().listen(audio(), content_type="audio/mp4", language=None)


# --- what is actually asked for -------------------------------------------


class TestTheRequestBody:
    """Every name here came from their documentation, which is §5's
    *do not invent API parameters* held as a test."""

    def test_diarization_and_language_identification_are_always_asked_for(self):
        config = soniox.transcription_config(language="sw", file_id="x")

        assert config["enable_speaker_diarization"] is True
        assert config["enable_language_identification"] is True
        assert config["model"] == "stt-async-v6"
        assert config["file_id"] == "x"

    def test_a_known_language_becomes_a_hint(self):
        assert soniox.transcription_config(language="sw")["language_hints"] == ["sw"]
        assert soniox.transcription_config(language="en")["language_hints"] == ["en"]

    def test_an_unknown_language_sends_no_hint_at_all(self):
        """The Protocol says a provider given None must **detect** rather
        than assume. Omitting the key is how this one is told to, and
        pinning a hint on a bilingual meeting is how a model is told the
        wrong language and produces confident nonsense."""
        config = soniox.transcription_config(language=None)

        assert "language_hints" not in config
        assert config["enable_language_identification"] is True

    def test_the_key_travels_as_a_bearer_header(self, transport, configured):
        fake = transport(Answer({"id": "f"}))
        soniox.Client().upload(audio(), content_type="audio/mp4")

        headers = {k.lower(): v for k, v in fake.calls[0]["headers"].items()}
        assert headers["Authorization".lower()] == "Bearer test-key"
        assert headers["Content-type".lower()].startswith("multipart/form-data; boundary=")
        assert fake.calls[0]["streamed"] is True

    def test_the_reference_id_says_nothing_about_the_meeting(self):
        """It reaches a third party's usage log, so it holds nothing: not
        the owner, not the title, not the recording's id."""
        first, second = soniox.reference_id(), soniox.reference_id()

        assert first.startswith("lp-")
        assert first != second
        assert len(first) > 10


# --- failures, and which are worth repeating ------------------------------


class TestRetryHandling:
    def test_a_rate_limit_is_retried(self, transport, configured):
        """429 is their documented rate limit and the one failure that is
        certain to be worth another attempt."""
        fake = transport(Failure(429), Failure(429), Answer({"id": "job-9"}))

        assert soniox.Client().create_transcription({"model": "x"}) == "job-9"
        assert len(fake.calls) == 3

    @pytest.mark.parametrize("status", [500, 502, 503, 504, 408])
    def test_the_transient_family_is_retried(self, transport, configured, status):
        fake = transport(Failure(status), Answer({"id": "job-ok"}))

        assert soniox.Client().create_transcription({"model": "x"}) == "job-ok"
        assert len(fake.calls) == 2

    @pytest.mark.parametrize("status", [400, 401, 403, 404, 422])
    def test_a_statement_about_the_request_is_not_retried(
        self, transport, configured, status
    ):
        """Repeating a request that was wrong the first time is how a
        provider ends up billing twice for nothing."""
        fake = transport(Failure(status))

        with pytest.raises(soniox.SonioxRefused) as refused:
            soniox.Client().create_transcription({"model": "x"})

        assert refused.value.retryable is False
        assert refused.value.status == status
        assert len(fake.calls) == 1

    def test_retrying_gives_up_rather_than_looping(self, transport, configured):
        fake = transport(*[Failure(429) for _ in range(soniox.MAX_ATTEMPTS)])

        with pytest.raises(soniox.SonioxRefused):
            soniox.Client().create_transcription({"model": "x"})

        assert len(fake.calls) == soniox.MAX_ATTEMPTS

    def test_an_upload_is_never_retried(self, transport, configured):
        """A body that is a file can only be read once.

        Retrying would send an **empty** upload, which would be accepted
        and would transcribe to nothing — a failure that looks like
        success. The job is what re-drives an upload, because the job is
        the thing that knows whether it may.
        """
        fake = transport(Failure(503))

        with pytest.raises(soniox.SonioxRefused):
            soniox.Client().upload(audio(), content_type="audio/mp4")

        assert len(fake.calls) == 1

    def test_an_unreachable_service_is_retryable(self, transport, configured):
        fake = transport(
            urllib.error.URLError("no route"), Answer({"id": "job-after-outage"})
        )

        assert soniox.Client().create_transcription({}) == "job-after-outage"
        assert len(fake.calls) == 2

    def test_an_answer_that_is_not_json_is_refused_rather_than_raising(
        self, transport, configured
    ):
        transport(Answer(raw=b"<html>a proxy error page</html>"))

        with pytest.raises(soniox.SonioxRefused):
            soniox.Client().create_transcription({})

    def test_a_success_that_names_nothing_is_refused(self, transport, configured):
        """A 200 with no `id` is worse than a failure: the caller would
        carry an empty string into the next request."""
        transport(Answer({}))

        with pytest.raises(soniox.SonioxRefused):
            soniox.Client().create_transcription({})


# --- the credential -------------------------------------------------------


class TestTheTemporaryKey:
    def test_it_is_single_use_session_capped_and_for_the_socket(
        self, transport, configured
    ):
        """The three properties that make a key safe to give a phone."""
        fake = transport(
            Answer({"api_key": "snx_temp_x", "expires_at": "2026-12-21T10:14:00Z"})
        )

        answered = soniox.Client().temporary_key(
            expires_in_seconds=600,
            max_session_duration_seconds=5400,
            client_reference_id="lp-abc",
        )

        assert answered["api_key"] == "snx_temp_x"

        sent = fake.calls[0]["json"]
        assert sent["usage_type"] == "transcribe_websocket"
        assert sent["single_use"] is True
        assert sent["expires_in_seconds"] == 600
        assert sent["max_session_duration_seconds"] == 5400
        assert sent["client_reference_id"] == "lp-abc"
        assert fake.calls[0]["url"].endswith("/v1/auth/temporary-api-key")

    def test_a_mint_that_names_no_key_is_refused(self, transport, configured):
        transport(Answer({"expires_at": "2026-12-21T10:14:00Z"}))

        with pytest.raises(soniox.SonioxRefused):
            soniox.Client().temporary_key(
                expires_in_seconds=600, max_session_duration_seconds=60
            )


# --- the server with no key ------------------------------------------------


def test_a_server_with_no_key_says_so_and_reaches_nothing(
    transport, settings_override
):
    """The Tesseract precedent: a provider that cannot work says so.

    And it must say so **before** any network call — a server that
    contacted a paid service to discover it has no credentials would be
    one that could be made to do so by anybody.
    """
    from meetings.transcribe import TranscriptionUnavailable

    fake = transport()

    with settings_override(LIFEPILOT_SONIOX_API_KEY=""):
        with pytest.raises(TranscriptionUnavailable) as refused:
            soniox.Soniox().listen(audio(), content_type="audio/mp4", language=None)

    assert refused.value.code == "meetings.transcription.unavailable"
    assert fake.calls == []


def test_the_refusal_carries_none_of_the_providers_own_words(
    transport, configured
):
    """Their error text is English and written for an engineer. What the
    owner gets is this product's catalogue in their own language."""
    from meetings.transcribe import TranscriptionUnavailable

    transport(Failure(401, "invalid api key: snx_abc123"))

    with pytest.raises(TranscriptionUnavailable) as refused:
        soniox.Soniox().listen(audio(), content_type="audio/mp4", language=None)

    assert "snx_abc123" not in str(refused.value)
    assert "invalid api key" not in str(refused.value)


# --- §9's own promise ------------------------------------------------------


def test_nothing_here_can_reach_the_real_service(transport, configured):
    """§9: *do not make paid Soniox requests in automated tests.*

    Held structurally rather than promised. Every test above installs the
    fake transport, and the base URL under test is `fake.invalid` — a
    name reserved by RFC 2606 and guaranteed not to resolve. If somebody
    removes the override, this fails on the host rather than on a bill.
    """
    fake = transport(Answer({"id": "f"}))
    soniox.Client().upload(audio(), content_type="audio/mp4")

    for one in fake.calls:
        assert "soniox.com" not in one["url"], one["url"]
        assert "fake.invalid" in one["url"], one["url"]


def test_the_shipped_defaults_are_the_documented_endpoints():
    """The constants a deployment falls back to, checked against what the
    documentation said on 2026-12-21. If their service moves, this is the
    test that should be updated rather than a string in a request body."""
    assert soniox.DEFAULT_BASE_URL == "https://api.soniox.com"
    assert soniox.DEFAULT_REALTIME_URL == "wss://stt-rt.soniox.com/transcribe-websocket"
    assert soniox.DEFAULT_ASYNC_MODEL == "stt-async-v6"
    assert soniox.DEFAULT_REALTIME_MODEL == "stt-rt-v6"


def test_the_provider_discloses_that_the_audio_leaves(self=None):
    """The first provider in this project for which this is true."""
    assert soniox.Soniox.sends_file_offsite is True
    assert soniox.Soniox.name == "soniox"


# --- their token format ----------------------------------------------------


class TestTheTokenFormat:
    """`segments.from_soniox`, which is pure and is where the awkward
    cases live. A token is a **subword**, and every other part of this
    product addresses a segment."""

    def test_subwords_are_joined_into_sentences(self):
        heard = segments.from_soniox(
            {
                "tokens": [
                    {"text": "I", "start_ms": 0, "end_ms": 100, "is_final": True},
                    {"text": " am", "start_ms": 100, "end_ms": 200, "is_final": True},
                    {"text": " fan", "start_ms": 200, "end_ms": 300, "is_final": True},
                    {"text": "tastic.", "start_ms": 300, "end_ms": 500, "is_final": True},
                ]
            }
        )

        assert [one.text for one in heard.segments] == ["I am fantastic."]
        assert heard.segments[0].start_ms == 0
        assert heard.segments[0].end_ms == 500

    def test_a_change_of_speaker_always_ends_a_segment(self):
        """Not negotiable: a segment holding two voices is a segment no
        speaker label is true of."""
        heard = segments.from_soniox(
            {
                "tokens": [
                    {"text": "Habari", "start_ms": 0, "end_ms": 200, "is_final": True, "speaker": "1"},
                    {"text": " yako", "start_ms": 200, "end_ms": 400, "is_final": True, "speaker": "1"},
                    {"text": "Nzuri", "start_ms": 400, "end_ms": 600, "is_final": True, "speaker": "2"},
                ]
            }
        )

        assert [one.text for one in heard.segments] == ["Habari yako", "Nzuri"]
        assert [one.speaker_label for one in heard.segments] == ["1", "2"]
        assert heard.has_speaker_labels is True

    def test_a_long_silence_ends_a_segment(self):
        heard = segments.from_soniox(
            {
                "tokens": [
                    {"text": "First", "start_ms": 0, "end_ms": 400, "is_final": True},
                    {
                        "text": "Second",
                        "start_ms": 400 + soniox_gap() + 1,
                        "end_ms": 400 + soniox_gap() + 400,
                        "is_final": True,
                    },
                ]
            }
        )

        assert [one.text for one in heard.segments] == ["First", "Second"]

    def test_a_short_pause_does_not(self):
        heard = segments.from_soniox(
            {
                "tokens": [
                    {"text": "One", "start_ms": 0, "end_ms": 400, "is_final": True},
                    {"text": " two", "start_ms": 900, "end_ms": 1200, "is_final": True},
                ]
            }
        )

        assert [one.text for one in heard.segments] == ["One two"]

    def test_provisional_tokens_are_dropped_by_default(self):
        """`is_final: false` means *this may still change*. Storing one as
        settled is the exact thing the flag exists to prevent."""
        payload = {
            "tokens": [
                {"text": "Settled.", "start_ms": 0, "end_ms": 400, "is_final": True},
                {"text": " Maybe", "start_ms": 400, "end_ms": 600, "is_final": False},
            ]
        }

        assert [one.text for one in segments.from_soniox(payload).segments] == [
            "Settled."
        ]

        # Two segments and not one joined: "Settled." ends with a full
        # stop, which closes a group. That is the punctuation boundary
        # doing its job, and it is why this assertion is written out
        # rather than guessed.
        kept = segments.from_soniox(payload, finals_only=False)
        assert [one.text for one in kept.segments] == ["Settled.", "Maybe"]

    def test_a_missing_flag_counts_as_settled(self):
        """The async transcript does not carry `is_final` at all, because
        everything in it has settled by the time it is fetched. Reading a
        missing flag as provisional would drop every word of every
        uploaded recording — which is why this test exists."""
        heard = segments.from_soniox(
            {"tokens": [{"text": "No flag here.", "start_ms": 0, "end_ms": 400}]}
        )

        assert [one.text for one in heard.segments] == ["No flag here."]

    def test_one_language_is_reported_and_two_are_not(self):
        """A meeting held in two languages has no single answer, and blank
        is the honest value — `language_hint` already carries `mixed`."""
        one_language = segments.from_soniox(
            {
                "tokens": [
                    {"text": "Habari.", "start_ms": 0, "end_ms": 200, "is_final": True, "language": "sw"},
                ]
            }
        )
        assert one_language.language == "sw"

        both = segments.from_soniox(
            {
                "tokens": [
                    {"text": "Habari.", "start_ms": 0, "end_ms": 200, "is_final": True, "language": "sw"},
                    {"text": "Hello.", "start_ms": 2_000, "end_ms": 2_200, "is_final": True, "language": "en"},
                ]
            }
        )
        assert both.language == ""

    def test_confidence_is_averaged_and_absent_when_nobody_says(self):
        scored = segments.from_soniox(
            {
                "tokens": [
                    {"text": "A.", "start_ms": 0, "end_ms": 100, "is_final": True, "confidence": 0.8},
                    {"text": "B.", "start_ms": 2_000, "end_ms": 2_100, "is_final": True, "confidence": 1.0},
                ]
            }
        )
        assert scored.confidence == pytest.approx(0.9)

        unscored = segments.from_soniox(
            {"tokens": [{"text": "C.", "start_ms": 0, "end_ms": 100, "is_final": True}]}
        )
        assert unscored.confidence is None

    @pytest.mark.parametrize(
        "payload", [None, "", 0, [], {}, {"tokens": None}, {"tokens": "words"}]
    )
    def test_nonsense_answers_nothing_rather_than_raising(self, payload):
        """A provider that emitted rubbish must not take a worker down."""
        assert segments.from_soniox(payload).segments == ()

    def test_a_token_with_no_text_is_skipped(self):
        heard = segments.from_soniox(
            {
                "tokens": [
                    {"start_ms": 0, "end_ms": 100, "is_final": True},
                    {"text": None, "start_ms": 100, "end_ms": 200, "is_final": True},
                    {"text": "Real.", "start_ms": 200, "end_ms": 400, "is_final": True},
                ]
            }
        )

        assert [one.text for one in heard.segments] == ["Real."]

    def test_the_indexes_are_contiguous_from_zero(self):
        """What the API addresses a segment by, and what Stage 10's
        citations point at."""
        heard = segments.from_soniox(
            {
                "tokens": [
                    {"text": "One.", "start_ms": 0, "end_ms": 200, "is_final": True, "speaker": "1"},
                    {"text": "Two.", "start_ms": 200, "end_ms": 400, "is_final": True, "speaker": "2"},
                    {"text": "Three.", "start_ms": 400, "end_ms": 600, "is_final": True, "speaker": "3"},
                ]
            }
        )

        assert [one.index for one in heard.segments] == [0, 1, 2]


def soniox_gap() -> int:
    return segments._GAP_MS

"""Storing a transcript the **device** produced.

Phase 3 of the on-device speech work. Recognition happens on the phone,
so a transcript arrives as settled sentences rather than as a provider's
token stream — and this is the endpoint that takes them.

The thing these tests are really protecting is in
`RecordingTranscript`'s docstring: the alternative was to push local
text through `LiveSessionFinalise`, which would have meant the **app
fabricating a vendor's wire format** so the server could take it apart
again. These hold the contract that replaced it.
"""

from __future__ import annotations

import pytest

RECORDINGS = "/api/v1/recordings/"


def transcript_url(recording_id) -> str:
    return f"{RECORDINGS}{recording_id}/transcript/"


@pytest.fixture
def field_keys(settings_override):
    """A server that can encrypt, which storing a transcript requires."""
    from lifepilot_api import fieldcrypt

    with settings_override(
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}"
    ):
        yield


@pytest.fixture
def recording(api):
    created = api.post(
        RECORDINGS,
        {
            "title": "Board meeting",
            "consent_acknowledged": True,
            "duration_ms": 61_000,
            "language_hint": "en",
            "capture_state": "captured",
        },
        format="json",
    )
    assert created.status_code == 201, created.json()
    return created.json()


def three_segments() -> list[dict]:
    return [
        {"text": "Good morning, let us begin", "start_ms": 0, "end_ms": 2000},
        {"text": "The budget rises by ten per cent", "start_ms": 2000,
         "end_ms": 5200},
        {"text": "Juma will file the application", "start_ms": 5200,
         "end_ms": 8000},
    ]


class TestStoringOne:
    def test_segments_become_a_transcript(self, api, recording, field_keys):
        stored = api.post(
            transcript_url(recording["id"]),
            {"language": "en", "segments": three_segments()},
            format="json",
        )

        assert stored.status_code == 201, stored.json()
        body = stored.json()["transcript"]
        assert body["segment_count"] == 3
        assert body["language"] == "en"

    def test_the_provenance_is_recorded(self, api, recording, field_keys):
        # §2 forbids claiming local processing that did not happen. A
        # column that records it is how the claim stays checkable after
        # the fact — and it needed no migration, because `provider` has
        # existed since Stage 9 for exactly this question.
        api.post(
            transcript_url(recording["id"]),
            {"language": "en", "segments": three_segments()},
            format="json",
        )

        from meetings.models import Transcript

        assert Transcript.objects.get(recording_id=recording["id"]).provider == (
            "on-device"
        )

    def test_the_words_are_encrypted_at_rest(self, api, recording, field_keys):
        api.post(
            transcript_url(recording["id"]),
            {"language": "en", "segments": three_segments()},
            format="json",
        )

        from meetings.models import TranscriptSegment

        row = TranscriptSegment.objects.first()
        assert row is not None
        assert row.text_cipher
        assert row.text_key_id
        # The plaintext must not be recoverable from the stored bytes.
        assert b"budget" not in bytes(row.text_cipher)

    def test_times_are_milliseconds_and_are_kept(
        self, api, recording, field_keys
    ):
        # Rule 2's argument applied to time: one unit, integer,
        # everywhere, so nothing has to remember which side of the wire
        # it is on. `from_whisper` converts seconds; this does not.
        api.post(
            transcript_url(recording["id"]),
            {"language": "en", "segments": three_segments()},
            format="json",
        )

        from meetings.models import TranscriptSegment

        rows = list(TranscriptSegment.objects.order_by("index"))
        assert [one.start_ms for one in rows] == [0, 2000, 5200]
        assert [one.end_ms for one in rows] == [2000, 5200, 8000]

    def test_nothing_invents_a_speaker(self, api, recording, field_keys):
        # The on-device engine does no diarization. An unlabelled
        # transcript is the honest answer rather than a column of
        # *Speaker 1*.
        stored = api.post(
            transcript_url(recording["id"]),
            {"language": "en", "segments": three_segments()},
            format="json",
        )

        assert stored.json()["transcript"]["has_speaker_labels"] is False


class TestWhatItRefuses:
    def test_a_second_transcript_is_refused_rather_than_raising(
        self, api, recording, field_keys
    ):
        body = {"language": "en", "segments": three_segments()}
        first = api.post(transcript_url(recording["id"]), body, format="json")
        assert first.status_code == 201

        again = api.post(transcript_url(recording["id"]), body, format="json")

        # A client that retried after a timeout deserves a sentence
        # rather than a 500 from a uniqueness constraint. `refusal`
        # answers field-keyed, so the field is the assertion.
        assert again.status_code == 400
        assert "segments" in again.json()
        assert "transcript" in again.json()["segments"][0].lower()

    def test_no_words_is_a_refusal_and_not_an_empty_transcript(
        self, api, recording, field_keys
    ):
        # A microphone in a bag records perfectly and says nothing. The
        # recording stands; there is just nothing behind it.
        stored = api.post(
            transcript_url(recording["id"]),
            {"language": "en", "segments": []},
            format="json",
        )

        assert stored.status_code == 400
        assert "segments" in stored.json()

        from meetings.models import Transcript

        assert not Transcript.objects.filter(recording_id=recording["id"]).exists()

    def test_segments_with_no_text_are_not_stored(
        self, api, recording, field_keys
    ):
        stored = api.post(
            transcript_url(recording["id"]),
            {
                "language": "en",
                "segments": [
                    {"text": "   ", "start_ms": 0, "end_ms": 100},
                    {"text": "", "start_ms": 100, "end_ms": 200},
                ],
            },
            format="json",
        )

        assert stored.status_code == 400
        assert "segments" in stored.json()

    def test_a_server_with_no_field_key_refuses_rather_than_storing_plaintext(
        self, api, recording
    ):
        # Stage 15's rule: a server that cannot encrypt cannot keep a
        # transcript, and that is a failure rather than a quiet plaintext
        # fallback.
        stored = api.post(
            transcript_url(recording["id"]),
            {"language": "en", "segments": three_segments()},
            format="json",
        )

        assert stored.status_code == 503

        from meetings.models import Transcript

        assert not Transcript.objects.filter(recording_id=recording["id"]).exists()


class TestTheClientIsNotTrusted:
    def test_segments_are_ordered_by_time_whatever_order_they_arrive_in(
        self, api, recording, field_keys
    ):
        api.post(
            transcript_url(recording["id"]),
            {
                "language": "en",
                "segments": [
                    {"text": "third", "start_ms": 5000, "end_ms": 6000},
                    {"text": "first", "start_ms": 0, "end_ms": 1000},
                    {"text": "second", "start_ms": 1000, "end_ms": 2000},
                ],
            },
            format="json",
        )

        from meetings.models import Transcript, TranscriptSegment
        from meetings import encrypted

        transcript = Transcript.objects.get(recording_id=recording["id"])
        rows = list(
            TranscriptSegment.objects.filter(transcript=transcript).order_by("index")
        )

        assert [encrypted.said(one) for one in rows] == [
            "first",
            "second",
            "third",
        ]

    def test_indexes_are_contiguous_from_zero(
        self, api, recording, field_keys
    ):
        # Stage 10's minutes cite a segment by index, so a gap is a
        # citation that points at nothing.
        api.post(
            transcript_url(recording["id"]),
            {"language": "en", "segments": three_segments()},
            format="json",
        )

        from meetings.models import TranscriptSegment

        indexes = list(
            TranscriptSegment.objects.order_by("index").values_list(
                "index", flat=True
            )
        )
        assert indexes == list(range(len(indexes)))

    def test_a_malformed_row_is_skipped_rather_than_failing_the_lot(
        self, api, recording, field_keys
    ):
        stored = api.post(
            transcript_url(recording["id"]),
            {
                "language": "en",
                "segments": [
                    {"text": "kept", "start_ms": 0, "end_ms": 1000},
                    {"start_ms": 1000, "end_ms": 2000},
                ],
            },
            format="json",
        )

        assert stored.status_code == 201
        assert stored.json()["transcript"]["segment_count"] == 1

    def test_an_absurd_number_of_segments_is_refused_before_anything_walks_them(
        self, api, recording, field_keys
    ):
        from meetings import limits

        stored = api.post(
            transcript_url(recording["id"]),
            {
                "language": "en",
                "segments": [
                    {"text": f"line {i}", "start_ms": i, "end_ms": i + 1}
                    for i in range(limits.MAX_SEGMENTS * 4 + 1)
                ],
            },
            format="json",
        )

        assert stored.status_code == 400

    def test_the_products_ceilings_apply_not_the_clients(
        self, api, recording, field_keys
    ):
        # More than the product keeps: the extra are cut and the
        # transcript says it was truncated, rather than the client
        # deciding how many segments a meeting may have.
        from meetings import limits

        stored = api.post(
            transcript_url(recording["id"]),
            {
                "language": "en",
                "segments": [
                    {"text": f"line {i}", "start_ms": i * 10, "end_ms": i * 10 + 5}
                    for i in range(limits.MAX_SEGMENTS + 50)
                ],
            },
            format="json",
        )

        assert stored.status_code == 201
        assert stored.json()["transcript"]["segment_count"] <= limits.MAX_SEGMENTS


class TestTheWordsAreInTheReadersLanguage:
    def test_a_refusal_is_translated(self, api, recording, field_keys):
        body = {"language": "en", "segments": three_segments()}
        api.post(transcript_url(recording["id"]), body, format="json")

        again = api.post(
            transcript_url(recording["id"]),
            body,
            format="json",
            HTTP_ACCEPT_LANGUAGE="sw",
        )

        assert again.status_code == 400
        # The sentence is not the English one. Both halves of the
        # catalogue are held by `tests/test_api_refusals.py`; what this
        # asserts is that this endpoint goes through it at all, which is
        # R42's question rather than the catalogue's.
        said = again.json()["segments"][0]
        assert "already" not in said.lower()
        assert "tayari" in said.lower()

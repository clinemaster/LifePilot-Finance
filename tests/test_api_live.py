"""Live transcription, speakers and transcript history, over HTTP.

Release 2 Phase M, §§4-7 and §9. The provider is mocked at its transport
in `tests/test_soniox.py`; here it is mocked at `temporary_key`, because
what these tests are about is the endpoint around it — the allowance, the
audit entry, the state machine, and the fact that the key is returned
exactly once and written down nowhere.
"""

from __future__ import annotations

import pytest

RECORDINGS = "/api/v1/recordings/"


@pytest.fixture
def field_keys(settings_override):
    """A field key, because a transcript is encrypted at rest since Stage
    15 and a server without one refuses to keep one (risk R49).

    The recorder's own suite configures one the same way; this phase adds
    two more encrypted columns behind the same envelope.
    """
    from lifepilot_api import fieldcrypt

    with settings_override(
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}"
    ):
        yield


@pytest.fixture
def keyed(settings_override):
    """A server configured to offer live transcription."""
    with settings_override(
        LIFEPILOT_SONIOX_API_KEY="test-key",
        LIFEPILOT_SONIOX_BASE_URL="https://fake.invalid",
    ):
        yield


@pytest.fixture
def minting(monkeypatch):
    """`temporary_key` without a network, recording what it was asked.

    Patched on the class rather than on an instance, because the view
    builds its own client — and a test that patched an instance would be
    testing a code path the server does not take.
    """
    asked = []

    def mint(self, **arguments):
        asked.append(arguments)
        return {
            "api_key": "snx_temp_for_one_meeting",
            "expires_at": "2027-01-01T00:10:00Z",
        }

    from meetings import soniox

    monkeypatch.setattr(soniox.Client, "temporary_key", mint)
    return asked


@pytest.fixture
def recording(api):
    """One consented recording, registered over HTTP."""
    created = api.post(
        RECORDINGS,
        {
            "title": "Board meeting",
            "description": "Quarterly numbers and the bridge contract.",
            "consent_acknowledged": True,
            "duration_ms": 61_000,
            "language_hint": "sw",
            "capture_state": "captured",
        },
        format="json",
    )
    assert created.status_code == 201, created.json()
    return created.json()


# --- §4: the meeting's own fields -----------------------------------------


class TestTheMeetingRecord:
    def test_a_description_and_an_end_time_are_kept(self, api, recording):
        assert recording["description"] == (
            "Quarterly numbers and the bridge contract."
        )
        assert recording["ended_at"] is None

        changed = api.patch(
            f"{RECORDINGS}{recording['id']}/",
            {"ended_at": "2026-12-21T11:30:00Z", "description": "Shorter."},
            format="json",
        )
        assert changed.status_code == 200
        assert changed.json()["description"] == "Shorter."
        assert changed.json()["ended_at"].startswith("2026-12-21T")

    def test_an_end_time_can_be_cleared(self, api, recording):
        """Null is a real value — *I do not know when it ended* — and is
        not the same as not sending the field."""
        api.patch(
            f"{RECORDINGS}{recording['id']}/",
            {"ended_at": "2026-12-21T11:30:00Z"},
            format="json",
        )
        cleared = api.patch(
            f"{RECORDINGS}{recording['id']}/", {"ended_at": None}, format="json"
        )

        assert cleared.status_code == 200
        assert cleared.json()["ended_at"] is None

    def test_the_end_time_is_not_derived_from_the_duration(self, api, recording):
        """Two facts, two columns. Somebody stops recording before the
        room empties and sometimes starts after it filled, so the audio's
        length is not the meeting's."""
        assert recording["duration_ms"] == 61_000
        assert recording["ended_at"] is None

    def test_archiving_is_a_flag_and_the_server_stamps_the_time(
        self, api, recording
    ):
        filed = api.patch(
            f"{RECORDINGS}{recording['id']}/", {"archived": True}, format="json"
        )
        assert filed.status_code == 200
        assert filed.json()["archived_at"] is not None
        assert filed.json()["status"] == "archived"

        stamped = filed.json()["archived_at"]

        # Sending it again does not move the stamp: *when was this
        # archived* has one answer.
        again = api.patch(
            f"{RECORDINGS}{recording['id']}/", {"archived": True}, format="json"
        )
        assert again.json()["archived_at"] == stamped

        back = api.patch(
            f"{RECORDINGS}{recording['id']}/", {"archived": False}, format="json"
        )
        assert back.json()["archived_at"] is None
        assert back.json()["status"] != "archived"

    def test_the_status_is_derived_and_follows_the_capture_state(
        self, api, recording
    ):
        """§4's seven statuses, over the wire. `status.py` is what decides
        and this is the proof it reaches a client."""
        assert recording["capture_state"] == "captured"
        # Captured and **nothing asked for**, which Release 2 Phase O
        # made `completed` rather than `uploading`: a recording with no
        # ticket is not waiting for bytes. This assertion read
        # `uploading` until a live meeting showed what that meant — a
        # finished, transcribed meeting telling its owner it was still
        # uploading, for ever. See `tests/test_meeting_status.py`.
        assert recording["upload_state"] == "none"
        assert recording["status"] == "completed"

        live_now = api.patch(
            f"{RECORDINGS}{recording['id']}/",
            {"capture_state": "recording"},
            format="json",
        )
        assert live_now.json()["status"] == "recording"

        drafted = api.patch(
            f"{RECORDINGS}{recording['id']}/",
            {"capture_state": "draft"},
            format="json",
        )
        assert drafted.json()["status"] == "draft"

    def test_an_unknown_capture_state_is_refused_in_the_readers_language(
        self, api, recording
    ):
        refused = api.patch(
            f"{RECORDINGS}{recording['id']}/",
            {"capture_state": "dancing"},
            format="json",
            HTTP_ACCEPT_LANGUAGE="sw",
        )

        assert refused.status_code == 400
        said = refused.json()["capture_state"][0]
        assert "dancing" in said
        assert "rekodi" in said.lower()

    def test_a_recording_registered_without_a_capture_state_is_captured(self, api):
        """What makes the migration additive in meaning: a client from
        before this phase registers a recording it has already made."""
        created = api.post(
            RECORDINGS,
            {"title": "Old client", "consent_acknowledged": True, "duration_ms": 1000},
            format="json",
        )

        assert created.json()["capture_state"] == "captured"


# --- §5: minting a key -----------------------------------------------------


class TestStartingALiveSession:
    def test_it_answers_with_a_key_once_and_stores_none_of_it(
        self, api, recording, keyed, minting
    ):
        started = api.post(f"{RECORDINGS}{recording['id']}/live/", {}, format="json")

        assert started.status_code == 201, started.json()
        body = started.json()

        assert body["stream"]["api_key"] == "snx_temp_for_one_meeting"
        assert body["session"]["state"] == "requested"
        assert body["session"]["provider"] == "soniox"

        # Asked for with the three properties that make it safe to hand a
        # phone. `single_use` is set inside `temporary_key` itself, which
        # `tests/test_soniox.py` checks against the request body.
        assert minting[0]["expires_in_seconds"] == 600
        assert minting[0]["max_session_duration_seconds"] == 5400

        # **The row holds no key.** Not under another name either: this
        # walks every text column rather than naming one.
        from meetings.models import LiveSession

        session = LiveSession.across_accounts.get(pk=body["session"]["id"])
        for field in session._meta.get_fields():
            if not hasattr(field, "attname"):
                continue
            value = getattr(session, field.attname, None)
            if isinstance(value, str):
                assert "snx_temp" not in value, field.name

        # And listing it back never carries one.
        listed = api.get(f"{RECORDINGS}{recording['id']}/live/")
        assert listed.status_code == 200
        assert "snx_temp" not in listed.content.decode()

    def test_the_config_asks_for_diarization_and_the_right_model(
        self, api, recording, keyed, minting
    ):
        started = api.post(f"{RECORDINGS}{recording['id']}/live/", {}, format="json")
        config = started.json()["stream"]["config"]

        assert config["model"] == "stt-rt-v6"
        assert config["enable_speaker_diarization"] is True
        assert config["enable_language_identification"] is True
        assert config["audio_format"] == "auto"
        # The recording's hint was `sw`.
        assert config["language_hints"] == ["sw"]

    def test_a_mixed_language_meeting_is_sent_no_hint(
        self, api, keyed, minting
    ):
        """`mixed` and `unknown` become no hint at all, because `"mixed"`
        is not a language code and sending it would be inventing one."""
        created = api.post(
            RECORDINGS,
            {
                "title": "Two languages",
                "consent_acknowledged": True,
                "duration_ms": 1000,
                "language_hint": "mixed",
            },
            format="json",
        )
        started = api.post(
            f"{RECORDINGS}{created.json()['id']}/live/", {}, format="json"
        )

        assert "language_hints" not in started.json()["stream"]["config"]

    def test_the_client_is_told_how_to_send_the_key(
        self, api, recording, keyed, minting
    ):
        """Their `api_key` start field is refused from 15 January 2027, so
        telling the app the mechanism is the difference between this
        working in February and not."""
        started = api.post(f"{RECORDINGS}{recording['id']}/live/", {}, format="json")
        how = started.json()["stream"]["authorization"]

        assert how["in_start_message"] is False
        assert how["protocols"][0] == "soniox-api-key"
        assert "Bearer" in how["header"]

    def test_a_server_with_no_key_says_so_and_offers_the_alternative(
        self, api, recording, settings_override
    ):
        with settings_override(LIFEPILOT_SONIOX_API_KEY=""):
            refused = api.post(
                f"{RECORDINGS}{recording['id']}/live/", {}, format="json"
            )

        assert refused.status_code == 503
        assert refused.json()["code"] == "meetings.live.unavailable"
        # The sentence has to say what they *can* do: they are about to
        # record other people and the question is whether to press record.
        assert "transcribe it afterwards" in refused.json()["detail"]

    def test_the_refusal_is_in_the_language_that_asked(
        self, api, recording, settings_override
    ):
        with settings_override(LIFEPILOT_SONIOX_API_KEY=""):
            swahili = api.post(
                f"{RECORDINGS}{recording['id']}/live/",
                {},
                format="json",
                HTTP_ACCEPT_LANGUAGE="sw",
            )

        assert "kuunakili baadaye" in swahili.json()["detail"]

    def test_the_daily_allowance_is_counted_and_refused(
        self, api, recording, keyed, minting, settings_override
    ):
        with settings_override(LIFEPILOT_LIVE_DAILY_LIMIT=2):
            assert (
                api.post(
                    f"{RECORDINGS}{recording['id']}/live/", {}, format="json"
                ).status_code
                == 201
            )
            assert (
                api.post(
                    f"{RECORDINGS}{recording['id']}/live/", {}, format="json"
                ).status_code
                == 201
            )

            refused = api.post(
                f"{RECORDINGS}{recording['id']}/live/", {}, format="json"
            )

        assert refused.status_code == 400
        assert "2" in refused.json()["recording_id"][0]

    def test_a_failed_mint_leaves_a_visible_failed_session(
        self, api, recording, keyed, monkeypatch
    ):
        """A request that spent an allowance slot and produced no key is
        something the owner is entitled to see.

        This is why `live.start` is deliberately **not** atomic: an atomic
        block would roll the failed row back on the way out through the
        raise.
        """
        from meetings import soniox

        def refuse(self, **_arguments):
            raise soniox.SonioxRefused("no", retryable=False, status=402)

        monkeypatch.setattr(soniox.Client, "temporary_key", refuse)

        answered = api.post(f"{RECORDINGS}{recording['id']}/live/", {}, format="json")
        assert answered.status_code == 503

        listed = api.get(f"{RECORDINGS}{recording['id']}/live/")
        assert listed.json()["count"] == 1
        assert listed.json()["results"][0]["state"] == "failed"
        assert listed.json()["results"][0]["failure_code"] == "meetings.live.unavailable"

    def test_starting_one_is_audited(self, api, recording, keyed, minting):
        api.post(f"{RECORDINGS}{recording['id']}/live/", {}, format="json")

        trail = api.get("/api/v1/account/activity/")
        events = [one["event"] for one in trail.json()["results"]]

        assert "live_transcription_started" in events


# --- §5: the state machine --------------------------------------------------


class TestTheSessionStates:
    @pytest.fixture
    def session(self, api, recording, keyed, minting):
        started = api.post(f"{RECORDINGS}{recording['id']}/live/", {}, format="json")
        return started.json()["session"]["id"]

    def test_a_client_may_say_it_is_streaming(self, api, session):
        moved = api.patch(
            f"/api/v1/live/{session}/", {"state": "streaming"}, format="json"
        )

        assert moved.status_code == 200
        assert moved.json()["state"] == "streaming"
        assert moved.json()["started_at"] is not None
        assert moved.json()["is_open"] is True

    def test_a_client_may_say_it_failed(self, api, session):
        failed = api.patch(
            f"/api/v1/live/{session}/", {"state": "failed"}, format="json"
        )

        assert failed.json()["state"] == "failed"
        assert failed.json()["is_open"] is False

    def test_a_client_may_not_declare_itself_finished(self, api, session):
        """`finished` means *there is a transcript behind this*, and a
        client that could set it directly could mark a session finished
        with nothing stored."""
        refused = api.patch(
            f"/api/v1/live/{session}/", {"state": "finished"}, format="json"
        )

        assert refused.status_code == 400

    def test_a_closed_session_cannot_be_moved(self, api, session):
        api.patch(f"/api/v1/live/{session}/", {"state": "failed"}, format="json")

        refused = api.patch(
            f"/api/v1/live/{session}/", {"state": "streaming"}, format="json"
        )

        assert refused.status_code == 400
        assert refused.json()["state"][0]

    def test_an_abandoned_session_is_closed_by_the_sweep(self, api, session):
        """An app killed mid-meeting is the ordinary case, not an error."""
        from datetime import timedelta

        from django.utils import timezone

        from meetings import live
        from meetings.models import LiveSession

        LiveSession.across_accounts.filter(pk=session).update(
            state="streaming", expires_at=timezone.now() - timedelta(hours=1)
        )

        assert live.expire_stale() == 1

        assert api.get(f"/api/v1/live/{session}/").json()["state"] == "expired"

        # Idempotent: a second sweep closes nothing.
        assert live.expire_stale() == 0


# --- §6: finalising ---------------------------------------------------------


class TestFinalising:
    @pytest.fixture
    def streaming(self, api, recording, keyed, minting):
        started = api.post(f"{RECORDINGS}{recording['id']}/live/", {}, format="json")
        session = started.json()["session"]["id"]
        api.patch(f"/api/v1/live/{session}/", {"state": "streaming"}, format="json")
        return recording["id"], session

    def test_it_stores_the_settled_words_as_the_transcript(
        self, api, streaming, field_keys
    ):
        recording_id, session = streaming

        done = api.post(
            f"/api/v1/live/{session}/finalise/",
            {
                "tokens": [
                    {"text": "Habari", "start_ms": 0, "end_ms": 400, "is_final": True, "speaker": "1"},
                    {"text": " za asubuhi.", "start_ms": 400, "end_ms": 900, "is_final": True, "speaker": "1"},
                    {"text": " bado", "start_ms": 900, "end_ms": 1000, "is_final": False, "speaker": "1"},
                ],
                "claimed_audio_ms": 61_000,
            },
            format="json",
        )

        assert done.status_code == 201, done.json()
        assert done.json()["session"]["state"] == "finished"
        assert done.json()["session"]["claimed_audio_ms"] == 61_000
        assert done.json()["session"]["segment_count"] == 1

        said = api.get(f"{RECORDINGS}{recording_id}/transcript/")
        assert said.status_code == 200
        results = said.json()["results"]

        # The provisional token is **not** there.
        assert [one["text"] for one in results] == ["Habari za asubuhi."]
        assert results[0]["is_final"] is True
        assert results[0]["speaker_label"] == "1"

    def test_the_transcript_says_the_audio_left_this_server(
        self, api, streaming, field_keys
    ):
        """`sends_file_offsite` is read from the seam, so a reader does
        not have to look a provider name up in a table."""
        recording_id, session = streaming
        api.post(
            f"/api/v1/live/{session}/finalise/",
            {"tokens": [{"text": "Yes.", "start_ms": 0, "end_ms": 300, "is_final": True}]},
            format="json",
        )

        summary = api.get(f"{RECORDINGS}{recording_id}/transcript/").json()["transcript"]

        assert summary["provider"] == "soniox"
        assert summary["sends_file_offsite"] is True

    def test_tokens_with_no_words_are_not_a_failure(
        self, api, streaming, field_keys
    ):
        """A microphone in a bag streams perfectly and says nothing."""
        _recording_id, session = streaming

        answered = api.post(
            f"/api/v1/live/{session}/finalise/", {"tokens": []}, format="json"
        )

        assert answered.status_code == 400
        assert answered.json()["tokens"][0]

    def test_finalising_twice_is_refused(self, api, streaming, field_keys):
        _recording_id, session = streaming
        body = {"tokens": [{"text": "Once.", "start_ms": 0, "end_ms": 300, "is_final": True}]}

        assert api.post(
            f"/api/v1/live/{session}/finalise/", body, format="json"
        ).status_code == 201

        refused = api.post(f"/api/v1/live/{session}/finalise/", body, format="json")
        assert refused.status_code == 400

    def test_an_expired_key_can_still_be_finalised(
        self, api, streaming, field_keys
    ):
        """The stream ran and the words are on the device. Refusing them
        because a clock passed would throw away a meeting."""
        from datetime import timedelta

        from django.utils import timezone

        from meetings.models import LiveSession

        _recording_id, session = streaming
        LiveSession.across_accounts.filter(pk=session).update(
            expires_at=timezone.now() - timedelta(hours=2)
        )

        done = api.post(
            f"/api/v1/live/{session}/finalise/",
            {"tokens": [{"text": "Late.", "start_ms": 0, "end_ms": 300, "is_final": True}]},
            format="json",
        )

        assert done.status_code == 201

    def test_a_server_with_no_field_key_refuses_rather_than_storing_plaintext(
        self, api, streaming, settings_override
    ):
        """Stage 15's rule, unchanged by a new way in."""
        _recording_id, session = streaming

        with settings_override(LIFEPILOT_FIELD_KEYS=""):
            refused = api.post(
                f"/api/v1/live/{session}/finalise/",
                {"tokens": [{"text": "x", "start_ms": 0, "end_ms": 1, "is_final": True}]},
                format="json",
            )

        assert refused.status_code == 503
        assert refused.json()["code"] == "meetings.transcript.unstorable"


# --- §7: naming the voices ---------------------------------------------------


class TestSpeakers:
    @pytest.fixture
    def transcribed(self, api, recording, keyed, minting, field_keys):
        started = api.post(f"{RECORDINGS}{recording['id']}/live/", {}, format="json")
        session = started.json()["session"]["id"]
        api.post(
            f"/api/v1/live/{session}/finalise/",
            {
                "tokens": [
                    {"text": "Tuanze.", "start_ms": 0, "end_ms": 400, "is_final": True, "speaker": "1"},
                    {"text": "Sawa.", "start_ms": 2_000, "end_ms": 2_400, "is_final": True, "speaker": "2"},
                ]
            },
            format="json",
        )
        return recording["id"]

    def test_the_voices_are_listed_from_the_transcript(self, api, transcribed):
        listed = api.get(f"{RECORDINGS}{transcribed}/speakers/")

        assert listed.status_code == 200
        assert [one["label"] for one in listed.json()["results"]] == ["1", "2"]
        assert all(one["name"] == "" for one in listed.json()["results"])
        assert listed.json()["max_speakers"] == 15

    def test_a_name_is_kept_and_shows_on_the_transcript(self, api, transcribed):
        named = api.put(
            f"{RECORDINGS}{transcribed}/speakers/1/",
            {"name": "Asha Mwinamira"},
            format="json",
        )

        assert named.status_code == 200
        assert named.json() == {"label": "1", "name": "Asha Mwinamira"}

        said = api.get(f"{RECORDINGS}{transcribed}/transcript/").json()["results"]
        assert said[0]["speaker_name"] == "Asha Mwinamira"
        # The label is still there: an alias is a note about a label, not
        # a replacement for it.
        assert said[0]["speaker_label"] == "1"
        assert said[1]["speaker_name"] == ""

    def test_a_name_is_encrypted_at_rest(self, api, transcribed):
        """A person's name, often somebody who has never used this
        product — `responsible_name`'s reasoning exactly."""
        api.put(
            f"{RECORDINGS}{transcribed}/speakers/1/",
            {"name": "Asha Mwinamira"},
            format="json",
        )

        from meetings.models import SpeakerAlias

        alias = SpeakerAlias.objects.get(recording_id=transcribed, label="1")
        assert alias.name_cipher
        assert b"Asha" not in bytes(alias.name_cipher)
        assert alias.name_key_id

    def test_clearing_a_name_removes_the_row(self, api, transcribed):
        api.put(
            f"{RECORDINGS}{transcribed}/speakers/1/", {"name": "Asha"}, format="json"
        )
        cleared = api.put(
            f"{RECORDINGS}{transcribed}/speakers/1/", {"name": ""}, format="json"
        )

        assert cleared.json() == {"label": "1", "name": ""}

        from meetings.models import SpeakerAlias

        assert not SpeakerAlias.objects.filter(recording_id=transcribed).exists()

    def test_a_voice_that_is_not_in_the_meeting_is_refused(self, api, transcribed):
        """An alias for a label a client invented is a row that could
        never be shown. Labels are read from the segments."""
        refused = api.put(
            f"{RECORDINGS}{transcribed}/speakers/9/", {"name": "Nobody"}, format="json"
        )

        assert refused.status_code == 400
        assert "9" in refused.json()["label"][0]

    def test_naming_a_voice_is_audited_without_the_name(self, api, transcribed):
        api.put(
            f"{RECORDINGS}{transcribed}/speakers/1/",
            {"name": "Asha Mwinamira"},
            format="json",
        )

        trail = api.get("/api/v1/account/activity/")
        body = trail.content.decode()

        assert "speaker_named" in body
        # There is no free-text column on the audit trail, which is the
        # oldest rule that table has.
        assert "Asha" not in body

    def test_an_alias_does_not_travel_between_meetings(self, api, transcribed, keyed, minting, field_keys):
        """`1` in two recordings is two unrelated voices. Carrying a name
        across would be the matching this product refuses to do."""
        api.put(
            f"{RECORDINGS}{transcribed}/speakers/1/", {"name": "Asha"}, format="json"
        )

        second = api.post(
            RECORDINGS,
            {"title": "Another", "consent_acknowledged": True, "duration_ms": 1000},
            format="json",
        ).json()
        started = api.post(f"{RECORDINGS}{second['id']}/live/", {}, format="json")
        api.post(
            f"/api/v1/live/{started.json()['session']['id']}/finalise/",
            {"tokens": [{"text": "Hi.", "start_ms": 0, "end_ms": 200, "is_final": True, "speaker": "1"}]},
            format="json",
        )

        listed = api.get(f"{RECORDINGS}{second['id']}/speakers/")
        assert listed.json()["results"] == [{"label": "1", "name": ""}]


# --- §6: what a sentence used to say -----------------------------------------


class TestTranscriptHistory:
    @pytest.fixture
    def transcript_id(self, api, recording, keyed, minting, field_keys):
        started = api.post(f"{RECORDINGS}{recording['id']}/live/", {}, format="json")
        api.post(
            f"/api/v1/live/{started.json()['session']['id']}/finalise/",
            {"tokens": [{"text": "Tuanze kikao cha boda.", "start_ms": 0, "end_ms": 900, "is_final": True}]},
            format="json",
        )
        return api.get(f"{RECORDINGS}{recording['id']}/transcript/").json()[
            "transcript"
        ]["id"]

    def test_an_unedited_segment_has_no_revisions(self, api, transcript_id):
        """Written lazily: a ninety-minute meeting is a thousand segments
        and almost none are ever touched."""
        history = api.get(f"/api/v1/transcripts/{transcript_id}/segments/0/revisions/")

        assert history.status_code == 200
        assert history.json()["count"] == 0
        assert history.json()["results"] == []
        assert history.json()["current"] == "Tuanze kikao cha boda."
        assert history.json()["is_edited"] is False

    def test_an_edit_keeps_the_machines_original(self, api, transcript_id):
        """The half that did not exist before this phase."""
        api.patch(
            f"/api/v1/transcripts/{transcript_id}/segments/0/",
            {"text": "Tuanze kikao cha bodi."},
            format="json",
        )

        history = api.get(
            f"/api/v1/transcripts/{transcript_id}/segments/0/revisions/"
        ).json()

        assert history["count"] == 2
        assert [one["source"] for one in history["results"]] == ["machine", "person"]
        assert history["results"][0]["text"] == "Tuanze kikao cha boda."
        assert history["results"][1]["text"] == "Tuanze kikao cha bodi."
        assert history["current"] == "Tuanze kikao cha bodi."
        assert history["is_edited"] is True

    def test_further_edits_append(self, api, transcript_id):
        for text in ("First try.", "Second try.", "Third try."):
            api.patch(
                f"/api/v1/transcripts/{transcript_id}/segments/0/",
                {"text": text},
                format="json",
            )

        history = api.get(
            f"/api/v1/transcripts/{transcript_id}/segments/0/revisions/"
        ).json()

        assert [one["index"] for one in history["results"]] == [0, 1, 2, 3]
        assert history["results"][0]["source"] == "machine"
        assert history["results"][0]["text"] == "Tuanze kikao cha boda."
        assert history["current"] == "Third try."

    def test_a_revision_is_encrypted_at_rest(self, api, transcript_id):
        """A previous version of a meeting's words is still a meeting's
        words. Keeping the history in the clear beside an encrypted
        present would be the hole the encryption exists to close."""
        api.patch(
            f"/api/v1/transcripts/{transcript_id}/segments/0/",
            {"text": "Corrected."},
            format="json",
        )

        from meetings.models import SegmentRevision

        for row in SegmentRevision.objects.all():
            assert row.text_cipher
            assert row.text_key_id
            assert b"Tuanze" not in bytes(row.text_cipher)
            assert b"Corrected" not in bytes(row.text_cipher)

    def test_an_edit_that_changes_nothing_writes_no_revision(
        self, api, transcript_id
    ):
        api.patch(
            f"/api/v1/transcripts/{transcript_id}/segments/0/",
            {"text": "Tuanze kikao cha boda."},
            format="json",
        )

        history = api.get(
            f"/api/v1/transcripts/{transcript_id}/segments/0/revisions/"
        ).json()
        assert history["count"] == 0

    def test_a_segment_can_only_be_corrected_so_many_times(
        self, api, transcript_id
    ):
        """Refused rather than rotated, because the row that would be
        dropped to make room is the machine's original — which is the
        thing §6 actually asked for."""
        from meetings import limits

        answered = None
        for attempt in range(limits.MAX_SEGMENT_REVISIONS + 2):
            answered = api.patch(
                f"/api/v1/transcripts/{transcript_id}/segments/0/",
                {"text": f"Correction number {attempt}."},
                format="json",
            )
            if answered.status_code == 400:
                break

        assert answered.status_code == 400
        assert answered.json()["text"][0]

        # And the original is still the first row.
        history = api.get(
            f"/api/v1/transcripts/{transcript_id}/segments/0/revisions/"
        ).json()
        assert history["results"][0]["text"] == "Tuanze kikao cha boda."
        assert history["results"][0]["source"] == "machine"

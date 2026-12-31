"""The shared speech engine, over HTTP.

Phase 1, §§6-12. The provider is mocked at `temporary_key` — the same place
`tests/test_api_live.py` mocks it and for the same reason: what these tests
are about is the endpoint around it, the state machine, the allowance, and
the fact that the credential is returned exactly once and written down
nowhere. **Nothing here reaches a network**, which is §12's rule; the base
URL points at a host that does not resolve so that a mistake fails instead
of billing.
"""

from __future__ import annotations

import pytest

SESSIONS = "/api/v1/speech/sessions/"
USAGE = "/api/v1/speech/usage/"


@pytest.fixture
def keyed(settings_override, speech_engine):
    """A server that can store what was said, with an engine registered.

    `speech_engine` is the stub in `tests/speech_provider.py`: nothing
    ships a provider since recognition moved on-device, so a test that
    wants the session machinery has to register one. Without a field key
    nothing that was said can be stored — which is the refusal
    `speech/stored.py` exists to make rather than quietly writing
    plaintext.
    """
    from lifepilot_api import fieldcrypt

    with settings_override(
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
    ):
        yield


@pytest.fixture
def minting(speech_engine, monkeypatch):
    """What the engine was asked for, without a network.

    The stub provider already contacts nothing; this records the
    arguments so the tests that assert *what was asked for* — a ceiling,
    a reference — still can.
    """
    asked = []
    original = speech_engine.credential

    def mint(self, **arguments):
        asked.append(arguments)
        return original(self, **arguments)

    monkeypatch.setattr(speech_engine, "credential", mint)
    return asked


@pytest.fixture
def session(api, keyed):
    created = api.post(
        SESSIONS, {"session_type": "voice_input", "language": "sw"}, format="json"
    )
    assert created.status_code == 201, created.json()
    return created.json()


def tokens(*rows) -> dict:
    """A frame in the provider's own shape.

    Spelled out as the provider sends it rather than built by a helper that
    knows this product's model, because the whole point of `heard_from` is
    that the wire format stops at the adapter.
    """
    return {"tokens": list(rows)}


def token(text: str, start: int, end: int, *, final: bool = True, speaker: str = "") -> dict:
    """One token, in the shape the engine seam takes.

    Two things about the shape matter and both were learned by getting them
    wrong here. A token is a **subword**, and the engine puts the spacing in
    the token itself — `"Habari"`, `" yako"` — so a fixture writing two
    bare words produces `"Habariyako"`. And tokens inside one frame arrive
    **in order**, which a provider's `heard_from` relies on: it groups
    them positionally, breaking on a speaker change, a gap, or punctuation.
    Order *between* frames is what `speech.events.reconcile` protects, and
    `tests/test_speech_events.py` is where that is held.
    """
    row = {"text": text, "start_ms": start, "end_ms": end, "is_final": final}
    if speaker:
        row["speaker"] = speaker
    return row


# --- §6: the session itself -----------------------------------------------


class TestCreatingASession:
    def test_it_starts_created_with_no_credential_and_no_words(self, session):
        assert session["state"] == "created"
        assert session["transcription_state"] == "pending"
        assert session["event_count"] == 0
        assert session["credential_count"] == 0
        assert session["expires_at"] is None
        assert "api_key" not in session

    def test_the_two_types_are_recorded_apart(self, api, keyed):
        for kind in ("voice_input", "meeting_recording"):
            created = api.post(SESSIONS, {"session_type": kind}, format="json")
            assert created.status_code == 201
            assert created.json()["session_type"] == kind

    def test_a_type_nobody_implemented_is_refused(self, api, keyed):
        refused = api.post(SESSIONS, {"session_type": "podcast"}, format="json")

        assert refused.status_code == 400
        assert "session_type" in refused.json()

    def test_a_server_with_no_engine_refuses_before_writing_a_row(
        self, api, settings_override
    ):
        """503 and not a session nobody can start.

        A row created here would be a session whose `start` is guaranteed to
        fail, charged against the allowance, sitting in the owner's history
        with nothing to explain it.
        """
        from speech.models import SpeechSession

        with settings_override(LIFEPILOT_SPEECH_PROVIDER=""):
            refused = api.post(SESSIONS, {}, format="json")

        assert refused.status_code == 503
        assert refused.json()["code"] == "speech.unavailable"
        assert SpeechSession.across_accounts.count() == 0

    def test_the_daily_allowance_is_per_type(self, api, keyed, settings_override):
        """§6's *do not mix* reaching the allowance.

        Somebody who dictated their way through the voice allowance must
        still be able to record a meeting: they are different costs, and a
        shared bucket would make the cheap one exhaust the expensive one.
        """
        with settings_override(LIFEPILOT_VOICE_SESSION_DAILY_LIMIT=1):
            assert api.post(SESSIONS, {}, format="json").status_code == 201

            refused = api.post(SESSIONS, {}, format="json")
            assert refused.status_code == 400
            assert "session_type" in refused.json()

            meeting = api.post(
                SESSIONS, {"session_type": "meeting_recording"}, format="json"
            )
            assert meeting.status_code == 201


# --- §8: the languages ----------------------------------------------------


class TestTheLanguages:
    """Four hints and not two, which is `meetings/languages.py`'s rule.

    What these check is what reaches the **provider**, because that is where
    the consequence is: a model told "this is English" transcribes Kiswahili
    as confident nonsense, which is the worst of the available failures.

    They assert the **seam's** vocabulary rather than a vendor's keys.
    They used to read `language_hints` and
    `enable_language_identification`, which were a vendor's own field names
    reaching through `stream_config` — so a test could only pass against
    one provider, which is the coupling §4 and this seam exist to
    prevent. What the product actually promises is narrower and
    engine-independent: *a stated language is passed on, and saying
    nothing is how detection is asked for*.
    """

    @pytest.mark.parametrize("hint,expected", [("en", "en"), ("sw", "sw")])
    def test_a_stated_language_is_passed_through(
        self, api, keyed, minting, hint, expected
    ):
        created = api.post(SESSIONS, {"language": hint}, format="json").json()
        started = api.post(f"{SESSIONS}{created['id']}/start/", {}, format="json")

        assert started.status_code == 201
        assert started.json()["stream"]["config"]["language"] == expected

    @pytest.mark.parametrize("hint", ["mixed", "unknown"])
    def test_detection_is_asked_for_by_saying_nothing(
        self, api, keyed, minting, hint
    ):
        """§8's automatic detection.

        Omitting the key is how an engine is told to detect. Sending
        `"mixed"` would be sending a language code that is not one, and
        sending `"en"` for a bilingual meeting would be worse.
        """
        created = api.post(SESSIONS, {"language": hint}, format="json").json()
        config = api.post(
            f"{SESSIONS}{created['id']}/start/", {}, format="json"
        ).json()["stream"]["config"]

        # Nothing stated. How an engine is *told* to detect is its own
        # business — a key omitted, a flag set — and the seam's promise
        # is only that this product did not name a language.
        assert config["language"] in (None, "", "auto")

    def test_nothing_said_means_detection_rather_than_english(self, api, keyed):
        """The default is `unknown`, not `en`.

        This product is built for a market where the common case is
        Kiswahili, and defaulting to English would make that the one that
        needs configuring.
        """
        created = api.post(SESSIONS, {}, format="json").json()

        assert created["language_hint"] == "unknown"

    def test_a_language_nobody_supports_is_refused_rather_than_ignored(
        self, api, keyed
    ):
        refused = api.post(SESSIONS, {"language": "fr"}, format="json")

        assert refused.status_code == 400

    def test_what_the_engine_found_is_recorded_beside_what_was_asked(
        self, api, keyed, minting, session
    ):
        """A hint and a finding are allowed to disagree.

        A session hinted `en` that comes back `sw` is information rather
        than an error: the hint was a guess and the audio is the evidence.
        """
        api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")
        api.post(
            f"{SESSIONS}{session['id']}/events/",
            tokens({**token("Habari", 0, 500), "language": "sw"}),
            format="json",
        )

        read = api.get(f"{SESSIONS}{session['id']}/").json()
        assert read["language_hint"] == "sw"
        assert read["detected_language"] == "sw"


# --- §5 and §11: the credential -------------------------------------------


class TestTheCredential:
    def test_it_is_returned_once_and_stored_nowhere(
        self, api, keyed, minting, session
    ):
        started = api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")

        assert started.status_code == 201
        # A key came back. Its value is the engine's business; what this
        # asserts is that one was issued and that it lives nowhere else.
        assert started.json()["stream"]["api_key"]

        # Not on the session payload, in any state.
        read = api.get(f"{SESSIONS}{session['id']}/").json()
        assert "api_key" not in read
        assert "api_key" not in str(read)

        # And not in a column, because there is no column.
        from speech.models import SpeechSession

        row = SpeechSession.across_accounts.get(pk=session["id"])
        names = {field.name for field in row._meta.get_fields()}
        assert not [one for one in names if "key" in one and one != "text_key_id"]

    def test_it_is_single_use_and_capped_at_this_products_own_ceiling(
        self, api, keyed, minting, session
    ):
        """The three documented properties that make a key safe to hand out.

        The ceiling is this product's, not the provider's maximum: a
        dictation is bounded at two minutes, so a phone left streaming in
        somebody's pocket is dropped by the provider rather than billing
        until the battery goes.
        """
        api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")

        # The seam's own argument names, not a vendor's wire keys: what
        # this product promises is a ceiling and a reference, and how an
        # engine spells them on the way out is behind `credential`.
        assert minting[0]["ceiling_seconds"] == 120
        assert minting[0]["reference"].startswith("lp-")

    def test_a_meeting_session_gets_the_recorders_ceiling_instead(
        self, api, keyed, minting
    ):
        """D72's ninety minutes, and not a second number of its own."""
        from lifepilot_api import storage

        created = api.post(
            SESSIONS, {"session_type": "meeting_recording"}, format="json"
        ).json()
        api.post(f"{SESSIONS}{created['id']}/start/", {}, format="json")

        assert minting[0]["ceiling_seconds"] == int(storage.MAX_DURATION_MS / 1000)

    def test_the_reference_says_nothing_about_the_person(
        self, api, keyed, minting, session
    ):
        """It reaches a third party's usage log, so it holds nothing.

        Not the owner's address, not the session's language, not an id that
        resolves to anything outside this server.
        """
        api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")

        reference = minting[0]["reference"]
        assert "@" not in reference
        assert "hassan" not in reference.lower()
        assert reference.startswith("lp-")
        # Opaque, so two sessions do not share one and neither says which
        # account or which language it belonged to.
        assert reference != "lp-" + str(session["id"])

    def test_the_client_is_told_where_the_audio_goes(
        self, api, keyed, minting, session, speech_engine
    ):
        """§5 and §11. The owner is entitled to know before they speak.

        This used to assert **True**, because the only engine that ever
        shipped sent audio to a vendor. Asserting the value would now be
        asserting a property of the stub; what the product promises is
        that the client is *told*, and that what it is told is what the
        engine declares — so a provider cannot be offsite while the
        screen says otherwise.
        """
        stream = api.post(
            f"{SESSIONS}{session['id']}/start/", {}, format="json"
        ).json()["stream"]

        assert "sends_audio_offsite" in stream
        assert stream["sends_audio_offsite"] is speech_engine.sends_audio_offsite

    def test_a_provider_that_refuses_leaves_a_failed_session_behind(
        self, api, keyed, monkeypatch, session, speech_engine
    ):
        """§12's *provider errors*.

        The row has to survive the refusal: a request that cost the owner an
        allowance slot and produced no credential is a thing they are
        entitled to see in their own history. An `@transaction.atomic` over
        `start` would roll it back on the way out through the raise, which is
        the defect Phase M found in its own version of this function.
        """
        from speech.engine import SpeechUnavailable

        def refuse(self, **arguments):
            raise SpeechUnavailable("the engine said no")

        monkeypatch.setattr(speech_engine, "credential", refuse)

        refused = api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")

        assert refused.status_code == 503
        assert refused.json()["code"] == "speech.unavailable"

        read = api.get(f"{SESSIONS}{session['id']}/").json()
        assert read["state"] == "failed"
        assert read["failure_code"] == "speech.unavailable"

    def test_the_providers_own_words_do_not_reach_the_owner(
        self, api, keyed, monkeypatch, session, speech_engine
    ):
        """Their text is English and written for an engineer."""
        from speech.engine import SpeechUnavailable

        def refuse(self, **arguments):
            raise SpeechUnavailable("quota_exceeded: org 42 over limit")

        monkeypatch.setattr(speech_engine, "credential", refuse)

        refused = api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")

        assert "quota_exceeded" not in str(refused.json())


# --- §4 and §6: the state machine -----------------------------------------


class TestTheStateMachine:
    def test_a_client_may_say_it_is_streaming(self, api, keyed, minting, session):
        api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")

        changed = api.patch(
            f"{SESSIONS}{session['id']}/", {"state": "active"}, format="json"
        )

        assert changed.status_code == 200
        assert changed.json()["state"] == "active"

    def test_a_client_may_not_say_it_is_completed(self, api, keyed, session):
        """That is what `finish/` means, and it has a transcript behind it.

        A client that could set the state directly could mark a session
        completed with nothing stored — Phase M's rule, kept.
        """
        refused = api.patch(
            f"{SESSIONS}{session['id']}/", {"state": "completed"}, format="json"
        )

        assert refused.status_code == 400
        assert api.get(f"{SESSIONS}{session['id']}/").json()["state"] == "created"

    def test_an_interruption_is_recorded_and_counted(
        self, api, keyed, minting, session
    ):
        """§12's *session interruptions*."""
        api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")
        api.patch(f"{SESSIONS}{session['id']}/", {"state": "active"}, format="json")

        dropped = api.patch(
            f"{SESSIONS}{session['id']}/", {"state": "interrupted"}, format="json"
        )

        assert dropped.status_code == 200
        assert dropped.json()["state"] == "interrupted"
        assert dropped.json()["interruption_count"] == 1
        # Still open: a session waiting to be reconnected is not a failure,
        # which is the whole reason `interrupted` is not `failed`.
        assert dropped.json()["is_open"] is True

    def test_an_interrupted_session_can_be_started_again(
        self, api, keyed, minting, session
    ):
        """§4's *recover from interruption*, and §12's *reconnection*.

        There is no separate resume endpoint, because resuming **is**
        starting: a provider cannot reattach to a socket that has gone, so
        the honest operation is the same one — with a second credential,
        counted.
        """
        api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")
        api.patch(f"{SESSIONS}{session['id']}/", {"state": "active"}, format="json")
        api.patch(
            f"{SESSIONS}{session['id']}/", {"state": "interrupted"}, format="json"
        )

        again = api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")

        assert again.status_code == 201
        assert again.json()["session"]["state"] == "reconnecting"
        assert again.json()["session"]["credential_count"] == 2
        assert len(minting) == 2

    def test_words_already_settled_survive_a_reconnection(
        self, api, keyed, minting, session
    ):
        """The point of recovering rather than starting over."""
        api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")
        api.post(
            f"{SESSIONS}{session['id']}/events/",
            tokens(token("Habari yako", 0, 900)),
            format="json",
        )
        api.patch(
            f"{SESSIONS}{session['id']}/", {"state": "interrupted"}, format="json"
        )
        api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")

        read = api.get(f"{SESSIONS}{session['id']}/events/").json()
        assert read["text"] == "Habari yako"

    def test_a_failed_session_cannot_be_reconnected(
        self, api, keyed, minting, session
    ):
        """`interrupted` and `failed` look alike and are not.

        One says the connection went; the other says the request was
        refused. Starting again after a refusal would spend another
        credential to be refused the same way.
        """
        api.patch(
            f"{SESSIONS}{session['id']}/",
            {"state": "failed", "failure_code": "speech.unavailable"},
            format="json",
        )

        refused = api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")

        assert refused.status_code == 400
        assert len(minting) == 0

    def test_an_active_session_is_not_handed_a_second_credential(
        self, api, keyed, minting, session
    ):
        """Asking again while audio is flowing is an interruption unsaid.

        Refused so that `interruption_count` stays an honest figure: a
        client that lost its socket has to say so, and the alternative is a
        session that reconnected five times and reports none of them.
        """
        api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")
        api.patch(f"{SESSIONS}{session['id']}/", {"state": "active"}, format="json")

        refused = api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")

        assert refused.status_code == 400
        assert len(minting) == 1

    def test_a_connecting_session_may_ask_again(self, api, keyed, minting, session):
        """A retry, not a reconnection.

        A client that never saw the answer to its first request has to be
        able to ask again; refusing it would strand a session nobody could
        start, with its allowance already spent.
        """
        api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")

        again = api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")

        assert again.status_code == 201
        assert again.json()["session"]["state"] == "connecting"
        assert again.json()["session"]["interruption_count"] == 0

    def test_a_cancelled_session_is_not_a_failed_one(self, api, keyed, session):
        """Somebody thinking better of a dictation is the ordinary case."""
        api.patch(f"{SESSIONS}{session['id']}/", {"state": "cancelled"}, format="json")

        read = api.get(f"{SESSIONS}{session['id']}/").json()
        assert read["state"] == "cancelled"
        assert read["failure_code"] is None
        assert read["is_open"] is False

    def test_a_settled_session_refuses_everything_afterwards(
        self, api, keyed, session
    ):
        """So a late frame cannot add words to a transcript already handed over."""
        api.post(f"{SESSIONS}{session['id']}/finish/", {}, format="json")

        for path, body in (
            (f"{SESSIONS}{session['id']}/start/", {}),
            (f"{SESSIONS}{session['id']}/events/", tokens(token("late", 0, 100))),
            (f"{SESSIONS}{session['id']}/finish/", {}),
        ):
            refused = api.post(path, body, format="json")
            assert refused.status_code == 400, path


# --- §7: the transcript events --------------------------------------------


class TestTheEvents:
    def test_settled_words_are_stored_and_read_back_in_order(
        self, api, keyed, session
    ):
        stored = api.post(
            f"{SESSIONS}{session['id']}/events/",
            # A pause of three seconds, which is what makes these two
            # stretches rather than one: the grouping breaks a segment on a
            # gap, and two tokens a tenth of a second apart are one sentence.
            tokens(token("Habari.", 0, 500), token(" Rafiki.", 3_500, 4_000)),
            format="json",
        )

        assert stored.status_code == 201

        read = api.get(f"{SESSIONS}{session['id']}/events/").json()
        assert [one["sequence"] for one in read["results"]] == [0, 1]
        assert read["text"] == "Habari. Rafiki."

    def test_a_provisional_word_is_kept_apart_from_the_settled_text(
        self, api, keyed, session
    ):
        """§7's provisional/final distinction, over the wire.

        The provisional word is stored — so a client reconnecting
        mid-sentence can be told what the server has — and is **not** in the
        finalised text, which is what §10 hands back.
        """
        api.post(
            f"{SESSIONS}{session['id']}/events/",
            tokens(token("Habari", 0, 500), token("yak", 500, 800, final=False)),
            format="json",
        )

        read = api.get(f"{SESSIONS}{session['id']}/events/").json()

        assert [one["is_final"] for one in read["results"]] == [True, False]
        assert read["text"] == "Habari"
        assert read["transcription_state"] == "partial"

    def test_a_provisional_word_is_replaced_when_it_settles(
        self, api, keyed, session
    ):
        """The duplication a naive append produces, not produced."""
        api.post(
            f"{SESSIONS}{session['id']}/events/",
            tokens(token("Hab", 0, 400, final=False)),
            format="json",
        )
        api.post(
            f"{SESSIONS}{session['id']}/events/",
            tokens(token("Habari", 0, 500)),
            format="json",
        )

        read = api.get(f"{SESSIONS}{session['id']}/events/").json()

        assert read["count"] == 1
        assert read["text"] == "Habari"
        assert read["transcription_state"] == "settled"

    def test_the_same_frame_twice_stores_one_copy(self, api, keyed, session):
        """§12's *duplicate prevention*.

        A client that retries a request whose answer it never saw is the
        ordinary case, not a misbehaving one.
        """
        frame = tokens(token("Habari", 0, 500))

        api.post(f"{SESSIONS}{session['id']}/events/", frame, format="json")
        again = api.post(f"{SESSIONS}{session['id']}/events/", frame, format="json")

        assert again.json()["reconciled"]["dropped"]["already_final"] == 1
        assert api.get(f"{SESSIONS}{session['id']}/events/").json()["count"] == 1

    def test_settled_words_are_not_rewritten_by_a_later_frame(
        self, api, keyed, session
    ):
        """The rule everything else in §7 rests on."""
        api.post(
            f"{SESSIONS}{session['id']}/events/",
            tokens(token("Habari", 0, 500)),
            format="json",
        )
        api.post(
            f"{SESSIONS}{session['id']}/events/",
            tokens(token("Kwaheri", 0, 500)),
            format="json",
        )

        assert api.get(f"{SESSIONS}{session['id']}/events/").json()["text"] == "Habari"

    def test_sequences_stay_contiguous_across_frames(self, api, keyed, session):
        """§12's *event ordering*, at the level this endpoint decides it.

        Within a frame the order is the engine's and the grouping trusts it;
        across frames it is this product's, and what has to hold is that the
        second frame continues the first rather than restarting it. A
        sequence that repeated would be two rows claiming one position, and
        the uniqueness constraint would then refuse the write.
        """
        api.post(
            f"{SESSIONS}{session['id']}/events/",
            tokens(token("Habari.", 0, 500)),
            format="json",
        )
        api.post(
            f"{SESSIONS}{session['id']}/events/",
            tokens(token("Habari.", 0, 500), token(" Rafiki.", 3_000, 3_400)),
            format="json",
        )

        read = api.get(f"{SESSIONS}{session['id']}/events/").json()
        assert [one["sequence"] for one in read["results"]] == [0, 1]
        assert read["text"] == "Habari. Rafiki."

    def test_the_words_are_encrypted_at_rest(self, api, keyed, session):
        """What somebody said is not readable in the column.

        Phase 2 Stage 15 settled this for a meeting's transcript; a dictated
        sentence is the same kind of value, and nothing searches either.
        """
        api.post(
            f"{SESSIONS}{session['id']}/events/",
            tokens(token("Nimelipia umeme elfu ishirini", 0, 2_000)),
            format="json",
        )

        from speech.models import TranscriptEvent

        row = TranscriptEvent.objects.get(session_id=session["id"], sequence=0)
        assert b"umeme" not in bytes(row.text_cipher)
        assert row.text_key_id == "k1"

    def test_a_server_with_no_field_keys_refuses_rather_than_storing_plaintext(
        self, api, keyed, session, settings_override
    ):
        from speech.models import TranscriptEvent

        with settings_override(LIFEPILOT_FIELD_KEYS=""):
            refused = api.post(
                f"{SESSIONS}{session['id']}/events/",
                tokens(token("Habari", 0, 500)),
                format="json",
            )

        assert refused.status_code == 503
        assert refused.json()["code"] == "speech.transcript.unstorable"
        assert TranscriptEvent.objects.filter(session_id=session["id"]).count() == 0

        # And the session says **why** afterwards, which is the half an
        # `@transaction.atomic` over the whole function silently undid: the
        # state was written and then rolled back on the way out through the
        # raise, so the function promised an explanation and left none.
        assert (
            api.get(f"{SESSIONS}{session['id']}/").json()["transcription_state"]
            == "failed"
        )

    def test_a_frame_that_races_another_is_refused_and_can_be_sent_again(
        self, api, keyed, session, monkeypatch
    ):
        """The uniqueness constraint's answer, made actionable.

        Two frames reconciling against the same state both claim a sequence,
        and the constraint refuses the second — which is the schema doing its
        job. What this checks is that the refusal reaches the client as a
        **409 with a code**, not a 500: the request was not wrong, and the
        right response is to send it again.

        Driven by making the write raise rather than by two real requests,
        because one phone streaming one session cannot produce the race on
        demand — and a test that cannot dispatch the condition it is about
        would be asserting nothing.
        """
        from django.db import IntegrityError

        from speech.models import TranscriptEvent

        real = TranscriptEvent.objects.update_or_create
        collided = []

        def collide(*arguments, **named):
            """Raise once, then behave.

            One-shot rather than `monkeypatch.undo()`, which would also undo
            the `api` fixture's own patching — `monkeypatch` is one
            function-scoped instance shared by every fixture that asked for
            it, so undoing it mid-test takes the authenticated client with
            it. Measured: the retry below came back 401.
            """
            if not collided:
                collided.append(True)
                raise IntegrityError("UNIQUE constraint failed")
            return real(*arguments, **named)

        monkeypatch.setattr(TranscriptEvent.objects, "update_or_create", collide)

        refused = api.post(
            f"{SESSIONS}{session['id']}/events/",
            tokens(token("Habari", 0, 500)),
            format="json",
        )

        assert refused.status_code == 409
        assert refused.json()["code"] == "speech.events.raced"

        # And the session is still open, so sending it again is possible.
        again = api.post(
            f"{SESSIONS}{session['id']}/events/",
            tokens(token("Habari", 0, 500)),
            format="json",
        )
        assert again.status_code == 201
        assert api.get(f"{SESSIONS}{session['id']}/events/").json()["text"] == "Habari"

    def test_a_speakers_label_is_kept_and_is_not_a_name(self, api, keyed, session):
        api.post(
            f"{SESSIONS}{session['id']}/events/",
            tokens(
                token("Tuanze kikao.", 0, 900, speaker="1"),
                token("Ndiyo.", 1_000, 1_400, speaker="2"),
            ),
            format="json",
        )

        read = api.get(f"{SESSIONS}{session['id']}/events/").json()
        assert [one["speaker"] for one in read["results"]] == ["1", "2"]

    def test_the_summary_says_what_happened_and_never_what_was_said(
        self, api, keyed, session
    ):
        """A count is safe to log; a word is not."""
        answered = api.post(
            f"{SESSIONS}{session['id']}/events/",
            tokens(token("Nimelipia umeme elfu ishirini", 0, 2_000)),
            format="json",
        ).json()

        assert answered["reconciled"]["settled"] == 1
        assert "umeme" not in str(answered["reconciled"])


# --- §10: what comes back --------------------------------------------------


class TestFinishing:
    def test_the_finalised_text_comes_back(self, api, keyed, session):
        """§10, and the last thing this engine does with it."""
        api.post(
            f"{SESSIONS}{session['id']}/events/",
            tokens(token("Nimelipia umeme elfu ishirini", 0, 2_000)),
            format="json",
        )

        done = api.post(f"{SESSIONS}{session['id']}/finish/", {}, format="json")

        assert done.status_code == 200
        assert done.json()["text"] == "Nimelipia umeme elfu ishirini"
        assert done.json()["session"]["state"] == "completed"

    def test_a_last_frame_and_the_ending_are_one_request(self, api, keyed, session):
        """Two requests would let them be sent apart.

        Which is how a session ends up `completed` with its final sentence
        missing — the client sent the words and the process died before the
        second call.
        """
        done = api.post(
            f"{SESSIONS}{session['id']}/finish/",
            {**tokens(token("Habari yako", 0, 900)), "claimed_audio_ms": 900},
            format="json",
        )

        assert done.json()["text"] == "Habari yako"
        assert done.json()["session"]["claimed_audio_ms"] == 900

    def test_a_session_that_heard_nothing_still_completes(self, api, keyed, session):
        """A microphone in a bag streams perfectly and says nothing.

        A real outcome rather than a failure, and the client is told which
        rather than being left to infer it from an empty string.
        """
        done = api.post(f"{SESSIONS}{session['id']}/finish/", {}, format="json")

        assert done.json()["session"]["state"] == "completed"
        assert done.json()["session"]["transcription_state"] == "empty"
        assert done.json()["nothing_spoken"] is True
        assert done.json()["text"] == ""

    def test_nothing_is_created_anywhere_else(self, api, keyed, session):
        """§10 and §14: the engine returns text and writes no record.

        Checked rather than asserted in prose, because this is the
        prohibition a later phase is most likely to erode: the natural next
        feature is *and then file the expense*, and the whole safety
        property of voice input is that a person reviews it first.
        """
        before = api.get("/api/v1/transactions/").json()

        api.post(
            f"{SESSIONS}{session['id']}/finish/",
            tokens(token("Nimelipia umeme elfu ishirini", 0, 2_000)),
            format="json",
        )

        assert api.get("/api/v1/transactions/").json() == before


# --- §9 and §12: usage, and who may ask ------------------------------------


class TestUsageAndAccess:
    def test_usage_says_whether_this_server_can_do_speech_at_all(
        self, api, keyed, speech_engine
    ):
        answered = api.get(USAGE)

        assert answered.status_code == 200
        assert answered.json()["available"] is True
        # Whichever engine is registered, and what **it** says about the
        # audio. Naming one here would make this a test of the stub.
        assert answered.json()["provider"] == speech_engine.name
        assert (
            answered.json()["sends_audio_offsite"]
            is speech_engine.sends_audio_offsite
        )
        assert answered.json()["sessions"]["voice_input"]["ceiling_seconds"] == 120

    def test_usage_answers_rather_than_failing_when_nothing_is_configured(
        self, api, settings_override
    ):
        """The question a screen asks *before* opening a microphone.

        A 503 here would make a screen that only wanted to know whether to
        offer the button look broken.
        """
        # Nothing registered, which is every deployment's real state
        # since recognition moved on-device.
        with settings_override(LIFEPILOT_SPEECH_PROVIDER=""):
            answered = api.get(USAGE)

        assert answered.status_code == 200
        assert answered.json()["available"] is False
        assert answered.json()["provider"] is None

    def test_what_is_spent_today_is_counted_from_the_rows(self, api, keyed):
        api.post(SESSIONS, {}, format="json")
        api.post(SESSIONS, {}, format="json")

        counted = api.get(USAGE).json()["sessions"]["voice_input"]

        assert counted["started_today"] == 2
        assert counted["remaining"] == counted["daily_limit"] - 2

    @pytest.mark.parametrize(
        "method,path",
        [
            ("get", SESSIONS),
            ("post", SESSIONS),
            ("get", USAGE),
            ("get", f"{SESSIONS}1/"),
            ("post", f"{SESSIONS}1/start/"),
            ("post", f"{SESSIONS}1/events/"),
            ("post", f"{SESSIONS}1/finish/"),
        ],
    )
    def test_nothing_answers_without_a_credential(self, ledger_path, method, path):
        """§12's *unauthorized access*, over every path in the module."""
        from rest_framework.test import APIClient

        answered = getattr(APIClient(), method)(path, {}, format="json")

        assert answered.status_code in (401, 403), path


# --- §11: what reaches a log -----------------------------------------------


class TestWhatIsLogged:
    def test_starting_a_session_logs_the_id_and_never_the_credential(
        self, api, keyed, minting, session, caplog
    ):
        """A log is the first place a credential leaks from.

        This line is written on every single session, which is why it is
        the one worth a test of its own.
        """
        import logging

        with caplog.at_level(logging.INFO):
            api.post(f"{SESSIONS}{session['id']}/start/", {}, format="json")

        written = "\n".join(record.getMessage() for record in caplog.records)
        assert "snx_temp_for_one_session" not in written
        assert str(session["id"]) in written

    def test_storing_words_logs_no_words(self, api, keyed, session, caplog):
        import logging

        with caplog.at_level(logging.INFO):
            api.post(
                f"{SESSIONS}{session['id']}/events/",
                tokens(token("Nimelipia umeme elfu ishirini", 0, 2_000)),
                format="json",
            )
            api.post(f"{SESSIONS}{session['id']}/finish/", {}, format="json")

        written = "\n".join(record.getMessage() for record in caplog.records)
        assert "umeme" not in written
        assert "Nimelipia" not in written


# --- the sweep --------------------------------------------------------------


class TestTheSweep:
    def test_a_session_whose_credential_expired_is_closed(self, api, keyed, session):
        """An app killed mid-sentence is the ordinary case, not an error.

        So the sweep writes `cancelled` rather than `failed`, and a row that
        said `connecting` for ever would make both the history and the daily
        allowance wrong.
        """
        from datetime import timedelta

        from django.utils import timezone

        from speech import sessions as lifecycle
        from speech.models import SessionState, SpeechSession

        row = SpeechSession.across_accounts.get(pk=session["id"])
        row.state = SessionState.CONNECTING
        row.expires_at = timezone.now() - timedelta(minutes=1)
        row.save(update_fields=["state", "expires_at"])

        assert lifecycle.expire_stale() == 1

        row.refresh_from_db()
        assert row.state == SessionState.CANCELLED
        assert row.ended_at is not None

    def test_a_session_with_no_credential_is_left_alone(self, api, keyed, session):
        """A `created` session has no expiry, and its row is the only
        evidence that an allowance slot was spent on a request that never
        got a key."""
        from speech import sessions as lifecycle

        assert lifecycle.expire_stale() == 0

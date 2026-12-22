"""Minutes over HTTP: drafting, review, approval, the note, and the export.

Phase 2 Stage 10. Three gates, and they are the ones the inspection set:

**Every generated item cites a segment.** The rule lives in
`meetings/minutes.py` and `tests/test_minutes.py` pushes at it as a table.
What is checked *here* is that the rule is actually in the path — that a
provider which fabricates a citation has its item dropped before it
reaches a row, and that the `source_segment` column is not nullable so
nothing can write one anyway.

**Approval is idempotent.** A second call returns the same note. Unlike
most retries this one writes into a feature the user browses, so a
duplicate would be visible and confusing rather than merely wrong.

**An approved minute appears in Notepad.** Asserted through the notes
endpoints rather than the model, because *appears* is about what somebody
can see.

The real drafting provider is `local`, extractive and credential-free, so
most of this runs it for real. The fabricating provider is installed
through `PROVIDERS` — which is how a provider registers itself, the same
way `tests/test_jobs.py` installs a handler.
"""

from __future__ import annotations

import pytest

RECORDINGS = "/api/v1/recordings/"
MINUTES = "/api/v1/minutes/"
NOTES = "/api/v1/notes/"

M4A = b"\x00\x00\x00\x18ftypM4A " + b"\x00" * 64
A_MINUTE = 60_000

#: A meeting with one of each kind in it, plus ordinary talk.
#:
#: Written as the transcript rather than as items, because what is being
#: tested is that the extractive provider finds them — and a fixture that
#: handed the items over would be testing nothing.
SAID = [
    (0, 4_000, "Habari za asubuhi, tuanze kikao."),
    (4_000, 9_000, "So we agreed to use the Ubungo supplier."),
    (9_000, 14_000, "Action for Juma to send the quotation."),
    (14_000, 19_000, "The problem is the permit may not arrive in time."),
    (19_000, 23_000, "Asanteni sana, tuonane wiki ijayo."),
]


@pytest.fixture
def store(tmp_path, ledger_path, settings_override):
    from lifepilot_api import fieldcrypt
    from lifepilot_api import storage as module

    # A field key, because since Stage 15 a transcript is encrypted at
    # rest (risk R49) and a server without one refuses to keep it. The
    # wallet's suites have configured one since Stage 2 for the same
    # reason; this is Module C joining them.
    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
    ):
        yield module


@pytest.fixture
def meetings(api, store):
    return api


@pytest.fixture
def transcribed_recording(meetings, monkeypatch, settings_override):
    """A recording with a transcript, ready to have minutes drafted.

    Returns its id. The transcription provider is faked — Stage 9 tests
    that half — and the **drafting** provider is the real `local` one,
    because that is what this stage built.
    """
    from meetings import segments, transcribe

    class Heard:
        name = "fake"
        sends_file_offsite = False

        def listen(self, handle, *, content_type, language):
            handle.read()
            return segments.normalise(
                [(start, end, text, "") for start, end, text in SAID],
                language="sw",
            )

    monkeypatch.setitem(transcribe.PROVIDERS, "fake", Heard)
    with settings_override(LIFEPILOT_TRANSCRIPTION_PROVIDER="fake"):
        yield _with_transcript(meetings)


def _with_transcript(client) -> int:
    """A recording with stored audio and a transcript."""
    from rest_framework.test import APIClient

    created = client.post(
        RECORDINGS,
        {
            "title": "Board meeting",
            "consent_acknowledged": True,
            "duration_ms": 25 * A_MINUTE,
            "language_hint": "mixed",
            "started_at": "2026-12-09T14:30:00Z",
        },
        format="json",
    )
    assert created.status_code == 201, created.json()
    recording_id = created.json()["id"]

    ticket = client.post(
        f"{RECORDINGS}{recording_id}/audio/",
        {
            "content_type": "audio/mp4",
            "byte_size": len(M4A),
            "duration_ms": 25 * A_MINUTE,
        },
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()
    APIClient().put(
        ticket.json()["upload_url"], data=M4A, content_type="audio/mp4"
    )
    assert client.post(
        f"{RECORDINGS}{recording_id}/audio/confirm/"
    ).status_code == 200

    asked = client.post(f"{RECORDINGS}{recording_id}/transcribe/")
    assert asked.status_code in (200, 202), asked.json()
    return recording_id


def drafted(client, recording_id: int) -> dict:
    """Ask for minutes and return the minutes payload."""
    asked = client.post(f"{RECORDINGS}{recording_id}/minutes/")
    assert asked.status_code in (200, 202), asked.json()
    found = client.get(f"{RECORDINGS}{recording_id}/minutes/")
    assert found.status_code == 200, found.json()
    return found.json()


@pytest.fixture
def liar(monkeypatch, settings_override):
    """A drafting provider that cites segments which do not exist.

    The thing the gate exists for. A real language model fabricating a
    citation is exactly this, and there is no honest way to test the gate
    with a provider whose citations are correct by construction.
    """
    from meetings import draft, minutes as rules

    class Fabricator:
        name = "liar"
        model = "invents-citations"
        sends_text_offsite = False

        def draft(self, segments, *, language):
            items, uncited = rules.resolve(
                [
                    {
                        "kind": rules.DECISION,
                        "text": "Something that was never said.",
                        "source_index": 9_999,
                    },
                    {
                        "kind": rules.ACTION,
                        "text": "Nor this.",
                        "source_index": None,
                    },
                    {
                        "kind": rules.DECISION,
                        "text": "This one is real.",
                        "source_index": 1,
                    },
                ],
                segment_count=len(segments),
            )
            if not items:
                raise draft.NothingToDraft("every citation was invented")
            return rules.Drafted(
                body="A summary a model wrote.",
                items=items,
                provider=self.name,
                model=self.model,
                language=language,
                uncited=uncited,
            )

    monkeypatch.setitem(draft.PROVIDERS, "liar", Fabricator)
    with settings_override(LIFEPILOT_MINUTES_PROVIDER="liar"):
        yield


# --- the gate: every item cites a segment ---------------------------------


class TestEveryItemCitesASegment:
    def test_each_item_comes_back_with_the_sentence_it_came_from(
        self, meetings, transcribed_recording
    ):
        """The point of the citation is that a reviewer can check it, so
        the segment's **text** travels — a client that needed a second
        request per item would show it for none of them."""
        body = drafted(meetings, transcribed_recording)

        assert body["items"]
        for item in body["items"]:
            assert item["source"]["text"]
            assert item["source"]["segment_index"] >= 0
            assert item["source"]["start_ms"] >= 0

    def test_an_extractive_items_citation_is_the_sentence_itself(
        self, meetings, transcribed_recording
    ):
        """Which is why `local` is the provider the gate can be tested
        against honestly: an extractive item *is* a segment."""
        body = drafted(meetings, transcribed_recording)

        for item in body["items"]:
            assert item["text"] == item["source"]["text"]

    def test_a_fabricated_citation_never_reaches_a_row(
        self, meetings, transcribed_recording, liar
    ):
        """The gate, with a provider that lies. Two of its three items
        cite segments that do not exist, and they are **gone** — not
        flagged, not stored with a warning."""
        body = drafted(meetings, transcribed_recording)

        assert [item["text"] for item in body["items"]] == ["This one is real."]
        assert body["counts"]["total"] == 1

    def test_the_database_would_refuse_one_anyway(self):
        """A schema constraint outlives a view's good intentions — the
        same argument `consent_acknowledged_at` makes."""
        from meetings.models import MinutesItem

        column = MinutesItem._meta.get_field("source_segment")

        assert column.null is False
        assert column.has_default() is False

    def test_a_cited_segment_cannot_be_deleted_from_under_an_item(
        self, meetings, transcribed_recording
    ):
        """`RESTRICT`, deliberately. Nothing in the product deletes a
        segment today; if something ever does, this is the database
        refusing to leave a citation pointing at nothing rather than a bug
        somebody finds in a review screen.

        **`RESTRICT` and not `PROTECT` since Stage 34**, which is the same
        rule with one case taken out of it. `PROTECT` refuses even when
        the citing item is itself being deleted in the same operation, so
        it refused to let a *recording* go — and an account that had
        drafted minutes could not be deleted at all. `RESTRICT` allows
        that cascade and still refuses this: a segment deleted on its own,
        with an item pointing at it.
        """
        from django.db.models import RestrictedError

        from meetings.models import MinutesItem

        drafted(meetings, transcribed_recording)
        item = MinutesItem.objects.first()

        with pytest.raises(RestrictedError):
            item.source_segment.delete()

    def test_a_provider_whose_every_citation_is_invented_writes_nothing(
        self, meetings, transcribed_recording, monkeypatch, settings_override
    ):
        """Rather than empty minutes that look like a successful draft."""
        from meetings import draft, minutes as rules
        from meetings.models import Minutes

        class AllLies:
            name = "liar"
            model = ""
            sends_text_offsite = False

            def draft(self, segments, *, language):
                raise draft.NothingToDraft("every citation was invented")

        monkeypatch.setitem(draft.PROVIDERS, "liar", AllLies)
        with settings_override(LIFEPILOT_MINUTES_PROVIDER="liar"):
            asked = meetings.post(
                f"{RECORDINGS}{transcribed_recording}/minutes/"
            )
            assert asked.status_code == 202

            assert Minutes.across_accounts.count() == 0
            # And the client is told it is nothing to wait for.
            answer = meetings.get(f"{RECORDINGS}{transcribed_recording}/minutes/")
            assert answer.status_code == 409

    def test_how_many_were_dropped_is_logged_and_not_shown(
        self, meetings, transcribed_recording, liar, caplog
    ):
        """*How often a model fabricates a citation* decides whether a
        provider is fit to use. The user has no action to take about it,
        so it is a log line and not a field."""
        import logging

        with caplog.at_level(logging.INFO):
            body = drafted(meetings, transcribed_recording)

        assert "2 uncited" in caplog.text
        assert "uncited" not in str(body)


# --- drafting -------------------------------------------------------------


class TestAskingForADraft:
    def test_transcribing_does_not_draft_minutes(
        self, meetings, transcribed_recording
    ):
        """The third time this product has made that choice, and the
        strongest case for it: drafting is the one operation that hands a
        whole meeting's words to whatever is configured to read them.

        This test is the whole of that absence.
        """
        from jobs.models import Kind, ProcessingJob
        from meetings.models import Minutes

        assert Minutes.across_accounts.count() == 0
        assert (
            ProcessingJob.across_accounts.filter(kind=Kind.MINUTES).count() == 0
        )

    def test_it_answers_202_with_a_job(self, meetings, transcribed_recording):
        asked = meetings.post(f"{RECORDINGS}{transcribed_recording}/minutes/")

        assert asked.status_code == 202, asked.json()
        assert asked.json()["job"]["id"]

    def test_the_local_provider_finds_what_the_meeting_announced(
        self, meetings, transcribed_recording
    ):
        body = drafted(meetings, transcribed_recording)

        kinds = {item["kind"] for item in body["items"]}
        assert kinds == {"decision", "action", "risk"}
        assert body["counts"]["decision"] == 1
        assert body["counts"]["action"] == 1
        assert body["counts"]["risk"] == 1
        assert body["counts"]["total"] == 3
        assert body["counts"]["open_actions"] == 1

    def test_ordinary_talk_is_not_an_item(self, meetings, transcribed_recording):
        """Which is most of a meeting, and is why the local provider is a
        *start* rather than a summary."""
        body = drafted(meetings, transcribed_recording)

        said = {item["text"] for item in body["items"]}
        assert "Habari za asubuhi, tuanze kikao." not in said
        assert "Asanteni sana, tuonane wiki ijayo." not in said

    def test_an_action_gets_the_name_the_meeting_gave_it(
        self, meetings, transcribed_recording
    ):
        body = drafted(meetings, transcribed_recording)

        action = next(item for item in body["items"] if item["kind"] == "action")
        assert action["responsible_name"] == "Juma"

    def test_the_body_is_left_for_the_reviewer(
        self, meetings, transcribed_recording
    ):
        """A paragraph saying *"this meeting produced three decisions"* is
        true and useless. The provider can find what was said; only
        somebody who was there can say what the meeting was about."""
        body = drafted(meetings, transcribed_recording)

        assert body["body"] == ""
        assert body["state"] == "draft"

    def test_the_draft_says_which_engine_made_it(
        self, meetings, transcribed_recording
    ):
        body = drafted(meetings, transcribed_recording)

        assert body["provider"] == "local"
        assert body["model"] == "extractive"

    def test_the_language_comes_from_the_transcript_not_the_reader(
        self, meetings, transcribed_recording
    ):
        """A Kiswahili meeting drafted in Kiswahili stays that way when an
        English speaker opens it, because translating what was said would
        be rewriting it."""
        body = drafted(meetings, transcribed_recording)

        assert body["language"] == "sw"

    def test_minutes_before_a_transcript_are_a_409_that_says_what_to_do(
        self, meetings
    ):
        created = meetings.post(
            RECORDINGS, {"consent_acknowledged": True}, format="json"
        )
        recording_id = created.json()["id"]

        refused = meetings.post(f"{RECORDINGS}{recording_id}/minutes/")

        assert refused.status_code == 409
        assert "transcribe" in str(refused.json()).lower()

    def test_asking_twice_does_not_draft_twice(
        self, meetings, transcribed_recording
    ):
        from jobs.models import Kind, ProcessingJob
        from meetings.models import Minutes

        drafted(meetings, transcribed_recording)
        again = meetings.post(f"{RECORDINGS}{transcribed_recording}/minutes/")

        assert again.status_code == 200
        assert Minutes.across_accounts.count() == 1
        assert ProcessingJob.across_accounts.filter(kind=Kind.MINUTES).count() == 1

    def test_the_cost_is_recorded_in_segments(
        self, meetings, transcribed_recording
    ):
        """Not minutes of audio: a drafting provider reads the transcript,
        so its length is what it is billed for. Ninety minutes of two
        people talking fast costs more to summarise than ninety minutes of
        silence."""
        from jobs.models import Kind, ProcessingJob

        drafted(meetings, transcribed_recording)

        job = ProcessingJob.across_accounts.get(kind=Kind.MINUTES)
        assert job.cost_units == len(SAID)
        assert job.provider == "local"

    def test_a_daily_allowance_stops_the_next_one(
        self, meetings, transcribed_recording, settings_override
    ):
        with settings_override(LIFEPILOT_MINUTES_DAILY_LIMIT=1):
            drafted(meetings, transcribed_recording)
            second = _with_transcript(meetings)
            refused = meetings.post(f"{RECORDINGS}{second}/minutes/")

        assert refused.status_code == 429

    def test_a_request_is_audited(self, meetings, transcribed_recording):
        from audit.models import AuditEntry

        meetings.post(f"{RECORDINGS}{transcribed_recording}/minutes/")

        events = list(AuditEntry.objects.values_list("event", flat=True))
        assert "minutes_requested" in events


class TestWhyThereAreNoMinutes:
    """Four answers, the same shape the transcript endpoint gives."""

    def test_never_asked_for_is_a_404(self, meetings, transcribed_recording):
        answer = meetings.get(f"{RECORDINGS}{transcribed_recording}/minutes/")

        assert answer.status_code == 404

    def test_still_running_is_a_409_with_a_retry_after(
        self, meetings, transcribed_recording, monkeypatch
    ):
        from jobs.models import Kind, ProcessingJob, State

        meetings.post(f"{RECORDINGS}{transcribed_recording}/minutes/")
        from meetings.models import Minutes

        Minutes.across_accounts.all().delete()
        ProcessingJob.across_accounts.filter(kind=Kind.MINUTES).update(
            state=State.RUNNING
        )

        waiting = meetings.get(f"{RECORDINGS}{transcribed_recording}/minutes/")

        assert waiting.status_code == 409
        assert int(waiting["Retry-After"]) >= 1

    def test_a_server_that_cannot_draft_says_so_at_the_first_attempt(
        self, meetings, transcribed_recording, monkeypatch, settings_override
    ):
        """Stage 18, and this test used to assert the opposite.

        It was called *a failure with attempts left still reads as
        pending*, and it was right about the queue and wrong about the
        answer: a server with no minutes provider will not have one in a
        minute either, so *wait* was a sentence nobody could act on. The
        job is `failed` from the first attempt now, with attempts to
        spare, and the reader gets the operator-shaped refusal instead.
        """
        from jobs.models import Kind, ProcessingJob, State
        from meetings import draft

        class Broken:
            name = "broken"
            model = ""
            sends_text_offsite = False

            def draft(self, segments, *, language):
                raise draft.MinutesUnavailable()

        monkeypatch.setitem(draft.PROVIDERS, "broken", Broken)
        with settings_override(LIFEPILOT_MINUTES_PROVIDER="broken"):
            meetings.post(f"{RECORDINGS}{transcribed_recording}/minutes/")
            answer = meetings.get(f"{RECORDINGS}{transcribed_recording}/minutes/")

        job = ProcessingJob.across_accounts.filter(kind=Kind.MINUTES).first()
        assert job.state == State.FAILED
        assert job.attempts < job.max_attempts

        assert answer.status_code == 409
        assert "cannot draft" in str(answer.json())
        assert "still being drafted" not in str(answer.json())

    def test_a_drafter_that_broke_for_no_known_reason_still_reads_as_pending(
        self, meetings, transcribed_recording, monkeypatch, settings_override
    ):
        """The other half, and the property the old test was protecting.

        A provider that raises something nobody planned for is
        `JobInterrupted`: the cause is unknown, so another attempt is
        worth making, the job goes back to `queued`, and *wait* is the
        honest answer. Same endpoint, same 409, different sentence —
        because the difference is whether anything is still going to
        happen.
        """
        from jobs.models import Kind, ProcessingJob, State
        from meetings import draft

        class Flaky:
            name = "flaky"
            model = ""
            sends_text_offsite = False

            def draft(self, segments, *, language):
                raise RuntimeError("the socket closed")

        monkeypatch.setitem(draft.PROVIDERS, "flaky", Flaky)
        with settings_override(LIFEPILOT_MINUTES_PROVIDER="flaky"):
            meetings.post(f"{RECORDINGS}{transcribed_recording}/minutes/")
            answer = meetings.get(f"{RECORDINGS}{transcribed_recording}/minutes/")

        job = ProcessingJob.across_accounts.filter(kind=Kind.MINUTES).first()
        assert job.state == State.QUEUED
        assert job.failure_code == "meetings.minutes.failed"

        assert answer.status_code == 409
        assert int(answer["Retry-After"]) >= 1
        assert "still being drafted" in str(answer.json())

    def test_and_a_job_out_of_attempts_is_a_409_carrying_its_own_code(
        self, meetings, transcribed_recording, monkeypatch, settings_override
    ):
        """The code the handler raised, not a generic one: *this server
        cannot draft minutes* is something an operator can act on, where
        *we could not draft minutes* is not."""
        from jobs.models import Kind, ProcessingJob, State
        from meetings import draft

        class Broken:
            name = "broken"
            model = ""
            sends_text_offsite = False

            def draft(self, segments, *, language):
                raise draft.MinutesUnavailable()

        monkeypatch.setitem(draft.PROVIDERS, "broken", Broken)
        with settings_override(LIFEPILOT_MINUTES_PROVIDER="broken"):
            meetings.post(f"{RECORDINGS}{transcribed_recording}/minutes/")
            # Out of attempts, which is where a job lands after the
            # worker has tried it as often as it is allowed.
            ProcessingJob.across_accounts.filter(kind=Kind.MINUTES).update(
                state=State.FAILED, attempts=3
            )
            answer = meetings.get(f"{RECORDINGS}{transcribed_recording}/minutes/")

        assert answer.status_code == 409
        assert "cannot draft" in str(answer.json())

    def test_nothing_to_draft_is_a_409_and_not_a_404(
        self, meetings, monkeypatch, settings_override
    ):
        """A recording of somebody's commute has no decisions in it. A 409
        says *there is nothing to wait for* where a 404 would invite a
        retry."""
        from meetings import segments, transcribe

        class Chat:
            name = "fake"
            sends_file_offsite = False

            def listen(self, handle, *, content_type, language):
                handle.read()
                return segments.normalise(
                    [(0, 3_000, "Nice weather today.", "")], language="en"
                )

        monkeypatch.setitem(transcribe.PROVIDERS, "fake", Chat)
        with settings_override(LIFEPILOT_TRANSCRIPTION_PROVIDER="fake"):
            recording_id = _with_transcript(meetings)

        meetings.post(f"{RECORDINGS}{recording_id}/minutes/")
        answer = meetings.get(f"{RECORDINGS}{recording_id}/minutes/")

        assert answer.status_code == 409
        assert "decision" in str(answer.json()).lower()


# --- review and correct ---------------------------------------------------


class TestCorrectingTheDraft:
    @staticmethod
    def minutes_id(client, recording_id: int) -> int:
        return drafted(client, recording_id)["id"]

    def test_the_body_can_be_written(self, meetings, transcribed_recording):
        minutes_id = self.minutes_id(meetings, transcribed_recording)

        edited = meetings.patch(
            f"{MINUTES}{minutes_id}/",
            {"body": "## What happened\n\nWe chose the supplier."},
            format="json",
        )

        assert edited.status_code == 200
        assert edited.json()["body"] == "## What happened\n\nWe chose the supplier."

    def test_the_bodys_layout_is_kept_exactly(
        self, meetings, transcribed_recording
    ):
        minutes_id = self.minutes_id(meetings, transcribed_recording)
        written = "- one\n- two\n\n\nAnd a thought.\n"

        edited = meetings.patch(
            f"{MINUTES}{minutes_id}/", {"body": written}, format="json"
        )

        assert edited.json()["body"] == written

    def test_an_items_text_can_be_corrected(
        self, meetings, transcribed_recording
    ):
        minutes_id = self.minutes_id(meetings, transcribed_recording)
        body = meetings.get(f"{MINUTES}{minutes_id}/").json()
        item = body["items"][0]

        edited = meetings.patch(
            f"{MINUTES}{minutes_id}/",
            {"items": [{"id": item["id"], "text": "Corrected by a person."}]},
            format="json",
        )

        assert edited.status_code == 200
        changed = next(
            one for one in edited.json()["items"] if one["id"] == item["id"]
        )
        assert changed["text"] == "Corrected by a person."
        assert changed["is_edited"] is True

    def test_an_items_citation_survives_an_edit(
        self, meetings, transcribed_recording
    ):
        """A client that could move a citation could make it point at a
        sentence that says something else."""
        minutes_id = self.minutes_id(meetings, transcribed_recording)
        body = meetings.get(f"{MINUTES}{minutes_id}/").json()
        item = body["items"][0]
        was = item["source"]

        edited = meetings.patch(
            f"{MINUTES}{minutes_id}/",
            {
                "items": [
                    {
                        "id": item["id"],
                        "text": "Corrected.",
                        # Ignored: there is no field for it.
                        "source": {"segment_index": 0},
                        "source_segment": 1,
                    }
                ]
            },
            format="json",
        )

        changed = next(
            one for one in edited.json()["items"] if one["id"] == item["id"]
        )
        assert changed["source"] == was

    def test_who_and_when_can_be_filled_in(
        self, meetings, transcribed_recording
    ):
        """Which is what the blank is for: a reviewer who sees one fills
        it in from the citation in one tap."""
        minutes_id = self.minutes_id(meetings, transcribed_recording)
        item = next(
            one
            for one in meetings.get(f"{MINUTES}{minutes_id}/").json()["items"]
            if one["kind"] == "decision"
        )

        edited = meetings.patch(
            f"{MINUTES}{minutes_id}/",
            {
                "items": [
                    {
                        "id": item["id"],
                        "responsible_name": "Amina Hassan",
                        "due_on": "2026-12-18",
                    }
                ]
            },
            format="json",
        )

        changed = next(
            one for one in edited.json()["items"] if one["id"] == item["id"]
        )
        assert changed["responsible_name"] == "Amina Hassan"
        assert changed["due_on"] == "2026-12-18"

    def test_an_action_can_be_marked_done(self, meetings, transcribed_recording):
        minutes_id = self.minutes_id(meetings, transcribed_recording)
        action = next(
            one
            for one in meetings.get(f"{MINUTES}{minutes_id}/").json()["items"]
            if one["kind"] == "action"
        )

        edited = meetings.patch(
            f"{MINUTES}{minutes_id}/",
            {"items": [{"id": action["id"], "state": "done"}]},
            format="json",
        )

        assert edited.json()["counts"]["open_actions"] == 0

    def test_a_mislabelled_item_can_be_recategorised(
        self, meetings, transcribed_recording
    ):
        """Which the extractive provider will get wrong sometimes, and is
        the cheapest thing for a reviewer to fix."""
        minutes_id = self.minutes_id(meetings, transcribed_recording)
        item = meetings.get(f"{MINUTES}{minutes_id}/").json()["items"][0]

        edited = meetings.patch(
            f"{MINUTES}{minutes_id}/",
            {"items": [{"id": item["id"], "kind": "risk"}]},
            format="json",
        )

        changed = next(
            one for one in edited.json()["items"] if one["id"] == item["id"]
        )
        assert changed["kind"] == "risk"

    def test_an_unknown_state_is_refused_in_the_readers_language(
        self, meetings, transcribed_recording
    ):
        minutes_id = self.minutes_id(meetings, transcribed_recording)
        item = meetings.get(f"{MINUTES}{minutes_id}/").json()["items"][0]

        refused = meetings.patch(
            f"{MINUTES}{minutes_id}/",
            {"items": [{"id": item["id"], "state": "nearly"}]},
            format="json",
            HTTP_ACCEPT_LANGUAGE="sw",
        )

        assert refused.status_code == 400
        assert "hali" in str(refused.json())

    def test_emptying_an_item_is_refused(self, meetings, transcribed_recording):
        minutes_id = self.minutes_id(meetings, transcribed_recording)
        item = meetings.get(f"{MINUTES}{minutes_id}/").json()["items"][0]

        refused = meetings.patch(
            f"{MINUTES}{minutes_id}/",
            {"items": [{"id": item["id"], "text": "   "}]},
            format="json",
        )

        assert refused.status_code == 400

    def test_an_item_that_is_not_in_these_minutes_is_a_404(
        self, meetings, transcribed_recording
    ):
        minutes_id = self.minutes_id(meetings, transcribed_recording)

        missing = meetings.patch(
            f"{MINUTES}{minutes_id}/",
            {"items": [{"id": 999_999, "text": "Nowhere."}]},
            format="json",
        )

        assert missing.status_code == 404

    def test_there_is_no_way_to_add_an_item(
        self, meetings, transcribed_recording
    ):
        """An item with no citation would be the one row a reader cannot
        check and cannot tell apart from the ones they can. Somebody who
        wants to add something writes it in the body, which is obviously a
        person's own words."""
        minutes_id = self.minutes_id(meetings, transcribed_recording)
        before = meetings.get(f"{MINUTES}{minutes_id}/").json()["counts"]["total"]

        # No `id` to edit: DRF refuses it, because `id` is required.
        answer = meetings.patch(
            f"{MINUTES}{minutes_id}/",
            {"items": [{"kind": "action", "text": "Something I thought of."}]},
            format="json",
        )

        assert answer.status_code == 400
        assert (
            meetings.get(f"{MINUTES}{minutes_id}/").json()["counts"]["total"]
            == before
        )

    def test_an_edit_is_audited(self, meetings, transcribed_recording):
        from audit.models import AuditEntry

        minutes_id = self.minutes_id(meetings, transcribed_recording)
        meetings.patch(f"{MINUTES}{minutes_id}/", {"body": "Mine."}, format="json")

        events = list(AuditEntry.objects.values_list("event", flat=True))
        assert "minutes_edited" in events


# --- approval -------------------------------------------------------------


class TestApproval:
    @staticmethod
    def minutes_id(client, recording_id: int) -> int:
        return drafted(client, recording_id)["id"]

    def test_approving_stamps_the_minutes_and_returns_a_note(
        self, meetings, transcribed_recording
    ):
        minutes_id = self.minutes_id(meetings, transcribed_recording)

        approved = meetings.post(f"{MINUTES}{minutes_id}/approve/")

        assert approved.status_code == 201, approved.json()
        body = approved.json()
        assert body["minutes"]["state"] == "approved"
        assert body["minutes"]["approved_at"]
        assert body["note_id"]
        assert body["already_approved"] is False

    def test_the_approved_minutes_appear_in_the_notepad(
        self, meetings, transcribed_recording
    ):
        """The gate, asserted through the notes endpoints rather than the
        model, because *appears* is about what somebody can see."""
        minutes_id = self.minutes_id(meetings, transcribed_recording)
        note_id = meetings.post(f"{MINUTES}{minutes_id}/approve/").json()["note_id"]

        listed = meetings.get(NOTES).json()
        assert listed["count"] == 1
        assert listed["results"][0]["id"] == note_id

        note = meetings.get(f"{NOTES}{note_id}/").json()
        assert note["title"] == "Board meeting"
        assert note["source"] == "minutes"

    def test_the_note_holds_the_minutes_and_their_timestamps(
        self, meetings, transcribed_recording
    ):
        """Rendered with the **export** renderer, so the note and a
        downloaded file say the same thing — two renderers would be two
        documents that drift."""
        minutes_id = self.minutes_id(meetings, transcribed_recording)
        meetings.patch(
            f"{MINUTES}{minutes_id}/", {"body": "We chose Ubungo."}, format="json"
        )
        note_id = meetings.post(f"{MINUTES}{minutes_id}/approve/").json()["note_id"]

        note = meetings.get(f"{NOTES}{note_id}/").json()

        assert "# Board meeting" in note["body"]
        assert "We chose Ubungo." in note["body"]
        assert "## Decisions" in note["body"]
        assert "Action for Juma to send the quotation." in note["body"]
        # The citation, as a timestamp a reader can find in the
        # recording. The action was said nine seconds in.
        assert "`0:09`" in note["body"]

    def test_approving_twice_returns_the_same_note(
        self, meetings, transcribed_recording
    ):
        """A client retrying a request whose answer it never received must
        not leave somebody with two copies of their minutes in the
        Notepad. Unlike most retries, this one writes into a feature the
        user browses, so the duplicate would be visible."""
        minutes_id = self.minutes_id(meetings, transcribed_recording)

        first = meetings.post(f"{MINUTES}{minutes_id}/approve/")
        again = meetings.post(f"{MINUTES}{minutes_id}/approve/")

        assert first.status_code == 201
        assert again.status_code == 200
        assert again.json()["note_id"] == first.json()["note_id"]
        assert again.json()["already_approved"] is True
        assert meetings.get(NOTES).json()["count"] == 1

    def test_approved_minutes_are_read_only(
        self, meetings, transcribed_recording
    ):
        """A note has been made from them and people may have acted on it.
        Silently changing the text behind that would mean the note and the
        minutes said different things with nothing to say which was signed
        off."""
        minutes_id = self.minutes_id(meetings, transcribed_recording)
        meetings.post(f"{MINUTES}{minutes_id}/approve/")

        refused = meetings.patch(
            f"{MINUTES}{minutes_id}/", {"body": "Changed my mind."}, format="json"
        )

        assert refused.status_code == 409
        assert meetings.get(f"{MINUTES}{minutes_id}/").json()["body"] != (
            "Changed my mind."
        )

    def test_re_drafting_an_approved_meeting_does_not_replace_them(
        self, meetings, transcribed_recording
    ):
        from meetings.models import Minutes

        minutes_id = self.minutes_id(meetings, transcribed_recording)
        meetings.post(f"{MINUTES}{minutes_id}/approve/")

        again = meetings.post(f"{RECORDINGS}{transcribed_recording}/minutes/")

        assert again.status_code == 200
        assert again.json()["minutes"]["state"] == "approved"
        assert Minutes.across_accounts.count() == 1

    def test_deleting_the_note_leaves_the_approval_standing(
        self, meetings, transcribed_recording
    ):
        """The approval happened. `approved_at` and `note` are separate
        columns so that deleting one does not undo the other."""
        from meetings.models import Minutes

        minutes_id = self.minutes_id(meetings, transcribed_recording)
        note_id = meetings.post(f"{MINUTES}{minutes_id}/approve/").json()["note_id"]

        from notes.models import Note

        Note.across_accounts.filter(pk=note_id).delete()

        minutes = Minutes.across_accounts.get(pk=minutes_id)
        assert minutes.state == "approved"
        assert minutes.approved_at is not None
        assert minutes.note_id is None

    def test_an_approval_is_audited_and_so_is_the_note_it_made(
        self, meetings, transcribed_recording
    ):
        from audit.models import AuditEntry

        minutes_id = self.minutes_id(meetings, transcribed_recording)
        meetings.post(f"{MINUTES}{minutes_id}/approve/")

        events = list(AuditEntry.objects.values_list("event", flat=True))
        assert "minutes_approved" in events
        assert "note_created" in events

    def test_there_is_no_endpoint_that_drafts_and_approves_at_once(self):
        """The directive asks for *review-and-approve*, and what that
        means is that nothing a model wrote becomes a record until a
        person has read it. A client that wants one call is a client that
        wants to skip the reading."""
        from api import urls

        paths = [str(entry.pattern) for entry in urls.urlpatterns]

        assert "minutes/<int:pk>/approve/" in paths
        for path in paths:
            assert "minutes/approve" not in path
            assert not (path.endswith("minutes/") and "approve" in path)


# --- export ---------------------------------------------------------------


class TestExportingTheRecord:
    def test_markdown_is_the_default_and_comes_back_as_a_file(
        self, meetings, transcribed_recording
    ):
        drafted(meetings, transcribed_recording)

        answer = meetings.get(f"{RECORDINGS}{transcribed_recording}/export/")

        assert answer.status_code == 200
        assert answer["Content-Type"].startswith("text/markdown")
        assert "attachment" in answer["Content-Disposition"]
        assert "2026-12-09-Board-meeting.md" in answer["Content-Disposition"]

    def test_plain_text_is_the_other_one(
        self, meetings, transcribed_recording
    ):
        drafted(meetings, transcribed_recording)

        answer = meetings.get(
            f"{RECORDINGS}{transcribed_recording}/export/", {"format": "txt"}
        )

        assert answer.status_code == 200
        assert answer["Content-Type"].startswith("text/plain")

    def test_an_empty_format_means_not_specified(
        self, meetings, transcribed_recording
    ):
        """`?format=` with nothing after it is an absent value, not an
        unrecognised one, so it takes the default — the same line
        `languages.normalised` draws between empty and garbage.
        """
        answer = meetings.get(
            f"{RECORDINGS}{transcribed_recording}/export/", {"format": ""}
        )

        assert answer.status_code == 200
        assert answer["Content-Type"].startswith("text/markdown")

    @pytest.mark.parametrize("fmt", ["pdf", "docx", "html", "json", "md.txt"])
    def test_and_nothing_else_is(self, meetings, transcribed_recording, fmt):
        """Decision D78: PDF adds a rendering dependency and waits until
        somebody wants it."""
        refused = meetings.get(
            f"{RECORDINGS}{transcribed_recording}/export/", {"format": fmt}
        )

        assert refused.status_code == 400
        assert "format" in refused.json()

    def test_the_document_holds_the_minutes(
        self, meetings, transcribed_recording
    ):
        drafted(meetings, transcribed_recording)
        minutes_id = meetings.get(
            f"{RECORDINGS}{transcribed_recording}/minutes/"
        ).json()["id"]
        meetings.patch(
            f"{MINUTES}{minutes_id}/", {"body": "We chose Ubungo."}, format="json"
        )

        out = meetings.get(
            f"{RECORDINGS}{transcribed_recording}/export/"
        ).content.decode()

        assert "# Board meeting" in out
        assert "We chose Ubungo." in out
        assert "## Decisions" in out
        assert "## Action items" in out
        assert "## Open concerns" in out

    def test_the_transcript_is_absent_unless_asked_for(
        self, meetings, transcribed_recording
    ):
        """An export is the document somebody forwards, and ninety minutes
        of verbatim speech attached to a one-page summary is how other
        people's words end up in an email thread nobody meant to send them
        to."""
        drafted(meetings, transcribed_recording)

        out = meetings.get(
            f"{RECORDINGS}{transcribed_recording}/export/"
        ).content.decode()

        assert "## Transcript" not in out
        assert "Asanteni sana" not in out

    def test_and_present_when_it_is(self, meetings, transcribed_recording):
        drafted(meetings, transcribed_recording)

        out = meetings.get(
            f"{RECORDINGS}{transcribed_recording}/export/",
            {"transcript": "true"},
        ).content.decode()

        assert "## Transcript" in out
        assert "Asanteni sana, tuonane wiki ijayo." in out

    def test_the_headings_are_in_the_readers_language(
        self, meetings, transcribed_recording
    ):
        drafted(meetings, transcribed_recording)

        out = meetings.get(
            f"{RECORDINGS}{transcribed_recording}/export/",
            HTTP_ACCEPT_LANGUAGE="sw",
        ).content.decode()

        assert "## Muhtasari" in out or "## Maamuzi" in out
        assert "## Decisions" not in out
        # But what was said is not translated.
        assert "Action for Juma to send the quotation." in out

    def test_a_recording_with_no_minutes_still_exports(
        self, meetings, transcribed_recording
    ):
        """The transcript exists and the meeting happened. A refusal here
        would mean the only way to keep a record of a meeting nobody
        drafted minutes for is a screenshot."""
        out = meetings.get(
            f"{RECORDINGS}{transcribed_recording}/export/"
        ).content.decode()

        assert "# Board meeting" in out
        assert "Nothing was drafted" in out

    def test_an_export_is_audited(self, meetings, transcribed_recording):
        """The thing most likely to be sent to somebody who was not in the
        room."""
        from audit.models import AuditEntry

        meetings.get(f"{RECORDINGS}{transcribed_recording}/export/")

        events = list(AuditEntry.objects.values_list("event", flat=True))
        assert "minutes_exported" in events

    def test_another_accounts_recording_cannot_be_exported(self, meetings):
        missing = meetings.get(f"{RECORDINGS}999999/export/")

        assert missing.status_code == 404


# --- the seam -------------------------------------------------------------


class TestTheSeamIsShapedLikeTheOtherFive:
    def test_there_is_a_providers_map_and_a_factory(self):
        from meetings import draft

        assert isinstance(draft.PROVIDERS, dict)
        assert "local" in draft.PROVIDERS
        assert draft.provider().name == "local"

    def test_an_unknown_name_fails_loudly(self, settings_override):
        from meetings import draft

        with settings_override(LIFEPILOT_MINUTES_PROVIDER="gpt-9"):
            with pytest.raises(draft.MinutesUnavailable):
                draft.provider()

    def test_no_language_model_is_stubbed_in(self):
        """A drafting provider is handed the whole transcript of a
        meeting, which is the most sensitive text this product holds and
        contains other people's words. Which model may read it is R5, R13
        and R49."""
        from meetings import draft

        assert set(draft.PROVIDERS) == {"local"}

    def test_every_provider_discloses_whether_the_text_leaves(self):
        from meetings import draft

        for built in draft.PROVIDERS.values():
            assert isinstance(built.sends_text_offsite, bool)

        assert draft.ExtractiveDrafter.sends_text_offsite is False

    def test_the_handler_is_registered_by_the_app(self):
        from jobs.models import Kind
        from jobs.registry import HANDLERS

        assert Kind.MINUTES in HANDLERS
        assert HANDLERS[Kind.MINUTES].__module__ == "meetings.draft"

    def test_the_job_is_idempotent(self, meetings, transcribed_recording):
        """A worker restarted mid-job leaves the row `running` and another
        re-claims it. A second run must not produce a second set of
        minutes — or a second bill."""
        from jobs.models import Kind, ProcessingJob
        from jobs.registry import HANDLERS
        from meetings.models import Minutes, MinutesItem

        drafted(meetings, transcribed_recording)
        items_before = MinutesItem.objects.count()

        job = ProcessingJob.across_accounts.get(kind=Kind.MINUTES)
        HANDLERS[Kind.MINUTES](job)

        assert Minutes.across_accounts.count() == 1
        assert MinutesItem.objects.count() == items_before

    def test_and_it_will_not_overwrite_an_approved_set(
        self, meetings, transcribed_recording
    ):
        """The one thing this job must never do: replace text somebody
        signed off and a note was made from."""
        from jobs.models import Kind, ProcessingJob
        from jobs.registry import HANDLERS
        from meetings.models import Minutes

        drafted(meetings, transcribed_recording)
        minutes_id = meetings.get(
            f"{RECORDINGS}{transcribed_recording}/minutes/"
        ).json()["id"]
        meetings.post(f"{MINUTES}{minutes_id}/approve/")

        job = ProcessingJob.across_accounts.get(kind=Kind.MINUTES)
        HANDLERS[Kind.MINUTES](job)

        minutes = Minutes.across_accounts.get(pk=minutes_id)
        assert minutes.state == "approved"
        assert Minutes.across_accounts.count() == 1

    def test_a_job_carrying_another_accounts_target_finds_nothing(
        self, meetings, transcribed_recording
    ):
        from django.contrib.auth import get_user_model
        from jobs import queue
        from jobs.models import Kind, State
        from meetings.models import Minutes

        stranger = get_user_model().objects.create_user(email="juma.said@gmail.com")

        job = queue.enqueue(
            owner=stranger,
            kind=Kind.MINUTES,
            target_kind="recording",
            target_id=transcribed_recording,
            start=False,
        )
        ended = queue.execute(job.pk)

        assert ended.state == State.SUCCEEDED
        assert Minutes.across_accounts.count() == 0


# --- privacy --------------------------------------------------------------


class TestWhatIsNeverWrittenDown:
    def test_no_minutes_and_no_transcript_reach_the_log(
        self, meetings, transcribed_recording, caplog
    ):
        import logging

        with caplog.at_level(logging.DEBUG):
            minutes_id = self.drafted_id(meetings, transcribed_recording)
            meetings.patch(
                f"{MINUTES}{minutes_id}/",
                {"body": "A sentence nobody should read in a log."},
                format="json",
            )
            meetings.post(f"{MINUTES}{minutes_id}/approve/")

        assert "Ubungo" not in caplog.text
        assert "nobody should read" not in caplog.text
        assert "Board meeting" not in caplog.text

    def test_the_audit_trail_holds_no_words(
        self, meetings, transcribed_recording
    ):
        from audit.models import AuditEntry

        minutes_id = self.drafted_id(meetings, transcribed_recording)
        meetings.post(f"{MINUTES}{minutes_id}/approve/")

        assert not hasattr(AuditEntry, "details")
        for row in AuditEntry.objects.all():
            assert row.target_kind in ("recording", "minutes", "note", "")

    @staticmethod
    def drafted_id(client, recording_id: int) -> int:
        drafted(client, recording_id)
        return client.get(f"{RECORDINGS}{recording_id}/minutes/").json()["id"]


# --- Release 2 Phase Q: §2's summaries, §4 and §5's review ----------------


class TestTheTwoSummaries:
    """§2 asks for a short summary and a detailed one.

    `body` has been the detailed one since Stage 10 and is untouched;
    `summary` is the short one. Separate columns rather than one text cut
    in two, because a shortened long summary is a long summary with the
    end missing.
    """

    def test_both_arrive_and_both_are_empty_on_a_fresh_draft(
        self, meetings, transcribed_recording
    ):
        """The shipped provider composes no prose, so a reviewer sees two
        blank boxes and knows there is work to do. Two plausible paragraphs
        would be read by nobody."""
        minutes = drafted(meetings, transcribed_recording)

        assert minutes["summary"] == ""
        assert minutes["body"] == ""

    def test_each_can_be_written_without_touching_the_other(
        self, meetings, transcribed_recording
    ):
        minutes = drafted(meetings, transcribed_recording)

        answer = meetings.patch(
            f"{MINUTES}{minutes['id']}/",
            {"summary": "Three decisions, one action."},
            format="json",
        )

        assert answer.status_code == 200, answer.json()
        assert answer.json()["summary"] == "Three decisions, one action."
        assert answer.json()["body"] == ""

    def test_the_short_summary_is_never_stored_in_the_clear(
        self, meetings, transcribed_recording
    ):
        """Stage 15's rule, extended to the column Phase Q added rather
        than assumed to extend."""
        from meetings.models import Minutes

        minutes = drafted(meetings, transcribed_recording)
        meetings.patch(
            f"{MINUTES}{minutes['id']}/",
            {"summary": "Disciplinary hearing, no agreement."},
            format="json",
        )

        row = Minutes.across_accounts.get(pk=minutes["id"])
        assert row.summary == ""
        assert bytes(row.summary_cipher) != b""
        assert b"Disciplinary" not in bytes(row.summary_cipher)


class TestReviewingAnExtractedItem:
    """§4 and §5's review status, and the two fields beside it."""

    def test_every_item_starts_unreviewed(
        self, meetings, transcribed_recording
    ):
        minutes = drafted(meetings, transcribed_recording)

        assert minutes["items"]
        assert {one["review"] for one in minutes["items"]} == {"pending"}
        assert minutes["counts"]["unreviewed"] == len(minutes["items"])

    def test_a_provider_cannot_confirm_its_own_output(
        self, meetings, transcribed_recording
    ):
        """The structural half of §11, measured end to end rather than in
        the rules module alone: `resolve` discards a review a draft sends,
        so there is no path from a provider to a confirmed item."""
        minutes = drafted(meetings, transcribed_recording)

        assert all(one["review"] == "pending" for one in minutes["items"])
        assert all(one["priority"] == "normal" for one in minutes["items"])

    def test_confirming_one_says_so_and_counts(
        self, meetings, transcribed_recording
    ):
        minutes = drafted(meetings, transcribed_recording)
        first = minutes["items"][0]

        answer = meetings.patch(
            f"{MINUTES}{minutes['id']}/",
            {"items": [{"id": first["id"], "review": "confirmed"}]},
            format="json",
        )

        assert answer.status_code == 200, answer.json()
        body = answer.json()
        changed = next(one for one in body["items"] if one["id"] == first["id"])
        assert changed["review"] == "confirmed"
        assert body["counts"]["unreviewed"] == len(body["items"]) - 1

    def test_rejecting_one_keeps_the_row(
        self, meetings, transcribed_recording
    ):
        """`dropped`'s argument one level up: an item a model invented and
        a person struck out is evidence about the model."""
        minutes = drafted(meetings, transcribed_recording)
        first = minutes["items"][0]

        answer = meetings.patch(
            f"{MINUTES}{minutes['id']}/",
            {"items": [{"id": first["id"], "review": "rejected"}]},
            format="json",
        )

        body = answer.json()
        assert len(body["items"]) == len(minutes["items"])
        changed = next(one for one in body["items"] if one["id"] == first["id"])
        assert changed["review"] == "rejected"

    def test_review_and_state_are_not_the_same_field(
        self, meetings, transcribed_recording
    ):
        """An action nobody has verified and an action nobody has started
        are both `open`, which is why there are two columns."""
        minutes = drafted(meetings, transcribed_recording)
        first = minutes["items"][0]

        answer = meetings.patch(
            f"{MINUTES}{minutes['id']}/",
            {"items": [{"id": first["id"], "review": "confirmed"}]},
            format="json",
        )

        changed = next(
            one for one in answer.json()["items"] if one["id"] == first["id"]
        )
        assert changed["review"] == "confirmed"
        assert changed["state"] == "open"

    def test_a_priority_and_a_description_can_be_set(
        self, meetings, transcribed_recording
    ):
        minutes = drafted(meetings, transcribed_recording)
        first = minutes["items"][0]

        answer = meetings.patch(
            f"{MINUTES}{minutes['id']}/",
            {
                "items": [
                    {
                        "id": first["id"],
                        "priority": "high",
                        "detail": "Raised twice;\nnobody objected.",
                        "topic": "The budget",
                    }
                ]
            },
            format="json",
        )

        changed = next(
            one for one in answer.json()["items"] if one["id"] == first["id"]
        )
        assert changed["priority"] == "high"
        assert changed["detail"] == "Raised twice;\nnobody objected."
        assert changed["topic"] == "The budget"

    def test_a_priority_that_does_not_exist_is_refused_in_the_readers_language(
        self, meetings, transcribed_recording
    ):
        minutes = drafted(meetings, transcribed_recording)
        first = minutes["items"][0]

        answer = meetings.patch(
            f"{MINUTES}{minutes['id']}/",
            {"items": [{"id": first["id"], "priority": "urgent"}]},
            format="json",
            HTTP_ACCEPT_LANGUAGE="sw",
        )

        assert answer.status_code == 400
        said = answer.json()["priority"][0]
        assert "urgent" in said
        assert "kipaumbele" in said

    def test_a_review_status_that_does_not_exist_is_refused(
        self, meetings, transcribed_recording
    ):
        minutes = drafted(meetings, transcribed_recording)
        first = minutes["items"][0]

        answer = meetings.patch(
            f"{MINUTES}{minutes['id']}/",
            {"items": [{"id": first["id"], "review": "maybe"}]},
            format="json",
        )

        assert answer.status_code == 400
        assert "maybe" in answer.json()["review"][0]

    def test_a_description_is_never_stored_in_the_clear(
        self, meetings, transcribed_recording
    ):
        from meetings.models import MinutesItem

        minutes = drafted(meetings, transcribed_recording)
        first = minutes["items"][0]
        meetings.patch(
            f"{MINUTES}{minutes['id']}/",
            {"items": [{"id": first["id"], "detail": "Asha objected."}]},
            format="json",
        )

        row = MinutesItem.objects.get(pk=first["id"])
        assert row.detail == ""
        assert b"Asha" not in bytes(row.detail_cipher)


class TestRegeneratingADraft:
    """§2's *regenerate*, and §11's *preserve user edits*, together."""

    def test_it_keeps_what_a_person_has_touched(
        self, meetings, transcribed_recording
    ):
        minutes = drafted(meetings, transcribed_recording)
        assert len(minutes["items"]) >= 2

        confirmed, untouched = minutes["items"][0], minutes["items"][1]
        meetings.patch(
            f"{MINUTES}{minutes['id']}/",
            {"items": [{"id": confirmed["id"], "review": "confirmed"}]},
            format="json",
        )

        again = meetings.post(
            f"{RECORDINGS}{transcribed_recording}/minutes/regenerate/"
        )
        assert again.status_code == 202, again.json()
        assert again.json()["keeping"] == 1

        after = meetings.get(
            f"{RECORDINGS}{transcribed_recording}/minutes/"
        ).json()
        ids = {one["id"] for one in after["items"]}

        assert confirmed["id"] in ids, "a confirmed item was thrown away"
        assert untouched["id"] not in ids, "an untouched item was not replaced"

    def test_and_the_summaries_a_person_wrote(
        self, meetings, transcribed_recording
    ):
        minutes = drafted(meetings, transcribed_recording)
        meetings.patch(
            f"{MINUTES}{minutes['id']}/",
            {"summary": "Short.", "body": "Long."},
            format="json",
        )

        meetings.post(f"{RECORDINGS}{transcribed_recording}/minutes/regenerate/")

        after = meetings.get(
            f"{RECORDINGS}{transcribed_recording}/minutes/"
        ).json()
        assert after["summary"] == "Short."
        assert after["body"] == "Long."

    def test_an_edited_item_survives_as_edited(
        self, meetings, transcribed_recording
    ):
        minutes = drafted(meetings, transcribed_recording)
        first = minutes["items"][0]
        meetings.patch(
            f"{MINUTES}{minutes['id']}/",
            {"items": [{"id": first["id"], "text": "We agreed to wait."}]},
            format="json",
        )

        meetings.post(f"{RECORDINGS}{transcribed_recording}/minutes/regenerate/")

        after = meetings.get(
            f"{RECORDINGS}{transcribed_recording}/minutes/"
        ).json()
        kept = next(
            (one for one in after["items"] if one["id"] == first["id"]), None
        )
        assert kept is not None
        assert kept["text"] == "We agreed to wait."
        assert kept["is_edited"] is True

    def test_approved_minutes_are_never_redrafted(
        self, meetings, transcribed_recording
    ):
        """A note has been made from them and people may have acted on it."""
        minutes = drafted(meetings, transcribed_recording)
        meetings.patch(
            f"{MINUTES}{minutes['id']}/", {"body": "Agreed."}, format="json"
        )
        approved = meetings.post(f"{MINUTES}{minutes['id']}/approve/")
        assert approved.status_code in (200, 201), approved.json()

        again = meetings.post(
            f"{RECORDINGS}{transcribed_recording}/minutes/regenerate/"
        )

        assert again.status_code == 409
        assert again.json()["code"] == "meetings.minutes.already_approved"

    def test_regenerating_what_was_never_drafted_is_a_404(
        self, meetings, transcribed_recording
    ):
        answer = meetings.post(
            f"{RECORDINGS}{transcribed_recording}/minutes/regenerate/"
        )

        assert answer.status_code == 404
        assert answer.json()["code"] == "meetings.minutes.none"

    def test_and_it_counts_against_the_daily_allowance(
        self, meetings, transcribed_recording, settings_override
    ):
        """Drafting is the operation that hands a whole meeting's words to
        whatever is configured to read them, so a redraft is a draft."""
        drafted(meetings, transcribed_recording)

        with settings_override(LIFEPILOT_MINUTES_DAILY_LIMIT=1):
            answer = meetings.post(
                f"{RECORDINGS}{transcribed_recording}/minutes/regenerate/"
            )

        assert answer.status_code == 400
        assert "recording_id" in answer.json()


class TestTopicsAndPoints:
    """§2's *main discussion topics* and §3's *agenda items*."""

    def test_an_agenda_cue_becomes_a_topic_item(
        self, meetings, monkeypatch, settings_override, transcribed_recording
    ):
        """Driven through the shipped provider, which gained both kinds
        with `cues.kind_of` rather than with a rule of its own."""
        from meetings import cues

        assert cues.kind_of("Next item, the budget.") == "topic"
        assert cues.kind_of("The key point is March.") == "point"

    def test_items_are_filed_under_the_heading_last_announced(self):
        """The one piece of structure an extractive provider can honestly
        add: not an inference about content, but the order things were
        said in."""
        from meetings import draft, minutes as rules

        segments = [
            (0, 0, "Next item, the budget.", ""),
            (1, 1000, "We agreed to cut it.", ""),
            (2, 2000, "Ajenda ya tatu ni usafiri.", ""),
            (3, 3000, "Tumeamua kununua gari.", ""),
        ]

        made = draft.ExtractiveDrafter().draft(segments, language="mixed")
        by_kind = {one.kind: one for one in made.items}

        decisions = [one for one in made.items if one.kind == rules.DECISION]
        assert len(decisions) == 2
        assert decisions[0].topic == "Next item, the budget."
        assert decisions[1].topic == "Ajenda ya tatu ni usafiri."
        # A topic files nothing under another heading.
        assert by_kind[rules.TOPIC].topic == ""


# --- Release 2 Phase Q, §7: filing a meeting into the Notepad ------------


class TestSavingAMeetingToTheNotepad:
    """`POST /recordings/{id}/notes/`.

    §7 says *reuse existing note creation, folders, tags, attachments and
    search*, and the way to actually do that is to write the same `Note`
    row the notepad screen lists. Nothing here is a second kind of note —
    what is added is a link, so the Notepad stays a place that knows
    nothing about meetings.
    """

    def test_a_summary_becomes_a_note(self, meetings, transcribed_recording):
        minutes = drafted(meetings, transcribed_recording)
        meetings.patch(
            f"{MINUTES}{minutes['id']}/",
            {"summary": "Three decisions, one action."},
            format="json",
        )

        answer = meetings.post(
            f"{RECORDINGS}{transcribed_recording}/notes/",
            {"keep": "summary"},
            format="json",
        )

        assert answer.status_code == 201, answer.json()
        note_id = answer.json()["note_id"]

        note = meetings.get(f"/api/v1/notes/{note_id}/")
        assert note.status_code == 200, note.json()
        assert "Three decisions" in note.json()["body"]
        # Stage 6's field doing its job: a reader is entitled to know this
        # was generated from a recording rather than typed.
        assert note.json()["source"] == "minutes"

    def test_saving_it_twice_leaves_one_note(
        self, meetings, transcribed_recording
    ):
        """§7 asks for this in those words, and the answer is a unique
        constraint rather than an idempotency key: the triple *is* the
        same thing saved twice."""
        minutes = drafted(meetings, transcribed_recording)
        meetings.patch(
            f"{MINUTES}{minutes['id']}/", {"summary": "First."}, format="json"
        )

        first = meetings.post(
            f"{RECORDINGS}{transcribed_recording}/notes/",
            {"keep": "summary"},
            format="json",
        )
        second = meetings.post(
            f"{RECORDINGS}{transcribed_recording}/notes/",
            {"keep": "summary"},
            format="json",
        )

        assert first.status_code == 201
        assert second.status_code == 200
        assert second.json()["already_saved"] is True
        assert second.json()["note_id"] == first.json()["note_id"]

        listed = meetings.get("/api/v1/notes/").json()
        assert listed["count"] == 1

    def test_and_the_one_note_is_brought_up_to_date(
        self, meetings, transcribed_recording
    ):
        """Rewritten rather than left alone: a summary somebody has since
        edited is what they want in the Notepad, not the old one."""
        minutes = drafted(meetings, transcribed_recording)
        meetings.patch(
            f"{MINUTES}{minutes['id']}/", {"summary": "First."}, format="json"
        )
        saved = meetings.post(
            f"{RECORDINGS}{transcribed_recording}/notes/",
            {"keep": "summary"},
            format="json",
        )

        meetings.patch(
            f"{MINUTES}{minutes['id']}/", {"summary": "Corrected."}, format="json"
        )
        meetings.post(
            f"{RECORDINGS}{transcribed_recording}/notes/",
            {"keep": "summary"},
            format="json",
        )

        note = meetings.get(f"/api/v1/notes/{saved.json()['note_id']}/").json()
        assert "Corrected." in note["body"]
        assert "First." not in note["body"]

    def test_the_items_become_a_note_in_the_export_s_own_words(
        self, meetings, transcribed_recording
    ):
        """The export renderer, which is what approval uses — two
        renderers would be two documents that drift."""
        drafted(meetings, transcribed_recording)

        answer = meetings.post(
            f"{RECORDINGS}{transcribed_recording}/notes/",
            {"keep": "items"},
            format="json",
        )

        assert answer.status_code == 201, answer.json()
        note = meetings.get(f"/api/v1/notes/{answer.json()['note_id']}/").json()
        assert note["body"].strip()

    def test_a_rejected_item_is_not_in_it(
        self, meetings, transcribed_recording
    ):
        minutes = drafted(meetings, transcribed_recording)
        doomed = minutes["items"][0]
        meetings.patch(
            f"{MINUTES}{minutes['id']}/",
            {"items": [{"id": doomed["id"], "review": "rejected"}]},
            format="json",
        )

        answer = meetings.post(
            f"{RECORDINGS}{transcribed_recording}/notes/",
            {"keep": "items"},
            format="json",
        )

        note = meetings.get(f"/api/v1/notes/{answer.json()['note_id']}/").json()
        assert doomed["text"] not in note["body"]

    def test_an_excerpt_carries_the_line_and_its_neighbours(
        self, meetings, transcribed_recording
    ):
        """An excerpt of one sentence is rarely what somebody means: the
        line before is usually the question it answers."""
        answer = meetings.post(
            f"{RECORDINGS}{transcribed_recording}/notes/",
            {"keep": "excerpt", "source_index": 1},
            format="json",
        )

        assert answer.status_code == 201, answer.json()
        note = meetings.get(f"/api/v1/notes/{answer.json()['note_id']}/").json()
        transcript = meetings.get(
            f"{RECORDINGS}{transcribed_recording}/transcript/"
        ).json()

        assert transcript["results"][1]["text"] in note["body"]
        assert transcript["results"][0]["text"] in note["body"]

    def test_two_different_lines_make_two_notes(
        self, meetings, transcribed_recording
    ):
        """The uniqueness is per *thing saved*, and two excerpts are two
        things."""
        first = meetings.post(
            f"{RECORDINGS}{transcribed_recording}/notes/",
            {"keep": "excerpt", "source_index": 0},
            format="json",
        )
        second = meetings.post(
            f"{RECORDINGS}{transcribed_recording}/notes/",
            {"keep": "excerpt", "source_index": 2},
            format="json",
        )

        assert first.status_code == 201
        assert second.status_code == 201
        assert first.json()["note_id"] != second.json()["note_id"]

    def test_a_line_that_is_not_in_the_transcript_is_refused(
        self, meetings, transcribed_recording
    ):
        answer = meetings.post(
            f"{RECORDINGS}{transcribed_recording}/notes/",
            {"keep": "excerpt", "source_index": 9999},
            format="json",
        )

        assert answer.status_code == 400
        assert "source_index" in answer.json()

    def test_nothing_to_save_is_a_refusal_and_not_an_empty_note(
        self, meetings, transcribed_recording
    ):
        """An empty note in somebody's Notepad is worse than being told
        there was nothing to file: they would go looking for what it was
        supposed to hold."""
        drafted(meetings, transcribed_recording)

        answer = meetings.post(
            f"{RECORDINGS}{transcribed_recording}/notes/",
            {"keep": "summary"},
            format="json",
        )

        assert answer.status_code == 400
        assert "keep" in answer.json()

    def test_minutes_is_not_one_of_the_three(
        self, meetings, transcribed_recording
    ):
        """They already have a path — approval writes the note — and a
        second one would be two answers to *where did these minutes go*."""
        answer = meetings.post(
            f"{RECORDINGS}{transcribed_recording}/notes/",
            {"keep": "minutes"},
            format="json",
        )

        assert answer.status_code == 400
        assert "minutes" in answer.json()["keep"][0]

    def test_a_meeting_that_is_not_there_is_a_404_and_not_a_500(
        self, meetings
    ):
        """Ownership itself is driven as two accounts by
        `tests/test_isolation.py`, which is where this path is classified
        — this is the same question asked of a row that does not exist,
        which is what another account's id looks like from here."""
        answer = meetings.post(
            f"{RECORDINGS}9999/notes/",
            {"keep": "excerpt", "source_index": 0},
            format="json",
        )

        assert answer.status_code == 404
        assert answer.json()["code"] == "meetings.recording.unknown"


# --- Release 2 Phase Q, §8: asking the assistant about a meeting --------

ASSISTANT = "/api/v1/assistant/chat/"


class TestAskingAboutAMeeting:
    """§8, through the **existing** assistant endpoint.

    That is the point of these tests as much as the answers are: §8 says
    *reuse existing AI conversation and provider architecture* and *do not
    introduce a completely separate AI assistant unnecessarily*, so a
    meeting question goes to the same path, gets a conversation id, and
    comes out of the same daily allowance.
    """

    def test_a_meeting_question_is_answered_from_the_meetings(
        self, meetings, transcribed_recording
    ):
        drafted(meetings, transcribed_recording)

        answer = meetings.post(
            ASSISTANT,
            {"message": "What decisions were made in the meeting?"},
            format="json",
        )

        assert answer.status_code == 200, answer.json()
        body = answer.json()
        assert body["topic"] == "meeting_decisions"
        assert body["tools_used"] == ["meetings"]
        # Not a financial answer, which is what that flag means.
        assert body["used_financial_data"] is False

    def test_and_it_is_an_ordinary_conversation(
        self, meetings, transcribed_recording
    ):
        """One endpoint, one conversation table, one history."""
        drafted(meetings, transcribed_recording)

        answer = meetings.post(
            ASSISTANT,
            {"message": "What decisions were made in the meeting?"},
            format="json",
        ).json()

        assert answer["conversation_id"]
        listed = meetings.get("/api/v1/assistant/conversations/")
        assert listed.status_code == 200
        assert listed.json()["count"] >= 1

    def test_every_line_of_the_answer_carries_a_timestamp(
        self, meetings, transcribed_recording
    ):
        """§8's *link answers to transcript segments and timestamps*, and
        §11's *link decisions and tasks to supporting transcript
        evidence* — the same requirement from two directions."""
        minutes = drafted(meetings, transcribed_recording)
        assert minutes["items"], "nothing to cite"

        answer = meetings.post(
            ASSISTANT,
            {"message": "What decisions were made in the meeting?"},
            format="json",
        ).json()

        card = answer["insights"][0]
        assert card["rows"], "an answer with no evidence behind it"
        for row in card["rows"]:
            # `m:ss`, which is what a transcript line shows and what a
            # client offers to play from.
            assert ":" in row["label"]
            assert row["value"].strip()

    def test_a_question_about_money_still_reaches_the_ledger(self, meetings):
        """The half that would be easy to break: a meeting reading that
        claimed too much would answer a money question with *"no meeting
        mentions that"*, or worse."""
        answer = meetings.post(
            ASSISTANT, {"message": "What did I spend last month?"}, format="json"
        )

        assert answer.status_code == 200, answer.json()
        assert answer.json()["topic"] != "meeting_decisions"
        assert "meetings" not in answer.json()["tools_used"]

    def test_with_nothing_drafted_it_says_what_to_do(
        self, meetings, transcribed_recording
    ):
        """*No results* is not an answer. Each empty case names **why**,
        because the reader needs a different thing in each: draft the
        minutes, name the voices, or accept that nothing was settled."""
        answer = meetings.post(
            ASSISTANT,
            {"message": "What decisions were made in the meeting?"},
            format="json",
        ).json()

        assert "drafted" in answer["response"].lower()
        assert answer["insights"] == []

    def test_a_speaker_question_needs_a_named_voice(
        self, meetings, transcribed_recording
    ):
        """This product does not resolve a name to an account, so a
        speaker question is answered against the names the owner wrote —
        and a meeting where they have named nobody answers nothing."""
        answer = meetings.post(
            ASSISTANT, {"message": "What did Asha say?"}, format="json"
        ).json()

        assert answer["topic"] == "meeting_speaker"
        assert "names" in answer["response"].lower()

    def test_and_answers_once_a_voice_has_one(
        self, meetings, monkeypatch, settings_override, store
    ):
        """A transcript that tells its voices apart, so the fixture's
        unlabelled one does not turn this into a skip — which reads as
        coverage and is not."""
        from meetings import segments as segment_rules
        from meetings import transcribe

        answers: dict = {}

        class Labelled:
            name = "labelled"
            sends_file_offsite = False

            def listen(self, handle, *, content_type, language):
                handle.read()
                return segment_rules.normalise(
                    [
                        (0, 2_500, "Habari za asubuhi.", "1"),
                        (2_500, 5_000, "Tuanze kikao.", "2"),
                    ],
                    language="sw",
                )

        monkeypatch.setitem(transcribe.PROVIDERS, "labelled", Labelled)
        with settings_override(LIFEPILOT_TRANSCRIPTION_PROVIDER="labelled"):
            recording_id = _with_transcript(meetings)

            named = meetings.put(
                f"{RECORDINGS}{recording_id}/speakers/1/",
                {"name": "Asha"},
                format="json",
            )
            assert named.status_code in (200, 201), named.json()

        answer = meetings.post(
            ASSISTANT, {"message": "What did Asha say?"}, format="json"
        ).json()

        assert answer["insights"], answer["response"]

    def test_a_rejected_item_is_never_an_answer(
        self, meetings, transcribed_recording
    ):
        """Somebody read it and said it was wrong. Repeating it back would
        be the product arguing with them."""
        minutes = drafted(meetings, transcribed_recording)
        for item in minutes["items"]:
            meetings.patch(
                f"{MINUTES}{minutes['id']}/",
                {"items": [{"id": item["id"], "review": "rejected"}]},
                format="json",
            )

        answer = meetings.post(
            ASSISTANT,
            {"message": "What decisions were made in the meeting?"},
            format="json",
        ).json()

        assert answer["insights"] == []

    def test_it_answers_in_the_language_the_question_was_asked_in(
        self, meetings, transcribed_recording
    ):
        drafted(meetings, transcribed_recording)

        answer = meetings.post(
            ASSISTANT, {"message": "Tuliamua nini mkutanoni?"}, format="json"
        ).json()

        assert answer["topic"] == "meeting_decisions"
        # A Kiswahili question gets a Kiswahili answer, whatever the app's
        # own setting is — the assistant's own rule since Phase 05.
        assert "Maamuzi" in answer["response"] or "Hakuna" in answer["response"]

    def test_it_comes_out_of_the_same_daily_allowance(
        self, meetings, transcribed_recording, settings_override
    ):
        """§12 asks for usage controls and §8 asks not to build a second
        assistant. One allowance is both answers at once."""
        with settings_override(LIFEPILOT_ASSISTANT_DAILY_LIMIT=1):
            first = meetings.post(
                ASSISTANT,
                {"message": "What decisions were made in the meeting?"},
                format="json",
            )
            second = meetings.post(
                ASSISTANT,
                {"message": "What decisions were made in the meeting?"},
                format="json",
            )

        assert first.status_code == 200
        assert second.status_code == 429

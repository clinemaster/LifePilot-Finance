"""What state a meeting is in, as a table of every combination there is.

Release 2 Phase M, §4. `meetings/status.py` imports no Django, no
database and no clock, so this is a table in the way `wallet/expiry.py`'s
tests are — and it is an **exhaustive** one rather than a selection,
because the whole argument for deriving a status instead of storing it is
that the derivation is small enough to check completely.

432 combinations, which is every value of the three state columns crossed
with the three booleans. The named cases below are the ones a person
should be able to read; the exhaustive tests are what make them safe.
"""

from __future__ import annotations

import itertools
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "backend"))

from meetings import status  # noqa: E402


#: Release 2 Phase O added `none`, so the cross below is 576 rather than
#: 432. It is listed here rather than read from the model because this
#: module imports no Django — the gate below holds the two in step.
UPLOAD_STATES = ("none", "ticketed", "stored", "orphaned")
TRANSCRIPTION_STATES = ("none", "queued", "running", "done", "failed", "unsupported")


def ask(
    capture="captured",
    upload="stored",
    transcription="none",
    audio=True,
    archived=False,
    deleted=False,
):
    return status.of(
        capture_state=capture,
        upload_state=upload,
        transcription_state=transcription,
        has_audio=audio,
        is_archived=archived,
        is_deleted=deleted,
    )


# --- the cases a person should be able to read ----------------------------


class TestTheSevenTheDirectiveAsksFor:
    """§4 names draft, recording, uploading, processing, completed, failed
    and archived. Every one of them, and the eighth this product already
    had."""

    def test_a_registered_meeting_with_nothing_captured_is_a_draft(self):
        assert ask(capture="draft", upload="ticketed", audio=False) == "draft"

    def test_a_meeting_somebody_is_talking_into_is_recording(self):
        assert ask(capture="recording", upload="ticketed", audio=False) == "recording"

    def test_capture_finished_and_bytes_promised_is_uploading(self):
        assert ask(capture="captured", upload="ticketed", audio=True) == "uploading"

    def test_only_a_real_ticket_is_uploading(self):
        """Release 2 Phase O, and this assertion was **reversed**.

        It read *capture finished with no ticket yet is also uploading*,
        on the argument that the gap between stopping a recorder and
        asking for somewhere to put the bytes is real. It is — and it
        lasts a fraction of a second.

        What the old clause also caught was a **live meeting that
        finished with no audio**, which is a permanent state: the owner's
        stream is kept only if it fits, and keeping it is optional. Such
        a recording was told it was uploading for ever, beside a complete
        transcript. Found by running the app.

        So `uploading` now means exactly one thing — a ticket was issued
        and the bytes have not arrived — and the fraction of a second
        reads `completed` instead. A transient wrong answer that corrects
        itself beats a permanent one that does not.
        """
        assert ask(capture="captured", upload="ticketed", audio=False) == "uploading"
        assert ask(capture="captured", upload="none", audio=False) == "completed"

    def test_something_listening_is_processing(self):
        assert ask(transcription="queued") == "processing"
        assert ask(transcription="running") == "processing"

    def test_a_transcription_that_failed_is_failed(self):
        assert ask(transcription="failed") == "failed"

    def test_a_live_meeting_that_kept_no_audio_is_done(self):
        """The defect this phase existed to fix, as a case.

        A finished live meeting: capture over, nothing uploaded, a
        transcript stored. It is **completed**, and saying anything else
        to its owner is telling them their meeting is still doing
        something.
        """
        assert (
            ask(
                capture="captured",
                upload="none",
                transcription="done",
                audio=False,
            )
            == "completed"
        )

    def test_bytes_that_never_arrived_are_failed(self):
        assert ask(upload="orphaned") == "failed"

    def test_everything_done_is_completed(self):
        assert ask(transcription="done") == "completed"

    def test_nothing_asked_for_is_also_completed(self):
        """`transcription_state = none` is the **ordinary** state of a
        recording nobody has asked to transcribe, not a gap waiting to be
        filled — `TranscriptionState` says so, and a meeting that was
        recorded and stored is finished whether or not anybody has
        transcribed it."""
        assert ask(transcription="none") == "completed"

    def test_filed_away_is_archived(self):
        assert ask(transcription="done", archived=True) == "archived"

    def test_in_the_bin_is_deleted(self):
        assert ask(transcription="done", deleted=True) == "deleted"


class TestTheOrderOfTheClauses:
    """Worst news first, and each of these is a pair that could disagree."""

    def test_deleted_beats_archived(self):
        assert ask(archived=True, deleted=True) == "deleted"

    def test_deleted_beats_a_meeting_being_recorded(self):
        """A row in the bin is in the bin even if a client is still
        telling us it is streaming into it."""
        assert ask(capture="recording", deleted=True) == "deleted"

    def test_archived_beats_a_failed_upload(self):
        """Somebody filing a meeting away has made a decision about it,
        and showing them `failed` instead would be overruling it."""
        assert ask(upload="orphaned", archived=True) == "archived"

    def test_recording_beats_an_unarrived_upload(self):
        """Bytes cannot have arrived for a meeting that is still being
        recorded — `ticketed` there is the ordinary case, not a problem."""
        assert ask(capture="recording", upload="ticketed", audio=False) == "recording"

    def test_a_failed_upload_beats_a_transcription_that_succeeded(self):
        """A transcript can exist from an earlier attempt. The audio not
        being there is the more important fact about the row."""
        assert ask(upload="orphaned", transcription="done") == "failed"


class TestTheTwoDistinctionsThatAreEasyToGetWrong:
    def test_nothing_to_transcribe_is_not_a_failure(self):
        """Ninety minutes of a microphone in a bag is a **complete**
        meeting that holds no speech.

        Telling somebody their recording failed when the file is exactly
        what they recorded is a lie about their own audio, and
        `TranscriptionState.UNSUPPORTED` exists to draw this distinction
        — retrying will not help, and nothing went wrong.
        """
        assert ask(transcription="unsupported") == "completed"
        assert ask(transcription="failed") == "failed"

    def test_a_draft_and_a_meeting_being_recorded_look_identical_to_a_server(self):
        """Which is why `capture_state` is a column.

        Both have consent, no bytes and no ticket. Nothing on this server
        can tell them apart, and the difference matters to a list: one is
        a draft to resume and the other is live.
        """
        shared = {"upload": "ticketed", "audio": False, "transcription": "none"}

        assert ask(capture="draft", **shared) == "draft"
        assert ask(capture="recording", **shared) == "recording"


# --- the exhaustive half --------------------------------------------------


def every_combination():
    return itertools.product(
        status.CAPTURE_STATES,
        UPLOAD_STATES,
        TRANSCRIPTION_STATES,
        (True, False),
        (False, True),
        (False, True),
    )


def test_every_combination_answers_one_of_the_known_statuses():
    """432 of them, and not one falls through to something unnamed.

    The failure this catches is a state added to either enum later with
    no clause for it — which would otherwise surface as a client rendering
    a status it has no word for, on somebody's list.
    """
    for capture, upload, transcription, audio, archived, deleted in every_combination():
        answered = status.of(
            capture_state=capture,
            upload_state=upload,
            transcription_state=transcription,
            has_audio=audio,
            is_archived=archived,
            is_deleted=deleted,
        )
        assert answered in status.STATUSES, (
            capture,
            upload,
            transcription,
            audio,
            archived,
            deleted,
            answered,
        )


def test_every_status_is_reachable():
    """A value nothing can produce is a value a client renders for nothing.

    The dead-ARB-key rule applied to a status vocabulary: eight declared,
    and the test fails if one of them is unreachable by any combination of
    the inputs.
    """
    reached = {
        status.of(
            capture_state=capture,
            upload_state=upload,
            transcription_state=transcription,
            has_audio=audio,
            is_archived=archived,
            is_deleted=deleted,
        )
        for capture, upload, transcription, audio, archived, deleted in every_combination()
    }

    assert reached == set(status.STATUSES), sorted(set(status.STATUSES) - reached)


def test_the_default_upload_state_is_none_on_both_sides():
    """Phase O. What a row is born as, and what the app reads it as.

    The whole defect was that this default used to be `ticketed`, so a
    recording was born *waiting for bytes* whether or not anything had
    been asked for.
    """
    import sys
    from pathlib import Path

    backend = Path(__file__).resolve().parent.parent / "backend"
    sys.path.insert(0, str(backend))
    from meetings.models import Recording, UploadState  # noqa: PLC0415

    assert UploadState.NONE == "none"
    assert Recording._meta.get_field("upload_state").default == UploadState.NONE


def test_an_unknown_state_degrades_rather_than_raising():
    """A state neither enum knows must not break somebody's list.

    `of` compares loosely on purpose: a value added to either column later
    falls through to `completed` or `draft` rather than raising in the
    middle of serialising a page of recordings.
    """
    assert ask(upload="something-new") == "completed"
    assert ask(transcription="something-new") == "completed"
    assert ask(capture="something-new", upload="ticketed") == "uploading"


# --- the vocabulary -------------------------------------------------------


def test_the_default_capture_state_is_what_an_old_row_actually_is():
    """What makes Phase M's migration additive in **meaning**.

    Every recording registered before this phase was registered by a
    client that had already finished recording, so `captured` is the truth
    about all of them — not merely a convenient default. v13's
    `transactions.status` is the precedent and the same argument.
    """
    assert status.DEFAULT_CAPTURE == status.CAPTURED
    assert status.DEFAULT_CAPTURE in status.CAPTURE_STATES


@pytest.mark.parametrize("value", [None, 0, "", "DRAFT", "finished", [], {}])
def test_only_a_known_capture_state_is_accepted(value):
    """The guard the API checks a client's claim with.

    `"DRAFT"` is in the list deliberately: the values are lower case and a
    client sending the enum's name is sending something this server does
    not know.
    """
    assert status.is_capture_state(value) is False


def test_each_real_capture_state_is_accepted():
    for one in status.CAPTURE_STATES:
        assert status.is_capture_state(one) is True

"""What an account's meetings add up to — the arithmetic, as a table.

Release 2 Phase P, §3. `meetings/overview.py` imports no Django, so every
rule in it is tested the way `meetings/status.py`'s and
`wallet/expiry.py`'s are: a row is a dict, and the cases are written out
rather than built by a fixture.

The question this file exists to answer is **not** "does it add up" — that
is one line of arithmetic. It is *does it count the same four things the
list rows say*, which is the whole reason the counting reads `status.of`
instead of writing four `WHERE` clauses.
"""

from __future__ import annotations

import pytest

from meetings import overview
from meetings import status as meeting_status


def row(**extra):
    """A finished, uploaded, untranscribed meeting, plus whatever differs."""
    base = {
        "capture_state": meeting_status.CAPTURED,
        "upload_state": "stored",
        "transcription_state": "none",
        "has_audio": True,
        "is_archived": False,
        "is_deleted": False,
        "duration_ms": 60_000,
    }
    base.update(extra)
    return base


# --- the four figures -----------------------------------------------------


def test_an_account_with_nothing_has_four_zeroes():
    """And `by_status` is still every key.

    A client drawing a breakdown should not have to tell *no meetings in
    this state* from *this server does not know that state*.
    """
    summary = overview.summarise([])

    assert summary["total"] == 0
    assert summary["total_duration_ms"] == 0
    assert summary["awaiting_transcription"] == 0
    assert summary["completed"] == 0
    assert set(summary["by_status"]) == set(meeting_status.STATUSES)
    assert set(summary["by_status"].values()) == {0}


def test_the_total_counts_every_row_it_is_given():
    summary = overview.summarise([row(), row(), row()])
    assert summary["total"] == 3


def test_duration_is_summed_in_milliseconds():
    summary = overview.summarise(
        [row(duration_ms=60_000), row(duration_ms=90_000)]
    )
    assert summary["total_duration_ms"] == 150_000


@pytest.mark.parametrize("nonsense", [None, 0, -1, "", "a while"])
def test_a_length_that_is_not_a_positive_integer_adds_nothing(nonsense):
    """A live meeting's row is registered with `duration_ms: 0`.

    Until Phase O nothing wrote the real figure back, so a deployment has
    rows with a zero in that column and a four-part transcript beside it.
    A total that treated the column as always meaningful would be a total
    nobody could reconcile.
    """
    summary = overview.summarise([row(duration_ms=nonsense), row()])
    assert summary["total_duration_ms"] == 60_000


# --- awaiting, which is the one with a judgement in it ---------------------


def test_audio_with_nothing_listening_is_awaiting():
    assert overview.summarise([row()])["awaiting_transcription"] == 1


def test_a_transcribed_meeting_is_completed_and_not_awaiting():
    summary = overview.summarise([row(transcription_state="done")])
    assert summary["completed"] == 1
    assert summary["awaiting_transcription"] == 0


@pytest.mark.parametrize("state", ["queued", "running"])
def test_one_being_transcribed_now_is_neither(state):
    """The work is happening, and a figure telling somebody to start it
    would be wrong."""
    summary = overview.summarise([row(transcription_state=state)])
    assert summary["awaiting_transcription"] == 0
    assert summary["completed"] == 0
    assert summary["by_status"][meeting_status.PROCESSING] == 1


def test_unsupported_is_not_awaiting_because_nothing_can_ever_do_it():
    """Ninety minutes of a microphone in a bag is a complete meeting that
    holds no speech. Counting it would describe a queue nobody can clear.
    """
    summary = overview.summarise([row(transcription_state="unsupported")])
    assert summary["awaiting_transcription"] == 0
    assert summary["completed"] == 0


def test_a_failed_transcription_is_still_awaiting():
    """`failed` and `unsupported` differ by exactly *trying again may
    work*, and from the owner's side a meeting they can still get a
    transcript of has not had one."""
    summary = overview.summarise([row(transcription_state="failed")])
    assert summary["awaiting_transcription"] == 1
    assert summary["by_status"][meeting_status.FAILED] == 1


def test_a_meeting_with_no_audio_is_not_awaiting_transcription():
    """A live meeting that finished with a transcript and no audio, and a
    draft that never captured anything, are both *not waiting for a
    transcription* — for opposite reasons, and neither is a queue entry.
    """
    summary = overview.summarise(
        [
            row(has_audio=False, upload_state="none", transcription_state="done"),
            row(
                has_audio=False,
                upload_state="none",
                capture_state=meeting_status.DRAFT,
            ),
        ]
    )
    assert summary["awaiting_transcription"] == 0
    assert summary["completed"] == 1


# --- the breakdown agrees with the rows -----------------------------------


def test_every_row_is_counted_under_the_status_it_would_show():
    """The property the whole module exists for.

    If this drifts, a list row says one thing and the figure above it
    counts another — which is exactly what a second `WHERE` clause would
    have produced.
    """
    rows = [
        row(),
        row(transcription_state="done"),
        row(transcription_state="running"),
        row(upload_state="ticketed", has_audio=False),
        row(upload_state="orphaned"),
        row(is_archived=True),
        row(capture_state=meeting_status.DRAFT, has_audio=False),
        row(capture_state=meeting_status.RECORDING),
    ]

    summary = overview.summarise(rows)

    expected: dict[str, int] = {name: 0 for name in meeting_status.STATUSES}
    for one in rows:
        state = meeting_status.of(
            capture_state=one["capture_state"],
            upload_state=one["upload_state"],
            transcription_state=one["transcription_state"],
            has_audio=one["has_audio"],
            is_archived=one["is_archived"],
            is_deleted=one["is_deleted"],
        )
        expected[state] += 1

    assert summary["by_status"] == expected
    assert sum(summary["by_status"].values()) == summary["total"]


def test_the_breakdown_and_the_two_named_figures_cannot_disagree():
    """`completed` is a transcription fact and `by_status['completed']` is
    a status fact, and they are **not** the same thing.

    Worth a test of its own because the names are the same word. A meeting
    whose audio never arrived shows `failed` and has no transcript; one
    that is transcribed and then archived shows `archived`. Both are real
    and neither is a defect — what would be a defect is somebody reading
    one figure as the other, so here they are, measured, side by side.
    """
    summary = overview.summarise(
        [
            row(transcription_state="done", is_archived=True),
            row(transcription_state="done"),
        ]
    )

    assert summary["completed"] == 2
    assert summary["by_status"][meeting_status.COMPLETED] == 1
    assert summary["by_status"][meeting_status.ARCHIVED] == 1

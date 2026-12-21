"""The app's mock derives a meeting's status the way the server does.

Release 2 Phase N. `meetings/status.py` is the authority and an API build
reads `status` off the payload — but a build with **no backend** has no
payload, so `MockMeetingsRepository._statusOf` computes it instead.

That is a second copy of a rule, which this project allows for a mock and
charges for in exactly one way: *a mock that reproduces a server rule is
held to it by a test that reads both sides.* This is that test.

## Why it reads the Dart rather than running it

There is no Dart runtime here and no reason to want one. What can go wrong
with a reimplemented rule is that a **clause** goes missing or changes
order — and both are visible in the source. So this walks the Dart
method, pulls out the clauses, and checks each against the Python one it
is standing in for.

It is a weaker test than running both over 432 inputs, and it is honest
about that: `tests/test_meeting_status.py` does the exhaustive half on the
side that ships. What this catches is somebody editing one of the two and
not the other, which is the failure that actually happens.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "backend"))

from meetings import status  # noqa: E402

MOCK = (
    Path(__file__).resolve().parent.parent
    / "mobile/lib/features/meetings/data/mock_meetings_repository.dart"
)


@pytest.fixture(scope="module")
def derivation() -> str:
    """The body of `_statusOf`, **comments stripped**.

    Stripped because the comments explain the rule and therefore name the
    things the rule deliberately does *not* branch on — the first version
    of this test asserted that `unsupported` appears nowhere, and was
    failed by the comment saying why it appears nowhere.
    `architecture_test.dart` skips comment lines for the same reason.
    """
    source = MOCK.read_text(encoding="utf-8")
    start = source.index("MeetingStatus _statusOf(HeldRecording held) {")
    end = source.index("\n  }", start)
    body = source[start:end]

    return "\n".join(
        line for line in body.splitlines() if not line.strip().startswith("//")
    )


def test_the_method_is_where_this_test_believes_it_is(derivation):
    """Guards everything below against passing by finding nothing."""
    assert "MeetingStatus.completed" in derivation
    assert derivation.count("return") >= 6


@pytest.mark.parametrize("name", sorted(status.STATUSES))
def test_every_status_the_server_can_answer_is_answerable_by_the_mock(
    derivation, name
):
    """Both sides know the same eight words.

    A status the server can produce and the mock cannot is a state a
    build with no backend can never show — so a screen for it would be
    reviewed against nothing.
    """
    camel = name if name != "completed" else "completed"
    assert f"MeetingStatus.{camel}" in derivation, name


def test_the_clauses_are_in_the_servers_order(derivation):
    """Worst news first, and the order is load-bearing.

    `deleted` before `archived` before `recording` before the upload
    clauses before the transcription ones. Swap any neighbouring pair and
    a real combination answers differently — an archived meeting whose
    upload was lost would read as `failed`, overruling a decision its
    owner made.
    """
    order = [
        "MeetingStatus.deleted",
        "MeetingStatus.archived",
        "MeetingStatus.recording",
        "MeetingStatus.draft",
        "MeetingStatus.uploading",
        "MeetingStatus.processing",
        "MeetingStatus.failed",
        "MeetingStatus.completed",
    ]

    found = [
        one
        for one in re.findall(r"MeetingStatus\.\w+", derivation)
        if one in order
    ]
    # First appearance of each, in order.
    seen: list[str] = []
    for one in found:
        if one not in seen:
            seen.append(one)

    assert seen == order, seen


def test_nothing_to_transcribe_is_not_a_failure_on_either_side(derivation):
    """The distinction most likely to be got wrong twice.

    Ninety minutes of a microphone in a bag is a **complete** meeting that
    holds no speech. The server says so by falling through to
    `completed`; the mock has to fall through the same way, and the test
    for it is that `unsupported` appears in **neither** branch that
    returns `failed`.
    """
    assert (
        status.of(
            capture_state="captured",
            upload_state="stored",
            transcription_state="unsupported",
            has_audio=True,
        )
        == status.COMPLETED
    )

    # The Dart must not **branch** on `unsupported`: the only honest
    # handling is the fall-through to `completed`, and naming it in code
    # would mean a branch. The comments that explain this are stripped by
    # the fixture, so what is left here is code.
    assert "unsupported" not in derivation.lower()


def test_the_two_underivable_facts_are_columns_on_both_sides(derivation):
    """`archived_at` and `capture_state`, and nothing else.

    If the mock derived either — from `stored`, say — it would be
    answering a question the server answers from a column, and the two
    would part company the moment somebody archived a meeting.
    """
    assert "held.archivedAt" in derivation
    assert "held.capturePhase" in derivation

    assert status.ARCHIVED in status.STATUSES
    assert status.DEFAULT_CAPTURE == status.CAPTURED


def test_the_default_capture_phase_agrees(derivation):
    """Both sides read a client that says nothing as `captured`.

    What makes the migration additive in meaning. If the Dart defaulted to
    `draft`, every seeded meeting in a no-backend build would read as one
    somebody abandoned.
    """
    held = MOCK.read_text(encoding="utf-8")

    assert "this.capturePhase = CapturePhase.captured," in held
    assert status.DEFAULT_CAPTURE == "captured"

"""What an account's meetings add up to.

Release 2 Phase P, §3 of the recorder directive: the app's meetings
section shows *total meetings, total duration, how many are awaiting
transcription and how many are completed.*

## Why this is a module and not four `count()` calls

Because the figures have to agree with the **status** every list row
already shows, and a status is derived (`meetings/status.py`) rather than
stored. Four `WHERE` clauses over the three state columns would be a
second expression of the same rule, which is the thing `status.py` exists
to prevent: the day a clause there changes, the list would say
*completed* over a meeting these counts called *uploading*, and nothing
would notice.

So the counting reads `status.of` for every row, exactly as the payload
does. That costs one pass in Python over four small columns per meeting,
which is bounded by what one person records — and `summarise` takes an
**iterable of plain dicts**, so it imports no Django and is tested as a
table of cases the way `status.py` and `wallet/expiry.py` are.

## What "awaiting transcription" means here

Not *could be transcribed* and not *is being transcribed*: **nothing has
listened to this yet and something still could.** A meeting with audio
and no transcript, whose transcription has not been refused outright.

The three exclusions are each a different answer to the same question.
One already transcribed is `completed` and is counted there. One being
transcribed now is `processing` — the work is happening, and a figure
telling somebody to start it would be wrong. One whose language no
provider handles is not waiting for anything, and counting it would
describe a queue nobody can ever clear.

A **failed** transcription *is* counted as awaiting: the distinction
`TranscriptionState` draws between `failed` and `unsupported` is exactly
*trying again may work*, and from the owner's point of view a meeting
they can still get a transcript of is one that has not had one.
"""

from __future__ import annotations

from collections.abc import Iterable, Mapping

from . import status as meeting_status

#: Transcription states that mean *nothing is ever going to listen to
#: this*. See the module docstring for why `failed` is not one of them.
_SETTLED_WITHOUT_TRANSCRIPT: frozenset[str] = frozenset({"unsupported"})

#: Transcription states that mean *something is listening now*.
_IN_PROGRESS: frozenset[str] = frozenset({"queued", "running"})


def summarise(rows: Iterable[Mapping[str, object]]) -> dict[str, object]:
    """The four figures §3 asks for, plus the breakdown behind them.

    Each row is a mapping with the columns `status.of` needs, plus
    `duration_ms`. Deleted meetings are expected to be excluded by the
    caller — this counts whatever it is given, and a count that quietly
    dropped rows would be a second filtering rule in a second place.
    """
    by_status: dict[str, int] = {name: 0 for name in meeting_status.STATUSES}

    total = 0
    duration = 0
    awaiting = 0
    completed = 0

    for row in rows:
        total += 1

        length = row.get("duration_ms") or 0
        if isinstance(length, int) and length > 0:
            duration += length

        transcription = str(row.get("transcription_state") or "none")
        state = meeting_status.of(
            capture_state=str(row.get("capture_state") or ""),
            upload_state=str(row.get("upload_state") or ""),
            transcription_state=transcription,
            has_audio=bool(row.get("has_audio")),
            is_archived=bool(row.get("is_archived")),
            is_deleted=bool(row.get("is_deleted")),
        )
        by_status[state] = by_status.get(state, 0) + 1

        if transcription == "done":
            completed += 1
        elif (
            bool(row.get("has_audio"))
            and transcription not in _SETTLED_WITHOUT_TRANSCRIPT
            and transcription not in _IN_PROGRESS
        ):
            awaiting += 1

    return {
        "total": total,
        "total_duration_ms": duration,
        "awaiting_transcription": awaiting,
        "completed": completed,
        "by_status": by_status,
    }

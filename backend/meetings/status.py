"""What state a meeting is in, derived from the columns that hold facts.

Release 2 Phase M, §4. The directive asks for *draft, recording,
uploading, processing, completed, failed and archived*, and the honest way
to provide seven statuses is not a seventh column.

## Why this is derived and not stored

`services.kind_of` and `positions.event_for` already settled this argument
for the ledger, and it applies here unchanged: **a second source of truth
could say `completed` over a recording whose audio never arrived, and
nothing would notice.** Three columns already hold the facts —

| Column | Answers |
|---|---|
| `capture_state` | has anybody pressed record, and have they stopped |
| `upload_state` | has anything been asked for, and did it arrive |
| `transcription_state` | has anything listened to it |

— and every one of the seven statuses is a combination of them. A status
column would have to be written correctly by eight call sites, and the
first one to be forgotten is the one nobody watches.

So `of()` is the only thing that decides, nothing writes a status, and the
payload carries it as a derived field the way `has_audio` already is.

## The two that are not derivable, and are therefore columns

**`archived_at`** is the owner filing a meeting away. Nothing about the
audio or the transcript implies it, and a reader cannot work it out — so
it is a timestamp on the row, beside `deleted_at`, which is the neighbour
it behaves most like.

**`capture_state`** is the device saying what it is doing. A recording
between consent and its first byte looks exactly like one somebody is
talking into right now, and the difference matters to a list: one is a
draft to resume, the other is live. Nothing on the server can tell them
apart, so the client says.

## Order matters, and the order is "worst news first"

A deleted meeting is deleted whatever its transcription did. A failed
upload is failed even though a transcript may exist from an earlier
attempt. `of()` reads the clauses in that order deliberately, and
`tests/test_meeting_status.py` is a table over every combination rather
than over the ones somebody thought of.
"""

from __future__ import annotations

# --- what the device says -------------------------------------------------

#: Registered, consented, and nothing captured yet.
DRAFT = "draft"

#: Somebody is talking into it now.
RECORDING = "recording"

#: Capture finished. Says nothing about whether the bytes arrived — that
#: is `upload_state`, and the two are separate because a capture that
#: completed and an upload that failed is the ordinary mobile case.
CAPTURED = "captured"

#: The three, in the order a meeting passes through them.
CAPTURE_STATES: tuple[str, ...] = (DRAFT, RECORDING, CAPTURED)

#: What a recording registered before this phase was: capture is over, and
#: whether it ever started is not a question the old rows can answer.
#:
#: This is what makes the migration additive in **meaning** as well as in
#: schema, which is v13's test applied to a Django table: every existing
#: row was registered by a client that had already finished recording, so
#: `captured` is the truth about all of them rather than a convenient
#: default.
DEFAULT_CAPTURE = CAPTURED


# --- the seven the directive asks for --------------------------------------

#: Filed away by the owner. Not deleted, and not hidden from a search.
ARCHIVED = "archived"

#: Capture is over, the bytes are there, and nothing is pending.
COMPLETED = "completed"

#: Something that was asked for did not happen. The upload was lost, or
#: transcription failed.
FAILED = "failed"

#: The bytes are promised and not yet there.
UPLOADING = "uploading"

#: Something is listening to it.
PROCESSING = "processing"

#: In the bin, awaiting the retention sweep.
DELETED = "deleted"

#: Every value `of()` can return.
STATUSES: tuple[str, ...] = (
    DELETED,
    ARCHIVED,
    DRAFT,
    RECORDING,
    UPLOADING,
    PROCESSING,
    FAILED,
    COMPLETED,
)


def of(
    *,
    capture_state: str,
    upload_state: str,
    transcription_state: str,
    has_audio: bool,
    is_archived: bool = False,
    is_deleted: bool = False,
) -> str:
    """The one status a client should show for this meeting.

    Keyword-only, because six positional booleans and strings is six
    chances to pass the wrong one in the wrong slot — and the two that are
    adjacent (`is_archived`, `is_deleted`) are exactly the pair where
    getting it backwards would hide a meeting somebody still has.

    The strings for the two state columns are compared loosely — any value
    this module does not know falls through to the end — so a state added
    to either enum later degrades to `completed` or `draft` rather than
    raising in the middle of serialising somebody's list.
    """
    # Worst news first. A meeting in the bin is in the bin whatever its
    # transcript did, and archiving is the owner's own decision about a
    # meeting that is otherwise finished.
    if is_deleted:
        return DELETED
    if is_archived:
        return ARCHIVED

    # Capture is the earliest thing that happens, and both of these are
    # true *before* there is anything to upload. Asked before the upload
    # clauses for that reason: a draft has no audio and no ticket, which
    # would otherwise read as a completed meeting with no recording.
    if capture_state == RECORDING:
        return RECORDING
    if capture_state == DRAFT and not has_audio:
        return DRAFT

    # The bytes. `orphaned` is a failure the owner can act on — record
    # again, or upload again — and is therefore not the same as a
    # transcription that failed.
    if upload_state == "orphaned":
        return FAILED

    # **Only `ticketed`**, which is Release 2 Phase O's correction. This
    # clause used to read:
    #
    #     if upload_state == "ticketed" or (
    #         capture_state == CAPTURED and not has_audio
    #     ):
    #
    # — and the second half was wrong in a way that only a live meeting
    # could show. A recording that finishes with no audio is not waiting
    # for any: a live transcript whose stream was not kept is **done**,
    # and the old clause told its owner it was uploading something, for
    # ever.
    #
    # The half that is lost is the moment between a device recording
    # stopping and its ticket being asked for, which now reads
    # `completed` for the fraction of a second it lasts. A transient
    # wrong answer that corrects itself is worth a permanent one that
    # does not.
    if upload_state == "ticketed":
        return UPLOADING

    # What listened to it. `unsupported` is deliberately **not** a failure:
    # ninety minutes of a microphone in a bag is a complete meeting that
    # holds no speech, and telling somebody their recording failed when
    # the file is exactly what they recorded is a lie about their own
    # audio. `TranscriptionState.UNSUPPORTED` draws the same distinction
    # for the same reason.
    if transcription_state in ("queued", "running"):
        return PROCESSING
    if transcription_state == "failed":
        return FAILED

    return COMPLETED


def is_capture_state(value: object) -> bool:
    """Whether a client's claim about its own recording is one we know."""
    return isinstance(value, str) and value in CAPTURE_STATES

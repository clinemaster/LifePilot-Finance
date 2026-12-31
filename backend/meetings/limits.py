"""What a recording and its transcript may be, as numbers with reasons.

Phase 2 Stage 9. One module for the ceilings, the same way `notes/limits.py`
and `wallet/limits.py` hold theirs: every one of these is a refusal somebody
will meet, the app has to show the same number, and a limit written twice is
a limit that disagrees with itself.

No Django here — decision D67's division. Each of these is an integer and an
argument, and both are testable as a table.

## The two that are not here

**Audio length and audio size** live in `lifepilot_api.storage`
(`MAX_DURATION_MS`, `MAX_BYTES`), because they are properties of a *stored
file* and the store is what enforces them — a wallet scan and a meeting
recording go through the same ticket and must not disagree about what too
big means. Decision **D72** set them: m4a and WAV only, ninety minutes,
150 MB.

They are mentioned here only so that the next person looking for "how long
can a meeting be" finds the answer rather than concluding nobody set one.

## Why there are ceilings at all

Three different failures, and each number below is the floor under one:

- **A transcript used as a database.** A ninety-minute meeting is a few
  thousand segments; ten thousand is a provider misbehaving, and a client
  that tries to draw them all is a client that stops responding.
- **A segment that is not a segment.** Whisper-style output occasionally
  emits one "segment" holding a whole transcript. A citation into that
  (Stage 10's `source_segment_id`) points at everything, which is the same
  as pointing at nothing.
- **A title nobody can read in a list.**
"""

from __future__ import annotations

#: A recording's title.
#:
#: The same 160 as a document's and a note's, so all three features agree
#: about what a name is. A recording **may** have no title — somebody taps
#: record in a meeting that has already started — and the API fills in a
#: date-stamped one rather than refusing. See `api/recordings.py`.
MAX_TITLE = 160

#: Segments in one transcript.
#:
#: A person speaks around 150 words a minute and a segment is a sentence or
#: two, so ninety minutes is roughly 1,000–1,500 segments. Ten thousand is
#: four times the worst honest case: past it, something is wrong with the
#: provider's output rather than with the meeting.
#:
#: Reached by **truncating**, not refusing. Ninety minutes of somebody's
#: meeting is not worth losing because its last few minutes would not fit,
#: and the transcript says it was cut (`Transcript.was_truncated`).
MAX_SEGMENTS = 10_000

#: One segment's text.
#:
#: Two thousand characters is roughly four hundred words — about three
#: minutes of continuous speech, which no sane segmentation produces. A
#: provider that emits one block holding the whole transcript hits this,
#: and the excess is split into further segments rather than dropped.
MAX_SEGMENT_CHARACTERS = 2_000

#: The whole transcript's text.
#:
#: Half a million characters, which is well past ninety minutes of speech
#: and is here for the same reason `wallet/ocr.py` caps a reading: a row is
#: not a document store.
MAX_TRANSCRIPT_CHARACTERS = 500_000

#: A speaker label's length.
#:
#: `S1`, `S2`, `Speaker 3` — an identifier, not a name. Nothing in this
#: product tries to work out *who* `S1` is: a voice is biometric data, and
#: matching one to a person is a different product with a different
#: assessment behind it. Stage 10's `responsible_name` is a name **as
#: spoken** in the meeting, which is a different thing entirely.
MAX_SPEAKER_LABEL = 16

#: How many recordings one account may have at all.
#:
#: Generous, and a stop on a client that creates a recording per tap rather
#: than a real limit on use. The storage quota is the real constraint, and
#: it is counted in bytes where it belongs (`lifepilot_api/quota.py`).
MAX_RECORDINGS_PER_ACCOUNT = 1_000

#: A meeting's description.
#:
#: Release 2 Phase M, §4. Longer than a title because it is prose — what
#: the meeting was for, who called it — and shorter than a note's body
#: because a description that holds the minutes is a description nobody
#: reads. A note is what this product offers for the long version, and
#: `Minutes.note` already links the two.
MAX_DESCRIPTION = 2_000

#: A name somebody gives one of the voices in their own meeting.
#:
#: Phase M, §7's *managing speakers*. This is the **alias**, not the
#: label: `MAX_SPEAKER_LABEL` above bounds the provider's `Speaker 1`,
#: and this bounds the *Asha Mwinamira* the owner types over it.
#:
#: The distinction is the whole safety property. Nothing in this product
#: works out who `Speaker 1` is — a voice is biometric data and matching
#: one to a person is a different product with a different assessment
#: behind it. An alias is the owner stating a fact they already knew, and
#: it travels no further than their own account.
MAX_SPEAKER_NAME = 120

#: How many voices one meeting may be told apart into.
#:
#: The engine this figure came from documented fifteen per session and
#: said accuracy
#: falls as voices get similar, so this is the provider's own number
#: rather than one chosen here. A sixteenth is not refused — the label
#: is simply never produced — and the alias table stops at this many.
MAX_SPEAKERS = 15

#: How many versions of one segment are kept.
#:
#: Phase M, §6 asks for the original machine-generated transcript **and**
#: the user-edited versions. Revision zero is always the machine's, so
#: this is one original and forty-nine corrections — far past anything a
#: person does to one sentence, and a stop on a client that PATCHes in a
#: loop.
#:
#: Reached by **refusing** the fifty-first edit rather than by dropping
#: the oldest, because the oldest is the machine's original and that is
#: the one §6 names. Dropping it to make room would answer the
#: requirement by deleting the thing it asked for.
MAX_SEGMENT_REVISIONS = 50

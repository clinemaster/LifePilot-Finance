"""A meeting somebody recorded, and what was said in it.

Phase 2 Stage 9 — the first tables of Module C. Decision D67 put them in a
Django app for the same reason the wallet's are there: byte custody. A
recording *is* an audio file, it needs storage, it needs transcription, and
`src/lifepilot/` is framework-free by Rule 3 and can do none of it.

## Five tables, and why the transcript is not a column

```
recording  --1:1-->  transcript  --1:n-->  transcript_segment
           --1:1-->  minutes     --1:n-->  minutes_item --cites--> segment
```

The first three arrived in Stage 9 and the last two in Stage 10. Every
`minutes_item` points at the `transcript_segment` it came from, and that
arrow is the one load-bearing thing in the whole module — see
`MinutesItem`.

A **recording** is the audio: when it started, how long it is, where the
bytes are. A **transcript** is one engine's answer about it. A **segment**
is one stretch of somebody talking, with a start, an end and a label.

Collapsing the transcript into a text column on the recording would lose
the only thing that makes Stage 10 honest. Minutes extract decisions and
action items, and **every extracted item cites the segment it came from**
(`source_segment_id`), so a reviewer can tap an action item and hear the
sentence that produced it. A citation into a text blob can only point at a
character offset, which breaks the moment somebody edits a word.

One transcript per recording — a `OneToOneField`, not a foreign key. A
second engine's answer about the same audio would be a second truth about
one meeting, and nothing in the product could say which one the minutes
were drawn from. Re-transcribing **replaces**, and says so.

## Consent is a column, not a check

`consent_acknowledged_at` is `NOT NULL` with no default. The API cannot
create a row without it, and that is deliberate structure rather than
belt-and-braces: *a schema constraint outlives a UI intention*. The
directive's prohibition on covert recording is §8.6's four things, and this
column is the first. `meetings/consent.py` is the rule; this is where it
lands.

There is deliberately **no `consent_declined` state**. A recording that was
declined is a recording that does not exist.

## Bytes are not here

Rule 1 of the storage seam (decision D16): a row holds metadata and a
**key**. Ninety minutes of audio is up to 150 MB, which is the single worst
thing that could be put in a column.

## Speech is not encrypted at rest, and the transcript is not either

The one place Module C departs from the wallet's instinct, and it is the
same argument `notes` made for a note's body (decision D128), reached from
a different direction:

- **The audio** is a file in the store, protected the way every other
  stored file is — a private store, server-generated keys, signed expiring
  URLs. Encrypting it in the column it is not in would be nothing; doing it
  in the store is `LIFEPILOT_STORAGE_PROVIDER`'s business and the same
  decision for every file this product holds.
- **The transcript** is searchable text by the same argument as a note's
  body: a database cannot search what it cannot read.

That is a real exposure and it is written down rather than hidden: a
transcript is the most sensitive text in this product, because unlike a
note it contains *other people's* words. It is **risk R49**, it belongs in
the same assessment as R10 and R13, and if the answer is that it must be
encrypted then search over transcripts is what gets dropped — not the
encryption.

## Ownership

`recording.objects` is an `OwnedManager` with no unscoped accessor.
`transcript` and `transcript_segment` carry **no owner of their own** and
reach one through the recording, following §7.1: *"child tables reach their
owner through their parent, so there is one place to get it wrong instead
of five."*
"""

from __future__ import annotations

from django.conf import settings
from django.db import models
from django.utils import timezone

from lifepilot_api.ownership import OwnedManager

from . import languages, limits
from . import minutes as minutes_rules
from . import status as meeting_status


class Source(models.TextChoices):
    """Where the audio came from.

    Worth recording because the two have different trust: a file the phone
    captured has a duration this product measured, and an uploaded one has
    a duration somebody's software claimed. It is also what a reviewer
    needs to answer *"was this meeting recorded here, or sent to me?"*
    """

    DEVICE = "device", "Recorded on the device"
    UPLOAD = "upload", "Uploaded"


class UploadState(models.TextChoices):
    """Where the audio is between being promised and being there.

    Three of these are the wallet's, deliberately in the same words: the
    two-step ticket is one mechanism (decision D18) and a reviewer should
    not have to learn it twice.

    ## `NONE` is the fourth, and it is a correction

    Release 2 Phase O. `TICKETED` was the **default**, which made it mean
    two different things: *a ticket was issued and the bytes have not
    arrived*, and *nothing has ever been asked for*. For a recording that
    was going to be uploaded, the two are the same moment apart and the
    conflation was invisible.

    Phase N made it visible. A live meeting can finish with a complete
    transcript and **no audio at all** — the owner's stream is kept only
    if it fits `pcmCeilingBytes`, and keeping it is a second, optional
    step. Such a row never asks for a ticket, so it sat at `ticketed` for
    ever and `status.of` read it as `uploading`: a finished meeting,
    transcribed, that told its owner it was still uploading something.
    Permanently.

    So `NONE` is the default now and `TICKETED` is set by exactly one
    place — `api/recordings.py`, when a ticket is actually issued. The
    difference matters to `status.of` and to nothing else.
    """

    #: Nothing has been asked for. The state of a recording between
    #: consent and its first byte, and the **final** state of a live
    #: meeting whose audio was not kept.
    NONE = "none", "No audio asked for"

    TICKETED = "ticketed", "Waiting for bytes"
    STORED = "stored", "Stored"
    ORPHANED = "orphaned", "Bytes never arrived"


class TranscriptionState(models.TextChoices):
    """Whether anything has listened to this recording.

    `NONE` is not a gap waiting to be filled — it is the ordinary state of
    a recording nobody has asked to transcribe, and most recordings stay
    there until somebody taps. That absence of an automatic trigger is the
    directive's *"make expensive AI operations explicit and controllable by
    the user"*, and it is a thing to keep absent rather than a feature to
    add later.
    """

    NONE = "none", "Not requested"
    QUEUED = "queued", "Waiting"
    RUNNING = "running", "Transcribing"
    DONE = "done", "Transcribed"
    FAILED = "failed", "Could not transcribe"

    #: Nothing can transcribe this: a file with no speech in it, or a
    #: language no configured provider handles. Distinct from `FAILED`
    #: because retrying will not help, which is exactly the distinction
    #: `wallet.OcrState.UNSUPPORTED` draws for the same reason.
    UNSUPPORTED = "unsupported", "Nothing to transcribe"

    @classmethod
    def in_flight(cls) -> tuple[str, ...]:
        """The two a client should keep polling through."""
        return (cls.QUEUED, cls.RUNNING)


class Recording(models.Model):
    """One meeting, as metadata and a storage key."""

    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="recordings",
        db_index=True,
    )

    #: May be blank on arrival — somebody taps record in a meeting that has
    #: already started — and the API fills in a date-stamped one rather
    #: than refusing. A recording with no name is a recording nobody finds
    #: again.
    title = models.CharField(max_length=limits.MAX_TITLE, blank=True)

    source = models.CharField(
        max_length=16, choices=Source.choices, default=Source.DEVICE
    )

    #: When the meeting began, which is not when the row was created: a
    #: recording may be registered after the fact, and a list ordered by
    #: `created_at` would put yesterday's uploaded meeting above today's.
    started_at = models.DateTimeField(default=timezone.now, db_index=True)

    #: How long the audio is, in milliseconds.
    #:
    #: Declared by the client at ticket time and checked then
    #: (`storage.check_duration`, ninety minutes), because that is the only
    #: moment refusing is cheap — before 150 MB crosses a mobile
    #: connection. Re-checked when something with a decoder opens the file.
    #:
    #: An integer in a named unit, per Rule 2's discipline beyond money.
    duration_ms = models.BigIntegerField(default=0)

    #: The same length, **read from the container's own header** rather
    #: than declared by the client (Phase 2 Stage 16, risk R50).
    #:
    #: Null for a file that does not say, and for every row written before
    #: Stage 16 — which is the difference a reader needs: `duration_ms` is
    #: the figure in force, and this says whether it came from the file or
    #: from whoever uploaded it. The ninety-minute ceiling (D72) is
    #: checked against this one when there is one.
    measured_duration_ms = models.BigIntegerField(null=True, blank=True)

    # --- the audio -------------------------------------------------------

    #: Generated by the storage seam as `{owner}/{random}`, never supplied
    #: by a caller. Null until a ticket is issued, because a recording row
    #: exists from the moment consent is given — which is before there are
    #: any bytes, and is the point.
    storage_key = models.CharField(max_length=120, unique=True, null=True, blank=True)
    content_type = models.CharField(max_length=40, blank=True)
    byte_size = models.BigIntegerField(default=0)
    checksum_sha256 = models.CharField(max_length=64, blank=True)
    upload_state = models.CharField(
        max_length=16, choices=UploadState.choices, default=UploadState.NONE
    )

    # --- what language it was held in ------------------------------------

    #: What the owner says before the work starts: `en`, `sw`, `mixed` or
    #: `unknown`. A *hint* — what the transcript records is what the
    #: provider found, and the two are allowed to disagree. See
    #: `languages.py` on why the default is `unknown` and not `en`.
    language_hint = models.CharField(
        max_length=8, choices=[(hint, hint) for hint in languages.HINTS],
        default=languages.DEFAULT,
    )

    # --- consent ---------------------------------------------------------

    #: **Not null, no default.** There is no way to write this row without
    #: it. See the module docstring and `consent.py`.
    consent_acknowledged_at = models.DateTimeField()

    transcription_state = models.CharField(
        max_length=16,
        choices=TranscriptionState.choices,
        default=TranscriptionState.NONE,
    )

    # --- Phase M, section 4 ----------------------------------------------

    #: What the meeting was for, in the owner's own words.
    #:
    #: Blank is ordinary and not a gap: somebody taps record in a meeting
    #: that has already started and writes nothing. A description that
    #: held the minutes would be a description nobody reads --
    #: `Minutes.note` is where the long version belongs.
    description = models.TextField(blank=True)

    #: When the meeting finished.
    #:
    #: Null where nobody said, which is every row written before this
    #: phase and every recording still going. Deliberately **not** derived
    #: from `started_at + duration_ms`: the audio's length is not the
    #: meeting's, because somebody stops recording before the room empties
    #: and sometimes starts after it filled. Two facts, two columns, and a
    #: reader can tell which is which.
    ended_at = models.DateTimeField(null=True, blank=True)

    #: Filed away by the owner, and the only one of these a reader cannot
    #: work out from anything else -- see `status.py` on why this is a
    #: column where the other six statuses are not.
    #:
    #: Beside `deleted_at`, which is the neighbour it behaves most like:
    #: both are a timestamp rather than a flag, because *when* somebody
    #: filed a meeting away is worth as much as *that* they did.
    archived_at = models.DateTimeField(null=True, blank=True)

    #: What the device says it is doing: `draft`, `recording`, `captured`.
    #:
    #: The server cannot tell a meeting somebody is talking into now from
    #: one registered and abandoned -- both have consent and no bytes --
    #: so the client says. `captured` is the default because it is the
    #: truth about every row written before this phase, which is what
    #: makes the migration additive in meaning as well as in schema.
    capture_state = models.CharField(
        max_length=16,
        choices=[(one, one) for one in meeting_status.CAPTURE_STATES],
        default=meeting_status.DEFAULT_CAPTURE,
    )

    created_at = models.DateTimeField(default=timezone.now)
    updated_at = models.DateTimeField(default=timezone.now)
    deleted_at = models.DateTimeField(null=True, blank=True)

    objects = OwnedManager()
    across_accounts = models.Manager()

    class Meta:
        base_manager_name = "across_accounts"
        default_manager_name = "across_accounts"
        indexes = [
            # The list's default order: newest meeting first.
            models.Index(fields=["owner", "-started_at"]),
            # The orphan sweep's query, across accounts — the same shape
            # the wallet's files use.
            models.Index(fields=["upload_state", "created_at"]),
        ]

    def __str__(self) -> str:
        return self.title or f"Recording #{self.pk}"

    @property
    def is_deleted(self) -> bool:
        return self.deleted_at is not None

    @property
    def is_stored(self) -> bool:
        return self.upload_state == UploadState.STORED and bool(self.storage_key)

    @property
    def has_audio(self) -> bool:
        """Whether a ticket has been issued at all.

        Distinct from `is_stored`: a recording between consent and its
        first byte has no audio and is not an error.
        """
        return bool(self.storage_key)

    @property
    def is_archived(self) -> bool:
        return self.archived_at is not None

    @property
    def status(self) -> str:
        """The one status a client shows, derived and never stored.

        Phase M, section 4. `status.of` is the only thing that decides;
        see that module on why seven statuses are not a seventh column.
        """
        return meeting_status.of(
            capture_state=self.capture_state,
            upload_state=self.upload_state,
            transcription_state=self.transcription_state,
            has_audio=self.has_audio,
            is_archived=self.is_archived,
            is_deleted=self.is_deleted,
        )

    def touch(self) -> None:
        self.updated_at = timezone.now()


class Transcript(models.Model):
    """One engine's answer about one recording.

    One per recording, so that nothing in the product has to decide which
    of two answers the minutes were drawn from. Re-transcribing replaces
    the segments rather than adding a second transcript.

    No owner column: it reaches one through `recording`.
    """

    recording = models.OneToOneField(
        Recording,
        on_delete=models.CASCADE,
        related_name="transcript",
    )

    #: What the provider **found**, which may differ from
    #: `recording.language_hint`. Blank for a provider that does not say.
    language = models.CharField(max_length=8, blank=True)

    #: Which engine produced it, so a reviewer can tell whether a bad
    #: transcript is a bad model or a bad recording. Never a key, a model
    #: identifier or a URL.
    provider = models.CharField(max_length=40, blank=True)

    #: Whether voices were told apart. Claimed by the provider **and**
    #: evidenced by at least one labelled segment — see
    #: `segments.normalise`, which will not set this on a transcript that
    #: labels nothing.
    has_speaker_labels = models.BooleanField(default=False)

    #: A ceiling was reached and the end is missing. On the row rather than
    #: inferred from a count, because a reader has to be told.
    was_truncated = models.BooleanField(default=False)

    character_count = models.PositiveIntegerField(default=0)
    segment_count = models.PositiveIntegerField(default=0)

    #: The provider's own confidence, where it reports one. Stored and
    #: shown as provenance, never used as a figure anybody acts on: a
    #: confidence is a property of a model's guess, not of the meeting.
    confidence = models.FloatField(null=True, blank=True)

    created_at = models.DateTimeField(default=timezone.now)

    #: When a **person** last changed a segment, which is not
    #: `created_at`. A transcript somebody has corrected is more
    #: trustworthy than one nobody has read, and Stage 10's minutes are
    #: drawn from whatever it says now.
    edited_at = models.DateTimeField(null=True, blank=True)

    def __str__(self) -> str:
        return f"Transcript #{self.pk}"

    @property
    def was_edited(self) -> bool:
        return self.edited_at is not None


class TranscriptSegment(models.Model):
    """One stretch of somebody talking.

    `index` is contiguous from zero within a transcript, which is what lets
    the API address a segment by it — `PATCH /transcripts/{id}/segments/{index}/`
    — rather than by a database id a client would have to hold. A gap would
    be a 404 on something that exists, which is why `segments.normalise`
    assigns indexes rather than trusting a provider's.
    """

    transcript = models.ForeignKey(
        Transcript,
        on_delete=models.CASCADE,
        related_name="segments",
        db_index=True,
    )

    index = models.PositiveIntegerField()

    #: Milliseconds from the start of the audio. Integers in a named unit,
    #: per Rule 2's discipline: one unit, everywhere, so nothing has to
    #: remember which side of a boundary it is on.
    start_ms = models.PositiveIntegerField(default=0)
    end_ms = models.PositiveIntegerField(default=0)

    #: `S1`, `Speaker 2`, or blank where the provider cannot tell voices
    #: apart. An identifier and never a person: nothing in this product
    #: tries to work out *who* `S1` is, because a voice is biometric data
    #: and matching one to a person is a different product with a different
    #: assessment behind it.
    speaker_label = models.CharField(max_length=limits.MAX_SPEAKER_LABEL, blank=True)

    #: What was said, **encrypted** (Phase 2 Stage 15, risk R49). Read
    #: through `meetings.encrypted.said`, which is the one place that
    #: decides when a transcript is decrypted.
    text_cipher = models.BinaryField(blank=True, default=b"")
    text_key_id = models.CharField(max_length=16, blank=True)

    #: The same text, in the clear, for rows written **before** Stage 15.
    #: Empty on every row written since, and kept because Rule 4 does not
    #: drop a column. `manage.py encrypt_meeting_text` is what empties it
    #: on an existing database.
    text = models.TextField(blank=True)

    #: Whether a person has corrected this one. Shown, because a reader
    #: deciding whether to trust a sentence is entitled to know whether a
    #: human or a model wrote it.
    is_edited = models.BooleanField(default=False)

    #: Whether the words have settled (Phase M, section 6).
    #:
    #: A real-time provider emits a token twice: once as a guess the next
    #: second of audio may revise, and again once it has settled. This is
    #: that distinction reaching the row, and `True` is the right default
    #: for every row that already exists -- an uploaded recording is
    #: transcribed in one pass and nothing in it was ever provisional.
    #:
    #: Stage 10's minutes read only settled segments, because citing a
    #: word that later changed is a citation that points at nothing.
    is_final = models.BooleanField(default=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["transcript", "index"],
                name="meetings_segment_index_unique",
            )
        ]
        indexes = [
            models.Index(fields=["transcript", "index"]),
        ]
        ordering = ["index"]

    def __str__(self) -> str:
        return f"[{self.index}] {self.start_ms}-{self.end_ms}"

    @property
    def duration_ms(self) -> int:
        return self.end_ms - self.start_ms


class Minutes(models.Model):
    """What one engine made of one meeting, for somebody to check.

    Phase 2 Stage 10. A body somebody can edit, and items that each point
    at the segment they came from.

    ## It carries an owner of its own, unlike the transcript

    `Transcript` reaches one through its recording, following section 7.1.
    This does too — and *also* has an `owner` column, which looks like the
    duplication that section warns about and is not.

    Approval copies these minutes into the Notepad, and a note belongs to
    an account. So the one question this row has to answer without a join
    is *whose note would this become* — and answering it through two
    foreign keys at the moment of writing a third table's row is how a
    record ends up filed under the wrong person. The column is the answer,
    `OwnedManager` guards it, and `tests/test_isolation.py` drives the
    approval as two accounts.

    ## One draft per recording, and re-drafting replaces it

    A `OneToOneField` for the same reason the transcript is one: two sets
    of minutes for one meeting means nothing in the product can say which
    one was approved. **Except** that an approved set is never replaced —
    see `approved_at`.
    """

    recording = models.OneToOneField(
        Recording,
        on_delete=models.CASCADE,
        related_name="minutes",
    )

    #: Whose. See the class docstring on why this is not the duplication
    #: section 7.1 warns about.
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="minutes",
        db_index=True,
    )

    state = models.CharField(
        max_length=16,
        choices=[(one, one) for one in minutes_rules.MINUTES_STATES],
        default=minutes_rules.DRAFT,
    )

    #: Markdown, and editable. Kept **exactly** as written, including its
    #: whitespace, for the reason `notes` keeps a body exactly: the layout
    #: is part of what somebody wrote.
    #: The reviewer's own summary, **encrypted** (Stage 15). Read through
    #: `meetings.encrypted.summary`.
    body_cipher = models.BinaryField(blank=True, default=b"")
    body_key_id = models.CharField(max_length=16, blank=True)

    #: In the clear for rows written before Stage 15, and empty since.
    body = models.TextField(blank=True)

    #: The short summary, **encrypted**. Read through
    #: `meetings.encrypted.short_summary`.
    #:
    #: Release 2 Phase Q, for §2's *short summaries* beside its *detailed
    #: summaries* — which is what `body` has been since Stage 10.
    #:
    #: A column of its own rather than the first paragraph of the body,
    #: because a shortened long summary is not a short summary: it is a
    #: long summary with the end cut off. Both are editable, and a
    #: regeneration preserves whichever of them a person has touched.
    summary_cipher = models.BinaryField(blank=True, default=b"")
    summary_key_id = models.CharField(max_length=16, blank=True)

    #: Never in the clear. There are no rows from before this column, so
    #: unlike `body` it needs no plaintext fallback — the pattern is kept
    #: only so a reader of this model sees one shape.
    summary = models.TextField(blank=True)

    #: Which engine drafted it, and which of its models. Shown so a
    #: reviewer can tell whether a bad draft is a bad engine or a bad
    #: recording. Never a key, never a URL.
    provider = models.CharField(max_length=40, blank=True)
    model = models.CharField(max_length=60, blank=True)

    #: What the draft was written in. From the transcript, not from the
    #: reader's own language — a Kiswahili meeting drafted in Kiswahili
    #: stays that way when an English speaker opens it, because
    #: translating what was said would be rewriting it.
    language = models.CharField(max_length=8, blank=True)

    generated_at = models.DateTimeField(default=timezone.now)

    #: When somebody signed it off. Null for a draft, and **the thing that
    #: makes approval final**: a set of minutes with this set is never
    #: re-drafted and never silently changed, because a note has already
    #: been made from it and people may have acted on it.
    approved_at = models.DateTimeField(null=True, blank=True)

    #: The note approval made, if it made one.
    #:
    #: `SET_NULL`: somebody deleting the note should not delete the
    #: minutes it came from, and the minutes should not claim a note that
    #: is gone. The *approval* stands either way — it happened — which is
    #: why `approved_at` and this are separate columns and not one.
    note = models.ForeignKey(
        "notes.Note",
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name="from_minutes",
    )

    created_at = models.DateTimeField(default=timezone.now)
    updated_at = models.DateTimeField(default=timezone.now)
    deleted_at = models.DateTimeField(null=True, blank=True)

    objects = OwnedManager()
    across_accounts = models.Manager()

    class Meta:
        base_manager_name = "across_accounts"
        default_manager_name = "across_accounts"
        verbose_name_plural = "minutes"
        indexes = [
            models.Index(fields=["owner", "-generated_at"]),
        ]

    def __str__(self) -> str:
        return f"Minutes #{self.pk}"

    @property
    def is_approved(self) -> bool:
        return self.state == minutes_rules.APPROVED

    @property
    def is_deleted(self) -> bool:
        return self.deleted_at is not None

    def touch(self) -> None:
        self.updated_at = timezone.now()


class MeetingNote(models.Model):
    """One note made from one meeting, and what it was made from.

    Release 2 Phase Q, §7 of the Phase 3 directive: *preserve the link
    between a note and its source meeting*, and *prevent duplicate notes
    when users retry operations*.

    ## Why the link lives here and not on `Note`

    `meetings` already imports `notes` — `Minutes.note` has been a foreign
    key since Stage 10, which is what makes *an approved minute appears in
    Notepad* true. Putting this column on `Note` instead would make
    `notes` import `meetings`, and a cycle between two feature apps is the
    thing `lifepilot_api/` exists to prevent.

    So the dependency keeps pointing the way it already does, and the
    Notepad stays a place that knows nothing about meetings — which is
    also what lets a note made from a meeting use every folder, tag,
    attachment and search the Notepad already has, with no special case.

    ## Uniqueness is the duplicate prevention

    `(recording, keep, source_segment)` is unique, and that triple is
    exactly *the same thing saved twice*:

    - the **summary** of a meeting is one thing, so saving it again finds
      the row and updates the note rather than making a second one;
    - an **excerpt** is identified by the segment it starts at, so two
      taps on the same line are one note and two taps on two lines are
      two;
    - `source_segment` is null for everything that is about the whole
      meeting, and a null does not collide in either engine — which is why
      `keep` carries the distinction rather than the nullable column.

    A retry is therefore safe without an idempotency key, which is the
    same answer `MinutesApprove` reached: the second call returns the
    same note.

    ## No owner column

    It reaches one through `recording`, which is section 7.1's division.
    The API checks the **note** belongs to the same account before writing
    a row, which is `NoteDocument`'s rule: a note of mine linked to a
    meeting of somebody else's would be a leak with a legitimate-looking
    row behind it.
    """

    recording = models.ForeignKey(
        Recording,
        on_delete=models.CASCADE,
        related_name="notes_made",
        db_index=True,
    )

    note = models.ForeignKey(
        "notes.Note",
        on_delete=models.CASCADE,
        related_name="from_meeting",
        db_index=True,
    )

    #: Which of `minutes.KEEPS` this note holds.
    keep = models.CharField(
        max_length=16,
        choices=[(one, one) for one in minutes_rules.KEEPS],
    )

    #: Where an excerpt starts. Null for a note about the whole meeting.
    #:
    #: `SET_NULL` and not `RESTRICT`: unlike a minutes item, a note is not
    #: *evidence* — it is somebody's own writing, which happens to have
    #: been started from a line. A segment going away should not take
    #: their note with it, and should not refuse to go.
    source_segment = models.ForeignKey(
        TranscriptSegment,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="notes_made",
    )

    created_at = models.DateTimeField(default=timezone.now)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["recording", "keep", "source_segment"],
                name="one_note_per_thing_saved",
            )
        ]
        indexes = [models.Index(fields=["recording", "keep"])]

    def __str__(self) -> str:  # pragma: no cover - admin convenience
        return f"{self.keep} of recording {self.recording_id}"


class MinutesItem(models.Model):
    """One decision, action or risk — and the segment it came from.

    ## `source_segment` is the whole point of this table

    It is what makes an extracted item **checkable**: the reviewer taps it
    and hears the sentence it came from. The assistant's rule — *a
    provider may word figures it was given and may not introduce one* —
    becomes here *a provider may summarise segments it was given, and
    every extracted item points at one*.

    So the column is **not nullable**, and nothing writes a row without
    it: `meetings.minutes.resolve` drops an item whose citation is missing
    or outside the transcript before it ever reaches this table. An item
    with no evidence behind it would be the one row a reader cannot check
    and cannot tell apart from the ones they can, which makes it worse
    than no item at all.

    `RESTRICT` on that key, and it is deliberate: a segment that an item
    cites cannot be deleted while the item exists. Nothing in the product
    deletes a segment today, and if something ever does, this is the
    database refusing to leave a citation pointing at nothing rather than
    a bug somebody finds in a review screen.

    It was `PROTECT` from Stage 10 until Stage 34, and that was wrong in
    a way nothing noticed for twenty-four stages. Django's `PROTECT`
    raises **even when the citing row is itself being deleted in the same
    operation** — so deleting the recording, which cascades to the
    transcript, its segments, the minutes and these items, raised
    `ProtectedError` instead. Which meant:

    * `retention.purge_account` **could not delete an account** that had
      ever drafted minutes — strategy §7's whole point;
    * `sweep_retention` died on the first soft-deleted recording with
      minutes, taking every other account's retention down with it.

    `RESTRICT` is the one that says *"not while it is cited, unless the
    citation is going too"*, which is the rule this docstring always
    meant. See `docs/RELEASE_1_PHASE_2_STAGE_34.md`.

    ## No owner column

    It reaches one through `minutes`, which is section 7.1's division —
    and unlike `Minutes` it has no reason of its own to hold one, because
    nothing is ever filed under an item.
    """

    minutes = models.ForeignKey(
        Minutes,
        on_delete=models.CASCADE,
        related_name="items",
        db_index=True,
    )

    kind = models.CharField(
        max_length=16, choices=[(one, one) for one in minutes_rules.KINDS]
    )

    #: The statement itself, **encrypted** (Stage 15). Read through
    #: `meetings.encrypted.statement`.
    #:
    #: The ceiling that `max_length` used to enforce is enforced before
    #: encryption instead, by `minutes.resolve` and
    #: `rules.edited_item_text` — a cipher's length is not its text's, so
    #: a database constraint on it would have been a constraint on
    #: nothing.
    text_cipher = models.BinaryField(blank=True, default=b"")
    text_key_id = models.CharField(max_length=16, blank=True)

    #: In the clear for rows written before Stage 15, and empty since.
    text = models.CharField(
        max_length=minutes_rules.MAX_ITEM_CHARACTERS, blank=True
    )

    #: A name **as spoken in the meeting**, never an account. Nothing in
    #: this product tries to resolve one: *"Juma"* in a meeting is a name
    #: somebody said, and turning it into a user id would be the server
    #: deciding which Juma — and being wrong about that in a document
    #: people act on is worse than leaving it as written.
    #: **Encrypted** since Stage 15, through
    #: `meetings.encrypted.responsible`: a name the meeting said out loud
    #: is personal data about somebody who may never have used this
    #: product, which makes it the one field here that is not even the
    #: account's own information.
    responsible_cipher = models.BinaryField(blank=True, default=b"")
    responsible_key_id = models.CharField(max_length=16, blank=True)

    #: In the clear for rows written before Stage 15, and empty since.
    responsible_name = models.CharField(
        max_length=minutes_rules.MAX_RESPONSIBLE_NAME, blank=True
    )

    #: A date, not a timestamp: *"by Friday"* is a day.
    due_on = models.DateField(null=True, blank=True)

    #: The description under the title, **encrypted**. Read through
    #: `meetings.encrypted.detail`.
    #:
    #: Release 2 Phase Q. §4 asks a decision for a title *and* a
    #: description, so `text` is the title — the sentence the meeting said
    #: — and this is the paragraph under it. Empty is the ordinary case:
    #: the extractive provider writes none, because it composes no prose.
    detail_cipher = models.BinaryField(blank=True, default=b"")
    detail_key_id = models.CharField(max_length=16, blank=True)

    #: Never in the clear, for `Minutes.summary`'s reason.
    detail = models.TextField(blank=True)

    #: What this item is filed under, **encrypted**. Read through
    #: `meetings.encrypted.topic`.
    #:
    #: §4's *related topic*, and a **label rather than a key**: it holds
    #: the text of the topic item it belongs under. A foreign key from one
    #: row of this table to another would be a cycle waiting to be drawn,
    #: and it would strand every item beneath a topic somebody renamed.
    #:
    #: Encrypted like everything else here, because a heading is words the
    #: meeting said: *"Disciplinary hearing"* as a topic label says as
    #: much about a room as the sentences under it.
    topic_cipher = models.BinaryField(blank=True, default=b"")
    topic_key_id = models.CharField(max_length=16, blank=True)

    #: Never in the clear, for `Minutes.summary`'s reason.
    topic = models.CharField(
        max_length=minutes_rules.MAX_TOPIC_CHARACTERS, blank=True
    )

    #: How much it matters, where anybody has said. §5, *where supported*.
    #:
    #: **No provider may set this** — `minutes.resolve` drops a priority a
    #: draft arrives with — so a value other than the default here was put
    #: there by the owner. In the clear, deliberately: it is a word from a
    #: closed list and holds nothing anybody said.
    priority = models.CharField(
        max_length=8,
        choices=[(one, one) for one in minutes_rules.PRIORITIES],
        default=minutes_rules.DEFAULT_PRIORITY,
    )

    #: Whether a person has checked this item, §4 and §5's *review
    #: status*.
    #:
    #: **A different question from `state`**, which is what happened to the
    #: thing the item describes. An action nobody has verified and an
    #: action nobody has started are both `open`, and telling AI output
    #: that has been checked from AI output that has not is the whole of
    #: §11.
    #:
    #: `rejected` is kept rather than deleted, for `dropped`'s reason one
    #: level up: an item a model invented and a person struck out is
    #: evidence about the model, and how often that happens is the figure
    #: that decides whether a provider is fit to use.
    review = models.CharField(
        max_length=12,
        choices=[(one, one) for one in minutes_rules.REVIEWS],
        default=minutes_rules.DEFAULT_REVIEW,
        db_index=True,
    )

    state = models.CharField(
        max_length=16,
        choices=[(one, one) for one in minutes_rules.STATES],
        default=minutes_rules.OPEN,
    )

    #: The evidence. Required — see the class docstring, which explains
    #: why this is `RESTRICT` and not `PROTECT`.
    source_segment = models.ForeignKey(
        TranscriptSegment,
        on_delete=models.RESTRICT,
        related_name="cited_by",
        db_index=True,
    )

    #: Reading order within its kind, assigned by the server from the
    #: order the provider found them in — which for a transcript is the
    #: order they were said in.
    index = models.PositiveIntegerField(default=0)

    #: Whether a person has corrected this one, shown for the same reason
    #: `TranscriptSegment.is_edited` is: a reader deciding whether to
    #: trust a line is entitled to know whether a human or a model wrote
    #: it.
    is_edited = models.BooleanField(default=False)

    created_at = models.DateTimeField(default=timezone.now)

    class Meta:
        indexes = [
            models.Index(fields=["minutes", "kind", "index"]),
        ]
        ordering = ["kind", "index", "id"]

    def __str__(self) -> str:
        return f"{self.kind} #{self.pk}"


class RevisionSource(models.TextChoices):
    """Who wrote one version of a segment.

    Two values and no third. `MACHINE` is whatever provider produced the
    transcript, `PERSON` is the owner correcting it, and there is no
    `imported` or `unknown` because every revision this product writes is
    written by one of those two at a moment it knows about.
    """

    MACHINE = "machine", "Transcribed"
    PERSON = "person", "Corrected by the owner"


class SegmentRevision(models.Model):
    """One version of one segment's words.

    Release 2 Phase M, section 6: *the original machine-generated
    transcript* **and** *user-edited transcript versions*. Before this,
    `TranscriptSegment.text_cipher` was overwritten by an edit and
    `is_edited` was set -- so the product could say a sentence had been
    changed and could not say what it used to be.

    ## Revision zero is always the machine's

    The first edit writes **two** rows: revision 0 holding what the
    provider said, then revision 1 holding the correction. That ordering
    is what makes the original recoverable from a transcript somebody has
    already edited, and `revisions.record` is the only thing that writes
    either.

    A segment nobody has touched has **no** rows here, which is
    deliberate: a revision table carrying one row per segment for every
    transcript would double the largest table in the product to say
    nothing. The current text lives on the segment, where every read path
    already looks.

    ## No owner column

    It reaches one through `segment -> transcript -> recording`, which is
    `Transcript`'s own arrangement and for the same reason.
    """

    segment = models.ForeignKey(
        TranscriptSegment,
        on_delete=models.CASCADE,
        related_name="revisions",
        db_index=True,
    )

    #: Contiguous from zero within a segment. Zero is the machine's.
    index = models.PositiveIntegerField()

    source = models.CharField(
        max_length=16,
        choices=RevisionSource.choices,
        default=RevisionSource.PERSON,
    )

    #: What this version said, **encrypted** -- the same envelope the
    #: segment itself uses (Stage 15, risk R49). A history of a meeting's
    #: words is still a meeting's words, and storing the old version in
    #: the clear beside an encrypted current one would be the hole the
    #: encryption exists to close.
    text_cipher = models.BinaryField(blank=True, default=b"")
    text_key_id = models.CharField(max_length=16, blank=True)

    created_at = models.DateTimeField(default=timezone.now)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["segment", "index"],
                name="meetings_revision_index_unique",
            )
        ]
        indexes = [models.Index(fields=["segment", "index"])]
        ordering = ["index"]

    def __str__(self) -> str:
        return f"revision {self.index} of segment {self.segment_id}"


class SpeakerAlias(models.Model):
    """A name the owner gives one of the voices in their own meeting.

    Release 2 Phase M, section 7's *managing speakers*, and the boundary
    it sits on is the thing to understand before touching it.

    ## This is naming, not identification

    A provider returns `Speaker 1`. Nothing in this product works out who
    `Speaker 1` is -- `limits.MAX_SPEAKER_LABEL` has said so since Stage
    9, because a voice is biometric data and matching one to a person is
    a different product with a different assessment behind it. This table
    does not change that. It records the owner **telling** us that the
    first voice in their meeting was Asha, which is a fact they already
    had and we never derive.

    Three things follow, and all three are enforced rather than intended:

    - The alias is scoped to **one recording**. A name given in Monday's
      meeting does not travel to Tuesday's, because `Speaker 1` in two
      recordings is two unrelated labels -- the provider numbers voices
      per session, and carrying a name across would be the matching this
      product refuses to do.
    - Nothing writes a row here except the owner. There is no inference,
      no suggestion from a previous meeting and no cross-meeting lookup.
    - The name is **encrypted**, like `MinutesItem.responsible_name` and
      for the same reason: it is a person's name, and often a person who
      is not the account holder.
    """

    recording = models.ForeignKey(
        Recording,
        on_delete=models.CASCADE,
        related_name="speaker_aliases",
        db_index=True,
    )

    #: The provider's own label -- `1`, `S2`, `Speaker 3`. Stored exactly
    #: as the segments carry it, because that is the join.
    label = models.CharField(max_length=limits.MAX_SPEAKER_LABEL)

    #: What the owner calls that voice, **encrypted**. Read through
    #: `meetings.encrypted.speaker`.
    name_cipher = models.BinaryField(blank=True, default=b"")
    name_key_id = models.CharField(max_length=16, blank=True)

    created_at = models.DateTimeField(default=timezone.now)
    updated_at = models.DateTimeField(default=timezone.now)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["recording", "label"],
                name="meetings_speaker_alias_unique",
            )
        ]
        indexes = [models.Index(fields=["recording", "label"])]
        ordering = ["label"]

    def __str__(self) -> str:
        return f"{self.label} in recording {self.recording_id}"


class LiveState(models.TextChoices):
    """How far a live transcription session got.

    Section 5 asks that transcription requests and their statuses be
    tracked, and a live session is the one request this server starts and
    does not carry out -- the audio goes from the device straight to the
    provider. So these states are what the server can honestly know:
    that it issued a key, that the client said it was streaming, and how
    it ended.
    """

    #: A key was minted. Whether the client ever connected is not known.
    REQUESTED = "requested", "Key issued"

    #: The client reported that audio is flowing.
    STREAMING = "streaming", "Streaming"

    #: The client handed back a transcript and it was stored.
    FINISHED = "finished", "Finished"

    #: The client reported a failure, or finalised nothing.
    FAILED = "failed", "Failed"

    #: Neither finished nor failed before the key's life ran out. Written
    #: by the sweep, never by a request -- a session nobody closed is the
    #: ordinary consequence of an app being killed mid-meeting.
    EXPIRED = "expired", "Abandoned"

    @classmethod
    def open_states(cls) -> tuple[str, ...]:
        """The two a sweep may still expire."""
        return (cls.REQUESTED, cls.STREAMING)


class LiveSession(models.Model):
    """One live transcription session, as everything except the key.

    Release 2 Phase M, section 5. The device streams its audio directly to
    the provider under a short-lived key this server mints, so what lives
    here is the record of *having asked* -- who, for which meeting, when,
    for how long, and how it ended.

    ## There is no key column, and there must never be one

    The temporary key is returned to the client once and never written
    down. A column holding it would be a column that turns one database
    read into provider credentials, and the whole reason the key is
    temporary, single-use and session-capped is that it is not worth
    stealing. Storing it would undo all three.

    `client_reference_id` is what ties a row here to the provider's own
    usage log, and it is an opaque identifier this server generates --
    never the owner's address, and never anything that says what the
    meeting was about.

    ## An owner column, unlike the rest of this module

    `Transcript` and the two tables above reach an owner through their
    recording. This one carries its own, because the daily allowance is
    counted from it the way `_transcriptions_today` counts jobs -- a
    question about an account, asked without a recording in hand.
    """

    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="live_sessions",
        db_index=True,
    )

    recording = models.ForeignKey(
        Recording,
        on_delete=models.CASCADE,
        related_name="live_sessions",
        db_index=True,
    )

    state = models.CharField(
        max_length=16, choices=LiveState.choices, default=LiveState.REQUESTED
    )

    #: Which engine was asked. Never a key, a URL or a model identifier --
    #: `Transcript.provider`'s rule, for the same reason.
    provider = models.CharField(max_length=40, blank=True)

    #: The provider's own tracking identifier for this request, so a bill
    #: can be reconciled against a row here. Opaque, generated by this
    #: server, and holding nothing about the meeting.
    client_reference_id = models.CharField(max_length=64, blank=True, db_index=True)

    #: When the minted key stops working. The sweep reads this.
    expires_at = models.DateTimeField()

    requested_at = models.DateTimeField(default=timezone.now, db_index=True)
    started_at = models.DateTimeField(null=True, blank=True)
    finished_at = models.DateTimeField(null=True, blank=True)

    #: How much audio the client says it streamed, in milliseconds. A
    #: claim and not a measurement -- the bytes never reached this server
    #: -- which is why it is named for what it is and why the provider's
    #: own usage log is the figure a bill is checked against.
    claimed_audio_ms = models.BigIntegerField(default=0)

    #: How many settled segments the finalise step stored. Zero on a
    #: session that produced nothing, which is a real outcome rather than
    #: a failure: a microphone in a bag streams fine and says nothing.
    segment_count = models.PositiveIntegerField(default=0)

    #: A refusal code where it failed, worded at the edge like every other
    #: one in this product. Never a provider's own error text, which is
    #: English and written for an engineer.
    failure_code = models.CharField(max_length=60, blank=True)

    objects = OwnedManager()
    across_accounts = models.Manager()

    class Meta:
        base_manager_name = "across_accounts"
        default_manager_name = "across_accounts"
        indexes = [
            models.Index(fields=["owner", "-requested_at"]),
            # The expiry sweep's query, across accounts.
            models.Index(fields=["state", "expires_at"]),
        ]

    def __str__(self) -> str:
        return f"live session {self.pk} ({self.state})"

    @property
    def is_open(self) -> bool:
        return self.state in LiveState.open_states()


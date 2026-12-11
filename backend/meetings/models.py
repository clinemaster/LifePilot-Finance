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

    The same three the wallet's files use, and deliberately the same words:
    the two-step ticket is one mechanism (decision D18) and a reviewer
    should not have to learn it twice.
    """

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
        max_length=16, choices=UploadState.choices, default=UploadState.TICKETED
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

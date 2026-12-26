"""A speech recognition session, and the events it produced.

Phase 1 of the shared speech engine, §6 and §7. Two tables, in their own app
rather than in `meetings`, and that placement is the decision the rest of
this module rests on — see `docs/SPEECH_PHASE_1_ASSESSMENT.md` §4. A global
voice capability living inside the meeting recorder is risk R51 and R63
repeated, and this product has paid for that shape twice already.

## What the ORM is allowed to hold, and why this qualifies

`CLAUDE.md`'s rule: the ORM holds **identity, custody and operational
state**, never a financial record and never a computed figure. A
transcription session is operational state in the same sense
`jobs.ProcessingJob` is — one row per slow thing, so *"is it done yet?"* has
one answer — and the events are custody of what somebody said. Nothing here
computes anything.

## There is no credential column, and there must never be one

`meetings.LiveSession` says this and it is just as true here: the temporary
key is handed to the client once and written down nowhere. A column holding
one would turn a single database read into provider credentials and undo
every property that makes a temporary key safe to hand to a phone.

## Session type is a column because the two must not be mixed

§6 says so in those words. A voice-input session is seconds long, has a
ceiling of its own, is counted against its own daily allowance, and is
finished by the speaker stopping; a meeting runs to D72's ninety minutes and
is finished by a person pressing a button. One table with a type column —
rather than two tables — because every field above is the same for both and
the lifecycle is identical; what differs is the ceilings, and those are
functions of the type rather than columns.
"""

from __future__ import annotations

from django.conf import settings
from django.db import models
from django.utils import timezone

from lifepilot_api.ownership import OwnedManager
from meetings import limits


class SessionType(models.TextChoices):
    """What a session is for.

    §6's two values and no others. A third would need a ceiling, an
    allowance and a reason, which is the point of a closed list.
    """

    #: Seconds of somebody dictating. Returns text and nothing else (§10).
    VOICE_INPUT = "voice_input", "Voice input"

    #: A meeting being recorded, up to the ninety minutes D72 permits.
    MEETING_RECORDING = "meeting_recording", "Meeting recording"


class SessionState(models.TextChoices):
    """How far a session got, as §6's eight states.

    `meetings.LiveState` has five of these under different names and is
    deliberately left alone in Phase 1 (the assessment, §5). The four that
    are new here are the ones that make §4's *recover from interruption*
    representable at all: a session that dropped and is being re-established
    had nowhere to be recorded before.

    What the server can honestly know is the limit on all of them. The audio
    goes from the device straight to the provider, so every state after
    `connecting` is **what the client reported**. That is why there is no
    state meaning *the provider is listening*: this server would be
    asserting something it cannot see.
    """

    #: The row exists and no credential has been issued.
    CREATED = "created", "Created"

    #: A credential was issued. Whether the client ever opened the socket is
    #: not known from here.
    CONNECTING = "connecting", "Connecting"

    #: The client reported that audio is flowing.
    ACTIVE = "active", "Active"

    #: The client reported that the connection dropped. Distinct from
    #: `failed` because the words so far are worth keeping and another
    #: credential is worth issuing.
    INTERRUPTED = "interrupted", "Interrupted"

    #: A second credential was issued for the same session after an
    #: interruption. Counted, because a session that reconnects five times
    #: is a session somebody is having a bad time with.
    RECONNECTING = "reconnecting", "Reconnecting"

    #: Finished, with whatever it produced stored.
    COMPLETED = "completed", "Completed"

    #: The client reported a failure, or a credential could not be minted.
    FAILED = "failed", "Failed"

    #: The person stopped it, or the sweep closed one nobody came back to.
    #: Not a failure: a dictation somebody thought better of is the
    #: ordinary case, and calling it a failure would put it in the list of
    #: things that went wrong.
    CANCELLED = "cancelled", "Cancelled"

    @classmethod
    def open_states(cls) -> tuple[str, ...]:
        """The states a session may still move out of.

        What the expiry sweep looks for, and what `is_open` reports.
        `interrupted` is in here: a session waiting to be reconnected is
        open, which is the whole reason it is not `failed`.
        """
        return (cls.CREATED, cls.CONNECTING, cls.ACTIVE, cls.INTERRUPTED, cls.RECONNECTING)

    @classmethod
    def settled_states(cls) -> tuple[str, ...]:
        """The three a session never leaves."""
        return (cls.COMPLETED, cls.FAILED, cls.CANCELLED)


class TranscriptionState(models.TextChoices):
    """Whether there is text, which is not whether there is a connection.

    §6 asks for a session status *and* a transcription status, and they are
    genuinely two questions: a session can be `active` with nothing said
    into it, and `completed` having produced one word or four hundred. A
    microphone in a bag streams perfectly and says nothing.
    """

    #: Nothing has arrived.
    PENDING = "pending", "Waiting"

    #: Something has arrived and some of it is still provisional.
    PARTIAL = "partial", "In progress"

    #: Everything stored has settled.
    SETTLED = "settled", "Final"

    #: The session ended and nothing was ever said.
    EMPTY = "empty", "Nothing spoken"

    #: Text could not be stored — a server with no field keys, most likely.
    FAILED = "failed", "Failed"


class SpeechSession(models.Model):
    """One speech recognition session, as everything except the credential.

    An owner column of its own, like `meetings.LiveSession` and unlike the
    rest of that module: the daily allowance is counted from these rows,
    which is a question about an account asked with no other record in hand.
    """

    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="speech_sessions",
        db_index=True,
    )

    session_type = models.CharField(
        max_length=20,
        choices=SessionType.choices,
        default=SessionType.VOICE_INPUT,
        db_index=True,
    )

    state = models.CharField(
        max_length=16, choices=SessionState.choices, default=SessionState.CREATED
    )

    transcription_state = models.CharField(
        max_length=16,
        choices=TranscriptionState.choices,
        default=TranscriptionState.PENDING,
    )

    #: Which engine was asked. Never a key, a URL or a model identifier --
    #: `Transcript.provider`'s rule.
    provider = models.CharField(max_length=40, blank=True)

    #: What the owner said the language would be: `en`, `sw`, `mixed` or
    #: `unknown`, from `meetings.languages`. Four values and not two,
    #: because meetings in Dar es Salaam are held in both at once -- and
    #: `unknown` is the default, so the common Kiswahili case is not the one
    #: that needs configuring.
    language_hint = models.CharField(max_length=10, blank=True)

    #: What the provider reported finding, which is allowed to disagree with
    #: the hint. A transcript saying `sw` for a session hinted `en` is
    #: information rather than an error: the hint was a guess and the audio
    #: is the evidence.
    detected_language = models.CharField(max_length=10, blank=True)

    #: The provider's own tracking identifier, so a bill can be reconciled
    #: against a row here. Opaque, generated by this server, and holding
    #: nothing about what was said.
    client_reference_id = models.CharField(max_length=64, blank=True, db_index=True)

    #: When the issued credential stops working. Null until one is issued --
    #: a `created` session has nothing to expire.
    expires_at = models.DateTimeField(null=True, blank=True)

    created_at = models.DateTimeField(default=timezone.now, db_index=True)
    started_at = models.DateTimeField(null=True, blank=True)
    ended_at = models.DateTimeField(null=True, blank=True)

    #: How much audio the client says it streamed. A **claim**, named for
    #: what it is: the bytes never reached this server, so the figure a bill
    #: is checked against is the provider's own usage log.
    claimed_audio_ms = models.BigIntegerField(default=0)

    #: How many credentials this session has needed. One for an ordinary
    #: session; more means it was interrupted and resumed.
    credential_count = models.PositiveIntegerField(default=0)

    #: How many times the client reported losing the connection.
    interruption_count = models.PositiveIntegerField(default=0)

    #: Events stored, and how many of them have settled. Counters rather
    #: than a query, because a session list is one row per session and
    #: counting events per row would be a query per row.
    event_count = models.PositiveIntegerField(default=0)
    final_event_count = models.PositiveIntegerField(default=0)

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
            models.Index(fields=["owner", "-created_at"]),
            # The expiry sweep's query, across accounts.
            models.Index(fields=["state", "expires_at"]),
            # The allowance count, which is per type and per day.
            models.Index(fields=["owner", "session_type", "created_at"]),
        ]

    def __str__(self) -> str:
        return f"speech session {self.pk} ({self.session_type}, {self.state})"

    @property
    def is_open(self) -> bool:
        return self.state in SessionState.open_states()

    @property
    def duration_ms(self) -> int:
        """How long the session was open, which is not how much was said.

        Measured from the two timestamps this server wrote itself, so it is
        a fact rather than a claim -- unlike `claimed_audio_ms` beside it.
        Zero while a session is still running.
        """
        if not self.started_at or not self.ended_at:
            return 0
        return max(0, int((self.ended_at - self.started_at).total_seconds() * 1000))


class TranscriptEvent(models.Model):
    """One stretch of speech, as §7's event.

    ## The sequence is the contract

    `sequence` is contiguous from zero within a session and is assigned by
    `speech.events.reconcile`, never by a client -- a client that chose its
    own could skip, repeat or reorder them, and the sequence is the thing
    §7 asks a consumer to reconcile against. The uniqueness constraint
    below is duplicate prevention in the **schema**, so a race between two
    frames cannot produce two events at one position whatever the
    application layer believes.

    ## Provisional rows exist and are replaced

    A row with `is_final` false is the provider's current guess at the tail.
    It is stored so that a client reconnecting mid-sentence can be told what
    the server has, and it is retired wholesale when the next frame arrives.
    A row with `is_final` true is never rewritten by anything: that is §7's
    *preserve finalized transcript segments*, and it is enforced in
    `events.py` rather than asked for politely.
    """

    session = models.ForeignKey(
        SpeechSession,
        on_delete=models.CASCADE,
        related_name="events",
        db_index=True,
    )

    sequence = models.PositiveIntegerField()

    #: Milliseconds from the start of the session's audio. Integers in a
    #: named unit, per Rule 2's discipline.
    start_ms = models.PositiveIntegerField(default=0)
    end_ms = models.PositiveIntegerField(default=0)

    #: What was said, **encrypted**. Phase 2 Stage 15 settled this for a
    #: meeting's transcript and the argument is the same for a dictated
    #: sentence: it is somebody's own words, and nothing searches it. Read
    #: it through `speech.stored.said`, never off the model.
    text_cipher = models.BinaryField(blank=True, default=b"")
    text_key_id = models.CharField(max_length=16, blank=True)

    #: `1`, `S2`, or blank where the provider cannot tell voices apart. An
    #: identifier and never a person -- `meetings/limits.py` has said since
    #: Stage 9 that nothing here works out *who* a voice belongs to.
    speaker = models.CharField(max_length=limits.MAX_SPEAKER_LABEL, blank=True)

    #: Whether the words have settled and will not change again.
    is_final = models.BooleanField(default=False, db_index=True)

    #: What the provider said this stretch was in, where it says per event.
    language = models.CharField(max_length=10, blank=True)

    #: The provider's own confidence, where it reports one. Never shown as a
    #: figure anybody acts on: it is a property of a model's guess, not of
    #: what was said. Null where the provider said nothing about it, which
    #: a reader must be able to tell from a confident zero.
    confidence = models.FloatField(null=True, blank=True)

    created_at = models.DateTimeField(default=timezone.now)

    # No owner column and no `OwnedManager`, which is
    # `meetings.TranscriptSegment`'s arrangement and for its reason: an
    # event is reached through its session, the session carries the owner,
    # and a second owner column would be a second thing to keep in step.
    # Every read in `sessions.py` starts from a session that was already
    # scoped, and `tests/test_isolation.py` walks the models to check that
    # anything which *does* carry an owner is managed.

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["session", "sequence"],
                name="speech_event_sequence_unique",
            )
        ]
        indexes = [
            models.Index(fields=["session", "sequence"]),
        ]
        ordering = ["sequence"]

    def __str__(self) -> str:
        return f"[{self.sequence}] {self.start_ms}-{self.end_ms}"

    @property
    def duration_ms(self) -> int:
        return max(0, self.end_ms - self.start_ms)

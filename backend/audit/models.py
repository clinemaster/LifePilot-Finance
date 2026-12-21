"""What happened to somebody's records, and who did it.

Strategy §3 lists `audit` as a backend module and §7 requires audit logging
with *"no sensitive information in application logs"*. Neither existed
before Phase 1B step 7: a grep for `audit` across `src/` and `backend/`
returned nothing, which `RELEASE_1_PHASE_1_REVIEW.md` §11.7 recorded as a
finding.

## The question this table exists to answer

**"Who opened my shared passport?"**

That is a question users will actually ask, and it cannot be answered
retrospectively — an event not recorded when it happened is gone. Which is
why a minimal version is built now, two releases before the Smart Wallet
feature that makes it urgent, rather than after.

## What a row may contain, and what it may never

A row is: an **event type** from a closed list, the **account** it concerns,
*optionally* what it was about as a kind and an id, *optionally* where the
request came from, and when.

**There is no free-text field, and that is the design.** A `details` or
`metadata` column is where somebody eventually puts a document number, a
transaction amount, an OCR excerpt or a filename — and an audit trail that
accumulates the data it is auditing is a second copy of the thing that
needed protecting. Strategy §7's "no sensitive information in logs" is
easier to keep as a schema than as a habit.

So: no amounts, no document numbers, no file contents, no titles, no
descriptions. The `target_id` is a row id, which is meaningless without the
row it points at — and the row is already protected by everything in step 5.

## Append-only

`save()` refuses to rewrite an existing row and there is no update or delete
API. An audit trail that can be edited answers a different question from the
one it was built for.

Rows are removed in exactly one circumstance: the account they belong to is
deleted, because strategy §7 promises deletion and an audit trail is not an
exception to it. That is `forget_everything_for`.

## Not a replacement for logging

`logging` still gets the operational detail — a rejected credential, a
provider that timed out — and still never gets a token or an address. This
table is narrower and more durable: the handful of events a **user** has a
right to see about their own account.
"""

from __future__ import annotations

from django.conf import settings
from django.db import models
from django.utils import timezone


class Event(models.TextChoices):
    """Every event that may be recorded. A closed list on purpose.

    A free string here would drift into a second vocabulary, and a report
    built on it would quietly miss whatever the newest spelling was.

    The ones marked *(not yet raised)* have no caller until the feature
    that causes them exists. They are named now because naming them is the
    cheap part, and because a reviewer should be able to see the intended
    shape of the trail rather than infer it from three entries.
    """

    SIGNED_IN = "signed_in", "Signed in"
    SIGN_IN_REFUSED = "sign_in_refused", "Sign-in refused"
    ACCOUNT_CREATED = "account_created", "Account created"

    # Smart Wallet. Named in step 7 before the feature existed; **raised as
    # of Phase 2 Stage 2**, except the three share events, which wait for
    # the sharing endpoints in Stage 4.
    DOCUMENT_CREATED = "document_created", "Document created"
    DOCUMENT_UPDATED = "document_updated", "Document changed"
    DOCUMENT_REVEALED = "document_revealed", "Document number revealed"
    DOCUMENT_DELETED = "document_deleted", "Document deleted"

    #: A link to a scan was issued. Worth its own event rather than
    #: folding into `revealed`: the number and the image are different
    #: things to lose, and an owner asking "what has been taken out of my
    #: wallet" means both.
    #:
    #: **The moment is the issuing, not the fetch**, and the label says so
    #: since Stage 36 (risk R77). It said *"Document file downloaded"*,
    #: which was the wrong half of the truth: `documents.py` records this
    #: when it hands out a signed URL, and the fetch that follows goes
    #: straight to the store. With the local provider it reaches
    #: `api/files.py` a moment later and could have been recorded there;
    #: with an object store it never touches this server at all, so
    #: issuing is the only moment any deployment can record. The honest
    #: fix was the name, not the moment — and the capability is arguably
    #: the thing worth recording anyway: a link, once issued, is five
    #: minutes of access to somebody's identity document.
    DOCUMENT_DOWNLOADED = "document_downloaded", "Scan link issued"

    # Release 2 Phase I. Eight, because a financial position is the one
    # part of this product where somebody checking their own books needs
    # to see that a figure changed and who changed it. A valuation and an
    # adjustment are separate from an update for that reason: one moves
    # money, the other moves a label.
    POSITION_ACCOUNT_CREATED = "position_account_created", "Account opened"
    POSITION_ACCOUNT_UPDATED = "position_account_updated", "Account changed"
    POSITION_ASSET_CREATED = "position_asset_created", "Asset recorded"
    POSITION_ASSET_UPDATED = "position_asset_updated", "Asset changed"
    POSITION_ASSET_REVALUED = "position_asset_revalued", "Asset revalued"
    POSITION_LIABILITY_CREATED = "position_liability_created", "Debt recorded"
    POSITION_LIABILITY_UPDATED = "position_liability_updated", "Debt changed"
    POSITION_LIABILITY_ADJUSTED = "position_liability_adjusted", "Debt balance adjusted"
    POSITION_OPENING_RECORDED = "position_opening_recorded", "Opening balance recorded"
    POSITION_ENTRY_REVERSED = "position_entry_reversed", "Entry reversed"
    # Release 2 Phase J. Recording a rate is a thing that changes what a
    # converted report says, so it belongs on the trail -- and removing
    # one is the only destructive act in this feature, which is exactly
    # the kind this column exists to remember.
    POSITION_RATE_RECORDED = "position_rate_recorded", "Exchange rate recorded"
    POSITION_RATE_REMOVED = "position_rate_removed", "Exchange rate removed"
    # Release 2 Phase L, §10. Changing money between two of your own
    # currencies moves two accounts and leaves a realised exchange
    # difference behind, which is exactly the kind of event a reader of
    # their own trail would want to find again.
    POSITION_EXCHANGED = "position_exchanged", "Currency exchanged"
    # Release 2 Phase K. Exporting a statement hands a document holding
    # every figure at once to whoever receives it, which is the same
    # reason `export_downloaded` is on the trail -- and saving one is the
    # act §9 is about.
    STATEMENT_EXPORTED = "statement_exported", "Statement exported"
    STATEMENT_SAVED = "statement_saved", "Statement saved"
    STATEMENT_REMOVED = "statement_removed", "Saved statement removed"
    SHARE_CREATED = "share_created", "Share link created"
    SHARE_RESOLVED = "share_resolved", "Share link opened"
    SHARE_REVOKED = "share_revoked", "Share link revoked"

    # Notepad. Phase 2 Stage 6.
    #
    # A **saved** note is an event; an autosaved draft is not. A draft is a
    # keystroke batch — the client sends one every few seconds while
    # somebody types — and auditing those would fill the trail with the one
    # thing it is least able to say anything useful about, and bury the
    # entries that matter. See `api/notes_views.py`.
    NOTE_CREATED = "note_created", "Note created"
    NOTE_UPDATED = "note_updated", "Note changed"
    NOTE_DELETED = "note_deleted", "Note deleted"
    NOTE_RESTORED = "note_restored", "Note restored"

    #: Attaching a document to a note is a link between two things the
    #: owner cares about separately, so it is worth saying which.
    NOTE_DOCUMENT_ATTACHED = "note_document_attached", "Document attached to a note"
    NOTE_DOCUMENT_DETACHED = "note_document_detached", "Document removed from a note"

    FOLDER_CREATED = "folder_created", "Folder created"
    FOLDER_UPDATED = "folder_updated", "Folder changed"
    FOLDER_DELETED = "folder_deleted", "Folder deleted"

    # Smart Meeting Recorder. Phase 2 Stage 9.
    #
    # Every one of these is raised, and the first is the one this trail
    # exists for in Module C: a recording is a record of other people's
    # voices, and *when it was created and on what acknowledgement* is the
    # thing somebody may later need to show. There is deliberately no
    # event for a consent notice being *declined* — a declined recording
    # is a recording that does not exist, so there is no row to audit.
    RECORDING_CREATED = "recording_created", "Recording created"
    RECORDING_UPDATED = "recording_updated", "Recording changed"
    RECORDING_DELETED = "recording_deleted", "Recording deleted"

    #: The audio was fetched. Its own event rather than folded into
    #: `updated`, for the reason `DOCUMENT_DOWNLOADED` is its own: an
    #: owner asking "what has been taken out of my account" means the
    #: bytes as well as the row.
    #: The same correction as `DOCUMENT_DOWNLOADED` and for the same
    #: reason (Stage 36): `recordings.py` records this when it issues the
    #: signed audio URL, and with an object store the fetch never reaches
    #: this server. The link is the capability; the label names it.
    RECORDING_DOWNLOADED = "recording_downloaded", "Audio link issued"

    #: Transcription was asked for. The most expensive operation in the
    #: product and the one that sends the most sensitive content to
    #: whatever is configured to listen, so *that it was asked for* is
    #: auditable even though the words never are.
    TRANSCRIPTION_REQUESTED = "transcription_requested", "Transcription requested"

    #: A person corrected a segment. The transcript is evidence, and an
    #: edited transcript is evidence somebody changed — which a reader
    #: comparing it against the audio is entitled to know happened.
    TRANSCRIPT_EDITED = "transcript_edited", "Transcript edited"

    # Live transcription. Release 2 Phase M.
    #
    #: A credential was issued to a device.
    #:
    #: Its own event rather than a second `transcription_requested`, and
    #: the distinction is the whole reason this one exists. Every other
    #: expensive operation in this product is *asked for* here and
    #: *carried out* here; this one hands a key to a phone, which then
    #: streams a room full of people's voices straight to a third party
    #: without passing through this server at all.
    #:
    #: So the audit answer to *"when did audio leave my account"* depends
    #: on this row, and on nothing else — there is no job, no stored file
    #: and no provider call to infer it from.
    LIVE_TRANSCRIPTION_STARTED = (
        "live_transcription_started",
        "Live transcription started",
    )

    #: The owner put a name to one of the voices in their own meeting.
    #:
    #: Auditable because it is the one place this product holds a name for
    #: a person who may never have used it, attached to a recording of
    #: them speaking — the same reason `MinutesItem.responsible_name` is
    #: encrypted. The name itself is **not** in the entry: there is no
    #: free-text column, which is the oldest rule this table has.
    SPEAKER_NAMED = "speaker_named", "Speaker named"

    # Minutes. Phase 2 Stage 10.
    #
    #: Drafting was asked for. The operation that hands a whole meeting's
    #: words to whatever is configured to read them, so *that it was asked
    #: for* is auditable even though the words never are.
    MINUTES_REQUESTED = "minutes_requested", "Minutes drafting requested"

    MINUTES_EDITED = "minutes_edited", "Minutes edited"

    #: Somebody signed the minutes off, and a note was made from them.
    #: The most consequential event in Module C: after this, what the
    #: document says is what the meeting decided, as far as anybody
    #: reading it later is concerned.
    MINUTES_APPROVED = "minutes_approved", "Minutes approved"

    #: The record left the account as a file. Its own event for the reason
    #: `RECORDING_DOWNLOADED` is its own: an owner asking *"what has been
    #: taken out of my account"* means the document as well as the row —
    #: and an exported set of minutes is the thing most likely to be
    #: forwarded to somebody who was not in the room.
    MINUTES_EXPORTED = "minutes_exported", "Meeting record exported"

    # Strategy §7, data rights. Raised from Phase 2 Stage 13, which built
    # them — the comment here said "not yet raised" for twelve stages.
    EXPORT_REQUESTED = "export_requested", "Data export requested"

    #: Fetching one, which is a separate act from asking for it: the
    #: export is the most sensitive single object this product makes, and
    #: *when was a copy of everything taken* is a question its owner may
    #: want answered later.
    EXPORT_DOWNLOADED = "export_downloaded", "Data export downloaded"

    DELETION_REQUESTED = "deletion_requested", "Account deletion requested"

    #: Changing one's mind inside the grace window. Worth a row for the
    #: same reason the request is: between them they are the record that
    #: the account was never actually deleted.
    DELETION_CANCELLED = "deletion_cancelled", "Account deletion cancelled"

    # Release 2 Phase C. The directive asks for auditability of
    # *generated and modified* transactions, which is the last two; the
    # first three are the record of the schedule itself that section 3
    # asks be maintained.
    #
    # Pausing and resuming are `RECURRING_UPDATED`: both are edits to a
    # status field, and this table has no free-text column to say which
    # way -- deliberately, because a `details` field is where somebody
    # eventually puts an amount.
    RECURRING_CREATED = "recurring_created", "Repeating entry created"
    RECURRING_UPDATED = "recurring_updated", "Repeating entry changed"
    RECURRING_CANCELLED = "recurring_cancelled", "Repeating entry cancelled"
    RECURRING_GENERATED = "recurring_generated", "Scheduled entries recorded"
    TRANSACTION_CONFIRMED = "transaction_confirmed", "Transaction confirmed"
    TRANSACTION_UNCONFIRMED = (
        "transaction_unconfirmed",
        "Transaction marked unconfirmed",
    )

    # Release 2 Phase E2, and one event rather than three.
    #
    # Creating or deleting a category of one's own is not on this trail,
    # for the reason a transaction and a budget are not: it changes no
    # record. Deleting one that rows point at **does** — it rewrites
    # `transactions`, `budget_plans`, `recurring_schedules` and
    # `categorization_rules` in a single operation, which is the largest
    # bulk edit to somebody's financial records anywhere outside the
    # account purge. So the row is written when something actually moved,
    # and not when nothing did.
    CATEGORY_REFILED = "category_refiled", "Records moved to another category"


class AuditEntry(models.Model):
    """One thing that happened, recorded once and never changed."""

    #: Which account the event concerns. Not a foreign key: an entry has to
    #: survive the row it describes, and a cascade would delete the record
    #: of a deletion. Integrity is the service layer's, as it is for the
    #: engine's `user_id` (step 4, T12).
    user_id = models.BigIntegerField(db_index=True)

    event = models.CharField(max_length=32, choices=Event.choices, db_index=True)

    #: What it was about — `"document"`, `"share"` — and which one. Both
    #: optional, because `signed_in` is about nothing but the account.
    #:
    #: An id, never a name: a title is content, and content does not belong
    #: here (see the module docstring).
    target_kind = models.CharField(max_length=32, blank=True)
    target_id = models.CharField(max_length=64, blank=True)

    #: Where the request came from, when that is the point of the entry —
    #: "somebody opened your shared document" is not an answer without it.
    #:
    #: Kept out of the entries where it is not the point: an address is
    #: personal data, and collecting it for every sign-in to no purpose is
    #: the kind of thing strategy §7 is asking us not to do.
    source_address = models.GenericIPAddressField(null=True, blank=True)

    at = models.DateTimeField(default=timezone.now, db_index=True)

    class Meta:
        indexes = [models.Index(fields=["user_id", "-at"])]
        verbose_name_plural = "audit entries"

    def __str__(self) -> str:
        return f"{self.event} for account {self.user_id} at {self.at.isoformat()}"

    def save(self, *args, **kwargs):
        """Write once.

        An audit trail that can be rewritten answers a different question
        from the one it was built to answer, so an attempt to update an
        existing entry is a bug and is raised as one rather than ignored.
        """
        if self.pk is not None and not self._state.adding:
            raise ValueError("an audit entry cannot be changed once written")
        return super().save(*args, **kwargs)

"""A document somebody keeps, and the files that are it.

Phase 2 Stage 2 — the first feature tables in this project that are not about
money. Decision D67 put them in a Django app rather than in the engine, and
the test for that is byte custody: a document *is* a scan, it needs OCR, it
needs storage, and `src/lifepilot/` is framework-free by Rule 3 and can do
none of it. The engine keeps money.

## Two tables, and why the file is separate from the document

A document is the *thing* — a driving licence, with an expiry date and an
issuing authority. A file is one scan of it, and there can be several: the
front and the back, or a renewed copy beside the old one. Collapsing them
would mean a second row to hold a second photograph of the same licence, with
the expiry date written twice and two places for it to disagree.

## Bytes are not here

Rule 1 of the storage seam (decision D16): a row holds metadata and a
**key**. `document_file.storage_key` is that key, and the bytes are wherever
`LIFEPILOT_STORAGE_PROVIDER` keeps them. A 4 MB scan in a column makes every
backup, query plan and migration worse, and it is the one mistake that is
expensive to undo once a thousand documents are in.

## The number is the sensitive part

Not the scan — the string on the card. `document_number_cipher` holds it
encrypted (decision D76, `lifepilot_api.fieldcrypt`), `document_number_last4`
holds the four digits a list needs to show `••••7781` without decrypting
anything, and `document_number_key_id` is what makes rotation possible. A
document with no number is an ordinary document; the column is not required.

## Soft deletes

`deleted_at`, because `RELEASE_1_PHASE_1_REVIEW.md` §7.1 asks for one
wherever a user can delete something they may want back, and *"someone who
deletes their passport scan by mistake has a worse day than someone who
cannot find it"*. The purge is a scheduled job, which is also what finally
removes the bytes — a row deleted while its file stays is a deletion that did
not happen.

## Ownership

`objects` is an `OwnedManager` with no unscoped accessor, so a query that
forgets whose documents it wants raises rather than returning somebody
else's. `document_file` carries **no owner of its own** and reaches one
through its document, following §7.1: *"child tables reach their owner
through their parent, so there is one place to get it wrong instead of
five."*
"""

from __future__ import annotations

from django.conf import settings
from django.db import models
from django.utils import timezone

from lifepilot_api.ownership import OwnedManager

from . import kinds


class UploadState(models.TextChoices):
    """Where a file is between being promised and being there.

    The two-step ticket (decision D18) means a row can exist before its
    bytes do, which is the price of not streaming uploads through a WSGI
    worker. These three states are how that is kept honest rather than
    hidden.
    """

    #: A ticket was issued. There may be no bytes at all.
    TICKETED = "ticketed", "Waiting for bytes"

    #: The bytes arrived and were confirmed. This is a real file.
    STORED = "stored", "Stored"

    #: Ticketed and abandoned. A sweep removes these.
    ORPHANED = "orphaned", "Abandoned"


class OcrState(models.TextChoices):
    """Whether the text of a file has been read.

    Every value except `NONE` is set by Stage 3; the column exists now
    because the payload a client reads is the same shape either way, and a
    field that appears later is a client release rather than a column.
    """

    NONE = "none", "Not requested"
    QUEUED = "queued", "Waiting"
    RUNNING = "running", "Reading"
    DONE = "done", "Read"
    FAILED = "failed", "Could not read"

    #: A file nothing can read — audio, or a PDF with no text layer and no
    #: images. Distinct from `FAILED` because retrying will not help.
    UNSUPPORTED = "unsupported", "Cannot be read"


class Document(models.Model):
    """One thing somebody keeps: a card, a certificate, a policy."""

    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="documents",
        db_index=True,
    )

    #: A value from `wallet.kinds`, stored as the id.
    #:
    #: Not a `choices` list, deliberately: the labels live in `kinds.py` in
    #: both languages, and duplicating the set into a Django enum would be
    #: two copies of a closed list with one of them eventually wrong. The
    #: API validates against `kinds.is_valid`.
    kind = models.CharField(max_length=40, default=kinds.DEFAULT)

    title = models.CharField(max_length=160)

    # --- the number ------------------------------------------------------
    #
    # Three columns for one value, and each is load-bearing. See
    # `lifepilot_api.fieldcrypt` for the whole argument.

    document_number_cipher = models.BinaryField(blank=True, default=b"")
    document_number_last4 = models.CharField(max_length=4, blank=True)
    document_number_key_id = models.CharField(max_length=16, blank=True)

    issuing_authority = models.CharField(max_length=120, blank=True)
    issued_on = models.DateField(null=True, blank=True)

    #: Indexed because the expiry sweep walks it per account (Stage 8), and
    #: because `?expiring_within_days=` is the filter this feature exists
    #: for.
    expires_on = models.DateField(null=True, blank=True, db_index=True)

    #: How long before expiry this document starts asking to be renewed.
    #:
    #: Per document rather than per account: thirty days is right for a
    #: licence and a year is right for a passport, and the person holding
    #: them knows which.
    remind_days_before = models.PositiveSmallIntegerField(
        default=30
    )

    notes = models.TextField(blank=True)

    created_at = models.DateTimeField(default=timezone.now)
    updated_at = models.DateTimeField(default=timezone.now)
    deleted_at = models.DateTimeField(null=True, blank=True)

    objects = OwnedManager()
    across_accounts = models.Manager()

    class Meta:
        base_manager_name = "across_accounts"
        default_manager_name = "across_accounts"
        indexes = [
            models.Index(fields=["owner", "kind"]),
            # "What of mine is about to expire?" — the question the feature
            # is for, and the sweep's query in Stage 8.
            models.Index(fields=["owner", "expires_on"]),
            models.Index(fields=["owner", "-created_at"]),
        ]

    def __str__(self) -> str:
        return f"{self.kind} #{self.pk}"

    @property
    def is_deleted(self) -> bool:
        return self.deleted_at is not None

    @property
    def has_number(self) -> bool:
        """Whether there is a number to reveal.

        Read from `last4` rather than from the ciphertext, so that asking
        does not need a key: a deployment that has lost its key should still
        be able to tell a client that a number exists and cannot be shown.
        """
        return bool(self.document_number_last4)

    def touch(self) -> None:
        self.updated_at = timezone.now()


class DocumentFile(models.Model):
    """One scan, as metadata and a storage key.

    No owner column: it reaches one through `document`, which is the whole
    of §7.1's advice. Every query here goes through a document the caller
    already owns, so there is one join to get wrong rather than two columns
    to keep in step.
    """

    document = models.ForeignKey(
        Document,
        on_delete=models.CASCADE,
        related_name="files",
        db_index=True,
    )

    #: Generated by the storage seam as `{owner}/{random}`, never supplied
    #: by a caller — which is what stops a client string reaching the
    #: filesystem. Unique because a key names exactly one file.
    storage_key = models.CharField(max_length=120, unique=True)

    content_type = models.CharField(max_length=40)

    #: An integer in a named unit, per Rule 2's discipline beyond money.
    byte_size = models.BigIntegerField(default=0)

    #: Filled by Stage 3, when something can open the file to count them.
    #: The limits exist now (`lifepilot_api.storage`), the measuring does
    #: not.
    page_count = models.PositiveIntegerField(null=True, blank=True)
    pixel_width = models.PositiveIntegerField(null=True, blank=True)
    pixel_height = models.PositiveIntegerField(null=True, blank=True)

    #: The client's way to know the bytes arrived whole, and the feature's
    #: way to recognise the same file uploaded twice.
    checksum_sha256 = models.CharField(max_length=64, blank=True)

    upload_state = models.CharField(
        max_length=16, choices=UploadState.choices, default=UploadState.TICKETED
    )
    ocr_state = models.CharField(
        max_length=16, choices=OcrState.choices, default=OcrState.NONE
    )

    created_at = models.DateTimeField(default=timezone.now)

    class Meta:
        indexes = [
            models.Index(fields=["document", "created_at"]),
            # The orphan sweep's query: ticketed files older than an hour,
            # across accounts, which is the worker's business and not an
            # account's.
            models.Index(fields=["upload_state", "created_at"]),
        ]

    def __str__(self) -> str:
        return f"{self.content_type} #{self.pk}"

    @property
    def is_stored(self) -> bool:
        return self.upload_state == UploadState.STORED


class OcrResult(models.Model):
    """The text of one file, as one engine read it.

    Phase 2 Stage 3. One row per file: a second reading of the same file
    would be a second answer to one question, and the job checks for this
    row rather than trusting a state, which is what makes re-running it
    free.

    ## It carries no owner either

    Through `document_file` to `document` to the account — two joins rather
    than one, and still better than a third column to keep in step. Every
    read goes through a document the caller already owns.

    ## What is in `text`

    What was read, and nothing parsed out of it. *"OCR and information
    extraction"* is two features, and reading a document number out of this
    text is the second — one that must never write to a document on its own,
    for the same reason voice extraction only ever suggests.

    Truncated at `ocr.MAX_TEXT_CHARACTERS`. A row is not a document store,
    and the first part of a certificate is the part with the name on it.
    """

    document_file = models.OneToOneField(
        DocumentFile,
        on_delete=models.CASCADE,
        related_name="ocr",
        db_index=True,
    )

    text = models.TextField(blank=True)

    #: What the text was read **as** — which is not the interface language.
    #: A Kiswahili speaker may photograph an English certificate, and
    #: `RELEASE_1_PHASE_1_REVIEW.md` §10 is explicit that the UI must not
    #: assume the two agree.
    language = models.CharField(max_length=8, blank=True)

    #: How sure the engine was, where it says. Null rather than zero for an
    #: engine that does not report one: zero would read as "certainly
    #: wrong".
    confidence = models.FloatField(null=True, blank=True)

    #: Which engine. A name, never a credential or a URL.
    provider = models.CharField(max_length=40, blank=True)

    created_at = models.DateTimeField(default=timezone.now)

    def __str__(self) -> str:
        return f"text of file #{self.document_file_id}"

    @property
    def character_count(self) -> int:
        return len(self.text)

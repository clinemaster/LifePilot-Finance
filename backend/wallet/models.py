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

    #: A value from `wallet.levels`, or blank. The level of education a
    #: certificate was awarded at.
    #:
    #: Optional and **not policed against `kind`**, which is the same
    #: arrangement `issuing_authority` has: a level is as plausible on a
    #: professional certificate as on an academic one, and a server that
    #: refused one would be guessing at the owner's filing. Blank is the
    #: ordinary state of almost every document here.
    #:
    #: Not a `choices` list, for `kind`'s reason: the labels live in
    #: `levels.py` in two languages, and the API validates against
    #: `levels.is_valid`.
    education_level = models.CharField(max_length=24, blank=True, default="")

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

    #: What makes filing the same scan twice file it once.
    #:
    #: Blank for everything filed before the scan flow existed and for
    #: everything the form files, because an ordinary save is not a retry
    #: and should not claim to be one. A client that sends one is saying
    #: *this is the same save as the last attempt*, which is what a phone
    #: whose reply was lost to a dropped connection needs to be able to say.
    #:
    #: The mechanism is `services.create_transaction`'s, which has taken a
    #: key since Phase 1 for the same case. It is **not** on the engine's
    #: side here because a document is not a financial record, so the key
    #: lives where the row does.
    #:
    #: Uniqueness is per owner and skips the blank, which is both halves of
    #: the point: two accounts may mint the same key and never collide, and
    #: the thousands of rows with no key are not all the same row. A
    #: `unique=True` here would have made the second keyless document in any
    #: account an integrity error.
    idempotency_key = models.CharField(max_length=128, blank=True, default="")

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
        constraints = [
            # Per owner, and only where there is a key — see the field.
            models.UniqueConstraint(
                fields=["owner", "idempotency_key"],
                condition=models.Q(idempotency_key__gt=""),
                name="wallet_document_one_per_idempotency_key",
            ),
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

    ## What is in it, and nothing parsed out of it

    *"OCR and information extraction"* is two features, and reading a
    document number out of this text is the second — one that must never
    write to a document on its own, for the same reason voice extraction
    only ever suggests.

    Truncated at `ocr.MAX_TEXT_CHARACTERS`. A row is not a document store,
    and the first part of a certificate is the part with the name on it.

    ## The text is encrypted, and that was a correction

    Stage 3 stored it in plain text and the Stage 3 report raised it as
    **R34**: `document_number` is encrypted because the string on the card
    identifies a person, and the OCR text of that same card contains that
    same string. The careful column and the careless one held the same data,
    which made the careful one decoration.

    Decided 2026-12-09: encrypt it, with the same key machinery
    (`lifepilot_api.fieldcrypt`, decision D112). The consequences, each
    accepted deliberately:

    - **`LIFEPILOT_FIELD_KEYS` is now required for OCR**, not only for
      document numbers. A server without one cannot store a reading and the
      job says so rather than keeping plaintext.
    - **The text cannot be searched by the database.** Nothing searched it
      before, and a server that could search it would be a server that could
      read every one of them to answer a query.
    - **`character_count` is kept in the clear**, for the same reason
      `document_number_last4` is: a caller asking *is there text, and how
      much* should not need a key, and a length identifies nobody.
    """

    document_file = models.OneToOneField(
        DocumentFile,
        on_delete=models.CASCADE,
        related_name="ocr",
        db_index=True,
    )

    #: The text, encrypted. `key_id` is which key did it, so a rotation is
    #: a read and a write rather than a flag day.
    text_cipher = models.BinaryField(blank=True, default=b"")
    text_key_id = models.CharField(max_length=16, blank=True)

    #: How much text there is, in the clear. See the class docstring.
    character_count = models.PositiveIntegerField(default=0)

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
    def has_text(self) -> bool:
        """Whether there is anything to decrypt.

        Read from `character_count` rather than from the ciphertext, so
        asking does not need a key — the same reason `Document.has_number`
        reads `last4`.
        """
        return self.character_count > 0


class DocumentShare(models.Model):
    """Permission for somebody else to see one document, for a while.

    Phase 2 Stage 4, and the one table in this product that exists to give
    access **away**. `RELEASE_1_PHASE_1_REVIEW.md` §11.5 calls sharing *"the
    security-bearing part of Smart Wallet"*, and every column here is one of
    the constraints it listed.

    ## The token is not here

    `token_hash` is. The token is returned to the owner once, at creation,
    and this server cannot produce it again — so a database dump is not a
    set of working share links, and a listing can be logged, cached and
    screenshotted without handing anything over. `wallet.shares` explains
    why a plain SHA-256 is the right tool rather than a weaker one.

    ## Expiry is not optional

    `expires_at` is `NOT NULL` and capped server-side at a week. There is no
    permanent share: a link that outlives the reason it was made is what
    expiry exists to prevent, and making the column nullable would be the
    one change that quietly allows one.

    ## No owner column

    Through `document`, like `DocumentFile` — §7.1's one-join rule. A share
    of a soft-deleted document resolves to nothing, because the resolve
    query joins through a document that is filtered on `deleted_at`.
    """

    document = models.ForeignKey(
        Document,
        on_delete=models.CASCADE,
        related_name="shares",
        db_index=True,
    )

    #: SHA-256 of the token, hex. Unique because a token names one share,
    #: and indexed because resolution is a lookup by exactly this.
    token_hash = models.CharField(max_length=64, unique=True, db_index=True)

    #: Not nullable, and that is the design. See the class docstring.
    expires_at = models.DateTimeField()

    #: How many times it may be opened, or null for "as often as you like
    #: until it expires" — which is the ordinary case, because most people
    #: share a document once and let it lapse.
    max_views = models.PositiveIntegerField(null=True, blank=True)

    #: Incremented by a conditional UPDATE so that two simultaneous opens
    #: of a one-view share produce one winner — the same shape as
    #: `jobs.queue.claim`, and for the same reason.
    view_count = models.PositiveIntegerField(default=0)

    revoked_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(default=timezone.now)

    class Meta:
        indexes = [
            models.Index(fields=["document", "-created_at"]),
            # The expiry sweep's query, across accounts: tidying rows whose
            # time has passed is the worker's business, not an account's.
            models.Index(fields=["expires_at"]),
        ]

    def __str__(self) -> str:
        return f"share of document #{self.document_id}"

    @property
    def is_revoked(self) -> bool:
        return self.revoked_at is not None

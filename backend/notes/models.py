"""What somebody writes down, and where they keep it.

Phase 2 Stage 6, Module B. Decision D67 put these in a Django app for the
same reason the wallet is one: a note attaches documents, it will be written
by an approved meeting minute (Stage 10), and `src/lifepilot/` is
framework-free by Rule 3. The engine keeps money.

## This is a notepad and deliberately not a diary

The directive says so in as many words, and a schema is where that promise
is either kept or quietly broken. So there is **no entry date**, no
uniqueness on "one note per day", and no endpoint that means "today's
note" — a note has a created time like any row and nothing anywhere asks a
person to write one daily. Somebody who wants a journal can make a folder
and write notes in it; nothing in the product will ask them to, or notice
that they stopped.

## Four tables

- **`Folder`** — a tree. Named, nested, soft-deleted. The rules about its
  shape are in `folders.py` and import no Django.
- **`Note`** — a title, a body, a folder, a reminder, and a draft.
- **`Tag`** — per account, matched case-insensitively, shown as first typed
  (`tags.py`).
- **`NoteDocument`** — the link to a wallet document. Decision **D73**:
  attachments are wallet documents and nothing else, so there is one upload
  path, one OCR path and one quota rather than a second of each.

## The body is stored in the clear, and that is a decision

A document number is encrypted (D76) and so is a scan's OCR text (D112),
and the obvious next step would be a note's body. It is not encrypted, for
one reason: **the directive asks for search**, this stage's gate is *"a
second search word narrows on both engines"*, and a database cannot search
what it cannot read. A server that could search encrypted bodies would be a
server that decrypts every note to answer a query, which is a worse
position than this one.

What protects a note instead: ownership enforced by a manager with no
unscoped accessor, transport security, and the fact that **no note content
reaches the audit trail, a share payload or a log**. Decision **D128**, and
risk **R41** — if note bodies must be encrypted, search narrows to the
title and the tags, and that is a product trade rather than a patch.

## The draft is not the body

`draft_body` and `draft_title` are what somebody was typing;
`body` and `title` are what they saved. Keeping them apart is the whole of
decision **D74**: autosave that wrote straight into `body` would make
recovery impossible, because there would be nothing left to recover *to*.
A save clears the draft; a client that finds one offers it back.

## Soft deletes

`deleted_at` on both `Folder` and `Note`, per `RELEASE_1_PHASE_1_REVIEW.md`
§7.1 — *"someone who deletes their passport scan by mistake has a worse day
than someone who cannot find it"*, and the same is true of a page of
meeting notes. **Deleting a folder moves its children out first** (see
`api/notes_views.py`): a folder is a container, and tidying a container
should not take what was in it.

## Ownership

`Folder`, `Note` and `Tag` carry an owner and an `OwnedManager` with no
unscoped accessor. `NoteDocument` carries none and reaches one through its
note, which is §7.1 again: *"child tables reach their owner through their
parent, so there is one place to get it wrong instead of five."*
"""

from __future__ import annotations

from django.conf import settings
from django.db import models
from django.utils import timezone

from lifepilot_api.ownership import OwnedManager

from . import limits


class Source(models.TextChoices):
    """Where a note came from.

    Two values, and the second is why this field exists at all: Stage 10's
    approval of a meeting's minutes **writes a note**, and a reader is
    entitled to know that what they are looking at was generated from a
    recording rather than typed. It also stops a client having to guess
    from the shape of the text.
    """

    WRITTEN = "written", "Written"
    MINUTES = "minutes", "From a meeting"


class Folder(models.Model):
    """A place to keep notes, inside another place if you like."""

    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="note_folders",
        db_index=True,
    )

    name = models.CharField(max_length=limits.MAX_FOLDER_NAME)

    #: Null for a folder at the top level.
    #:
    #: `PROTECT` would be wrong and `CASCADE` would be worse: deleting a
    #: parent must not take its children's notes with it, and the API moves
    #: children up before it soft-deletes anything. `SET_NULL` is the
    #: honest fallback for the one path that could still reach here — a
    #: cascade from the account being deleted, where everything is going
    #: anyway.
    parent = models.ForeignKey(
        "self",
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name="children",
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
            models.Index(fields=["owner", "parent"]),
            models.Index(fields=["owner", "name"]),
        ]

    def __str__(self) -> str:
        return self.name

    @property
    def is_deleted(self) -> bool:
        return self.deleted_at is not None

    def touch(self) -> None:
        self.updated_at = timezone.now()


class Tag(models.Model):
    """One word somebody files notes under.

    Per account: two people may both have `work`, and neither should see
    that the other does. `folded` is what uniqueness and matching use and
    `name` is what gets shown — `tags.py` has the argument.
    """

    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="note_tags",
        db_index=True,
    )

    #: As first typed.
    name = models.CharField(max_length=limits.MAX_TAG_LENGTH)

    #: `tags.fold(name)`. Written by the API, never by a client.
    folded = models.CharField(max_length=limits.MAX_TAG_LENGTH)

    created_at = models.DateTimeField(default=timezone.now)

    objects = OwnedManager()
    across_accounts = models.Manager()

    class Meta:
        base_manager_name = "across_accounts"
        default_manager_name = "across_accounts"
        constraints = [
            # One row per tag per account. On the folded form, so `Work` and
            # `work` cannot both exist and then disagree about which notes
            # are tagged.
            models.UniqueConstraint(
                fields=["owner", "folded"], name="one_tag_per_account"
            ),
        ]
        indexes = [models.Index(fields=["owner", "folded"])]

    def __str__(self) -> str:
        return self.name


class Note(models.Model):
    """A page somebody wrote."""

    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="notes",
        db_index=True,
    )

    #: Null for a note nobody has filed. The common case for a quick jot,
    #: and the reason the field is nullable rather than pointing at an
    #: invented "Unfiled" row that would then need protecting from deletion.
    folder = models.ForeignKey(
        Folder,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name="notes",
    )

    #: A note may have no title. Somebody jotting a phone number down should
    #: not have to name it first, and the API refuses only a note that is
    #: empty in **both** fields.
    title = models.CharField(max_length=limits.MAX_TITLE, blank=True)

    body = models.TextField(blank=True)

    source = models.CharField(
        max_length=16, choices=Source.choices, default=Source.WRITTEN
    )

    tags = models.ManyToManyField(Tag, blank=True, related_name="notes")

    #: Wallet documents, through an explicit table so the link has a time
    #: and so attaching one is an auditable event rather than a row nobody
    #: can date.
    #: `in_notes` and not `notes` for the reverse: a `Document` already has
    #: a `notes` field, which is the owner's free text *about* the
    #: document. Two different meanings of the same short word, and the
    #: accessor is the one that has to give way.
    documents = models.ManyToManyField(
        "wallet.Document",
        through="NoteDocument",
        blank=True,
        related_name="in_notes",
    )

    # --- the reminder ----------------------------------------------------

    #: When this note asks to be looked at again. Indexed because Stage 8's
    #: sweep walks it, which is the only query that reads it across rows.
    remind_at = models.DateTimeField(null=True, blank=True, db_index=True)

    #: Set by the sweep when the notice goes out, so a reminder fires once.
    #:
    #: Here now rather than in Stage 8 because the column is what makes
    #: "once" possible, and adding it later would mean a migration against
    #: rows that already have reminders set.
    reminded_at = models.DateTimeField(null=True, blank=True)

    # --- the draft -------------------------------------------------------
    #
    # Decision D74. Not the body — see the module docstring.

    draft_title = models.CharField(
        max_length=limits.MAX_TITLE, blank=True
    )
    draft_body = models.TextField(blank=True)
    draft_saved_at = models.DateTimeField(null=True, blank=True)

    created_at = models.DateTimeField(default=timezone.now)
    updated_at = models.DateTimeField(default=timezone.now)
    deleted_at = models.DateTimeField(null=True, blank=True)

    objects = OwnedManager()
    across_accounts = models.Manager()

    class Meta:
        base_manager_name = "across_accounts"
        default_manager_name = "across_accounts"
        indexes = [
            # The list's default order.
            models.Index(fields=["owner", "-updated_at"]),
            models.Index(fields=["owner", "folder"]),
            # Stage 8's sweep: whose reminders are due, oldest first.
            models.Index(fields=["remind_at", "reminded_at"]),
        ]

    def __str__(self) -> str:
        return self.title or f"Note #{self.pk}"

    @property
    def is_deleted(self) -> bool:
        return self.deleted_at is not None

    @property
    def has_draft(self) -> bool:
        """Whether there is unsaved typing to offer back.

        Read from the timestamp rather than from the text, because an empty
        draft is a real draft: somebody who selected everything and deleted
        it has made a change worth recovering.
        """
        return self.draft_saved_at is not None

    @property
    def is_empty(self) -> bool:
        """Whether there is nothing in this note at all."""
        return not self.title.strip() and not self.body.strip()

    def clear_draft(self) -> None:
        self.draft_title = ""
        self.draft_body = ""
        self.draft_saved_at = None

    def touch(self) -> None:
        self.updated_at = timezone.now()


class NoteDocument(models.Model):
    """One wallet document attached to one note.

    No owner column: it reaches one through `note`. The API additionally
    checks that the *document* belongs to the same account before writing a
    row — two separate ownership questions, because a note of mine linked to
    a document of somebody else's would be a leak with a legitimate-looking
    row behind it.
    """

    note = models.ForeignKey(
        Note, on_delete=models.CASCADE, related_name="attachments"
    )
    document = models.ForeignKey(
        "wallet.Document", on_delete=models.CASCADE, related_name="note_links"
    )

    created_at = models.DateTimeField(default=timezone.now)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["note", "document"], name="one_link_per_note_and_document"
            ),
        ]
        indexes = [models.Index(fields=["note", "created_at"])]

    def __str__(self) -> str:
        return f"note {self.note_id} → document {self.document_id}"

"""Notepad over HTTP.

Thin, like every view module here: it parses, asks `notes`, and turns the
answer into JSON. It holds no rule about what a folder tree may be, what two
tags being the same means, or what counts as a search term — `notes.folders`,
`notes.tags`, `notes.search`, `notes.reminders` and `notes.limits` hold
those, and none of the five imports Django.

Named `notes_views.py` rather than `notes.py` for the same reason
`jobs_views.py` is: there is an app called `notes`, and a module in this
package with that name would shadow it for anybody reading an import.

## Every derived value comes down the wire computed

Rule 1 generalised, the same as the wallet's. `excerpt`, `character_count`,
`note_count`, `document_count`, `reminder_state`, `days_until_reminder`,
`depth` and `path` are all produced here — *"a Dart file subtracting two
dates to colour a badge is the same defect as one adding two `*Cents`
values"*, and a reminder that reads as due on one client and not on another
is the same bug wearing a different hat.

## A list carries an excerpt and not a body

Fifty notes with full bodies is a payload measured in hundreds of
kilobytes, most of it never shown: a list draws two lines per row. So a list
sends `excerpt` — the first [EXCERPT_CHARACTERS] characters, on a word
boundary — plus `character_count`, and the detail endpoint sends the body.

The cost of that choice is that a client cannot fill a cache from one list
request, which matters to R7 (offline) and is written down there rather than
discovered later.

## Another account's note is a 404

Never a 403. `Note.objects` has no unscoped accessor, so every lookup here
is `owned_by(request.user)` or it raises before it can leak anything.

## A draft save is not an audited event

Everything else is. `PUT /notes/{id}/draft/` is a keystroke batch — a client
sends one every few seconds while somebody types — and recording those
would bury every entry that means something under a wall of entries that
mean "still typing". See `audit/models.py`, which says the same thing from
the other side.
"""

from __future__ import annotations

from rest_framework import serializers
from rest_framework import status as http
from rest_framework.response import Response
from rest_framework.views import APIView

from audit import trail
from audit.models import Event
from django.db import IntegrityError, models, transaction
from django.utils import timezone
from notes import folders, limits, reminders, search, tags
from notes.models import Folder, Note, NoteDocument, Source, Tag
from wallet import expiry as wallet_expiry
from wallet import kinds as wallet_kinds
from wallet.models import Document

from .errors import detail, refusal, refused
from .serializers import Refusing
from .throttling import AccountScopedThrottle
from .views import BadRequest, _int_param

#: What a list page holds, and the most it may be asked for. The wallet's
#: numbers, because a client paging two features should not need two rules.
DEFAULT_LIMIT = 50
MAX_LIMIT = 200

#: How much of a body a list row carries. Two lines on a phone, with room
#: for the second to be worth reading.
EXCERPT_CHARACTERS = 200

#: How a list may be ordered. An unrecognised value is a 400, not silence.
ORDERINGS = {
    # A notepad's natural order: what was touched last, first.
    "-updated_at": ("-updated_at", "-id"),
    "updated_at": ("updated_at", "id"),
    "-created_at": ("-created_at", "-id"),
    "created_at": ("created_at", "id"),
    "title": ("title", "id"),
    "-title": ("-title", "-id"),
    #: Soonest reminder first, with notes that have none last — `NULL`
    #: sorts before everything on one engine and after it on the other, so
    #: the ordering says which it wants rather than inheriting a dialect.
    "remind_at": ("remind_at", "id"),
}

#: What the reminder field may be ordered by, and the ones that need the
#: nulls pushed to the end explicitly.
NULLS_LAST = {"remind_at"}


class DraftThrottle(AccountScopedThrottle):
    """A ceiling for autosave, separate from everything else.

    Decision D79 says a per-view ceiling **replaces** the default rather
    than stacking with it, which is what makes this worth declaring: without
    it, somebody typing for ten minutes would spend a third of their whole
    request allowance on drafts and find the rest of the app refusing them.

    Higher than a person can type and far below a loop.
    """

    scope = "drafts"


# --- payloads -------------------------------------------------------------


def excerpt_of(body: str) -> str:
    """The first part of a body, cut at a word.

    Cut on a space rather than mid-word, because *"Tulikubaliana kwamba bajeti
    ita"* reads as a bug and *"Tulikubaliana kwamba bajeti…"* reads as an
    excerpt. No ellipsis is added: whether to show one is the client's
    business, and `character_count` is how it knows there is more.
    """
    text = " ".join(str(body or "").split())
    if len(text) <= EXCERPT_CHARACTERS:
        return text

    cut = text[:EXCERPT_CHARACTERS]
    spaced = cut.rsplit(" ", 1)[0]
    # A single word longer than the excerpt — a URL, usually — has no space
    # to cut at, and a hard cut is better than an empty excerpt.
    return spaced if len(spaced) >= EXCERPT_CHARACTERS // 2 else cut


def folder_payload(folder: Folder, *, note_counts, child_counts, parent_of, names) -> dict:
    """One folder, with the figures a tree needs already worked out."""
    return {
        "id": folder.pk,
        "name": folder.name,
        "parent": folder.parent_id,
        # The breadcrumb, built by one bounded walk in `folders.py` rather
        # than by a client following parent ids request by request.
        "path": folders.path_of(folder.pk, parent_of, names),
        "depth": folders.depth_of(folder.pk, parent_of),
        "note_count": int(note_counts.get(folder.pk, 0)),
        "child_count": int(child_counts.get(folder.pk, 0)),
        "created_at": folder.created_at.isoformat(timespec="seconds"),
        "updated_at": folder.updated_at.isoformat(timespec="seconds"),
        "deleted_at": (
            folder.deleted_at.isoformat(timespec="seconds")
            if folder.deleted_at
            else None
        ),
    }


def note_payload(note: Note, *, now, body: bool = False, language: str = "en") -> dict:
    """One note. [body] decides whether the whole of it travels.

    `tags` and `document_count` read prefetched relations, so a list of
    fifty notes is a handful of queries rather than a hundred and fifty.
    """
    payload = {
        "id": note.pk,
        "title": note.title,
        "excerpt": excerpt_of(note.body),
        #: The length of the body, so a client knows there is more without
        #: being sent it.
        "character_count": len(note.body),
        "folder": note.folder_id,
        "folder_name": note.folder.name if note.folder_id else "",
        "source": note.source,
        "tags": [tag.name for tag in note.tags.all()],
        # Live documents only, so the count and the list cannot disagree:
        # a document that has been deleted drops out of `documents` below,
        # and a count that still included it would have a client drawing a
        # paperclip for an attachment nobody can open.
        "document_count": sum(
            1
            for link in note.attachments.all()
            if link.document.deleted_at is None
        ),
        "remind_at": (
            note.remind_at.isoformat(timespec="seconds") if note.remind_at else None
        ),
        "reminder_state": reminders.state_of(
            note.remind_at, note.reminded_at, now=now
        ),
        "days_until_reminder": reminders.days_until(note.remind_at, now=now),
        "has_draft": note.has_draft,
        "created_at": note.created_at.isoformat(timespec="seconds"),
        "updated_at": note.updated_at.isoformat(timespec="seconds"),
        "deleted_at": (
            note.deleted_at.isoformat(timespec="seconds") if note.deleted_at else None
        ),
    }

    if not body:
        return payload

    payload["body"] = note.body
    payload["draft"] = (
        {
            "title": note.draft_title,
            "body": note.draft_body,
            "saved_at": note.draft_saved_at.isoformat(timespec="seconds"),
        }
        if note.has_draft
        else None
    )
    payload["documents"] = [
        attachment_payload(link.document, today=now.date(), language=language)
        for link in note.attachments.all()
        if link.document.deleted_at is None
    ]
    return payload


def attachment_payload(document: Document, *, today, language: str) -> dict:
    """An attached document, as much of it as a note needs to show.

    Deliberately **not** `documents.document_payload`: that one carries the
    masked number, the quota figures and the file list, and a note showing
    an attachment needs a name, a kind and whether the thing has expired.
    Sending the rest would put a document number in a payload that did not
    ask for one, which is the habit `RELEASE_1_PHASE_1_REVIEW.md` §8.4
    warns about.
    """
    return {
        "id": document.pk,
        "kind": document.kind,
        "kind_label": wallet_kinds.label_for(document.kind, language),
        "title": document.title,
        "expires_on": document.expires_on.isoformat() if document.expires_on else None,
        "expiry_state": wallet_expiry.state_of(
            document.expires_on,
            today=today,
            remind_days_before=document.remind_days_before,
        ),
        "days_until_expiry": wallet_expiry.days_until(
            document.expires_on, today=today
        ),
    }


def tag_payload(tag: Tag, *, counts) -> dict:
    return {
        "id": tag.pk,
        "name": tag.name,
        "note_count": int(counts.get(tag.pk, 0)),
    }


# --- forms ----------------------------------------------------------------


class FolderWrite(Refusing):
    """Creating or renaming a folder."""

    #: Blank is allowed at the field level so that the refusal somebody
    #: meets is this feature's — "A folder needs a name" — rather than DRF's
    #: "This field may not be blank", which names nothing.
    name = serializers.CharField(
        max_length=limits.MAX_FOLDER_NAME, allow_blank=True
    )
    parent = serializers.IntegerField(required=False, allow_null=True)


class NoteWrite(Refusing):
    """Creating or changing a note.

    Every field is optional on a `PATCH` and the view checks what arrived
    rather than what the form defaults to — a note whose title is absent
    keeps the one it has, and a note whose title is `""` is being cleared.
    Those are different requests and a serializer default cannot tell them
    apart.
    """

    title = serializers.CharField(
        max_length=limits.MAX_TITLE, required=False, allow_blank=True
    )
    body = serializers.CharField(
        required=False, allow_blank=True, trim_whitespace=False
    )
    folder = serializers.IntegerField(required=False, allow_null=True)
    tags = serializers.ListField(
        child=serializers.CharField(allow_blank=True),
        required=False,
    )
    remind_at = serializers.DateTimeField(required=False, allow_null=True)


class DraftWrite(Refusing):
    """One autosave."""

    title = serializers.CharField(
        max_length=limits.MAX_TITLE, required=False, allow_blank=True
    )
    body = serializers.CharField(
        required=False, allow_blank=True, trim_whitespace=False
    )


class AttachWrite(Refusing):
    """Linking a wallet document to a note."""

    document_id = serializers.IntegerField()


# --- helpers --------------------------------------------------------------


def _read(form_class, request, *, partial: bool = False):
    """One validated form, or a refusal that is already in the right language.

    Two details, and both are about where a sentence gets written.

    **The language goes in the context**, because `Refusing` words the three
    refusals only a form can word — a length limit knows its number, and
    `invalid` means something different on a date than on an integer — and
    it needs to know which language to write them in.

    **DRF's refusals are raised, not returned.** `Response(form.errors)`
    skips the exception handler, and the handler is what turns DRF's
    `required` and `blank` into this project's catalogue. A view that
    returns them answers *"This field may not be blank."* in English to a
    client that asked in Kiswahili, which is the one thing this project's
    localization tests exist to prevent.
    """
    form = form_class(
        data=request.data if isinstance(request.data, dict) else {},
        partial=partial,
        context={"language": _language(request)},
    )
    form.is_valid(raise_exception=True)
    return form.validated_data


def _audit(event: str, request, target_kind: str, target_id: object) -> None:
    trail.record(
        event,
        user_id=request.user.pk,
        target_kind=target_kind,
        target_id=target_id,
        request=request,
    )


def _tree_of(user):
    """The account's whole folder tree, as the maps `folders.py` wants.

    One query. Every shape question — depth, a cycle, a breadcrumb — is
    answered from these, so a view never walks the database row by row.

    Deleted folders are **in** the maps: a note still pointing at one needs
    its path to resolve, and a tree with holes in it is how a breadcrumb
    ends up blank.
    """
    rows = list(
        Folder.objects.owned_by(user).values_list("id", "parent_id", "name")
    )

    parent_of = {row[0]: row[1] for row in rows}
    names = {row[0]: row[2] for row in rows}

    children_of: dict[int | None, list[int]] = {}
    for folder_id, parent_id, _ in rows:
        children_of.setdefault(parent_id, []).append(folder_id)

    return parent_of, children_of, names


def _folder_counts(user):
    """How many live notes and live child folders each folder holds."""
    note_counts = {
        row["folder"]: row["total"]
        for row in Note.objects.owned_by(user)
        .filter(deleted_at__isnull=True, folder__isnull=False)
        .values("folder")
        .annotate(total=models.Count("id"))
    }
    child_counts = {
        row["parent"]: row["total"]
        for row in Folder.objects.owned_by(user)
        .filter(deleted_at__isnull=True, parent__isnull=False)
        .values("parent")
        .annotate(total=models.Count("id"))
    }
    return note_counts, child_counts


def _found_folder(request, pk: int, *, include_deleted: bool = False) -> Folder | None:
    found = Folder.objects.owned_by(request.user).filter(pk=pk)
    if not include_deleted:
        found = found.filter(deleted_at__isnull=True)
    return found.first()


def _found_note(request, pk: int, *, include_deleted: bool = False) -> Note | None:
    found = (
        Note.objects.owned_by(request.user)
        .filter(pk=pk)
        .select_related("folder")
        .prefetch_related("tags", "attachments__document")
    )
    if not include_deleted:
        found = found.filter(deleted_at__isnull=True)
    return found.first()


def _notes_of(user):
    """The base queryset for every note read: live rows, relations ready."""
    return (
        Note.objects.owned_by(user)
        .select_related("folder")
        .prefetch_related("tags", "attachments__document")
    )


def _narrowed(queryset, query: str):
    """Every search term must appear, in the title or in the body.

    One `filter` per term — which is what makes a second word *narrow*
    rather than widen — and `icontains` so the same words are found on both
    engines. `notes/search.py` has the whole argument, including why there
    is no full-text index.
    """
    for term in search.terms(query):
        queryset = queryset.filter(
            models.Q(title__icontains=term) | models.Q(body__icontains=term)
        )
    return queryset


def _tag_rows(user, submitted) -> list[Tag]:
    """The tag rows for a submitted list, creating the ones that are new.

    Matched on the folded form, so `Work` finds the `work` that already
    exists rather than making a second row — and the spelling already
    stored wins, because it is the one every other note is showing.
    """
    wanted = tags.clean(submitted)
    if not wanted:
        return []

    existing = {
        tag.folded: tag
        for tag in Tag.objects.owned_by(user).filter(
            folded__in=[tags.fold(name) for name in wanted]
        )
    }

    rows: list[Tag] = []
    for name in wanted:
        folded = tags.fold(name)
        found = existing.get(folded)
        if found is not None:
            rows.append(found)
            continue

        # A race here — two requests creating `work` at once — is caught by
        # the unique constraint rather than by a check-then-insert, and the
        # loser reads the winner's row.
        try:
            with transaction.atomic():
                rows.append(
                    Tag.objects.create_for(user, name=name, folded=folded)
                )
        except IntegrityError:
            raced = Tag.objects.owned_by(user).filter(folded=folded).first()
            if raced is not None:
                rows.append(raced)

    return rows


def _tag_ceiling(request, submitted) -> object | None:
    """A refusal when a note would push an account past its tag ceiling.

    Checked here rather than inside `_tag_rows`, which has no way to refuse
    a request: it is called after the note is already being saved. The
    ceiling exists because the tag list is an endpoint of its own and an
    account with ten thousand tags has a list nobody can use — and because
    a limit nothing enforces is a comment rather than a limit.

    Only *new* tags count. Reusing what is already there is always allowed,
    whatever the total.
    """
    wanted = {tags.fold(name) for name in tags.clean(submitted)}
    if not wanted:
        return None

    known = set(
        Tag.objects.owned_by(request.user)
        .filter(folded__in=wanted)
        .values_list("folded", flat=True)
    )
    new = wanted - known
    if not new:
        return None

    held = Tag.objects.owned_by(request.user).count()
    if held + len(new) > limits.MAX_TAGS_PER_ACCOUNT:
        return refusal(
            request,
            "tags",
            "notes.tag.too_many",
            count=limits.MAX_TAGS_PER_ACCOUNT,
        )
    return None


def _ordered(queryset, ordering: str):
    """`order_by`, with nulls put where this product wants them."""
    fields = ORDERINGS[ordering]
    if ordering in NULLS_LAST:
        return queryset.order_by(
            models.F(fields[0]).asc(nulls_last=True), *fields[1:]
        )
    return queryset.order_by(*fields)


def _page(request, queryset, build):
    """The list shape every endpoint here returns."""
    try:
        limit = _int_param(
            request.query_params, "limit", DEFAULT_LIMIT, minimum=1, maximum=MAX_LIMIT
        )
        # A maximum is required rather than optional, so no caller can
        # forget that an unbounded offset is a full table scan.
        offset = _int_param(
            request.query_params, "offset", 0, minimum=0, maximum=1_000_000
        )
    except BadRequest as error:
        return refused(request, error)

    total = queryset.count()
    rows = list(queryset[offset : offset + limit])

    return Response(
        {
            "results": [build(row) for row in rows],
            "count": len(rows),
            "total_count": total,
            "limit": limit,
            "offset": offset,
            "next_offset": (
                offset + len(rows) if offset + len(rows) < total else None
            ),
        }
    )


def _language(request) -> str:
    from . import language

    return language.requested(request)


# --- folders --------------------------------------------------------------


class FolderList(APIView):
    """`GET` and `POST /api/v1/folders/`."""

    def get(self, request):
        include_deleted = request.query_params.get("include_deleted") == "true"

        parent_of, _, names = _tree_of(request.user)
        note_counts, child_counts = _folder_counts(request.user)

        rows = Folder.objects.owned_by(request.user)
        if not include_deleted:
            rows = rows.filter(deleted_at__isnull=True)

        # Name order, which is the only order a tree reads well in. Depth
        # is in the payload, so a client indents rather than sorts.
        rows = rows.order_by("name", "id")

        return Response(
            {
                "results": [
                    folder_payload(
                        folder,
                        note_counts=note_counts,
                        child_counts=child_counts,
                        parent_of=parent_of,
                        names=names,
                    )
                    for folder in rows
                ],
                "count": rows.count(),
                "max_depth": limits.MAX_FOLDER_DEPTH,
            }
        )

    def post(self, request):
        sent = _read(FolderWrite, request)
        name = folders.normalise_name(sent.get("name"))
        if not name:
            return refusal(request, "name", "notes.folder.name.required")

        held = Folder.objects.owned_by(request.user).filter(
            deleted_at__isnull=True
        ).count()
        if held >= limits.MAX_FOLDERS_PER_ACCOUNT:
            return refusal(
                request,
                "name",
                "notes.folder.too_many",
                count=limits.MAX_FOLDERS_PER_ACCOUNT,
            )

        parent_id = sent.get("parent")
        if parent_id is not None:
            if _found_folder(request, parent_id) is None:
                return refusal(request, "parent", "notes.folder.unknown")

        parent_of, _, _ = _tree_of(request.user)
        refused_code = folders.refuse_new(parent_id, parent_of)
        if refused_code is not None:
            return refusal(
                request, "parent", refused_code, count=limits.MAX_FOLDER_DEPTH
            )

        folder = Folder.objects.create_for(
            request.user, name=name, parent_id=parent_id
        )
        _audit(Event.FOLDER_CREATED, request, "folder", folder.pk)

        parent_of, _, names = _tree_of(request.user)
        note_counts, child_counts = _folder_counts(request.user)
        return Response(
            folder_payload(
                folder,
                note_counts=note_counts,
                child_counts=child_counts,
                parent_of=parent_of,
                names=names,
            ),
            status=http.HTTP_201_CREATED,
        )


class FolderDetail(APIView):
    """`GET`, `PATCH` and `DELETE /api/v1/folders/{id}/`."""

    def get(self, request, pk: int):
        folder = _found_folder(request, pk, include_deleted=True)
        if folder is None:
            return detail(request, "notes.folder.unknown", http.HTTP_404_NOT_FOUND)

        parent_of, _, names = _tree_of(request.user)
        note_counts, child_counts = _folder_counts(request.user)
        return Response(
            folder_payload(
                folder,
                note_counts=note_counts,
                child_counts=child_counts,
                parent_of=parent_of,
                names=names,
            )
        )

    def patch(self, request, pk: int):
        folder = _found_folder(request, pk)
        if folder is None:
            return detail(request, "notes.folder.unknown", http.HTTP_404_NOT_FOUND)

        changes = _read(FolderWrite, request, partial=True)

        if "name" in changes:
            name = folders.normalise_name(changes["name"])
            if not name:
                return refusal(request, "name", "notes.folder.name.required")
            folder.name = name

        if "parent" in changes:
            parent_id = changes["parent"]
            if parent_id is not None and _found_folder(request, parent_id) is None:
                return refusal(request, "parent", "notes.folder.unknown")

            parent_of, children_of, _ = _tree_of(request.user)
            refused_code = folders.refuse_move(
                folder.pk, parent_id, parent_of, children_of
            )
            if refused_code is not None:
                return refusal(
                    request, "parent", refused_code, count=limits.MAX_FOLDER_DEPTH
                )

            folder.parent_id = parent_id

        folder.touch()
        folder.save(update_fields=["name", "parent", "updated_at"])
        _audit(Event.FOLDER_UPDATED, request, "folder", folder.pk)

        parent_of, _, names = _tree_of(request.user)
        note_counts, child_counts = _folder_counts(request.user)
        return Response(
            folder_payload(
                folder,
                note_counts=note_counts,
                child_counts=child_counts,
                parent_of=parent_of,
                names=names,
            )
        )

    def delete(self, request, pk: int):
        """Soft-delete a folder, after moving what was in it to its parent.

        A folder is a container, and tidying a container should not take
        what was in it. So the notes and the child folders move up one
        level first — to the deleted folder's own parent, or to the top —
        and then the folder itself is marked gone.

        The alternative, refusing to delete anything that is not empty,
        makes somebody empty a folder by hand to do the thing they asked
        for. The other alternative, deleting the contents, loses a page of
        somebody's writing because they tidied.
        """
        folder = _found_folder(request, pk)
        if folder is None:
            return detail(request, "notes.folder.unknown", http.HTTP_404_NOT_FOUND)

        now = timezone.now()
        moved_to = folder.parent_id

        with transaction.atomic():
            Folder.objects.owned_by(request.user).filter(parent_id=folder.pk).update(
                parent_id=moved_to, updated_at=now
            )
            Note.objects.owned_by(request.user).filter(folder_id=folder.pk).update(
                folder_id=moved_to, updated_at=now
            )

            folder.deleted_at = now
            folder.updated_at = now
            folder.save(update_fields=["deleted_at", "updated_at"])

        _audit(Event.FOLDER_DELETED, request, "folder", folder.pk)
        return Response(status=http.HTTP_204_NO_CONTENT)


# --- notes ----------------------------------------------------------------


class NoteList(APIView):
    """`GET` and `POST /api/v1/notes/`."""

    def get(self, request):
        params = request.query_params
        rows = _notes_of(request.user)

        if params.get("include_deleted") != "true":
            rows = rows.filter(deleted_at__isnull=True)

        folder = params.get("folder")
        if folder == "none":
            # A real filter and not an absence of one: "what have I not
            # filed" is a question somebody asks on purpose.
            rows = rows.filter(folder__isnull=True)
        elif folder:
            try:
                folder_id = int(folder)
            except (TypeError, ValueError):
                return refusal(request, "folder", "notes.folder.unknown")
            if _found_folder(request, folder_id) is None:
                return refusal(request, "folder", "notes.folder.unknown")
            rows = rows.filter(folder_id=folder_id)

        tag = params.get("tag")
        if tag:
            # On the folded form, so `?tag=Work` finds what was stored as
            # `work`. An unknown tag is an empty list rather than a
            # refusal: a client holding a tag that was just deleted asked a
            # reasonable question and the answer is "nothing".
            rows = rows.filter(tags__folded=tags.fold(tag))

        if params.get("source"):
            source = params["source"]
            if source not in Source.values:
                return refusal(request, "source", "notes.note.source.unknown")
            rows = rows.filter(source=source)

        if params.get("has_reminder") == "true":
            rows = rows.filter(remind_at__isnull=False)

        rows = _narrowed(rows, params.get("search", ""))

        ordering = params.get("ordering", "-updated_at")
        if ordering not in ORDERINGS:
            return refusal(request, "ordering", "query.ordering.unknown", value=ordering)
        rows = _ordered(rows, ordering)

        # `distinct` because the tag join can repeat a row — a note tagged
        # twice is still one note.
        now = timezone.now()
        return _page(
            request,
            rows.distinct(),
            lambda note: note_payload(note, now=now),
        )

    def post(self, request):
        sent = _read(NoteWrite, request)
        title = str(sent.get("title", "")).strip()
        body = str(sent.get("body", ""))

        if not title and not body.strip():
            return refusal(request, "body", "notes.note.empty")
        if not limits.fits_body(body):
            return refusal(
                request, "body", "notes.note.too_long", count=limits.MAX_BODY_CHARACTERS
            )

        folder_id = sent.get("folder")
        if folder_id is not None and _found_folder(request, folder_id) is None:
            return refusal(request, "folder", "notes.folder.unknown")

        now = timezone.now()
        remind_at = sent.get("remind_at")
        refused_code = reminders.refuse(remind_at, now=now)
        if refused_code is not None:
            return refusal(
                request,
                "remind_at",
                refused_code,
                days=limits.MAX_REMINDER_DAYS,
            )

        refused_tags = _tag_ceiling(request, sent.get("tags", []))
        if refused_tags is not None:
            return refused_tags

        note = Note.objects.create_for(
            request.user,
            title=title,
            body=body,
            folder_id=folder_id,
            remind_at=remind_at,
        )

        if "tags" in sent:
            note.tags.set(_tag_rows(request.user, sent["tags"]))

        _audit(Event.NOTE_CREATED, request, "note", note.pk)

        note = _found_note(request, note.pk)
        return Response(
            note_payload(note, now=now, body=True, language=_language(request)),
            status=http.HTTP_201_CREATED,
        )


class NoteDetail(APIView):
    """`GET`, `PATCH` and `DELETE /api/v1/notes/{id}/`."""

    def get(self, request, pk: int):
        note = _found_note(request, pk, include_deleted=True)
        if note is None:
            return detail(request, "notes.note.unknown", http.HTTP_404_NOT_FOUND)

        return Response(
            note_payload(
                note,
                now=timezone.now(),
                body=True,
                language=_language(request),
            )
        )

    def patch(self, request, pk: int):
        note = _found_note(request, pk)
        if note is None:
            return detail(request, "notes.note.unknown", http.HTTP_404_NOT_FOUND)

        changes = _read(NoteWrite, request, partial=True)
        now = timezone.now()

        title = str(changes["title"]).strip() if "title" in changes else note.title
        body = str(changes["body"]) if "body" in changes else note.body

        if not title.strip() and not body.strip():
            return refusal(request, "body", "notes.note.empty")
        if not limits.fits_body(body):
            return refusal(
                request, "body", "notes.note.too_long", count=limits.MAX_BODY_CHARACTERS
            )

        if "folder" in changes:
            folder_id = changes["folder"]
            if folder_id is not None and _found_folder(request, folder_id) is None:
                return refusal(request, "folder", "notes.folder.unknown")
            note.folder_id = folder_id

        if "remind_at" in changes:
            refused_code = reminders.refuse(changes["remind_at"], now=now)
            if refused_code is not None:
                return refusal(
                    request,
                    "remind_at",
                    refused_code,
                    days=limits.MAX_REMINDER_DAYS,
                )
            note.remind_at = changes["remind_at"]
            # A reminder that was already sent and has been moved is a new
            # reminder, so it is allowed to fire again.
            note.reminded_at = None

        if "tags" in changes:
            refused_tags = _tag_ceiling(request, changes["tags"])
            if refused_tags is not None:
                return refused_tags

        note.title = title
        note.body = body

        # Saving is what the draft was a draft *of*. Clearing it here is
        # what stops a client offering to restore the text somebody has
        # just committed.
        note.clear_draft()
        note.touch()
        note.save()

        if "tags" in changes:
            note.tags.set(_tag_rows(request.user, changes["tags"]))

        _audit(Event.NOTE_UPDATED, request, "note", note.pk)

        note = _found_note(request, note.pk)
        return Response(
            note_payload(note, now=now, body=True, language=_language(request))
        )

    def delete(self, request, pk: int):
        """Soft. The note leaves every list and stays recoverable."""
        note = _found_note(request, pk)
        if note is None:
            return detail(request, "notes.note.unknown", http.HTTP_404_NOT_FOUND)

        now = timezone.now()
        note.deleted_at = now
        note.updated_at = now
        note.save(update_fields=["deleted_at", "updated_at"])
        _audit(Event.NOTE_DELETED, request, "note", note.pk)

        return Response(status=http.HTTP_204_NO_CONTENT)


class NoteRestore(APIView):
    """`POST /api/v1/notes/{id}/restore/` — the other half of a soft delete.

    A soft delete that cannot be undone is a hard delete with extra rows,
    so the undo is an endpoint rather than a promise. Idempotent: restoring
    a note that was never deleted answers with the note, because a client
    retrying after a dropped connection should not meet a refusal for
    having succeeded.
    """

    def post(self, request, pk: int):
        note = _found_note(request, pk, include_deleted=True)
        if note is None:
            return detail(request, "notes.note.unknown", http.HTTP_404_NOT_FOUND)

        if note.is_deleted:
            note.deleted_at = None
            note.touch()
            note.save(update_fields=["deleted_at", "updated_at"])
            _audit(Event.NOTE_RESTORED, request, "note", note.pk)

        return Response(
            note_payload(
                note,
                now=timezone.now(),
                body=True,
                language=_language(request),
            )
        )


class NoteDraft(APIView):
    """`PUT` and `DELETE /api/v1/notes/{id}/draft/` — decision D74.

    The cheap half of autosave. The client keeps a local draft, which is
    what survives a dead battery; this is what survives a new device, and
    it is deliberately the smallest endpoint in the feature: no tags, no
    folder, no reminder, no audit entry, no `updated_at` on the note.

    **It does not touch the note's `updated_at`.** A list ordered by what
    was touched last must not reshuffle itself every three seconds while
    somebody types, and a draft is not a change to the note — it is a
    change to what is being typed into it.
    """

    throttle_classes = [DraftThrottle]

    def put(self, request, pk: int):
        note = _found_note(request, pk)
        if note is None:
            return detail(request, "notes.note.unknown", http.HTTP_404_NOT_FOUND)

        sent = _read(DraftWrite, request)
        body = str(sent.get("body", ""))
        if not limits.fits_body(body):
            return refusal(
                request, "body", "notes.note.too_long", count=limits.MAX_BODY_CHARACTERS
            )

        note.draft_title = str(sent.get("title", ""))
        note.draft_body = body
        note.draft_saved_at = timezone.now()
        note.save(
            update_fields=["draft_title", "draft_body", "draft_saved_at"]
        )

        return Response(
            {
                "title": note.draft_title,
                "body": note.draft_body,
                "saved_at": note.draft_saved_at.isoformat(timespec="seconds"),
            }
        )

    def delete(self, request, pk: int):
        """Throw the draft away and keep the note.

        What *"no, I did not mean that"* is. Idempotent, because a client
        discarding a draft it has already discarded is not an error.
        """
        note = _found_note(request, pk)
        if note is None:
            return detail(request, "notes.note.unknown", http.HTTP_404_NOT_FOUND)

        note.clear_draft()
        note.save(update_fields=["draft_title", "draft_body", "draft_saved_at"])
        return Response(status=http.HTTP_204_NO_CONTENT)


class NoteActivity(APIView):
    """`GET /api/v1/notes/{id}/activity/` — this note's own history.

    The same shape a document's history has, for the same reason: a trail
    nobody can read protects nobody. **No draft saves are in it** — see the
    module docstring.
    """

    def get(self, request, pk: int):
        note = _found_note(request, pk, include_deleted=True)
        if note is None:
            return detail(request, "notes.note.unknown", http.HTTP_404_NOT_FOUND)

        try:
            limit = _int_param(
                request.query_params, "limit", 50, minimum=1, maximum=200
            )
        except BadRequest as error:
            return refused(request, error)

        entries = trail.for_target(request.user.pk, "note", note.pk, limit=limit)
        return Response(
            {
                "count": len(entries),
                "limit": limit,
                "results": [
                    {
                        "event": entry.event,
                        "label": str(Event(entry.event).label)
                        if entry.event in Event.values
                        else entry.event,
                        "source_address": entry.source_address,
                        "at": entry.at.isoformat(timespec="seconds"),
                    }
                    for entry in entries
                ],
            }
        )


class NoteDocuments(APIView):
    """`GET` and `POST /api/v1/notes/{id}/documents/` — decision D73.

    Attachments are **wallet documents and nothing else**: one upload path,
    one OCR path, one quota. A second attachment table would have been a
    second of each, and the first bug would have been a file that counts
    against nobody's storage.

    Two ownership questions are asked here, not one. The note must be the
    caller's and so must the document — a note of mine pointing at a
    document of somebody else's would be a leak with a legitimate-looking
    row behind it.
    """

    def get(self, request, pk: int):
        note = _found_note(request, pk, include_deleted=True)
        if note is None:
            return detail(request, "notes.note.unknown", http.HTTP_404_NOT_FOUND)

        today = timezone.now().date()
        language = _language(request)
        return Response(
            {
                "results": [
                    attachment_payload(
                        link.document, today=today, language=language
                    )
                    for link in note.attachments.all()
                    if link.document.deleted_at is None
                ],
            }
        )

    def post(self, request, pk: int):
        note = _found_note(request, pk)
        if note is None:
            return detail(request, "notes.note.unknown", http.HTTP_404_NOT_FOUND)

        sent = _read(AttachWrite, request)

        document = (
            Document.objects.owned_by(request.user)
            .filter(pk=sent["document_id"], deleted_at__isnull=True)
            .first()
        )
        if document is None:
            # The wallet's own code: it is the wallet's record that is
            # missing, and the sentence is already written in both
            # languages.
            return refusal(request, "document_id", "wallet.document.unknown")

        held = note.attachments.count()
        already = note.attachments.filter(document_id=document.pk).exists()

        if not already and held >= limits.MAX_DOCUMENTS_PER_NOTE:
            return refusal(
                request,
                "document_id",
                "notes.document.too_many",
                count=limits.MAX_DOCUMENTS_PER_NOTE,
            )

        if not already:
            try:
                NoteDocument.objects.create(note=note, document=document)
            except IntegrityError:
                # Two requests attaching the same document at once. The
                # constraint decides and the loser has nothing to do.
                already = True
            else:
                _audit(
                    Event.NOTE_DOCUMENT_ATTACHED, request, "note", note.pk
                )

        return Response(
            attachment_payload(
                document, today=timezone.now().date(), language=_language(request)
            ),
            # Attaching twice is the same state, and a client retrying a
            # request it is not sure arrived should not have to care which
            # time it was.
            status=http.HTTP_200_OK if already else http.HTTP_201_CREATED,
        )


class NoteDocumentDetail(APIView):
    """`DELETE /api/v1/notes/{id}/documents/{document_id}/`.

    Detaches. **Nothing happens to the document** — it stays in the wallet,
    with its scans and its quota, because a note is a place a document is
    mentioned and not a place it lives.
    """

    def delete(self, request, pk: int, document_id: int):
        note = _found_note(request, pk)
        if note is None:
            return detail(request, "notes.note.unknown", http.HTTP_404_NOT_FOUND)

        removed, _ = note.attachments.filter(document_id=document_id).delete()
        if removed:
            _audit(Event.NOTE_DOCUMENT_DETACHED, request, "note", note.pk)

        # 204 either way: a client detaching something already detached has
        # the state it wanted.
        return Response(status=http.HTTP_204_NO_CONTENT)


class TagList(APIView):
    """`GET /api/v1/note-tags/` — the account's tags, with counts.

    Counts of **live** notes, because a tag whose only note is in the bin
    reads as a tag with nothing in it, which is what it is.
    """

    def get(self, request):
        counts = {
            row["id"]: row["total"]
            for row in Tag.objects.owned_by(request.user)
            .filter(notes__deleted_at__isnull=True)
            .values("id")
            .annotate(total=models.Count("notes"))
        }

        rows = Tag.objects.owned_by(request.user).order_by("folded", "id")
        return Response(
            {
                "results": [tag_payload(tag, counts=counts) for tag in rows],
                "count": rows.count(),
            }
        )

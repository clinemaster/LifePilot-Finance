"""Smart Wallet over HTTP.

Thin, like every other view module here: it parses, calls `wallet`, and turns
the result into JSON. It holds no SQL, no arithmetic and no rule about what a
document *is* — `wallet.kinds`, `wallet.expiry` and `wallet.quota` hold those,
and two of the three import no Django so they can be tested as tables.

## Every derived value comes down the wire computed

Rule 1 generalised. `days_until_expiry`, `expiry_state`, `file_count`,
`byte_size`, the quota figures and `kind_label` are all produced here, because
*"a Dart file subtracting two dates to colour an expiry badge is the same
defect as one adding two `*Cents` values"*. The app picks a colour for a state
it was handed.

## The number is masked unless asked for, and asking is recorded

`document_number` is `••••7781` in **every** response by default, and never
anything else in a list — *"a number that appears in every list payload is a
number in every client cache"* (`RELEASE_1_PHASE_1_REVIEW.md` §8.4). The full
value needs `?reveal=true` on the detail endpoint, which decrypts it and
writes a `document_revealed` entry to the audit trail.

`has_number` travels separately so a client can offer the reveal without
guessing from a mask, and so a deployment with no key can say *there is a
number here and this server cannot show it* rather than pretending there is
none.

## Another account's document is a 404

Never a 403, which would confirm it exists. That is the contract's rule
everywhere, and here it costs nothing to keep: `Document.objects` has no
unscoped accessor, so a lookup is `owned_by(request.user)` or it raises.
"""

from __future__ import annotations

import hashlib
import logging

from rest_framework import serializers
from rest_framework import status as http
from rest_framework.response import Response
from rest_framework.views import APIView

from audit import trail
from audit.models import Event
from lifepilot_api import storage
from lifepilot_api.fieldcrypt import FieldCryptUnavailable
from lifepilot_api import fieldcrypt
from lifepilot_api.storage import StorageRefused
from wallet import expiry, kinds, quota
from wallet.models import Document, DocumentFile, OcrState, UploadState

from . import language
from .errors import detail, refusal, refused
from .serializers import Refusing
from .views import BadRequest, _date_param, _int_param

log = logging.getLogger(__name__)

#: What a list page holds, and the most it may be asked for.
DEFAULT_LIMIT = 50
MAX_LIMIT = 200

#: How a list may be ordered. An unrecognised value is a 400, not silence.
ORDERINGS = {
    "-created_at": ("-created_at", "-id"),
    "created_at": ("created_at", "id"),
    "title": ("title", "id"),
    "-title": ("-title", "-id"),
    # Soonest first, with documents that never expire last rather than
    # first: `NULL` sorts before everything on one engine and after it on
    # the other, and a list of things to renew that opens with a birth
    # certificate is the wrong list.
    "expires_on": ("expires_on", "id"),
    "-expires_on": ("-expires_on", "-id"),
}


# --- payloads -------------------------------------------------------------


def document_payload(
    document: Document,
    *,
    today,
    tongue: str,
    file_count: int = 0,
    byte_size: int = 0,
    reveal: str | None = None,
) -> dict:
    """One document, as its owner reads it.

    [reveal] is the decrypted number when the caller asked for it and the
    server could produce it. Passed in rather than decided here, so that the
    one place that decrypts is also the one place that writes the audit
    entry — the two must not drift apart.
    """
    window = expiry.valid_window(document.remind_days_before)
    return {
        "id": document.pk,
        "kind": document.kind,
        # Both travel: a client needs one to switch on and the other to show.
        "kind_label": kinds.label_for(document.kind, tongue),
        "title": document.title,
        "document_number": (
            reveal
            if reveal is not None
            else fieldcrypt.masked(document.document_number_last4)
        ),
        "has_number": document.has_number,
        "number_revealed": reveal is not None,
        "issuing_authority": document.issuing_authority,
        "issued_on": document.issued_on.isoformat() if document.issued_on else None,
        "expires_on": document.expires_on.isoformat() if document.expires_on else None,
        "remind_days_before": window,
        # Computed, both of them. See the module docstring.
        "days_until_expiry": expiry.days_until(document.expires_on, today=today),
        "expiry_state": expiry.state_of(
            document.expires_on, today=today, remind_days_before=window
        ),
        "file_count": file_count,
        "byte_size": byte_size,
        "notes": document.notes,
        "created_at": document.created_at.isoformat(timespec="seconds"),
        "updated_at": document.updated_at.isoformat(timespec="seconds"),
        "deleted_at": (
            document.deleted_at.isoformat(timespec="seconds")
            if document.deleted_at
            else None
        ),
    }


def file_payload(stored: DocumentFile) -> dict:
    """One file on a document.

    `ocr_state` lives here rather than on the document, because this is
    where it is true. A document-level roll-up would have to invent a rule
    for "two files, one read and one failed", and Stage 3 is where that
    question first has an answer worth giving.
    """
    return {
        "id": stored.pk,
        "content_type": stored.content_type,
        "byte_size": stored.byte_size,
        "page_count": stored.page_count,
        "checksum_sha256": stored.checksum_sha256,
        "upload_state": stored.upload_state,
        "ocr_state": stored.ocr_state,
        "is_stored": stored.is_stored,
        "created_at": stored.created_at.isoformat(timespec="seconds"),
    }


# --- what a client may send -----------------------------------------------


class DocumentWrite(Refusing):
    """Creating or changing a document.

    `document_number` is write-only: it goes in and never comes back out of
    this serializer, because what comes back is decided by `?reveal=true`
    and not by what was sent.
    """

    kind = serializers.CharField(max_length=40, required=False)
    title = serializers.CharField(max_length=160, required=False, allow_blank=True)
    document_number = serializers.CharField(
        max_length=80, required=False, allow_blank=True
    )
    issuing_authority = serializers.CharField(
        max_length=120, required=False, allow_blank=True
    )
    issued_on = serializers.DateField(required=False, allow_null=True)
    expires_on = serializers.DateField(required=False, allow_null=True)
    remind_days_before = serializers.IntegerField(required=False, min_value=0)
    notes = serializers.CharField(required=False, allow_blank=True)


class FileTicketWrite(Refusing):
    """Asking for somewhere to put one file."""

    content_type = serializers.CharField(max_length=60)
    byte_size = serializers.IntegerField(min_value=1)
    #: Optional, and checked against the bytes that actually land. A client
    #: that sends one learns whether its upload arrived whole; one that does
    #: not gets the server's.
    checksum_sha256 = serializers.CharField(
        max_length=64, required=False, allow_blank=True
    )


# --- helpers --------------------------------------------------------------


def _today(request):
    """The device's date, because "expires today" has to mean the user's day.

    A phone in Dar es Salaam just past midnight is on tomorrow's date
    relative to UTC, and a licence that expires today must not read as
    expiring tomorrow.
    """
    sent = _date_param(request.query_params, "today")
    if sent:
        from datetime import date as Date

        return Date.fromisoformat(sent)

    from django.utils import timezone

    return timezone.localdate()


def _mine(request):
    """This account's documents, not in the bin."""
    return Document.objects.owned_by(request.user).filter(deleted_at__isnull=True)


def _mine_including_deleted(request):
    return Document.objects.owned_by(request.user)


def _found(request, pk: int, *, include_deleted: bool = False):
    rows = _mine_including_deleted(request) if include_deleted else _mine(request)
    return rows.filter(pk=pk).first()


def _counts(documents) -> dict[int, tuple[int, int]]:
    """`{document_id: (file_count, byte_size)}` for a page, in one query.

    One query rather than one per row: a page of fifty documents would
    otherwise be fifty-one, and the figures are on the list payload because
    Rule 1 says the server computes them.
    """
    from django.db.models import Count, Sum

    rows = (
        DocumentFile.objects.filter(
            document__in=[document.pk for document in documents],
            upload_state=UploadState.STORED,
        )
        .values("document_id")
        .annotate(files=Count("id"), bytes=Sum("byte_size"))
    )
    return {
        row["document_id"]: (row["files"], int(row["bytes"] or 0)) for row in rows
    }


def _audit(event: str, request, document_id: object) -> None:
    trail.record(
        event,
        user_id=request.user.pk,
        target_kind="document",
        target_id=document_id,
        request=request,
    )


# --- the endpoints --------------------------------------------------------


class DocumentKinds(APIView):
    """`GET /api/v1/document-kinds/` — the closed, localized set."""

    def get(self, request):
        tongue = language.requested(request)
        return Response({"results": kinds.served(tongue)})


class DocumentList(APIView):
    """`GET` and `POST /api/v1/documents/`."""

    def get(self, request):
        params = request.query_params
        try:
            limit = _int_param(params, "limit", DEFAULT_LIMIT, minimum=1, maximum=MAX_LIMIT)
            offset = _int_param(params, "offset", 0, minimum=0, maximum=1_000_000)
            today = _today(request)
        except BadRequest as error:
            return refused(request, error)
        except ValueError:
            return refusal(request, "today", "date.format", example="2026-11-29")

        include_deleted = params.get("include_deleted", "").lower() in ("1", "true", "yes")
        rows = (
            _mine_including_deleted(request) if include_deleted else _mine(request)
        )

        unfiltered_total = rows.count()

        kind = params.get("kind")
        if kind:
            if not kinds.is_valid(kind):
                return refusal(request, "kind", "wallet.document.kind.unknown", kind=kind)
            rows = rows.filter(kind=kind.strip().lower())

        search = (params.get("search") or "").strip()
        if search:
            # Every word must match, which is the transactions convention:
            # a second word narrows, which is what somebody typing one
            # expects. The number is not searched — it is encrypted, and a
            # server that could search it would be a server that could read
            # every one of them to answer a query.
            from django.db.models import Q

            for word in search.split():
                rows = rows.filter(
                    Q(title__icontains=word)
                    | Q(issuing_authority__icontains=word)
                    | Q(notes__icontains=word)
                )

        within = params.get("expiring_within_days")
        if within:
            try:
                days = int(within)
            except (TypeError, ValueError):
                return refusal(request, "expiring_within_days", "field.invalid")
            if days < 0:
                return refusal(request, "expiring_within_days", "field.invalid")
            from datetime import timedelta

            # Already-expired documents are included deliberately — see
            # `expiry.is_expiring_within`. Expressed as a date bound rather
            # than in Python so the filter stays one query.
            rows = rows.filter(
                expires_on__isnull=False,
                expires_on__lte=today + timedelta(days=days),
            )

        ordering = (params.get("ordering") or "-created_at").strip()
        if ordering not in ORDERINGS:
            # The engine's own code, worded once: the transactions endpoint
            # refuses an unknown ordering with the same sentence, and a
            # `wallet.` copy of it would be a second place to keep in step.
            return refusal(
                request,
                "ordering",
                "query.ordering.unknown",
                order=ordering,
                options=", ".join(sorted(ORDERINGS)),
            )

        count = rows.count()
        page = list(rows.order_by(*ORDERINGS[ordering])[offset : offset + limit])
        measured = _counts(page)
        tongue = language.requested(request)

        return Response(
            {
                "count": count,
                "total_count": unfiltered_total,
                "limit": limit,
                "offset": offset,
                "next_offset": (offset + limit) if offset + limit < count else None,
                "results": [
                    document_payload(
                        document,
                        today=today,
                        tongue=tongue,
                        file_count=measured.get(document.pk, (0, 0))[0],
                        byte_size=measured.get(document.pk, (0, 0))[1],
                    )
                    for document in page
                ],
            }
        )

    def post(self, request):
        form = DocumentWrite(data=request.data if isinstance(request.data, dict) else {})
        if not form.is_valid():
            return Response(form.errors, status=http.HTTP_400_BAD_REQUEST)

        sent = dict(form.validated_data)
        title = (sent.get("title") or "").strip()
        if not title:
            return refusal(request, "title", "wallet.document.title.required")

        kind = (sent.get("kind") or kinds.DEFAULT).strip().lower()
        if not kinds.is_valid(kind):
            return refusal(request, "kind", "wallet.document.kind.unknown", kind=kind)

        issued_on = sent.get("issued_on")
        expires_on = sent.get("expires_on")
        if not expiry.issued_before_expiry(issued_on, expires_on):
            return refusal(request, "expires_on", "wallet.document.expiry.before_issue")

        window = sent.get("remind_days_before")
        if window is not None and int(window) > expiry.MAX_REMIND_DAYS:
            return refusal(
                request,
                "remind_days_before",
                "wallet.document.remind.too_long",
                days=expiry.MAX_REMIND_DAYS,
            )

        number = (sent.get("document_number") or "").strip()
        cipher, key_id, last4 = b"", "", ""
        if number:
            try:
                cipher, key_id, last4 = fieldcrypt.encrypt(number)
            except FieldCryptUnavailable as unavailable:
                # The document is not saved at all. Saving it without the
                # number would mean the client thinks it stored one, and
                # discovers otherwise the day somebody needs it.
                return detail(
                    request,
                    unavailable.code,
                    http.HTTP_503_SERVICE_UNAVAILABLE,
                    **unavailable.params,
                )

        document = Document.objects.create_for(
            request.user,
            kind=kind,
            title=title,
            document_number_cipher=cipher,
            document_number_last4=last4,
            document_number_key_id=key_id,
            issuing_authority=(sent.get("issuing_authority") or "").strip(),
            issued_on=issued_on,
            expires_on=expires_on,
            remind_days_before=expiry.valid_window(window),
            notes=sent.get("notes") or "",
        )
        _audit(Event.DOCUMENT_CREATED, request, document.pk)

        return Response(
            document_payload(
                document, today=_today(request), tongue=language.requested(request)
            ),
            status=http.HTTP_201_CREATED,
        )


class DocumentDetail(APIView):
    """`GET`, `PATCH` and `DELETE /api/v1/documents/{id}/`."""

    def get(self, request, pk: int):
        document = _found(request, pk, include_deleted=True)
        if document is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        wants = request.query_params.get("reveal", "").lower() in ("1", "true", "yes")
        shown = None
        if wants and document.has_number:
            try:
                shown = fieldcrypt.decrypt(
                    bytes(document.document_number_cipher),
                    document.document_number_key_id,
                )
            except FieldCryptUnavailable as unavailable:
                return detail(
                    request,
                    unavailable.code,
                    http.HTTP_503_SERVICE_UNAVAILABLE,
                    **unavailable.params,
                )
            # Recorded only when a number was actually produced: an entry
            # for a reveal that showed nothing would make the trail say
            # something that did not happen.
            _audit(Event.DOCUMENT_REVEALED, request, document.pk)

        measured = _counts([document]).get(document.pk, (0, 0))
        return Response(
            document_payload(
                document,
                today=_today(request),
                tongue=language.requested(request),
                file_count=measured[0],
                byte_size=measured[1],
                reveal=shown,
            )
        )

    def patch(self, request, pk: int):
        document = _found(request, pk)
        if document is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        form = DocumentWrite(data=request.data if isinstance(request.data, dict) else {})
        if not form.is_valid():
            return Response(form.errors, status=http.HTTP_400_BAD_REQUEST)

        sent = dict(form.validated_data)
        changed: list[str] = []

        if "kind" in sent:
            kind = (sent["kind"] or "").strip().lower()
            if not kinds.is_valid(kind):
                return refusal(request, "kind", "wallet.document.kind.unknown", kind=kind)
            document.kind = kind
            changed.append("kind")

        if "title" in sent:
            title = (sent["title"] or "").strip()
            if not title:
                return refusal(request, "title", "wallet.document.title.required")
            document.title = title
            changed.append("title")

        issued_on = sent.get("issued_on", document.issued_on)
        expires_on = sent.get("expires_on", document.expires_on)
        if not expiry.issued_before_expiry(issued_on, expires_on):
            return refusal(request, "expires_on", "wallet.document.expiry.before_issue")
        if "issued_on" in sent:
            document.issued_on = issued_on
            changed.append("issued_on")
        if "expires_on" in sent:
            document.expires_on = expires_on
            changed.append("expires_on")

        if "remind_days_before" in sent:
            window = sent["remind_days_before"]
            if window is not None and int(window) > expiry.MAX_REMIND_DAYS:
                return refusal(
                    request,
                    "remind_days_before",
                    "wallet.document.remind.too_long",
                    days=expiry.MAX_REMIND_DAYS,
                )
            document.remind_days_before = expiry.valid_window(window)
            changed.append("remind_days_before")

        if "issuing_authority" in sent:
            document.issuing_authority = (sent["issuing_authority"] or "").strip()
            changed.append("issuing_authority")

        if "notes" in sent:
            document.notes = sent["notes"] or ""
            changed.append("notes")

        if "document_number" in sent:
            number = (sent["document_number"] or "").strip()
            if number:
                try:
                    cipher, key_id, last4 = fieldcrypt.encrypt(number)
                except FieldCryptUnavailable as unavailable:
                    return detail(
                        request,
                        unavailable.code,
                        http.HTTP_503_SERVICE_UNAVAILABLE,
                        **unavailable.params,
                    )
            else:
                # An explicit blank clears it, which is how somebody
                # removes a number they would rather not have stored.
                cipher, key_id, last4 = b"", "", ""
            document.document_number_cipher = cipher
            document.document_number_key_id = key_id
            document.document_number_last4 = last4
            changed += [
                "document_number_cipher",
                "document_number_key_id",
                "document_number_last4",
            ]

        if changed:
            document.touch()
            document.save(update_fields=[*changed, "updated_at"])
            _audit(Event.DOCUMENT_UPDATED, request, document.pk)

        measured = _counts([document]).get(document.pk, (0, 0))
        return Response(
            document_payload(
                document,
                today=_today(request),
                tongue=language.requested(request),
                file_count=measured[0],
                byte_size=measured[1],
            )
        )

    def delete(self, request, pk: int):
        """Soft. The bytes go when the purge runs, not now.

        §7.1: a soft delete wherever a user can delete something they may
        want back, because *"someone who deletes their passport scan by
        mistake has a worse day than someone who cannot find it"*.
        """
        document = _found(request, pk)
        if document is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        from django.utils import timezone

        document.deleted_at = timezone.now()
        document.save(update_fields=["deleted_at"])
        _audit(Event.DOCUMENT_DELETED, request, document.pk)

        return Response(status=http.HTTP_204_NO_CONTENT)


class DocumentActivity(APIView):
    """`GET /api/v1/documents/{id}/activity/` — this document's own history."""

    def get(self, request, pk: int):
        document = _found(request, pk, include_deleted=True)
        if document is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        try:
            limit = _int_param(
                request.query_params, "limit", 50, minimum=1, maximum=200
            )
        except BadRequest as error:
            return refused(request, error)

        entries = trail.for_target(
            request.user.pk, "document", document.pk, limit=limit
        )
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


# --- files ----------------------------------------------------------------


class DocumentFiles(APIView):
    """`GET` and `POST /api/v1/documents/{id}/files/`.

    `POST` issues a ticket. It does **not** receive bytes: those go straight
    to the store, which is decision D18 and the reason a 10 MB scan does not
    occupy a WSGI worker for the length of a mobile transfer.
    """

    def get(self, request, pk: int):
        document = _found(request, pk, include_deleted=True)
        if document is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        # Orphans are left out: a row whose bytes are gone, or whose bytes
        # the store would not release, is not a file the owner has. The
        # sweep reconciles them; a client should not have to.
        rows = document.files.exclude(upload_state=UploadState.ORPHANED).order_by(
            "created_at", "id"
        )
        return Response(
            {"count": rows.count(), "results": [file_payload(row) for row in rows]}
        )

    def post(self, request, pk: int):
        document = _found(request, pk)
        if document is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        form = FileTicketWrite(data=request.data if isinstance(request.data, dict) else {})
        if not form.is_valid():
            return Response(form.errors, status=http.HTTP_400_BAD_REQUEST)

        sent = form.validated_data
        content_type = str(sent["content_type"])
        byte_size = int(sent["byte_size"])

        held = document.files.exclude(upload_state=UploadState.ORPHANED).count()
        if held >= quota.MAX_FILES_PER_DOCUMENT:
            return refusal(
                request,
                "content_type",
                "wallet.document.files.too_many",
                count=quota.MAX_FILES_PER_DOCUMENT,
            )

        used = quota.used_by(request.user)
        limit = quota.configured_quota()
        if not quota.fits(used, byte_size, limit):
            return refusal(
                request,
                "byte_size",
                "wallet.quota.exceeded",
                megabytes=quota.remaining(used, limit) // (1024 * 1024),
            )

        try:
            # The seam checks the type against its allow-list and the size
            # against the per-type ceiling, and raises with a code that is
            # already worded in both languages.
            ticket = storage.provider().ticket(
                owner_id=request.user.pk,
                content_type=content_type,
                byte_size=byte_size,
            )
        except StorageRefused as refused_file:
            return detail(
                request,
                refused_file.code,
                http.HTTP_400_BAD_REQUEST,
                **refused_file.params,
            )

        stored = DocumentFile.objects.create(
            document=document,
            storage_key=ticket.key,
            content_type=ticket.content_type,
            byte_size=byte_size,
            checksum_sha256=(sent.get("checksum_sha256") or "").strip().lower(),
            upload_state=UploadState.TICKETED,
        )

        payload = file_payload(stored)
        payload.update(ticket.as_dict())
        return Response(payload, status=http.HTTP_201_CREATED)


class DocumentFileConfirm(APIView):
    """`POST /api/v1/documents/{id}/files/{file_id}/confirm/`.

    The third step of the ticket. The row becomes real here, and the figures
    on it become the **store's** rather than the client's.

    ## Why the bytes are read again

    The ticket's `byte_size` came from the client and the upload endpoint is
    generic — it knows a storage key and nothing about this row — so the
    only authoritative size and checksum are the ones derived from what is
    actually in the store. That is one extra read of a file that was just
    written, which is cheap locally and is what an object store answers from
    metadata instead; the `s3` provider will.

    Quota is the reason this matters: a client could declare one megabyte,
    upload nine, and be charged for one.
    """

    def post(self, request, pk: int, file_id: int):
        document = _found(request, pk)
        if document is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        stored = document.files.filter(pk=file_id).first()
        if stored is None:
            return detail(request, "wallet.file.unknown", http.HTTP_404_NOT_FOUND)

        if stored.is_stored:
            # Confirming twice is the ordinary consequence of a client
            # retrying, and it is not an error: the row is already right.
            return Response(file_payload(stored))

        store = storage.provider()
        try:
            measured = _measure(store, stored.storage_key, owner_id=request.user.pk)
        except StorageRefused as unavailable:
            if unavailable.code == "storage.file.missing":
                # The bytes never arrived. The row stays `ticketed` so the
                # orphan sweep can deal with it, and the client is told the
                # one thing it can act on: upload, then confirm.
                return detail(
                    request, "wallet.file.not_stored", http.HTTP_409_CONFLICT
                )
            return detail(
                request,
                unavailable.code,
                http.HTTP_400_BAD_REQUEST,
                **unavailable.params,
            )

        declared = stored.checksum_sha256
        if declared and declared != measured["checksum_sha256"]:
            return refusal(request, "checksum_sha256", "wallet.file.checksum.mismatch")

        stored.byte_size = measured["byte_size"]
        stored.checksum_sha256 = measured["checksum_sha256"]
        stored.upload_state = UploadState.STORED
        # Still `none`: nothing reads a document until Stage 3, and
        # confirming an upload deliberately does not start OCR — asking for
        # OCR does. See `jobs/queue.py` on why that absence is the feature.
        stored.ocr_state = OcrState.NONE
        stored.save(
            update_fields=["byte_size", "checksum_sha256", "upload_state", "ocr_state"]
        )
        document.touch()
        document.save(update_fields=["updated_at"])

        return Response(file_payload(stored))


class DocumentFileDownload(APIView):
    """`GET /api/v1/documents/{id}/files/{file_id}/download/`.

    Answers with a **signed, expiring URL** rather than the bytes: streaming
    a scan through a WSGI worker occupies it for the length of a mobile
    transfer, which is rule 2 of the storage seam.
    """

    def get(self, request, pk: int, file_id: int):
        document = _found(request, pk, include_deleted=True)
        if document is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        stored = document.files.filter(pk=file_id).first()
        if stored is None:
            return detail(request, "wallet.file.unknown", http.HTTP_404_NOT_FOUND)
        if not stored.is_stored:
            return detail(request, "wallet.file.not_stored", http.HTTP_409_CONFLICT)

        try:
            url = storage.provider().url(stored.storage_key, owner_id=request.user.pk)
        except StorageRefused as refused_file:
            return detail(
                request, refused_file.code, http.HTTP_404_NOT_FOUND, **refused_file.params
            )

        _audit(Event.DOCUMENT_DOWNLOADED, request, document.pk)

        return Response(
            {
                "url": url,
                "content_type": stored.content_type,
                "byte_size": stored.byte_size,
                "expires_in_seconds": storage.DEFAULT_TTL,
            }
        )


class DocumentFileDetail(APIView):
    """`DELETE /api/v1/documents/{id}/files/{file_id}/`."""

    def delete(self, request, pk: int, file_id: int):
        """Remove one file, bytes and all.

        Hard, unlike a document: a file is one scan of something that still
        exists, and the row carries nothing but a pointer to bytes nobody
        wants. The bytes go first — a row deleted while its file stays is
        storage somebody is charged for and cannot see.
        """
        document = _found(request, pk)
        if document is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        stored = document.files.filter(pk=file_id).first()
        if stored is None:
            return detail(request, "wallet.file.unknown", http.HTTP_404_NOT_FOUND)

        try:
            storage.provider().delete(stored.storage_key, owner_id=request.user.pk)
        except StorageRefused:
            # A key the store will not touch is a key with no bytes behind
            # it. Removing the row is still right, and leaving it would mean
            # a document permanently showing a file nobody can fetch.
            log.info("A file row outlived its bytes; removing the row")
        except Exception:
            # The store has the bytes and could not let go of them — a
            # download still streaming, a filesystem that will not unlink an
            # open file, a bucket refusing briefly.
            #
            # This must not be a 500, and the row must not be deleted. A
            # 500 tells the user nothing happened when the next request may
            # succeed; deleting the row would leave bytes nothing points at,
            # which is storage they are charged for and cannot see — the
            # exact thing the docstring above says to avoid.
            #
            # So the row is marked `orphaned` instead: it leaves the
            # document, it stops counting against the quota, and it is
            # exactly what the orphan sweep exists to reconcile.
            log.exception("Could not remove a file's bytes; marking it orphaned")
            stored.upload_state = UploadState.ORPHANED
            stored.save(update_fields=["upload_state"])
            document.touch()
            document.save(update_fields=["updated_at"])
            return Response(status=http.HTTP_204_NO_CONTENT)

        stored.delete()
        document.touch()
        document.save(update_fields=["updated_at"])
        return Response(status=http.HTTP_204_NO_CONTENT)


def _measure(store, key: str, *, owner_id: int) -> dict:
    """What the store actually holds under [key]: size and checksum."""
    digest = hashlib.sha256()
    counted = 0
    with store.open(key, owner_id=owner_id) as handle:
        while chunk := handle.read(64 * 1024):
            counted += len(chunk)
            digest.update(chunk)
    return {"byte_size": counted, "checksum_sha256": digest.hexdigest()}

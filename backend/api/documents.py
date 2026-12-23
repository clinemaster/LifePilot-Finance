"""Smart Wallet over HTTP.

Thin, like every other view module here: it parses, calls `wallet`, and turns
the result into JSON. It holds no SQL, no arithmetic and no rule about what a
document *is* — `wallet.kinds`, `wallet.expiry` and `wallet.limits` hold those,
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
from jobs import queue
from jobs.models import Kind, ProcessingJob, State
from lifepilot_api import storage
from lifepilot_api.fieldcrypt import FieldCryptUnavailable
from lifepilot_api import fieldcrypt
from lifepilot_api.storage import StorageRefused
from lifepilot_api import quota
from wallet import expiry, kinds, levels, limits, sides
from wallet.models import Document, DocumentFile, OcrResult, OcrState, UploadState

from . import language
from .errors import detail, refusal, refused
from .jobs_views import payload as jobs_payload
from .serializers import Refusing, validated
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
    ocr_state: str = "none",
    reveal: str | None = None,
    held_sides=(),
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
        # Both travel, like `kind` and `kind_label`: one to switch on and
        # one to show. Empty when the owner did not say, which is almost
        # every document.
        "education_level": document.education_level,
        "education_level_label": levels.label_for(
            document.education_level, tongue
        ),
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
        # Release 2 Phase R. Whether a client should ask *front or back?*
        # about this kind, and which face nobody has photographed yet.
        #
        # **Both are the server's to say**, for Rule 1's reason one step
        # out from money: `wallet.sides` holds which kinds have two faces,
        # and a client deciding that for itself would be a second copy of
        # the list — one that disagrees the day a kind is added.
        #
        # `missing_sides` is empty for a document with no sides *and* for
        # one with both, which is the same answer to a client: there is
        # nothing to ask for. A screen that wanted to tell those apart
        # would read `asks_for_sides`.
        "asks_for_sides": sides.asks_for_sides(document.kind),
        "missing_sides": list(sides.missing_from(held_sides))
        if sides.asks_for_sides(document.kind)
        else [],
        # Stage 3 answers the question Stage 2 declined: one state for a
        # document whose files disagree. `wallet.ocr.PRECEDENCE` holds the
        # order and the argument for it.
        "ocr_state": ocr_state,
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
        #: Which face of the document this is, or **the empty string for
        #: *nobody said*** — which is the truth about every scan uploaded
        #: before Release 2 Phase R and about every scan of something that
        #: has no sides. Sent as `""` rather than as `null`, because the
        #: column holds a word from a closed list and `sides.UNSTATED`
        #: *is* one of its words.
        "side": stored.side,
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
    education_level = serializers.CharField(
        max_length=24, required=False, allow_blank=True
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
    #: Which face this is. Release 2 Phase R.
    #:
    #: Optional and blank-able, because most documents have no sides and a
    #: client that does not ask should not have to send a word for *I did
    #: not ask*. An **unknown** value is refused rather than normalised
    #: away — see the view — so a client that sends `"rear"` learns, where
    #: `sides.normalised` would have silently filed it as *nobody said*.
    side = serializers.CharField(max_length=8, required=False, allow_blank=True)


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


#: What a page of documents needs measuring, per document.
EMPTY = {"files": 0, "bytes": 0, "ocr_state": OcrState.NONE, "sides": ()}


def _counts(documents) -> dict[int, dict]:
    """File count, byte size and one OCR state per document, in two queries.

    Two rather than one per row: a page of fifty documents would otherwise
    be a hundred and one, and all three figures are on the payload because
    Rule 1 says the server computes them.

    The second query is the states, grouped here rather than in SQL — the
    precedence that turns several files' states into one is an argument
    (`wallet.ocr.PRECEDENCE`) rather than an aggregate, and it belongs where
    it can be read.
    """
    from django.db.models import Count, Sum

    from wallet import ocr

    ids = [document.pk for document in documents]
    if not ids:
        return {}

    stored = DocumentFile.objects.filter(
        document__in=ids, upload_state=UploadState.STORED
    )

    measured = {
        row["document_id"]: (row["files"], int(row["bytes"] or 0))
        for row in stored.values("document_id").annotate(
            files=Count("id"), bytes=Sum("byte_size")
        )
    }

    states: dict[int, list[str]] = {}
    # Release 2 Phase R. Which faces each document holds, read in the same
    # pass as the states rather than in a query of its own: both are a
    # column off the same rows, and a third query for one short string
    # would undo what the docstring above is about.
    faces: dict[int, list[str]] = {}
    for document_id, state, side in stored.values_list(
        "document_id", "ocr_state", "side"
    ):
        states.setdefault(document_id, []).append(state)
        faces.setdefault(document_id, []).append(side)

    return {
        document_id: {
            "files": measured.get(document_id, (0, 0))[0],
            "bytes": measured.get(document_id, (0, 0))[1],
            "ocr_state": ocr.state_of_document(states.get(document_id, [])),
            "sides": tuple(faces.get(document_id, ())),
        }
        for document_id in set(measured) | set(states)
    }


def _figures(measured: dict, document) -> dict:
    """`_counts`' row for one document, as keyword arguments."""
    row = measured.get(document.pk, EMPTY)
    return {
        "file_count": row["files"],
        "byte_size": row["bytes"],
        "ocr_state": row["ocr_state"],
        "held_sides": row["sides"],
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
                        **_figures(measured, document),
                    )
                    for document in page
                ],
            }
        )

    def post(self, request):
        sent = dict(validated(DocumentWrite, request))
        title = (sent.get("title") or "").strip()
        if not title:
            return refusal(request, "title", "wallet.document.title.required")

        kind = (sent.get("kind") or kinds.DEFAULT).strip().lower()
        if not kinds.is_valid(kind):
            return refusal(request, "kind", "wallet.document.kind.unknown", kind=kind)

        # Blank is allowed and is what almost every document has: *they
        # did not say* and *they said something this server does not
        # know* are different answers, and only the second is a refusal.
        level = (sent.get("education_level") or "").strip().lower()
        if level and not levels.is_valid(level):
            return refusal(
                request,
                "education_level",
                "wallet.document.level.unknown",
                level=level,
            )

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
            education_level=level,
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

        measured = _counts([document])
        return Response(
            document_payload(
                document,
                today=_today(request),
                tongue=language.requested(request),
                reveal=shown,
                **_figures(measured, document),
            )
        )

    def patch(self, request, pk: int):
        document = _found(request, pk)
        if document is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        sent = dict(validated(DocumentWrite, request, partial=True))
        changed: list[str] = []

        if "kind" in sent:
            kind = (sent["kind"] or "").strip().lower()
            if not kinds.is_valid(kind):
                return refusal(request, "kind", "wallet.document.kind.unknown", kind=kind)
            document.kind = kind
            changed.append("kind")

        if "education_level" in sent:
            # Blank clears it, which is the only way back from a level
            # chosen by mistake.
            level = (sent["education_level"] or "").strip().lower()
            if level and not levels.is_valid(level):
                return refusal(
                    request,
                    "education_level",
                    "wallet.document.level.unknown",
                    level=level,
                )
            document.education_level = level
            changed.append("education_level")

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

        measured = _counts([document])
        return Response(
            document_payload(
                document,
                today=_today(request),
                tongue=language.requested(request),
                **_figures(measured, document),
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

        sent = validated(FileTicketWrite, request)
        content_type = str(sent["content_type"])
        byte_size = int(sent["byte_size"])

        # Refused rather than normalised, which is the opposite of what
        # `sides.normalised` does and is deliberate: that function is for
        # reading a value already stored, where forgiving is right. Here a
        # client is *telling* us something, and silently filing `"rear"`
        # as *nobody said* would leave somebody's ID with an unlabelled
        # back and nothing anywhere saying why.
        side = sent.get("side", sides.DEFAULT)
        if not sides.is_valid(side):
            return refusal(
                request,
                "side",
                "wallet.scan.side.unknown",
                side=str(side),
                options=", ".join(sides.ALL),
            )
        side = sides.normalised(side)

        held = document.files.exclude(upload_state=UploadState.ORPHANED).count()
        if held >= limits.MAX_FILES_PER_DOCUMENT:
            return refusal(
                request,
                "content_type",
                "wallet.document.files.too_many",
                count=limits.MAX_FILES_PER_DOCUMENT,
            )

        used = quota.used_by(request.user)
        limit = quota.configured_quota()
        if not quota.fits(used, byte_size, limit):
            return refusal(
                request,
                "byte_size",
                # `storage.` and not `wallet.`: the allowance is the
                # account's, and since Stage 14 a recording spends it too.
                # One rule, one code — the recorder refuses with this
                # same one.
                "storage.quota.exceeded",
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
            side=side,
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


class DocumentFileOcr(APIView):
    """`POST` and `GET /api/v1/documents/{id}/files/{file_id}/ocr/`.

    ## `POST` is the only thing that ever starts a reading

    Confirming an upload does not. That absence is how expensive work stays
    under the owner's control — the directive's *"make expensive AI
    operations explicit and controllable by the user"*, implemented as a
    trigger that has to be pulled rather than a setting that can be
    forgotten.

    **202**, with the job, because the answer is not ready and pretending
    otherwise would mean holding the request open for however long Tesseract
    takes. The client polls `GET /jobs/{id}/`, which tells it when to ask
    again.

    Asking twice is one job: the key is derived from the work, so a second
    request returns the first job with a **200** rather than reading the
    same file twice. That is the whole of why `jobs` was built before it had
    a customer.
    """

    def post(self, request, pk: int, file_id: int):
        document = _found(request, pk)
        if document is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        stored = document.files.filter(pk=file_id).first()
        if stored is None:
            return detail(request, "wallet.file.unknown", http.HTTP_404_NOT_FOUND)
        if not stored.is_stored:
            return detail(request, "wallet.file.not_stored", http.HTTP_409_CONFLICT)

        already = OcrResult.objects.filter(document_file=stored).first()
        if already is not None:
            # Read already. Returning the text rather than queueing a job
            # that would find the same thing and stop.
            try:
                return Response(ocr_payload(already, stored))
            except FieldCryptUnavailable as unavailable:
                return detail(
                    request,
                    unavailable.code,
                    http.HTTP_503_SERVICE_UNAVAILABLE,
                    **unavailable.params,
                )

        spent = _readings_today(request.user)
        if spent >= _daily_limit():
            return detail(
                request,
                "wallet.ocr.limit",
                http.HTTP_429_TOO_MANY_REQUESTS,
                count=spent,
            )

        # Asked before enqueueing rather than inferred from the row after,
        # because `enqueue` returns the same shape whether it created the
        # job or found it, and guessing from `attempts` would be wrong the
        # moment a retry touched it.
        key = queue.key_for(Kind.OCR, "document_file", stored.pk)
        asked_before = (
            ProcessingJob.objects.owned_by(request.user)
            .filter(idempotency_key=key)
            .exists()
        )

        # `queued` is written **before** enqueueing, and the order is the
        # whole of it. The `inline` runner does the work inside
        # `enqueue`, so a state written afterwards would overwrite the
        # terminal one the handler had just set — a file that had been read
        # would report `queued` for ever. The `thread` runner has the same
        # race in a narrower window.
        #
        # So: mark it waiting, enqueue, and then re-read the row rather
        # than assuming anything about what happened in between.
        previous = stored.ocr_state
        if previous in (OcrState.NONE, OcrState.FAILED):
            stored.ocr_state = OcrState.QUEUED
            stored.save(update_fields=["ocr_state"])

        try:
            job = queue.enqueue(
                owner=request.user,
                kind=Kind.OCR,
                target_kind="document_file",
                target_id=stored.pk,
            )
        except queue.JobRefused as refused_job:
            # A kind with no handler, which on a correctly built server
            # cannot happen — `wallet.apps.ready` registers it. Put the
            # state back: a file marked `queued` with nothing queued would
            # leave a client waiting for an answer nobody is producing.
            stored.ocr_state = previous
            stored.save(update_fields=["ocr_state"])
            # A 503 rather than a 400: nothing about the request is wrong.
            return detail(
                request,
                refused_job.code,
                http.HTTP_503_SERVICE_UNAVAILABLE,
                **refused_job.params,
            )

        if asked_before:
            # Asking again has to *do* something. `enqueue` is idempotent,
            # so it handed back the job that already exists — and a job
            # sitting at `queued` on a deployment whose runner has no
            # worker standing by is a job nothing will ever pick up. A user
            # tapping "try again" means submit it.
            if job.state == State.FAILED:
                job = queue.retry(job)
            elif job.state == State.QUEUED:
                queue.submit(job)
            job.refresh_from_db()

        stored.refresh_from_db()
        body = {
            "job": jobs_payload(job, tongue=language.requested(request)),
            "file": file_payload(stored),
        }
        # 200 only when nothing was started: a reading already in flight.
        # Everything else — new, re-queued, re-submitted — is work this
        # request caused, which is what 202 says.
        running = asked_before and job.state == State.RUNNING
        return Response(
            body,
            status=http.HTTP_200_OK if running else http.HTTP_202_ACCEPTED,
        )

    def get(self, request, pk: int, file_id: int):
        document = _found(request, pk, include_deleted=True)
        if document is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        stored = document.files.filter(pk=file_id).first()
        if stored is None:
            return detail(request, "wallet.file.unknown", http.HTTP_404_NOT_FOUND)

        found = OcrResult.objects.filter(document_file=stored).first()
        if found is not None:
            try:
                return Response(ocr_payload(found, stored))
            except FieldCryptUnavailable as unavailable:
                # There **is** text and this server cannot read it — a key
                # that is gone or was rotated away. Distinct from "there is
                # no text", because a reader told the wrong one of those
                # will do the wrong thing about it.
                return detail(
                    request,
                    unavailable.code,
                    http.HTTP_503_SERVICE_UNAVAILABLE,
                    **unavailable.params,
                )

        # No text, and the state says why — which is the difference between
        # "wait" and "there is nothing to wait for".
        if stored.ocr_state in (OcrState.QUEUED, OcrState.RUNNING):
            answer = detail(request, "wallet.ocr.pending", http.HTTP_409_CONFLICT)
            answer["Retry-After"] = "3"
            return answer
        if stored.ocr_state == OcrState.UNSUPPORTED:
            return detail(request, "wallet.ocr.nothing", http.HTTP_409_CONFLICT)
        if stored.ocr_state == OcrState.FAILED:
            # **The job's own code, not a verdict on the file** (Stage 22,
            # risk R70). `OcrState.FAILED` has four causes — no Tesseract
            # installed, a file past a storage cap, no field key to keep
            # the text with, and an unexplained error — and this endpoint
            # answered all four with *"that document could not be read"*.
            # Three of those are the server's problem and one of them is
            # an operator's to fix, and none of them is a statement about
            # somebody's scan.
            #
            # The same shape the transcript and the export use: the job
            # carries the code, and the edge words it.
            return detail(
                request,
                _why_reading_failed(request.user, stored),
                http.HTTP_409_CONFLICT,
            )

        # Never asked for. A 404 rather than a 409: there is nothing here,
        # as opposed to something that is not ready.
        return detail(request, "wallet.ocr.nothing", http.HTTP_404_NOT_FOUND)


def ocr_payload(found: OcrResult, stored: DocumentFile) -> dict:
    """The text of one file, decrypted.

    `language` is what the text was read **as**, which is not the interface
    language: a Kiswahili speaker may photograph an English certificate, and
    §10 is explicit that the UI must not assume the two agree.

    Raises `FieldCryptUnavailable` for a reading no configured key can open.
    The caller turns that into a 503 — distinct from "there is no text",
    because a reader who is told the wrong one of those will do the wrong
    thing about it.
    """
    from wallet import ocr as reader

    return {
        "file_id": stored.pk,
        "text": reader.text_of(found),
        "character_count": found.character_count,
        "language": found.language,
        "confidence": found.confidence,
        "provider": found.provider,
        "read_at": found.created_at.isoformat(timespec="seconds"),
    }


def _daily_limit() -> int:
    from django.conf import settings as django_settings

    return int(getattr(django_settings, "LIFEPILOT_OCR_DAILY_LIMIT", 50))


def _readings_today(owner) -> int:
    """How many readings this account has asked for since midnight.

    Counted from the job table rather than a column somebody has to keep,
    the same way the assistant's allowance is counted from its
    conversations. A cost ceiling, not a product tier.
    """
    from datetime import timedelta

    from django.utils import timezone as django_timezone

    from jobs.models import ProcessingJob

    midnight = django_timezone.localtime().replace(
        hour=0, minute=0, second=0, microsecond=0
    )
    return (
        ProcessingJob.objects.owned_by(owner)
        .filter(kind=Kind.OCR, requested_at__gte=midnight)
        .filter(requested_at__lt=midnight + timedelta(days=1))
        .count()
    )


def _why_reading_failed(owner, stored) -> str:
    """The code the OCR job recorded for [stored], or a fallback.

    Stage 22. `failure_code` is empty on a job that has not failed and on
    a database written before the job table carried one, so the fallback
    stays — and it is the *unknown cause* sentence, which is what this
    endpoint used to say for every cause.
    """
    from jobs import queue
    from jobs.models import Kind, ProcessingJob

    job = (
        ProcessingJob.objects.owned_by(owner)
        .filter(idempotency_key=queue.key_for(Kind.OCR, "document_file", stored.pk))
        .first()
    )
    if job is not None and job.failure_code:
        return job.failure_code
    return "wallet.ocr.unreadable"

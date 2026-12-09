"""Sharing one document with somebody who has no account.

Phase 2 Stage 4. Four endpoints, three of them ordinary and one of them the
**most exposed surface in this product**: `GET /api/v1/shares/{token}/` takes
no credential, by design, because the person opening it is a landlord or a
clerk and not a LifePilot user.

`RELEASE_1_PHASE_1_REVIEW.md` §11.5 lists the constraints that make that
safe, and each one is implemented here rather than intended:

| Constraint | Where |
|---|---|
| Tokens stored hashed and shown once | `wallet.shares.new_token`; `ShareList.post` returns it and nothing else ever can |
| Mandatory, server-capped expiry | `shares.valid_hours`, a week |
| Identical 404 for expired, revoked, exhausted and never-existed | `ShareResolve._gone` — one function, one answer |
| Metadata plus a short-lived file URL, never the bytes | `ShareResolve.get` |
| Never `document_number` | The payload has no such field to forget |
| Its own aggressive throttle | `ShareThrottle`, keyed by address |
| Every resolution recorded, with its source address | `Event.SHARE_RESOLVED`, which `audit.trail` already treats as address-worthy |

## The two things that are not in that list, and are here anyway

**The OCR text is excluded.** §11.5 could not mention it because OCR did not
exist when it was written. The text of a NIDA card contains the number the
payload deliberately omits, so including it would hand over by the back door
exactly what the front door refuses.

**The owner's notes are excluded.** `notes` is where somebody writes "in the
blue folder, renew before the trip" — an annotation for themselves, not for
the person they are showing a licence to.

## What the owner sees, and what a stranger sees

Two different payloads on purpose. The owner's listing names the state —
`active`, `expired`, `revoked`, `exhausted` — because they are entitled to
know which of their links is which. The stranger's resolution collapses all
four into one 404, because *"different responses let someone enumerate which
tokens were once real"*.
"""

from __future__ import annotations

import logging

from django.db.models import F, Q
from django.utils import timezone
from rest_framework import serializers
from rest_framework import status as http
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView

from audit import trail
from audit.models import Event
from lifepilot_api import storage
from lifepilot_api.storage import StorageRefused
from wallet import kinds, shares
from wallet.models import Document, DocumentShare, UploadState

from . import language
from .errors import detail, refusal
from .serializers import Refusing
from .throttling import AccountScopedThrottle

log = logging.getLogger(__name__)


class ShareThrottle(AccountScopedThrottle):
    """The strictest ceiling in the service.

    `GET /shares/{token}/` takes no credential, so for every caller that
    matters this counts per **address** — which is the only key such a
    caller has, and the reason `AccountScopedThrottle` falls back to
    `REMOTE_ADDR` rather than to a header anybody can set.

    A 256-bit token means guessing is not a strategy, so this is not really
    about enumeration: it is about one address being able to pull an
    unbounded number of signed file URLs out of a link it has, and about
    the bandwidth that costs.
    """

    scope = "shares"


class ShareWrite(Refusing):
    """Asking for a link."""

    expires_in_hours = serializers.IntegerField()
    max_views = serializers.IntegerField(required=False, allow_null=True)


def owner_payload(share: DocumentShare, *, now) -> dict:
    """One share, as its **owner** reads it.

    No token: this server cannot produce it, and a listing that could would
    be a listing worth stealing.
    """
    state = shares.state_of(
        now=now,
        expires=share.expires_at,
        revoked=share.revoked_at,
        views=share.view_count,
        max_views=share.max_views,
    )
    return {
        "id": share.pk,
        "state": state,
        "is_active": state == shares.ACTIVE,
        "expires_at": share.expires_at.isoformat(timespec="seconds"),
        "max_views": share.max_views,
        "view_count": share.view_count,
        "views_left": shares.views_left(share.view_count, share.max_views),
        "revoked_at": (
            share.revoked_at.isoformat(timespec="seconds")
            if share.revoked_at
            else None
        ),
        "created_at": share.created_at.isoformat(timespec="seconds"),
    }


def _mine(request, pk: int) -> Document | None:
    return (
        Document.objects.owned_by(request.user)
        .filter(pk=pk, deleted_at__isnull=True)
        .first()
    )


class ShareList(APIView):
    """`GET` and `POST /api/v1/documents/{id}/shares/`."""

    def get(self, request, pk: int):
        document = _mine(request, pk)
        if document is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        now = timezone.now()
        rows = document.shares.order_by("-created_at", "-id")
        return Response(
            {
                "count": rows.count(),
                "results": [owner_payload(share, now=now) for share in rows],
            }
        )

    def post(self, request, pk: int):
        document = _mine(request, pk)
        if document is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        form = ShareWrite(data=request.data if isinstance(request.data, dict) else {})
        if not form.is_valid():
            return Response(form.errors, status=http.HTTP_400_BAD_REQUEST)

        hours = shares.valid_hours(form.validated_data["expires_in_hours"])
        if hours is None:
            # Refused rather than clamped: a share's lifetime is a decision
            # somebody is making about another person's access to their
            # identity document, and quietly giving them a week when they
            # asked for a year is answering a question they did not ask.
            return refusal(
                request,
                "expires_in_hours",
                "wallet.share.duration.too_long",
                hours=shares.MAX_HOURS,
            )

        cap = shares.valid_views(form.validated_data.get("max_views"))
        if cap is not None and cap < 1:
            return refusal(request, "max_views", "wallet.share.views.invalid")

        token, token_hash = shares.new_token()
        share = DocumentShare.objects.create(
            document=document,
            token_hash=token_hash,
            expires_at=shares.expires_at(now=timezone.now(), hours=hours),
            max_views=cap,
        )
        trail.record(
            Event.SHARE_CREATED,
            user_id=request.user.pk,
            target_kind="share",
            target_id=share.pk,
            request=request,
        )

        body = owner_payload(share, now=timezone.now())
        # The one and only time this value exists outside the caller's own
        # client. Everything else in this module works from the hash.
        body["token"] = token
        body["path"] = f"/api/v1/shares/{token}/"
        return Response(body, status=http.HTTP_201_CREATED)


class ShareDetail(APIView):
    """`DELETE /api/v1/documents/{id}/shares/{share_id}/` — revoke."""

    def delete(self, request, pk: int, share_id: int):
        document = _mine(request, pk)
        if document is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        share = document.shares.filter(pk=share_id).first()
        if share is None:
            return detail(request, "wallet.share.unknown", http.HTTP_404_NOT_FOUND)

        if not share.is_revoked:
            # Revoking twice is not an error — the link is dead either way,
            # and a 409 would make a client that lost a response afraid to
            # retry the one operation it should never hesitate over.
            share.revoked_at = timezone.now()
            share.save(update_fields=["revoked_at"])
            trail.record(
                Event.SHARE_REVOKED,
                user_id=request.user.pk,
                target_kind="share",
                target_id=share.pk,
                request=request,
            )

        return Response(status=http.HTTP_204_NO_CONTENT)


class ShareResolve(APIView):
    """`GET /api/v1/shares/{token}/` — **unauthenticated**.

    The most exposed endpoint in the product. Everything it does not say is
    as deliberate as everything it does.
    """

    authentication_classes: list = []
    permission_classes = [AllowAny]
    throttle_classes = [ShareThrottle]

    def get(self, request, token: str):
        now = timezone.now()
        share = (
            DocumentShare.objects.select_related("document")
            .filter(
                token_hash=shares.hash_token(token),
                document__deleted_at__isnull=True,
            )
            .first()
        )

        if share is None:
            return self._gone(request)

        state = shares.state_of(
            now=now,
            expires=share.expires_at,
            revoked=share.revoked_at,
            views=share.view_count,
            max_views=share.max_views,
        )
        if state != shares.ACTIVE:
            return self._gone(request)

        if not self._count_one_view(share, now=now):
            # Somebody else used the last view between the check above and
            # this update. A conditional UPDATE is what makes that a loss
            # rather than an over-run.
            return self._gone(request)

        document = share.document
        tongue = language.requested(request)

        # Recorded **with** the address, which `audit.trail` treats as the
        # point of this particular event: "somebody opened your shared
        # document" is not an answer without one. Written against the
        # document's owner, because they are the person entitled to read it.
        trail.record(
            Event.SHARE_RESOLVED,
            user_id=document.owner_id,
            target_kind="document",
            target_id=document.pk,
            request=request,
        )

        return Response(
            {
                # What the document is, and nothing about who keeps it.
                "kind": document.kind,
                "kind_label": kinds.label_for(document.kind, tongue),
                "title": document.title,
                "issuing_authority": document.issuing_authority,
                "issued_on": (
                    document.issued_on.isoformat() if document.issued_on else None
                ),
                "expires_on": (
                    document.expires_on.isoformat() if document.expires_on else None
                ),
                # Deliberately absent: `document_number` in any form,
                # `notes`, the OCR text, the owner's email, every id but the
                # files', and anything about the account's other documents.
                "files": self._files(document, tongue=tongue),
                "share": {
                    "expires_at": share.expires_at.isoformat(timespec="seconds"),
                    "views_left": shares.views_left(
                        share.view_count + 1, share.max_views
                    ),
                },
            }
        )

    # --- the parts that need arguing --------------------------------------

    @staticmethod
    def _count_one_view(share: DocumentShare, *, now) -> bool:
        """Count this opening, refusing to go past the cap. Atomic.

        The same shape as `jobs.queue.claim`: a conditional UPDATE, so two
        simultaneous opens of a one-view share produce one winner and one
        404 rather than two successes and a count of two. Checking and then
        incrementing would be the version of this that works until two
        people tap a link at once.
        """
        counted = (
            DocumentShare.objects.filter(pk=share.pk, revoked_at__isnull=True)
            .filter(expires_at__gt=now)
            .filter(Q(max_views__isnull=True) | Q(view_count__lt=F("max_views")))
            .update(view_count=F("view_count") + 1)
        )
        return bool(counted)

    @staticmethod
    def _files(document, *, tongue: str) -> list[dict]:
        """Short-lived links to the document's scans, never the bytes.

        Rule 2 of the storage seam: a view streaming a scan occupies a
        worker for the length of a mobile transfer. The links expire in
        minutes, which is shorter than the share — a stranger who keeps the
        URL from a page they loaded cannot use it tomorrow.
        """
        store = storage.provider()
        listed = []
        for stored in document.files.filter(upload_state=UploadState.STORED).order_by(
            "created_at", "id"
        ):
            try:
                url = store.url(stored.storage_key, owner_id=document.owner_id)
            except StorageRefused:
                # A row whose bytes are gone. Left out rather than offered
                # as a link that 404s, which would make the sharer look
                # careless to the person they are showing it to.
                continue
            listed.append(
                {
                    "content_type": stored.content_type,
                    "byte_size": stored.byte_size,
                    "page_count": stored.page_count,
                    "url": url,
                    "expires_in_seconds": storage.DEFAULT_TTL,
                }
            )
        return listed

    @staticmethod
    def _gone(request):
        """The one answer every dead share gets.

        Expired, revoked, view-exhausted, belonging to a deleted document,
        and never having existed are **one response**, because anything else
        lets somebody learn which tokens were once real. One function so
        there is one answer: four `return`s would eventually become four
        slightly different answers.

        ## And Django must not log the path

        This endpoint's URL *contains the secret*, which is unlike every
        other URL in the service. Django's `django.request` logger writes
        `Not Found: <path>` at WARNING for any 4xx, so without the line
        below **every refused share token would be written to the server
        log** — and a log of attempted share tokens is a log of share
        tokens, which is the thing hashing them in the database was for.

        `_has_been_logged` is Django's own flag for "this response has been
        accounted for"; setting it is how a view says *do not log me*. Found
        by a test that asserted the token stayed out of the log and failed
        on Django's line rather than on this module's own, which was already
        clean.

        **This does not cover a reverse proxy**, whose access log records
        every path including the ones that succeed. That is an operational
        requirement rather than something code can enforce, and
        `docs/WALLET.md` states it.
        """
        log.info("A share link did not resolve")
        answer = detail(request, "wallet.share.unknown", http.HTTP_404_NOT_FOUND)
        answer._has_been_logged = True
        return answer

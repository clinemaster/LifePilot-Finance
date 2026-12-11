"""Receiving bytes, and handing them back.

Phase 2 Stage 1. These are the two endpoints the storage seam has been
pointing at since Phase 1B step 6 without either of them existing:
`LocalFileStorage.ticket` issues `/api/v1/files/upload/{token}/` and
`LocalFileStorage.url` issues `/api/v1/files/{token}/`. The seam was built,
reviewed and tested against an upload flow nothing could perform. This is the
missing half.

## The signed token is the authorisation, and neither view requires a session

That looks wrong at a glance, so here is the argument.

A storage token is a **capability**: it names one key, it is signed with
`SECRET_KEY` so it cannot be produced by a caller, and it stops being
honoured after five minutes. It is exactly what an S3 presigned URL is, and
that is the point — in production the client PUTs bytes **straight to the
object store**, which has never heard of a LifePilot session. If the local
provider demanded a bearer token and S3 did not, the Flutter upload path
would differ between development and production, which is the thing the
two-step ticket (decision D18) exists to prevent and the reason the mock
repositories can stay honest.

What that costs: anyone holding the URL can use it until it expires. What it
does not cost: anything about *which* key. The key is generated server-side
as `{owner}/{random}` and the token only ever names a key that was issued to
the account that asked, so a capability cannot be pointed at somebody else's
file — `LocalFileStorage._path` checks the owner in the key against the
owner's own directory, including the `4/../9/secret` case.

Both views carry their own throttle, because an unauthenticated endpoint that
moves bytes is the one an attacker would hammer.

## What the upload view does not promise

A ticket authorises writing **one key**. It does not record what type the
client said it would send, because the ticket is stateless — a signed key and
nothing else.

So a client could ticket intending a JPEG and upload a PDF. That is harmless
and worth stating rather than leaving to be discovered: the bytes are still
sniffed against the `Content-Type` of the request that carries them, so
nothing outside the allow-list is ever stored, and the row that records the
file is written at **confirm** time from what actually landed. A type switch
produces a correctly recorded file of a permitted type, which is a strange
thing for a client to do and not a dangerous one.

## Why the download is `application/octet-stream`

This endpoint knows a key and nothing else. It does not know whether those
bytes are a photograph of a NIDA card or a PDF, because the row that knows
lives in a feature's table, and guessing from the bytes would mean trusting a
sniff to choose a Content-Type for an unauthenticated response — which is how
a stored file becomes a stored *script*.

So: `application/octet-stream`, `Content-Disposition: attachment`, and
`nosniff`. Smart Wallet's own download endpoint knows the type from the row
and can say so; this one serves bytes and declines to interpret them.

## In production, the download view is not reached

`local` keeps files on this machine, so fetching them means streaming through
a worker — which `docs/STORAGE.md` names as the thing not to do in
production, and it is right. The answer is not to make this view cleverer; it
is that the `s3` provider's `url()` returns a link to the object store and
nobody calls this. `FileResponse` is used so that a WSGI server which
supports it can hand the file to the kernel rather than copying it through
Python.
"""

from __future__ import annotations

import logging

from django.http import FileResponse
from rest_framework import status as http
from rest_framework.parsers import BaseParser
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView

from lifepilot_api import storage, uploads
from lifepilot_api.storage import StorageRefused

from .errors import detail
from .throttling import AccountScopedThrottle

log = logging.getLogger(__name__)


class FileTransferThrottle(AccountScopedThrottle):
    """A ceiling on reading bytes back.

    Stricter than the default floor, and keyed by address rather than by
    account for most callers here, because these two views take no
    credential. Moving bytes is the most expensive thing this service does
    per request, and the only one whose cost is paid in bandwidth somebody
    else is billed for.
    """

    scope = "files"


class FileUploadThrottle(AccountScopedThrottle):
    """A stricter ceiling on writing them.

    Separate from the download scope since Stage 12. One rate covered both
    directions while the largest upload was a 10 MB scan; Stage 9 raised
    the ceiling to 150 MB of audio, and a rate chosen for the first number
    permits fifteen times the bandwidth at the second. The comment on
    `LIFEPILOT_UPLOAD_RATE` has the arithmetic.
    """

    scope = "uploads"


class RawStream(BaseParser):
    """Hands the view the request's own byte stream, unparsed.

    Finding A9 was that `DEFAULT_PARSER_CLASSES` is `JSONParser` alone, so
    no endpoint could receive a file. The fix is a parser **on this view**,
    not a service that accepts bodies everywhere — an endpoint that has no
    reason to take a 150 MB body should not be able to.

    Unparsed on purpose. `request.body` would hold the whole upload in
    memory before anything looked at it, which is a 150 MB allocation per
    concurrent upload and a denial of service with a polite name.
    `LocalFileStorage.put` reads this in 64 KB chunks, counting bytes as
    they land and stopping at the ceiling, so an oversized upload costs
    almost nothing.
    """

    media_type = "*/*"

    def parse(self, stream, media_type=None, parser_context=None):
        return stream


def _stream_of(request):
    """The request's bytes, as something with a `read`.

    `RawStream` returns the stream — except that DRF does not call a parser
    at all when a request has no body, and hands back an empty mapping
    instead. That reached the store as a dict and became a 500 for the one
    case that is easiest to produce by accident: a PUT with nothing in it.

    An empty body is a refusal the store already words, so it is raised as
    one here rather than guarded further down.
    """
    body = request.data
    if not hasattr(body, "read"):
        raise StorageRefused("storage.file.empty")
    return body


class FileUpload(APIView):
    """`PUT /api/v1/files/upload/{token}/` — the bytes for one ticketed key."""

    authentication_classes: list = []
    permission_classes = [AllowAny]
    parser_classes = [RawStream]
    throttle_classes = [FileUploadThrottle]

    def put(self, request, token: str):
        try:
            key = storage.unsign_key(token)
            owner_id = storage.owner_of(key)
            # A ticket is spent once its file has been confirmed (Stage
            # 41, risk R84). Asked before any bytes are read, so a
            # replay costs the store nothing — and asked of the row
            # rather than of a token blacklist, because the row is
            # already the truth about whether that file exists.
            uploads.check_open(key)
            store = storage.provider()
            stored = store.put(
                key,
                _stream_of(request),
                owner_id=owner_id,
                content_type=request.META.get("CONTENT_TYPE", ""),
            )
        except StorageRefused as refused:
            # Logged without the key: a key names an account and a file,
            # and a log is not where either belongs. The code says what
            # went wrong, which is what a reader of the log needs.
            log.info("An upload was refused: %s", refused.code)
            return detail(
                request, refused.code, _status_for(refused), **refused.params
            )

        # The checksum is the client's way to know the bytes arrived whole,
        # and the feature's way to recognise the same file uploaded twice.
        return Response(
            {
                "key": stored.key,
                "byte_size": stored.byte_size,
                "content_type": stored.content_type,
                "checksum_sha256": stored.checksum_sha256,
            },
            status=http.HTTP_201_CREATED,
        )


class FileDownload(APIView):
    """`GET /api/v1/files/{token}/` — the bytes back, for a signed link."""

    authentication_classes: list = []
    permission_classes = [AllowAny]
    throttle_classes = [FileTransferThrottle]

    def get(self, request, token: str):
        try:
            key = storage.unsign_key(token)
            owner_id = storage.owner_of(key)
            # This endpoint serves a feature's files and nothing else
            # (Stage 42, risk R85). An artefact — today only the account
            # export — has an endpoint of its own, because that endpoint
            # is what opens the envelope and what records the download on
            # the owner's trail; served from here it would hand over
            # sealed bytes and write nothing down.
            #
            # `storage.file.missing` rather than a new code, and the
            # sentence is true from here: there is no *file* at that key.
            # A code meaning "there is an artefact here" would tell a
            # caller something about a key this endpoint has no business
            # describing.
            if uploads.is_an_artefact(key):
                raise StorageRefused("storage.file.missing")
            store = storage.provider()
            handle = store.open(key, owner_id=owner_id)
        except StorageRefused as refused:
            log.info("A download was refused: %s", refused.code)
            return detail(
                request, refused.code, _status_for(refused), **refused.params
            )

        response = FileResponse(
            handle,
            # Deliberately not guessed from the bytes — see the module
            # docstring. The feature that owns the row knows the type.
            content_type="application/octet-stream",
            as_attachment=True,
            # The key's random half, never a name a user chose: a filename
            # is content, and this endpoint has none of it.
            filename=key.split("/")[-1],
        )
        response["X-Content-Type-Options"] = "nosniff"
        # A capability with a five-minute life should not be sitting in a
        # proxy cache afterwards.
        response["Cache-Control"] = "private, no-store"
        return response


#: Which storage refusals are a 404 rather than a 400.
#:
#: A link that has expired, one that was not signed here, and a key naming
#: a file that is not there all mean *there is nothing at this URL*, so all
#: three are a 404. They keep **different sentences**, which is deliberate
#: and is the storage seam's own rule: expiry and tampering mean different
#: things to a reader — one means *open it again* and the other means *this
#: did not come from us* — and only one of them is worth acting on.
#:
#: Making the sentences identical is Stage 4's problem, not this one's. A
#: *share* token is handed to a stranger and the threat there is somebody
#: learning which tokens were once real. These tokens are issued to the
#: account that owns the file and never leave it.
NOT_FOUND = frozenset(
    {
        "storage.link.expired",
        "storage.link.invalid",
        "storage.key.malformed",
        "storage.file.missing",
    }
)


#: A request that was understood, authorised and arrived too late.
#:
#: 409 rather than 400, because nothing about the request is malformed:
#: the token is valid, the bytes are fine, and the only thing wrong is
#: that this file was finished before they got here. A client that reads
#: 400 as *"fix the request and retry"* would retry for ever.
CONFLICT = frozenset({"storage.upload.closed"})


def _status_for(refused: StorageRefused) -> int:
    """404 for a dead link, 409 for a finished one, 400 for bad bytes."""
    if refused.code in NOT_FOUND:
        return http.HTTP_404_NOT_FOUND
    if refused.code in CONFLICT:
        return http.HTTP_409_CONFLICT
    return http.HTTP_400_BAD_REQUEST

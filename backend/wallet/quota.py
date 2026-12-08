"""How much of an account's allowance is used, and whether one more file fits.

Rule 1 generalised: a quota is a derived figure, so the **server** produces
it. `RELEASE_1_PHASE_1_REVIEW.md` §8.3 is explicit that `storage` and
`entitlements` are *"computed server-side and authoritative"*, because *"a
client that decides locally whether a feature is paid for is a client that
can be edited"*. A Dart file summing `byte_size` against a limit is the same
defect as one adding two `*Cents` values.

## The one module in this app that touches the ORM

`kinds.py` and `expiry.py` import no Django, which is decision D67's division
and what lets their awkward cases be tested as tables. This one cannot: *how
much is used* is a `SUM` over rows, and a query is the only honest way to ask.

So the arithmetic and the query are kept apart inside the file. Everything
above `used_by` is pure, takes integers, and is tested as a table; `used_by`
is four lines and an aggregate.

## What counts against the allowance

Bytes that exist. A file still `ticketed` has no bytes yet, and a document in
the bin has bytes that a purge is about to remove — counting either would
charge somebody for storage they are not using, and the second would make
deleting a document fail to free anything, which is the sort of thing that
makes a quota feel arbitrary.

The cost is that a client abandoning uploads can briefly hold more bytes than
its allowance. That window is what the orphan sweep closes, and it is the
right way round: a quota that refuses an upload because of an upload that
never completed is worse than one that is a few megabytes generous for an
hour.
"""

from __future__ import annotations

#: What an account may store, in bytes, when nothing says otherwise.
#:
#: 100 MB is roughly forty phone photographs or a dozen scanned PDFs — a real
#: wallet's worth of documents, and small enough that the figure means
#: something. It is a setting because the subscription phase decides what it
#: becomes, and a cost ceiling rather than a product tier until then.
DEFAULT_QUOTA_BYTES = 100 * 1024 * 1024

#: The most files one document may carry.
#:
#: From §8.6. Ten is the front and the back of a card, a renewed copy, and
#: room to be untidy. A ceiling at all is what stops one document becoming
#: an album.
MAX_FILES_PER_DOCUMENT = 10


def configured_quota() -> int:
    """The account allowance, from settings.

    Imported here rather than at module scope so the pure functions below
    can be used — and tested — without Django configured.
    """
    from django.conf import settings

    value = getattr(settings, "LIFEPILOT_STORAGE_QUOTA_BYTES", DEFAULT_QUOTA_BYTES)
    try:
        quota = int(value)
    except (TypeError, ValueError):
        return DEFAULT_QUOTA_BYTES
    return max(0, quota)


# --- the arithmetic, which needs nothing ----------------------------------


def remaining(used: int, limit: int) -> int:
    """What is left, never negative.

    Clamped because a negative remainder is not a thing a client can show.
    Going over is possible — a quota lowered after the fact, or an orphan
    swept late — and `used > limit` is how that is visible, rather than a
    remainder that has gone strange.
    """
    return max(0, int(limit) - int(used))


def fits(used: int, incoming: int, limit: int) -> bool:
    """Whether [incoming] more bytes may be stored.

    Checked **when the ticket is issued**, from the size the client
    declared, so somebody learns before spending a minute of mobile data —
    and again when the bytes land, because the first check trusted a number
    the client sent. The same two-step the per-file ceiling uses, for the
    same reason.
    """
    if int(incoming) <= 0:
        return True
    return int(used) + int(incoming) <= int(limit)


def portion(used: int, limit: int) -> float:
    """How full, as a fraction, for a meter the client only has to draw.

    Capped at 1.0: a meter past its end is a rendering bug waiting to
    happen, and `used` and `quota_bytes` both travel anyway for a client
    that wants the real numbers.
    """
    if int(limit) <= 0:
        return 1.0
    return min(1.0, int(used) / int(limit))


def payload(*, used: int, limit: int, document_count: int, file_count: int) -> dict:
    """The `storage` block, as `GET /account/` sends it.

    Stage 1 left this out of the account payload on purpose — *"a field that
    always answers zero is worse than an absent one"* — and this is the
    additive arrival it promised.
    """
    return {
        "used_bytes": int(used),
        "quota_bytes": int(limit),
        "remaining_bytes": remaining(used, limit),
        "portion_used": round(portion(used, limit), 4),
        "document_count": int(document_count),
        "file_count": int(file_count),
    }


# --- the query ------------------------------------------------------------


def used_by(owner) -> int:
    """How many stored bytes [owner] holds.

    Only `stored` files, and only on documents that are not in the bin — see
    the module docstring for why each exclusion is there rather than being
    tidier without it.
    """
    from django.db.models import Sum

    from .models import DocumentFile, UploadState

    total = DocumentFile.objects.filter(
        document__owner=_owner_pk(owner),
        document__deleted_at__isnull=True,
        upload_state=UploadState.STORED,
    ).aggregate(total=Sum("byte_size"))["total"]
    return int(total or 0)


def counts_for(owner) -> tuple[int, int]:
    """How many documents and stored files [owner] has, for the payload."""
    from .models import Document, DocumentFile, UploadState

    documents = Document.objects.owned_by(owner).filter(deleted_at__isnull=True)
    files = DocumentFile.objects.filter(
        document__owner=_owner_pk(owner),
        document__deleted_at__isnull=True,
        upload_state=UploadState.STORED,
    )
    return documents.count(), files.count()


def _owner_pk(owner) -> int:
    """The account id, via the one place that decides what is not an account.

    `DocumentFile` has no owner column — it reaches one through its document
    — so these two queries filter on `document__owner` rather than going
    through `OwnedManager`. Routing the id through `owner_pk` anyway keeps
    the sentinel refused here as well: a query scoped to account 0 would
    return the rows that belong to nobody.
    """
    from lifepilot_api.ownership import owner_pk

    return owner_pk(owner)

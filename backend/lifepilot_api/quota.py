"""How much of an account's allowance is used, and whether one more file fits.

Rule 1 generalised: a quota is a derived figure, so the **server** produces
it. `RELEASE_1_PHASE_1_REVIEW.md` §8.3 is explicit that `storage` and
`entitlements` are *"computed server-side and authoritative"*, because *"a
client that decides locally whether a feature is paid for is a client that
can be edited"*. A Dart file summing `byte_size` against a limit is the same
defect as one adding two `*Cents` values.

## Why this moved here in Phase 2 Stage 14

It was `wallet/quota.py` for twelve stages, and that was right while the
wallet was the only thing in the product that stored bytes. Module C
changed that and the module did not: `used_by` summed `DocumentFile` and
nothing else, so an account could hold a thousand recordings of ninety
minutes each — a hundred and fifty gigabytes — against a hundred-megabyte
allowance, and `GET /account/` would report *2 MB of 100 MB* while it did.
That is risk **R51**, and it was worse than *not charged*: the meter in the
app was actively wrong.

Fixing it means summing two apps' tables, and `wallet` importing `meetings`
is exactly what `lifepilot_api/sweeps.py` exists to prevent. So this is the
fourth module in this package that reads across features, beside `sweeps`,
`retention` and `export`, and for the same reason each of those is here.

What stayed behind is `wallet/limits.py`: the most files **one document**
may carry is the wallet's own rule about its own shape, not a fact about
the account's storage.

## What counts against the allowance

Bytes that exist, and that somebody can still reach.

- **A document's files**, when they are `stored` and the document is not in
  the bin.
- **A recording's audio**, when it is `stored` and the recording is not in
  the bin.

A file still `ticketed` has no bytes yet, and a row in the bin has bytes a
purge is about to remove — counting either would charge somebody for storage
they are not using, and the second would make deleting something fail to
free anything, which is the sort of thing that makes a quota feel arbitrary.

The cost is that a client abandoning uploads can briefly hold more bytes
than its allowance. That window is what the orphan sweep closes, and it is
the right way round: a quota that refuses an upload because of an upload
that never completed is worse than one that is a few megabytes generous for
an hour.

## What does not count, and why

**An export artefact.** It is the only stored object the *server* produced
rather than the account, it is deleted within a day by the retention
policy, and charging for it would mean asking for a copy of your own data
reduced the space you have to keep that data in. Strategy §7 is a right,
not a purchase.

`tests/test_quota.py` holds that as a decision rather than an oversight: it
walks every model in the project that carries both a `storage_key` and a
`byte_size`, and fails if one is neither counted nor named here as exempt.

## The query and the arithmetic are kept apart

Everything above `used_by` is pure, takes integers, and is tested as a
table. Below it are two aggregates and a count. *How much is used* is a
`SUM` over rows and a query is the only honest way to ask, but that is four
lines of this file rather than its shape.
"""

from __future__ import annotations

#: What an account may store, in bytes, when nothing says otherwise.
#:
#: 500 MB is roughly two hundred phone photographs or sixty scanned PDFs —
#: several wallets' worth of documents, and still small enough that the
#: figure means something. It is a setting because the subscription phase
#: decides what it becomes, and a cost ceiling rather than a product tier
#: until then.
#:
#: **It was 100 MB until the owner raised it on 2026-12-28**, which is the
#: product question below being answered rather than deferred. What the
#: recorder costs is the reason it had to be: at 32 kbps AAC —
#: `device_audio_recorder.dart`'s choice — a ninety-minute meeting is about
#: 21 MB, so the old figure held roughly **five of them** before documents
#: were counted at all. This one holds about **twenty-three**, or
#: thirty-five hours of audio, with nothing else in the account.
#:
#: That is still a real limit rather than a theoretical one, which is the
#: property worth keeping: a limit that is enforced beats one that is
#: generous and fictional. `docs/RELEASE_1_PHASE_2_STAGE_5.md` records 500 MB
#: as what was originally proposed, so this is a return to that rather than a
#: new number.
DEFAULT_QUOTA_BYTES = 500 * 1024 * 1024

#: Models that store bytes and are deliberately **not** charged for.
#:
#: Named here so the walk in `tests/test_quota.py` can tell an exemption
#: from an omission. The reason is in the module docstring.
UNCHARGED = {"accounts.AccountExport": "the server made it, and it lives a day"}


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
    Going over is possible — a quota lowered after the fact, an orphan swept
    late, or a recording that arrived while the last document was being
    counted — and `used > limit` is how that is visible, rather than a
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


def payload(
    *,
    used: int,
    limit: int,
    document_count: int,
    file_count: int,
    recording_count: int = 0,
) -> dict:
    """The `storage` block, as `GET /account/` sends it.

    Stage 1 left this out of the account payload on purpose — *"a field that
    always answers zero is worse than an absent one"* — and this is the
    additive arrival it promised.

    `recording_count` is Stage 14's addition, and it is the reason the block
    is worth reading twice: `used_bytes` now spans two features, so a client
    showing *2 MB of 100 MB* beside a list of meetings would have been
    showing two true numbers that contradicted each other.
    """
    return {
        "used_bytes": int(used),
        "quota_bytes": int(limit),
        "remaining_bytes": remaining(used, limit),
        "portion_used": round(portion(used, limit), 4),
        "document_count": int(document_count),
        "file_count": int(file_count),
        "recording_count": int(recording_count),
    }


# --- the queries ----------------------------------------------------------


def used_by(owner) -> int:
    """How many stored bytes [owner] holds, across everything they own.

    Two aggregates rather than one, because the two tables have nothing to
    join on and a `UNION` for a pair of sums would be cleverness nobody
    needs. See the module docstring for what each exclusion is doing there.
    """
    return _document_bytes(owner) + _recording_bytes(owner)


def _document_bytes(owner) -> int:
    from django.db.models import Sum

    from wallet.models import DocumentFile, UploadState

    total = DocumentFile.objects.filter(
        document__owner=_owner_pk(owner),
        document__deleted_at__isnull=True,
        upload_state=UploadState.STORED,
    ).aggregate(total=Sum("byte_size"))["total"]
    return int(total or 0)


def _recording_bytes(owner) -> int:
    from django.db.models import Sum

    from meetings.models import Recording, UploadState

    total = (
        Recording.objects.owned_by(owner)
        .filter(deleted_at__isnull=True, upload_state=UploadState.STORED)
        .aggregate(total=Sum("byte_size"))["total"]
    )
    return int(total or 0)


def counts_for(owner) -> tuple[int, int, int]:
    """Documents, stored files and stored recordings, for the payload."""
    from meetings.models import Recording
    from meetings.models import UploadState as AudioState
    from wallet.models import Document, DocumentFile, UploadState

    documents = Document.objects.owned_by(owner).filter(deleted_at__isnull=True)
    files = DocumentFile.objects.filter(
        document__owner=_owner_pk(owner),
        document__deleted_at__isnull=True,
        upload_state=UploadState.STORED,
    )
    recordings = Recording.objects.owned_by(owner).filter(
        deleted_at__isnull=True, upload_state=AudioState.STORED
    )
    return documents.count(), files.count(), recordings.count()


def _owner_pk(owner) -> int:
    """The account id, via the one place that decides what is not an account.

    `DocumentFile` has no owner column — it reaches one through its document
    — so that query filters on `document__owner` rather than going through
    `OwnedManager`. Routing the id through `owner_pk` anyway keeps the
    sentinel refused here as well: a query scoped to account 0 would return
    the rows that belong to nobody.
    """
    from lifepilot_api.ownership import owner_pk

    return owner_pk(owner)

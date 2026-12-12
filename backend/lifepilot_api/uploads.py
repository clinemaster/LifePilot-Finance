"""Whether the store still accepts bytes for a key.

Phase 2 Stage 41, risk **R84**.

## What was wrong

`PUT /api/v1/files/upload/{token}/` is unauthenticated by design — the
signature *is* the capability, which is what lets bytes go to the store
instead of through a WSGI worker (decision D18). It unsigned the token,
took the owner from inside the key, and wrote. It never asked whether
that key's file had already been **confirmed**.

So for the five minutes a ticket lives, the same token could be replayed
after the confirm step and the object replaced, while the row kept every
figure taken from the first upload. Measured on a real database:

- a document scan confirmed at 22 bytes, checksum `d20f6ffd…`, then
  replaced with 382 different bytes — the row still said 22 and
  `d20f6ffd…`, so the checksum an owner verifies their download against
  described a file that was gone, and so did the page count, the
  dimensions and (once OCR had run) the **text**;
- a recording confirmed with `measured_duration_ms = 60000`, then
  replaced with a **three-hour** file. The row still said sixty seconds.

The second is the one that matters, because it undoes Stage 16 (risk
R50). That stage exists to make a recording's length *a figure read from
the file* rather than *a claim made by the uploader* — and D72's
ninety-minute ceiling is enforced against the figure. A replay puts a
three-hour meeting behind a row that says one minute: the ceiling is
bypassed, the transcription provider is handed three hours of audio, and
the quota under-counts by the difference.

It is not a cross-account hole — `storage.owner_of` takes the owner from
inside the key, so one account's token cannot reach another's object —
and the token is a five-minute capability normally held only by the
owner's own client. What it is, is an **integrity** hole: the oldest
rule in this product's storage design is that a row holds metadata and a
key, and the metadata has to describe what the key points at.

## The rule

**A ticket is spent when its file is confirmed.** Bytes are accepted
only while the row is still `ticketed`, which keeps the legitimate retry
— a client whose upload failed half way may send it again — and refuses
the replay that arrives after the confirm step has measured, checksummed
and counted the bytes.

The row is the state, so nothing new is stored: there is no token
blacklist to sweep and no second source of truth about a file that could
disagree with the file's own row.

## Why here

Because it reads two features. `api/files.py` is deliberately generic —
it moves bytes and knows nothing about documents or meetings — and
teaching it the wallet's tables would make the one endpoint both apps
depend on depend on both apps. This package is where a read that crosses
features goes (`quota.py`, `sweeps.py`, `retention.py`, `export.py`,
`rotation.py`), and `CLAUDE.md` states the rule it follows: *a read that
needs two features is the signal to move it here*.
"""

from __future__ import annotations

from dataclasses import dataclass

from .storage import StorageRefused


@dataclass(frozen=True)
class Ticketed:
    """One table whose rows are filled by a two-step upload."""

    label: str
    app: str
    model: str

    #: The column holding the key in the store.
    storage_key: str

    #: The column holding the upload state, and the one value that still
    #: accepts bytes. Named rather than imported: this module reads two
    #: apps and importing either one's enum at module scope would make it
    #: an app that does.
    state: str
    open_state: str

    what: str

    def row_for(self, key: str):
        """The row that owns [key], or `None`."""
        from django.apps import apps

        model = apps.get_model(self.app, self.model)
        manager = getattr(model, "across_accounts", None) or model._default_manager
        return manager.filter(**{self.storage_key: key}).first()


#: Every table a ticket writes into.
#:
#: Guarded by `tests/test_uploads.py`, which reads the models and fails on
#: a `storage_key` column that neither this list nor `NEVER_TICKETED`
#: accounts for — because a third feature that starts storing bytes would
#: otherwise get the old behaviour by default, which is the behaviour this
#: module exists to remove.
TICKETED: tuple[Ticketed, ...] = (
    Ticketed(
        label="wallet.DocumentFile",
        app="wallet",
        model="DocumentFile",
        storage_key="storage_key",
        state="upload_state",
        open_state="ticketed",
        what="a scan of a document",
    ),
    Ticketed(
        label="meetings.Recording",
        app="meetings",
        model="Recording",
        storage_key="storage_key",
        state="upload_state",
        open_state="ticketed",
        what="the audio of a meeting",
    ),
)


@dataclass(frozen=True)
class Artefact:
    """One table holding a key this service wrote itself."""

    label: str
    app: str
    model: str
    storage_key: str

    #: Why no ticket writes it, and why `files/` must not serve it.
    why: str

    def row_for(self, key: str):
        from django.apps import apps

        model = apps.get_model(self.app, self.model)
        manager = getattr(model, "across_accounts", None) or model._default_manager
        return manager.filter(**{self.storage_key: key}).first()


#: Tables holding a storage key that no ticket ever writes to.
#:
#: One entry, and the reason is the same reason it is the shortest-lived
#: row in the product: the export is built *by the server* and written
#: with `store.put` directly, so there is no token for anybody to replay
#: — and it has a download endpoint of its own, which is the half that
#: matters to `files/`.
NEVER_TICKETED: tuple[Artefact, ...] = (
    Artefact(
        label="accounts.AccountExport",
        app="accounts",
        model="AccountExport",
        storage_key="storage_key",
        why=(
            "written by the export job itself, never by a ticketed upload. "
            "`account/export/{token}/` is what opens its envelope and what "
            "records `export_downloaded`, so serving it from `files/` would "
            "hand over sealed bytes and write nothing down"
        ),
    ),
)


def named_keys() -> set[str]:
    """Every storage key any table in this product names.

    Phase 2 Stage 53, risk **R93**. The complement of this set is the
    bytes nothing admits to, which is what `retention` sweeps — so this
    function being **complete** is the whole safety property of that
    sweep, and the consequence of a missing entry is somebody's scans
    being deleted a day after they were stored.

    Two things make it complete, and both already existed:

    - it is built from `TICKETED` and `NEVER_TICKETED` rather than from a
      list of its own, so there is one registry and not two;
    - `tests/test_uploads.py` reads the models and fails the build on a
      `storage_key` column neither registry accounts for, which is what
      stops a third feature storing bytes this cannot see.

    `tests/test_retention.py` holds the other direction: a row in every
    registered table, and none of their keys may be swept.

    **Across accounts and across soft deletion.** `across_accounts` is a
    plain manager, so a deleted-but-not-yet-purged recording still names
    its key here — which is exactly right: the row is the reason those
    bytes are kept, and `_soft_deleted` is what removes both in the
    proper order.
    """
    from django.apps import apps

    found: set[str] = set()

    for entry in (*TICKETED, *NEVER_TICKETED):
        model = apps.get_model(entry.app, entry.model)
        manager = (
            getattr(model, "across_accounts", None) or model._default_manager
        )
        found.update(
            key
            for key in manager.values_list(entry.storage_key, flat=True)
            if key
        )

    return found


def is_an_artefact(key: str) -> bool:
    """Whether [key] names something this service wrote for itself.

    Phase 2 Stage 42, risk **R85**. `GET /files/{token}/` served any key
    a valid signature named, which includes the account export's — and
    the export is the one object with an endpoint of its own, because
    that endpoint is what **opens** the envelope and what records
    `export_downloaded` on the owner's trail. So a fetch through
    `files/` handed over the sealed bytes and wrote nothing down.

    Stage 17 fenced `account/export/{token}/` against a key that is not
    an export; this is the other half of that line.

    ## Why this asks what a key *is* and not what it is *not*

    The first version asked the opposite — *does a ticketed table claim
    this key?* — and refused everything else. That reads as the stricter
    rule and it broke six tests in `tests/test_api_files.py`, which
    exists to drive the seam's own flow (ticket, PUT, fetch) **without a
    feature**: the storage endpoints were built and reviewed a stage
    before any row recorded a document, and that independence is the
    file's whole point.

    It was also the wrong rule. `files/` is a byte endpoint; what it
    must refuse is the one thing another endpoint owns, not everything
    it cannot vouch for. Asked of the registry rather than of
    `AccountExport` by name, so an artefact added later is fenced out
    the day it exists — and `tests/test_uploads.py` fails the build on a
    `storage_key` table that is in neither list, so there is no third
    option.
    """
    return any(table.row_for(key) is not None for table in NEVER_TICKETED)


def check_open(key: str) -> None:
    """Refuse [key] if its file has already been confirmed.

    Silent about a key no row claims. That is not this function's
    question: an orphaned key belongs to the retention sweep, and a key
    nothing owns cannot be a file somebody has confirmed.
    """
    for table in TICKETED:
        row = table.row_for(key)
        if row is None:
            continue
        if getattr(row, table.state) != table.open_state:
            raise StorageRefused("storage.upload.closed")
        return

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


#: Tables holding a storage key that no ticket ever writes to.
#:
#: One entry, and the reason is the same reason it is the shortest-lived
#: row in the product: the export is built *by the server* and written
#: with `store.put` directly, so there is no token for anybody to replay.
NEVER_TICKETED: dict[str, str] = {
    "accounts.AccountExport": (
        "written by the export job itself, never by a ticketed upload — "
        "no client ever holds a token for it"
    ),
}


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

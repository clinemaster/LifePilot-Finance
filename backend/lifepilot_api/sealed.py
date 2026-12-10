"""Sealing an artefact this service writes, and opening it again.

Phase 2 Stage 17, closing risk **R62**. The account export was the one
file in this product that undid the product's own encryption: a document
number is encrypted in its column (Stage 2), a transcript segment is
encrypted in its column (Stage 15), and then the export wrote **both of
them, decrypted, into one readable JSON object** and left it in the store
for up to a day.

The risk register said why it was accepted, and the reasoning was sound
for what it assumed: *"encrypting it would make it unreadable to the
person it is for"*. That was true while the artefact was delivered by the
store's own signed link, because then the only bytes a person can receive
are the bytes the store holds. It stops being true the moment the service
hands the file over itself — which it has been able to do since Stage 2,
in `api/files.py`, for every scan in the wallet.

So this module is half of the fix and `api.account.AccountExportDownload`
is the other half: sealed going in, opened on the way out, and plaintext
only ever in flight.

## What a sealed object is

    LPSEAL1\n<fernet token>

`storage.SEALED_MAGIC` then one envelope from `fieldcrypt` — the same
envelope a document number has used since Stage 2, with the key id kept
on the row beside the storage key rather than in the file. A reader
needs the row *and* a key, which is the property that makes the object
itself worth nothing.

The magic number is in `storage` rather than here because that is the
module that validates the bytes of everything this store accepts, and it
holds the rule *an artefact is sealed or it is refused* without needing
to know what sealing is.

## There is no plaintext fallback on the way in

A server with no `LIFEPILOT_FIELD_KEYS` **fails the export** rather than
writing a readable one, which is Stage 15's rule — *a server that cannot
protect a transcript does not keep it* — applied to the file that holds
every transcript at once. `seal` raises, the job records a code, and the
owner is told to ask again once the server is configured.

## There is one on the way out

`opened` returns the bytes unchanged when they carry no magic number, and
that is for exactly one case: an artefact written **before** this stage,
which is readable JSON in the store right now. The same shape as Stage
15's plaintext-column fallback, and unlike that one it needs no backfill
command, because an export lives a day — the oldest unsealed artefact any
install can have will be gone a day after deploying this.
"""

from __future__ import annotations

from . import fieldcrypt, storage

#: What a sealed artefact is called where a content type is wanted.
#:
#: Not `application/json`, because what is stored is not JSON any more —
#: and a type that lies about its own bytes is how a reader two stages
#: later ends up trying to parse a Fernet token.
CONTENT_TYPE = "application/vnd.lifepilot.sealed"

#: What the owner receives once it is opened.
PLAINTEXT_CONTENT_TYPE = "application/json"


class CannotSeal(Exception):
    """This server has no keys, so it will not write the file at all."""

    def __init__(self, code: str = "account.export.unprotected"):
        self.code = code
        super().__init__(code)


class CannotOpen(Exception):
    """The object is there and no configured key opens it."""

    def __init__(self, code: str = "account.export.unreadable"):
        self.code = code
        super().__init__(code)


def seal(body: str) -> tuple[bytes, str]:
    """Seal [body]. Returns `(bytes to store, key id)`.

    Refuses rather than degrading: an unsealed artefact is the defect this
    module exists to make impossible, so there is no argument and no flag
    that produces one.
    """
    if not fieldcrypt.available():
        raise CannotSeal()

    # `normalise=False` for the reason Stage 15 added the argument: this
    # is a document, not a value, and its first and last bytes are
    # content. A stripped export would still parse and would no longer
    # match its own checksum.
    cipher, key_id, _ = fieldcrypt.encrypt(body, normalise=False)
    if not cipher:
        # An empty body cannot happen — `export.rendered` always writes a
        # header — and if it ever did, an unsealed empty file would be the
        # one object this module must not produce.
        raise CannotSeal()

    return storage.SEALED_MAGIC + cipher, key_id


def is_sealed(raw: bytes) -> bool:
    """Whether [raw] carries the envelope's magic number."""
    return bytes(raw[: len(storage.SEALED_MAGIC)]) == storage.SEALED_MAGIC


def opened(raw: bytes, key_id: str = "") -> bytes:
    """The plaintext of [raw], or [raw] itself if it was never sealed.

    [key_id] is the hint `fieldcrypt.decrypt` takes: the named key is
    tried first and the others after it, so an artefact sealed before a
    rotation still opens during one.
    """
    raw = bytes(raw)

    if not is_sealed(raw):
        # Written before Stage 17. See the module docstring: readable, and
        # gone within a day of deploying this.
        return raw

    cipher = raw[len(storage.SEALED_MAGIC) :]
    try:
        return fieldcrypt.decrypt(cipher, key_id).encode("utf-8")
    except Exception as unreadable:
        # Every reason this can fail means the same thing to the person
        # waiting for the file — *this copy cannot be opened, ask for
        # another* — and the second ask will seal with the current key.
        raise CannotOpen() from unreadable

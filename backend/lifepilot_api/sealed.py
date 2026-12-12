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

    LPSEAL2\n   [4-byte length][fernet token]   [4-byte length][token] ...

`storage.SEALED_FRAMED_MAGIC` then one envelope from `fieldcrypt` per
frame — the same envelope a document number has used since Stage 2, with
the key id kept on the row beside the storage key rather than in the
file. A reader needs the row *and* a key, which is the property that
makes the object itself worth nothing.

Framed since Stage 49 (risk **R91**). One Fernet token is one blob, so
the Stage 17 format

    LPSEAL1\n<fernet token>

could only ever hold a document a worker could keep in memory three
times over — which is why Stage 48 had to **refuse** a large account its
copy rather than give it one. In frames, writing, storing, serving and
opening are each O(one frame).

Both formats open and only the second is written. The version digit was
put in `LPSEAL1` for exactly this, and `rotate_field_keys` upgrades an
old object the next time it walks one.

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

import io
from collections.abc import Iterable, Iterator
from dataclasses import dataclass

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


def can_seal() -> bool:
    """Whether this server has a key to seal with.

    Asked before anything is removed or written (Stage 49): the framed
    writer raises from inside a generator the store is pulling, and by
    then the previous artefact is already gone. Stage 17's rule is that a
    server which cannot protect this keeps what it had.
    """
    return fieldcrypt.available()


def seal(body: str) -> tuple[bytes, str]:
    """Seal [body] as one `LPSEAL1` envelope. The Stage 17 writer.

    **Nothing in this product writes this format any more** — Stage 49's
    `seal_frames` does — and it is kept for one reason: objects in a
    store right now are in it, so the tests that prove those still open
    have to be able to make one. A new caller wanting to seal something
    wants `seal_frames`, whose ceiling is not set by memory.

    Returns `(bytes to store, key id)`.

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


#: How much document goes in one envelope.
#:
#: Phase 2 Stage 49. A megabyte is small enough that a worker, the store
#: and a reader each hold one at a time, and large enough that a 256 MB
#: copy is two hundred and fifty frames rather than a quarter of a
#: million — each frame costs a Fernet token's overhead and a length
#: prefix.
FRAME_BYTES = 1024 * 1024


def seal_frames(fragments: Iterable[str]) -> Iterator[bytes]:
    """Seal [fragments] into a framed object, a frame at a time.

    Phase 2 Stage 49, risk **R91**. `seal` needs the whole document in
    one string because one Fernet token is one blob — so an artefact
    sealed that way can never be larger than a worker can hold, which is
    why Stage 48 had to refuse a large account its copy.

    ## Why the input is text and not bytes

    `fieldcrypt.encrypt` takes a `str`, and a frame boundary chosen in
    **bytes** can fall in the middle of a UTF-8 character. The caller
    hands over the fragments `json.JSONEncoder.iterencode` produces,
    which are always whole strings, and this batches them to about
    [FRAME_BYTES] of UTF-8. So a frame is a run of characters and never
    half of one.

    ## There is still no plaintext path

    Stage 17's rule, unchanged: a server with no keys raises rather than
    writing something readable. The check is here, before the first
    frame, so nothing is written at all.
    """
    if not fieldcrypt.available():
        raise CannotSeal()

    yield storage.SEALED_FRAMED_MAGIC

    batch: list[str] = []
    weight = 0
    wrote = False

    def envelope(text: str) -> bytes:
        cipher, _, _ = fieldcrypt.encrypt(text, normalise=False)
        if not cipher:
            raise CannotSeal()
        return len(cipher).to_bytes(4, "big") + cipher

    for fragment in fragments:
        if not fragment:
            continue
        batch.append(fragment)
        weight += len(fragment.encode("utf-8"))
        if weight >= FRAME_BYTES:
            yield envelope("".join(batch))
            wrote = True
            batch, weight = [], 0

    if batch:
        yield envelope("".join(batch))
        wrote = True

    if not wrote:
        # An empty document cannot happen — `export.rendered` always
        # writes a header — and an object with no frames would be the one
        # thing this module must not produce: a file that opens to
        # nothing and looks like a successful export.
        raise CannotSeal()


def frames_of(handle) -> Iterator[bytes]:
    """Every envelope in [handle], which is positioned after the magic."""
    while True:
        header = handle.read(4)
        if not header:
            return
        if len(header) < 4:
            raise CannotOpen()
        size = int.from_bytes(header, "big")
        if size <= 0 or size > storage.ARTEFACT_PLAINTEXT_BYTES:
            # A length that cannot be right, refused rather than used to
            # allocate. This line bounds the **allocation** and nothing
            # else: a truncated object is caught by the short read
            # below, which is what `test_a_truncated_object_is_refused`
            # holds. Said precisely because breaking this one and
            # watching that test still pass is how the distinction was
            # found.
            raise CannotOpen()
        token = handle.read(size)
        if len(token) < size:
            raise CannotOpen()
        yield token


def opened_stream(handle, key_id: str = "") -> Iterator[bytes]:
    """The plaintext of whatever is in [handle], a piece at a time.

    [handle] is a readable binary stream at position zero. Yields UTF-8
    bytes whose concatenation is the document, so a caller can hand it to
    somebody without holding it.

    **This is the only place that decides what format an object is in.**
    Stage 49 found out why that matters: `opened` stripped
    `len(SEALED_MAGIC)` bytes and decrypted the rest, and `rotation`
    carried its own copy of the same two lines. Against a framed object
    those strip the magic and leave the first frame's four-byte length
    prefix glued to the token — and `base64` **silently discards bytes
    outside its alphabet**, so whether the token survived depended on
    whether the length happened to contain a letter, a digit, `-`, `_`
    or `=`.

    A 2,198-byte document is 3,020 bytes of token: `00 00 0b cc`, none of
    them base64, so it opened perfectly and seventeen tests went green.
    An eleven-byte one is 120: `00 00 00 78`, and `0x78` is `x`, so that
    one raised. The lottery is the finding — `tests/test_export_frames.py`
    plays every prefix rather than one.
    """
    head = handle.read(len(storage.SEALED_FRAMED_MAGIC))

    if bytes(head) != storage.SEALED_FRAMED_MAGIC:
        # One envelope, or an artefact older than Stage 17. Both are
        # bounded by the ceiling in force when they were written, and
        # nothing writes either any more: the whole object is the only
        # way to read it, and this is the one branch that holds one.
        yield _one_envelope(bytes(head) + handle.read(), key_id)
        return

    for token in frames_of(handle):
        yield _opened_frame(token, key_id)


def _opened_frame(token: bytes, key_id: str) -> bytes:
    try:
        return fieldcrypt.decrypt(token, key_id).encode("utf-8")
    except Exception as unreadable:
        raise CannotOpen() from unreadable


def _one_envelope(raw: bytes, key_id: str) -> bytes:
    """A whole `LPSEAL1` object, or an unsealed one returned unchanged."""
    if not raw.startswith(storage.SEALED_MAGIC):
        # Written before Stage 17. See the module docstring: readable, and
        # gone within a day of deploying that stage.
        return raw

    return _opened_frame(raw[len(storage.SEALED_MAGIC) :], key_id)


@dataclass
class Resealing:
    """What a key rotation needs to know about one object, in one pass.

    Phase 2 Stage 49. `rotation._reseal` used to read the whole object,
    strip the magic by hand and decrypt it — which is the copy of
    `opened` that the docstring above is about, and which would have
    counted a framed artefact as *unreadable* or silently rewritten it as
    one envelope, depending on four bytes.

    It cannot simply call `opened_stream`, because it has a question to
    ask **before** it decides to rewrite anything: *did the newest key
    seal this?* Answering that needs the first token, and a store's
    handle is not promised to seek, so the answer and the document have
    to come out of the same pass. [text] re-yields the first frame it
    already read, then the rest.
    """

    #: The newest key sealed this object, so there is nothing to do.
    current: bool
    #: `LPSEAL2`, rather than one envelope or an artefact in the clear.
    framed: bool
    #: The document, a frame at a time, as text `seal_frames` can take.
    text: Iterator[str]


def resealing(handle, key_id: str = "") -> Resealing:
    """Read enough of [handle] to say what re-sealing it would involve.

    Raises `CannotOpen` if no configured key opens the first frame, which
    is the state a rotation reports and must not act on: putting the old
    key back is a recovery, and overwriting the object is not.
    """
    head = handle.read(len(storage.SEALED_FRAMED_MAGIC))

    if bytes(head) != storage.SEALED_FRAMED_MAGIC:
        whole = bytes(head) + handle.read()
        sealed_now = whole.startswith(storage.SEALED_MAGIC)
        body = _one_envelope(whole, key_id).decode("utf-8")
        return Resealing(
            current=(
                sealed_now
                and fieldcrypt.written_by_current(
                    whole[len(storage.SEALED_MAGIC) :]
                )
            ),
            framed=False,
            text=iter([body]),
        )

    tokens = frames_of(handle)
    try:
        first = next(tokens)
    except StopIteration:
        # The magic and no frames. `seal_frames` refuses to write one, so
        # this is a truncated object rather than an empty document.
        raise CannotOpen() from None

    opened_first = _opened_frame(first, key_id)

    def text() -> Iterator[str]:
        yield opened_first.decode("utf-8")
        for token in tokens:
            yield _opened_frame(token, key_id).decode("utf-8")

    return Resealing(
        current=fieldcrypt.written_by_current(first),
        framed=True,
        text=text(),
    )


def is_framed(raw: bytes) -> bool:
    """Whether [raw] begins a framed object."""
    head = bytes(raw[: len(storage.SEALED_FRAMED_MAGIC)])
    return head == storage.SEALED_FRAMED_MAGIC


def is_sealed(raw: bytes) -> bool:
    """Whether [raw] carries either envelope's magic number."""
    one = bytes(raw[: len(storage.SEALED_MAGIC)]) == storage.SEALED_MAGIC
    return one or is_framed(raw)


def opened(raw: bytes, key_id: str = "") -> bytes:
    """The plaintext of [raw], or [raw] itself if it was never sealed.

    [key_id] is the hint `fieldcrypt.decrypt` takes: the named key is
    tried first and the others after it, so an artefact sealed before a
    rotation still opens during one.

    For callers that already hold the whole object — the rotation's
    report, and most of the tests. Anything serving a copy to somebody
    should use `opened_stream`, which is also where the format is
    decided: this is `b"".join` over it and nothing more.

    Every reason opening can fail means the same thing to the person
    waiting for the file — *this copy cannot be opened, ask for another* —
    and the second ask seals with the current key.
    """
    return b"".join(opened_stream(io.BytesIO(bytes(raw)), key_id))

"""Where a file lives, and who is allowed to fetch it.

Phase 1B step 6. **The seam only** — nothing uploads anything yet. What
exists here is the contract every later feature will store bytes through
(Smart Wallet's scans, Notepad's attachments, the Meeting Recorder's audio)
and one implementation of it that needs no credentials.

## One seam, so the store can be replaced without touching a feature

Shaped like `api.extraction` and `api.assistant`, which is deliberate: a
provider Protocol, named classes, a `PROVIDERS` map, and a `provider()`
factory that fails loudly rather than quietly falling back. Which store is
in use is settled by `LIFEPILOT_STORAGE_PROVIDER`, and no feature above it
knows the answer.

The default, `local`, writes to a directory on this machine. It costs
nothing, needs no account, and lets the whole upload-and-fetch flow be
built and reviewed before anybody provisions a bucket — the same reason the
`rules` extractor is the default rather than a placeholder.

`s3` arrived in the Phase 2 close-out. It needs `pip install -e ".[s3]"`
and three settings — bucket, region, and an optional endpoint for an
S3-compatible store that is not AWS — and it imports `boto3` **lazily**,
so a core install still installs nothing and a `local` deployment never
loads it. Q4 (hosting and region) decides what you configure; it does not
decide how this works, which is why the code could be written before the
answer. `RELEASE_1_PHASE_1_REVIEW.md` §11.9 is why that question has a
data-protection half as well as a latency one.

**What `s3` changes, and the one thing it does not.** `url()` becomes a
presigned link to the object store, so fetching a 10 MB scan no longer
passes through a worker at all — that is the rule this module exists to
enforce, and `local` could only approximate it. Uploading still goes
through `PUT /api/v1/files/upload/{token}/` on **both** providers, and
that is deliberate: a presigned PUT would let a client write bytes this
server never inspects, and `put` is where a file is validated by its
actual content rather than its declared type. Moving that validation to
the confirm step is what a direct-to-bucket upload needs first; the
reason is recorded here rather than in a commit nobody will find.

## Three rules this module exists to enforce

From decision D16:

1. **Bytes never go in the database.** A row holds metadata and a key. A
   4 MB scan in a column makes every backup, query plan and migration
   worse, and it is the one mistake that is expensive to undo later.
2. **Fetching is a signed, expiring URL** — never a view streaming bytes
   through the WSGI worker, which would occupy it for the length of a
   mobile transfer on a weak connection.
3. **The store is private.** No public-read, ever, on something holding
   somebody's identity documents.

## Keys are generated here, never supplied by a caller

A storage key is `"{owner}/{random}"`. Three consequences, all deliberate:

- **No client string reaches the filesystem.** A caller cannot propose a
  name, so `../` cannot be smuggled through one, and a filename cannot
  collide with or overwrite another.
- **The key says who owns it**, so every operation can check the owner it
  was given against the owner in the key. That is defence in depth, not the
  primary check — the primary check is that the caller looked the key up in
  a row it owns — but a bug in the caller stops being a cross-account read.
- **The local provider verifies the resolved path is inside the owner's own
  directory**, not merely inside the root. Checking the root is not enough,
  and the test that caught it is worth keeping in mind: `"4/../9/secret"`
  passes the prefix check and resolves inside the root, so a root-level
  check hands account 4 a file belonging to account 9.

## What is not here yet

The view that serves a signed URL, and the view that receives an upload,
both arrive with Smart Wallet (Release 1, Phase 4). This module issues and
verifies the tokens they will use, which is the part that has to be right
before anything is built on it.
"""

from __future__ import annotations

import hashlib
import hmac
import os
import secrets
import shutil
import time
from collections.abc import Iterator
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import BinaryIO, Protocol

from django.conf import settings
from django.core import signing

from lifepilot import refusals

# --- what may be stored ---------------------------------------------------

#: Content types a file may be stored as, and the magic bytes that prove it.
#:
#: The declared type is never trusted — see `sniff`. A client that says
#: `image/jpeg` and sends something else is either broken or probing, and
#: the difference does not matter at this layer.
SIGNATURES: dict[str, tuple[bytes, ...]] = {
    "image/jpeg": (b"\xff\xd8\xff",),
    "image/png": (b"\x89PNG\r\n\x1a\n",),
    # HEIC is an ISO-BMFF box: four size bytes, then "ftyp", then a brand.
    # Matched on the box type, with the brand checked separately below.
    "image/heic": (b"ftyp",),
    "application/pdf": (b"%PDF-",),
    # Phase 2 Stage 1, decision D72: the Meeting Recorder's audio.
    #
    # Two formats and no more. Every format admitted is a parser somebody
    # has to trust, and a recorder only needs one — m4a is what the device
    # writes, and WAV is what an uploaded recording from anything else is
    # most likely to be. MP3 and Ogg are deliberately absent until somebody
    # arrives with a file this refuses.
    #
    # m4a is the same ISO-BMFF box HEIC is, with an audio brand, so the
    # sniffer tells them apart by brand rather than by box type.
    "audio/mp4": (b"ftyp",),
    "audio/wav": (b"RIFF",),
    # WebP is a RIFF container, which is the same four bytes a WAV opens
    # with. The form type at offset 8 is what separates them — see
    # `RIFF_FORMS` — so this signature alone is not evidence of anything,
    # exactly as `ftyp` is not.
    "image/webp": (b"RIFF",),
}

#: HEIC brands worth accepting. A phone camera writes one of these.
HEIC_BRANDS = (b"heic", b"heix", b"heim", b"heis", b"hevc", b"mif1", b"msf1")

#: ISO-BMFF brands that mean audio rather than an image.
#:
#: `M4A ` is what a phone recorder writes; `mp42`/`isom` are the generic
#: brands a transcoder may leave behind. The trailing space in `M4A ` is
#: part of the four-character brand, not a typo.
AUDIO_BRANDS = (b"M4A ", b"mp42", b"isom", b"iso2", b"M4B ")

#: RIFF form types worth accepting, and what each one is.
#:
#: The ISO-BMFF problem a second time: `RIFF` is a container, not a format,
#: and a picture of somebody's ID card and an hour of their meeting open
#: with the same four bytes. The form type at offset 8 is the evidence, and
#: reading it is also what keeps AVI — also RIFF — out of both.
RIFF_FORMS = {b"WEBP": "image/webp", b"WAVE": "audio/wav"}

#: Per-file ceilings, in bytes. Images and PDFs differ because a scanned
#: multi-page document is legitimately larger than a photograph.
#:
#: Enforced when the ticket is issued, so a client learns before it spends
#: a minute of someone's mobile data, and again when the bytes land,
#: because the first check trusts a number the client sent.
MAX_BYTES = {
    "image/jpeg": 10 * 1024 * 1024,
    "image/png": 10 * 1024 * 1024,
    "image/heic": 10 * 1024 * 1024,
    "image/webp": 10 * 1024 * 1024,
    "application/pdf": 25 * 1024 * 1024,
    # An hour of spoken audio at a sensible bitrate is tens of megabytes;
    # 150 MB leaves room for a long meeting recorded generously, and stops
    # somebody using the recorder as a file host.
    "audio/mp4": 150 * 1024 * 1024,
    "audio/wav": 150 * 1024 * 1024,
}

#: The longest recording that may be stored, in milliseconds.
#:
#: A ceiling on *time* as well as on bytes, because the two catch different
#: mistakes: WAV is uncompressed, so twenty minutes of it can exceed the
#: byte limit while three hours of m4a does not. Transcription is billed by
#: the minute, which is the other reason the clock matters here.
#:
#: Ninety minutes is longer than the meetings this is for and short enough
#: that nobody uploads a day of audio by accident.
MAX_DURATION_MS = 90 * 60 * 1000

#: The most pages a stored PDF may have.
#:
#: A render bomb is a small file that is expensive to open: a few hundred
#: kilobytes can declare fifty thousand pages, and whatever opens it next
#: pays for all of them. Checked **before** OCR or thumbnailing rather than
#: during, which is the only point at which refusing is cheap.
MAX_PDF_PAGES = 200

#: The most pixels a stored image may have, as a count rather than a pair.
#:
#: A decompression bomb is the same trick with dimensions instead of pages:
#: 50,000 × 50,000 is a tiny PNG and 2.5 billion pixels. 50 megapixels is
#: several times any phone camera.
MAX_IMAGE_PIXELS = 50_000_000

#: How long a fetch or upload link stays valid, in seconds.
DEFAULT_TTL = 300


class StorageRefused(Exception):
    """A file the store will not take, or a link it will not honour.

    Carries a code rather than a sentence, so the edge words it in the
    reader's language — the same division every other rule in this product
    uses (`CLAUDE.md`, *a rule is enforced once and worded twice*).
    """

    def __init__(self, code: str, /, **params: object) -> None:
        self.code = code
        self.params = params
        self.message = refusals.written(code, refusals.ENGLISH, **params)
        super().__init__(self.message)


# --- keys -----------------------------------------------------------------


def new_key(owner_id: int) -> str:
    """A fresh key for [owner_id]. The only way a key is ever made."""
    owner = int(owner_id)
    if owner <= 0:
        raise ValueError(f"owner_id must be a positive account id, got {owner}")
    return f"{owner}/{secrets.token_hex(16)}"


def owner_of(key: str) -> int:
    """Which account a key belongs to, by reading the key itself."""
    head, _, tail = str(key).partition("/")
    if not tail or not head.isdigit():
        raise StorageRefused("storage.key.malformed")
    return int(head)


def check_owner(key: str, owner_id: int) -> str:
    """Refuse a key that is not [owner_id]'s. Returns the key."""
    if owner_of(key) != int(owner_id):
        # Deliberately the same refusal as a malformed key: a caller holding
        # somebody else's key learns only that it is no good here.
        raise StorageRefused("storage.key.malformed")
    return key


# --- checking the bytes ---------------------------------------------------


#: What the **server** may write that no client may upload.
#:
#: Phase 2 Stage 13, for the account export. The two lists are separate
#: and that separation is the point: *what a client may upload* and *what
#: this service may write* are different questions, and answering them
#: with one list is how Stage 9 nearly let an `image/jpeg` be stored as a
#: meeting's audio. Widening `MAX_BYTES` to let the export through would
#: have widened the document ticket at the same time.
#:
#: Nothing reachable from an HTTP request writes one of these: the only
#: caller is `export_job`, in the worker.
#:
#: **Every type on this list is sealed**, and that is Stage 17's rule
#: rather than a coincidence. The list held `application/json` for four
#: stages and the account export went into the store as readable JSON —
#: every document number and every transcript in one file, in the clear,
#: in the one object that holds all of them at once (risk R62). There is
#: now no artefact type that means *plaintext*, so the plaintext path
#: cannot be taken by mistake; `tests/test_export_privacy.py` asserts the
#: whole list stays that way.
ARTEFACT_BYTES = {
    # Everything one account holds: JSON, sealed by `lifepilot_api.sealed`.
    #
    # Sealing adds base64 — a Fernet token is about four thirds of what
    # went in — so this is the ceiling on the **stored object**, and
    # `ARTEFACT_PLAINTEXT_BYTES` below is the one on the document that
    # goes into it. The pair has to stay in that ratio, which
    # `tests/test_export_size.py` holds.
    "application/vnd.lifepilot.sealed": 384 * 1024 * 1024,
}

#: What one account's copy may weigh **before** it is sealed.
#:
#: Phase 2 Stage 48, risk **R91**. The comment above used to reason about
#: a 64 MB document fitting a 96 MB object and finish:
#:
#: > *"The export would otherwise build successfully and be refused on
#: > the way into the store, which is the worst of both."*
#:
#: Which is exactly what happened, because **nothing enforced the 64 MB**.
#: The sealed ceiling is checked by `put`, after the document has been
#: built, rendered and sealed — three copies in a worker's memory — so a
#: large account did the whole job and was then told its file was too
#: big. `export_job` checks this one the moment the document is rendered,
#: which is the first moment the answer is known and the last moment
#: before the copies.
#:
#: ## What it actually covers, measured
#:
#: Stage 48 built real exports and weighed them: **574 bytes** per
#: transaction, **51,512** for a note at `notes.limits.MAX_BODY_CHARACTERS`,
#: 2,198 for an account with nothing in it. So 64 MB is about
#: **110,000 transactions** or **1,300 full-size notes**.
#:
#: The old comment said the ceiling "left room for an account with a
#: decade of records". A decade at a thousand transactions a month is
#: 120,000 rows — **more than this holds**. The claim is replaced by the
#: measurement, and the measurement is in a test so the two cannot drift
#: apart again.
#:
#: Neither of the things that fill it is charged for: the quota counts
#: bytes in the **store**, and a note body and a transaction row are in
#: the database. So this ceiling is the only thing bounding them, and
#: R91 is the real answer — a copy that does not have to fit in one
#: object.
#: Raised in Stage 49, when frames made memory stop being the reason.
#:
#: 64 MB was a number a worker could hold three copies of. With
#: `SEALED_FRAMED_MAGIC` the writer, the store and the reader each handle
#: one frame at a time, so what bounds a copy now is `export.build`,
#: which still materialises every row as Python objects before any of
#: them are rendered. 256 MB of JSON is a few hundred thousand
#: transactions and a plausible amount of Python to hold; more than that
#: wants R92, which is building the document incrementally too.
#:
#: **Re-measured in Release 2 Phase J, and it fell.** Schema v18 put four
#: more fields on a transaction -- the account it moved through, what was
#: on the other side, and the interest part of a repayment -- and a row in
#: the export grew with them, from 574 bytes to about **790**. So 256 MB
#: holds roughly **330,000** transactions where it held 400,000.
#:
#: Nothing is wrong, and that is the point of having measured it: a
#: *claim* about capacity went quietly out of date because a feature
#: added a column, which is exactly the drift
#: `tests/test_export_size.py` was written to catch. It caught it on the
#: first run of this phase's suite. If a row grows again the gate will
#: say so again, and the honest response is to re-measure rather than to
#: widen the ceiling.
ARTEFACT_PLAINTEXT_BYTES = 256 * 1024 * 1024

#: How a sealed object announces itself, in the first bytes of the file.
#:
#: Every other type this store validates is recognised by its own magic
#: number (`SIGNATURES`), and a sealed artefact is no different: the
#: question *is this file encrypted?* should be answerable from the bytes,
#: by a reader who has no row and no key. The version digit is there so a
#: second envelope can arrive without guessing.
#:
#: It also means `check_contents` can hold the rule that matters — **the
#: store will not accept an artefact that is not sealed** — without
#: knowing anything about Fernet, keys or `fieldcrypt`.
SEALED_MAGIC = b"LPSEAL1\n"

#: How a **framed** sealed object announces itself.
#:
#: Phase 2 Stage 49, risk **R91**. One Fernet envelope needs the whole
#: plaintext in memory at once, so an artefact sealed as one envelope can
#: never be larger than a worker can hold — which is why Stage 48 had to
#: refuse a large account its copy rather than give it one.
#:
#: `LPSEAL2` is the same primitive applied in frames: the magic, then
#: repeated `[4-byte big-endian length][envelope]`. Each envelope holds a
#: slice of the document, so sealing, storing, fetching and opening are
#: all O(one frame) and the ceiling stops being about memory.
#:
#: The version digit in `LPSEAL1` was put there in Stage 17 so that "a
#: second envelope can arrive without guessing". This is that second
#: envelope, and the first still opens: an artefact lives a day, so both
#: formats are readable and only one is written.
SEALED_FRAMED_MAGIC = b"LPSEAL2\n"

def limits() -> dict[str, int]:
    """Every limit this store knows, whoever the writer is.

    A function and not a constant, because a constant would snapshot
    `MAX_BYTES` at import — and `tests/test_api_files.py` lowers that
    table to prove the ceiling is enforced as the bytes land. A snapshot
    of a mutable table is a second copy of it, and the test is the canary
    that noticed.
    """
    return {**MAX_BYTES, **ARTEFACT_BYTES}


def declared_type(content_type: str, *, allowed=None) -> str:
    """Normalise and allow-list a content type.

    [allowed] is the allow-list to check against, and it defaults to the
    types a **client** may upload. `put` passes `limits()`, which adds the
    artefacts the server produces; every other caller wants the default,
    and that is why it is the default.
    """
    normalised = (content_type or "").split(";")[0].strip().lower()
    if normalised not in (MAX_BYTES if allowed is None else allowed):
        raise StorageRefused("storage.file.type.unsupported")
    return normalised


def check_size(content_type: str, byte_size: int) -> int:
    """Refuse a file bigger than its type is allowed to be."""
    kind = declared_type(content_type)
    limit = MAX_BYTES[kind]
    if int(byte_size) <= 0:
        raise StorageRefused("storage.file.empty")
    if int(byte_size) > limit:
        raise StorageRefused(
            "storage.file.too_large", megabytes=limit // (1024 * 1024)
        )
    return int(byte_size)


def audio_types() -> frozenset[str]:
    """Which of the accepted types are audio.

    **Derived** from `MAX_BYTES` rather than listed again, because a
    second list is a list that disagrees: `MAX_BYTES` is the whole store's
    allow-list and a caller that only wants audio — a recording's audio
    slot — needs a subset of it, not its own copy.

    Added in Phase 2 Stage 9 because the recording endpoint accepted an
    `image/jpeg` into a meeting's audio slot: the ticket checks the type
    against the store's list, and the store legitimately holds scans too.
    The rule *a recording holds audio* is `meetings`', and the question
    *which types are audio* is this module's.
    """
    return frozenset(kind for kind in MAX_BYTES if kind.startswith("audio/"))


def sniff(head: bytes) -> str | None:
    """What the first bytes of a file actually are, or None.

    The declared type is a claim; this is the evidence. Called when the
    bytes land rather than when the ticket is issued, because at ticket
    time there are no bytes to look at.
    """
    if head.startswith(SIGNATURES["image/png"][0]):
        return "image/png"
    if head.startswith(SIGNATURES["image/jpeg"][0]):
        return "image/jpeg"
    if head.startswith(SIGNATURES["application/pdf"][0]):
        return "application/pdf"
    # ISO-BMFF: the box type sits at offset 4, the brand at 8. HEIC and m4a
    # are the same container, so the brand is the only thing that separates
    # a photograph from an hour of somebody's meeting.
    if len(head) >= 12 and head[4:8] == b"ftyp":
        brand = head[8:12]
        if brand in HEIC_BRANDS:
            return "image/heic"
        if brand in AUDIO_BRANDS:
            return "audio/mp4"
        return None
    # RIFF is a container too: "RIFF", four size bytes, then the form type.
    # Read the form rather than matching one spelling of it, so that a WebP
    # picture and a WAV recording are told apart here and an AVI — also
    # RIFF — is refused, the same shape as the brand check above.
    if len(head) >= 12 and head[:4] == b"RIFF":
        return RIFF_FORMS.get(bytes(head[8:12]))
    return None


def check_contents(head: bytes, content_type: str) -> str:
    """Refuse bytes that are not what they were declared to be."""
    declared = declared_type(content_type, allowed=limits())

    if declared in ARTEFACT_BYTES:
        # An artefact is recognised by the envelope's own magic number,
        # which is a stronger check than the one this branch used to make.
        # Until Stage 17 the artefact was JSON, JSON has no magic number,
        # and the evidence was the grammar — the first non-space byte of a
        # document this service wrote is `{`. That check passed for every
        # readable file and so could not tell a sealed artefact from an
        # unsealed one, which is the only distinction that matters now.
        if not (
            head.startswith(SEALED_MAGIC)
            or head.startswith(SEALED_FRAMED_MAGIC)
        ):
            raise StorageRefused("storage.file.content.mismatch")
        return declared

    actual = sniff(head)
    if actual is None or actual != declared:
        raise StorageRefused("storage.file.content.mismatch")
    return actual


def check_duration(duration_ms: int) -> int:
    """Refuse a recording longer than `MAX_DURATION_MS`.

    Takes the duration rather than measuring it. Reading the length of an
    audio file means decoding part of it, which needs a library this
    install does not have and does not need: the recorder knows how long it
    recorded for, and an uploaded file's duration is read once, by the
    transcription job, in a stage that has a decoder.

    So this is the *rule*, enforced at the two points that matter — when
    the ticket is issued, from what the client said, and again when the
    duration is actually known. The same two-step the byte count already
    uses, for the same reason.
    """
    duration = int(duration_ms)
    if duration <= 0:
        raise StorageRefused("storage.file.empty")
    if duration > MAX_DURATION_MS:
        raise StorageRefused(
            "storage.file.duration.too_long", minutes=MAX_DURATION_MS // 60_000
        )
    return duration


def check_pages(pages: int) -> int:
    """Refuse a PDF with more pages than `MAX_PDF_PAGES`.

    Like `check_duration`, this takes the count rather than measuring it:
    counting pages needs a PDF library, which arrives with OCR in Stage 3.
    What matters now is that the limit exists in one place and that the
    check happens **before** anything opens the document, because after is
    when the cost has already been paid.
    """
    counted = int(pages)
    if counted > MAX_PDF_PAGES:
        raise StorageRefused("storage.file.pages.too_many", pages=MAX_PDF_PAGES)
    return counted


def check_dimensions(width: int, height: int) -> tuple[int, int]:
    """Refuse an image with more pixels than `MAX_IMAGE_PIXELS`.

    A count rather than a pair of maximums, because the threat is total
    work: a 50,000 × 10 strip is as cheap as it looks, and refusing it for
    being wide would refuse a legitimate panorama too.
    """
    pixels = int(width) * int(height)
    if pixels > MAX_IMAGE_PIXELS:
        raise StorageRefused(
            "storage.file.dimensions.too_large",
            megapixels=MAX_IMAGE_PIXELS // 1_000_000,
        )
    return int(width), int(height)


# --- links ----------------------------------------------------------------


def _signer() -> signing.TimestampSigner:
    # Django's signer over SECRET_KEY: constant-time comparison, an expiry
    # that is checked rather than merely encoded, and no new dependency.
    # The salt separates these tokens from every other signed value in the
    # project, so one cannot be replayed as another.
    return signing.TimestampSigner(salt="lifepilot.storage")


def sign_key(key: str) -> str:
    """A token standing for [key], good for `DEFAULT_TTL` by default."""
    return _signer().sign(key)


def unsign_key(token: str, *, max_age: int | None = None) -> str:
    """The key a token stands for, or a refusal.

    Expiry and tampering are told apart, because they are different things
    to a reader: one means "open it again", the other means "this link is
    not from us".
    """
    try:
        return _signer().unsign(
            token, max_age=DEFAULT_TTL if max_age is None else max_age
        )
    except signing.SignatureExpired:
        raise StorageRefused("storage.link.expired") from None
    except signing.BadSignature:
        raise StorageRefused("storage.link.invalid") from None


@dataclass(frozen=True, slots=True)
class UploadTicket:
    """Permission to send one file, once.

    The two-step shape (decision D18): the client asks, sends the bytes
    straight to the store, then confirms. Streaming a 10 MB scan through a
    WSGI worker on a Tanzanian mobile connection would occupy that worker
    for the length of the transfer; this leaves the API handling two small
    JSON requests.
    """

    key: str
    url: str
    method: str
    content_type: str
    max_bytes: int
    expires_at: str

    def as_dict(self) -> dict:
        return {
            "key": self.key,
            "upload_url": self.url,
            "method": self.method,
            "content_type": self.content_type,
            "max_bytes": self.max_bytes,
            "expires_at": self.expires_at,
        }


@dataclass(frozen=True, slots=True)
class Stored:
    """What is known about a file once its bytes have arrived."""

    key: str
    byte_size: int
    content_type: str
    checksum_sha256: str


def _expiry(seconds: int) -> str:
    return (
        datetime.now(timezone.utc) + timedelta(seconds=seconds)
    ).isoformat(timespec="seconds")


# --- the providers --------------------------------------------------------


class StorageProvider(Protocol):
    """What any store has to be able to do.

    Deliberately small. Everything about *which* file, *whose* it is and
    whether it may be shown belongs to the feature that owns the row, not
    here: this moves bytes and says nothing about what they mean.
    """

    name: str

    def ticket(self, *, owner_id: int, content_type: str, byte_size: int) -> UploadTicket:
        """Permission to upload one file."""

    def put(self, key: str, stream: BinaryIO, *, owner_id: int, content_type: str) -> Stored:
        """Store bytes under an existing key, checking them on the way in.

        **Atomic over a key**, which became a requirement rather than an
        implementation detail in Phase 2 Stage 38: the key rotation
        re-seals the account export *at its own key*, so that a write
        which fails leaves the object the old key sealed rather than a
        row pointing at half a file. A reader sees the old bytes or the
        new ones and never part of both. `LocalFileStorage` writes to a
        staging name and moves it into place; an object store's PUT has
        this property already.
        """

    def open(self, key: str, *, owner_id: int) -> BinaryIO:
        """The bytes back, for a caller that has already checked ownership."""

    def url(self, key: str, *, owner_id: int, ttl: int = DEFAULT_TTL) -> str:
        """A signed, expiring link to the file."""

    def delete(self, key: str, *, owner_id: int) -> bool:
        """Remove a file. False if it was not there."""

    def exists(self, key: str, *, owner_id: int) -> bool: ...

    def forget_everything_for(self, owner_id: int) -> int:
        """Remove every object belonging to one account. Returns how many.

        Part of the Protocol since Phase 2 Stage 13, because deletion
        became a promise the product keeps rather than one it describes:
        the account purge deletes every key it has a row for, and this is
        what covers the keys nothing has a row for. On a local store it is
        one directory; on an object store it is a prefix.
        """

    def holdings(self, owner_id: int) -> Iterator[Held]:
        """Every object this store holds for one account.

        Phase 2 Stage 53, closing risk **R93**. For thirteen stages the
        Protocol could put, open, sign, delete and forget-everything —
        and could not be **asked what it holds**. So bytes with no row
        naming them were unreachable by anything except account
        deletion: not counted by `quota`, which sums rows; not removed by
        `retention`, whose every sweep starts from a row; and not
        findable by hand, because nothing could enumerate a prefix.

        `retention` is the one caller. On a local store this walks a
        directory; on an object store it is a prefix listing, which is
        why the return is an iterator — a bucket is not a list that fits
        in a worker.
        """


@dataclass(frozen=True)
class Held:
    """One object a store is holding, as the store sees it.

    Deliberately not a `Stored`: that one describes something just
    written and carries the content type the caller declared. This is
    what can be known about an object **found** in a store — a key, a
    size, and when it was last written — and `written_at` is the whole
    reason the type exists, because the only safe way to tell an orphan
    from a write that is one millisecond from its row is how old it is.
    """

    key: str
    byte_size: int
    written_at: datetime


class Streamed:
    """A read-only file over an iterator of byte strings.

    `StorageProvider.put` takes something with `read(n)`, because that is
    what a store wants: it reads in 64 KB pieces, counting and hashing as
    it goes, and never holds the whole file. This is the adapter that
    lets a generator go straight in (Phase 2 Stage 49) — the export seals
    a frame at a time and the key rotation re-seals one, and neither has
    the object anywhere in memory.

    It is here rather than in either caller because `put` is what defines
    the shape, and because two modules writing this by eye is how the
    same four lines end up subtly different.
    """

    def __init__(self, chunks) -> None:
        self._chunks = iter(chunks)
        self._held = b""

    def read(self, size: int = -1) -> bytes:
        if size is None or size < 0:
            rest = [self._held, *self._chunks]
            self._held = b""
            return b"".join(rest)

        while len(self._held) < size:
            try:
                self._held += next(self._chunks)
            except StopIteration:
                break

        out, self._held = self._held[:size], self._held[size:]
        return out


class LocalFileStorage:
    """A directory on this machine. The default, and credential-free.

    Not a toy: it is what the whole upload flow is built and reviewed
    against, and what the tests run on. What it cannot do is survive the
    machine, which is why it is not what a deployment serving real
    documents should use.
    """

    name = "local"

    #: Written owner-readable only. A file holding somebody's NIDA card
    #: should not be world-readable even on a machine only they use.
    FILE_MODE = 0o600
    DIRECTORY_MODE = 0o700

    def __init__(self, root: str | Path | None = None) -> None:
        configured = root or getattr(settings, "LIFEPILOT_STORAGE_ROOT", "")
        if not configured:
            raise StorageRefused("storage.unconfigured")
        self.root = Path(configured).resolve()

    def _path(self, key: str, *, owner_id: int) -> Path:
        """Where [key] lives, proven to be inside **this owner's** directory.

        The owner check and the containment check are both here because this
        is the only place a key becomes a filesystem path. Keys are generated
        by `new_key` and so cannot contain `..` — but a key also arrives from
        a database row, and a row can be wrong.

        Containment is checked against the owner's own folder, not merely
        against the root. `"4/../9/secret"` passes the prefix check — it
        starts with `4/` — and resolves inside the root, so a root-level
        check would admit it and hand account 4 a file belonging to account
        9. The directory a key may resolve into is the one named by the
        owner it claims.
        """
        check_owner(key, owner_id)
        folder = (self.root / str(int(owner_id))).resolve()
        candidate = (self.root / key).resolve()
        if folder not in candidate.parents:
            raise StorageRefused("storage.key.malformed")
        return candidate

    def ticket(
        self, *, owner_id: int, content_type: str, byte_size: int
    ) -> UploadTicket:
        kind = declared_type(content_type)
        check_size(kind, byte_size)
        key = new_key(owner_id)
        return UploadTicket(
            key=key,
            # A path rather than an absolute URL: the host belongs to the
            # request, and this module does not have one. The view that
            # serves it arrives with Smart Wallet.
            url=f"/api/v1/files/upload/{sign_key(key)}/",
            method="PUT",
            content_type=kind,
            max_bytes=MAX_BYTES[kind],
            expires_at=_expiry(DEFAULT_TTL),
        )

    def put(
        self, key: str, stream: BinaryIO, *, owner_id: int, content_type: str
    ) -> Stored:
        kind = declared_type(content_type, allowed=limits())
        destination = self._path(key, owner_id=owner_id)
        destination.parent.mkdir(parents=True, exist_ok=True, mode=self.DIRECTORY_MODE)

        digest = hashlib.sha256()
        written = 0
        limit = limits()[kind]
        head = b""

        # Written to a temporary name and moved into place, so a transfer
        # that fails half way leaves nothing a reader could mistake for a
        # whole file.
        staging = destination.with_name(destination.name + ".part")
        self._discard_wreckage(destination.parent)
        try:
            with open(staging, "wb") as out:
                os.chmod(staging, self.FILE_MODE)
                while chunk := stream.read(64 * 1024):
                    if not head:
                        head = chunk[:16]
                    written += len(chunk)
                    if written > limit:
                        raise StorageRefused(
                            "storage.file.too_large",
                            megabytes=limit // (1024 * 1024),
                        )
                    digest.update(chunk)
                    out.write(chunk)

            if written == 0:
                raise StorageRefused("storage.file.empty")
            # The claim is checked against the evidence only now, because
            # only now are there bytes to look at.
            check_contents(head, kind)
            staging.replace(destination)
        except BaseException:
            staging.unlink(missing_ok=True)
            raise

        return Stored(
            key=key,
            byte_size=written,
            content_type=kind,
            checksum_sha256=digest.hexdigest(),
        )

    def open(self, key: str, *, owner_id: int) -> BinaryIO:
        path = self._path(key, owner_id=owner_id)
        if not path.is_file():
            raise StorageRefused("storage.file.missing")
        return open(path, "rb")

    def url(self, key: str, *, owner_id: int, ttl: int = DEFAULT_TTL) -> str:
        """A signed, expiring link.

        The token carries the key in plain sight — Django's signer signs a
        value, it does not hide one — and that is fine, because the key is
        not a secret. What grants access is a *signature* over it, which
        cannot be produced without `SECRET_KEY`, and which stops being
        accepted after `DEFAULT_TTL`. Treat the URL as a capability: anyone
        holding it can fetch the file until it expires, which is exactly
        what a share link is and why the expiry is short.
        """
        check_owner(key, owner_id)
        return f"/api/v1/files/{sign_key(key)}/"

    def delete(self, key: str, *, owner_id: int) -> bool:
        path = self._path(key, owner_id=owner_id)
        if not path.is_file():
            return False
        path.unlink()
        return True

    def exists(self, key: str, *, owner_id: int) -> bool:
        return self._path(key, owner_id=owner_id).is_file()

    #: How long a staging file has to be abandoned before it is wreckage.
    #:
    #: An hour, which is far longer than any `put` can legitimately take —
    #: the slow part of an upload is the request arriving, and this writes
    #: local bytes at local speed — and short enough that the leak is
    #: measured in one file rather than one per crash for ever.
    WRECKAGE_AFTER_SECONDS = 60 * 60

    def _discard_wreckage(self, folder: Path) -> int:
        """Remove `.part` files a killed `put` left behind here.

        Phase 2 close-out. `put` unlinks its staging file on **any**
        exception, so the only way one survives is the process being
        killed between the two — and then nothing can ever remove it: no
        key names it, so `delete` cannot be asked for it, and Stage 53's
        orphan sweep deliberately does not report one, because a staging
        file is as likely to be a write in flight as a dead one.

        So it is cleaned where the knowledge is: by the next `put` into
        the same directory, which is the only code that knows what the
        suffix means and is already about to write there. No policy, no
        setting, no new sweep — and nothing to run on a timer.

        Age is the whole safety of it. A `.part` younger than
        [WRECKAGE_AFTER_SECONDS] may belong to a write happening right
        now, possibly in another worker, and must not be touched.
        """
        removed = 0
        cutoff = time.time() - self.WRECKAGE_AFTER_SECONDS

        try:
            candidates = list(folder.glob("*.part"))
        except OSError:
            return 0

        for path in candidates:
            try:
                if path.stat().st_mtime >= cutoff:
                    continue
                path.unlink()
            except OSError:
                # Another worker got there first, or the file is locked.
                # Either way this is housekeeping and must never be the
                # reason an upload fails.
                continue
            removed += 1

        # Not logged, and that is this module's existing posture rather
        # than an oversight: nothing in `storage.py` logs, because the
        # thing it would have to name is a key, and a key names somebody's
        # file. The count is returned for a caller that wants it.
        return removed

    def holdings(self, owner_id: int) -> Iterator[Held]:
        """Walk this owner's directory. See the Protocol.

        Staging files are **not** objects and are left out: `put` writes
        to `<name>.part` and moves it into place, so one of those is
        either a write in flight or the wreckage of a killed one, and no
        key can name it. A reader that saw them would report a live
        upload as an orphan.
        """
        folder = (self.root / str(int(owner_id))).resolve()
        if self.root not in folder.parents:
            raise StorageRefused("storage.key.malformed")
        if not folder.is_dir():
            return

        for path in sorted(folder.rglob("*")):
            if not path.is_file() or path.name.endswith(".part"):
                continue
            facts = path.stat()
            yield Held(
                # Rebuilt the way `_path` takes one apart, so a key this
                # yields is a key `delete` accepts.
                key=f"{int(owner_id)}/{path.relative_to(folder).as_posix()}",
                byte_size=facts.st_size,
                written_at=datetime.fromtimestamp(
                    facts.st_mtime, tz=timezone.utc
                ),
            )

    def forget_everything_for(self, owner_id: int) -> int:
        """Remove an account's whole directory. Returns files removed.

        For account deletion (strategy §7), which has to be able to promise
        the bytes are gone and not merely unreferenced.
        """
        folder = (self.root / str(int(owner_id))).resolve()
        if self.root not in folder.parents:
            raise StorageRefused("storage.key.malformed")
        if not folder.is_dir():
            return 0
        count = sum(1 for path in folder.rglob("*") if path.is_file())
        shutil.rmtree(folder)
        return count


#: Every store this server knows how to use.
#:
class S3Storage:
    """An object store, or anything that speaks its API.

    Added in the Phase 2 close-out, thirteen stages after the Protocol
    described it. What it is **for** is the rule in this module's
    docstring: `url()` hands out a presigned link, so the bytes of
    somebody's scan go from the bucket to their phone without passing
    through a worker.

    ## What it refuses to do

    Nothing is guessed. A missing bucket is `storage.unconfigured` at the
    first call, not a default bucket name and not a silent fall back to
    the local disk — a server quietly storing somebody's documents
    somewhere other than where it was told to is the failure this seam
    exists to prevent.

    Credentials are **never read by this module**. `boto3` resolves them
    itself from the environment, an instance role, or a profile; that is
    one fewer place a key can be printed, and nothing here logs anyway.

    ## Streaming, and why the checks still happen

    `put` wraps the incoming stream in `_Checked`, which hashes, counts
    and enforces the type and size cap **as boto3 pulls from it**. So the
    file is validated by its first bytes, the quota is enforced before
    the whole thing lands, and nothing is held whole in memory. A refusal
    raises mid-transfer and `upload_fileobj` aborts the multipart upload,
    which is what keeps `put` atomic over a key: a reader sees the old
    object or the new one, never half of either.
    """

    name = "s3"

    #: What an object store is asked for at a time when listing.
    PAGE = 1000

    def __init__(self, bucket: str | None = None) -> None:
        self.bucket = (
            bucket or getattr(settings, "LIFEPILOT_S3_BUCKET", "") or ""
        ).strip()
        if not self.bucket:
            raise StorageRefused("storage.unconfigured")

        self.region = (
            getattr(settings, "LIFEPILOT_S3_REGION", "") or ""
        ).strip()
        #: For an S3-compatible store that is not AWS, which is a real
        #: option for a region AWS does not serve well. Empty means AWS.
        self.endpoint = (
            getattr(settings, "LIFEPILOT_S3_ENDPOINT", "") or ""
        ).strip()

    # --- the client -------------------------------------------------

    def client(self):
        """A boto3 S3 client, built on first use.

        Imported here and not at module scope, for the reason
        `lifepilot.dialect` imports psycopg lazily: a `local` deployment,
        the CLI, and every test that does not touch this class must not
        need the dependency installed.
        """
        try:
            import boto3
        except ModuleNotFoundError as missing:
            # The same shape as OCR with no Tesseract: say it is not
            # available rather than pretend.
            raise StorageRefused("storage.unconfigured") from missing

        options = {}
        if self.region:
            options["region_name"] = self.region
        if self.endpoint:
            options["endpoint_url"] = self.endpoint
        return boto3.client("s3", **options)

    @staticmethod
    def _missing(error: Exception) -> bool:
        """Whether [error] means *there is no such object*.

        Matched on the response code rather than the exception class, so
        this works against `botocore`'s generated errors without
        importing them — and against a compatible store whose client
        raises its own.
        """
        response = getattr(error, "response", None) or {}
        code = str((response.get("Error") or {}).get("Code", ""))
        status = (response.get("ResponseMetadata") or {}).get(
            "HTTPStatusCode"
        )
        return code in {"404", "NoSuchKey", "NotFound"} or status == 404

    # --- the Protocol -----------------------------------------------

    def ticket(
        self, *, owner_id: int, content_type: str, byte_size: int
    ) -> UploadTicket:
        """The same two-step as `local`, and the module docstring says why.

        A presigned PUT would be the faster shape and is not safe yet:
        `put` is the only place a file is checked against its actual
        content, and a client writing straight to the bucket skips it.
        """
        kind = declared_type(content_type)
        check_size(kind, byte_size)
        key = new_key(owner_id)
        return UploadTicket(
            key=key,
            url=f"/api/v1/files/upload/{sign_key(key)}/",
            method="PUT",
            content_type=kind,
            max_bytes=MAX_BYTES[kind],
            expires_at=_expiry(DEFAULT_TTL),
        )

    def put(
        self, key: str, stream: BinaryIO, *, owner_id: int, content_type: str
    ) -> Stored:
        kind = declared_type(content_type, allowed=limits())
        check_owner(key, owner_id)

        checked = _Checked(stream, kind=kind, limit=limits()[kind])
        self.client().upload_fileobj(
            checked,
            self.bucket,
            key,
            ExtraArgs={"ContentType": kind},
        )

        if checked.written == 0:
            # An empty object is refused after the fact here rather than
            # before, because the length is only known once the stream is
            # exhausted. Removed, so the key names nothing.
            self.client().delete_object(Bucket=self.bucket, Key=key)
            raise StorageRefused("storage.file.empty")

        return Stored(
            key=key,
            byte_size=checked.written,
            content_type=kind,
            checksum_sha256=checked.digest.hexdigest(),
        )

    def open(self, key: str, *, owner_id: int) -> BinaryIO:
        check_owner(key, owner_id)
        try:
            return self.client().get_object(Bucket=self.bucket, Key=key)[
                "Body"
            ]
        except Exception as error:
            if self._missing(error):
                raise StorageRefused("storage.file.missing") from None
            raise

    def url(self, key: str, *, owner_id: int, ttl: int = DEFAULT_TTL) -> str:
        """A presigned link straight to the object.

        The whole reason this provider exists. `local` has to serve the
        bytes through a view, which `docs/STORAGE.md` names as the thing
        not to do in production; here the link goes to the store and this
        server is not in the transfer at all.
        """
        check_owner(key, owner_id)
        return self.client().generate_presigned_url(
            "get_object",
            Params={"Bucket": self.bucket, "Key": key},
            ExpiresIn=int(ttl),
        )

    def delete(self, key: str, *, owner_id: int) -> bool:
        """Remove one object. False if it was not there.

        Two calls, because `delete_object` on an absent key succeeds — and
        the Protocol promises to say whether there was one. The retention
        sweep counts what it removed, and a count that included keys that
        were already gone would overstate what a run did.
        """
        check_owner(key, owner_id)
        if not self.exists(key, owner_id=owner_id):
            return False
        self.client().delete_object(Bucket=self.bucket, Key=key)
        return True

    def exists(self, key: str, *, owner_id: int) -> bool:
        check_owner(key, owner_id)
        try:
            self.client().head_object(Bucket=self.bucket, Key=key)
        except Exception as error:
            if self._missing(error):
                return False
            raise
        return True

    def forget_everything_for(self, owner_id: int) -> int:
        """Delete the account's whole prefix. Returns objects removed.

        In batches, because `delete_objects` takes a thousand at a time
        and an account with ten thousand scans is ten requests rather
        than ten thousand.

        **It re-lists from the start after each batch** rather than
        carrying a continuation token through the deletions. S3's token is
        documented as encoding the last key returned, so paging while
        deleting what you have already seen would be safe there — and
        that is an implementation detail of one store, which this provider
        is not the only possible target of. Listing again is one extra
        request per batch and is correct under any cursor; a fake with an
        offset cursor skipped two of five objects when this carried the
        token, which is how the question came up.
        """
        client = self.client()
        prefix = f"{int(owner_id)}/"
        removed = 0

        while True:
            answer = client.list_objects_v2(
                Bucket=self.bucket, Prefix=prefix, MaxKeys=self.PAGE
            )
            batch = [
                {"Key": one["Key"]}
                for one in (answer.get("Contents", []) or [])
            ]
            if not batch:
                return removed

            client.delete_objects(
                Bucket=self.bucket, Delete={"Objects": batch, "Quiet": True}
            )
            removed += len(batch)

    def holdings(self, owner_id: int) -> Iterator[Held]:
        """Every object under the account's prefix. See the Protocol.

        An object store answers this from metadata, which is what the
        Stage 53 sweep wants: no object is read to find out how old it is.
        There is no staging artefact to skip — a multipart upload that
        never completed is not an object, and S3 expires those by
        lifecycle rule rather than leaving a `.part` behind.
        """
        client = self.client()
        for page in self._pages(client, f"{int(owner_id)}/"):
            for one in page:
                yield Held(
                    key=one["Key"],
                    byte_size=int(one.get("Size", 0)),
                    written_at=one["LastModified"],
                )

    def _pages(self, client, prefix: str):
        """Every page of keys under [prefix], as lists of raw entries."""
        token = ""
        while True:
            options = {
                "Bucket": self.bucket,
                "Prefix": prefix,
                "MaxKeys": self.PAGE,
            }
            if token:
                options["ContinuationToken"] = token

            answer = client.list_objects_v2(**options)
            yield answer.get("Contents", []) or []

            token = answer.get("NextContinuationToken", "") or ""
            if not answer.get("IsTruncated") or not token:
                return


class _Checked:
    """The incoming stream, validated as the store pulls it through.

    `put` cannot check a file it has not read and must not hold one it
    has. So the checks live here, in `read`, where the bytes pass:

    - the **first** chunk is checked against the declared type, because
      `check_contents` only ever needed the first sixteen bytes;
    - the running total is checked against the cap, so a client that
      declared one megabyte and sends nine is refused during the ninth
      rather than charged for one;
    - the digest and the count are the figures the row keeps.

    A refusal raised from here propagates out of `upload_fileobj`, which
    aborts the multipart upload it had begun.
    """

    def __init__(self, stream: BinaryIO, *, kind: str, limit: int) -> None:
        self._stream = stream
        self._kind = kind
        self._limit = limit
        self.written = 0
        self.digest = hashlib.sha256()
        self._looked = False

    def read(self, size: int = -1) -> bytes:
        chunk = self._stream.read(size)
        if not chunk:
            return b""

        if not self._looked:
            check_contents(chunk[:16], self._kind)
            self._looked = True

        self.written += len(chunk)
        if self.written > self._limit:
            raise StorageRefused(
                "storage.file.too_large",
                megabytes=self._limit // (1024 * 1024),
            )

        self.digest.update(chunk)
        return chunk


#: Every store this server knows how to use.
#:
#: `s3` was absent rather than stubbed until the Phase 2 close-out, for a
#: reason that still holds for whatever is added next: a name in this map
#: that raised on first use would be a server that accepted its
#: configuration and then failed on somebody's upload. It is present now
#: because it works — and it still refuses at the first call if the bucket
#: is not configured, rather than guessing one.
PROVIDERS: dict[str, type] = {
    LocalFileStorage.name: LocalFileStorage,
    S3Storage.name: S3Storage,
}


def provider() -> StorageProvider:
    """The configured store.

    An unknown name is a configuration mistake and fails loudly here rather
    than falling back: a server quietly storing somebody's documents
    somewhere other than where it was told to is worse than one that says
    it cannot.
    """
    configured = getattr(settings, "LIFEPILOT_STORAGE_PROVIDER", LocalFileStorage.name)
    built = PROVIDERS.get(configured)
    if built is None:
        raise StorageRefused("storage.unconfigured")
    return built()


def constant_time_equals(left: str, right: str) -> bool:
    """For comparing a token a caller sent with one we hold.

    Used by the share-token path Smart Wallet will add. Here because the
    one thing that must not be done with a secret comparison is write it
    the obvious way.
    """
    return hmac.compare_digest(left.encode("utf-8"), right.encode("utf-8"))

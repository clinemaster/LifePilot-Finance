"""How long a recording actually is, read from the file itself.

Phase 2 Stage 16, closing risk **R50**. Until now the duration was a number
the **client** sent, and `storage.check_duration` enforced the
ninety-minute ceiling (D72) against it. `RecordingAudioConfirm` said so
honestly in its own docstring: *"nothing in this install can decode audio
to measure it … the check moves to a measurement the day a provider
reports one."*

What that permitted is worth stating plainly, because it is why this stage
exists rather than waiting for a provider: **a three-hour meeting declared
as sixty seconds passed every check.** The byte ceiling did not catch it —
three hours at the recorder's own 32 kbps is about 43 MB, well under the
150 MB cap — so the only thing standing between the ceiling and a file
four times longer than it allows was the client's own arithmetic.

## It needs no decoder, and that is the point

A container **declares its own length** in its header, and both formats
this product accepts say so in a few bytes:

- **ISO-BMFF** (`audio/mp4`, which is what the recorder writes): the
  `moov/mvhd` box holds a `duration` and the `timescale` it is counted in.
- **RIFF/WAVE** (`audio/wav`): `fmt ` holds the byte rate and `data` holds
  the length in bytes, and the division is the duration.

Neither needs a decoder, a library, or a system binary. That matters
because the alternative — `ffprobe` — is the third system dependency this
project would be asking a deployment to install, after Tesseract and a
Whisper binary, and it would make the honest answer *"we cannot check"* on
any install without it.

## It is reading bytes somebody else wrote

So every loop is bounded and nothing recurses without a depth limit:

- at most `MAX_BOXES` boxes are walked, so a file claiming a million
  zero-length boxes cannot hold the parser;
- descent stops at `MAX_DEPTH`, so `moov` inside `moov` inside `moov` is
  not a stack overflow;
- a box whose declared size runs past the end of the file, or back on
  itself, ends the walk rather than seeking wildly;
- only the **first** `MAX_HEADER_BYTES` of the file are ever read, because
  a header that has not appeared by then is a file this cannot measure.

**Unmeasurable is a real answer.** `measure` returns `None` rather than
guessing, and the caller keeps the declared figure and says it did — a
parser that invented a duration would be worse than the client's number,
because at least the client's number is visibly a claim.
"""

from __future__ import annotations

import struct

#: The most boxes or chunks to walk before giving up.
#:
#: A real m4a has a handful at the top level. A thousand is generous for a
#: strange-but-honest file and cheap for a hostile one.
MAX_BOXES = 1_000

#: How deep to descend. `moov` → `mvhd` is two, and nothing this reads is
#: deeper than `moov` → `trak` → `mdia` → `mdhd`.
MAX_DEPTH = 4

#: How much of the file to read. `moov` is usually at the front in a file
#: written for streaming and at the back in one written in a single pass;
#: the recorder's own output has it at the front. 4 MB is far more than a
#: header needs and small enough to read without thinking about it.
MAX_HEADER_BYTES = 4 * 1024 * 1024

#: A duration no real meeting has. Anything past it is a container whose
#: numbers are wrong rather than a recording that long, and believing it
#: would turn a parse error into a refusal somebody cannot act on.
IMPLAUSIBLE_MS = 24 * 60 * 60 * 1000


def measure(stream, content_type: str = "") -> int | None:
    """How long the audio in [stream] is, in milliseconds, or None.

    [content_type] is a hint, not a requirement: both readers are tried
    when it says nothing useful, because the type on the row is a claim
    too and the bytes are the evidence — the same reasoning
    `storage.check_contents` applies to the type itself.
    """
    try:
        head = stream.read(MAX_HEADER_BYTES)
    except Exception:
        return None

    if not head:
        return None

    kind = (content_type or "").split(";")[0].strip().lower()

    readers = (
        [_from_iso_bmff, _from_riff]
        if kind != "audio/wav"
        else [_from_riff, _from_iso_bmff]
    )

    for reader in readers:
        try:
            found = reader(head)
        except Exception:
            # A malformed header is not an exception this should raise:
            # the caller's question is *how long*, and *unknown* is an
            # answer it already handles.
            found = None
        if found is not None and 0 < found <= IMPLAUSIBLE_MS:
            return found

    return None


# --- ISO-BMFF (m4a, mp4) --------------------------------------------------


def _from_iso_bmff(head: bytes) -> int | None:
    """The duration in `moov/mvhd`, in milliseconds.

    A box is `[4-byte size][4-byte type]`, and a size of 1 means the real
    size is the 8 bytes that follow. `mvhd` carries a version, a creation
    and modification time, a `timescale` (units per second) and a
    `duration` in those units — 32-bit each in version 0, 64-bit in
    version 1.
    """
    for box_type, body in _boxes(head, depth=0):
        if box_type == b"mvhd":
            return _mvhd(body)
    return None


def _boxes(data: bytes, *, depth: int):
    """Walk the boxes in [data], descending into `moov` and `trak`.

    Yields `(type, body)`. Bounded by `MAX_BOXES` and `MAX_DEPTH`, and
    stops on any size that does not make sense rather than trusting it.
    """
    if depth > MAX_DEPTH:
        return

    at = 0
    seen = 0
    end = len(data)

    while at + 8 <= end and seen < MAX_BOXES:
        seen += 1
        size = int.from_bytes(data[at : at + 4], "big")
        box_type = data[at + 4 : at + 8]
        header = 8

        if size == 1:
            if at + 16 > end:
                return
            size = int.from_bytes(data[at + 8 : at + 16], "big")
            header = 16
        elif size == 0:
            # "To the end of the file", which is legal and means this is
            # the last box.
            size = end - at

        if size < header or at + size > end:
            # Past the end of what was read, or nonsense. A header that
            # continues beyond `MAX_HEADER_BYTES` is a file this cannot
            # measure, which is a real answer.
            return

        body = data[at + header : at + size]
        yield box_type, body

        if box_type in (b"moov", b"trak", b"mdia"):
            yield from _boxes(body, depth=depth + 1)

        at += size


def _mvhd(body: bytes) -> int | None:
    if len(body) < 4:
        return None

    version = body[0]

    if version == 1:
        # version, flags, two 64-bit times, then the timescale and a
        # 64-bit duration: 32 bytes before anything else in the box.
        if len(body) < 32:
            return None
        timescale, duration = struct.unpack(">IQ", body[20:32])
    else:
        if len(body) < 20:
            return None
        timescale, duration = struct.unpack(">II", body[12:20])

    if timescale <= 0 or duration <= 0:
        return None

    # `duration` can be 0xFFFFFFFF for "unknown", which some writers use
    # for a stream that was still being written.
    if version == 0 and duration == 0xFFFFFFFF:
        return None

    return int(duration * 1000 / timescale)


# --- RIFF/WAVE ------------------------------------------------------------


def _from_riff(head: bytes) -> int | None:
    """`data` size over the byte rate from `fmt `.

    WAV is uncompressed, so the arithmetic is exact rather than an
    estimate — which is also why twenty minutes of it can exceed the byte
    ceiling while three hours of m4a does not (`storage.MAX_BYTES`).
    """
    if len(head) < 12 or head[:4] != b"RIFF" or head[8:12] != b"WAVE":
        return None

    at = 12
    seen = 0
    byte_rate = 0
    end = len(head)

    while at + 8 <= end and seen < MAX_BOXES:
        seen += 1
        chunk = head[at : at + 4]
        size = int.from_bytes(head[at + 4 : at + 8], "little")
        body = head[at + 8 : at + 8 + size]

        if chunk == b"fmt " and len(body) >= 16:
            byte_rate = int.from_bytes(body[8:12], "little")
        elif chunk == b"data":
            if byte_rate <= 0:
                return None
            # The declared chunk size, not what was read: a `data` chunk
            # runs past the end of the header and that is normal.
            return int(size * 1000 / byte_rate)

        # Chunks are padded to even lengths.
        at += 8 + size + (size % 2)

    return None

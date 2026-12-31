"""What a stored file actually is, before anything opens it in earnest.

Phase 2 Stage 2 put the render-bomb **limits** in the storage seam and said
the measuring would arrive with OCR, because *"reading an audio length or
counting PDF pages needs a decoder this install does not have"*. This is that
arrival.

## Why measuring is its own module

Because the order matters and the order is the whole defence.

A decompression bomb is a small file that is expensive to *open*: a few
hundred kilobytes of PNG can declare 50,000 × 50,000 pixels, and whatever
decodes it next allocates 2.5 billion of them. A render bomb is the same
trick with pages. Neither is caught by a byte ceiling, because neither is
big.

So the shape of every function here is: **read the header, decide, and only
then let anything else touch the file.** `Image.open` is lazy — it parses the
header and leaves the pixels alone — which is what makes asking the size
cheap and asking it *first* possible. `pypdf` reads the page tree without
rendering a page.

If this ran after OCR, or inside it, the cost would already have been paid.

## What it does not do

It does not read text. That is `wallet.ocr`'s, and it calls this first.
"""

from __future__ import annotations

import logging
from dataclasses import dataclass

from lifepilot_api import storage
from lifepilot_api.storage import StorageRefused

log = logging.getLogger(__name__)

#: Content types this module can say anything about.
IMAGES = ("image/jpeg", "image/png", "image/heic", "image/webp")
PDF = "application/pdf"


@dataclass(frozen=True, slots=True)
class Shape:
    """What was measured. `None` for anything that does not apply."""

    page_count: int | None = None
    pixel_width: int | None = None
    pixel_height: int | None = None

    @property
    def pixels(self) -> int | None:
        if self.pixel_width is None or self.pixel_height is None:
            return None
        return self.pixel_width * self.pixel_height


def measure(handle, content_type: str) -> Shape:
    """Read [handle]'s header and say how big the work would be.

    Raises `StorageRefused` for a file past a cap — before any caller has
    decoded a pixel or rendered a page, which is the only point at which
    refusing is cheap.

    A file whose header cannot be parsed is **not** refused here: that is a
    broken file rather than a hostile one, and the caller that tries to read
    it will say so in the language of what it was trying to do. This module
    answers one question — *how much work is this* — and declines to guess
    at the rest.
    """
    kind = (content_type or "").split(";")[0].strip().lower()

    if kind == PDF:
        return _pdf(handle)
    if kind in IMAGES:
        return _image(handle)
    # Audio, or anything else. Nothing to measure and nothing to refuse.
    return Shape()


def _pdf(handle) -> Shape:
    try:
        from pypdf import PdfReader
    except ImportError:  # pragma: no cover - declared in `[api]`
        log.warning("pypdf is not installed; a PDF cannot be measured")
        return Shape()

    handle.seek(0)
    try:
        pages = len(PdfReader(handle).pages)
    except Exception:
        # A PDF that will not parse. Broken, not hostile — and the page
        # count is unknown rather than zero, because zero would read as a
        # fact.
        log.info("A PDF's page tree could not be read")
        return Shape()

    # The cap lives in the storage seam, with the other ceilings, so there
    # is one place a limit is written down.
    storage.check_pages(pages)
    return Shape(page_count=pages)


def _image(handle) -> Shape:
    try:
        from PIL import Image
    except ImportError:  # pragma: no cover - declared in `[api]`
        log.warning("Pillow is not installed; an image cannot be measured")
        return Shape()

    handle.seek(0)
    try:
        # `open` parses the header and leaves the pixels alone, which is the
        # whole reason the dimensions can be had cheaply. Nothing here calls
        # `load`.
        with Image.open(handle) as image:
            width, height = image.size
    except Exception:
        log.info("An image's header could not be read")
        return Shape()

    storage.check_dimensions(width, height)
    return Shape(pixel_width=width, pixel_height=height)


def measure_stored(key: str, *, owner_id: int, content_type: str) -> Shape:
    """`measure`, against a file in the store.

    The store is asked for a handle rather than a path, because a path is a
    `local` idea and `s3` will hand back a stream.
    """
    store = storage.provider()
    with store.open(key, owner_id=owner_id) as handle:
        return measure(handle, content_type)


def remember(stored, shape: Shape) -> None:
    """Write a measurement onto a `DocumentFile`, if there is one.

    Separate from measuring so that a caller which only wants to *check* a
    file does not have to decide whether to save what it learned. The
    columns have existed since Stage 2 and been null ever since; this is
    what fills them.
    """
    changed = []
    for field in ("page_count", "pixel_width", "pixel_height"):
        value = getattr(shape, field)
        if value is not None and getattr(stored, field) != value:
            setattr(stored, field, value)
            changed.append(field)
    if changed:
        stored.save(update_fields=changed)


__all__ = ["Shape", "measure", "measure_stored", "remember", "StorageRefused"]

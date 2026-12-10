"""Reading the text of a document, and the job that does it.

Phase 2 Stage 3. The fourth provider seam in this project and shaped exactly
like the three before it — `api.extraction`, `api.assistant`,
`lifepilot_api.storage` — because the point of a seam is that the next one is
recognisable: a Protocol, named classes, a `PROVIDERS` map, and a `provider()`
factory that fails loudly on a name it does not know.

## Nothing reads a document unless somebody asks

Confirming an upload does **not** start OCR. `POST .../ocr/` does. That is the
directive's *"make expensive AI operations explicit and controllable by the
user"*, implemented as the absence of an automatic trigger — a thing to keep
absent rather than a feature to add later.

It is also why the per-account allowance can be a count of jobs rather than a
quota somebody has to manage: nothing is spent without a tap.

## The default reads a text layer and needs nothing

`local` is the only provider, and it does two different things depending on
what it is given:

| Input | How | Needs |
|---|---|---|
| A PDF with an embedded text layer | `pypdf`, in-process | Nothing beyond `[api]` |
| A photograph, or a PDF that is only images | Tesseract via `pytesseract` | **A system package**, `apt install tesseract-ocr`, plus the `[ocr]` extra |

The first path is why the default needs no provisioning at all: a great many
official documents are text-native PDFs, and lifting their text costs a
dependency this install already has. The second is the one that reads a photo
of a NIDA card, and it is honest about being unavailable rather than
pretending: no binary means `wallet.ocr.unavailable`, which names the problem.

That split is deliberate rather than a compromise. A pip extra cannot install
a system binary, so a provider that claimed it could would be a provider that
failed on somebody's first scan.

## What the text is, and is not

It is **not** structured data. "OCR and information extraction" in the brief
is two features: this one produces the text, and reading a document *number*
out of that text is a later, separate thing — one that must never write to a
document on its own, for the same reason voice extraction only ever suggests.
`ocr_result.text` is what was read, and nothing in this stage parses it.

## What is logged

That a file was read, by which provider, how long it took, and how many
characters came out. **Never the text**, never a title, never a key. Somebody
reading the server log must not learn what is on somebody's identity card.
"""

from __future__ import annotations

import logging
import shutil
import time
from dataclasses import dataclass
from typing import Protocol

from django.conf import settings

from jobs.registry import JobFailed, JobInterrupted, register
from jobs.models import Kind
from lifepilot import refusals
from lifepilot_api import fieldcrypt, storage
from lifepilot_api.fieldcrypt import FieldCryptUnavailable
from lifepilot_api.storage import StorageRefused

from . import inspect_file
from .models import DocumentFile, OcrResult, OcrState

log = logging.getLogger(__name__)

#: The most text one file may yield.
#:
#: A 200-page PDF of dense text is a few hundred kilobytes of characters, and
#: a row is not a document store. Truncating is better than refusing: the
#: first part of a certificate is the part with the name on it, and a reader
#: who needs the rest has the file.
MAX_TEXT_CHARACTERS = 200_000

#: How long one file may be read for before the attempt is abandoned.
#:
#: Tesseract on a large scan is seconds; a minute means something is wrong
#: with the file or the machine, and a worker held forever is a queue that
#: has stopped.
TIMEOUT_SECONDS = 60


class OcrUnavailable(Exception):
    """This server cannot read documents at all, or cannot read this kind.

    A server problem rather than a property of the file: retrying after
    somebody installs the missing piece will work, which is why this is not
    `unsupported`.
    """

    def __init__(self, code: str = "wallet.ocr.unavailable", /, **params: object) -> None:
        self.code = code
        self.params = params
        self.message = refusals.written(code, refusals.ENGLISH, **params)
        super().__init__(self.message)


class NothingToRead(Exception):
    """The file was opened and holds no text anybody can lift.

    A property of the file, so retrying will not help — which is exactly
    what `OcrState.UNSUPPORTED` means, and why this is not a failure.
    """


@dataclass(frozen=True, slots=True)
class Reading:
    """What one provider got out of one file."""

    text: str
    language: str = ""
    confidence: float | None = None


class OcrProvider(Protocol):
    """Anything that can read the text of a document."""

    #: Reported on the result so a reviewer can tell which engine produced
    #: it. Never a key, a model name or a URL.
    name: str

    #: Whether the file leaves this server to be read. Disclosed, because
    #: sending somebody's identity document to a third party is their
    #: decision to understand.
    sends_file_offsite: bool

    def read(self, handle, *, content_type: str, language: str | None) -> Reading:
        """The text, or `NothingToRead`, or `OcrUnavailable`."""


class LocalExtractor:
    """A text layer with `pypdf`; a photograph with Tesseract.

    In-process, no credential, and nothing leaves the server. The Tesseract
    half needs a system package and says so when it is missing.
    """

    name = "local"
    sends_file_offsite = False

    #: Tesseract's own names for the two languages this product speaks.
    #: `swa` needs its own trained data (`tesseract-ocr-swa`), and a server
    #: without it falls back rather than refusing: English training reads a
    #: Kiswahili document imperfectly, which is more use than nothing.
    LANGUAGES = {"en": "eng", "sw": "swa"}

    def read(self, handle, *, content_type: str, language: str | None) -> Reading:
        kind = (content_type or "").split(";")[0].strip().lower()

        if kind == inspect_file.PDF:
            lifted = self._text_layer(handle)
            if lifted.strip():
                return Reading(text=lifted, language=language or "")
            # A PDF of scans. Tesseract would have to rasterise every page,
            # which needs Poppler as well as Tesseract — a second system
            # package for a case this stage does not promise. Said plainly
            # rather than attempted badly.
            raise NothingToRead("a PDF with no text layer")

        if kind in inspect_file.IMAGES:
            return self._photograph(handle, language)

        # Audio, or anything else a wallet should not be holding.
        raise NothingToRead(f"nothing reads {kind}")

    # --- the two halves --------------------------------------------------

    def _text_layer(self, handle) -> str:
        try:
            from pypdf import PdfReader
        except ImportError:  # pragma: no cover - declared in `[api]`
            raise OcrUnavailable() from None

        handle.seek(0)
        try:
            reader = PdfReader(handle)
            parts = []
            for page in reader.pages:
                parts.append(page.extract_text() or "")
                if sum(len(part) for part in parts) > MAX_TEXT_CHARACTERS:
                    break
        except Exception:
            # A PDF that will not parse at all.
            raise NothingToRead("this PDF could not be read") from None

        return "\n".join(parts)

    def _photograph(self, handle, language: str | None) -> Reading:
        if shutil.which("tesseract") is None:
            # Named precisely, because the remedy is one command and the
            # person who can run it is reading the log.
            log.warning("OCR was asked for and tesseract is not installed")
            raise OcrUnavailable()

        try:
            import pytesseract
            from PIL import Image
        except ImportError:
            # The binary is there and the client is not. A different
            # problem with the same remedy shape: install the missing half.
            log.warning("tesseract is installed but pytesseract is not")
            raise OcrUnavailable() from None

        handle.seek(0)
        try:
            with Image.open(handle) as image:
                text = pytesseract.image_to_string(
                    image,
                    lang=self.LANGUAGES.get(language or "", "eng"),
                    timeout=TIMEOUT_SECONDS,
                )
        except Exception as error:
            # A timeout, a corrupt image, a Tesseract that fell over. The
            # file is kept either way — see the handler.
            log.info("Tesseract could not read a file: %s", type(error).__name__)
            raise NothingToRead("tesseract could not read it") from None

        if not text.strip():
            raise NothingToRead("no text in the image")
        return Reading(text=text, language=language or "", confidence=None)


#: Every engine this server knows how to read with.
#:
#: One entry, and a cloud provider is deliberately absent rather than
#: stubbed — the same decision as `s3` in the storage map and `celery` in the
#: runner map. A name this server accepted and then could not honour would
#: fail on somebody's first scan.
PROVIDERS: dict[str, type] = {LocalExtractor.name: LocalExtractor}


def provider() -> OcrProvider:
    """The configured reader.

    An unknown name is a configuration mistake and fails here rather than
    falling back: a server quietly reading documents with something other
    than what it was told to use is worse than one that says it cannot.
    """
    configured = getattr(settings, "LIFEPILOT_OCR_PROVIDER", LocalExtractor.name)
    built = PROVIDERS.get(configured)
    if built is None:
        raise OcrUnavailable()
    return built()


# --- the job --------------------------------------------------------------


@register(Kind.OCR)
def read_a_document_file(job) -> None:
    """Read one file's text. Idempotent, owner-scoped, and quiet.

    The four obligations from `jobs/registry.py`, each of them earned here:

    **Idempotent.** A worker restarted mid-job leaves the row `running` and
    another worker re-claims it. If a result already exists for this file,
    this returns without reading again — so a re-run costs nothing and
    cannot produce a second result. Checked by looking for the output, not
    by trusting the state.

    **Owner-scoped.** The file is found through `job.owner_id`, so a job
    carrying somebody else's `target_id` finds nothing rather than reading
    their document and writing the text where they can see it.

    **Loud about failure, in a code.** `JobFailed` carries a refusal code
    and the edge words it in the reader's language.

    **Quiet.** The log line below has a provider, a duration and a
    character count. Not the text.
    """
    stored = _file_for(job)
    if stored is None:
        # The file was deleted between the request and the job. Not a
        # failure: the work is moot and nothing is wrong.
        log.info("Job %s: the file is gone; nothing to read", job.pk)
        return

    if OcrResult.objects.filter(document_file=stored).exists():
        # Already read. The state may say otherwise if a crash landed
        # between the two writes, so the state is corrected and the work is
        # not repeated.
        _set_state(stored, OcrState.DONE)
        log.info("Job %s: already read; nothing to do", job.pk)
        return

    _set_state(stored, OcrState.RUNNING)

    engine = provider()
    started = time.monotonic()

    try:
        reading = _read(stored, engine)
    except OcrUnavailable as unavailable:
        # The server cannot do this. The file is untouched and the state
        # says `failed` rather than `unsupported`, because installing the
        # missing piece and retrying will work.
        _set_state(stored, OcrState.FAILED)
        raise JobFailed(unavailable.code, **unavailable.params) from None
    except NothingToRead as nothing:
        # The file was opened and holds nothing readable. The *job*
        # succeeded — it did the work and the answer is "no text" — and the
        # state says retrying will not help.
        log.info("Job %s: nothing to read (%s)", job.pk, nothing)
        _set_state(stored, OcrState.UNSUPPORTED)
        return
    except StorageRefused as refused:
        # A cap, measured for the first time now that something can open
        # the file. The scan is **kept**: it is somebody's document, and
        # refusing to read it is not a reason to lose it.
        log.info("Job %s: refused before reading (%s)", job.pk, refused.code)
        _set_state(stored, OcrState.FAILED)
        raise JobFailed(refused.code, **refused.params) from None
    except Exception:
        # Unknown cause, so another attempt is worth making. The *code*
        # here says `unreadable`, which reads as a verdict on the file and
        # is really a verdict on nothing — see the Stage 18 report, where
        # it is R70.
        log.exception("Job %s: reading failed", job.pk)
        _set_state(stored, OcrState.FAILED)
        raise JobInterrupted("wallet.ocr.unreadable") from None

    text = reading.text[:MAX_TEXT_CHARACTERS]

    # Encrypted before it is stored (decision D112). The text of a NIDA card
    # contains the number `document_number` is encrypted to protect, so
    # storing one carefully and the other in the clear made the careful one
    # decoration — risk R34 from the Stage 3 report.
    #
    # A server with no key cannot keep a reading. That is a **failure**
    # rather than a quiet plaintext fallback, and it is the same answer the
    # document-number path gives for the same reason.
    try:
        cipher, key_id, _ = fieldcrypt.encrypt(text)
    except FieldCryptUnavailable:
        log.warning("A reading cannot be stored: no field key is configured")
        _set_state(stored, OcrState.FAILED)
        raise JobFailed("wallet.ocr.unstorable") from None

    OcrResult.objects.create(
        document_file=stored,
        text_cipher=cipher,
        text_key_id=key_id,
        character_count=len(text),
        language=reading.language or "",
        confidence=reading.confidence,
        provider=engine.name,
    )
    _set_state(stored, OcrState.DONE)

    # A provider, a duration, and how much came out. Never what it said.
    log.info(
        "Job %s: read %d characters with %s in %.1fs",
        job.pk,
        len(text),
        engine.name,
        time.monotonic() - started,
    )


def text_of(found: OcrResult) -> str:
    """The text back, decrypted.

    The one place a reading is decrypted, so that the rule about *when* that
    happens lives next to the rule about how. Raises
    `FieldCryptUnavailable` for a row no configured key can open, rather
    than returning "" — which is what a file with no text looks like, and
    the two must not be confused.
    """
    if not found.character_count:
        return ""
    return fieldcrypt.decrypt(bytes(found.text_cipher), found.text_key_id)


def _read(stored: DocumentFile, engine: OcrProvider) -> Reading:
    """Measure the file, then read it. In that order, and it matters.

    `inspect_file.measure` parses a header and refuses a decompression or
    render bomb **before** anything decodes a pixel or renders a page. Doing
    it the other way round would mean the cost had already been paid, which
    is the whole of what a bomb is for.
    """
    store = storage.provider()
    with store.open(stored.storage_key, owner_id=_owner_of(stored)) as handle:
        shape = inspect_file.measure(handle, stored.content_type)
        inspect_file.remember(stored, shape)
        return engine.read(
            handle, content_type=stored.content_type, language=None
        )


def _file_for(job) -> DocumentFile | None:
    """The file this job is about, reached through its owner."""
    if job.target_kind != "document_file" or not job.target_id:
        return None
    return DocumentFile.objects.filter(
        pk=job.target_id,
        document__owner_id=job.owner_id,
        document__deleted_at__isnull=True,
    ).first()


def _owner_of(stored: DocumentFile) -> int:
    return stored.document.owner_id


def _set_state(stored: DocumentFile, state: str) -> None:
    if stored.ocr_state != state:
        stored.ocr_state = state
        stored.save(update_fields=["ocr_state"])


# --- what a document says about its text ----------------------------------

#: Which state a document reports when its files disagree, most telling
#: first.
#:
#: The question Stage 2 declined to answer — *"two files, one read and one
#: failed"* — and the answer is an order rather than a rule: show what is
#: happening if anything is happening, then whether there is any text at
#: all, then the most actionable of the ways there is none.
#:
#: `done` above `failed` is the load-bearing part: if one file was read,
#: there **is** text, and a document that said "could not read" while
#: holding text would be wrong in the direction that matters.
PRECEDENCE = (
    OcrState.RUNNING,
    OcrState.QUEUED,
    OcrState.DONE,
    OcrState.FAILED,
    OcrState.UNSUPPORTED,
    OcrState.NONE,
)


def state_of_document(states) -> str:
    """One state for a document, from its files'."""
    held = set(states)
    for candidate in PRECEDENCE:
        if candidate in held:
            return candidate
    return OcrState.NONE

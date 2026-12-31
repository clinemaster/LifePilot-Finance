"""Which file types the wallet accepts, and that one list says so.

The audit this file came out of found the defect worth naming first: the
app's file browser offered **webp** while nothing in the product could name
one, so choosing a `.webp` got as far as `PickedDocument.sniff`, came back
empty, and was refused as *could not be read* — an image the browser had
just presented as acceptable, rejected with a sentence about a broken file.

The fix was to accept it rather than to stop offering it, which is the
reason most of what is below is about **one** list being read in five
places: `storage.MAX_BYTES` is the server's, `PickedDocument.accepted` is the
app's, `MockWalletRepository.maxFileBytes` is the demo build's, the file
browser's `allowedExtensions` is what a person is shown, and
`inspect_file.IMAGES` is what gets measured. A type missing from any one of
them is a type that is accepted somewhere and refused somewhere else.

What is deliberately **not** here: the seam's own ceilings and refusal codes,
which are `test_storage.py`'s, and the parity gates between the server and
the app's copies, which are `test_api_documents.py`'s because that is where
the Dart is already read.
"""

from __future__ import annotations

import io
from pathlib import Path

import pytest

from lifepilot_api import storage
from wallet import inspect_file

# The flow a client performs is already written once, and these reuse it
# rather than restating it: `upload` tickets, PUTs and confirms, and the two
# fixtures give an authenticated client over a store that can encrypt.
from tests.test_api_documents import (  # noqa: F401
    DOCUMENTS,
    a_document,
    store,
    upload,
    wallet,
)

APP = Path(__file__).resolve().parents[1] / "mobile" / "lib" / "features" / "wallet"


def a_webp(pixels: bytes = b"\x00" * 64) -> bytes:
    """A RIFF container whose form type says WEBP.

    Hand-written rather than rendered, because every rule in this file
    except the measuring reads the **header** — `storage.sniff` looks at
    twelve bytes and `check_contents` at what `put` hands it. A picture is
    needed only where a picture is measured, and that test asks Pillow for
    one.
    """
    body = b"WEBPVP8 " + pixels
    return b"RIFF" + len(body).to_bytes(4, "little") + body


def an_avi() -> bytes:
    """The same container, a form type this product does not accept.

    The reason `SIGNATURES` cannot be matched on `RIFF` alone, and the
    reason a WebP branch had to read offset 8 rather than offset 0.
    """
    body = b"AVI LIST" + b"\x00" * 64
    return b"RIFF" + len(body).to_bytes(4, "little") + body


# --- what the store will take ---------------------------------------------


def test_webp_is_a_type_the_store_accepts():
    assert "image/webp" in storage.MAX_BYTES
    assert "image/webp" in storage.SIGNATURES
    assert storage.declared_type("image/webp") == "image/webp"


def test_a_webp_weighs_what_a_photograph_may_weigh():
    """A WebP of a card is a photograph, not a scanned document, so it takes
    the image ceiling rather than the PDF's."""
    assert storage.MAX_BYTES["image/webp"] == storage.MAX_BYTES["image/jpeg"]
    assert (
        storage.MAX_BYTES["application/pdf"] > storage.MAX_BYTES["image/webp"]
    )


def test_the_form_type_is_what_names_a_riff_file():
    """`RIFF` is a container, not a format: a picture of somebody's ID and an
    hour of their meeting open with the same four bytes."""
    assert storage.sniff(a_webp()) == "image/webp"
    assert storage.sniff(b"RIFF" + b"\x00" * 4 + b"WAVEfmt ") == "audio/wav"

    # And the one that is neither, which is why reading offset 8 matters.
    assert storage.sniff(an_avi()) is None


def test_a_truncated_riff_names_nothing_rather_than_raising():
    """Four bytes that begin like a WebP. Reading past the end would be an
    exception where *not recognised* is the answer."""
    assert storage.sniff(b"RIFF") is None
    assert storage.sniff(b"RIFF\x00\x00") is None


@pytest.mark.parametrize(
    "declared", ["image/jpeg", "image/png", "application/pdf", "audio/wav"]
)
def test_a_webp_declared_as_something_else_is_refused(declared):
    """The declared type stays a claim. This is the check that makes the
    app's own sniff a convenience rather than the thing being trusted."""
    with pytest.raises(storage.StorageRefused) as refused:
        storage.check_contents(a_webp(), declared)

    assert refused.value.code == "storage.file.content.mismatch"


def test_something_else_declared_as_a_webp_is_refused():
    with pytest.raises(storage.StorageRefused) as refused:
        storage.check_contents(b"\xff\xd8\xff\xe0" + b"\x00" * 16, "image/webp")

    assert refused.value.code == "storage.file.content.mismatch"


def test_an_avi_is_refused_however_it_is_declared():
    for declared in ("image/webp", "audio/wav"):
        with pytest.raises(storage.StorageRefused):
            storage.check_contents(an_avi(), declared)


def test_a_webp_is_not_offered_to_the_recorder():
    """`audio_types` is derived from `MAX_BYTES` rather than listed again, so
    a fifth image type must not have widened what a meeting may be."""
    assert "image/webp" not in storage.audio_types()
    assert storage.audio_types() == frozenset({"audio/mp4", "audio/wav"})


# --- what gets measured ----------------------------------------------------


def test_a_webp_is_a_type_this_module_measures():
    assert "image/webp" in inspect_file.IMAGES


def test_a_webp_header_gives_up_its_dimensions():
    """The render-bomb check works on a WebP or it does not work on a WebP,
    and `check_dimensions` is the only thing standing between a 50,000-pixel
    declaration and whatever decodes it next."""
    Image = pytest.importorskip("PIL.Image", reason="Pillow is in `[api]`")

    buffer = io.BytesIO()
    Image.new("RGB", (640, 400), (120, 140, 160)).save(buffer, "WEBP")

    shape = inspect_file.measure(buffer, "image/webp")

    assert (shape.pixel_width, shape.pixel_height) == (640, 400)
    assert shape.page_count is None


def test_a_webp_that_will_not_parse_is_broken_rather_than_refused():
    """This module's own rule, applied to the new type: a header it cannot
    read is a broken file, and the caller that tries to use it says so in the
    language of what it was doing."""
    shape = inspect_file.measure(io.BytesIO(a_webp()), "image/webp")

    assert shape.pixel_width is None


# --- what reaches the wallet over HTTP -------------------------------------


def test_a_webp_can_be_uploaded_and_fetched(wallet, store):
    """The whole flow a client performs, for the type that could not be
    chosen before this change: ticket, PUT, confirm, download."""
    document = a_document(wallet)
    issued, confirmed = upload(
        wallet, document, body=a_webp(), content_type="image/webp"
    )

    assert confirmed.status_code == 200, confirmed.json()
    assert confirmed.json()["content_type"] == "image/webp"
    assert confirmed.json()["upload_state"] == "stored"

    link = wallet.get(f"{DOCUMENTS}{document}/files/{issued['id']}/download/")
    assert link.status_code == 200, link.json()


def test_a_webp_past_the_ceiling_is_refused_before_any_bytes_move(
    wallet, store
):
    document = a_document(wallet)

    ticket = wallet.post(
        f"{DOCUMENTS}{document}/files/",
        {
            "content_type": "image/webp",
            "byte_size": storage.MAX_BYTES["image/webp"] + 1,
        },
        format="json",
    )

    assert ticket.status_code == 400, ticket.json()


def test_a_type_the_store_does_not_know_is_refused_at_the_ticket(
    wallet, store
):
    """A GIF: a real format, a real header, and one nothing here accepts."""
    document = a_document(wallet)

    ticket = wallet.post(
        f"{DOCUMENTS}{document}/files/",
        {"content_type": "image/gif", "byte_size": 64},
        format="json",
    )

    assert ticket.status_code == 400, ticket.json()


def test_a_ticket_for_one_type_will_not_carry_another(wallet, store):
    """The declared type is checked twice — at the ticket against a number
    the client sent, and at the bytes against the bytes."""
    from rest_framework.test import APIClient

    document = a_document(wallet)
    body = a_webp()

    ticket = wallet.post(
        f"{DOCUMENTS}{document}/files/",
        {"content_type": "image/png", "byte_size": len(body)},
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()

    sent = APIClient().put(
        ticket.json()["upload_url"], data=body, content_type="image/png"
    )

    assert sent.status_code == 400, sent.content


# --- the app's copy of the same list ---------------------------------------


def _dart(*parts: str) -> str:
    return APP.joinpath(*parts).read_text(encoding="utf-8")


def test_the_app_names_exactly_the_types_the_store_accepts():
    """`PickedDocument.accepted` against the non-audio half of `MAX_BYTES`.

    The gate the audit was missing. `MockWalletRepository.maxFileBytes` was
    already held to this list by `test_api_documents.py`, which is why the
    **demo** build's ceilings never drifted; nothing held the half that
    decides whether a person can choose a file at all.
    """
    import re

    source = _dart("domain", "document_picker.dart")
    block = re.search(
        r"static const Set<String> accepted = \{(.*?)\};", source, re.S
    )
    assert block, "PickedDocument.accepted is no longer declared in the Dart"

    dart = set(re.findall(r"'([\w/.+-]+)'", block.group(1)))
    server = {
        kind for kind in storage.MAX_BYTES if not kind.startswith("audio/")
    }

    assert dart == server


def test_every_type_the_app_can_name_is_one_its_sniff_can_find():
    """A set that listed a type the sniffer cannot recognise would be a
    promise the picker breaks: the browser offers the file, the sniff answers
    nothing, and the refusal is *could not be read*."""
    import re

    source = _dart("domain", "document_picker.dart")
    sniffed = set(re.findall(r"return '([\w/.+-]+)';", source))
    block = re.search(
        r"static const Set<String> accepted = \{(.*?)\};", source, re.S
    )
    assert block

    assert set(re.findall(r"'([\w/.+-]+)'", block.group(1))) == sniffed


#: Which spellings a file browser offers, and which type each one means.
#:
#: The `webp` entry here is the defect this file exists for: it was in the
#: picker's list with nothing on the right-hand side.
EXTENSIONS = {
    "pdf": "application/pdf",
    "jpg": "image/jpeg",
    "jpeg": "image/jpeg",
    "png": "image/png",
    "heic": "image/heic",
    "webp": "image/webp",
}


def test_every_extension_the_browser_offers_has_a_type_behind_it():
    """What a person is shown, against what the upload will carry.

    An extension with no accepted type behind it greys *in* a file the
    product then refuses, which is the worst place to put a refusal: after
    somebody has chosen, and worded as though their file were broken.
    """
    import re

    source = _dart("data", "device_document_picker.dart")
    offered = re.search(r"allowedExtensions: const \[(.*?)\]", source, re.S)
    assert offered, "the offered extensions are no longer declared in the Dart"

    spellings = re.findall(r"'(\w+)'", offered.group(1))

    assert set(spellings) == set(EXTENSIONS), (
        "the picker offers a spelling this test does not classify, or has "
        "stopped offering one it does"
    )

    for spelling in spellings:
        assert EXTENSIONS[spelling] in storage.MAX_BYTES, spelling

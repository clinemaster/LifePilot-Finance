"""The storage seam: keys, limits, contents, links, and the local store.

Phase 1B step 6. Nothing uploads anything yet, so these are the tests of a
contract rather than of a feature — and the contract is almost entirely
about refusing things, which is why there are more refusals here than happy
paths.

Three properties are worth more than the rest, and each has its own section:

- **a caller cannot name a file**, so no client string ever reaches the
  filesystem and `../` cannot be smuggled through one;
- **a key says whose it is**, so a bug in a caller is a refusal rather than
  a cross-account read;
- **the declared type is a claim, not evidence** — the bytes are sniffed
  when they land, because at ticket time there are none to look at.
"""

from __future__ import annotations

import io

import pytest

from lifepilot import refusals

AMINA = 4
JUMA = 9

JPEG = b"\xff\xd8\xff\xe0" + b"\x00" * 64
PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 64
PDF = b"%PDF-1.7\n" + b"\x00" * 64
HEIC = b"\x00\x00\x00\x18ftypheic" + b"\x00" * 64


@pytest.fixture
def storage(tmp_path, settings_override):
    """A local store rooted in this test's own directory."""
    from lifepilot_api import storage as module

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
    ):
        yield module.provider()


@pytest.fixture
def module():
    from lifepilot_api import storage

    return storage


# --- the provider seam ---------------------------------------------------


def test_the_default_provider_needs_no_credentials(storage):
    assert storage.name == "local"


def test_an_unknown_provider_fails_loudly(module, settings_override):
    """A server storing documents somewhere other than where it was told is
    worse than one that says it cannot."""
    with settings_override(LIFEPILOT_STORAGE_PROVIDER="dropbox"):
        with pytest.raises(module.StorageRefused) as refused:
            module.provider()
    assert refused.value.code == "storage.unconfigured"


def test_every_name_in_the_map_works_or_refuses_with_a_code(module):
    """What `s3` being absent used to stand for.

    Until the Phase 2 close-out this test asserted `"s3" not in
    PROVIDERS`, because *a name that raised on first use would break
    somebody's upload*. `s3` is written now, so the assertion that
    carried the principle has to carry it differently: a configured name
    either builds a working store or refuses with a **code** the edge can
    word — never a traceback, and never a silent fall back to the local
    disk.

    `s3` with no bucket is the case that proves it, because that is the
    state a half-configured deployment is actually in.
    """
    assert sorted(module.PROVIDERS) == ["local", "s3"]

    with pytest.raises(module.StorageRefused) as refused:
        module.PROVIDERS["s3"](bucket="")

    assert refused.value.code == "storage.unconfigured"


def test_an_unknown_store_still_fails_loudly(module, settings_override):
    """The other half, and the one that must never relax."""
    with settings_override(LIFEPILOT_STORAGE_PROVIDER="dropbox"):
        with pytest.raises(module.StorageRefused) as refused:
            module.provider()

    assert refused.value.code == "storage.unconfigured"


def test_an_unset_root_is_a_refusal_not_a_guess(module, settings_override):
    with settings_override(LIFEPILOT_STORAGE_ROOT=""):
        with pytest.raises(module.StorageRefused) as refused:
            module.LocalFileStorage()
    assert refused.value.code == "storage.unconfigured"


# --- a caller cannot name a file -----------------------------------------


def test_a_key_is_generated_and_carries_its_owner(module):
    key = module.new_key(AMINA)

    assert key.startswith(f"{AMINA}/")
    assert module.owner_of(key) == AMINA
    # Long enough that guessing one is not a strategy.
    assert len(key.split("/")[1]) >= 32


def test_two_keys_are_never_the_same(module):
    keys = {module.new_key(AMINA) for _ in range(200)}
    assert len(keys) == 200


def test_the_sentinel_cannot_own_a_file(module):
    with pytest.raises(ValueError):
        module.new_key(0)


@pytest.mark.parametrize(
    "hostile",
    [
        "../../etc/passwd",
        "4/../../etc/passwd",
        "4/../9/secret",
        "/etc/passwd",
        "4//../../outside",
        "",
        "nonsense",
    ],
)
def test_a_hostile_key_never_reaches_the_filesystem(storage, module, hostile):
    """Keys are generated, so these cannot arise — but a key also comes
    back from a database row, and a row can be wrong."""
    with pytest.raises(module.StorageRefused):
        storage.exists(hostile, owner_id=AMINA)


def test_a_traversing_key_is_refused_even_with_the_right_owner_prefix(
    storage, module, tmp_path
):
    outside = tmp_path / "outside.txt"
    outside.write_bytes(b"not yours")

    with pytest.raises(module.StorageRefused):
        storage.exists(f"{AMINA}/../../outside.txt", owner_id=AMINA)

    assert outside.read_bytes() == b"not yours", "the file was touched"


# --- a key says whose it is ----------------------------------------------


def test_another_accounts_key_is_refused(storage, module):
    theirs = module.new_key(AMINA)

    with pytest.raises(module.StorageRefused) as refused:
        storage.exists(theirs, owner_id=JUMA)
    assert refused.value.code == "storage.key.malformed"


def test_the_refusal_is_the_same_for_malformed_and_for_someone_elses(module):
    """A caller holding another account's key learns only that it is no good.

    Two different refusals would be an oracle: one of them would mean "that
    is a real file, just not yours".
    """
    theirs = module.new_key(AMINA)

    with pytest.raises(module.StorageRefused) as not_mine:
        module.check_owner(theirs, JUMA)
    with pytest.raises(module.StorageRefused) as nonsense:
        module.check_owner("not-a-key", JUMA)

    assert not_mine.value.code == nonsense.value.code


def test_reading_writing_and_deleting_all_check_the_owner(storage, module):
    key = module.new_key(AMINA)
    storage.put(key, io.BytesIO(JPEG), owner_id=AMINA, content_type="image/jpeg")

    for attempt in (
        lambda: storage.open(key, owner_id=JUMA),
        lambda: storage.delete(key, owner_id=JUMA),
        lambda: storage.url(key, owner_id=JUMA),
        lambda: storage.put(
            key, io.BytesIO(PNG), owner_id=JUMA, content_type="image/png"
        ),
    ):
        with pytest.raises(module.StorageRefused):
            attempt()

    # And the file is still Amina's, unchanged.
    with storage.open(key, owner_id=AMINA) as handle:
        assert handle.read() == JPEG


# --- what may be stored --------------------------------------------------


@pytest.mark.parametrize(
    "content_type, data",
    [
        ("image/jpeg", JPEG),
        ("image/png", PNG),
        ("image/heic", HEIC),
        ("application/pdf", PDF),
    ],
)
def test_the_four_allowed_types_round_trip(storage, module, content_type, data):
    key = module.new_key(AMINA)

    stored = storage.put(key, io.BytesIO(data), owner_id=AMINA, content_type=content_type)

    assert stored.byte_size == len(data)
    assert stored.content_type == content_type
    assert len(stored.checksum_sha256) == 64
    with storage.open(key, owner_id=AMINA) as handle:
        assert handle.read() == data


@pytest.mark.parametrize(
    "content_type",
    ["application/zip", "text/html", "image/svg+xml", "application/x-msdownload", ""],
)
def test_anything_else_is_refused(module, content_type):
    with pytest.raises(module.StorageRefused) as refused:
        module.declared_type(content_type)
    assert refused.value.code == "storage.file.type.unsupported"


def test_a_content_type_with_a_charset_is_still_recognised(module):
    assert module.declared_type("image/jpeg; charset=binary") == "image/jpeg"


def test_a_pdf_may_be_larger_than_a_photograph(module):
    """A scanned multi-page document is legitimately bigger than a photo."""
    assert module.MAX_BYTES["application/pdf"] > module.MAX_BYTES["image/jpeg"]


def test_a_file_over_the_limit_is_refused_with_the_limit_in_the_sentence(module):
    limit = module.MAX_BYTES["image/jpeg"]

    with pytest.raises(module.StorageRefused) as refused:
        module.check_size("image/jpeg", limit + 1)

    assert refused.value.code == "storage.file.too_large"
    assert "10" in refused.value.message


def test_an_empty_file_is_refused(module):
    with pytest.raises(module.StorageRefused) as refused:
        module.check_size("image/jpeg", 0)
    assert refused.value.code == "storage.file.empty"


def test_a_stream_longer_than_it_claimed_is_still_refused(storage, module):
    """The ticket's size check trusts a number the client sent.

    So the bytes are counted as they land, and a client that asked for
    permission to send one megabyte and then sent eleven is stopped — with
    nothing left behind.
    """
    key = module.new_key(AMINA)
    oversized = io.BytesIO(JPEG + b"\x00" * (module.MAX_BYTES["image/jpeg"] + 1))

    with pytest.raises(module.StorageRefused) as refused:
        storage.put(key, oversized, owner_id=AMINA, content_type="image/jpeg")

    assert refused.value.code == "storage.file.too_large"
    assert storage.exists(key, owner_id=AMINA) is False


# --- the declared type is a claim, not evidence --------------------------


@pytest.mark.parametrize(
    "data, expected",
    [(JPEG, "image/jpeg"), (PNG, "image/png"), (PDF, "application/pdf"), (HEIC, "image/heic")],
)
def test_the_bytes_say_what_they_are(module, data, expected):
    assert module.sniff(data) == expected


@pytest.mark.parametrize(
    "data",
    [
        b"PK\x03\x04" + b"\x00" * 32,          # a zip, perhaps a zip bomb
        b"<html><body>hi</body></html>",        # html, for stored XSS
        b"#!/bin/sh\nrm -rf /\n",               # a script
        b"\x00" * 32,                           # nothing recognisable
        b"",
    ],
)
def test_bytes_that_are_not_an_allowed_type_are_not_recognised(module, data):
    assert module.sniff(data) is None


def test_a_file_lying_about_its_type_is_refused(storage, module):
    """A zip renamed to .jpg, which is how a lot of unpleasantness arrives."""
    key = module.new_key(AMINA)
    zipped = io.BytesIO(b"PK\x03\x04" + b"\x00" * 64)

    with pytest.raises(module.StorageRefused) as refused:
        storage.put(key, zipped, owner_id=AMINA, content_type="image/jpeg")

    assert refused.value.code == "storage.file.content.mismatch"
    assert storage.exists(key, owner_id=AMINA) is False


def test_a_real_image_declared_as_the_wrong_image_is_refused(storage, module):
    """Not malice necessarily — but the row would then describe it wrongly."""
    key = module.new_key(AMINA)

    with pytest.raises(module.StorageRefused) as refused:
        storage.put(key, io.BytesIO(PNG), owner_id=AMINA, content_type="image/jpeg")

    assert refused.value.code == "storage.file.content.mismatch"


def test_an_unrecognised_heic_brand_is_not_accepted(module):
    """`ftyp` alone is any ISO-BMFF file, including video containers."""
    assert module.sniff(b"\x00\x00\x00\x18ftypqt  " + b"\x00" * 32) is None


# --- a failed transfer leaves nothing behind -----------------------------


def test_a_refused_upload_leaves_no_partial_file(storage, module, tmp_path):
    key = module.new_key(AMINA)

    with pytest.raises(module.StorageRefused):
        storage.put(
            key, io.BytesIO(b"PK\x03\x04garbage"), owner_id=AMINA, content_type="image/jpeg"
        )

    leftovers = list((tmp_path / "files").rglob("*.part"))
    assert leftovers == [], leftovers
    assert storage.exists(key, owner_id=AMINA) is False


def test_a_stream_that_breaks_mid_transfer_leaves_nothing(storage, module, tmp_path):
    class Breaks(io.RawIOBase):
        def __init__(self):
            self.sent = 0

        def read(self, size=-1):
            if self.sent:
                raise OSError("the connection went away")
            self.sent = 1
            return JPEG

    key = module.new_key(AMINA)
    with pytest.raises(OSError):
        storage.put(key, Breaks(), owner_id=AMINA, content_type="image/jpeg")

    assert list((tmp_path / "files").rglob("*.part")) == []
    assert storage.exists(key, owner_id=AMINA) is False


# --- links ---------------------------------------------------------------


def test_a_link_round_trips(module):
    key = module.new_key(AMINA)

    assert module.unsign_key(module.sign_key(key)) == key


def test_a_tampered_link_is_refused(module):
    token = module.sign_key(module.new_key(AMINA))
    tampered = token.replace(f"{AMINA}/", f"{JUMA}/", 1)

    with pytest.raises(module.StorageRefused) as refused:
        module.unsign_key(tampered)
    assert refused.value.code == "storage.link.invalid"


def test_an_expired_link_says_so_rather_than_looking_forged(module):
    """Different things to a reader: one means "open it again"."""
    token = module.sign_key(module.new_key(AMINA))

    with pytest.raises(module.StorageRefused) as refused:
        module.unsign_key(token, max_age=-1)
    assert refused.value.code == "storage.link.expired"


def test_a_token_from_elsewhere_in_the_project_cannot_be_replayed_here(module):
    """The signer is salted, so one signed value is not another."""
    from django.core import signing

    elsewhere = signing.TimestampSigner(salt="something.else").sign("4/abc")

    with pytest.raises(module.StorageRefused) as refused:
        module.unsign_key(elsewhere)
    assert refused.value.code == "storage.link.invalid"


def test_a_fetch_url_is_a_capability_that_expires(storage, module):
    """The token carries the key in plain sight, and that is the design.

    Django's signer signs a value; it does not hide one. The key is not a
    secret — what grants access is a signature over it that cannot be
    produced without `SECRET_KEY` and stops being honoured after the TTL.
    So the properties worth asserting are forgery and expiry, not secrecy.
    """
    key = module.new_key(AMINA)

    url = storage.url(key, owner_id=AMINA)
    assert url.startswith("/api/v1/files/")

    token = url[len("/api/v1/files/") :].rstrip("/")
    assert module.unsign_key(token) == key
    # Strip the signature and it stops working.
    with pytest.raises(module.StorageRefused):
        module.unsign_key(token.rsplit(":", 1)[0])


# --- the upload ticket ---------------------------------------------------


def test_a_ticket_describes_one_upload(storage, module):
    ticket = storage.ticket(owner_id=AMINA, content_type="image/jpeg", byte_size=1024)

    assert ticket.method == "PUT"
    assert module.owner_of(ticket.key) == AMINA
    assert ticket.max_bytes == module.MAX_BYTES["image/jpeg"]
    assert ticket.expires_at > ""
    # The URL is a signed capability over that one key, and no other.
    token = ticket.url[len("/api/v1/files/upload/") :].rstrip("/")
    assert module.unsign_key(token) == ticket.key


def test_a_ticket_is_refused_before_a_byte_is_sent(storage, module):
    """So a client learns before spending a minute of somebody's data."""
    with pytest.raises(module.StorageRefused) as too_big:
        storage.ticket(
            owner_id=AMINA,
            content_type="image/jpeg",
            byte_size=module.MAX_BYTES["image/jpeg"] + 1,
        )
    assert too_big.value.code == "storage.file.too_large"

    with pytest.raises(module.StorageRefused) as wrong_kind:
        storage.ticket(owner_id=AMINA, content_type="application/zip", byte_size=10)
    assert wrong_kind.value.code == "storage.file.type.unsupported"


def test_each_ticket_gets_its_own_key(storage):
    first = storage.ticket(owner_id=AMINA, content_type="image/jpeg", byte_size=10)
    second = storage.ticket(owner_id=AMINA, content_type="image/jpeg", byte_size=10)

    assert first.key != second.key


def test_a_ticket_serialises_for_a_response(storage):
    body = storage.ticket(
        owner_id=AMINA, content_type="application/pdf", byte_size=2048
    ).as_dict()

    assert set(body) == {
        "key",
        "upload_url",
        "method",
        "content_type",
        "max_bytes",
        "expires_at",
    }


# --- reading, deleting, forgetting ---------------------------------------


def test_opening_a_file_that_has_not_arrived_says_so(storage, module):
    ticketed = storage.ticket(owner_id=AMINA, content_type="image/jpeg", byte_size=10)

    with pytest.raises(module.StorageRefused) as refused:
        storage.open(ticketed.key, owner_id=AMINA)
    assert refused.value.code == "storage.file.missing"


def test_deleting_is_idempotent(storage, module):
    key = module.new_key(AMINA)
    storage.put(key, io.BytesIO(JPEG), owner_id=AMINA, content_type="image/jpeg")

    assert storage.delete(key, owner_id=AMINA) is True
    assert storage.delete(key, owner_id=AMINA) is False
    assert storage.exists(key, owner_id=AMINA) is False


def test_an_account_can_be_forgotten_entirely(storage, module):
    """Strategy §7 promises deletion, which has to mean the bytes are gone."""
    mine = [module.new_key(AMINA) for _ in range(3)]
    theirs = module.new_key(JUMA)
    for key in mine:
        storage.put(key, io.BytesIO(JPEG), owner_id=AMINA, content_type="image/jpeg")
    storage.put(theirs, io.BytesIO(PNG), owner_id=JUMA, content_type="image/png")

    removed = storage.forget_everything_for(AMINA)

    assert removed == 3
    for key in mine:
        assert storage.exists(key, owner_id=AMINA) is False
    # And nobody else's files went with them.
    assert storage.exists(theirs, owner_id=JUMA) is True


def test_forgetting_an_account_with_nothing_stored_is_not_an_error(storage):
    assert storage.forget_everything_for(JUMA) == 0


# --- the engine stays out of it ------------------------------------------


def test_the_engine_knows_nothing_about_files():
    """Rule 3 as amended: byte custody lives in `backend/`, never the engine.

    A storage import inside `src/lifepilot/` would be the start of the
    engine growing a second responsibility, and it would break
    `pip install -e .` the moment that storage needed a client library.
    """
    import pathlib

    import re

    root = pathlib.Path(__file__).resolve().parent.parent / "src" / "lifepilot"
    # Imports, not the word: `db.py` is allowed to call itself a storage
    # layer, and a comment mentioning files is not a dependency.
    importing = re.compile(
        r"^\s*(?:from|import)\s+\S*(?:storage|lifepilot_api|django|boto3)", re.M
    )
    offenders = [
        path.name
        for path in root.glob("*.py")
        if importing.search(path.read_text(encoding="utf-8"))
    ]
    assert offenders == [], offenders


def test_every_storage_refusal_is_written_in_both_languages(module):
    """The same rule as everything else: worded once, read in two languages."""
    codes = sorted(
        code for code in refusals.CATALOGUE if code.startswith("storage.")
    )
    assert len(codes) >= 9

    for code in codes:
        english = refusals.written(code, "en", megabytes=10)
        swahili = refusals.written(code, "sw", megabytes=10)
        assert english and swahili, code
        assert english != swahili, code

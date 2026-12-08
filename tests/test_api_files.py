"""The two endpoints the storage seam has been pointing at since step 6.

`LocalFileStorage.ticket` has issued `/api/v1/files/upload/{token}/` and
`LocalFileStorage.url` has issued `/api/v1/files/{token}/` since Phase 1B,
and until Stage 1 neither existed: the seam was built, reviewed and tested
against an upload flow nothing could perform.

These tests drive the real flow — ticket, PUT, fetch — through the real
views, because the property worth holding is that the three steps fit
together. The seam's own rules (sniffing, containment, ceilings) are
`tests/test_storage.py`'s; what is here is what HTTP adds.
"""

from __future__ import annotations

import pytest

JPEG = b"\xff\xd8\xff\xe0" + b"\x00" * 64
PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 64
PDF = b"%PDF-1.7\n" + b"\x00" * 64
M4A = b"\x00\x00\x00\x18ftypM4A " + b"\x00" * 64
WAV = b"RIFF\x24\x00\x00\x00WAVE" + b"\x00" * 64


@pytest.fixture
def store(tmp_path, ledger_path, settings_override):
    """A local store rooted in this test's own directory."""
    from lifepilot_api import storage as module

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
    ):
        yield module


@pytest.fixture
def client(store):
    """A client with no credentials at all.

    Deliberately: the signed token is the capability, which is what keeps
    the Flutter upload path identical against the local store and against
    an object store that has never heard of a LifePilot session.
    """
    from rest_framework.test import APIClient

    return APIClient()


def ticket_for(store, *, owner_id=4, content_type="image/jpeg", byte_size=68):
    return store.provider().ticket(
        owner_id=owner_id, content_type=content_type, byte_size=byte_size
    )


def put(client, url, body, content_type):
    return client.put(url, data=body, content_type=content_type)


# --- the round trip -------------------------------------------------------


def test_a_ticket_leads_to_an_upload_that_leads_to_the_bytes_back(client, store):
    ticket = ticket_for(store)

    written = put(client, ticket.url, JPEG, "image/jpeg")

    assert written.status_code == 201, written.content
    body = written.json()
    assert body["key"] == ticket.key
    assert body["byte_size"] == len(JPEG)
    assert body["content_type"] == "image/jpeg"
    assert len(body["checksum_sha256"]) == 64

    link = store.provider().url(ticket.key, owner_id=4)
    fetched = client.get(link)

    assert fetched.status_code == 200
    assert b"".join(fetched.streaming_content) == JPEG


def test_the_upload_url_is_the_one_the_ticket_named(client, store):
    """The ticket is the only thing that says where bytes go, so the view
    has to answer at the path the seam already generates."""
    ticket = ticket_for(store)

    assert ticket.url.startswith("/api/v1/files/upload/")
    assert put(client, ticket.url, JPEG, "image/jpeg").status_code == 201


def test_neither_endpoint_asks_for_a_credential(client, store):
    """An S3 presigned PUT has never heard of a LifePilot session, and the
    client flow has to be the same either way."""
    ticket = ticket_for(store)

    assert put(client, ticket.url, JPEG, "image/jpeg").status_code == 201
    assert client.get(store.provider().url(ticket.key, owner_id=4)).status_code == 200


@pytest.mark.parametrize(
    "content_type, body",
    [
        ("image/jpeg", JPEG),
        ("image/png", PNG),
        ("application/pdf", PDF),
        ("audio/mp4", M4A),
        ("audio/wav", WAV),
    ],
)
def test_every_permitted_type_round_trips(client, store, content_type, body):
    """Including the two audio formats Stage 1 added for the recorder."""
    ticket = ticket_for(store, content_type=content_type, byte_size=len(body))

    written = put(client, ticket.url, body, content_type)

    assert written.status_code == 201, written.content
    assert written.json()["content_type"] == content_type


# --- what the view refuses ------------------------------------------------


def test_bytes_that_lie_about_their_type_are_refused(client, store):
    """The declared type is a claim; the first bytes are the evidence."""
    ticket = ticket_for(store)

    refused = put(client, ticket.url, PDF, "image/jpeg")

    assert refused.status_code == 400
    assert "not the kind of file" in refused.json()["detail"]


def test_an_m4a_is_not_mistaken_for_a_photograph(client, store):
    """HEIC and m4a are the same container, so only the brand separates a
    photograph from an hour of somebody's meeting."""
    ticket = ticket_for(store, content_type="image/heic", byte_size=len(M4A))

    refused = put(client, ticket.url, M4A, "image/heic")

    assert refused.status_code == 400


def test_a_type_the_store_will_not_take_is_refused(client, store):
    ticket = ticket_for(store)

    refused = put(client, ticket.url, b"MZ\x90\x00", "application/x-dosexec")

    assert refused.status_code == 400
    assert "cannot be stored here" in refused.json()["detail"]


def test_an_empty_upload_is_refused(client, store):
    ticket = ticket_for(store)

    refused = put(client, ticket.url, b"", "image/jpeg")

    assert refused.status_code == 400


def test_an_upload_past_the_ceiling_is_refused_and_leaves_nothing(
    client, store, monkeypatch
):
    """Counted as the bytes land, because the ticket's size came from the
    client. A refused upload leaves no `.part` file behind."""
    import pathlib

    monkeypatch.setitem(store.MAX_BYTES, "image/jpeg", 32)
    ticket = ticket_for(store, byte_size=16)

    refused = put(client, ticket.url, JPEG, "image/jpeg")

    assert refused.status_code == 400
    assert "at most" in refused.json()["detail"]

    root = pathlib.Path(store.provider().root)
    assert list(root.rglob("*.part")) == []
    assert list(root.rglob("*")) == [root / "4"] or not (root / "4").exists()


# --- dead links -----------------------------------------------------------


def test_a_tampered_token_is_a_404(client, store):
    assert client.get("/api/v1/files/4/abc:1xb3Ox:not-a-signature/").status_code == 404


def test_a_token_carries_a_slash_and_still_routes(client, store):
    """A storage key is `{owner}/{random}` and the signer puts it in the
    token, so the route has to accept a slash inside one. `str:` does not,
    which meant every one of these URLs 404'd — invisibly, because the seam
    has been issuing them since step 6 with nothing routed to them."""
    ticket = ticket_for(store)

    assert "/" in ticket.url.removeprefix("/api/v1/files/upload/").rstrip("/")
    assert put(client, ticket.url, JPEG, "image/jpeg").status_code == 201


def test_an_expired_link_says_so_and_a_forged_one_does_not(client, store):
    """The seam's own rule: expiry and tampering mean different things to a
    reader — one means *open it again* — so the sentences differ even
    though the status does not."""
    ticket = ticket_for(store)
    put(client, ticket.url, JPEG, "image/jpeg")

    signed = store.sign_key(ticket.key)
    expired = client.get(f"/api/v1/files/{signed}/", HTTP_X_UNUSED="")
    assert expired.status_code == 200  # not expired yet

    # Expiry is checked rather than merely encoded, so a zero lifetime is
    # the honest way to reach it without waiting five minutes.
    import lifepilot_api.storage as module

    monkey = module.DEFAULT_TTL
    try:
        module.DEFAULT_TTL = -1
        dead = client.get(f"/api/v1/files/{signed}/")
    finally:
        module.DEFAULT_TTL = monkey

    assert dead.status_code == 404
    assert "expired" in dead.json()["detail"].lower()

    forged = client.get(f"/api/v1/files/{signed}x/")
    assert forged.status_code == 404
    assert "expired" not in forged.json()["detail"].lower()


def test_a_key_for_a_file_that_was_never_uploaded_is_a_404(client, store):
    ticket = ticket_for(store)

    missing = client.get(store.provider().url(ticket.key, owner_id=4))

    assert missing.status_code == 404


def test_a_signed_token_cannot_be_pointed_at_another_account(client, store):
    """A token names a key and a key names its owner, so there is nothing
    to mix. What this pins is that the owner in the key is what decides
    which directory is read — not a parameter, and not a header."""
    ticket = ticket_for(store, owner_id=4)
    put(client, ticket.url, JPEG, "image/jpeg")

    # A key that starts with another account's id and climbs out of it.
    crafted = store.sign_key(f"9/../{ticket.key}")

    assert client.get(f"/api/v1/files/{crafted}/").status_code == 404


# --- what the download says about itself ----------------------------------


def test_the_download_refuses_to_guess_what_the_bytes_are(client, store):
    """It knows a key and nothing else. Guessing a Content-Type from a
    sniff, on an unauthenticated response, is how a stored file becomes a
    stored script."""
    ticket = ticket_for(store, content_type="application/pdf", byte_size=len(PDF))
    put(client, ticket.url, PDF, "application/pdf")

    fetched = client.get(store.provider().url(ticket.key, owner_id=4))

    assert fetched["Content-Type"] == "application/octet-stream"
    assert fetched["X-Content-Type-Options"] == "nosniff"
    assert "attachment" in fetched["Content-Disposition"]


def test_a_capability_is_not_left_in_a_cache(client, store):
    ticket = ticket_for(store)
    put(client, ticket.url, JPEG, "image/jpeg")

    fetched = client.get(store.provider().url(ticket.key, owner_id=4))

    assert "no-store" in fetched["Cache-Control"]


def test_the_filename_is_the_keys_random_half_and_not_a_users_words(client, store):
    """A filename is content. This endpoint has none of it."""
    ticket = ticket_for(store)
    put(client, ticket.url, JPEG, "image/jpeg")

    fetched = client.get(store.provider().url(ticket.key, owner_id=4))

    assert ticket.key.split("/")[-1] in fetched["Content-Disposition"]


# --- the parser, which is the point of A9 ---------------------------------


def test_the_body_parser_is_on_this_view_and_not_on_the_service(api, ledger_path):
    """Finding A9's fix is a parser on one view. A service that accepted
    bodies everywhere would accept them on endpoints with no reason to."""
    from rest_framework.parsers import JSONParser
    from rest_framework.settings import api_settings

    from api.files import FileUpload, RawStream

    assert api_settings.DEFAULT_PARSER_CLASSES == [JSONParser]
    assert FileUpload.parser_classes == [RawStream]


def test_the_upload_is_never_held_whole_in_memory(client, store):
    """The parser hands the view a stream, not a body.

    `request.body` would be a 150 MB allocation per concurrent upload,
    which is a denial of service with a polite name.
    """
    from api.files import RawStream

    parsed = RawStream().parse(stream := object())

    assert parsed is stream

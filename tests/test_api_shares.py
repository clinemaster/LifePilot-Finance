"""Sharing a document, which is the one feature that gives access away.

`RELEASE_1_PHASE_1_REVIEW.md` §11.5 lists seven constraints that make an
unauthenticated endpoint over somebody's identity documents defensible. Each
one has a test here, and the two it could not have listed — the OCR text and
the owner's notes — have one too.

The resolve endpoint is driven with a **bare client**, no credentials, because
that is what a landlord's phone is.
"""

from __future__ import annotations

import pytest

DOCUMENTS = "/api/v1/documents/"
JPEG = b"\xff\xd8\xff\xe0" + b"\x00" * 64
NUMBER = "19920411-12345-00001-23"


@pytest.fixture
def store(tmp_path, ledger_path, settings_override):
    from lifepilot_api import fieldcrypt
    from lifepilot_api import storage as module

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
    ):
        yield module


@pytest.fixture
def wallet(api, store):
    return api


@pytest.fixture
def stranger():
    """A client with no credentials at all, which is the point."""
    from rest_framework.test import APIClient

    return APIClient()


def a_document(client, **overrides) -> int:
    body = {
        "kind": "driving_licence",
        "title": "Driving licence",
        "issuing_authority": "TRA",
        "expires_on": "2027-04-10",
        "notes": "in the blue folder, renew before the trip",
        "document_number": NUMBER,
    }
    body.update(overrides)
    created = client.post(DOCUMENTS, body, format="json")
    assert created.status_code == 201, created.json()
    return created.json()["id"]


def with_file(client, document_id, body=JPEG, content_type="image/jpeg") -> int:
    from rest_framework.test import APIClient

    ticket = client.post(
        f"{DOCUMENTS}{document_id}/files/",
        {"content_type": content_type, "byte_size": len(body)},
        format="json",
    ).json()
    APIClient().put(ticket["upload_url"], data=body, content_type=content_type)
    client.post(f"{DOCUMENTS}{document_id}/files/{ticket['id']}/confirm/")
    return ticket["id"]


def share(client, document_id, **overrides):
    body = {"expires_in_hours": 24}
    body.update(overrides)
    return client.post(f"{DOCUMENTS}{document_id}/shares/", body, format="json")


def resolve(stranger, token: str):
    return stranger.get(f"/api/v1/shares/{token}/")


# --- the token is shown once and never stored -----------------------------


def test_a_link_is_created_and_the_token_comes_back_once(wallet):
    document_id = a_document(wallet)

    created = share(wallet, document_id)

    assert created.status_code == 201
    body = created.json()
    assert body["token"]
    assert body["path"] == f"/api/v1/shares/{body['token']}/"
    assert body["state"] == "active"


def test_the_token_is_not_stored_anywhere(wallet):
    """A database dump must not be a set of working share links."""
    from wallet.models import DocumentShare

    document_id = a_document(wallet)
    token = share(wallet, document_id).json()["token"]

    row = DocumentShare.objects.get()
    assert token not in str(row.__dict__)
    assert row.token_hash != token
    assert len(row.token_hash) == 64


def test_a_listing_never_carries_the_token(wallet):
    """A listing is a thing that gets logged, cached and screenshotted."""
    document_id = a_document(wallet)
    token = share(wallet, document_id).json()["token"]

    listed = wallet.get(f"{DOCUMENTS}{document_id}/shares/").json()

    assert listed["count"] == 1
    assert token not in str(listed)
    assert "token" not in listed["results"][0]


def test_two_links_are_two_different_tokens(wallet):
    document_id = a_document(wallet)

    first = share(wallet, document_id).json()["token"]
    second = share(wallet, document_id).json()["token"]

    assert first != second


# --- expiry is mandatory and capped ---------------------------------------


def test_a_link_cannot_be_asked_for_without_saying_how_long(wallet):
    document_id = a_document(wallet)

    refused = wallet.post(f"{DOCUMENTS}{document_id}/shares/", {}, format="json")

    assert refused.status_code == 400
    assert "expires_in_hours" in refused.json()


@pytest.mark.parametrize("hours", [0, -1, 24 * 8, 10_000])
def test_a_lifetime_outside_the_cap_is_refused_rather_than_clamped(wallet, hours):
    """A share's lifetime is a decision somebody is making about another
    person's access to their identity document. Quietly giving them a week
    when they asked for a year answers a question they did not ask."""
    document_id = a_document(wallet)

    refused = share(wallet, document_id, expires_in_hours=hours)

    assert refused.status_code == 400
    assert "168" in refused.json()["expires_in_hours"][0]


def test_the_cap_refusal_is_in_the_readers_language(wallet):
    document_id = a_document(wallet)

    refused = wallet.post(
        f"{DOCUMENTS}{document_id}/shares/",
        {"expires_in_hours": 10_000},
        format="json",
        HTTP_ACCEPT_LANGUAGE="sw",
    )

    assert "Kiungo" in refused.json()["expires_in_hours"][0]


def test_a_view_cap_of_zero_is_refused(wallet):
    document_id = a_document(wallet)

    refused = share(wallet, document_id, max_views=0)

    assert refused.status_code == 400
    assert "max_views" in refused.json()


# --- what a stranger can see ----------------------------------------------


def test_a_stranger_with_the_link_sees_the_document(wallet, stranger):
    document_id = a_document(wallet)
    with_file(wallet, document_id)
    token = share(wallet, document_id).json()["token"]

    opened = resolve(stranger, token)

    assert opened.status_code == 200
    body = opened.json()
    assert body["title"] == "Driving licence"
    assert body["kind_label"] == "Driving licence"
    assert body["issuing_authority"] == "TRA"
    assert body["expires_on"] == "2027-04-10"
    assert len(body["files"]) == 1
    assert body["files"][0]["url"].startswith("/api/v1/files/")


def test_the_label_is_in_the_strangers_language(wallet, stranger):
    document_id = a_document(wallet)
    token = share(wallet, document_id).json()["token"]

    opened = resolve(stranger, token)
    swahili = stranger.get(
        f"/api/v1/shares/{token}/", HTTP_ACCEPT_LANGUAGE="sw"
    )

    assert opened.json()["kind_label"] == "Driving licence"
    assert swahili.json()["kind_label"] == "Leseni ya udereva"


def test_a_stranger_never_sees_the_document_number(wallet, stranger):
    """§11.5: *never `document_number`*. Not the full value, and not the
    mask either — the payload has no such field to forget."""
    document_id = a_document(wallet)
    token = share(wallet, document_id).json()["token"]

    body = resolve(stranger, token).json()

    assert NUMBER not in str(body)
    assert "document_number" not in body
    assert "has_number" not in body
    assert "0123" not in str(body)


def test_a_stranger_never_sees_the_ocr_text(wallet, stranger):
    """§11.5 could not list this — OCR did not exist when it was written.

    The text of a NIDA card contains the number the payload deliberately
    omits, so including it would hand over by the back door exactly what
    the front door refuses.
    """
    from pypdf import PdfWriter
    from pypdf.generic import DecodedStreamObject, DictionaryObject, NameObject
    import io

    def a_text_pdf(words):
        writer = PdfWriter()
        page = writer.add_blank_page(width=200, height=200)
        font = DictionaryObject()
        font.update(
            {
                NameObject("/Type"): NameObject("/Font"),
                NameObject("/Subtype"): NameObject("/Type1"),
                NameObject("/BaseFont"): NameObject("/Helvetica"),
            }
        )
        pack = DictionaryObject()
        pack[NameObject("/F1")] = font
        resources = DictionaryObject()
        resources[NameObject("/Font")] = pack
        page[NameObject("/Resources")] = resources
        stream = DecodedStreamObject()
        stream.set_data(f"BT /F1 12 Tf 10 100 Td ({words}) Tj ET".encode("latin-1"))
        page[NameObject("/Contents")] = stream
        buffer = io.BytesIO()
        writer.write(buffer)
        return buffer.getvalue()

    document_id = a_document(wallet)
    pdf = a_text_pdf("SECRETNUMBER 19920411")
    file_id = with_file(
        wallet, document_id, body=pdf, content_type="application/pdf"
    )
    wallet.post(f"{DOCUMENTS}{document_id}/files/{file_id}/ocr/")
    # The owner can read it.
    assert "SECRETNUMBER" in wallet.get(
        f"{DOCUMENTS}{document_id}/files/{file_id}/ocr/"
    ).json()["text"]

    token = share(wallet, document_id).json()["token"]
    body = resolve(stranger, token).json()

    assert "SECRETNUMBER" not in str(body)
    assert "text" not in str(body)


def test_a_stranger_never_sees_the_owners_notes(wallet, stranger):
    """`notes` is where somebody writes "renew before the trip" — an
    annotation for themselves, not for the person they are showing a
    licence to."""
    document_id = a_document(wallet)
    token = share(wallet, document_id).json()["token"]

    body = resolve(stranger, token).json()

    assert "blue folder" not in str(body)
    assert "notes" not in body


def test_a_stranger_learns_nothing_about_the_account(wallet, stranger):
    document_id = a_document(wallet)
    token = share(wallet, document_id).json()["token"]

    body = resolve(stranger, token).json()

    assert "amina" not in str(body).lower()
    assert "owner" not in body
    assert "id" not in body


def test_a_stranger_sees_only_the_shared_document(wallet, stranger):
    """A link is to one document, and a second one must be invisible."""
    shared = a_document(wallet, title="Shared licence")
    a_document(wallet, title="Private passport", kind="passport")
    token = share(wallet, shared).json()["token"]

    body = resolve(stranger, token).json()

    assert "Private passport" not in str(body)


def test_a_stranger_gets_links_rather_than_bytes(wallet, stranger):
    """Rule 2 of the storage seam. The link is shorter-lived than the
    share, so a URL kept from a page loaded today is useless tomorrow."""
    document_id = a_document(wallet)
    with_file(wallet, document_id)
    token = share(wallet, document_id, expires_in_hours=168).json()["token"]

    body = resolve(stranger, token).json()

    assert body["files"][0]["expires_in_seconds"] <= 300
    fetched = stranger.get(body["files"][0]["url"])
    assert fetched.status_code == 200


# --- every dead link is dead in the same way ------------------------------


def test_a_token_that_never_existed_is_a_404(stranger, store):
    assert resolve(stranger, "not-a-real-token").status_code == 404


def test_an_expired_link_is_a_404(wallet, stranger):
    from django.utils import timezone
    from datetime import timedelta

    from wallet.models import DocumentShare

    document_id = a_document(wallet)
    token = share(wallet, document_id).json()["token"]
    DocumentShare.objects.update(expires_at=timezone.now() - timedelta(hours=1))

    assert resolve(stranger, token).status_code == 404


def test_a_revoked_link_is_a_404(wallet, stranger):
    document_id = a_document(wallet)
    created = share(wallet, document_id).json()
    token = created["token"]

    assert wallet.delete(
        f"{DOCUMENTS}{document_id}/shares/{created['id']}/"
    ).status_code == 204

    assert resolve(stranger, token).status_code == 404


def test_an_exhausted_link_is_a_404(wallet, stranger):
    document_id = a_document(wallet)
    token = share(wallet, document_id, max_views=1).json()["token"]

    assert resolve(stranger, token).status_code == 200
    assert resolve(stranger, token).status_code == 404


def test_a_link_to_a_deleted_document_is_a_404(wallet, stranger):
    """Deleting a document has to take its links with it, or a soft delete
    would be a soft delete of the owner's view only."""
    document_id = a_document(wallet)
    token = share(wallet, document_id).json()["token"]
    wallet.delete(f"{DOCUMENTS}{document_id}/")

    assert resolve(stranger, token).status_code == 404


def test_every_dead_link_says_exactly_the_same_thing(wallet, stranger):
    """*"Different responses let someone enumerate which tokens were once
    real."* Four ways to be dead, one answer."""
    from datetime import timedelta

    from django.utils import timezone

    from wallet.models import DocumentShare

    # Never existed.
    never = resolve(stranger, "wholly-invented-token")

    # Revoked.
    first = a_document(wallet)
    revoked_share = share(wallet, first).json()
    wallet.delete(f"{DOCUMENTS}{first}/shares/{revoked_share['id']}/")
    revoked = resolve(stranger, revoked_share["token"])

    # Expired.
    second = a_document(wallet)
    expired_token = share(wallet, second).json()["token"]
    DocumentShare.objects.filter(document_id=second).update(
        expires_at=timezone.now() - timedelta(hours=1)
    )
    expired = resolve(stranger, expired_token)

    # Exhausted.
    third = a_document(wallet)
    spent_token = share(wallet, third, max_views=1).json()["token"]
    resolve(stranger, spent_token)
    exhausted = resolve(stranger, spent_token)

    answers = {never.status_code, revoked.status_code, expired.status_code,
               exhausted.status_code}
    bodies = {
        never.json()["detail"],
        revoked.json()["detail"],
        expired.json()["detail"],
        exhausted.json()["detail"],
    }

    assert answers == {404}
    assert len(bodies) == 1, bodies


def test_a_dead_link_is_not_logged_with_its_token(wallet, stranger, caplog):
    """A log of attempted share tokens is a log of share tokens."""
    import logging

    with caplog.at_level(logging.DEBUG):
        resolve(stranger, "a-token-somebody-tried")

    logged = "\n".join(record.getMessage() for record in caplog.records)
    assert "a-token-somebody-tried" not in logged


# --- the view cap, and the race on it -------------------------------------


def test_views_are_counted_and_reported_to_the_owner(wallet, stranger):
    document_id = a_document(wallet)
    created = share(wallet, document_id, max_views=3).json()

    resolve(stranger, created["token"])
    resolve(stranger, created["token"])

    listed = wallet.get(f"{DOCUMENTS}{document_id}/shares/").json()["results"][0]
    assert listed["view_count"] == 2
    assert listed["views_left"] == 1


def test_an_uncapped_link_reports_no_limit(wallet, stranger):
    document_id = a_document(wallet)
    created = share(wallet, document_id).json()

    resolve(stranger, created["token"])

    listed = wallet.get(f"{DOCUMENTS}{document_id}/shares/").json()["results"][0]
    assert listed["max_views"] is None
    assert listed["views_left"] is None


def test_the_cap_cannot_be_exceeded_by_opening_it_twice_at_once(wallet):
    """A conditional UPDATE, like `jobs.queue.claim`. Checking and then
    incrementing is the version that works until two people tap a link at
    the same moment."""
    from wallet.models import DocumentShare
    from api.shares import ShareResolve
    from django.utils import timezone

    document_id = a_document(wallet)
    share(wallet, document_id, max_views=1)
    row = DocumentShare.objects.get()
    now = timezone.now()

    # Both "requests" counted against the same row, with no read in between.
    first = ShareResolve._count_one_view(row, now=now)
    second = ShareResolve._count_one_view(row, now=now)

    assert first is True
    assert second is False
    row.refresh_from_db()
    assert row.view_count == 1


def test_the_remaining_views_a_stranger_is_told_counts_their_own_open(
    wallet, stranger
):
    document_id = a_document(wallet)
    token = share(wallet, document_id, max_views=2).json()["token"]

    body = resolve(stranger, token).json()

    # They have used one of two, so one is left — not two.
    assert body["share"]["views_left"] == 1


# --- the owner's side -----------------------------------------------------


def test_the_owner_is_told_which_of_their_links_is_which(wallet, stranger):
    """They are entitled to know, which is why the owner's payload names
    the state and the stranger's does not."""
    from datetime import timedelta

    from django.utils import timezone

    from wallet.models import DocumentShare

    document_id = a_document(wallet)
    active = share(wallet, document_id).json()
    revoked = share(wallet, document_id).json()
    wallet.delete(f"{DOCUMENTS}{document_id}/shares/{revoked['id']}/")
    spent = share(wallet, document_id, max_views=1).json()
    resolve(stranger, spent["token"])
    stale = share(wallet, document_id).json()
    DocumentShare.objects.filter(pk=stale["id"]).update(
        expires_at=timezone.now() - timedelta(hours=1)
    )

    by_id = {
        row["id"]: row["state"]
        for row in wallet.get(f"{DOCUMENTS}{document_id}/shares/").json()["results"]
    }

    assert by_id[active["id"]] == "active"
    assert by_id[revoked["id"]] == "revoked"
    assert by_id[spent["id"]] == "exhausted"
    assert by_id[stale["id"]] == "expired"


def test_revoking_twice_is_not_an_error(wallet):
    """The link is dead either way, and a 409 would make a client that lost
    a response afraid to retry the one operation it should never hesitate
    over."""
    document_id = a_document(wallet)
    created = share(wallet, document_id).json()

    first = wallet.delete(f"{DOCUMENTS}{document_id}/shares/{created['id']}/")
    second = wallet.delete(f"{DOCUMENTS}{document_id}/shares/{created['id']}/")

    assert first.status_code == 204
    assert second.status_code == 204


def test_a_share_that_was_never_there_is_a_404(wallet):
    document_id = a_document(wallet)

    assert wallet.delete(
        f"{DOCUMENTS}{document_id}/shares/9999/"
    ).status_code == 404


# --- everything is recorded -----------------------------------------------


def test_creating_revoking_and_opening_are_all_recorded(wallet, stranger):
    document_id = a_document(wallet)
    created = share(wallet, document_id).json()
    resolve(stranger, created["token"])
    wallet.delete(f"{DOCUMENTS}{document_id}/shares/{created['id']}/")

    events = [
        row["event"]
        for row in wallet.get("/api/v1/account/activity/").json()["results"]
    ]

    assert "share_created" in events
    assert "share_resolved" in events
    assert "share_revoked" in events


def test_an_opening_records_where_it_came_from(wallet, stranger):
    """*"Somebody opened your shared document"* is not an answer without
    one — and `audit.trail` already treats this event as address-worthy
    while keeping an address off a sign-in."""
    document_id = a_document(wallet)
    token = share(wallet, document_id).json()["token"]

    resolve(stranger, token)

    rows = wallet.get("/api/v1/account/activity/").json()["results"]
    opened = next(row for row in rows if row["event"] == "share_resolved")
    created = next(row for row in rows if row["event"] == "share_created")

    assert opened["source_address"] is not None
    # And the owner's own actions still carry none.
    assert created["source_address"] is None


def test_an_opening_shows_up_in_the_documents_own_history(wallet, stranger):
    document_id = a_document(wallet)
    token = share(wallet, document_id).json()["token"]

    resolve(stranger, token)

    history = wallet.get(f"{DOCUMENTS}{document_id}/activity/").json()
    assert "share_resolved" in [row["event"] for row in history["results"]]


# --- the throttle ---------------------------------------------------------


def test_the_resolve_endpoint_has_its_own_stricter_ceiling(ledger_path):
    from django.conf import settings as django_settings

    from api.shares import ShareResolve, ShareThrottle

    assert ShareResolve.throttle_classes == [ShareThrottle]
    assert ShareThrottle.scope == "shares"
    rates = django_settings.REST_FRAMEWORK["DEFAULT_THROTTLE_RATES"]
    assert "shares" in rates
    # Stricter than the floor every authenticated endpoint gets.
    assert int(rates["shares"].split("/")[0]) < int(
        rates["account"].split("/")[0]
    )


def test_the_resolve_endpoint_takes_no_credential(ledger_path):
    from api.shares import ShareResolve

    assert ShareResolve.authentication_classes == []

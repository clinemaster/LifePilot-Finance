"""Smart Wallet over HTTP: documents, their files, and what is derived.

These drive the real flow — create a document, ticket a file, PUT the bytes
through the real upload endpoint, confirm, download — because the property
worth holding is that the steps fit together. The seam's own rules are
`test_storage.py`'s and the wallet's own rules are `test_wallet.py`'s; what
is here is what HTTP adds, and what two accounts cannot do to each other is
`test_isolation.py`'s.
"""

from __future__ import annotations

import json
import re
from pathlib import Path

import pytest

from lifepilot_api import quota
from wallet import expiry, kinds, levels, limits

DOCUMENTS = "/api/v1/documents/"
KINDS = "/api/v1/document-kinds/"
ACCOUNT = "/api/v1/account/"

JPEG = b"\xff\xd8\xff\xe0" + b"\x00" * 64
PDF = b"%PDF-1.7\n" + b"\x00" * 64

#: A NIDA number is twenty digits in four groups. Invented, and shaped like
#: a real one so the masking test is about something.
NUMBER = "19920411-12345-00001-23"


@pytest.fixture
def store(tmp_path, ledger_path, settings_override):
    """A local store and a field key, rooted in this test's own directory."""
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
    """An authenticated client against a server that can store and encrypt."""
    return api


def make(client, **overrides):
    body = {"kind": "driving_licence", "title": "Driving licence"}
    body.update(overrides)
    return client.post(DOCUMENTS, body, format="json")


def a_document(client, **overrides) -> int:
    created = make(client, **overrides)
    assert created.status_code == 201, created.json()
    return created.json()["id"]


def upload(client, document_id, body=JPEG, content_type="image/jpeg", **extra):
    """Ticket, PUT the bytes, confirm. The whole flow, as a client does it."""
    from rest_framework.test import APIClient

    ticket = client.post(
        f"{DOCUMENTS}{document_id}/files/",
        {"content_type": content_type, "byte_size": len(body), **extra},
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()
    issued = ticket.json()

    # The upload endpoint takes no credential: the signed token is the
    # capability. A bare client is how a real one behaves against S3.
    sent = APIClient().put(
        issued["upload_url"], data=body, content_type=content_type
    )
    assert sent.status_code == 201, sent.content

    confirmed = client.post(
        f"{DOCUMENTS}{document_id}/files/{issued['id']}/confirm/"
    )
    return issued, confirmed


# --- the kinds ------------------------------------------------------------


def test_the_kinds_are_served_with_their_labels(wallet):
    body = wallet.get(KINDS).json()

    ids = [row["id"] for row in body["results"]]
    assert "nida" in ids
    assert "driving_licence" in ids
    assert all(row["label"] for row in body["results"])


def test_the_kind_labels_are_in_the_language_asked_for(wallet):
    english = wallet.get(KINDS).json()["results"]
    swahili = wallet.get(KINDS, HTTP_ACCEPT_LANGUAGE="sw").json()["results"]

    by_id = {row["id"]: row["label"] for row in english}
    translated = {row["id"]: row["label"] for row in swahili}

    assert by_id["driving_licence"] == "Driving licence"
    assert translated["driving_licence"] == "Leseni ya udereva"


# --- creating -------------------------------------------------------------


def test_a_document_is_created_with_what_it_was_given(wallet):
    created = make(
        wallet,
        kind="nida",
        title="My national ID",
        issuing_authority="NIDA",
        issued_on="2022-04-11",
        expires_on="2032-04-10",
        notes="In the blue folder",
    )

    assert created.status_code == 201
    body = created.json()
    assert body["kind"] == "nida"
    assert body["kind_label"] == "National ID (NIDA)"
    assert body["title"] == "My national ID"
    assert body["issuing_authority"] == "NIDA"
    assert body["issued_on"] == "2022-04-11"
    assert body["expires_on"] == "2032-04-10"
    assert body["notes"] == "In the blue folder"
    assert body["file_count"] == 0
    assert body["byte_size"] == 0


def test_a_document_needs_a_name_it_can_be_recognised_by(wallet):
    refused = make(wallet, title="   ")

    assert refused.status_code == 400
    assert "recognise" in refused.json()["title"][0]


def test_the_title_refusal_is_in_the_readers_language(wallet):
    refused = wallet.post(
        DOCUMENTS, {"title": ""}, format="json", HTTP_ACCEPT_LANGUAGE="sw"
    )

    assert "jina" in refused.json()["title"][0]


def test_a_kind_this_server_does_not_know_is_refused_by_name(wallet):
    refused = make(wallet, kind="fishing_permit")

    assert refused.status_code == 400
    assert "fishing_permit" in refused.json()["kind"][0]


def test_a_document_with_no_kind_is_filed_under_other(wallet):
    """Somebody photographing a letter should not have to classify it before
    the scan is safe."""
    created = wallet.post(DOCUMENTS, {"title": "A letter"}, format="json")

    assert created.json()["kind"] == "other"


def test_a_document_cannot_expire_before_it_was_issued(wallet):
    refused = make(wallet, issued_on="2027-04-10", expires_on="2022-04-11")

    assert refused.status_code == 400
    assert "expires_on" in refused.json()


def test_a_reminder_window_has_a_ceiling(wallet):
    refused = make(wallet, remind_days_before=5000)

    assert refused.status_code == 400
    assert "730" in refused.json()["remind_days_before"][0]


# --- the number -----------------------------------------------------------


def test_a_number_comes_back_masked_and_never_in_full(wallet):
    body = make(wallet, document_number=NUMBER).json()

    assert body["document_number"] == "••••0123"
    assert body["has_number"] is True
    assert body["number_revealed"] is False
    assert NUMBER not in str(body)


def test_a_number_is_never_in_a_list_payload(wallet):
    """*"A number that appears in every list payload is a number in every
    client cache."*"""
    a_document(wallet, document_number=NUMBER)

    listed = wallet.get(DOCUMENTS).json()

    assert listed["results"][0]["document_number"] == "••••0123"
    assert NUMBER not in str(listed)


def test_a_list_cannot_be_made_to_reveal_a_number(wallet):
    """`?reveal=true` is a detail-endpoint parameter. A list that honoured
    it would undo the rule above in one query string."""
    a_document(wallet, document_number=NUMBER)

    listed = wallet.get(f"{DOCUMENTS}?reveal=true").json()

    assert NUMBER not in str(listed)


def test_revealing_a_number_shows_it_and_records_that_it_was_shown(wallet):
    document_id = a_document(wallet, document_number=NUMBER)

    revealed = wallet.get(f"{DOCUMENTS}{document_id}/?reveal=true").json()

    assert revealed["document_number"] == NUMBER
    assert revealed["number_revealed"] is True

    history = wallet.get(f"{DOCUMENTS}{document_id}/activity/").json()
    assert "document_revealed" in [row["event"] for row in history["results"]]


def test_a_document_with_no_number_records_no_reveal(wallet):
    """An entry for a reveal that showed nothing would make the trail say
    something that did not happen."""
    document_id = a_document(wallet)

    shown = wallet.get(f"{DOCUMENTS}{document_id}/?reveal=true").json()

    assert shown["document_number"] == ""
    assert shown["has_number"] is False
    history = wallet.get(f"{DOCUMENTS}{document_id}/activity/").json()
    assert "document_revealed" not in [row["event"] for row in history["results"]]


def test_a_number_can_be_cleared(wallet):
    document_id = a_document(wallet, document_number=NUMBER)

    cleared = wallet.patch(
        f"{DOCUMENTS}{document_id}/", {"document_number": ""}, format="json"
    ).json()

    assert cleared["has_number"] is False
    assert cleared["document_number"] == ""


def test_with_no_key_the_document_is_not_saved_at_all(api, ledger_path, settings_override):
    """Saving it without the number would mean the client thinks it stored
    one, and finds out otherwise the day somebody needs it."""
    with settings_override(LIFEPILOT_FIELD_KEYS=""):
        refused = make(api, document_number=NUMBER)

        assert refused.status_code == 503
        assert "safely" in refused.json()["detail"]
        assert api.get(DOCUMENTS).json()["count"] == 0


def test_without_a_number_a_server_with_no_key_works_normally(
    api, ledger_path, settings_override
):
    """A document with no number is an ordinary document."""
    with settings_override(LIFEPILOT_FIELD_KEYS=""):
        assert make(api).status_code == 201


# --- what the server derives ----------------------------------------------


def test_the_expiry_figures_come_from_the_server(wallet):
    """Rule 1 generalised: a Dart file subtracting two dates to colour a
    badge is the same defect as one adding two `*Cents` values."""
    document_id = a_document(wallet, expires_on="2026-12-20")

    body = wallet.get(f"{DOCUMENTS}{document_id}/?today=2026-11-29").json()

    assert body["days_until_expiry"] == 21
    assert body["expiry_state"] == "expiring_soon"


def test_a_document_that_never_expires_says_so_rather_than_zero(wallet):
    document_id = a_document(wallet)

    body = wallet.get(f"{DOCUMENTS}{document_id}/").json()

    assert body["days_until_expiry"] is None
    assert body["expiry_state"] == "unknown"


def test_an_expired_document_keeps_the_sign_of_its_lateness(wallet):
    document_id = a_document(wallet, expires_on="2026-10-30")

    body = wallet.get(f"{DOCUMENTS}{document_id}/?today=2026-11-29").json()

    assert body["days_until_expiry"] == -30
    assert body["expiry_state"] == "expired"


def test_the_reminder_window_is_the_documents_own(wallet):
    """Thirty days is right for a licence and a year for a passport, and the
    person holding them knows which."""
    soon = a_document(wallet, expires_on="2027-06-01", remind_days_before=365)
    later = a_document(wallet, expires_on="2027-06-01", remind_days_before=30)

    assert (
        wallet.get(f"{DOCUMENTS}{soon}/?today=2026-11-29").json()["expiry_state"]
        == "expiring_soon"
    )
    assert (
        wallet.get(f"{DOCUMENTS}{later}/?today=2026-11-29").json()["expiry_state"]
        == "valid"
    )


# --- listing --------------------------------------------------------------


def test_a_list_tells_nothing_yet_from_nothing_matches(wallet):
    """`count` and `total_count` together, which is what lets a client use
    different words and offer a different way out."""
    a_document(wallet, kind="nida", title="National ID")

    nothing_matches = wallet.get(f"{DOCUMENTS}?kind=passport").json()

    assert nothing_matches["count"] == 0
    assert nothing_matches["total_count"] == 1


def test_a_second_search_word_narrows(wallet):
    a_document(wallet, title="Driving licence 2027")
    a_document(wallet, title="Insurance 2027", kind="insurance")

    assert wallet.get(f"{DOCUMENTS}?search=2027").json()["count"] == 2
    assert wallet.get(f"{DOCUMENTS}?search=2027 driving").json()["count"] == 1


def test_a_search_reaches_the_authority_and_the_notes(wallet):
    a_document(wallet, title="A card", issuing_authority="TRA")
    a_document(wallet, title="Another", notes="in the blue folder")

    assert wallet.get(f"{DOCUMENTS}?search=TRA").json()["count"] == 1
    assert wallet.get(f"{DOCUMENTS}?search=folder").json()["count"] == 1


def test_an_expiry_filter_finds_what_needs_renewing(wallet):
    a_document(wallet, title="Soon", expires_on="2026-12-10")
    a_document(wallet, title="Late", expires_on="2026-10-10")
    a_document(wallet, title="Far", expires_on="2030-01-01")
    a_document(wallet, title="Never")

    found = wallet.get(
        f"{DOCUMENTS}?expiring_within_days=30&today=2026-11-29"
    ).json()

    titles = {row["title"] for row in found["results"]}
    # Already expired is included: it needs renewing more than the rest.
    assert titles == {"Soon", "Late"}


def test_a_kind_filter_the_server_does_not_know_is_a_400(wallet):
    assert wallet.get(f"{DOCUMENTS}?kind=telepathy").status_code == 400


def test_an_unknown_ordering_lists_what_it_will_take(wallet):
    refused = wallet.get(f"{DOCUMENTS}?ordering=sideways")

    assert refused.status_code == 400
    assert "expires_on" in refused.json()["ordering"][0]


def test_documents_can_be_ordered_by_what_expires_soonest(wallet):
    a_document(wallet, title="Later", expires_on="2027-01-01")
    a_document(wallet, title="Sooner", expires_on="2026-12-01")

    listed = wallet.get(f"{DOCUMENTS}?ordering=expires_on").json()

    assert [row["title"] for row in listed["results"]][:2] == ["Sooner", "Later"]


# --- changing and deleting ------------------------------------------------


def test_a_document_can_be_changed_and_stays_changed(wallet):
    document_id = a_document(wallet)

    changed = wallet.patch(
        f"{DOCUMENTS}{document_id}/",
        {"title": "Renewed licence", "expires_on": "2031-04-10"},
        format="json",
    )

    assert changed.status_code == 200
    assert changed.json()["title"] == "Renewed licence"
    assert wallet.get(f"{DOCUMENTS}{document_id}/").json()["expires_on"] == "2031-04-10"


def test_changing_a_document_is_recorded(wallet):
    document_id = a_document(wallet)
    wallet.patch(f"{DOCUMENTS}{document_id}/", {"title": "New"}, format="json")

    history = wallet.get(f"{DOCUMENTS}{document_id}/activity/").json()

    assert "document_updated" in [row["event"] for row in history["results"]]


def test_a_patch_cannot_put_the_dates_the_wrong_way_round(wallet):
    document_id = a_document(wallet, issued_on="2022-04-11", expires_on="2027-04-10")

    refused = wallet.patch(
        f"{DOCUMENTS}{document_id}/", {"expires_on": "2020-01-01"}, format="json"
    )

    assert refused.status_code == 400


def test_a_deleted_document_is_hidden_rather_than_destroyed(wallet):
    """*"Someone who deletes their passport scan by mistake has a worse day
    than someone who cannot find it."*"""
    document_id = a_document(wallet)

    assert wallet.delete(f"{DOCUMENTS}{document_id}/").status_code == 204

    assert wallet.get(DOCUMENTS).json()["count"] == 0
    recovered = wallet.get(f"{DOCUMENTS}?include_deleted=true").json()
    assert recovered["count"] == 1
    assert recovered["results"][0]["deleted_at"] is not None


def test_a_deleted_document_is_still_readable_by_id(wallet):
    """So a recovery screen can show what it is about to bring back."""
    document_id = a_document(wallet)
    wallet.delete(f"{DOCUMENTS}{document_id}/")

    assert wallet.get(f"{DOCUMENTS}{document_id}/").status_code == 200


def test_deleting_is_recorded(wallet):
    document_id = a_document(wallet)
    wallet.delete(f"{DOCUMENTS}{document_id}/")

    history = wallet.get(f"{DOCUMENTS}{document_id}/activity/").json()

    assert "document_deleted" in [row["event"] for row in history["results"]]


def test_a_document_that_was_never_there_is_a_404(wallet):
    assert wallet.get(f"{DOCUMENTS}9999/").status_code == 404
    assert wallet.patch(f"{DOCUMENTS}9999/", {}, format="json").status_code == 404
    assert wallet.delete(f"{DOCUMENTS}9999/").status_code == 404


# --- files ----------------------------------------------------------------


def test_a_file_round_trips_through_the_real_upload_endpoint(wallet):
    document_id = a_document(wallet)

    issued, confirmed = upload(wallet, document_id)

    assert confirmed.status_code == 200
    body = confirmed.json()
    assert body["upload_state"] == "stored"
    assert body["byte_size"] == len(JPEG)
    assert len(body["checksum_sha256"]) == 64
    # Nothing has read it: confirming an upload does not start OCR.
    assert body["ocr_state"] == "none"

    link = wallet.get(f"{DOCUMENTS}{document_id}/files/{issued['id']}/download/")
    assert link.status_code == 200
    assert link.json()["url"].startswith("/api/v1/files/")


def test_a_ticket_says_where_to_put_the_bytes(wallet):
    document_id = a_document(wallet)

    ticket = wallet.post(
        f"{DOCUMENTS}{document_id}/files/",
        {"content_type": "image/jpeg", "byte_size": 68},
        format="json",
    ).json()

    assert ticket["upload_url"].startswith("/api/v1/files/upload/")
    assert ticket["method"] == "PUT"
    assert ticket["max_bytes"] > 0
    assert ticket["upload_state"] == "ticketed"


def test_the_document_counts_only_files_that_are_really_there(wallet):
    """A ticket is a promise, not a file."""
    document_id = a_document(wallet)
    wallet.post(
        f"{DOCUMENTS}{document_id}/files/",
        {"content_type": "image/jpeg", "byte_size": 68},
        format="json",
    )

    assert wallet.get(f"{DOCUMENTS}{document_id}/").json()["file_count"] == 0

    upload(wallet, document_id)

    body = wallet.get(f"{DOCUMENTS}{document_id}/").json()
    assert body["file_count"] == 1
    assert body["byte_size"] == len(JPEG)


def test_the_figures_on_a_file_are_the_stores_and_not_the_clients(wallet):
    """The ticket's size came from the client, so confirm measures what
    actually landed — a client could otherwise declare one byte and upload
    nine, and be charged for one."""
    document_id = a_document(wallet)

    _, confirmed = upload(wallet, document_id, body=PDF, content_type="application/pdf")

    assert confirmed.json()["byte_size"] == len(PDF)


def test_a_file_that_did_not_arrive_whole_is_refused(wallet):
    document_id = a_document(wallet)
    from rest_framework.test import APIClient

    ticket = wallet.post(
        f"{DOCUMENTS}{document_id}/files/",
        {
            "content_type": "image/jpeg",
            "byte_size": len(JPEG),
            "checksum_sha256": "0" * 64,
        },
        format="json",
    ).json()
    APIClient().put(ticket["upload_url"], data=JPEG, content_type="image/jpeg")

    refused = wallet.post(
        f"{DOCUMENTS}{document_id}/files/{ticket['id']}/confirm/"
    )

    assert refused.status_code == 400
    assert "whole" in refused.json()["checksum_sha256"][0]


def test_confirming_before_the_bytes_arrive_is_a_409(wallet):
    document_id = a_document(wallet)

    ticket = wallet.post(
        f"{DOCUMENTS}{document_id}/files/",
        {"content_type": "image/jpeg", "byte_size": 68},
        format="json",
    ).json()

    refused = wallet.post(
        f"{DOCUMENTS}{document_id}/files/{ticket['id']}/confirm/"
    )

    assert refused.status_code == 409
    assert "not been uploaded" in refused.json()["detail"]


def test_confirming_twice_is_not_an_error(wallet):
    """The ordinary consequence of a client retrying."""
    document_id = a_document(wallet)
    issued, first = upload(wallet, document_id)

    again = wallet.post(f"{DOCUMENTS}{document_id}/files/{issued['id']}/confirm/")

    assert again.status_code == 200
    assert again.json()["byte_size"] == first.json()["byte_size"]


def test_a_type_the_store_will_not_take_is_refused_at_ticket_time(wallet):
    """Before a client spends a minute of somebody's mobile data."""
    document_id = a_document(wallet)

    refused = wallet.post(
        f"{DOCUMENTS}{document_id}/files/",
        {"content_type": "application/x-dosexec", "byte_size": 68},
        format="json",
    )

    assert refused.status_code == 400
    assert "cannot be stored" in refused.json()["detail"]


def test_a_document_may_not_become_an_album(wallet):
    document_id = a_document(wallet)
    from wallet.limits import MAX_FILES_PER_DOCUMENT

    for _ in range(MAX_FILES_PER_DOCUMENT):
        assert wallet.post(
            f"{DOCUMENTS}{document_id}/files/",
            {"content_type": "image/jpeg", "byte_size": 68},
            format="json",
        ).status_code == 201

    refused = wallet.post(
        f"{DOCUMENTS}{document_id}/files/",
        {"content_type": "image/jpeg", "byte_size": 68},
        format="json",
    )

    assert refused.status_code == 400
    assert str(MAX_FILES_PER_DOCUMENT) in refused.json()["content_type"][0]


def test_an_upload_past_the_account_quota_is_refused_with_what_is_left(
    wallet, settings_override
):
    document_id = a_document(wallet)

    with settings_override(LIFEPILOT_STORAGE_QUOTA_BYTES=100):
        refused = wallet.post(
            f"{DOCUMENTS}{document_id}/files/",
            {"content_type": "image/jpeg", "byte_size": 5_000_000},
            format="json",
        )

    assert refused.status_code == 400
    assert "space" in refused.json()["byte_size"][0]


def test_the_quota_counts_what_is_stored(wallet):
    document_id = a_document(wallet)
    upload(wallet, document_id)

    storage = wallet.get(ACCOUNT).json()["storage"]

    assert storage["used_bytes"] == len(JPEG)
    assert storage["file_count"] == 1
    assert storage["document_count"] == 1
    assert storage["remaining_bytes"] == storage["quota_bytes"] - len(JPEG)


def test_a_deleted_document_stops_counting_against_the_quota(wallet):
    """Otherwise deleting a document would fail to free anything, which is
    the sort of thing that makes a quota feel arbitrary."""
    document_id = a_document(wallet)
    upload(wallet, document_id)
    wallet.delete(f"{DOCUMENTS}{document_id}/")

    assert wallet.get(ACCOUNT).json()["storage"]["used_bytes"] == 0


def test_downloading_is_recorded(wallet):
    """The number and the image are different things to lose, and an owner
    asking "what has been taken out of my wallet" means both."""
    document_id = a_document(wallet)
    issued, _ = upload(wallet, document_id)

    wallet.get(f"{DOCUMENTS}{document_id}/files/{issued['id']}/download/")

    history = wallet.get(f"{DOCUMENTS}{document_id}/activity/").json()
    assert "document_downloaded" in [row["event"] for row in history["results"]]


def test_a_link_is_not_offered_for_a_file_that_is_not_there(wallet):
    document_id = a_document(wallet)
    ticket = wallet.post(
        f"{DOCUMENTS}{document_id}/files/",
        {"content_type": "image/jpeg", "byte_size": 68},
        format="json",
    ).json()

    refused = wallet.get(
        f"{DOCUMENTS}{document_id}/files/{ticket['id']}/download/"
    )

    assert refused.status_code == 409


def test_deleting_a_file_takes_the_bytes_with_it(wallet):
    """A row deleted while its file stays is storage somebody is charged for
    and cannot see."""
    document_id = a_document(wallet)
    issued, _ = upload(wallet, document_id)

    from rest_framework.test import APIClient

    link = wallet.get(
        f"{DOCUMENTS}{document_id}/files/{issued['id']}/download/"
    ).json()["url"]
    fetched = APIClient().get(link)
    assert fetched.status_code == 200
    # Read it and let go, which is what a real client's connection does.
    # A `FileResponse` left open holds the file, and on Windows the store
    # then cannot unlink it — see
    # `test_a_delete_during_a_download_does_not_become_a_500`.
    b"".join(fetched.streaming_content)
    fetched.close()

    assert wallet.delete(
        f"{DOCUMENTS}{document_id}/files/{issued['id']}/"
    ).status_code == 204

    assert wallet.get(f"{DOCUMENTS}{document_id}/files/").json()["count"] == 0
    assert APIClient().get(link).status_code == 404
    assert wallet.get(ACCOUNT).json()["storage"]["used_bytes"] == 0


def test_a_delete_during_a_download_does_not_become_a_500(wallet):
    """Found by a test on Windows, and worth keeping on every platform.

    A `FileResponse` holds the file open until it has been streamed, and a
    filesystem that will not unlink an open file turns the owner's delete
    into a 500 — which tells them nothing happened, while leaving a row
    they believe is gone.

    The remedy is not to delete the row anyway: that would leave bytes
    nothing points at, which is storage they are charged for and cannot
    see. The row is marked `orphaned` instead, so it leaves the document
    and the sweep reconciles the bytes.
    """
    document_id = a_document(wallet)
    issued, _ = upload(wallet, document_id)

    from rest_framework.test import APIClient

    link = wallet.get(
        f"{DOCUMENTS}{document_id}/files/{issued['id']}/download/"
    ).json()["url"]
    holding = APIClient().get(link)  # deliberately not consumed or closed

    removed = wallet.delete(f"{DOCUMENTS}{document_id}/files/{issued['id']}/")

    assert removed.status_code == 204
    # Gone from the owner's view either way, and not counted against them.
    assert wallet.get(f"{DOCUMENTS}{document_id}/files/").json()["count"] == 0
    assert wallet.get(f"{DOCUMENTS}{document_id}/").json()["file_count"] == 0
    assert wallet.get(ACCOUNT).json()["storage"]["used_bytes"] == 0

    holding.close()


def test_a_file_that_was_never_there_is_a_404(wallet):
    document_id = a_document(wallet)

    assert wallet.post(
        f"{DOCUMENTS}{document_id}/files/9999/confirm/"
    ).status_code == 404
    assert wallet.get(
        f"{DOCUMENTS}{document_id}/files/9999/download/"
    ).status_code == 404
    assert wallet.delete(
        f"{DOCUMENTS}{document_id}/files/9999/"
    ).status_code == 404


# --- the document's own history -------------------------------------------


def test_a_documents_history_starts_with_its_creation(wallet):
    document_id = a_document(wallet)

    history = wallet.get(f"{DOCUMENTS}{document_id}/activity/").json()

    assert [row["event"] for row in history["results"]] == ["document_created"]
    assert history["results"][0]["label"] == "Document created"


def test_a_history_holds_no_content(wallet):
    """There is deliberately no free-text column to leak — see
    `audit/models.py` for why that absence is the design."""
    document_id = a_document(wallet, title="My passport", document_number=NUMBER)
    wallet.get(f"{DOCUMENTS}{document_id}/?reveal=true")

    history = wallet.get(f"{DOCUMENTS}{document_id}/activity/").json()

    assert "My passport" not in str(history)
    assert NUMBER not in str(history)
    assert set(history["results"][0]) == {"event", "label", "source_address", "at"}


def test_one_documents_history_is_not_anothers(wallet):
    first = a_document(wallet, title="First")
    second = a_document(wallet, title="Second")
    wallet.patch(f"{DOCUMENTS}{first}/", {"title": "Changed"}, format="json")

    history = wallet.get(f"{DOCUMENTS}{second}/activity/").json()

    assert [row["event"] for row in history["results"]] == ["document_created"]


# --- the Flutter half, kept in step ---------------------------------------
#
# `test_api_categories.py` already reads Dart to hold the category labels in
# step with the engine. The same arrangement is needed here and for a sharper
# reason: `mock_wallet_repository.dart` *plays this server* when the app is
# built without a backend, so every wallet screen is designed and reviewed
# against its figures. A threshold that drifts there is a screen reviewed
# against behaviour that does not ship — and three of them had drifted by the
# time this test was first written.

DART_MOCK = (
    Path(__file__).resolve().parent.parent
    / "mobile/lib/features/wallet/data/mock_wallet_repository.dart"
)
DART_KINDS = (
    Path(__file__).resolve().parent.parent
    / "mobile/lib/features/wallet/domain/document_kind_labels.dart"
)
DART_LEVELS = (
    Path(__file__).resolve().parent.parent
    / "mobile/lib/features/wallet/domain/education_levels.dart"
)
DART_EXPIRY = (
    Path(__file__).resolve().parent.parent
    / "mobile/lib/features/wallet/domain/expiry.dart"
)
WALLET_ARB_EN = (
    Path(__file__).resolve().parent.parent / "mobile/lib/l10n/app_en.arb"
)
WALLET_ARB_SW = (
    Path(__file__).resolve().parent.parent / "mobile/lib/l10n/app_sw.arb"
)


def _dart_int(source: str, name: str) -> int:
    """The value of a `static const int <name> = <arithmetic>;`."""
    match = re.search(
        rf"static const int {name} = ([0-9 */+]+);", source
    )
    assert match, f"{name} is no longer declared in the Dart"
    return int(eval(match.group(1), {"__builtins__": {}}))  # noqa: S307


def _arb_key(path, key: str) -> str:
    return json.loads(path.read_text(encoding="utf-8"))[key]


def _camel(identifier: str) -> str:
    head, *rest = identifier.split("_")
    return head + "".join(part.capitalize() for part in rest)


class TestTheAppAgreesWithTheServer:
    def test_the_mock_holds_the_same_reminder_window(self):
        source = DART_MOCK.read_text(encoding="utf-8")

        assert _dart_int(source, "defaultRemindDays") == expiry.DEFAULT_REMIND_DAYS
        assert _dart_int(source, "maxRemindDays") == expiry.MAX_REMIND_DAYS

    def test_the_mock_holds_the_same_quota(self):
        source = DART_MOCK.read_text(encoding="utf-8")

        assert _dart_int(source, "quotaBytes") == quota.DEFAULT_QUOTA_BYTES
        assert (
            _dart_int(source, "maxFilesPerDocument")
            == limits.MAX_FILES_PER_DOCUMENT
        )

    def test_the_mock_asks_about_the_same_two_faced_kinds(self):
        """Release 2 Phase R.

        A list that drifted here is invisible twice over. A kind the Dart
        has and the server does not means *Front / Back* is offered for a
        certificate in the build every wallet screen is reviewed in; a kind
        the server has and the Dart does not means a card whose back nobody
        is ever asked for. Neither raises anything anywhere.

        The Python side already has a gate of its own — every name in
        `TWO_SIDED` is a real kind — which earned its place by catching five
        invented ones. This is the other half: the two lists are the same
        list.
        """
        from wallet import sides

        source = DART_MOCK.read_text(encoding="utf-8")
        block = re.search(
            r"static const Set<String> twoSidedKinds = \{(.*?)\};",
            source,
            re.S,
        )
        assert block, "twoSidedKinds is no longer declared in the Dart"

        dart = set(re.findall(r"'([\w-]+)'", block.group(1)))

        assert dart == set(sides.TWO_SIDED), sorted(
            dart.symmetric_difference(sides.TWO_SIDED)
        )

    def test_and_the_app_spells_the_two_faces_the_way_the_server_does(self):
        """`ScanSide.wire` is what travels; a third spelling is a scan the
        server files as *nobody said* while the app believes it is a front.
        The edge refuses an unknown side, so this would be a 400 on the one
        screen somebody is trying to photograph their ID from."""
        from wallet import sides

        source = (
            Path(__file__).resolve().parent.parent
            / "mobile/lib/features/wallet/domain/document_file.dart"
        ).read_text(encoding="utf-8")

        block = re.search(r"enum ScanSide \{(.*?)\n\}", source, re.S)
        assert block, "ScanSide is no longer declared in the Dart"

        dart = re.findall(r"\n  \w+\('([^']*)'\)", block.group(1))

        assert set(dart) == set(sides.VALUES), (
            f"the app's wire values are {sorted(dart)}, the server's "
            f"{sorted(sides.VALUES)}"
        )

    def test_the_mock_accepts_exactly_what_the_store_accepts(self):
        """Including the ceilings, which differ by type: a scanned PDF is
        legitimately larger than a photograph."""
        from lifepilot_api import storage

        source = DART_MOCK.read_text(encoding="utf-8")
        block = re.search(
            r"static const Map<String, int> maxFileBytes = \{(.*?)\};",
            source,
            re.S,
        )
        assert block, "maxFileBytes is no longer declared in the Dart"

        dart = {
            match.group(1): int(eval(match.group(2), {"__builtins__": {}}))  # noqa: S307
            for match in re.finditer(
                r"'([\w/.+-]+)': ([0-9 */+]+),", block.group(1)
            )
        }

        documents = {
            kind: limit
            for kind, limit in storage.MAX_BYTES.items()
            if not kind.startswith("audio/")
        }
        assert dart == documents

    def test_the_app_knows_every_kind_this_server_serves(self):
        source = DART_KINDS.read_text(encoding="utf-8")
        listed = re.search(
            r"static const List<String> ids = \[(.*?)\];", source, re.S
        )
        assert listed

        dart = re.findall(r"'([\w_]+)'", listed.group(1))
        assert dart == [kind.id for kind in kinds.ALL]

    @pytest.mark.parametrize("language", ["en", "sw"])
    def test_every_kind_is_worded_the_same_in_both_halves(self, language):
        """The app holds these so a mock build has a picker at all, and so a
        Kiswahili reader is not shown an English one. Two copies of a word
        is one copy too many unless something keeps them equal."""
        arb = WALLET_ARB_EN if language == "en" else WALLET_ARB_SW

        for kind in kinds.ALL:
            key = f"walletKind{_camel(kind.id)[0].upper()}{_camel(kind.id)[1:]}"
            assert _arb_key(arb, key) == kind.label(language), key

    def test_the_app_knows_every_level_this_server_serves(self):
        """The same gate as the kinds', for the same reason.

        There is no `GET /education-levels/`: the app's list **is** the
        picker, and the document payload carries a label so a level a
        newer server knows still reads as words. So nothing but this test
        keeps the two sides from drifting — ids and order both, because
        both lists are picker order and `levels.ALL` is ordered by
        progression rather than alphabetically.
        """
        source = DART_LEVELS.read_text(encoding="utf-8")
        listed = re.search(
            r"static const List<String> ids = \[(.*?)\];", source, re.S
        )
        assert listed

        dart = re.findall(r"'([\w_]+)'", listed.group(1))
        assert dart == [level.id for level in levels.ALL]

    @pytest.mark.parametrize("language", ["en", "sw"])
    def test_every_level_is_worded_the_same_in_both_halves(self, language):
        arb = WALLET_ARB_EN if language == "en" else WALLET_ARB_SW

        for level in levels.ALL:
            key = f"walletLevel{level.id[0].upper()}{level.id[1:]}"
            assert _arb_key(arb, key) == level.label(language), key

    def test_the_apps_expiry_states_are_the_servers(self):
        source = DART_EXPIRY.read_text(encoding="utf-8")

        parsed = set(re.findall(r"'([a-z_]+)' => ExpiryState\.", source))
        # `unknown` is the fallback rather than a parsed word, which is why
        # it is the one state the Dart does not spell in its switch.
        assert parsed | {expiry.UNKNOWN} == set(expiry.STATES)


class TestTheMockRecordsWhatTheServerRecords:
    """The wallet's mock may only write events the server can write.

    Phase 2 Stage 31, and the same family as Stage 28's *the mock inbox
    only plays notices this server can write*. Until this stage the
    wallet's mock recorded `number_revealed` where the server writes
    `document_revealed`, and a `file_stored` entry for storing a scan,
    which the server audits nowhere.

    Neither was visible while the screen showed the label beside the
    event. The moment the app started writing the words from the event
    (`EventLabels`), the first became an English row on a Kiswahili
    screen and the second a row no real account can have.
    """

    MOCK = (
        Path(__file__).resolve().parent.parent
        / "mobile/lib/features/wallet/data/mock_wallet_repository.dart"
    )

    def recorded(self) -> dict[str, str]:
        source = self.MOCK.read_text(encoding="utf-8")
        return dict(
            re.findall(r"_record\(held, '([a-z_]+)', '([^']+)'\)", source)
        )

    def test_every_event_the_mock_writes_is_one_the_server_has(self):
        from audit.models import Event

        written = self.recorded()
        assert written, "the mock no longer records anything"

        unknown = sorted(set(written) - set(Event.values))
        assert unknown == [], (
            "the mock writes an audit event the server does not have, so a "
            "screen is reviewed against a history no account can hold — "
            f"{unknown}"
        )

    def test_and_spells_its_label_the_way_the_server_does(self):
        """The label is the fallback, and a fallback has to be the truth.

        `EventLabels` prefers the app's own sentence, so these labels are
        only ever shown for an event a newer server records — but a mock
        that invents them teaches the next person a sentence the server
        never sends.
        """
        from audit.models import Event

        official = {member.value: str(member.label) for member in Event}

        wrong = sorted(
            f"{event}: mock says {label!r}, server says {official[event]!r}"
            for event, label in self.recorded().items()
            if event in official and label != official[event]
        )
        assert wrong == [], wrong


# --- the level of education (Phase 2 close-out) --------------------------
#
# A field rather than seven more kinds, which was the first attempt: a level
# is a property of a document, not a kind of one, and sixteen entries in a
# picker is what the kinds version cost. `backend/wallet/levels.py` has the
# argument.


def test_a_certificate_can_say_which_level_it_is(wallet):
    made = wallet.post(
        DOCUMENTS,
        {
            "kind": "academic_certificate",
            "title": "BSc Computer Science",
            "education_level": "bachelor",
        },
        format="json",
    )
    assert made.status_code == 201, made.json()

    body = made.json()
    assert body["education_level"] == "bachelor"
    # Both travel, like `kind` and `kind_label`.
    assert body["education_level_label"] == "Bachelor degree"


def test_the_level_is_worded_in_the_language_asked_for(wallet):
    made = wallet.post(
        DOCUMENTS,
        {"title": "Stashahada", "education_level": "diploma"},
        format="json",
    )
    assert made.status_code == 201

    swahili = wallet.get(
        f"{DOCUMENTS}{made.json()['id']}/", HTTP_ACCEPT_LANGUAGE="sw"
    ).json()
    assert swahili["education_level_label"] == "Stashahada"


def test_a_document_with_no_level_is_the_ordinary_case(wallet):
    """Which is almost every document in a wallet.

    Blank is not a refusal: *they did not say* and *they said something
    this server does not know* are different answers.
    """
    made = wallet.post(DOCUMENTS, {"title": "Passport"}, format="json")
    assert made.status_code == 201
    assert made.json()["education_level"] == ""
    assert made.json()["education_level_label"] == ""


def test_a_level_this_server_does_not_know_is_refused_by_name(wallet):
    refused = wallet.post(
        DOCUMENTS,
        {"title": "Certificate", "education_level": "postdoc"},
        format="json",
    )

    assert refused.status_code == 400
    # Keyed by the field, like the kind's refusal above: a form shows it
    # under the input that was wrong rather than at the top of the page.
    assert "postdoc" in refused.json()["education_level"][0]


def test_the_refusal_is_in_both_languages(wallet):
    from lifepilot import refusals

    for tongue in ("en", "sw"):
        said = refusals.written(
            "wallet.document.level.unknown", tongue, level="postdoc"
        )
        assert said and "postdoc" in said

    assert refusals.written(
        "wallet.document.level.unknown", "en", level="x"
    ) != refusals.written("wallet.document.level.unknown", "sw", level="x")


def test_a_level_can_be_changed_and_cleared(wallet):
    """Clearing is the only way back from one chosen by mistake."""
    made = wallet.post(
        DOCUMENTS,
        {"title": "Certificate", "education_level": "masters"},
        format="json",
    )
    document_id = made.json()["id"]

    changed = wallet.patch(
        f"{DOCUMENTS}{document_id}/",
        {"education_level": "doctorate"},
        format="json",
    )
    assert changed.json()["education_level"] == "doctorate"

    cleared = wallet.patch(
        f"{DOCUMENTS}{document_id}/", {"education_level": ""}, format="json"
    )
    assert cleared.status_code == 200
    assert cleared.json()["education_level"] == ""


def test_a_level_is_not_policed_against_the_kind(wallet):
    """`issuing_authority`'s arrangement, and for the same reason.

    A level is as plausible on a professional certificate as on an
    academic one, and a server that refused one would be guessing at the
    owner's filing. The app offers the field on every kind for the same
    reason, so a refusal here would be a rule only one half knew.
    """
    made = wallet.post(
        DOCUMENTS,
        {
            "kind": "professional_certificate",
            "title": "CPA",
            "education_level": "bachelor",
        },
        format="json",
    )

    assert made.status_code == 201
    assert made.json()["education_level"] == "bachelor"


# --- Release 2 Phase R: which face of a document a scan is ---------------


class TestTheSideOfAScan:
    """`side` on a ticket, on the payload, and on the document.

    What is being protected is the one thing a wrong answer here costs:
    showing somebody the back of their ID labelled as the front. Blank
    means **nobody said**, and nothing in this phase ever guesses.
    """

    def test_a_scan_with_no_side_says_so_rather_than_guessing(self, wallet):
        document_id = a_document(wallet, kind="nida")

        ticket = wallet.post(
            f"{DOCUMENTS}{document_id}/files/",
            {"content_type": "image/jpeg", "byte_size": len(JPEG)},
            format="json",
        )

        assert ticket.status_code == 201, ticket.json()
        assert ticket.json()["side"] == ""

    def test_and_one_that_says_front_keeps_it(self, wallet):
        document_id = a_document(wallet, kind="nida")

        ticket = wallet.post(
            f"{DOCUMENTS}{document_id}/files/",
            {
                "content_type": "image/jpeg",
                "byte_size": len(JPEG),
                "side": "front",
            },
            format="json",
        )

        assert ticket.status_code == 201, ticket.json()
        assert ticket.json()["side"] == "front"

    def test_a_side_that_does_not_exist_is_refused_rather_than_filed_as_blank(
        self, wallet
    ):
        """`sides.normalised` would have silently filed `rear` as *nobody
        said*, leaving somebody's ID with an unlabelled back and nothing
        anywhere saying why. The edge refuses so a client learns."""
        document_id = a_document(wallet, kind="nida")

        answer = wallet.post(
            f"{DOCUMENTS}{document_id}/files/",
            {
                "content_type": "image/jpeg",
                "byte_size": len(JPEG),
                "side": "rear",
            },
            format="json",
        )

        assert answer.status_code == 400
        assert "rear" in answer.json()["side"][0]

    def test_and_it_is_refused_in_the_readers_language(self, wallet):
        document_id = a_document(wallet, kind="nida")

        answer = wallet.post(
            f"{DOCUMENTS}{document_id}/files/",
            {
                "content_type": "image/jpeg",
                "byte_size": len(JPEG),
                "side": "rear",
            },
            format="json",
            HTTP_ACCEPT_LANGUAGE="sw",
        )

        assert answer.status_code == 400
        assert "upande" in answer.json()["side"][0]


class TestWhichSideIsMissing:
    """The sentence a detail screen needs: *the back is not there yet*."""

    def test_an_id_with_nothing_uploaded_is_missing_both(self, wallet):
        document_id = a_document(wallet, kind="nida")

        body = wallet.get(f"{DOCUMENTS}{document_id}/").json()

        assert body["asks_for_sides"] is True
        assert body["missing_sides"] == ["front", "back"]

    def test_uploading_the_front_leaves_the_back(self, wallet, store):
        document_id = a_document(wallet, kind="nida")
        _stored_scan(wallet, document_id, side="front")

        body = wallet.get(f"{DOCUMENTS}{document_id}/").json()

        assert body["missing_sides"] == ["back"]

    def test_and_uploading_both_leaves_nothing(self, wallet, store):
        document_id = a_document(wallet, kind="nida")
        _stored_scan(wallet, document_id, side="front")
        _stored_scan(wallet, document_id, side="back")

        body = wallet.get(f"{DOCUMENTS}{document_id}/").json()

        assert body["missing_sides"] == []

    def test_a_certificate_is_never_asked_about(self, wallet, store):
        """*Front or back?* has no right answer about a document with
        pages, so a client is told not to ask — and `missing_sides` is
        empty rather than naming two faces nobody wants."""
        document_id = a_document(wallet, kind="academic_certificate")
        _stored_scan(wallet, document_id)

        body = wallet.get(f"{DOCUMENTS}{document_id}/").json()

        assert body["asks_for_sides"] is False
        assert body["missing_sides"] == []

    def test_unlabelled_scans_do_not_count_as_a_face(self, wallet, store):
        """Three photographs nobody labelled are still not a front and a
        back, which is the truth about them — and about every scan
        uploaded before this column existed."""
        document_id = a_document(wallet, kind="nida")
        _stored_scan(wallet, document_id)
        _stored_scan(wallet, document_id)

        body = wallet.get(f"{DOCUMENTS}{document_id}/").json()

        assert body["missing_sides"] == ["front", "back"]

    def test_the_list_carries_it_too(self, wallet, store):
        """Computed in `_counts`, which both the list and the detail
        screen read — one pass, not a query per row."""
        document_id = a_document(wallet, kind="nida")
        _stored_scan(wallet, document_id, side="front")

        listed = wallet.get(DOCUMENTS).json()["results"]
        row = next(one for one in listed if one["id"] == document_id)

        assert row["missing_sides"] == ["back"]


def _stored_scan(client, document_id: int, *, side: str = "") -> int:
    """One scan, uploaded and confirmed. Returns its id."""
    from rest_framework.test import APIClient

    body = {"content_type": "image/jpeg", "byte_size": len(JPEG)}
    if side:
        body["side"] = side

    ticket = client.post(
        f"{DOCUMENTS}{document_id}/files/", body, format="json"
    )
    assert ticket.status_code == 201, ticket.json()
    file_id = ticket.json()["id"]

    sent = APIClient().put(
        ticket.json()["upload_url"], data=JPEG, content_type="image/jpeg"
    )
    assert sent.status_code == 201, sent.content

    confirmed = client.post(
        f"{DOCUMENTS}{document_id}/files/{file_id}/confirm/"
    )
    assert confirmed.status_code == 200, confirmed.json()
    return file_id

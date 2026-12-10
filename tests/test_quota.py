"""The account's storage allowance: the arithmetic, the sum, and the refusal.

Phase 2 Stage 14. The arithmetic half was in `tests/test_wallet.py` for
twelve stages and moved here with the module it tests; the rest is new, and
it is new because of a defect worth describing in full.

## The defect (R51)

`used_by` summed `DocumentFile` and nothing else. Module C stores audio —
up to 150 MB a recording, up to a thousand recordings — and none of it
counted. So an account with a hundred-megabyte allowance could hold a
hundred and fifty gigabytes of meetings, and `GET /account/` would report
*2 MB of 100 MB* while it did.

Two things were wrong rather than one, and the second is worse: the limit
was unenforced, **and the meter was lying**. A client cannot tell those
apart, and a user who reads *98 MB free* and then cannot record is being
told two contradictory true things.

## What these tests hold

**The sum spans every feature that stores bytes.** Walked rather than
listed: `test_every_model_that_stores_bytes_is_accounted_for` reflects over
the project's models, finds the ones carrying both a `storage_key` and a
`byte_size`, and fails if one is neither charged for nor named as exempt.
A fourth byte-storing model added in a later stage has to be classified.

**The refusal is one rule.** A recording that will not fit is refused with
`storage.quota.exceeded`, the same code a scan is, because it is the same
allowance. The namespace moved out of `wallet.` for exactly that reason.

**Freeing space frees space.** Deleting a recording has to reduce what is
used, for the same reason deleting a document does — a quota that only ever
goes up is one nobody can get back under.
"""

from __future__ import annotations

import pytest

ACCOUNT = "/api/v1/account/"
DOCUMENTS = "/api/v1/documents/"
RECORDINGS = "/api/v1/recordings/"
JPEG = b"\xff\xd8\xff\xe0" + b"0" * 64 + b"\xff\xd9"

#: A real ISO-BMFF header, so the store's content check passes.
M4A = (
    b"\x00\x00\x00\x20ftypM4A \x00\x00\x02\x00isomiso2"
    + b"\x00" * 64
)


# --- the arithmetic, which needs nothing ----------------------------------


@pytest.fixture
def quota():
    from lifepilot_api import quota as module

    return module


@pytest.mark.parametrize(
    "used, limit, expected",
    [(0, 100, 100), (40, 100, 60), (100, 100, 0), (140, 100, 0)],
)
def test_what_is_left_is_never_negative(quota, used, limit, expected):
    """A negative remainder is not a thing a client can draw. Going over is
    visible as `used > limit` instead."""
    assert quota.remaining(used, limit) == expected


@pytest.mark.parametrize(
    "used, incoming, limit, fits",
    [
        (0, 10, 100, True),
        (90, 10, 100, True),
        (90, 11, 100, False),
        (100, 1, 100, False),
        # A zero-byte upload is refused by the store, not by the quota.
        (100, 0, 100, True),
    ],
)
def test_whether_one_more_file_fits(quota, used, incoming, limit, fits):
    assert quota.fits(used, incoming, limit) is fits


def test_a_meter_never_goes_past_its_end(quota):
    assert quota.portion(140, 100) == 1.0
    assert quota.portion(25, 100) == 0.25
    # A quota of zero is full, not a division by zero.
    assert quota.portion(0, 0) == 1.0


def test_the_payload_carries_the_numbers_as_well_as_the_fraction(quota):
    """So a client that wants to say "40 MB of 100 MB" can, and one that
    only wants a bar does not have to compute anything."""
    payload = quota.payload(
        used=40, limit=100, document_count=3, file_count=5, recording_count=2
    )

    assert payload == {
        "used_bytes": 40,
        "quota_bytes": 100,
        "remaining_bytes": 60,
        "portion_used": 0.4,
        "document_count": 3,
        "file_count": 5,
        "recording_count": 2,
    }


# --- the sum, across features ---------------------------------------------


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
def account(api, store):
    return api


def a_stored_document(client) -> int:
    """A document with real bytes behind it. Returns its id."""
    from rest_framework.test import APIClient

    created = client.post(
        DOCUMENTS, {"kind": "nida", "title": "My ID"}, format="json"
    )
    assert created.status_code == 201, created.json()
    document_id = created.json()["id"]

    ticket = client.post(
        f"{DOCUMENTS}{document_id}/files/",
        {"content_type": "image/jpeg", "byte_size": len(JPEG)},
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()
    issued = ticket.json()

    sent = APIClient().put(
        issued["upload_url"], data=JPEG, content_type="image/jpeg"
    )
    assert sent.status_code == 201, sent.content

    confirmed = client.post(
        f"{DOCUMENTS}{document_id}/files/{issued['id']}/confirm/"
    )
    assert confirmed.status_code == 200, confirmed.json()
    return document_id


def a_stored_recording(client, *, body: bytes = M4A) -> int:
    """A recording with audio behind it. Returns its id."""
    from rest_framework.test import APIClient

    created = client.post(
        RECORDINGS,
        {
            "consent_acknowledged": True,
            "duration_ms": 60_000,
            "language_hint": "mixed",
        },
        format="json",
    )
    assert created.status_code == 201, created.json()
    recording_id = created.json()["id"]

    ticket = client.post(
        f"{RECORDINGS}{recording_id}/audio/",
        {
            "content_type": "audio/mp4",
            "byte_size": len(body),
            "duration_ms": 60_000,
        },
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()
    issued = ticket.json()

    sent = APIClient().put(
        issued["upload_url"], data=body, content_type="audio/mp4"
    )
    assert sent.status_code == 201, sent.content

    confirmed = client.post(f"{RECORDINGS}{recording_id}/audio/confirm/")
    assert confirmed.status_code == 200, confirmed.json()
    return recording_id


def storage_block(client) -> dict:
    return client.get(ACCOUNT).json()["storage"]


def test_a_recording_counts_against_the_allowance(account, quota):
    """R51 itself. Audio was free, and the meter said so."""
    before = storage_block(account)["used_bytes"]

    a_stored_recording(account)

    after = storage_block(account)
    assert after["used_bytes"] == before + len(M4A)
    assert after["recording_count"] == 1


def test_documents_and_recordings_are_summed_together(account):
    a_stored_document(account)
    a_stored_recording(account)

    block = storage_block(account)

    assert block["used_bytes"] == len(JPEG) + len(M4A)
    assert block["file_count"] == 1
    assert block["recording_count"] == 1
    assert block["document_count"] == 1


def test_a_recording_in_the_bin_stops_counting(account):
    """Deleting has to free space, or a quota is one nobody gets back
    under — the same rule a document in the bin already followed."""
    recording_id = a_stored_recording(account)
    assert storage_block(account)["used_bytes"] == len(M4A)

    removed = account.delete(f"{RECORDINGS}{recording_id}/")
    assert removed.status_code == 204, removed.content

    block = storage_block(account)
    assert block["used_bytes"] == 0
    assert block["recording_count"] == 0


def test_a_recording_with_no_audio_yet_counts_nothing(account):
    """A row can exist before its bytes do — that is the ticket's price —
    and charging for bytes that have not arrived would be charging for
    storage nobody is using."""
    created = account.post(
        RECORDINGS,
        {
            "consent_acknowledged": True,
            "duration_ms": 60_000,
            "language_hint": "mixed",
        },
        format="json",
    )
    assert created.status_code == 201, created.json()

    block = storage_block(account)
    assert block["used_bytes"] == 0
    assert block["recording_count"] == 0


def test_an_export_is_not_charged_for(account, quota):
    """Deliberate, and the module says why: asking for a copy of your own
    data must not reduce the space you have to keep that data in."""
    from accounts.models import AccountExport

    asked = account.post("/api/v1/account/export/")
    assert asked.status_code == 202, asked.json()
    assert AccountExport.across_accounts.count() == 1

    assert storage_block(account)["used_bytes"] == 0
    assert "accounts.AccountExport" in quota.UNCHARGED


# --- the refusal ----------------------------------------------------------


def test_a_recording_that_will_not_fit_is_refused_at_ticket_time(
    account, settings_override
):
    """Before the bytes move, which is the only moment refusing is cheap."""
    with settings_override(LIFEPILOT_STORAGE_QUOTA_BYTES=len(M4A) + 10):
        a_stored_recording(account)

        created = account.post(
            RECORDINGS,
            {
                "consent_acknowledged": True,
                "duration_ms": 60_000,
                "language_hint": "mixed",
            },
            format="json",
        )
        recording_id = created.json()["id"]

        refused = account.post(
            f"{RECORDINGS}{recording_id}/audio/",
            {
                "content_type": "audio/mp4",
                "byte_size": len(M4A),
                "duration_ms": 60_000,
            },
            format="json",
        )

    assert refused.status_code == 400
    # Keyed by the field, because this is a refusal of something the
    # client sent — see `api/errors.refusal`.
    assert "not enough space" in refused.json()["byte_size"][0]


def test_the_recorder_and_the_wallet_name_the_same_code(quota):
    """One allowance, one rule, one code.

    It was `wallet.quota.exceeded` until Stage 14, which would have meant
    a meetings endpoint refusing with another feature's name on it.

    Read from the source, because a field refusal carries the sentence and
    not the code: `api/errors.refusal` keys its answer by the field that
    was wrong, and only `detail()` sends a code. The code is still the
    thing that must be shared, so it is asserted where it is visible.
    """
    import pathlib as _pathlib

    backend = _pathlib.Path(__file__).resolve().parent.parent / "backend"
    wallet_view = (backend / "api/documents.py").read_text(encoding="utf-8")
    recorder_view = (backend / "api/recordings.py").read_text(encoding="utf-8")

    assert '"storage.quota.exceeded"' in wallet_view
    assert '"storage.quota.exceeded"' in recorder_view
    assert "wallet.quota.exceeded" not in wallet_view
    assert "wallet.quota.exceeded" not in recorder_view


def test_the_recorder_and_the_wallet_refuse_with_the_same_sentence(
    account, settings_override
):
    """Which is what one code looks like from outside."""
    with settings_override(LIFEPILOT_STORAGE_QUOTA_BYTES=1):
        document = account.post(
            DOCUMENTS, {"kind": "nida", "title": "My ID"}, format="json"
        ).json()
        scan = account.post(
            f"{DOCUMENTS}{document['id']}/files/",
            {"content_type": "image/jpeg", "byte_size": len(JPEG)},
            format="json",
        )

        recording = account.post(
            RECORDINGS,
            {
                "consent_acknowledged": True,
                "duration_ms": 60_000,
                "language_hint": "mixed",
            },
            format="json",
        ).json()
        audio = account.post(
            f"{RECORDINGS}{recording['id']}/audio/",
            {
                "content_type": "audio/mp4",
                "byte_size": len(M4A),
                "duration_ms": 60_000,
            },
            format="json",
        )

    assert scan.status_code == 400
    assert audio.status_code == 400
    assert scan.json()["byte_size"] == audio.json()["byte_size"]


def test_the_refusal_says_how_much_room_is_left(account, settings_override):
    with settings_override(LIFEPILOT_STORAGE_QUOTA_BYTES=5 * 1024 * 1024):
        recording = account.post(
            RECORDINGS,
            {
                "consent_acknowledged": True,
                "duration_ms": 60_000,
                "language_hint": "mixed",
            },
            format="json",
        ).json()
        refused = account.post(
            f"{RECORDINGS}{recording['id']}/audio/",
            {
                "content_type": "audio/mp4",
                "byte_size": 9 * 1024 * 1024,
                "duration_ms": 60_000,
            },
            format="json",
        )

    assert refused.status_code == 400
    assert "5 MB free" in refused.json()["byte_size"][0]


def test_it_is_refused_in_the_readers_language(account, settings_override):
    with settings_override(LIFEPILOT_STORAGE_QUOTA_BYTES=1):
        recording = account.post(
            RECORDINGS,
            {
                "consent_acknowledged": True,
                "duration_ms": 60_000,
                "language_hint": "mixed",
            },
            format="json",
        ).json()
        refused = account.post(
            f"{RECORDINGS}{recording['id']}/audio/",
            {
                "content_type": "audio/mp4",
                "byte_size": len(M4A),
                "duration_ms": 60_000,
            },
            format="json",
            HTTP_ACCEPT_LANGUAGE="sw",
        )

    assert "haitoshi" in refused.json()["byte_size"][0]


# --- the gate -------------------------------------------------------------


def test_every_model_that_stores_bytes_is_accounted_for(quota):
    """A fifth byte-storing model must be charged for or exempted.

    Read from the models rather than from a list, so this cannot agree
    with the code by construction: whatever models exist, the ones
    carrying both a `storage_key` and a `byte_size` are the ones whose
    bytes an account is holding.

    R51 is exactly the failure this prevents. `Recording` was added in
    Stage 9 with both fields, and nothing anywhere said that the quota
    had not heard of it.
    """
    from django.apps import apps

    charged = {"wallet.DocumentFile", "meetings.Recording"}

    storing = set()
    for model in apps.get_models():
        fields = {field.name for field in model._meta.get_fields()}
        if {"storage_key", "byte_size"} <= fields:
            storing.add(f"{model._meta.app_label}.{model.__name__}")

    unclassified = storing - charged - set(quota.UNCHARGED)

    assert unclassified == set(), (
        "These models store bytes and the quota neither counts them nor "
        f"says why not: {sorted(unclassified)}"
    )


def test_nothing_is_classified_that_does_not_store_bytes(quota):
    """The other direction: a stale name is a rule nobody is applying."""
    from django.apps import apps

    storing = set()
    for model in apps.get_models():
        fields = {field.name for field in model._meta.get_fields()}
        if {"storage_key", "byte_size"} <= fields:
            storing.add(f"{model._meta.app_label}.{model.__name__}")

    assert set(quota.UNCHARGED) <= storing, set(quota.UNCHARGED) - storing


def test_every_exemption_says_why(quota):
    for name, reason in quota.UNCHARGED.items():
        assert len(reason) > 20, name

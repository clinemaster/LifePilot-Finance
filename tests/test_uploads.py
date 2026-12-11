"""A ticket is spent when its file is confirmed.

Phase 2 Stage 41, risk **R84**.

`PUT /api/v1/files/upload/{token}/` is unauthenticated by design — the
signature is the capability, which is what lets bytes go to the store
rather than through a WSGI worker (D18). It never asked whether the
key's file had already been confirmed, so for the five minutes a ticket
lives the same token could be replayed and the object replaced while the
row kept every figure taken from the first upload.

Two of these tests are the defect, written as the sequence that produced
it. The third is the thing that must keep working — a client whose
upload failed half way may send it again — because a fix that forbade
that would have traded one defect for a worse one.

The last two are the registry gate, in the shape Stage 38 settled: the
models are read, and a `storage_key` column that neither table accounts
for fails the build. A third feature that starts storing bytes would
otherwise get the old behaviour by default.
"""

from __future__ import annotations

import hashlib
import io
import struct

import pytest

#: Two valid JPEGs of different lengths. The magic number has to be real:
#: `storage.check_contents` reads the first bytes of everything it is
#: given, so a replay with nonsense would be refused for the wrong
#: reason and prove nothing.
JPEG = bytes.fromhex("ffd8ffe000104a46494600010100000100010000") + b"\xff\xd9"
OTHER_JPEG = (
    bytes.fromhex("ffd8ffe000104a46494600010100000100010000")
    + b"DIFFERENT" * 40
    + b"\xff\xd9"
)


def mp4(seconds: int, timescale: int = 1000) -> bytes:
    """An ISO-BMFF header `meetings/audio.py` reads a duration out of.

    Stage 16 made a recording's length a figure read from the file
    instead of a claim made by the uploader, and D72's ninety-minute
    ceiling is enforced against that figure. These two headers are how
    this file shows what a replay did to it.
    """
    body = bytes(4)
    body += struct.pack(">II", 0, 0)
    body += struct.pack(">II", timescale, seconds * timescale)
    body += bytes(60)
    mvhd = struct.pack(">I", 8 + len(body)) + b"mvhd" + body
    moov = struct.pack(">I", 8 + len(mvhd)) + b"moov" + mvhd
    ftyp = struct.pack(">I", 16) + b"ftyp" + b"M4A " + b"isom"
    return ftyp + moov


@pytest.fixture
def stored(api, tmp_path, settings_override):
    """A store, keys, and one document to hang a scan on."""
    from lifepilot_api import fieldcrypt

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS=f"k1:{fieldcrypt.generate_key()}",
    ):
        yield api


def a_scan(api, document: int, byte_size: int) -> dict:
    ticket = api.post(
        f"/api/v1/documents/{document}/files/",
        {"content_type": "image/jpeg", "byte_size": byte_size},
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()
    return ticket.json()


@pytest.fixture
def document(stored):
    made = stored.post(
        "/api/v1/documents/",
        {"kind": "nida", "title": "National ID"},
        format="json",
    )
    assert made.status_code == 201, made.json()
    return made.json()["id"]


@pytest.fixture
def anybody():
    """Whoever holds the token. The endpoint takes no credential."""
    from rest_framework.test import APIClient

    return APIClient()


def bytes_in_store(key: str, owner_id: int) -> bytes:
    from lifepilot_api import storage

    with storage.provider().open(key, owner_id=owner_id) as handle:
        return handle.read()


# --- the defect -----------------------------------------------------------


def test_a_confirmed_scan_cannot_be_replaced(stored, document, anybody):
    """The row's figures describe the object, or they describe nothing.

    Measured before the fix: confirmed at 22 bytes with checksum
    `d20f6ffd…`, replaced with 382 different bytes, and the row still
    said 22 and `d20f6ffd…`. Everything taken from the first upload —
    the checksum an owner verifies a download against, the byte size the
    quota counts, the page count, the dimensions, and once OCR has run
    the **text** — described a file that was gone.
    """
    from wallet.models import DocumentFile

    issued = a_scan(stored, document, len(JPEG))

    assert (
        anybody.put(
            issued["upload_url"], data=JPEG, content_type="image/jpeg"
        ).status_code
        == 201
    )
    assert (
        stored.post(
            f"/api/v1/documents/{document}/files/{issued['id']}/confirm/"
        ).status_code
        == 200
    )

    row = DocumentFile.objects.get(pk=issued["id"])
    was = (row.byte_size, row.checksum_sha256)

    replay = anybody.put(
        issued["upload_url"], data=OTHER_JPEG, content_type="image/jpeg"
    )

    assert replay.status_code == 409, replay.content
    assert replay.json()["code"] == "storage.upload.closed"

    # And the half that makes the assertion above mean something: the
    # bytes are the ones that were confirmed.
    row.refresh_from_db()
    assert (row.byte_size, row.checksum_sha256) == was
    kept = bytes_in_store(row.storage_key, row.document.owner_id)
    assert kept == JPEG
    assert hashlib.sha256(kept).hexdigest() == row.checksum_sha256


def test_a_confirmed_recording_cannot_be_replaced(stored, anybody):
    """R50, through a door Stage 16 did not close.

    Measured before the fix: confirmed with `measured_duration_ms =
    60000`, then replaced with a **three-hour** file while the row still
    said sixty seconds. So D72's ceiling was bypassed, the transcription
    provider would be handed three hours of audio, and the quota
    under-counted by the difference.
    """
    from meetings import audio
    from meetings.models import Recording

    short = mp4(60)
    long = mp4(3 * 60 * 60)
    assert audio.measure(io.BytesIO(long), "audio/mp4") == 3 * 60 * 60 * 1000

    made = stored.post(
        "/api/v1/recordings/",
        {
            "title": "Bridge kick-off",
            "claimed_duration_ms": 60_000,
            "consent_acknowledged": True,
            "language": "sw",
        },
        format="json",
    )
    assert made.status_code == 201, made.json()
    recording = made.json()["id"]

    ticket = stored.post(
        f"/api/v1/recordings/{recording}/audio/",
        {
            "content_type": "audio/mp4",
            "byte_size": len(short),
            "duration_ms": 60_000,
        },
        format="json",
    )
    assert ticket.status_code == 201, ticket.json()
    issued = ticket.json()

    assert (
        anybody.put(
            issued["upload_url"], data=short, content_type="audio/mp4"
        ).status_code
        == 201
    )
    assert (
        stored.post(f"/api/v1/recordings/{recording}/audio/confirm/").status_code
        == 200
    )

    row = Recording.across_accounts.get(pk=recording)
    assert row.measured_duration_ms == 60_000, "the confirm step measured it"

    replay = anybody.put(
        issued["upload_url"], data=long, content_type="audio/mp4"
    )

    assert replay.status_code == 409, replay.content
    assert replay.json()["code"] == "storage.upload.closed"

    # The figure still describes the file, which is the whole of Stage 16.
    kept = bytes_in_store(row.storage_key, row.owner_id)
    assert audio.measure(io.BytesIO(kept), "audio/mp4") == row.measured_duration_ms


# --- the thing that must keep working ------------------------------------


def test_a_ticket_still_takes_the_bytes_twice_before_a_confirm(
    stored, document, anybody
):
    """An upload that failed half way may be sent again.

    This is why the rule is *spent at confirm* and not *spent at first
    use*: a client on a bad connection retries, and a fix that refused
    the retry would have traded one defect for a worse one — a scan
    somebody cannot upload at all.
    """
    issued = a_scan(stored, document, len(OTHER_JPEG))

    first = anybody.put(
        issued["upload_url"], data=JPEG, content_type="image/jpeg"
    )
    second = anybody.put(
        issued["upload_url"], data=OTHER_JPEG, content_type="image/jpeg"
    )

    assert first.status_code == 201, first.content
    assert second.status_code == 201, second.content
    assert second.json()["byte_size"] == len(OTHER_JPEG)

    # And the confirm then measures the bytes that are actually there.
    confirmed = stored.post(
        f"/api/v1/documents/{document}/files/{issued['id']}/confirm/"
    )
    assert confirmed.status_code == 200, confirmed.json()

    from wallet.models import DocumentFile

    row = DocumentFile.objects.get(pk=issued["id"])
    assert row.byte_size == len(OTHER_JPEG)
    assert row.checksum_sha256 == hashlib.sha256(OTHER_JPEG).hexdigest()


def test_a_key_no_row_claims_is_not_this_rule_s_business(stored):
    """Silence, deliberately.

    An orphaned key belongs to the retention sweep, and a key nothing
    owns cannot be a file somebody has confirmed. Refusing here would
    turn `check_open` into a second, worse ownership check beside
    `storage.owner_of`.
    """
    from lifepilot_api import uploads

    uploads.check_open("1/nothing-has-this-key")


# --- the registry ---------------------------------------------------------


def test_every_table_holding_a_storage_key_is_accounted_for():
    """The gate, in the shape Stage 38 settled for `ARTEFACTS`.

    A third feature that starts storing bytes gets the old behaviour by
    default — that is what makes a hand-kept list dangerous here rather
    than merely untidy. So the models are read: a `storage_key` column
    is either in `TICKETED`, which closes it at confirm, or in
    `NEVER_TICKETED` with the reason no client can hold a token for it.
    """
    from django.apps import apps

    from lifepilot_api import uploads

    ours = ("accounts", "audit", "jobs", "wallet", "notes", "meetings")
    found = set()
    for model in apps.get_models():
        if model._meta.app_label not in ours:
            continue
        for field in model._meta.get_fields():
            if getattr(field, "name", "") == "storage_key":
                found.add(f"{model._meta.app_label}.{model.__name__}")

    assert found, "no storage keys found, so this test proves nothing"

    reached = {table.label for table in uploads.TICKETED}
    classified = reached | {table.label for table in uploads.NEVER_TICKETED}

    assert sorted(found - classified) == [], (
        "a table holding a storage key that nothing accounts for. Add it "
        "to `uploads.TICKETED` if a ticket writes it, or to "
        "`NEVER_TICKETED` with the reason no client holds a token — "
        f"{sorted(found - classified)}"
    )


def test_the_registry_names_nothing_that_does_not_exist():
    from django.apps import apps

    from lifepilot_api import uploads

    for table in uploads.TICKETED:
        model = apps.get_model(table.app, table.model)
        names = {field.name for field in model._meta.get_fields()}
        assert table.storage_key in names, f"{table.label}.{table.storage_key}"
        assert table.state in names, f"{table.label}.{table.state}"

        # And the value it calls open has to be one the column can hold,
        # or the rule is "refuse everything" wearing a reason.
        field = model._meta.get_field(table.state)
        assert table.open_state in {value for value, _ in field.choices}, (
            f"{table.label}.{table.state} cannot be {table.open_state!r}"
        )

    for artefact in uploads.NEVER_TICKETED:
        model = apps.get_model(artefact.app, artefact.model)
        names = {field.name for field in model._meta.get_fields()}
        assert artefact.storage_key in names, artefact.label
        assert artefact.why, f"{artefact.label} has no reason"
        # An artefact must have no upload state, which is what makes it
        # an artefact rather than a table somebody forgot to ticket.
        assert "upload_state" not in names, (
            f"{artefact.label} has an upload state, so it looks ticketed"
        )

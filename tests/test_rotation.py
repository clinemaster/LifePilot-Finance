"""Rotating a field key: the step that finishes the job.

Phase 2 Stage 35.

`fieldcrypt` has recorded which key wrote every ciphertext since Stage 2,
and said why in its own docstring: *a key that can never be replaced is a
key that will eventually have to be, in a hurry, over rows nobody can
read.* It even named the helper a rotation sweep would use —
`unreadable_with_current_keys` — which had exactly one caller, in a test,
for thirty-three stages.

So rotation was a thing an operator could **start** and not finish: add a
key, and every existing document number, page of OCR text, transcript
segment, minutes item and responsible name stays on the key you are
trying to retire.

These tests are about the two halves of finishing it — the walk, and the
gate that says when it is safe to drop the old key — plus the one rule
the walk must never break: it does not write a row it could not read.

## And since Stage 38, the thing the walk did not reach

A key does not only write columns. The **account export** is bytes in
the store sealed by the same envelope (Stage 17), with its key id on
`accounts.AccountExport`, and the rotation walked straight past it: an
operator could follow every instruction this command gives and make the
one object holding every document number and every transcript at once
permanently unreadable, while `--check` said they were done (risk R82).

The registry gate did not see it either, and that is the part worth
remembering. Stage 35 wrote it to ask *is every `*_cipher` column
reached?*, which is the shape all six of the things it knew about
happened to have — and the export has a key id and no cipher.
`test_everything_a_field_key_writes_is_reached` asks about the key id
instead, which is the column that actually means *a field key wrote
this*.
"""

from __future__ import annotations

import pytest

from conftest import downloaded

JPEG = bytes.fromhex("ffd8ffe000104a46494600010100000100010000ffd9")


def keys(*pairs: tuple[str, str]) -> str:
    """`LIFEPILOT_FIELD_KEYS` from `(id, material)` pairs, newest first.

    The order is the product's convention, not this helper's:
    `fieldcrypt._configured` reads the first entry as the one that
    encrypts, and `docs/BACKEND_SETUP.md` spells it `k2:<key>,k1:<key>`.

    Pairs rather than bare keys because **an id belongs to its material**
    for the life of the deployment: dropping `k1` leaves `k2:<key>` named
    `k2`, and a helper that renumbered would be testing something no
    operator does.
    """
    return ",".join(f"{key_id}:{material}" for key_id, material in pairs)


@pytest.fixture
def two_keys():
    from lifepilot_api import fieldcrypt

    return fieldcrypt.generate_key(), fieldcrypt.generate_key()


@pytest.fixture
def encrypted_rows(api, tmp_path, settings_override, owner_email, two_keys):
    """One row in every encrypted column, written with the **first** key."""
    first, _ = two_keys

    with settings_override(
        LIFEPILOT_STORAGE_PROVIDER="local",
        LIFEPILOT_STORAGE_ROOT=str(tmp_path / "files"),
        LIFEPILOT_FIELD_KEYS=keys(("k1", first)),
    ):
        from django.contrib.auth import get_user_model
        from django.utils import timezone
        from rest_framework.test import APIClient

        api.get("/api/v1/transactions/")
        owner = get_user_model().objects.get(email=owner_email)

        # --- a document number, and the text of its scan --------------
        document = api.post(
            "/api/v1/documents/",
            {
                "kind": "nida",
                "title": "National ID",
                "document_number": "19900114 12345 00001 23",
            },
            format="json",
        )
        assert document.status_code == 201, document.json()
        document_id = document.json()["id"]

        ticket = api.post(
            f"/api/v1/documents/{document_id}/files/",
            {"content_type": "image/jpeg", "byte_size": len(JPEG)},
            format="json",
        )
        assert ticket.status_code == 201, ticket.json()
        issued = ticket.json()
        assert (
            APIClient()
            .put(issued["upload_url"], data=JPEG, content_type="image/jpeg")
            .status_code
            == 201
        )
        assert (
            api.post(
                f"/api/v1/documents/{document_id}/files/{issued['id']}/confirm/"
            ).status_code
            == 200
        )

        from lifepilot_api import fieldcrypt
        from wallet.models import DocumentFile, OcrResult

        cipher, key_id, _ = fieldcrypt.encrypt(
            "JAMHURI YA MUUNGANO WA TANZANIA", normalise=False
        )
        OcrResult.objects.create(
            document_file=DocumentFile.objects.get(pk=issued["id"]),
            text_cipher=cipher,
            text_key_id=key_id,
            character_count=30,
            language="sw",
            provider="stub",
        )

        # --- a meeting, said and written up --------------------------
        from meetings import encrypted as meeting_text
        from meetings.models import (
            Minutes,
            MinutesItem,
            Recording,
            Transcript,
            TranscriptSegment,
        )

        recording = Recording.objects.create_for(
            owner,
            title="Bridge kick-off",
            storage_key=f"{owner.pk}/meeting.m4a",
            content_type="audio/mp4",
            byte_size=2048,
            duration_ms=60_000,
            consent_acknowledged_at=timezone.now(),
        )
        transcript = Transcript.objects.create(recording=recording, language="sw")
        said, said_key = meeting_text.write("Tuanze kikao.")
        segment = TranscriptSegment.objects.create(
            transcript=transcript,
            index=0,
            start_ms=0,
            end_ms=4_000,
            text_cipher=said,
            text_key_id=said_key,
        )

        body, body_key = meeting_text.write("Agreed to proceed.")
        minutes = Minutes.objects.create_for(
            owner, recording=recording, body_cipher=body, body_key_id=body_key
        )

        wrote, wrote_key = meeting_text.write("File the application.")
        whose, whose_key = meeting_text.write("Juma")
        MinutesItem.objects.create(
            minutes=minutes,
            kind="action",
            source_segment=segment,
            text_cipher=wrote,
            text_key_id=wrote_key,
            responsible_cipher=whose,
            responsible_key_id=whose_key,
        )

        # --- and the one sealed object (Stage 38) --------------------
        #
        # Everything above is a column. The export is bytes in the store
        # sealed with the same key, and leaving it out of this fixture is
        # what let R82 live: a fixture that holds one row of every
        # **column** proves the walk reaches every column and says
        # nothing about anything else a key wrote.
        from accounts.models import AccountExport

        asked = api.post("/api/v1/account/export/")
        assert asked.status_code == 202, asked.json()
        assert AccountExport.across_accounts.count() == 1, (
            "the export job produced no artefact, so this fixture proves "
            "nothing about re-sealing"
        )

        yield owner


def artefact_row():
    from accounts.models import AccountExport

    return AccountExport.across_accounts.get()


def artefact_bytes():
    """The object as the store holds it."""
    from lifepilot_api import storage

    row = artefact_row()
    with storage.provider().open(row.storage_key, owner_id=row.owner_id) as handle:
        return handle.read()


def rotate(settings_override, material, **options):
    """Run the command with a given set of keys configured."""
    from django.core.management import call_command

    with settings_override(LIFEPILOT_FIELD_KEYS=material):
        call_command("rotate_field_keys", **options)


def checked(settings_override, material):
    from django.core.management import call_command
    from django.core.management.base import CommandError

    with settings_override(LIFEPILOT_FIELD_KEYS=material):
        try:
            call_command("rotate_field_keys", check=True)
        except CommandError as refused:
            return str(refused)
    return ""


# --- the registry is complete ---------------------------------------------


def test_every_encrypted_column_is_in_the_registry():
    """The gate.

    A column missing from `rotation.COLUMNS` is a column the rotation
    skips in silence — and the operator drops the old key believing they
    are done. So the models are read rather than trusted: every
    `*_cipher` field in our apps has to be named.
    """
    from django.apps import apps

    from lifepilot_api import rotation

    ours = ("accounts", "audit", "jobs", "wallet", "notes", "meetings")
    found = set()
    for model in apps.get_models():
        if model._meta.app_label not in ours:
            continue
        for field in model._meta.get_fields():
            if getattr(field, "name", "").endswith("_cipher"):
                found.add(f"{model._meta.app_label}.{model.__name__}.{field.name}")

    named = {
        f"{column.app}.{column.model}.{column.cipher}"
        for column in rotation.COLUMNS
    }

    assert found, "no encrypted columns found, so this test proves nothing"
    assert sorted(found - named) == [], (
        "an encrypted column the rotation does not know about: add it to "
        f"`rotation.COLUMNS` — {sorted(found - named)}"
    )


def test_the_registry_names_nothing_that_does_not_exist():
    from django.apps import apps

    from lifepilot_api import rotation

    for column in rotation.COLUMNS:
        model = apps.get_model(column.app, column.model)
        names = {field.name for field in model._meta.get_fields()}
        assert column.cipher in names, f"{column.label}.{column.cipher}"
        assert column.key_id in names, f"{column.label}.{column.key_id}"

    for artefact in rotation.ARTEFACTS:
        model = apps.get_model(artefact.app, artefact.model)
        names = {field.name for field in model._meta.get_fields()}
        assert artefact.key_id in names, f"{artefact.label}.{artefact.key_id}"
        assert artefact.storage_key in names, f"{artefact.label}.{artefact.storage_key}"


def test_everything_a_field_key_writes_is_reached():
    """The gate the one above should have been (Stage 38, risk **R82**).

    The test above asks about `*_cipher` columns, which is the shape all
    six of the things Stage 35 knew about happened to have. The account
    export has a **`key_id` and no cipher** — it is bytes in the store —
    so it was invisible to that question from the moment it was sealed in
    Stage 17, and the rotation walked past the one object that holds
    every document number and every transcript at once.

    The column that actually means *a field key wrote this* is the key
    id, so that is what this reads. A new one has to be reached by a
    registry: `COLUMNS` if it sits beside a ciphertext, `ARTEFACTS` if it
    names bytes in the store.
    """
    from django.apps import apps

    from lifepilot_api import rotation

    ours = ("accounts", "audit", "jobs", "wallet", "notes", "meetings")
    found = set()
    for model in apps.get_models():
        if model._meta.app_label not in ours:
            continue
        for field in model._meta.get_fields():
            name = getattr(field, "name", "")
            if name == "key_id" or name.endswith("_key_id"):
                found.add(f"{model._meta.app_label}.{model.__name__}.{name}")

    reached = {
        f"{column.app}.{column.model}.{column.key_id}"
        for column in rotation.COLUMNS
    } | {
        f"{artefact.app}.{artefact.model}.{artefact.key_id}"
        for artefact in rotation.ARTEFACTS
    }

    assert found, "no key ids found, so this test proves nothing"
    assert sorted(found - reached) == [], (
        "something a field key wrote that the rotation does not reach: add "
        "it to `rotation.COLUMNS` or `rotation.ARTEFACTS` — "
        f"{sorted(found - reached)}"
    )


# --- the walk -------------------------------------------------------------


def test_a_new_key_leaves_the_old_rows_behind_until_it_is_run(
    encrypted_rows, settings_override, two_keys
):
    """Which is the whole reason this command exists."""
    first, second = two_keys

    refused = checked(settings_override, keys(("k2", second), ("k1", first)))

    assert "were not written by the current key" in refused
    assert "Do not drop a key yet" in refused


def test_rotating_moves_every_column_onto_the_current_key(
    encrypted_rows, settings_override, two_keys
):
    first, second = two_keys

    rotate(settings_override, keys(("k2", second), ("k1", first)))

    assert checked(settings_override, keys(("k2", second), ("k1", first))) == ""


def test_and_then_the_old_key_can_be_dropped(
    encrypted_rows, settings_override, two_keys
):
    """The point of the whole exercise.

    Before the rotation, dropping the first key makes six columns
    unreadable. After it, the first key is not needed at all — which is
    what *rotation* means and what nothing could do until this stage.
    """
    first, second = two_keys

    rotate(settings_override, keys(("k2", second), ("k1", first)))

    assert checked(settings_override, keys(("k2", second))) == ""

    from lifepilot_api import fieldcrypt
    from wallet.models import Document

    with settings_override(LIFEPILOT_FIELD_KEYS=keys(("k2", second))):
        document = Document.across_accounts.get()
        assert (
            fieldcrypt.decrypt(
                document.document_number_cipher, document.document_number_key_id
            )
            == "19900114 12345 00001 23"
        )


def test_a_dry_run_reports_and_changes_nothing(
    encrypted_rows, settings_override, two_keys
):
    first, second = two_keys

    rotate(settings_override, keys(("k2", second), ("k1", first)), dry_run=True)

    # Still behind, because a dry run writes nothing.
    assert "were not written by the current key" in checked(
        settings_override, keys(("k2", second), ("k1", first))
    )


def test_running_it_twice_changes_nothing_the_second_time(
    encrypted_rows, settings_override, two_keys
):
    """Safe to repeat, which is what makes it safe to interrupt."""
    from lifepilot_api import rotation

    first, second = two_keys

    rotate(settings_override, keys(("k2", second), ("k1", first)))

    with settings_override(LIFEPILOT_FIELD_KEYS=keys(("k2", second), ("k1", first))):
        again = rotation.rotate(dry_run=True)

    assert sum(column.rotated for column in again) == 0
    assert sum(column.current for column in again) > 0


# --- the rule it must not break -------------------------------------------


def test_a_row_no_key_can_read_is_reported_and_left_alone(
    encrypted_rows, settings_override, two_keys
):
    """A key dropped too early is recoverable. Overwriting is not.

    This is the one case where doing nothing is the whole feature: the
    bytes stay exactly as they are, so putting the old key back in
    `LIFEPILOT_FIELD_KEYS` still works.
    """
    from lifepilot_api import rotation
    from wallet.models import Document

    first, second = two_keys
    before = Document.across_accounts.get().document_number_cipher

    # The first key is gone and the rows it wrote are unreadable.
    with settings_override(LIFEPILOT_FIELD_KEYS=keys(("k2", second))):
        report = rotation.rotate()

    assert sum(column.unreadable for column in report) > 0
    assert sum(column.rotated for column in report) == 0

    after = Document.across_accounts.get().document_number_cipher
    assert bytes(after) == bytes(before)

    # And the old key still opens it, which is the point.
    with settings_override(LIFEPILOT_FIELD_KEYS=keys(("k2", second), ("k1", first))):
        from lifepilot_api import fieldcrypt

        document = Document.across_accounts.get()
        assert fieldcrypt.decrypt(
            document.document_number_cipher, document.document_number_key_id
        )


def test_no_key_at_all_is_a_configuration_error(encrypted_rows, settings_override):
    from django.core.management import call_command
    from django.core.management.base import CommandError

    with settings_override(LIFEPILOT_FIELD_KEYS=""):
        with pytest.raises(CommandError, match="LIFEPILOT_FIELD_KEYS"):
            call_command("rotate_field_keys")


# --- the sealed artefact (Stage 38, risk R82) -----------------------------
#
# Everything above is about a column. The account export is bytes in the
# store sealed with the same key, and the rotation did not touch it — so
# an operator could follow every instruction the command gives and make
# the one object holding every document number and every transcript at
# once permanently unreadable, while `--check` said they were done.


def test_the_export_is_re_sealed_onto_the_current_key(
    encrypted_rows, settings_override, two_keys
):
    from lifepilot_api import storage

    first, second = two_keys
    before = artefact_bytes()
    was_at = artefact_row().storage_key
    assert artefact_row().key_id == "k1"

    rotate(settings_override, keys(("k2", second), ("k1", first)))

    after = artefact_bytes()
    assert after != before, "the object in the store was not re-written"
    assert after.startswith(storage.SEALED_FRAMED_MAGIC), "it is not sealed"
    assert artefact_row().key_id == "k2"

    # **At a new key since Stage 49**, because re-sealing now reads and
    # writes in one pass and `put` cannot move its staging file over a
    # file this process still has open. The row moved with the bytes, and
    # the object it used to name is gone rather than left to sit in the
    # store holding somebody's whole account under a retired key.
    row = artefact_row()
    assert row.storage_key != was_at
    assert not storage.provider().exists(was_at, owner_id=row.owner_id)


def test_and_then_the_export_still_downloads_with_the_old_key_gone(
    api, encrypted_rows, settings_override, two_keys
):
    """R82, as the one assertion that says it.

    Not *"the bytes changed"* — *"the owner can still collect their
    copy"*, through the endpoint, with the old key no longer configured.
    """
    import hashlib
    import json

    first, second = two_keys
    row = artefact_row()

    rotate(settings_override, keys(("k2", second), ("k1", first)))

    with settings_override(LIFEPILOT_FIELD_KEYS=keys(("k2", second))):
        where = api.get("/api/v1/account/export/")
        assert where.status_code == 200, where.json()

        fetched = api.get(where.json()["url"])
        assert fetched.status_code == 200, fetched.content

    # And the row's figures still describe the file, because they always
    # described the plaintext and sealing is not part of it.
    body = downloaded(fetched)
    assert hashlib.sha256(body).hexdigest() == row.checksum_sha256
    assert len(body) == row.byte_size
    assert json.loads(body)["lifepilot_export"]


def test_without_the_rotation_dropping_the_key_loses_the_export(
    api, encrypted_rows, settings_override, two_keys
):
    """The defect itself, so the test above is not passing for free.

    This is what the product did for three stages: `--check` was silent,
    the operator dropped the old key, and the copy of everything became
    an object nobody can open.
    """
    _, second = two_keys

    with settings_override(LIFEPILOT_FIELD_KEYS=keys(("k2", second))):
        where = api.get("/api/v1/account/export/")
        assert where.status_code == 200, where.json()

        refused = api.get(where.json()["url"])

    assert refused.status_code == 409
    assert refused.json()["code"] == "account.export.unreadable"


def test_a_new_key_leaves_the_export_behind_until_the_rotation_runs(
    encrypted_rows, settings_override, two_keys
):
    """And `--check` says so, which is the half that was silent."""
    from lifepilot_api import rotation

    first, second = two_keys
    material = keys(("k2", second), ("k1", first))

    with settings_override(LIFEPILOT_FIELD_KEYS=material):
        report = rotation.rotate(dry_run=True)

    artefact = [row for row in report if row.label == "accounts.AccountExport"]
    assert len(artefact) == 1, "the artefact is not in the report"
    assert artefact[0].rotated == 1
    assert "were not written by the current key" in checked(
        settings_override, material
    )


def test_the_re_sealed_object_is_still_worth_nothing_on_its_own(
    encrypted_rows, settings_override, two_keys
):
    """R62 held through a rotation.

    A re-seal that wrote the plaintext back would pass every other test
    in this section: the key id would move, the bytes would change, and
    the download would work.
    """
    from lifepilot_api import sealed

    first, second = two_keys
    rotate(settings_override, keys(("k2", second), ("k1", first)))

    raw = artefact_bytes()
    assert b"Bridge kick-off" not in raw

    # The canary. Without it, every assertion above also passes on an
    # empty file — which is Stage 37's lesson in one line.
    with settings_override(LIFEPILOT_FIELD_KEYS=keys(("k2", second))):
        assert b"Bridge kick-off" in sealed.opened(raw, artefact_row().key_id)


def test_an_export_no_key_can_open_is_left_exactly_as_it_is(
    encrypted_rows, settings_override, two_keys
):
    """Rule 1, over bytes instead of a column.

    The recovery is the same and so is the reason: putting the old key
    back into `LIFEPILOT_FIELD_KEYS` works for as long as nothing has
    overwritten the object.
    """
    from lifepilot_api import rotation, sealed

    first, second = two_keys
    before = artefact_bytes()

    with settings_override(LIFEPILOT_FIELD_KEYS=keys(("k2", second))):
        report = rotation.rotate()

    artefact = next(
        row for row in report if row.label == "accounts.AccountExport"
    )
    assert artefact.unreadable == 1
    assert artefact.rotated == 0
    assert artefact_bytes() == before

    with settings_override(LIFEPILOT_FIELD_KEYS=keys(("k2", second), ("k1", first))):
        assert sealed.opened(before, artefact_row().key_id)


def test_an_object_the_store_has_lost_does_not_hold_the_rotation_open(
    encrypted_rows, settings_override, two_keys
):
    """Reported, and not counted as pending — which is a judgement.

    `--check` answers *is it safe to drop the old key?*. An object that
    is already gone cannot be made less readable by dropping anything,
    and no rotation can bring it back, so counting it would leave the
    check failing for ever and the operator unable to finish. That is
    the trap this command exists to remove, and it would be a poor
    trade to reintroduce it for a row whose bytes a crash between the
    retention sweep's two halves removed.
    """
    from lifepilot_api import rotation, storage

    first, second = two_keys
    row = artefact_row()
    assert storage.provider().delete(row.storage_key, owner_id=row.owner_id)

    material = keys(("k2", second), ("k1", first))

    with settings_override(LIFEPILOT_FIELD_KEYS=material):
        report = rotation.rotate(dry_run=True)

    artefact = next(
        found for found in report if found.label == "accounts.AccountExport"
    )
    assert artefact.missing == 1
    assert artefact.pending == 0

    rotate(settings_override, material)
    assert checked(settings_override, material) == ""


def test_a_store_that_is_down_is_not_an_artefact_that_is_gone(
    encrypted_rows, settings_override, two_keys, monkeypatch
):
    """The other half of the judgement above.

    *Missing* is forgiven because no key can bring the bytes back.
    An unreachable store is a different thing entirely, and counting it
    the same way would tell an operator their export had been lost when
    it is sitting there — and then let them drop the key. Only
    `storage.file.missing` is forgiven; anything else fails the command.
    """
    from lifepilot_api import rotation, storage

    first, second = two_keys

    def refuse(self, key, *, owner_id):
        raise storage.StorageRefused("storage.unavailable")

    monkeypatch.setattr(storage.LocalFileStorage, "open", refuse)

    with settings_override(LIFEPILOT_FIELD_KEYS=keys(("k2", second), ("k1", first))):
        with pytest.raises(storage.StorageRefused) as refused:
            rotation.rotate()

    assert refused.value.code == "storage.unavailable"


def test_a_row_naming_the_wrong_key_over_the_right_bytes_is_corrected(
    encrypted_rows, settings_override, two_keys
):
    """The window between the two writes, closed on the next run.

    The object is replaced and then the row is saved, in that order,
    because an id is a hint `decrypt` tries first and not a requirement:
    a crash between them leaves a row naming the old key over bytes the
    new one sealed, which still opens. It would otherwise stay wrong for
    the life of the row, since the bytes are current and the walk skips
    them.
    """
    from lifepilot_api import rotation

    first, second = two_keys
    material = keys(("k2", second), ("k1", first))

    rotate(settings_override, material)
    sealed_bytes = artefact_bytes()

    # Exactly what the crash leaves behind.
    row = artefact_row()
    row.key_id = "k1"
    row.save(update_fields=["key_id"])

    with settings_override(LIFEPILOT_FIELD_KEYS=material):
        report = rotation.rotate()

    artefact = next(
        found for found in report if found.label == "accounts.AccountExport"
    )
    assert artefact.current == 1, "the bytes are the current key's work"
    assert artefact.rotated == 0, "and nothing needed re-sealing"
    assert artefact_row().key_id == "k2"
    assert artefact_bytes() == sealed_bytes, "the object was not rewritten"

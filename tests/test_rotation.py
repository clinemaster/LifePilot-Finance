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
"""

from __future__ import annotations

import pytest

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

        yield owner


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

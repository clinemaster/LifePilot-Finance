"""`ticketed` goes back to meaning what it says.

Release 2 Phase O. Two steps, and the second is the one that needs
reading.

## Why there is a data step at all

`upload_state` defaulted to `ticketed`, so every recording was born
*waiting for bytes* whether or not anything had been asked for. The
column therefore held two different facts under one word, and
`status.of` could not tell them apart: a live meeting that finished with
a transcript and no audio read as `uploading`, permanently.

Changing the default fixes **new** rows. The rows already written are
still mislabelled, and leaving them would mean the defect persists for
exactly the recordings a deployment already has.

## Why it is safe

A ticket and a storage key are written together — `api/recordings.py`
sets `upload_state = TICKETED` in the same save as `storage_key`. So a
row with **no storage key** cannot be waiting for bytes at one: it is a
row where nothing was ever asked for, which is what `none` means.

The update is therefore narrowed to exactly that: `storage_key IS NULL`
**and** `upload_state = 'ticketed'`. A row with a key is not touched in
any state, and neither is a row already `stored` or `orphaned`.

## Reversing it

The reverse puts those rows back to `ticketed`, which restores the
previous meaning exactly — including its ambiguity. It is written out
rather than left as `noop` so that a rollback leaves the column saying
what the code of that version expects.
"""

from django.db import migrations, models


def to_none(apps, schema_editor):
    """Rows that never asked for a ticket say so.

    `_default_manager` and not `objects`: this model names
    `OwnedManager` in its `Meta`, and a historical model does not carry
    a custom manager — `objects` is simply not there. A migration that
    reached for it failed on every test that runs one, which is every
    test in this suite.
    """
    Recording = apps.get_model("meetings", "Recording")

    Recording._default_manager.filter(
        storage_key__isnull=True, upload_state="ticketed"
    ).update(upload_state="none")


def back_to_ticketed(apps, schema_editor):
    """The previous meaning, ambiguity included."""
    Recording = apps.get_model("meetings", "Recording")

    Recording._default_manager.filter(
        storage_key__isnull=True, upload_state="none"
    ).update(upload_state="ticketed")


class Migration(migrations.Migration):

    dependencies = [
        ("meetings", "0006_phase_m_recorder"),
    ]

    operations = [
        migrations.AlterField(
            model_name="recording",
            name="upload_state",
            field=models.CharField(
                choices=[
                    ("none", "No audio asked for"),
                    ("ticketed", "Waiting for bytes"),
                    ("stored", "Stored"),
                    ("orphaned", "Bytes never arrived"),
                ],
                default="none",
                max_length=16,
            ),
        ),
        migrations.RunPython(to_none, back_to_ticketed),
    ]

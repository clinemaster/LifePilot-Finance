"""Encrypt the OCR text, and remove the column that held it in the clear.

Decision **D112**, taken 2026-12-09 in answer to risk **R34** from the Stage 3
report: `document_number` is encrypted because the string on the card
identifies a person, and the OCR text of that same card contains that same
string. The careful column and the careless one held the same data, which
made the careful one decoration.

## This migration drops a column, which this project does not do

Rule 4 is additive-only — no `DROP`, no rename, no type change — and it is
load-bearing for the **engine's** tables, where a user's ledger has to survive
every upgrade. `wallet_ocrresult` is on Django's side of the two runners, and
two things make the drop the *better* choice here rather than a shortcut:

1. **Nothing is deployed.** The table was created in Stage 2, the column was
   written in Stage 3, and Q4 — where this runs — is still unanswered. There
   is no database anywhere holding a row of it except a developer's.
2. **Keeping it would keep plaintext.** A column left behind "for safety"
   would be a column still holding the exact text this change exists to
   protect, in every database that had ever read a document. Additive
   discipline protects somebody's data; here it would preserve a copy of the
   thing we are protecting it from.

So the drop is deliberate, argued, and recorded — and it is not a precedent
for the finance tables, where the rule stands unchanged.

## Why the rows go too

A row whose `text` has been dropped has no ciphertext either: there is nothing
to migrate it *from* without the key, and asking a migration for a key is how
an upgrade becomes unrunnable. Left alone, such a row would report
`ocr_state = done` with no text behind it, which is a lie the API would pass
on.

So existing readings are removed and their files are returned to `none`.
Asking again is one tap, and the second answer is encrypted.
"""

from django.db import migrations, models


def forget_plaintext_readings(apps, schema_editor):
    """Remove readings that predate encryption, and let them be asked again."""
    OcrResult = apps.get_model("wallet", "OcrResult")
    DocumentFile = apps.get_model("wallet", "DocumentFile")

    file_ids = list(OcrResult.objects.values_list("document_file_id", flat=True))
    OcrResult.objects.all().delete()
    if file_ids:
        DocumentFile.objects.filter(pk__in=file_ids).update(ocr_state="none")


def nothing_to_undo(apps, schema_editor):
    """Forward-only, consistent with Rule 4.

    A reverse step would have to invent plaintext it cannot have, so it does
    nothing rather than pretending. A bad migration is corrected by another
    migration.
    """


class Migration(migrations.Migration):

    dependencies = [
        ("wallet", "0002_ocrresult"),
    ]

    operations = [
        migrations.RunPython(forget_plaintext_readings, nothing_to_undo),
        migrations.RemoveField(
            model_name="ocrresult",
            name="text",
        ),
        migrations.AddField(
            model_name="ocrresult",
            name="character_count",
            field=models.PositiveIntegerField(default=0),
        ),
        migrations.AddField(
            model_name="ocrresult",
            name="text_cipher",
            field=models.BinaryField(blank=True, default=b""),
        ),
        migrations.AddField(
            model_name="ocrresult",
            name="text_key_id",
            field=models.CharField(blank=True, max_length=16),
        ),
    ]

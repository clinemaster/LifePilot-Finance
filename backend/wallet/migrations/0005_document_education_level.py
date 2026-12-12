"""The level of education a certificate was awarded at.

Phase 2 close-out. Additive, blank by default, and **no backfill** —
which is the whole of the risk assessment:

- every existing row gets `""`, which is what *the owner did not say*
  means, and is the truthful value for a document nobody has told us
  about;
- nothing reads the column except the payload and the picker, so a
  database that has not run this looks and behaves exactly like one that
  has, minus the field;
- there is nothing to guess. A backfill would have to infer a level from
  a title, and a wallet that files somebody's degree under the wrong
  level is worse than one that says nothing.

Architecture Rule 4: additive and versioned, no `DROP`, no type change,
no rename. Django's own runner, over Django's own tables — the engine's
finance tables go through `db.py`'s runner and the two never touch each
other's.
"""

from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ("wallet", "0004_document_share"),
    ]

    operations = [
        migrations.AddField(
            model_name="document",
            name="education_level",
            field=models.CharField(blank=True, default="", max_length=24),
        ),
    ]

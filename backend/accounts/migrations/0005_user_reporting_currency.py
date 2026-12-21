"""Release 2 Phase L, §6: what consolidated figures are stated in.

Additive, with a default, and the default is **empty** — which is the
whole of the migration's safety. Every account that exists today reads
each currency on its own, and an empty string is what says so. Defaulting
to `"TZS"` would have switched every one of them into converted reporting
on the day this ran, which is the opposite of §12's *existing users must
retain their current configuration*.

No backfill, because the default is already correct for every row.
"""

from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("accounts", "0004_export_key_id")]

    operations = [
        migrations.AddField(
            model_name="user",
            name="reporting_currency",
            field=models.CharField(blank=True, default="", max_length=3),
        ),
    ]

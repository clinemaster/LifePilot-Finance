"""Two more kinds of extracted item, and four columns about them.

Release 2 Phase Q, for §§2, 4 and 5 of the Phase 3 directive. Additive in
schema and in **meaning**, which is this project's own test for a
migration, and worth spelling out per column because three of them are
encrypted.

## Nothing needs a backfill

Every column added here is either an empty cipher or a default from a
closed list, and an existing row is correct with all of them:

- `summary` is the **short** summary (§2). `body` has been the detailed one
  since Stage 10 and is untouched, so a set of minutes written before this
  has a detailed summary and no short one, which is the truth about it.
- `detail` and `topic` describe and file an item. Blank means nobody has
  said, which is what was true of every item before this migration.
- `priority` defaults to `normal` and `review` to `pending`. **`pending`
  is the honest default for an old row**: those items were extracted by a
  provider and nobody recorded having checked them, which is exactly what
  `pending` means. Defaulting them to `confirmed` would have been this
  migration asserting a review that never happened.

## Why `kind` is altered

`choices` widens from three values to five. Django records choices in the
migration and nothing in the database enforces them, so this step changes
no data and no constraint — it is here because `makemigrations --check` is
a gate in this project and a model whose choices differ from its last
migration fails it.

## The key rotation knows about the three ciphers

`lifepilot_api/rotation.py` gained a `Column` for each, in the same commit.
A `*_cipher` column missing from that registry is one the rotation
silently skips, and the operator drops the old key believing they are
done — which is risk R82, and `tests/test_rotation.py` reads the models and
fails on exactly this.
"""

from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('meetings', '0007_phase_o_upload_state_none'),
    ]

    operations = [
        migrations.AddField(
            model_name='minutes',
            name='summary',
            field=models.TextField(blank=True),
        ),
        migrations.AddField(
            model_name='minutes',
            name='summary_cipher',
            field=models.BinaryField(blank=True, default=b''),
        ),
        migrations.AddField(
            model_name='minutes',
            name='summary_key_id',
            field=models.CharField(blank=True, max_length=16),
        ),
        migrations.AddField(
            model_name='minutesitem',
            name='detail',
            field=models.TextField(blank=True),
        ),
        migrations.AddField(
            model_name='minutesitem',
            name='detail_cipher',
            field=models.BinaryField(blank=True, default=b''),
        ),
        migrations.AddField(
            model_name='minutesitem',
            name='detail_key_id',
            field=models.CharField(blank=True, max_length=16),
        ),
        migrations.AddField(
            model_name='minutesitem',
            name='priority',
            field=models.CharField(choices=[('low', 'low'), ('normal', 'normal'), ('high', 'high')], default='normal', max_length=8),
        ),
        migrations.AddField(
            model_name='minutesitem',
            name='review',
            field=models.CharField(choices=[('pending', 'pending'), ('confirmed', 'confirmed'), ('rejected', 'rejected')], db_index=True, default='pending', max_length=12),
        ),
        migrations.AddField(
            model_name='minutesitem',
            name='topic',
            field=models.CharField(blank=True, max_length=120),
        ),
        migrations.AddField(
            model_name='minutesitem',
            name='topic_cipher',
            field=models.BinaryField(blank=True, default=b''),
        ),
        migrations.AddField(
            model_name='minutesitem',
            name='topic_key_id',
            field=models.CharField(blank=True, max_length=16),
        ),
        migrations.AlterField(
            model_name='minutesitem',
            name='kind',
            field=models.CharField(choices=[('decision', 'decision'), ('action', 'action'), ('risk', 'risk'), ('topic', 'topic'), ('point', 'point')], max_length=16),
        ),
    ]

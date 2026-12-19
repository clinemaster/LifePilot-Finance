"""What makes filing the same scan twice file it once.

The scan flow saves a document and queues its pages in one action, so the
request that matters most in this module is also the one most likely to be
pressed again: a phone on a mobile connection, a reply that never arrives,
and somebody tapping *Save to My Wallet* a second time. Without a key that
is two copies of their passport.

Additive, blank by default, and **no backfill** — the same assessment
`0005` made, for the same reasons:

- every existing row gets `""`, which is the truthful value: those rows
  were filed by a form that never claimed to be retrying anything;
- the only thing that reads the column is `DocumentList.post`, which skips
  the lookup entirely when a request carries no key, so a database that
  has not run this behaves exactly like one that has minus the guard;
- there is nothing to guess. A key identifies *one attempt by one client*
  and cannot be reconstructed from a row afterwards.

## The constraint is partial, and that is both halves of the point

`unique=True` would have made the second keyless document in any account an
integrity error, because every pre-existing row holds `""`. Scoping it to
`(owner, idempotency_key)` keeps two accounts from colliding on a key either
of them might mint, and the `idempotency_key__gt=""` condition exempts the
rows that have none.

SQLite and PostgreSQL both honour a partial unique index, which is what
`tests/test_dialect.py`'s rule asks of anything written once and run on two
engines.

Architecture Rule 4: additive and versioned, no `DROP`, no type change, no
rename. Django's own runner, over Django's own tables — the engine's finance
tables go through `db.py`'s runner and the two never touch each other's.
"""

from django.conf import settings
from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ("wallet", "0005_document_education_level"),
        migrations.swappable_dependency(settings.AUTH_USER_MODEL),
    ]

    operations = [
        migrations.AddField(
            model_name="document",
            name="idempotency_key",
            field=models.CharField(blank=True, default="", max_length=128),
        ),
        migrations.AddConstraint(
            model_name="document",
            constraint=models.UniqueConstraint(
                condition=models.Q(("idempotency_key__gt", "")),
                fields=("owner", "idempotency_key"),
                name="wallet_document_one_per_idempotency_key",
            ),
        ),
    ]

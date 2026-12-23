"""Which face of a document a scan is.

Release 2 Phase R. One additive column, blank by default, and **nothing to
backfill** — which is the whole reason the default is the empty string.

`wallet.sides.UNSTATED` is that value and it means *nobody said*. Every
scan uploaded before this column existed was uploaded by a client that was
never asked, so blank is the truth about all of them. Defaulting them to
`front` would have been this migration asserting something nobody
recorded, and the first person to notice would be somebody looking at the
back of their ID labelled as the front — which is `payments.UNSTATED`'s
argument on `transactions`, and v16's test for a migration being additive
in **meaning** as well as in schema.

The column is in the clear, like `content_type` beside it. A document's
**number** is encrypted (D76) and the text read off a scan is encrypted
(D112); *which side of a card this photograph is* is neither — it is a
word from a closed list that says nothing about what the document holds.
"""


from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('wallet', '0005_document_education_level'),
    ]

    operations = [
        migrations.AddField(
            model_name='documentfile',
            name='side',
            field=models.CharField(blank=True, choices=[('front', 'front'), ('back', 'back')], default='', max_length=8),
        ),
    ]

"""One table: which note was made from which meeting.

Release 2 Phase Q, §7 of the Phase 3 directive. Purely additive — a new
table, no column on an existing one, and nothing to backfill.

## The unique constraint is the feature

`(recording, keep, source_segment)` is what *the same thing saved twice*
means, so a retry finds the row and updates the note rather than leaving
somebody with two copies of their summary in the Notepad. §7 asks for
exactly that, and `MinutesApprove` reached the same answer in Stage 10 by
returning the same note on a second call.

`source_segment` is null for everything about the whole meeting. A null
does not collide in either engine, which is why `keep` carries the
distinction rather than the nullable column doing it.

## It is in `meetings` and not in `notes`

`meetings` already imports `notes` — `Minutes.note` has been a foreign key
since Stage 10 — so the dependency keeps pointing the way it already
does. A column on `Note` instead would make `notes` import `meetings`, and
a cycle between two feature apps is what `lifepilot_api/` exists to
prevent.
"""


import django.db.models.deletion
import django.utils.timezone
from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('meetings', '0008_phase_q_meeting_intelligence'),
        ('notes', '0001_initial'),
    ]

    operations = [
        migrations.CreateModel(
            name='MeetingNote',
            fields=[
                ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
                ('keep', models.CharField(choices=[('summary', 'summary'), ('items', 'items'), ('excerpt', 'excerpt')], max_length=16)),
                ('created_at', models.DateTimeField(default=django.utils.timezone.now)),
                ('note', models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name='from_meeting', to='notes.note')),
                ('recording', models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name='notes_made', to='meetings.recording')),
                ('source_segment', models.ForeignKey(blank=True, null=True, on_delete=django.db.models.deletion.SET_NULL, related_name='notes_made', to='meetings.transcriptsegment')),
            ],
            options={
                'indexes': [models.Index(fields=['recording', 'keep'], name='meetings_me_recordi_ed33c3_idx')],
                'constraints': [models.UniqueConstraint(fields=('recording', 'keep', 'source_segment'), name='one_note_per_thing_saved')],
            },
        ),
    ]

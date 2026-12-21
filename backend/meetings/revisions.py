"""Keeping what a segment used to say.

Release 2 Phase M, §6: *original machine-generated transcript* and
*user-edited transcript versions*. Both halves, because they are two
requirements and the first one was the one that did not exist.

## What was wrong before this

`PATCH /transcripts/{id}/segments/{index}/` overwrote `text_cipher` and
set `is_edited`. So the product could tell a reader *a person changed this
sentence* and could not tell them **what it used to be** — which is the
half that matters when the question is whether a correction was right. A
transcript is evidence, and evidence somebody can silently rewrite is
worth less than evidence nobody can.

## Revision zero is the machine's, and it is written lazily

A segment nobody has touched has **no** rows in `SegmentRevision`. The
first edit writes two: revision 0 holding what the provider said, then
revision 1 holding the correction.

Lazily, rather than one row per segment at transcription time, because a
ninety-minute meeting is over a thousand segments and almost none of them
are ever edited — writing a revision for each would double the largest
table in this product to record that nothing happened. The current text
lives on the segment where every read path already looks, and this table
is only ever consulted by somebody asking *what changed*.

The cost of that choice is honest and bounded: a transcript edited by a
client that bypassed this module would lose its original. Nothing can,
because `record` is the only writer and `tests/test_transcript_history.py`
fails the build on a second one.

## Why it is not a `JSONField` of versions on the segment

It was considered and rejected. A column holding a list grows without a
ceiling, cannot be indexed, cannot be walked by `rotate_field_keys` (which
reads `*_cipher`/`*key_id` **columns**, and would have skipped every
previous version of every sentence), and makes "the original" a parse away
rather than a row away. A table is the boring answer and the right one.
"""

from __future__ import annotations

from django.db import transaction

from . import encrypted, limits
from .models import RevisionSource, SegmentRevision


class TooManyRevisions(Exception):
    """This segment has been corrected as many times as it may be.

    Refused rather than rotated, because the row that would be dropped to
    make room is revision zero — the machine's original, which is the
    thing §6 actually asked for. Answering the requirement by deleting its
    subject is not an answer.
    """


def history(segment) -> list[dict]:
    """Every version of [segment], oldest first, decrypted.

    Returns `[]` for a segment nobody has edited, which a caller should
    read as *one version, the one on the segment* rather than as *no
    words*. `api/recordings.py` is where that is turned into a payload,
    because deciding what a client sees is the edge's job.
    """
    return [
        {
            "index": one.index,
            "source": one.source,
            "text": encrypted.earlier(one),
            "created_at": one.created_at,
        }
        for one in segment.revisions.all().order_by("index")
    ]


def original(segment) -> str:
    """What the provider said, whatever has happened since.

    The segment's own text where nobody has edited it — which is the same
    sentence, and is why this is one function rather than two call sites
    each remembering the rule.
    """
    first = segment.revisions.filter(index=0).first()
    return encrypted.earlier(first) if first else encrypted.said(segment)


@transaction.atomic
def record(segment, *, text: str, was: str | None = None) -> SegmentRevision:
    """Write [text] as the newest version of [segment], keeping the old.

    [was] is what the segment said **before** this edit, for a caller that
    has already read it; omitted, it is read here. It is a parameter
    because `api/recordings.py` needs the previous text anyway and reading
    an encrypted column twice is a decryption nobody needed.

    Returns the new revision. The caller still writes the segment itself —
    this module does not touch `text_cipher` on the segment, because a
    function that wrote both would be a function with two reasons to be
    called and one of them would eventually be wrong.

    One transaction: revision zero and revision one are written together
    on a first edit, and a half-applied pair would leave a segment whose
    history begins with the correction.
    """
    standing = list(segment.revisions.all().order_by("index"))

    if len(standing) + (0 if standing else 1) >= limits.MAX_SEGMENT_REVISIONS:
        raise TooManyRevisions(segment.pk)

    if not standing:
        # The machine's original, captured at the moment it stops being
        # the current text and not before.
        previous = encrypted.said(segment) if was is None else was
        cipher, key_id = encrypted.write(previous)
        standing = [
            SegmentRevision.objects.create(
                segment=segment,
                index=0,
                source=RevisionSource.MACHINE,
                text_cipher=cipher,
                text_key_id=key_id,
            )
        ]

    cipher, key_id = encrypted.write(text)
    return SegmentRevision.objects.create(
        segment=segment,
        index=standing[-1].index + 1,
        source=RevisionSource.PERSON,
        text_cipher=cipher,
        text_key_id=key_id,
    )

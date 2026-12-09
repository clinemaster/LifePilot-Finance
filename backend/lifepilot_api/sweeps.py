"""Looking for things that have become true, and saying them once.

Phase 2 Stage 8. A document that is running out of time and a reminder
somebody set on a note both deserve a notice, and decision **D68** says
they go *through the existing notification pipeline* rather than through
anything new: the same inbox, the same preferences, the same quiet
wording, the same keys.

## Why this module exists at all, and why it is here

The pipeline lives in the engine (`lifepilot.notifications` writes the
sentence, `lifepilot.services.record_notices` writes the row), and Rule 3
keeps the engine unable to import Django. Documents and notes are Django
tables. So something has to stand between them, and that something cannot
live in either app:

- not in `wallet`, because it reads `notes` as well;
- not in `notes`, for the same reason;
- not in `api`, because it is not HTTP — a management command and a
  background job both run it with no request in sight.

`lifepilot_api/` is where this project already keeps what two feature apps
both need and neither owns: `storage.py`, `database.py`, `fieldcrypt.py`,
`ownership.py`.

## What it does and does not decide

It decides **nothing**. Whether a document is close enough to its expiry
to be worth mentioning is `wallet.expiry`'s answer, how a reminder's state
reads is `notes.reminders`', the sentence is `lifepilot.notifications`',
and whether the user wants to hear it at all is
`services.record_notices`'. This module reads two tables, asks those four
questions, and writes down the answers.

## Once, and not twice

Three separate mechanisms, because they stop three different duplicates:

1. **The notice key.** `document_expiry:7:expiring` is the same key on
   every sweep, so a licence inside its window for a month produces one
   notice rather than thirty. Crossing into `expired` is a different key,
   because that is a different thing to tell somebody.
2. **`Note.reminded_at`.** Set when a note's notice is written, which
   takes the note out of the next sweep's query *and* takes the phone's
   alarm away — the app only schedules an alarm for a reminder whose state
   still `wantsAnAlarm`, and `sent` does not.
3. **The app not ringing for it.** A note reminder has already rung on the
   phone (decision **D138**), so the app raises no local notification for
   this kind when the sync hands it back. That is risk **R45**, closed
   there rather than here, because the alarm is the app's.
"""

from __future__ import annotations

from datetime import date as Date
from datetime import datetime

from django.db.models import Q
from django.utils import timezone
from lifepilot import notifications, services
from notes.models import Note
from wallet import expiry
from wallet.models import Document

#: How many of each to look at in one sweep.
#:
#: A person has tens of documents and tens of live reminders, so this is
#: not a page size — it is a ceiling on how much work one sweep can do if
#: something has gone wrong. A loop that would write five hundred notices
#: is a bug, and a notice storm is the worst possible way to find out.
LIMIT = 100


def documents_due(owner, *, today: Date):
    """A notice for every document worth mentioning, newest expiry first.

    Two things are mentioned: a document inside its own reminder window,
    and one that has expired. The window is **per document** — thirty days
    for a licence, a year for a passport, because the person holding them
    knows which — so the query cannot filter on one date and the decision
    is `expiry.state_of`'s, per row.

    The outer bound is the longest window the product allows, which is
    what keeps this from reading somebody's whole wallet to find the three
    documents that matter.
    """
    horizon = today + _days(expiry.MAX_REMIND_DAYS)

    rows = (
        Document.objects.owned_by(owner)
        .filter(deleted_at__isnull=True, expires_on__isnull=False)
        .filter(expires_on__lte=horizon)
        .order_by("expires_on", "id")[:LIMIT]
    )

    for document in rows:
        state = expiry.state_of(
            document.expires_on,
            today=today,
            remind_days_before=document.remind_days_before,
        )
        # `valid` is most of a wallet and is not news. `unknown` cannot
        # happen here — the query excludes a document with no date — and
        # is skipped rather than relied upon.
        if state not in (expiry.EXPIRING_SOON, expiry.EXPIRED):
            continue

        notice = notifications.document_expiry_notice(
            document_id=document.pk,
            title=document.title,
            kind=document.kind,
            days=expiry.days_until(document.expires_on, today=today),
        )
        if notice is not None:
            yield notice


def notes_due(owner, *, now: datetime):
    """A notice for every note whose reminder has arrived and not gone out.

    `reminded_at IS NULL` is the half of *once* that lives in the row: a
    note is picked up by one sweep and never by another, which is also
    what takes the phone's alarm away.
    """
    rows = (
        Note.objects.owned_by(owner)
        .filter(deleted_at__isnull=True, reminded_at__isnull=True)
        .filter(remind_at__isnull=False, remind_at__lte=now)
        .order_by("remind_at", "id")[:LIMIT]
    )

    for note in rows:
        yield note, notifications.note_reminder_notice(
            note_id=note.pk,
            title=note.title or note.body[:60],
            # The reminder's own moment keys the notice, so moving a
            # reminder makes a new one — a moved reminder is a new
            # request — and sweeping twice makes none.
            at=note.remind_at.isoformat(timespec="seconds"),
        )


def run(conn, owner, *, today: Date | None = None, now: datetime | None = None):
    """Sweep both, write what is wanted, and report what was written.

    [conn] is a ledger connection, because the notices live in the
    engine's tables. [owner] is the account — required, like every other
    read in this project.

    Returns the rows written, in the shape the notifications endpoint
    returns: the caller is either an HTTP view handing them to an app or a
    job counting them.
    """
    moment = now or timezone.now()
    day = today or moment.date()

    written = services.record_notices(
        conn, documents_due(owner, today=day), owner_id=owner.pk
    )

    # Notes are written one at a time, because each one that goes out has
    # to be marked — and marking them all after the fact would mark the
    # ones a switched-off channel never wrote.
    for note, notice in notes_due(owner, now=moment):
        for row in services.record_notices(conn, [notice], owner_id=owner.pk):
            written.append(row)
            _mark_reminded(note, moment)

    return written


def _mark_reminded(note: Note, moment: datetime) -> None:
    """Say that this note's reminder has gone out.

    A conditional `UPDATE`, which is this project's race-safe primitive
    (`jobs.queue.claim`, the share view counter): two sweeps running at
    once — a job and a sync, which is exactly what this stage makes
    possible — would otherwise both write the notice. One of them loses
    the `UPDATE`, and the notice's own key stops the second row anyway, so
    this is the belt to that braces.
    """
    Note.objects.owned_by(note.owner_id).filter(
        pk=note.pk, reminded_at__isnull=True
    ).update(reminded_at=moment)


def accounts_with_anything_due(*, today: Date, now: datetime):
    """Which accounts a scheduled sweep need look at.

    For the management command, so that a nightly run over a thousand
    accounts touches the ledger once per account that has something rather
    than once per account.

    Deliberately **across accounts** and deliberately saying so: this is
    the worker's business and not an account's, which is the one case
    `ownership.across_accounts` exists for.
    """
    horizon = today + _days(expiry.MAX_REMIND_DAYS)

    owners = set(
        Document.across_accounts.filter(
            deleted_at__isnull=True,
            expires_on__isnull=False,
            expires_on__lte=horizon,
        ).values_list("owner_id", flat=True)
    )
    owners |= set(
        Note.across_accounts.filter(
            Q(deleted_at__isnull=True)
            & Q(reminded_at__isnull=True)
            & Q(remind_at__isnull=False)
            & Q(remind_at__lte=now)
        ).values_list("owner_id", flat=True)
    )
    return sorted(owners)


def _days(count: int):
    from datetime import timedelta

    return timedelta(days=count)

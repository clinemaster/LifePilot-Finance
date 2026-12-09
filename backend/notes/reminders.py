"""When a note may ask to be looked at again.

Framework-free, decision D67, and small on purpose: a reminder is one
timestamp and two rules about it. What *happens* when one comes due is
Stage 8's — the notification pipeline, decision D68 — and nothing here
knows anything about delivery.

## "Now" is an argument

Every function takes `now` rather than reading a clock, the same discipline
`wallet/expiry.py` and the reporting layer use. A reminder set for "today at
six" is somebody's six, and a server deciding whether that has passed has to
be told which moment it is comparing against.
"""

from __future__ import annotations

from datetime import datetime, timedelta

from . import limits

#: The codes a bad reminder is refused with, worded at the edge.
IN_THE_PAST = "notes.reminder.past"
TOO_FAR = "notes.reminder.too_far"

#: How much lateness is not worth refusing.
#:
#: A client composes a reminder, the user taps save, the request crosses a
#: slow network: "in one minute" can arrive a few seconds after the moment
#: it names. Refusing that would be technically right and useless, so a
#: reminder is allowed to be slightly past — it simply fires at once.
GRACE = timedelta(minutes=2)


def refuse(when: datetime | None, *, now: datetime) -> str | None:
    """The code this reminder should be refused with, or None.

    `None` for [when] is not a refusal: it is a note with no reminder,
    which is most notes.
    """
    if when is None:
        return None
    if when < now - GRACE:
        return IN_THE_PAST
    if when > now + timedelta(days=limits.MAX_REMINDER_DAYS):
        return TOO_FAR
    return None


#: What a reminder is, as a client shows it.
#:
#: Four states rather than a date and some arithmetic in the app, for the
#: reason `wallet.expiry` gives: a client comparing a timestamp against its
#: own clock is a client that disagrees with the server about whether a
#: reminder has arrived.
NONE = "none"
SCHEDULED = "scheduled"
DUE = "due"
SENT = "sent"

STATES = (NONE, SCHEDULED, DUE, SENT)


def state_of(
    when: datetime | None, reminded_at: datetime | None, *, now: datetime
) -> str:
    """Which of the four [when] is in.

    `SENT` wins over `DUE`: a reminder that has already gone out is not
    still waiting to, and a client showing both would nag about something
    it has already said.
    """
    if when is None:
        return NONE
    if reminded_at is not None:
        return SENT
    return DUE if when <= now else SCHEDULED


def is_due(when: datetime | None, *, now: datetime) -> bool:
    """Whether [when] has arrived.

    What Stage 8's sweep will ask. Here now so that the rule and the thing
    that refuses it live together rather than one being invented later next
    to the sweep.
    """
    return when is not None and when <= now


def days_until(when: datetime | None, *, now: datetime) -> int | None:
    """Whole days from [now] until [when]. None when there is no reminder.

    Negative once it has passed, the same convention
    `wallet.expiry.days_until` uses — one less field for a client to get the
    sign of.
    """
    if when is None:
        return None
    return (when - now).days

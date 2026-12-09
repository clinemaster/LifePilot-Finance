"""No recording exists without somebody having said yes to it.

Phase 2 Stage 9. The directive on Module C is explicit: recording must be
*transparent and user-initiated, with clear indicators and consent notices;
no covert recording*. The inspection's §8.6 turned that into four things
rather than a checkbox, and this module is the first of them:

1. **`consent_acknowledged_at` is `NOT NULL` on `recording`.** The API
   cannot create a recording without it. *A schema constraint outlives a UI
   intention* — which is the whole argument for this file existing at all
   rather than the check living in a view.
2. A persistent recording indicator while capture is live (Stage 11).
3. A consent notice before the first recording, in both languages, saying
   what is captured, where it goes, who can hear it and how to delete it
   (Stage 11).
4. **No background start, no scheduled start, and no API that begins a
   recording.** Capture starts from a tap and from nowhere else.

The fourth is an absence, and absences need guarding rather than
implementing: there is no endpoint in `api/recordings.py` that starts
capture, and there must never be one. `POST /recordings/` registers a
recording the **phone has already made** or is making; the microphone is
never opened by a request.

## Why the server stamps the time

The client sends `consent_acknowledged: true` — a flag, not a timestamp.

A client-supplied time would let a recording claim that consent was given
last March, and the one thing this column exists to be is evidence. It is
worth nothing if the party being evidenced writes it. So the server stamps
`now`, exactly as it does for every other audit-shaped time in this
product, and a client that sends its own is told to send the flag instead.

## What this module is not

It is not the consent *notice*. The words somebody reads before their first
recording are the app's, in both languages, like every other sentence a
user sees (`docs/LOCALIZATION.md`). This is the rule that the notice was
acknowledged, and nothing about what it said.

No Django here — decision D67's division. A flag, a clock, and a datetime.
"""

from __future__ import annotations

from datetime import datetime


class ConsentRequired(Exception):
    """A recording was asked for without an acknowledgement.

    Carries a refusal code rather than a sentence, because a rule is
    enforced once and worded twice: the edge turns this into English or
    Kiswahili (`backend/api/errors.py`).
    """

    code = "meetings.consent.required"
    field = "consent_acknowledged"


#: The one word a client may send instead of a JSON `true`.
#:
#: Because a form-encoded client's booleans arrive as strings, and refusing
#: that would be refusing consent somebody actually gave. Matched
#: case-insensitively and stripped, which covers every spelling of it a
#: client produces.
_YES = "true"


def given(acknowledged: object) -> bool:
    """Whether [acknowledged] is somebody saying yes.

    Three things this is deliberately not, each of which was a bug worth
    not having:

    **Not `bool(acknowledged)`.** The string `"false"` is truthy in
    Python, and a client that sent it would have its user recorded having
    declined — the exact failure this module exists to make impossible.

    **Not `acknowledged in (True, "true")`.** `1 == True` in Python, so a
    membership test reads the integer `1` as consent. A client sending `1`
    is a client whose author assumed something about this field, and the
    whole point here is that nothing is assumed: a flag means yes when it
    says yes. *(Caught by `tests/test_meetings.py`, which lists `1` among
    the things that are not consent.)*

    **Not a truthiness check on the string either.** `"yes"`, `"maybe"`
    and `"1"` are all refused, because the one thing a person acknowledges
    is a notice, and a client that cannot send `true` for that has not
    been written against this contract.
    """
    if acknowledged is True:
        return True
    return isinstance(acknowledged, str) and acknowledged.strip().lower() == _YES


def stamp(acknowledged: object, *, now: datetime) -> datetime:
    """The moment consent was acknowledged, or refuse.

    [now] is passed rather than read, so that this is a function of its
    arguments and a test can say what time it is. [acknowledged] is the
    client's flag.

    Returns the time **the server** observed the acknowledgement. There is
    deliberately no way for a caller to supply one.
    """
    if not given(acknowledged):
        raise ConsentRequired()
    return now

"""How long a document has left, decided on the server.

Rule 1, generalised by `RELEASE_1_PHASE_1_REVIEW.md` §14.1: *if a number,
count, percentage or status appears on a Flutter screen, server code produced
it.* The money heuristic extends — **a Dart file subtracting two dates to
colour an expiry badge is the same defect as one adding two `*Cents`
values**, and this module is why it never has to.

So `days_until_expiry` and `expiry_state` come down the wire computed, and
the app's only job is to pick a colour for a state it was handed.

## Framework-free

No Django, no HTTP, no model import — decision D67. The whole of expiry is
three dates and an integer, and keeping it here means the awkward cases can
be tested as a table rather than through a database and a view.

## The awkward cases, which are most of them

- **No expiry date at all.** A birth certificate does not expire. `None` is
  not "expired" and not "expiring soon"; it is a document with nothing to
  say, and a client must not sort it to the top of a list of things to
  renew.
- **Today.** A licence that expires today is still valid today — that is
  what an expiry date means on a card — so the boundary is `>= 0` days, not
  `> 0`.
- **The window is per document.** `remind_days_before` lives on the row
  because thirty days is right for a licence and a year is right for a
  passport, and the person who holds them knows which.
- **"Today" is the user's day, not the server's.** A phone in Dar es Salaam
  just past midnight is on tomorrow's date relative to UTC, and a document
  that expires "today" for them must not read as expiring tomorrow. Every
  function here takes `today` rather than reading a clock, the same
  discipline the reporting layer uses.
"""

from __future__ import annotations

from datetime import date as Date

#: A document with nothing to say about expiry.
UNKNOWN = "unknown"

#: Still good.
VALID = "valid"

#: Inside its reminder window.
EXPIRING_SOON = "expiring_soon"

#: The date has passed.
EXPIRED = "expired"

STATES: tuple[str, ...] = (UNKNOWN, VALID, EXPIRING_SOON, EXPIRED)

#: How long before expiry a document starts asking to be renewed, when the
#: row does not say.
#:
#: Thirty days is long enough to book an appointment at a government office
#: and short enough that a notice is still about something.
DEFAULT_REMIND_DAYS = 30

#: The longest reminder window a client may ask for.
#:
#: Two years, because a passport is the case that justifies a long one and
#: nothing justifies longer. A ceiling at all is what stops a window so wide
#: that every document is permanently "expiring soon", which is the same as
#: no warning.
MAX_REMIND_DAYS = 730


def days_until(expires_on: Date | None, *, today: Date) -> int | None:
    """Whole days from [today] until [expires_on]. None if it never expires.

    Negative once the date has passed, which is what lets a client say "47
    days ago" without a second field telling it which way round the number
    goes — the same reason a transaction's amount keeps its sign.
    """
    if expires_on is None:
        return None
    return (expires_on - today).days


def state_of(
    expires_on: Date | None,
    *,
    today: Date,
    remind_days_before: int = DEFAULT_REMIND_DAYS,
) -> str:
    """Which of the four states [expires_on] is in.

    A state rather than a number, because a client that compared a number
    against a threshold would be holding a copy of this rule, and the two
    would eventually disagree about a badge the user is looking at.
    """
    remaining = days_until(expires_on, today=today)
    if remaining is None:
        return UNKNOWN
    if remaining < 0:
        return EXPIRED
    # `<=` so that a document expiring exactly at the edge of its window is
    # inside it. A reminder that starts a day late is a reminder that starts
    # the day after the one the user chose.
    if remaining <= valid_window(remind_days_before):
        return EXPIRING_SOON
    return VALID


def valid_window(remind_days_before: int | None) -> int:
    """A reminder window, clamped to something that can mean anything.

    Clamped rather than refused: a window is a preference, and refusing a
    document because somebody typed 5,000 would be stopping them filing a
    passport over a reminder they can change afterwards. The refusal that
    does exist is on the *write* — see `api/documents.py` — so a client is
    told; this is the read path and it has a row in front of it.
    """
    if remind_days_before is None:
        return DEFAULT_REMIND_DAYS
    try:
        window = int(remind_days_before)
    except (TypeError, ValueError):
        return DEFAULT_REMIND_DAYS
    return max(0, min(window, MAX_REMIND_DAYS))


def is_expiring_within(
    expires_on: Date | None, days: int, *, today: Date
) -> bool:
    """Whether [expires_on] falls in the next [days], or has already passed.

    What `?expiring_within_days=` filters on. **Already-expired documents
    are included**, deliberately: somebody asking "what needs renewing in the
    next 30 days" wants the licence that expired last week more than the one
    expiring next month, and a filter that hid it would be answering a
    narrower question than the one asked.
    """
    remaining = days_until(expires_on, today=today)
    if remaining is None:
        return False
    return remaining <= max(0, int(days))


def issued_before_expiry(issued_on: Date | None, expires_on: Date | None) -> bool:
    """Whether the two dates on a card are the right way round.

    Equal dates are allowed: a one-day permit is a real thing, and refusing
    it would be this module inventing a rule about documents rather than
    checking one.
    """
    if issued_on is None or expires_on is None:
        return True
    return issued_on <= expires_on

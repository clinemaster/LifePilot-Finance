"""Letting somebody else see one document, for a while.

Phase 2 Stage 4, and the one feature in this product that **deliberately gives
a third party access**. `RELEASE_1_PHASE_1_REVIEW.md` §11.5 calls it *"the
security-bearing part of Smart Wallet"* for that reason, and everything here
is one of the constraints it listed.

Framework-free, like `kinds` and `expiry`: what a token is, how long a share
may live, and whether one is still good are rules, and they are worth testing
as a table rather than through a view.

## The token is never stored

`new_token` returns a token and its hash. The **hash** goes in the row; the
token is returned to the owner once, at creation, and this server can never
produce it again. A listing shows metadata and never the token, because a
listing is a thing that gets logged, cached and screenshotted.

That is the same shape as a password reset link and for the same reason: a
database dump must not be a set of working share links.

### Why a plain SHA-256 and not a password hash

Because a share token is not a password. `secrets.token_urlsafe(32)` is 256
bits of randomness, so there is nothing to guess and nothing to brute-force —
the attacker's problem is the key space, not the hash's speed. bcrypt or
Argon2 exist to make *low-entropy* secrets expensive to try, and using one
here would buy nothing while making every resolution slower.

What matters instead is that the comparison is constant-time, which is why
resolution looks a hash up rather than fetching a row and comparing strings.

## Expiry is mandatory and capped

There is **no permanent share**. A caller must say how long, and the server
decides the ceiling: `MAX_HOURS` is a week, which is long enough to show a
landlord a licence and short enough that a link forgotten in a chat thread
stops working.

## Every dead share is dead in the same way

Expired, revoked, view-exhausted and never-existed all have to be
indistinguishable from outside — *"different responses let someone enumerate
which tokens were once real"*. `state_of` names them for the **owner**, who
is entitled to know which of their links is which; the public endpoint
collapses all four into one 404 and says nothing else.
"""

from __future__ import annotations

import hashlib
import secrets
from datetime import datetime, timedelta

#: How many random bytes a token carries.
#:
#: 32 bytes is 256 bits, which is past the point where guessing is a strategy.
#: `token_urlsafe` renders it as about 43 characters — long enough to be
#: obviously a secret and short enough to survive being pasted.
TOKEN_BYTES = 32

#: The longest a share may live, in hours.
#:
#: A week. The case that justifies a long one is showing a document to an
#: office that will take days to look at it; nothing justifies a month, and a
#: link that outlives the reason it was made is the thing expiry is for.
MAX_HOURS = 24 * 7

#: The shortest. An hour, because a share created for "now" is still read
#: twenty minutes later, and a five-minute link would be a support request.
MIN_HOURS = 1

#: What a share may be, for its owner. The public endpoint sees one 404.
ACTIVE = "active"
EXPIRED = "expired"
REVOKED = "revoked"
EXHAUSTED = "exhausted"

STATES = (ACTIVE, EXPIRED, REVOKED, EXHAUSTED)


def new_token() -> tuple[str, str]:
    """A fresh token and its hash. Returns `(token, token_hash)`.

    The only place a token is made. The caller shows the first value to the
    owner once and stores the second — and nothing anywhere can go back from
    the second to the first, which is the point.
    """
    token = secrets.token_urlsafe(TOKEN_BYTES)
    return token, hash_token(token)


def hash_token(token: str) -> str:
    """The stored form of [token].

    SHA-256 over the token's bytes, hex. See the module docstring for why a
    password hash would be the wrong tool rather than a stronger one.
    """
    return hashlib.sha256(str(token).encode("utf-8")).hexdigest()


def valid_hours(hours: object) -> int | None:
    """[hours] if a share may live that long, else None.

    None rather than a clamp, because this is the **write** path and a
    caller asking for a year should be told rather than quietly given a
    week: a share's lifetime is a decision the person sharing is making
    about somebody else's access to their identity document.
    """
    try:
        asked = int(hours)
    except (TypeError, ValueError):
        return None
    if asked < MIN_HOURS or asked > MAX_HOURS:
        return None
    return asked


def valid_views(views: object) -> int | None:
    """A view cap, or None for "no cap".

    A cap of zero is not a share, and a negative one is a mistake; both are
    refused by the caller rather than normalised here, so the person gets
    told. `None` means unlimited within the lifetime, which is the ordinary
    case — most people share a document once and let it expire.
    """
    if views is None or views == "":
        return None
    try:
        asked = int(views)
    except (TypeError, ValueError):
        return 0  # invalid, and the caller refuses a zero
    return asked


def expires_at(*, now: datetime, hours: int) -> datetime:
    return now + timedelta(hours=int(hours))


def state_of(
    *,
    now: datetime,
    expires: datetime,
    revoked: datetime | None,
    views: int,
    max_views: int | None,
) -> str:
    """Which of the four states a share is in, for its owner.

    Order matters and is the honest one for a reader: **revoked first**,
    because somebody who revoked a link wants to see that they did, even if
    it has since also expired. Then expiry, then the view cap.
    """
    if revoked is not None:
        return REVOKED
    if now >= expires:
        return EXPIRED
    if max_views is not None and views >= max_views:
        return EXHAUSTED
    return ACTIVE


def is_usable(**kwargs) -> bool:
    """Whether a share would resolve. One question, one answer."""
    return state_of(**kwargs) == ACTIVE


def views_left(views: int, max_views: int | None) -> int | None:
    """How many opens remain, or None for uncapped.

    Never negative: a share that somehow went past its cap has none left,
    which is the only useful thing to say about it.
    """
    if max_views is None:
        return None
    return max(0, int(max_views) - int(views))

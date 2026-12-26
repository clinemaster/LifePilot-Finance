"""How often one caller may ask, across the whole API.

## Why this exists

Until this module there was **no** `DEFAULT_THROTTLE_CLASSES`. Two views
opted in — `voice` and `assistant`, because both can cost money per
request — and every other endpoint was unthrottled. That was tolerable for
one authenticated account on a home server, and it stops being tolerable
the moment this service grows an upload path and an *unauthenticated* share
endpoint (`RELEASE_1_PHASE_1_REVIEW.md` §11.8, finding A8).

So there is now a floor under everything, and the per-view ceilings stay
where they are. A view that needs to be stricter still says so.

## What the rate is for

Not to ration a person. 180 requests a minute is far more than anyone
produces by using the app — a dashboard load is half a dozen — so the
limit a human notices is none. What it bounds is a loop in a client, or a
stolen credential being drained, or a scraper walking somebody's ledger:
all three look like hundreds of requests a minute and nothing else does.

`LIFEPILOT_DEFAULT_RATE` is a setting so a deployment can lower it, which
is the direction it would ever want to move.

## Keyed by the account, not by the row id

Like the two throttles that came before it, and for the reason they chose:
the email is stable across a database restore, where a primary key is not.
It is hashed into the cache key because a cache backend is not a place to
leave somebody's address lying around.

An unauthenticated caller — `/health/`, and the share endpoint when Smart
Wallet adds it — has no account, so it falls back to the request's address.
That is the only key available for a caller with no identity, and it is the
one the share endpoint will want.

## Why the address is `REMOTE_ADDR` and not DRF's `get_ident`

Because `get_ident` would make the anonymous throttle **bypassable**, which
is the opposite of the point. With `NUM_PROXIES` unset — and it is unset
here, because no deployment has described its proxy yet — DRF returns the
caller's own `X-Forwarded-For` header verbatim when one is present. A header
is whatever the client said, so anyone rotating it gets a fresh bucket per
request and no limit at all.

That is the same reasoning `audit.trail.address_of` already applies to the
same header, and the two should agree: a deployment behind a proxy has to say
so explicitly, and until it does, the socket's address is the only address
worth believing.

The cost of being wrong this way is that every anonymous caller behind one
proxy shares a bucket, which over-throttles. The cost of being wrong the
other way is that the strictest throttle in the product — the one in front of
a public share link — does nothing. Over-throttling is the failure to prefer.

## A note on the other two throttles

`api.voice.VoiceExtractionThrottle` and
`api.assistant_views.AssistantThrottle` each carry their own copy of the
cache-key logic below, written before there was a shared home for it.
Neither is changed here: they work, they are covered by their own tests,
and rewriting working code was not in this stage's scope. `account_ident`
is where they should both point when one of them is next touched.
"""

from __future__ import annotations

import hashlib

from rest_framework.throttling import UserRateThrottle


def account_ident(request) -> str | None:
    """A stable, non-identifying key for the calling account, or None.

    None rather than an empty string, so a caller has to decide what to do
    about an unauthenticated request instead of silently sharing one cache
    bucket named `""` between every anonymous caller in the world.
    """
    user = getattr(request, "user", None)
    identity = getattr(user, "email", "") if user else ""
    if not identity:
        return None
    return hashlib.sha256(identity.encode("utf-8")).hexdigest()[:16]


def source_address(request) -> str:
    """The caller's address, as far as it can be trusted.

    `REMOTE_ADDR` only, for the reason in the module docstring: every other
    candidate is a header, and a header is whatever the client said.
    """
    return (request.META.get("REMOTE_ADDR") or "").strip() or "unknown"


class AccountScopedThrottle(UserRateThrottle):
    """Counts per account, and per address for a caller without one.

    The base class for any throttle in this service. Subclasses set
    `scope` and add the matching entry to `DEFAULT_THROTTLE_RATES`.
    """

    def get_cache_key(self, request, view):
        ident = account_ident(request) or source_address(request)
        return self.cache_format % {"scope": self.scope, "ident": ident}


class AccountRateThrottle(AccountScopedThrottle):
    """The floor under every endpoint. Configured by `LIFEPILOT_DEFAULT_RATE`."""

    scope = "account"


class LiveSessionThrottle(AccountScopedThrottle):
    """Minting a key to stream a meeting with.

    Release 2 Phase M. Tighter than the floor, because this is the one
    endpoint in the product that hands out a **provider credential**:
    every other expensive operation spends an allowance and this spends an
    allowance *and* issues something a client holds afterwards.

    The daily allowance (`LIFEPILOT_LIVE_DAILY_LIMIT`) is the cost
    ceiling; this is the burst one. Two different questions — *how much
    may this account spend today* and *how fast may it ask* — and a
    client looping on a failed mint is the second without being the first.
    """

    scope = "live"


class SpeechSessionThrottle(AccountScopedThrottle):
    """Minting a credential for the shared speech engine.

    Phase 1 of the shared speech engine. `LiveSessionThrottle`'s argument
    exactly — this is the second endpoint in the product that hands out a
    provider credential — with its own scope rather than sharing `live`,
    because §6 says a dictation and a meeting are not the same request and
    a shared bucket would let somebody dictating steadily starve their own
    ability to start a meeting.

    Configured by `LIFEPILOT_SPEECH_RATE`, which is higher than the live
    meeting's: several dictations in a row is somebody using the feature,
    where six meetings in a minute is not.
    """

    scope = "speech"

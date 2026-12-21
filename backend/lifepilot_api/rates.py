"""Where an exchange rate comes from.

Release 2 Phase L, §5. The **seventh** provider seam, shaped like the six
before it on purpose: a Protocol, named classes, a `PROVIDERS` map, and a
`provider()` factory that fails loudly rather than quietly falling back.
The point of a seam is that the next one is recognisable.

## What §5 asked for, and what was already there

> Live exchange-rate retrieval. Historical exchange-rate retrieval.
> Manual exchange-rate entry where necessary. Exchange-rate caching.
> Exchange-rate source identification. Effective date and timestamp.
> Exchange-rate history.

Six of those seven have existed since Release 2 Phase J. `exchange_rates`
is append-only and effective-dated, so history and historical retrieval
are what the table *is*; `created_at` is the timestamp; manual entry is
the only way in today. Phase L added `rate_source` for the sixth.

**Live retrieval is the one that was missing**, and this is the seam for
it. Nothing else in §5 needed building.

## The default fetches nothing, and that is not a stub

`Manual` is the configured provider unless somebody says otherwise, and
it refuses every fetch with `rate.fetch.unavailable`. That is the honest
answer for a deployment with no rate service configured — the same shape
OCR and transcription take when their system binary is absent, saying
*…unavailable* rather than pretending.

§14 says **do not introduce mock exchange rates into production**, and
this is how that is kept: there is no provider in this file that invents
a number. A test may register a fake through `PROVIDERS`; production has
nothing to configure it to.

## Caching is the table, not a cache

§5 asks for caching, and the honest implementation is the one that was
already there: a fetched rate is **written to `exchange_rates`** with its
source and effective date, and every reader goes through
`db.rate_on(...)`, which answers *the newest rate for this pair on or
before this date*. So a second read on the same day costs no network call
and a rate fetched in March is still what a March statement converts at.

A separate cache would be a second place a rate lives, and the first
thing to go out of step is the one nobody watches.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date as Date
from typing import Protocol, runtime_checkable

from django.conf import settings

from lifepilot import refusals


class RateUnavailable(refusals.Refused):
    """No rate could be fetched.

    Its own class rather than a generic failure, because the remedy
    differs by cause and the sentence has to say which: nothing is
    configured, the service refused, or it has no opinion about this pair.
    A caller can always fall back to asking the user to type one, which is
    why this is never fatal.
    """


@dataclass(frozen=True, slots=True)
class Quote:
    """One rate, as a provider reports it.

    An **integer pair** in each currency's own minor unit, which is
    `exchange.Rate`'s shape and for its reasons: no scale to agree on, no
    special case for a currency with no subunit, and exactly what a
    bureau's board says. A provider that has a float converts it here,
    where the rounding is visible, rather than in the engine.
    """

    source: str
    target: str
    from_minor: int
    to_minor: int

    #: The day the rate applies to, which a provider may answer with a
    #: date other than the one asked for — a Sunday has no fixing, and a
    #: rate stamped with the day it was actually quoted for is checkable
    #: where one stamped with the day it was requested is not.
    effective_on: Date

    #: Which service said so, stored on the row as `rate_source`. §5's
    #: *exchange-rate source identification*: a figure somebody can
    #: question is a figure that says where it came from.
    origin: str


@runtime_checkable
class RateProvider(Protocol):
    """Something that can be asked what a currency was worth.

    One method, deliberately. A provider that also *stored* rates would
    be a second writer against `exchange_rates`, and the engine already
    has one — `services.record_rate` — which validates the pair and keeps
    the append-only rule.
    """

    #: The value of `LIFEPILOT_RATE_PROVIDER` that selects this one, and
    #: what lands in `exchange_rates.rate_source`.
    name: str

    def quote(self, *, source: str, target: str, on: Date) -> Quote:
        """The rate for one pair on one day, or raise `RateUnavailable`."""


class Manual(RateProvider):
    """Rates come from the person, and this fetches nothing.

    The default, and the only provider this product ships. A deployment
    with no rate service configured should **say so** rather than guess:
    an invented rate converts somebody's net worth into a number nobody
    can check, which is the opposite of what §5 asks for in the same
    breath as *exchange-rate source identification*.

    `positions.py` put it plainly in Phase I — *inventing one inside a
    bookkeeping entry would be the worst place in the system to put a
    guess* — and a conversion read is only one step better.
    """

    name = "manual"

    def quote(self, *, source: str, target: str, on: Date) -> Quote:
        raise RateUnavailable(
            "rate", "rate.fetch.unavailable", pair=f"{source}/{target}"
        )


#: Every provider this server can be configured to use.
#:
#: One, and the absence of the others is the point: **no cloud or model
#: provider is implemented in any of the seven seams**, and here that
#: absence is also §14's instruction. A test registers a fake through this
#: map; production has nothing to point at.
PROVIDERS: dict[str, type] = {Manual.name: Manual}


def provider() -> RateProvider:
    """The configured source of rates.

    An unknown name is a configuration mistake and fails **here** rather
    than falling back, which is the rule all seven seams keep: a server
    quietly converting somebody's money with something other than what it
    was told to use is worse than one that says it cannot.
    """
    configured = getattr(settings, "LIFEPILOT_RATE_PROVIDER", Manual.name)
    built = PROVIDERS.get(configured)
    if built is None:
        raise RateUnavailable("rate", "rate.provider.unknown", code=str(configured))
    return built()

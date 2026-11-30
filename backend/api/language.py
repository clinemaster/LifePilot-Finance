"""Which language a request is asking to be answered in.

The app sends `Accept-Language` on every request. Two languages are
understood; anything else falls back to English rather than refusing,
because a header the server does not recognise is not a reason to give
someone no answer.

## What the header decides, and what it does not

It decides the words the *server* writes — the assistant's answers and
its follow-up suggestions.

It does not touch money. An amount is an integer in a currency's minor
units and is formatted by the engine; a shilling reads the same in both
languages, and nothing here converts anything.

It does not decide notification wording either. A notice is written once
and read later, possibly after the user has switched language, so the
server stores the *shape* of the sentence and the app writes the words.
See `docs/NOTIFICATIONS.md`.
"""

from __future__ import annotations

from lifepilot import assistant as brain

#: What the app may ask for.
SUPPORTED = (brain.ENGLISH, brain.SWAHILI)


def requested(request, *, default: str = brain.ENGLISH) -> str:
    """The language this request wants, from its header.

    Parsed loosely on purpose: `sw`, `sw-TZ`, `sw-KE` and a full
    quality-weighted list all mean the same interface. A country
    difference that mattered would be a currency, which the profile
    asks about separately.
    """
    header = request.META.get("HTTP_ACCEPT_LANGUAGE") or ""

    for part in header.split(","):
        # "sw-TZ;q=0.9" -> "sw"
        tag = part.split(";")[0].strip().lower().replace("_", "-")
        if not tag:
            continue
        code = tag.split("-")[0]
        if code in SUPPORTED:
            return code

    return default

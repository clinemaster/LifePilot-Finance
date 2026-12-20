"""Letting `?format=` mean the caller's format and not DRF's renderer.

DRF's `URL_FORMAT_OVERRIDE` is `"format"`, so it reads that query
parameter **before a view runs** and raises **404** for a value that is
not one of its renderers. An endpoint that exports a document therefore
answers *"not found"* to `?format=pdf` — a worse answer than any refusal
it could have given, and one that never reaches the view at all.

## Why this file exists

`minutes_views.py` found this in Phase 2 and fixed it with a private
class. Release 2 Phase K hit the same wall from the other end — the
statement exports — and the rule this project already states applies:
**a thing two features need moves to where both can see it**. That is
`quota.py`'s lesson, where `wallet` held a figure the recorder also
needed and the recorder had to reach into another feature to ask.

Two private copies of a content-negotiation override is how the two come
to disagree about which formats escape negotiation.

## It is per view, deliberately

Turning `URL_FORMAT_OVERRIDE` off globally would change how **every**
endpoint negotiates, including the ones where `?format=json` is a
legitimate request for DRF's own renderer. The views that opt out are
the handful that answer with a raw `HttpResponse` and use no renderer at
all, so there is nothing for negotiation to decide.
"""

from __future__ import annotations

from rest_framework.negotiation import DefaultContentNegotiation


class IgnoreTheFormatQuery(DefaultContentNegotiation):
    """Pick the first renderer and let the view read `?format=` itself.

    Found by `tests/test_api_minutes.py`, which asserted a 400 for five
    formats that are not supported and got a 404 for four of them — and
    again by `tests/test_api_statements.py`, where every export answered
    404 until this was applied.
    """

    def select_renderer(self, request, renderers, format_suffix=None):
        return renderers[0], renderers[0].media_type

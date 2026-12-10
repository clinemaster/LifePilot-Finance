"""The wallet's own ceilings.

What was `wallet/quota.py` until Phase 2 Stage 14, reduced to the part that
is actually the wallet's. *How much an account may store* became a fact
about the account rather than about documents the moment Module C started
storing audio, so it lives in `lifepilot_api/quota.py` now — the same place
every other read that crosses features lives, and for the same reason
`wallet` must not import `meetings`.

What is left is one number, and it belongs here: the most files **one
document** may carry is a rule about a document's shape. Named `limits.py`
to match `notes/limits.py` and `meetings/limits.py`, which are the same kind
of module in the other two apps.

It imports no Django, like `kinds.py` and `expiry.py`, which is decision
D67's division.
"""

from __future__ import annotations

#: The most files one document may carry.
#:
#: From §8.6. Ten is the front and the back of a card, a renewed copy, and
#: room to be untidy. A ceiling at all is what stops one document becoming
#: an album.
MAX_FILES_PER_DOCUMENT = 10

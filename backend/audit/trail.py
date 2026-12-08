"""Recording an event, and reading an account's own trail.

The only two things callers do. Kept separate from `models.py` so a feature
imports a verb rather than a table, and so the rule about *never failing the
request it is auditing* lives in one place.
"""

from __future__ import annotations

import logging

from .models import AuditEntry, Event

log = logging.getLogger(__name__)

#: Events where the caller's address is the point of the entry.
#:
#: Everywhere else it is left out. An address is personal data, and
#: collecting it on every sign-in to no purpose is what strategy §7 asks us
#: not to do. "Somebody opened your shared document" is not an answer
#: without one; "you signed in" is.
ADDRESS_MATTERS = frozenset(
    {Event.SHARE_RESOLVED, Event.SIGN_IN_REFUSED}
)


def address_of(request) -> str | None:
    """The caller's address, as far as it can be trusted.

    `REMOTE_ADDR` only. `X-Forwarded-For` is a header, which means it is
    whatever the client said — trusting it unconditionally lets anyone write
    any address into somebody's audit trail. A deployment behind a proxy has
    to say so explicitly, and that configuration does not exist yet, so the
    honest answer today is the socket's address.
    """
    if request is None:
        return None
    address = (request.META.get("REMOTE_ADDR") or "").strip()
    return address or None


def record(
    event: str,
    *,
    user_id: int,
    target_kind: str = "",
    target_id: object = "",
    request=None,
) -> AuditEntry | None:
    """Write one entry. Never raises.

    ## Why it swallows its own failures

    This is called from inside a request that is doing something else —
    signing in, opening a document — and the audit trail is not what the
    user asked for. A full disk or a locked table must not turn somebody's
    sign-in into a 500: the request succeeding and the entry being missing
    is bad, and both failing is worse.

    The failure is logged, so a server whose audit trail has stopped working
    says so somewhere a person looks.

    `target_id` is coerced to a string because callers hold ints (a row id)
    and the column is text — a share token's id and a document's id are not
    the same kind of number, and a text column stops anybody doing
    arithmetic on them.
    """
    if event not in Event.values:
        # Loud, because an unrecognised event means a caller invented a
        # vocabulary and the trail would have a hole shaped like it.
        raise ValueError(f"unknown audit event: {event!r}")

    try:
        return AuditEntry.objects.create(
            user_id=int(user_id),
            event=event,
            target_kind=target_kind,
            target_id="" if target_id == "" else str(target_id),
            source_address=(
                address_of(request) if event in ADDRESS_MATTERS else None
            ),
        )
    except Exception:
        log.exception("Could not write an audit entry for %s", event)
        return None


def for_owner(user_id: int, *, limit: int = 100):
    """One account's own entries, newest first.

    Scoped like everything else since step 5: an account reads its own
    trail and nobody else's. There is no "all entries" accessor on purpose —
    the one that would be useful to an administrator is the one that would
    be useful to an attacker, and this product has no administrator.
    """
    return list(
        AuditEntry.objects.filter(user_id=int(user_id)).order_by("-at", "-id")[:limit]
    )


def for_target(
    user_id: int, target_kind: str, target_id: object, *, limit: int = 100
):
    """One record's history, within one account's own trail.

    Phase 2 Stage 2, for *"what has happened to this document"*. Scoped by
    the account **as well as** the target, so a caller that guessed somebody
    else's document id learns nothing: the filter would match no rows of
    theirs, which is the same answer as a document that never existed.

    `target_id` is coerced the way `record` coerces it, because the column
    is text and a caller holds an int.
    """
    return list(
        AuditEntry.objects.filter(
            user_id=int(user_id),
            target_kind=target_kind,
            target_id=str(target_id),
        ).order_by("-at", "-id")[:limit]
    )


def forget_everything_for(user_id: int) -> int:
    """Remove an account's entries. Returns how many.

    For account deletion. Strategy §7 promises deletion and an audit trail
    is not an exception to it: keeping a record of somebody after they have
    asked to be forgotten is the thing the promise was about.
    """
    removed, _ = AuditEntry.objects.filter(user_id=int(user_id)).delete()
    return removed

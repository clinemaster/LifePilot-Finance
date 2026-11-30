"""Who is allowed through.

Single-user product, so there is one rule: the caller is the account owner,
or they are not in. The ownership check that a multi-user product would do
per row — "does this transaction belong to you?" — is done once, at the
door, by `authentication.GoogleIDTokenAuthentication` comparing the verified
email against the configured owner.

That is why there is no per-row filtering in the views and no `owner`
column in the schema: there is one account, one ledger, and nobody else to
scope against. If that decision is ever reversed, this is the file that
stops being trivial, and the queryset scoping goes in `views.py` beside it.
"""

from rest_framework import permissions

from lifepilot import refusals


class IsAccountOwner(permissions.BasePermission):
    """The caller is the account owner, or they are not in.

    Returns a bool rather than raising, which is what keeps an
    unauthenticated request a 401 — DRF turns `False` into
    `NotAuthenticated` when there are no credentials and
    `PermissionDenied` when there are. Raising here would make both a
    403 and lose that distinction.

    `message` is therefore English at import time, and translated on the
    way out by `errors._reworded`, which knows this is the only
    permission class in the project and so what a `permission_denied`
    means here.
    """

    message = refusals.written("auth.wrong_account")

    def has_permission(self, request, view) -> bool:
        user = getattr(request, "user", None)
        return bool(user and user.is_authenticated)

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


class IsAccountOwner(permissions.BasePermission):
    message = "This server belongs to another account."

    def has_permission(self, request, view) -> bool:
        user = getattr(request, "user", None)
        return bool(user and user.is_authenticated)

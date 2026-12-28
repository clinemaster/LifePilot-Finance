"""Who is allowed through, and what they are allowed to see.

These are two questions now, and they are answered in two places. Before
step 5 they were one question answered here — "is the caller the owner?" —
because there was one account and one ledger.

## This file answers the narrow question

**Is there a signed-in account?** That is all. `authentication` has already
turned a verified Google token into an `accounts.User` row, so by the time a
view runs, either there is an account or there is not.

Returning a bool rather than raising is what keeps an unauthenticated
request a 401: DRF turns `False` into `NotAuthenticated` when there are no
credentials and `PermissionDenied` when there are. Raising here would make
both a 403 and lose the distinction.

## The engine answers the one that matters

**Which records may this account see?** Not here — and deliberately not in a
queryset filter beside here either, which is where
`RELEASE_1_PHASE_1_REVIEW.md` §5.1 expected it to go.

It is in the engine, because that is the only place it cannot be forgotten
by a new endpoint. Every function in `lifepilot.db`, `lifepilot.reports` and
`lifepilot.services` that touches a stored record takes `owner_id` as a
**required keyword argument** (Rule 5), and every query filters on it. A view
that forgets to say whose data it wants does not return somebody else's — it
raises `TypeError` before it reaches the database.

That is the whole argument for the required argument over a filter applied
here: a filter has to be remembered once per endpoint, and forgetting it is
silent. A required argument is remembered by the interpreter.

## What is still missing, and where

Nothing in this file is the registration gate. Who may *have* an account is
`authentication.permitted_to_sign_in`, which reads `LIFEPILOT_REGISTRATION`
— `owner` (the default: one address) or `open` (any verified Google
account). This file is about what a signed-in caller may *reach*, and the
answer does not change between those two: every record is scoped to its
owner either way.
"""

from rest_framework import permissions

from lifepilot import refusals


class IsAccountOwner(permissions.BasePermission):
    """There is a signed-in account.

    The name is older than the rule it enforces: it dates from when being
    signed in and being *the* owner were the same thing. It is kept because
    `settings.REST_FRAMEWORK`, `api.errors` and the auth tests all name it,
    and a rename would be churn in three places for no change in behaviour.
    What it checks is in the class docstring above, not in its name.
    """

    message = refusals.written("auth.wrong_account")

    def has_permission(self, request, view) -> bool:
        user = getattr(request, "user", None)
        return bool(user and user.is_authenticated)

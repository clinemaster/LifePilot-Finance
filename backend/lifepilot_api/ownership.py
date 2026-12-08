"""Rule 5, for tables Django owns.

## The problem this exists to solve

In the engine, ownership is a **required keyword argument**: every function in
`lifepilot.db`, `lifepilot.reports` and `lifepilot.services` that touches a
stored record takes `owner_id`, and a caller that forgets it gets a
`TypeError` before a query is built. That is why Rule 5 is worth having — it
is enforced by the interpreter, across 1,392 tests, and cannot be forgotten by
an endpoint written next year.

**The ORM has no equivalent.** `Document.objects.filter(id=pk)` with the owner
forgotten compiles, runs, and returns somebody else's identity document.
Nothing raises. No test about that endpoint fails. It is the exact failure mode
Rule 5 was written to remove, reintroduced by the only part of the system that
could not obey it — which is why
`RELEASE_1_PHASE_2_INSPECTION.md` §8.1 calls it the most important design point
in that document, and risk R20.

## What this does about it

`OwnedManager` has **no unscoped accessor**. `Model.objects.filter(...)` does
not return an empty queryset or a scoped one; it raises `UnscopedQuery`. The
only ways to reach rows are:

    ProcessingJob.objects.owned_by(user)          # read
    ProcessingJob.objects.create_for(user, ...)   # write
    ProcessingJob.across_accounts.filter(...)     # deliberate, and visible

So forgetting the owner is as loud in the ORM as it is in the engine: not a
quiet leak, but a stack trace in the first test that runs the code.

## Why there is an escape hatch at all

Because some work genuinely crosses accounts and pretending otherwise would
just push it somewhere worse. A job worker claims the oldest queued job
belonging to **anybody** — that is its whole function. An account purge
deletes rows the account can no longer see. A deployment check counts rows
that belong to nobody.

`across_accounts` is that path, and it is named to be noticed. It appears in a
diff, it appears in a grep, and a reviewer seeing it asks why — which is the
most a convention can do for work that has to happen. What it must never be is
the *obvious* way to write a query, and `objects` raising is what stops that.

## What a model using this must declare

    objects = OwnedManager()
    across_accounts = models.Manager()

    class Meta:
        base_manager_name = "across_accounts"
        default_manager_name = "across_accounts"

Both Meta lines are required, and the second one is the easy one to miss.
`base_manager_name` is what `refresh_from_db` and the deletion collector use;
`default_manager_name` is what a **related accessor** is built from, and
without it `user.jobs.all()` inherits `OwnedManager.get_queryset` and raises —
absurd for an accessor that is scoped to one user by construction. Both were
found by a smoke test rather than by reading Django's source, which is worth
admitting here so the next model does not have to find them the same way.

Django's internals reaching rows is not the leak this guards against;
application code doing it by accident is, and `Model.objects` still refuses
that.

## What this is not

Not a permission system, and not a substitute for checking that the record a
request named belongs to the caller. `owned_by(user).get(pk=...)` raising
`DoesNotExist` **is** that check, and the view turns it into a 404 — never a
403, which would confirm the record exists.
"""

from __future__ import annotations

from django.db import models


class UnscopedQuery(Exception):
    """A query that did not say whose records it wanted.

    Raised rather than answered. An empty result would be worse: a caller
    would read it as "this account has nothing", and a caller who did
    remember the owner would see no difference between the two code paths.
    """


def owner_pk(owner: object) -> int:
    """The account id for [owner], which may be a user or an id.

    Accepting both is deliberate: a view holds `request.user` and a job
    holds the id it stored. Rejecting one of them would push a `.pk` or an
    `int()` to every call site, which is the kind of noise that gets
    worked around rather than followed.
    """
    if owner is None:
        raise UnscopedQuery("a query needs an owner; None is not one")

    value = getattr(owner, "pk", owner)
    try:
        identity = int(value)
    except (TypeError, ValueError):
        raise UnscopedQuery(f"not an account: {owner!r}") from None

    if identity <= 0:
        # Mirrors `lifepilot.db.validated_owner`: zero is the sentinel
        # migration v9 wrote into rows belonging to nobody, and a query
        # scoped to it would return exactly those.
        raise UnscopedQuery(f"not an account id: {identity}")
    return identity


class OwnedManager(models.Manager):
    """A manager with no way to read rows without naming an owner.

    Set `owner_field` on a subclass if the foreign key is not called
    `owner`.
    """

    #: The field holding the account. A string rather than the field
    #: object, because a manager is declared on the class it belongs to.
    owner_field = "owner"

    def get_queryset(self):
        raise UnscopedQuery(
            f"{self.model.__name__}.objects has no unscoped queryset. Use "
            f"`{self.model.__name__}.objects.owned_by(user)`, or "
            f"`{self.model.__name__}.across_accounts` if this work really "
            f"does cross accounts — see lifepilot_api/ownership.py."
        )

    # --- the ways in ------------------------------------------------------

    def owned_by(self, owner):
        """Everything belonging to [owner], and nothing else."""
        return super().get_queryset().filter(
            **{self.owner_field: owner_pk(owner)}
        )

    def create_for(self, owner, **fields):
        """Create one row, owned by [owner].

        The write-side half. `objects.create(...)` would have to be told
        the owner like any other field, which means it can be left out and
        the row ends up owned by nobody — or, with a nullable column, by
        everybody.
        """
        fields.pop(self.owner_field, None)
        fields[f"{self.owner_field}_id"] = owner_pk(owner)
        return super().get_queryset().create(**fields)

    def mine_or_404(self, owner, pk):
        """One row of [owner]'s, or `DoesNotExist`.

        Named for what the view does with the failure. A record belonging to
        somebody else and a record that was never there are the same answer
        on purpose: a 403 would confirm which.
        """
        return self.owned_by(owner).get(pk=pk)

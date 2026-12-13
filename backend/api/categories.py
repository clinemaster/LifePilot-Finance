"""The categories an account invented for itself.

Release 2 Phase E2, answering the half of §2 that a code-defined list
cannot: categories *"configurable without application code changes for
every new category"*. A compiled app cannot be handed a new icon or a new
translation by a configuration file, so the extensible half is a table and
the fixed half stays in code where both sides agree about it.

Thin, like the rest: read the body through `serializers.validated`, call
`lifepilot.services`, shape the answer.

## Deleting one is the only endpoint here with a decision in it

Rows point at a category — transactions, budgets, schedules and keyword
rules, all four of `db.CATEGORY_HOLDERS` — and the three possible answers
are not equally good. Refusing for ever is `RESTRICT` and leaves somebody
stuck with a category they no longer want. Quietly moving everything to
`other` edits their records on their behalf, which is what §7 of the
directive is about. So a first DELETE **refuses with a count**, and a
second one carrying `refile_to` does the work: the edit happens because
the user asked for it, knowing how much of their ledger it touches.

It is a `400` like every other engine refusal, keyed on `category`, so the
app shows it under the control the user pressed — and the count is in the
sentence, because *"3 of your records are filed under Shule"* is the whole
reason they are being asked anything.

## Two ids on one object

`id` is the **row** id and `category` is the id that lands in
`transactions.category`. Worth the explanation: the row id is what this
endpoint addresses for a delete, and the category id is what every other
endpoint in the product speaks. Collapsing them would mean either a DELETE
path carrying a colon or a transaction payload carrying a number that
means nothing anywhere else.

## Why the label is not translated

A user's own word has no translation, and inventing one would be the kind
of fiction this project avoids. Both languages show what they typed. That
is also why these have no icon of their own — the `?? other` arm in
`AppIcons.forCategory` was already the right answer.
"""

from __future__ import annotations

from rest_framework import status as http
from rest_framework.response import Response
from rest_framework.views import APIView

from audit import trail
from audit.models import Event
from lifepilot import categories as catalogue
from lifepilot import db, services

from .ledger import ledger
from .serializers import CustomCategorySerializer, validated

#: What the audit trail calls one of these.
TARGET = "custom_category"


def _payload(row_id: int, category: catalogue.Category) -> dict:
    return {
        "id": row_id,
        "category": category.id,
        "label": category.label,
        "type": category.kind,
    }


class CustomCategoryList(APIView):
    """`GET`/`POST /api/v1/categories/custom/` — list and create."""

    def get(self, request):
        with ledger() as conn:
            rows = db.list_custom_category_rows(conn, owner_id=request.user.pk)

        return Response(
            {"results": [_payload(row_id, one) for row_id, one in rows]}
        )

    def post(self, request):
        fields = validated(CustomCategorySerializer, request)

        with ledger() as conn:
            # `services` raises InvalidCategory for every refusal — a name
            # with nothing in it, one too long, a duplicate, the ceiling —
            # and the project handler turns that into the same field-keyed
            # 400 a serializer would produce, in the reader's language.
            made = services.create_custom_category(
                conn,
                owner_id=request.user.pk,
                kind=fields["type"],
                label=fields["label"],
            )
            rows = db.list_custom_category_rows(conn, owner_id=request.user.pk)

        body = next(
            _payload(row_id, one) for row_id, one in rows if one.id == made.id
        )
        return Response(body, status=http.HTTP_201_CREATED)


class CustomCategoryDetail(APIView):
    """`DELETE /api/v1/categories/custom/{id}/` — with the re-file story."""

    def delete(self, request, pk: int):
        # The body first, then the query string, for the reason
        # `recurring._today_of` reads both: this is a DELETE, where a body
        # is legal but unusual, and a destination put in the place this
        # view did not read would look like a refusal nobody can clear.
        body = request.data if isinstance(request.data, dict) else {}
        destination = body.get("refile_to") or request.query_params.get(
            "refile_to"
        )

        with ledger() as conn:
            removal = services.delete_custom_category(
                conn,
                int(pk),
                owner_id=request.user.pk,
                refile_to=destination or None,
            )

            if removal is None:
                return Response(status=http.HTTP_404_NOT_FOUND)

        if removal.total_moved:
            # Only when rows actually moved. A category nothing pointed at
            # is a label going away, and this trail records what happened
            # to somebody's **records** — which is also why creating one
            # writes nothing.
            trail.record(
                Event.CATEGORY_REFILED,
                user_id=request.user.pk,
                target_kind=TARGET,
                target_id=pk,
            )

        return Response(
            {
                "deleted": removal.category.id,
                "label": removal.category.label,
                # What it cost the ledger, per table, so a client can say
                # "3 transactions moved to Education" rather than "done".
                "moved": removal.moved,
                "moved_total": removal.total_moved,
            }
        )

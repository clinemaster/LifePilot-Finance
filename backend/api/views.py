"""The endpoints.

Thin on purpose. A view here parses query parameters, calls
`lifepilot.services`, and turns the result into JSON. It contains no SQL,
no arithmetic and no financial rule — those belong to the layers below, and
a view that starts doing any of them is the beginning of the second engine
this architecture exists to prevent.

Every read and write names whose records it wants. `owner_id=request.user.pk`
is passed to `services` and `db` as a **required** keyword argument (Rule 5),
so a view that forgot it would raise rather than return somebody else's rows.
The scoping is not here and not in a queryset filter beside here — it is in the
engine, which is the only place a new endpoint cannot forget it. See
`api/permissions.py` for the division, and `tests/test_isolation.py` for the
property.
"""

from __future__ import annotations

from datetime import date as Date

from django.conf import settings
from rest_framework import status
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView

from lifepilot import categories, currencies, db, refusals, services
from lifepilot.filters import TransactionQuery

from . import language
from .errors import detail, refusal, refused
from .ledger import ledger
from .serializers import (
    CategorySerializer,
    TransactionPatchSerializer,
    TransactionSerializer,
    TransactionWriteSerializer,
)

#: How many rows a page holds when the client does not say, and the most it
#: may ask for. The ceiling is not about the server — SQLite will happily
#: return ten thousand rows — but about the phone, which has to hold and
#: lay out whatever arrives.
DEFAULT_LIMIT = 50
MAX_LIMIT = 200


class BadRequest(refusals.Refused):
    """A query parameter the server will not guess at.

    Carries a code rather than a sentence, like every other refusal in
    the project, so that `errors.refused` can write it in whichever
    language the request asked for.
    """


def _int_param(params, name: str, default: int, *, minimum: int, maximum: int) -> int:
    raw = params.get(name)
    if raw in (None, ""):
        return default
    try:
        value = int(raw)
    except (TypeError, ValueError):
        raise BadRequest(name, "query.not_whole", name=name) from None
    if value < minimum:
        raise BadRequest(name, "query.minimum", name=name, minimum=minimum)
    return min(value, maximum)


def _date_param(params, name: str) -> str | None:
    raw = (params.get(name) or "").strip()
    if not raw:
        return None
    try:
        return Date.fromisoformat(raw).isoformat()
    except ValueError:
        raise BadRequest(name, "query.date.format", name=name) from None


def _query_from(params) -> TransactionQuery:
    """Turn query parameters into the filter the storage layer understands.

    Unknown values are refused rather than ignored. A client that asks for
    `type=expence` and silently receives everything has a bug that looks
    like a data problem; a 400 names it.
    """
    kind = (params.get("type") or "").strip().lower() or None
    if kind is not None and kind not in (categories.INCOME, categories.EXPENSE):
        raise BadRequest("type", "query.type.invalid")

    currency = (params.get("currency") or "").strip().upper() or None
    if currency is not None and not currencies.is_supported(currency):
        raise BadRequest("currency", "currency.unsupported", code=currency)

    # Repeatable (?category=food&category=bills) or comma-separated
    # (?category=food,bills); both are in common use and neither is worth
    # making a client guess about.
    selected: list[str] = []
    for value in params.getlist("category"):
        selected.extend(part.strip().lower() for part in value.split(",") if part.strip())

    start = _date_param(params, "from")
    end = _date_param(params, "to")
    if start and end and start > end:
        raise BadRequest("to", "period.range.backwards")

    return TransactionQuery(
        start=start,
        end=end,
        kind=kind,
        categories=tuple(dict.fromkeys(selected)),
        currency=currency,
        text=(params.get("search") or "").strip() or None,
        account=(params.get("account") or "").strip() or None,
    )


def _totals_payload(totals) -> list[dict]:
    """Per currency, never summed across them.

    `reports.totals_by_currency` explains why. The client is given the
    decimal digits with each entry so it can format a currency it has no
    table for, instead of assuming two.
    """
    payload = []
    for entry in totals:
        currency = currencies.get(entry.currency)
        payload.append(
            {
                "currency": currency.code,
                "currency_digits": currency.decimal_digits,
                "income_minor": entry.income,
                "expense_minor": entry.expense,
                "net_minor": entry.net,
                "count": entry.count,
            }
        )
    return payload


class TransactionListCreate(APIView):
    """`GET /api/v1/transactions/` and `POST /api/v1/transactions/`."""

    def get(self, request):
        try:
            query = _query_from(request.query_params)
            limit = _int_param(
                request.query_params, "limit", DEFAULT_LIMIT, minimum=1, maximum=MAX_LIMIT
            )
            offset = _int_param(
                request.query_params, "offset", 0, minimum=0, maximum=10**9
            )
        except BadRequest as error:
            return refused(request, error)

        order = (request.query_params.get("ordering") or db.DEFAULT_ORDERING).strip()
        if order not in db.ORDERINGS:
            return refusal(
                request,
                "ordering",
                "query.ordering.unknown",
                order=order,
                options=", ".join(sorted(db.ORDERINGS)),
            )

        with ledger() as conn:
            page = services.list_page(conn, query, limit=limit, offset=offset, order=order,
                                      owner_id=request.user.pk)

            return Response(
                {
                    "count": page.match_count,
                    "total_count": page.total_count,
                    "limit": limit,
                    "offset": offset,
                    "next_offset": page.next_offset,
                    "totals": _totals_payload(page.totals),
                    "results": [TransactionSerializer.represent(tx) for tx in page.rows],
                }
            )

    def post(self, request):
        form = TransactionWriteSerializer(
            data=request.data,
            context={"language": language.requested(request)},
        )
        form.is_valid(raise_exception=True)
        data = form.validated_data

        with ledger() as conn:
            # services raises InvalidTransaction for anything the
            # serializer could not check without the database; the project
            # exception handler turns it into the same 400 shape.
            transaction, created = services.create_transaction(conn,
                kind=data["type"],
                amount_minor=data["amount_minor"],
                date=data["date"],
                currency=data.get("currency") or None,
                category=data["category"],
                description=data.get("description", ""),
                notes=data.get("notes", ""),
                merchant=data.get("merchant", ""),
                payment_method=data.get("payment_method", ""),
                account=data.get("account") or "default",
                idempotency_key=data.get("idempotency_key") or None,
                # Release 2 Phase J. Absent from a client written before
                # this phase, and the engine's defaults are then exactly
                # what it used to get: a transaction recorded, and nothing
                # posted. `services.create_transaction` writes the row and
                # its entries under one `with conn`, so a refusal from the
                # posting takes the row back with it.
                financial_account_id=data.get("financial_account_id") or 0,
                counterpart_kind=data.get("counterpart_kind") or "",
                counterpart_id=data.get("counterpart_id") or 0,
                interest_minor=data.get("interest_minor") or 0,
                owner_id=request.user.pk)

            body = TransactionSerializer.represent(transaction)

        # 200 rather than 201 on a repeat: the request succeeded and this is
        # the record, but nothing was created this time. A client retrying
        # after a dropped connection gets the same body either way, which is
        # the whole point of the key.
        return Response(
            body,
            status=status.HTTP_201_CREATED if created else status.HTTP_200_OK,
        )


class TransactionDetail(APIView):
    """`GET`, `PATCH` and `DELETE` on `/api/v1/transactions/{id}/`."""

    def get(self, request, pk: int):
        with ledger() as conn:
            transaction = db.get_transaction(conn, pk, owner_id=request.user.pk)
            if transaction is None:
                return detail(request, "not_found", status.HTTP_404_NOT_FOUND)
            return Response(TransactionSerializer.represent(transaction))

    def patch(self, request, pk: int):
        form = TransactionPatchSerializer(
            data=request.data,
            partial=True,
            context={"language": language.requested(request)},
        )
        form.is_valid(raise_exception=True)
        data = form.validated_data

        if not data:
            return refusal(request, "non_field_errors", "nothing_to_change")

        with ledger() as conn:
            updated = services.replace_transaction(conn,
                pk,
                kind=data.get("type"),
                amount_minor=data.get("amount_minor"),
                date=data.get("date"),
                currency=data.get("currency") or None,
                category=data.get("category"),
                description=data.get("description"),
                notes=data.get("notes"),
                merchant=data.get("merchant"),
                payment_method=data.get("payment_method"),
                account=data.get("account") or None,
                # None means "leave this as it is", which is what the
                # patch serializer sends for a field the user did not
                # touch -- and what keeps an edit to the description from
                # taking the account off the row and orphaning its
                # entries.
                financial_account_id=data.get("financial_account_id"),
                counterpart_kind=data.get("counterpart_kind"),
                counterpart_id=data.get("counterpart_id"),
                interest_minor=data.get("interest_minor"),
                owner_id=request.user.pk)
            if updated is None:
                return detail(request, "not_found", status.HTTP_404_NOT_FOUND)
            return Response(TransactionSerializer.represent(updated))

    def delete(self, request, pk: int):
        with ledger() as conn:
            if not services.delete_transaction(conn, pk, owner_id=request.user.pk):
                return detail(request, "not_found", status.HTTP_404_NOT_FOUND)
        return Response(status=status.HTTP_204_NO_CONTENT)


class CategoryList(APIView):
    """`GET /api/v1/categories/` — the catalogue, system-defined.

    Served even though the app ships the same list, because the app is the
    thing that cannot be redeployed: a category added here appears in a
    filter sheet without a store release, and a client built against an
    older list still works because the ids it knows are still present.

    **Retired categories are sent too**, which is the point of the flag
    rather than of leaving them out. A client has to be able to render a
    row that was filed under one, and an older client that ignores the
    flag keeps the behaviour it was built with. Omitting them would make a
    stored `bills` expense unnameable on any client that trusted this
    list.
    """

    def get(self, request):
        """The shipped list, then this account's own.

        Appended rather than merged in group order, which is the one place
        this endpoint does **not** decide the ordering: the system list
        comes in `GROUPS` order and an account's own all share the `mine`
        group, so a client that keeps the order it was sent gets the
        shipped categories first and the account's own last — which is
        where `categories.offered` puts them too (D393).
        """
        with ledger() as conn:
            mine = services.own_categories(conn, owner_id=request.user.pk)

        return Response(
            {
                "results": [
                    CategorySerializer.represent(c)
                    for c in (*categories.ALL, *mine)
                ]
            }
        )


class CurrencyList(APIView):
    """`GET /api/v1/currencies/` — what may be stored, and how to render it."""

    def get(self, request):
        return Response(
            {
                "default": currencies.DEFAULT_CURRENCY,
                "results": [
                    {
                        "code": c.code,
                        "symbol": c.symbol,
                        "decimal_digits": c.decimal_digits,
                    }
                    for c in currencies.SUPPORTED.values()
                ],
            }
        )


class Health(APIView):
    """`GET /api/v1/health/` — is the server up, and is it configured?

    Unauthenticated, and deliberately says nothing about the data: whether
    a host is reachable is not a secret, and an app that cannot tell "the
    server is down" from "your sign-in expired" shows the wrong message to
    a user who can only act on one of them.
    """

    authentication_classes: list = []
    permission_classes = [AllowAny]

    def get(self, request):
        return Response(
            {
                "status": "ok",
                "version": "v1",
                # Enough for a deployment check, not enough to be useful to
                # anyone else: no email, no token, no path.
                "google_sign_in": bool(settings.GOOGLE_SERVER_CLIENT_ID),
                "owner_configured": bool(settings.LIFEPILOT_OWNER_EMAIL),
            }
        )

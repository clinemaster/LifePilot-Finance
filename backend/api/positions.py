"""A financial position: accounts, assets, liabilities and the books.

Release 2 Phase I. Thin, like the rest: read the body through
`serializers.validated`, call `lifepilot.services`, shape the answer.

Every figure here is the engine's. A balance is summed from journal lines
in `db.ledger_balances`, net worth is `positions.net_worth`, and whether
the books balance is `positions.equation_holds` — so a position card, an
account row and the audit history cannot disagree, and no arithmetic over
a `*_minor` value appears in this file. That is Rule 1, in the one module
where getting it wrong would be least visible: a wrong net worth looks
exactly like a right one.

## What a client cannot do here

**Overwrite a balance.** There is no endpoint that sets one. A record
gets its opening balance once (`POST .../opening-balance/`), restates it
through a valuation or an adjustment, or has an entry reversed — and all
three leave what came before standing. §7 of the directive asks that
corrections be auditable, and the way to make that true is to offer no
unauditable alternative.

**Delete an entry.** Reversal is the only undo, and it posts rather than
removes.

**Post an entry by hand.** There is no journal endpoint. Every line this
product writes comes from a named operation on a named record, which is
what keeps the chart of accounts something the engine can reason about
rather than a free-text ledger.

## Ownership

`IsAccountOwner` is the permission class, as everywhere, and every engine
call takes `owner_id=request.user.pk` as a required keyword (Rule 5). The
one thing that needs more than that is an asset's supporting document: the
id crosses from the engine's tables to the wallet's, so this module checks
the document belongs to the same account before linking it — see
[_document_of]. Nothing in the engine can see Django's tables, so it
cannot check that itself.
"""

from __future__ import annotations

from datetime import date as Date

from rest_framework import status as http
from rest_framework.response import Response
from rest_framework.views import APIView

from audit import trail
from audit.models import Event
from lifepilot import currencies, db, positions, services

from .errors import detail, refusal
from .ledger import ledger
from .serializers import (
    ExchangeRateSerializer,
    AssetWriteSerializer,
    CurrencyExchangeSerializer,
    FetchRateSerializer,
    FinancialAccountWriteSerializer,
    LiabilityWriteSerializer,
    OpeningBalanceSerializer,
    PositionAdjustSerializer,
    PositionRevalueSerializer,
    validated,
)

#: What the audit trail calls these records.
#:
#: One kind for the four, because the event already says which: a reader
#: of the trail sees *Account opened* against an id, and a second
#: vocabulary for the same four tables would be two things to keep in
#: step for no gain.
TARGET = "position"


def _today(request) -> Date:
    """The day the client says it is in, or the server's own.

    `periods.py`'s rule, and it matters here for the reason it matters to
    a generation: an effective date is checked against *today*, and a
    phone in Dar es Salaam just past midnight is on tomorrow's date
    relative to UTC. Without this, somebody recording a balance as of
    today would be told it is in the future.
    """
    sent = (request.query_params.get("today") or "").strip()
    if not sent:
        body = request.data if isinstance(request.data, dict) else {}
        sent = str(body.get("today") or "").strip()
    if sent:
        try:
            return Date.fromisoformat(sent)
        except ValueError:
            pass

    from django.utils import timezone

    return timezone.localdate()


def _money(minor: int, code: str) -> dict:
    """An amount on the wire: an integer, its currency, and its digits.

    Rule 2's shape. `currency_digits` travels with the figure because TZS
    has none and USD has two, and a client that assumed either would
    render one of them wrong by a factor of a hundred.
    """
    currency = currencies.get(code)
    return {
        "amount_minor": int(minor),
        "currency": currency.code,
        "currency_digits": currency.decimal_digits,
    }


def _line_name(line: dict, tongue: str) -> str:
    """What to call the ledger account a line was posted to.

    Two kinds of account meet here and only one of them has a name a
    person wrote. A record's own account is called what the owner called
    it -- *CRDB current* -- and must be sent back exactly as typed. A
    **system** account is the engine's: its `name` column holds its key,
    because the engine has no reader to word it for, so `opening_balances`
    is what is stored and `positions.LABELS` is what a person should read.

    Sending the key was live for one commit, and the history screen showed
    *opening_balances* on the line beside every opening balance -- in both
    languages, since a key is in neither. Caught by this feature's own app
    tests rather than by any of the refusal or language gates, none of
    which look at a field that is not a refusal and not a label.
    """
    key = line.get("system_key") or ""
    return positions.label_for(key, tongue) if key else line["ledger_account_name"]


def _account_payload(row: dict) -> dict:
    return {
        "id": row["id"],
        "name": row["name"],
        "account_type": row["account_type"],
        "institution": row["institution"],
        "description": row["description"],
        "opened_on": row["opened_on"],
        "is_active": row["is_active"],
        "current_balance": _money(row["current_balance_minor"], row["currency"]),
        "created_at": row["created_at"],
        "updated_at": row["updated_at"],
    }


def _asset_payload(row: dict) -> dict:
    return {
        "id": row["id"],
        "name": row["name"],
        "category": row["category"],
        "description": row["description"],
        "acquired_on": row["acquired_on"],
        "valued_on": row["valued_on"],
        "is_active": row["is_active"],
        "value": _money(row["current_balance_minor"], row["currency"]),
        "document_ids": row.get("document_ids", []),
        "created_at": row["created_at"],
        "updated_at": row["updated_at"],
    }


def _liability_payload(row: dict) -> dict:
    return {
        "id": row["id"],
        "name": row["name"],
        "category": row["category"],
        "lender": row["lender"],
        "description": row["description"],
        "repayment": row["repayment"],
        # Basis points, as stored. A rate is not money and does not take
        # `_money`'s shape, and it is an integer for the reason every
        # amount is: `0.125` is the one field on a loan that would have
        # reintroduced a float.
        "interest_rate_bp": row["interest_rate_bp"],
        "original": _money(row["original_minor"], row["currency"]),
        "outstanding": _money(row["outstanding_minor"], row["currency"]),
        "opened_on": row["opened_on"],
        "is_active": row["is_active"],
        "created_at": row["created_at"],
        "updated_at": row["updated_at"],
    }


def _totals_payload(rows: list[dict]) -> list[dict]:
    return [
        {
            "currency": row["currency"],
            "currency_digits": currencies.get(row["currency"]).decimal_digits,
            "assets_minor": row["assets_minor"],
            "liabilities_minor": row["liabilities_minor"],
            "net_worth_minor": row["net_worth_minor"],
            "balances": row["balances"],
        }
        for row in rows
    ]


def _converted_payload(rows: list[dict]) -> list[dict]:
    """A converted figure, with the rate that made it.

    §8's *"clearly identify converted balances"*: `from_currency` says
    what it was, `rate` says what was used, and a row whose rate is null
    was never converted because it was already in the reporting currency.
    """
    return [
        {
            "currency": row["currency"],
            "currency_digits": currencies.get(row["currency"]).decimal_digits,
            "from_currency": row["from_currency"],
            "assets_minor": row["assets_minor"],
            "liabilities_minor": row["liabilities_minor"],
            "net_worth_minor": row["net_worth_minor"],
            "rate": row["rate"],
        }
        for row in rows
    ]


def _position_payload(found: dict) -> dict:
    """One shape for the position, converted or not.

    The conversion keys are present only when a reporting currency was
    asked for, rather than always being there as nulls: a client that
    did not ask has nothing to ignore, and one that did can tell *no rate
    on record* from *not requested* without a second field saying which.
    """
    body = {
        "totals": _totals_payload(found["totals"]),
        "accounts": [_account_payload(row) for row in found["accounts"]],
        "assets": [_asset_payload(row) for row in found["assets"]],
        "liabilities": [_liability_payload(row) for row in found["liabilities"]],
        "possible_duplicates": found["possible_duplicates"],
        "is_empty": found["is_empty"],
        # Release 2 Phase J. Null when the reading is of today, and the
        # ids of records that did not exist yet when it is not -- §6's
        # *disclose the limitation* rather than a shorter list that looks
        # complete.
        "as_of": found.get("as_of"),
        "opened_after": found.get("opened_after", []),
    }

    if "reporting_currency" in found:
        combined = found["combined"]
        body |= {
            "reporting_currency": found["reporting_currency"],
            "converted": _converted_payload(found["converted"]),
            "combined": (
                {
                    **{
                        key: combined[key]
                        for key in (
                            "assets_minor",
                            "liabilities_minor",
                            "net_worth_minor",
                        )
                    },
                    "currency": combined["currency"],
                    "currency_digits": currencies.get(
                        combined["currency"]
                    ).decimal_digits,
                }
                if combined
                else None
            ),
            "unconvertible": found["unconvertible"],
        }

    return body


def _document_of(request, document_id: int):
    """The wallet document with that id, if it is this account's.

    The one cross-runner check in this feature. `asset_documents` holds an
    id and no foreign key — two migration runners over one database, and
    neither may constrain the other's tables (Rule 4) — so *is this
    document yours* has to be asked somewhere that can see both, and this
    is the only such place.

    Returns None rather than raising, so the caller words the refusal.
    """
    from wallet.models import Document

    return (
        Document.objects.owned_by(request.user)
        .filter(pk=int(document_id), deleted_at__isnull=True)
        .first()
    )


# --- financial accounts ---------------------------------------------------


class AccountList(APIView):
    """`GET` and `POST /api/v1/position/accounts/`."""

    def get(self, request):
        wanted = request.query_params.get("include_inactive") == "true"
        with ledger() as conn:
            rows = services.list_financial_accounts(
                conn, owner_id=request.user.pk, include_inactive=wanted
            )
        return Response(
            {"count": len(rows), "results": [_account_payload(row) for row in rows]}
        )

    def post(self, request):
        sent = validated(FinancialAccountWriteSerializer, request)

        with ledger() as conn:
            created = services.create_financial_account(
                conn,
                # `.get` and not `[...]`: `name` is optional on the
                # serializer so a PATCH may omit it, and reading it as
                # required here turned a POST with no name into a **500**
                # rather than a field-keyed 400. `positions.valid_name`
                # is what refuses a blank one, in both languages, which
                # is where that rule belongs.
                name=sent.get("name", ""),
                account_type=sent.get("account_type"),
                institution=sent.get("institution", ""),
                currency=sent.get("currency"),
                description=sent.get("description", ""),
                opened_on=sent.get("opened_on"),
                opening_balance_minor=int(sent.get("opening_balance_minor") or 0),
                owner_id=request.user.pk,
                today=_today(request),
            )

        trail.record(
            Event.POSITION_ACCOUNT_CREATED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=created["id"],
            request=request,
        )
        return Response(_account_payload(created), status=http.HTTP_201_CREATED)


class AccountDetail(APIView):
    """`GET` and `PATCH /api/v1/position/accounts/{id}/`."""

    def get(self, request, pk: int):
        with ledger() as conn:
            found = services.financial_account(conn, pk, owner_id=request.user.pk)
        if found is None:
            return detail(request, "position.unknown", http.HTTP_404_NOT_FOUND)
        return Response(_account_payload(found))

    def patch(self, request, pk: int):
        sent = validated(FinancialAccountWriteSerializer, request, partial=True)

        with ledger() as conn:
            changed = services.update_financial_account(
                conn,
                pk,
                name=sent.get("name"),
                account_type=sent.get("account_type"),
                institution=sent.get("institution"),
                description=sent.get("description"),
                opened_on=sent.get("opened_on"),
                is_active=sent.get("is_active"),
                owner_id=request.user.pk,
                today=_today(request),
            )
        if changed is None:
            return detail(request, "position.unknown", http.HTTP_404_NOT_FOUND)

        trail.record(
            Event.POSITION_ACCOUNT_UPDATED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=pk,
            request=request,
        )
        return Response(_account_payload(changed))


# --- assets ---------------------------------------------------------------


class AssetList(APIView):
    """`GET` and `POST /api/v1/position/assets/`."""

    def get(self, request):
        wanted = request.query_params.get("include_inactive") == "true"
        with ledger() as conn:
            rows = services.list_assets(
                conn, owner_id=request.user.pk, include_inactive=wanted
            )
        return Response(
            {"count": len(rows), "results": [_asset_payload(row) for row in rows]}
        )

    def post(self, request):
        sent = validated(AssetWriteSerializer, request)

        with ledger() as conn:
            created = services.create_asset(
                conn,
                # `.get` and not `[...]`: `name` is optional on the
                # serializer so a PATCH may omit it, and reading it as
                # required here turned a POST with no name into a **500**
                # rather than a field-keyed 400. `positions.valid_name`
                # is what refuses a blank one, in both languages, which
                # is where that rule belongs.
                name=sent.get("name", ""),
                category=sent.get("category"),
                description=sent.get("description", ""),
                currency=sent.get("currency"),
                value_minor=int(sent.get("value_minor") or 0),
                valued_on=sent.get("valued_on"),
                acquired_on=sent.get("acquired_on"),
                owner_id=request.user.pk,
                today=_today(request),
            )

        trail.record(
            Event.POSITION_ASSET_CREATED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=created["id"],
            request=request,
        )
        return Response(_asset_payload(created), status=http.HTTP_201_CREATED)


class AssetDetail(APIView):
    """`GET` and `PATCH /api/v1/position/assets/{id}/`."""

    def get(self, request, pk: int):
        with ledger() as conn:
            found = services.asset(conn, pk, owner_id=request.user.pk)
        if found is None:
            return detail(request, "position.unknown", http.HTTP_404_NOT_FOUND)
        return Response(_asset_payload(found))

    def patch(self, request, pk: int):
        sent = validated(AssetWriteSerializer, request, partial=True)

        with ledger() as conn:
            changed = services.update_asset(
                conn,
                pk,
                name=sent.get("name"),
                category=sent.get("category"),
                description=sent.get("description"),
                acquired_on=sent.get("acquired_on"),
                is_active=sent.get("is_active"),
                owner_id=request.user.pk,
                today=_today(request),
            )
        if changed is None:
            return detail(request, "position.unknown", http.HTTP_404_NOT_FOUND)

        trail.record(
            Event.POSITION_ASSET_UPDATED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=pk,
            request=request,
        )
        return Response(_asset_payload(changed))


class AssetValuation(APIView):
    """`POST /api/v1/position/assets/{id}/valuation/`.

    A dated restatement, never an overwrite. §5 asks for valuation history
    preserved, and the history is the journal.
    """

    def post(self, request, pk: int):
        sent = validated(PositionRevalueSerializer, request)

        with ledger() as conn:
            changed = services.revalue_asset(
                conn,
                pk,
                value_minor=int(sent["value_minor"]),
                valued_on=sent.get("valued_on"),
                memo=sent.get("memo", ""),
                owner_id=request.user.pk,
                today=_today(request),
            )
        if changed is None:
            return detail(request, "position.unknown", http.HTTP_404_NOT_FOUND)

        trail.record(
            Event.POSITION_ASSET_REVALUED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=pk,
            request=request,
        )
        return Response(_asset_payload(changed))


class AssetDocuments(APIView):
    """`POST` and `DELETE /api/v1/position/assets/{id}/documents/`.

    Links an asset to a scan the wallet already holds. The bytes stay
    where they are — this is an id, and decision D67 keeps byte custody in
    the wallet rather than giving the engine a second place to put files.
    """

    def post(self, request, pk: int):
        body = request.data if isinstance(request.data, dict) else {}
        try:
            document_id = int(body.get("document_id"))
        except (TypeError, ValueError):
            return refusal(request, "document_id", "field.required")

        if _document_of(request, document_id) is None:
            return detail(request, "wallet.document.unknown", http.HTTP_404_NOT_FOUND)

        with ledger() as conn:
            if not db.link_asset_document(
                conn, pk, document_id, owner_id=request.user.pk
            ):
                return detail(request, "position.unknown", http.HTTP_404_NOT_FOUND)
            found = services.asset(conn, pk, owner_id=request.user.pk)

        return Response(_asset_payload(found))

    def delete(self, request, pk: int):
        try:
            document_id = int(request.query_params.get("document_id"))
        except (TypeError, ValueError):
            return refusal(request, "document_id", "field.required")

        with ledger() as conn:
            db.unlink_asset_document(conn, pk, document_id, owner_id=request.user.pk)
            found = services.asset(conn, pk, owner_id=request.user.pk)
        if found is None:
            return detail(request, "position.unknown", http.HTTP_404_NOT_FOUND)

        return Response(_asset_payload(found))


# --- liabilities ----------------------------------------------------------


class LiabilityList(APIView):
    """`GET` and `POST /api/v1/position/liabilities/`."""

    def get(self, request):
        wanted = request.query_params.get("include_inactive") == "true"
        with ledger() as conn:
            rows = services.list_liabilities(
                conn, owner_id=request.user.pk, include_inactive=wanted
            )
        return Response(
            {"count": len(rows), "results": [_liability_payload(row) for row in rows]}
        )

    def post(self, request):
        sent = validated(LiabilityWriteSerializer, request)

        with ledger() as conn:
            created = services.create_liability(
                conn,
                # `.get` and not `[...]`: `name` is optional on the
                # serializer so a PATCH may omit it, and reading it as
                # required here turned a POST with no name into a **500**
                # rather than a field-keyed 400. `positions.valid_name`
                # is what refuses a blank one, in both languages, which
                # is where that rule belongs.
                name=sent.get("name", ""),
                category=sent.get("category"),
                lender=sent.get("lender", ""),
                currency=sent.get("currency"),
                original_minor=int(sent.get("original_minor") or 0),
                outstanding_minor=int(sent.get("outstanding_minor") or 0),
                interest_rate_bp=sent.get("interest_rate_bp"),
                repayment=sent.get("repayment", ""),
                description=sent.get("description", ""),
                opened_on=sent.get("opened_on"),
                owner_id=request.user.pk,
                today=_today(request),
            )

        trail.record(
            Event.POSITION_LIABILITY_CREATED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=created["id"],
            request=request,
        )
        return Response(_liability_payload(created), status=http.HTTP_201_CREATED)


class LiabilityDetail(APIView):
    """`GET` and `PATCH /api/v1/position/liabilities/{id}/`."""

    def get(self, request, pk: int):
        with ledger() as conn:
            found = services.liability(conn, pk, owner_id=request.user.pk)
        if found is None:
            return detail(request, "position.unknown", http.HTTP_404_NOT_FOUND)
        return Response(_liability_payload(found))

    def patch(self, request, pk: int):
        sent = validated(LiabilityWriteSerializer, request, partial=True)

        with ledger() as conn:
            changed = services.update_liability(
                conn,
                pk,
                name=sent.get("name"),
                category=sent.get("category"),
                lender=sent.get("lender"),
                original_minor=sent.get("original_minor"),
                interest_rate_bp=sent.get("interest_rate_bp"),
                repayment=sent.get("repayment"),
                description=sent.get("description"),
                opened_on=sent.get("opened_on"),
                is_active=sent.get("is_active"),
                owner_id=request.user.pk,
                today=_today(request),
            )
        if changed is None:
            return detail(request, "position.unknown", http.HTTP_404_NOT_FOUND)

        trail.record(
            Event.POSITION_LIABILITY_UPDATED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=pk,
            request=request,
        )
        return Response(_liability_payload(changed))


class LiabilityAdjustment(APIView):
    """`POST /api/v1/position/liabilities/{id}/adjustment/`.

    Restates what is left to pay. **Not** a repayment: nothing here
    records money moving, which is Phase 2's job. Recording a repayment as
    an expense *and* adjusting here would be double counting, and this
    phase deliberately offers only one of the two.
    """

    def post(self, request, pk: int):
        sent = validated(PositionAdjustSerializer, request)

        with ledger() as conn:
            changed = services.adjust_liability(
                conn,
                pk,
                outstanding_minor=int(sent["outstanding_minor"]),
                effective_on=sent.get("effective_on"),
                memo=sent.get("memo", ""),
                owner_id=request.user.pk,
                today=_today(request),
            )
        if changed is None:
            return detail(request, "position.unknown", http.HTTP_404_NOT_FOUND)

        trail.record(
            Event.POSITION_LIABILITY_ADJUSTED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=pk,
            request=request,
        )
        return Response(_liability_payload(changed))


# --- opening balances, corrections and the position ----------------------


class OpeningBalance(APIView):
    """`POST /api/v1/position/opening-balance/`.

    For a record created during setup and left empty — §7's "skip optional
    categories and complete setup later". A record that already has one is
    refused with what to do instead, which is the adjustment endpoint.
    """

    def post(self, request):
        sent = validated(OpeningBalanceSerializer, request)

        with ledger() as conn:
            updated = services.record_opening_balance(
                conn,
                kind=sent["kind"],
                record_id=int(sent["record_id"]),
                amount_minor=int(sent["amount_minor"]),
                effective_on=sent.get("effective_on"),
                owner_id=request.user.pk,
                today=_today(request),
            )
        if updated is None:
            return detail(request, "position.unknown", http.HTTP_404_NOT_FOUND)

        trail.record(
            Event.POSITION_OPENING_RECORDED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=sent["record_id"],
            request=request,
        )
        return Response(
            {
                "account": _account_payload,
                "asset": _asset_payload,
                "liability": _liability_payload,
            }[sent["kind"]](updated)
        )


class EntryReversal(APIView):
    """`POST /api/v1/position/entries/{id}/reversal/`.

    The only undo. It posts the mirror image and keeps both, which is what
    makes a correction auditable rather than invisible.
    """

    def post(self, request, pk: int):
        body = request.data if isinstance(request.data, dict) else {}

        with ledger() as conn:
            posted = services.reverse_entry(
                conn,
                pk,
                memo=str(body.get("memo") or ""),
                owner_id=request.user.pk,
            )
        if posted is None:
            return detail(request, "position.unknown", http.HTTP_404_NOT_FOUND)

        trail.record(
            Event.POSITION_ENTRY_REVERSED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=pk,
            request=request,
        )
        return Response(posted, status=http.HTTP_201_CREATED)


class PositionSummary(APIView):
    """`GET /api/v1/position/`.

    What §7 step 6 calls "review their initial financial position": every
    record, the totals per currency, and whether the books balance.

    `balances` is on every currency and is not decoration. It is computed
    from the sums rather than asserted, so a ledger that somehow went out
    of balance says so on the screen that reads it rather than quietly
    reporting a wrong net worth.

    ## Two optional parameters, added in Release 2 Phase J

    **`as_of=YYYY-MM-DD`** reads the position as it was on that date:
    only entries whose effective date is on or before it are counted
    (§5). Without it the answer is today's, which is what every client
    written before that phase asks for and gets.

    **`currency=XXX`** adds a *converted* view beside the originals (§8).
    The originals are untouched and the conversion carries the rate and
    the date that rate came from, so a reader can check it. A currency
    with no rate on record is listed in `unconvertible` and left out of
    `combined`, which is then null — because a combined total that
    silently dropped the dollars would be the thing §8's fourth clause
    forbids wearing the clothes of an answer.

    `today` is the device's date, as every endpoint in this product takes
    it, and it is what makes *not in the future* exact for a client in a
    different time zone from this server.
    """

    def get(self, request):
        asked = request.query_params.get("as_of") or None
        into = request.query_params.get("currency") or None

        with ledger() as conn:
            if into:
                found = services.converted_position(
                    conn,
                    owner_id=request.user.pk,
                    currency=into,
                    as_of=asked,
                    today=_today(request),
                )
            else:
                found = services.financial_position(
                    conn,
                    owner_id=request.user.pk,
                    as_of=asked,
                    today=_today(request),
                )

        return Response(_position_payload(found))


class PositionHistory(APIView):
    """`GET /api/v1/position/history/`.

    §8's audit history: what was posted, when it took effect, why, and —
    for a reversal — which entry it undoes.
    """

    #: How many entries a page carries. The same ceiling the other
    #: paginated reads here use.
    PAGE = 50

    def get(self, request):
        from .language import requested

        tongue = requested(request)

        try:
            offset = max(0, int(request.query_params.get("offset") or 0))
        except ValueError:
            offset = 0

        with ledger() as conn:
            found = services.position_history(
                conn, owner_id=request.user.pk, limit=self.PAGE, offset=offset
            )

        return Response(
            {
                "count": found["count"],
                "total_count": found["total"],
                "next_offset": (
                    offset + self.PAGE
                    if offset + found["count"] < found["total"]
                    else None
                ),
                "results": [
                    {
                        "id": entry["id"],
                        "entry_date": entry["entry_date"],
                        "currency": entry["currency"],
                        "currency_digits": currencies.get(
                            entry["currency"]
                        ).decimal_digits,
                        "source": entry["source"],
                        "reference": entry["reference"],
                        "memo": entry["memo"],
                        "reverses_id": entry["reverses_id"] or None,
                        "posted_at": entry["posted_at"],
                        "lines": [
                            {
                                "ledger_account_id": line["ledger_account_id"],
                                "ledger_account_name": _line_name(
                                    line, tongue
                                ),
                                "classification": line["classification"],
                                "debit_minor": line["debit_minor"],
                                "credit_minor": line["credit_minor"],
                                "memo": line["memo"],
                            }
                            for line in entry["lines"]
                        ],
                    }
                    for entry in found["entries"]
                ],
            }
        )


class PositionReconciliation(APIView):
    """`GET /api/v1/position/reconcile/`.

    §7. Checks the books against themselves and reports what does not
    agree — and **writes nothing**, which is the design decision rather
    than an omission. The directive asks for an imbalance to be
    *"investigated instead of silently adjusted"*, and a reconciliation
    that could adjust what it found would be the most dangerous endpoint
    in this product: the only legitimate reason this ledger disagrees with
    itself is a defect, and a defect papered over with a balancing entry
    is one nobody will ever find.

    So there is no `POST` here and no `fix` parameter, and that absence is
    the feature.

    **It reads the whole history**, which no other endpoint in this
    product does: *is anything wrong anywhere* has no answer from the
    first fifty rows. It belongs behind a button somebody presses rather
    than on a screen that loads, and that is said here because the cost is
    real — `docs/RELEASE_2_PHASE_J.md` names it as a known limitation.
    """

    def get(self, request):
        asked = request.query_params.get("as_of") or None

        with ledger() as conn:
            found = services.reconcile_position(
                conn,
                owner_id=request.user.pk,
                as_of=asked,
                today=_today(request),
            )

        return Response(
            {
                "as_of": found["as_of"],
                "is_reconciled": found["is_reconciled"],
                "checked": found["checked"],
                "totals": _totals_payload(found["totals"]),
                # Five lists, each a different way for a ledger to be
                # wrong. Named separately rather than merged into
                # "problems", because what somebody does about an
                # unposted transaction and about an unbalanced entry are
                # not the same thing.
                "unbalanced_entries": found["unbalanced_entries"],
                "orphaned_lines": found["orphaned_lines"],
                "unposted_transactions": found["unposted_transactions"],
                "doubled_transactions": found["doubled_transactions"],
                "currencies_out_of_balance": found["currencies_out_of_balance"],
            }
        )


class ExchangeRates(APIView):
    """`GET` and `POST` on `/api/v1/position/rates/`.

    §8's *"use documented exchange rates"* — documented meaning recorded,
    with the date they were in force on. A rate is two integers rather
    than a decimal (`from_minor` of one currency being worth `to_minor` of
    another), which is how a bureau's board reads and is exactly what Rule
    2 asks of anything that is not a float.

    **Appended, never updated.** A rate is a fact about a date, so
    correcting one means recording the right one for that date and both
    stay — the same decision an asset's valuation history rests on.

    **This no longer fetches nothing.** The paragraph here used to read
    *"there is no provider seam for it and no outbound request in this
    product"*, which was true until Release 2 Phase L built one for §5 —
    see `POST /position/rates/fetch/` below and
    `backend/lifepilot_api/rates.py`.

    What has not changed is the part that mattered: a fetched rate is
    **recorded like any other**, through the same `services` function,
    carrying the date it applies to and now the name of whatever said so.
    A rate nobody can trace is a figure nobody can question, and the
    product ships no provider that invents one.
    """

    def get(self, request):
        with ledger() as conn:
            found = services.list_exchange_rates(conn, owner_id=request.user.pk)
        return Response({"count": len(found), "results": [_rate_payload(r) for r in found]})

    def post(self, request):
        data = validated(ExchangeRateSerializer, request)

        with ledger() as conn:
            made = services.record_exchange_rate(
                conn,
                source=data.get("source", ""),
                target=data.get("target", ""),
                from_minor=data.get("from_minor", 0),
                to_minor=data.get("to_minor", 0),
                effective_on=data.get("effective_on"),
                note=data.get("note", ""),
                today=_today(request),
                owner_id=request.user.pk,
            )

        trail.record(
            Event.POSITION_RATE_RECORDED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=made["id"],
            request=request,
        )
        return Response(_rate_payload(made), status=http.HTTP_201_CREATED)


class CurrencyExchange(APIView):
    """`POST /api/v1/position/exchange/`.

    §10. *TZS 2,700,000 into USD 1,000* between two accounts the same
    person holds, recorded as **one linked financial event with balanced
    accounting entries**.

    ## Two entries, because an entry is single-currency

    Phase I's rule is not negotiable and this is the one event that
    genuinely spans two currencies, so it posts two entries bridged by
    `positions.FX_CLEARING` — one per currency, each balanced in its own —
    sharing an `exchange_of` group. `services.record_currency_exchange`
    has the whole argument.

    Both amounts are sent, not a rate. What somebody was actually given is
    the fact worth storing, and the rate it implies is readable from the
    two; deriving one amount from the other at the edge would make a
    stored figure depend on arithmetic nobody can audit afterwards.

    ## The principal is not income or an expense, and the fee is

    §10 asks for both. The clearing account is equity so neither half can
    reach an income statement, and a fee is a third entry that is an
    ordinary expense in the source account's currency. The response names
    all three entries so a client can show what was written.
    """

    def post(self, request):
        data = validated(CurrencyExchangeSerializer, request)

        with ledger() as conn:
            made = services.record_currency_exchange(
                conn,
                from_account_id=data.get("from_account_id", 0),
                to_account_id=data.get("to_account_id", 0),
                from_minor=data.get("from_minor", 0),
                to_minor=data.get("to_minor", 0),
                effective_on=data.get("effective_on"),
                fee_minor=data.get("fee_minor", 0),
                fee_category=data.get("fee_category", ""),
                memo=data.get("memo", ""),
                today=_today(request),
                owner_id=request.user.pk,
            )

        trail.record(
            Event.POSITION_EXCHANGED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=made["exchange_of"],
            request=request,
        )
        return Response(made, status=http.HTTP_201_CREATED)


class FetchExchangeRate(APIView):
    """`POST /api/v1/position/rates/fetch/`.

    §5's *live exchange-rate retrieval*. Asks the configured provider what
    a pair was worth on a day and **records the answer** — it does not
    return a figure the ledger has not seen, because a rate that converted
    a report once and was never stored is a report nobody can reproduce.

    ## It is a POST, and it writes

    A `GET` would read better and would be wrong twice: the call has a
    side effect (a row), and it costs money or a rate limit at whoever is
    on the other end. Both are things a cache or a retry would do silently
    behind a `GET`.

    ## What it does when there is no provider

    Refuses with `rate.fetch.unavailable`, which says *record one yourself
    and it will be used* — a sentence with the way forward in it. That is
    the default on every deployment of this product, because the only
    provider it ships is `Manual`, which fetches nothing. §14 asks for no
    mock rates in production and this is how: there is nothing to
    configure it to.

    A provider that answers for a different date than the one asked for is
    believed: a Sunday has no fixing, and a rate stamped with the day it
    was really quoted for is checkable where one stamped with the day it
    was asked for is not.
    """

    def post(self, request):
        from lifepilot_api import rates

        data = validated(FetchRateSerializer, request)
        asked = data.get("effective_on") or _today(request)

        quote = rates.provider().quote(
            source=str(data.get("source", "")).upper(),
            target=str(data.get("target", "")).upper(),
            on=asked,
        )

        with ledger() as conn:
            # Through `services`, not `db`: the pair, the integers and the
            # date are validated in one place, and a provider is not
            # trusted more than a person typing.
            made = services.record_exchange_rate(
                conn,
                source=quote.source,
                target=quote.target,
                from_minor=quote.from_minor,
                to_minor=quote.to_minor,
                effective_on=quote.effective_on,
                rate_source=quote.origin,
                today=_today(request),
                owner_id=request.user.pk,
            )

        trail.record(
            Event.POSITION_RATE_RECORDED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=made["id"],
            request=request,
        )
        return Response(_rate_payload(made), status=http.HTTP_201_CREATED)


class ExchangeRateDetail(APIView):
    """`DELETE /api/v1/position/rates/{id}/`.

    Allowed, unlike a journal entry, because a rate records nothing that
    happened to anybody's money: a rate typed wrongly is a typo rather
    than a transaction. What each converted figure was converted *with* is
    reported beside it, so removing a rate cannot make a figure somebody
    has already read unexplainable.
    """

    def delete(self, request, pk: int):
        with ledger() as conn:
            if not services.forget_exchange_rate(conn, pk, owner_id=request.user.pk):
                return detail(request, "not_found", http.HTTP_404_NOT_FOUND)

        trail.record(
            Event.POSITION_RATE_REMOVED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=pk,
            request=request,
        )
        return Response(status=http.HTTP_204_NO_CONTENT)


def _rate_payload(row: dict) -> dict:
    """One recorded rate.

    Both sides in their own currency's minor units, and the digits beside
    each so a client can render *1 USD = 2,550 TZS* without knowing that
    the shilling has no subunit — the same reason every amount on this
    wire carries `currency_digits`.
    """
    return {
        "id": row["id"],
        "source": row["source"],
        "source_digits": currencies.get(row["source"]).decimal_digits,
        "target": row["target"],
        "target_digits": currencies.get(row["target"]).decimal_digits,
        "from_minor": row["from_minor"],
        "to_minor": row["to_minor"],
        # Release 2 Phase L, §5's *exchange-rate source identification*.
        # **Null for a rate somebody typed**, rather than an empty string:
        # a client reads null as *nobody else said this* and would read ""
        # as a provider whose name it cannot find.
        "rate_source": row.get("rate_source") or None,
        "effective_on": row["effective_on"],
        "note": row["note"],
        "created_at": row["created_at"],
    }


class PositionVocabulary(APIView):
    """`GET /api/v1/position/kinds/`.

    The ids a form may send, named in the reader's language — the same
    arrangement `/document-kinds/` has, and for the same reason: the app
    offers what this server accepts rather than a list compiled into it,
    so a build talking to a newer server offers its new category without
    being rebuilt.
    """

    def get(self, request):
        from .language import requested

        tongue = requested(request)

        return Response(
            {
                "account_types": _named(positions.ACCOUNT_TYPES, tongue),
                "asset_categories": _named(positions.ASSET_CATEGORIES, tongue),
                "liability_categories": _named(
                    positions.LIABILITY_CATEGORIES, tongue
                ),
            }
        )


def _named(ids, tongue: str) -> list[dict]:
    """Each id with its label, in the language that was asked for."""
    return [
        {"id": one, "label": positions.label_for(one, tongue)} for one in ids
    ]

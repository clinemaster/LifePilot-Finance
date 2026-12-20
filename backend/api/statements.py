"""Financial statements over HTTP.

Release 2 Phase K. Four reads, two exports and a small filing cabinet.

## Every figure arrives summed

§10 asks that all financial calculations be authoritative on the backend,
and §14 that no competing balance engine appear. Both are structural
here: this module calls `services`, shapes the answer for the wire, and
contains no arithmetic on a `*_minor` value anywhere. What it does
contribute is **words** — a section's label, a disclosure's sentence —
because that is the edge's job and the engine has no reader to word for.

## The two windows, kept apart

An income statement takes a **period** and a statement of financial
position takes a **date**. They are different endpoints rather than one
with a mode, because §4 is explicit that a position must not be a period
sum, and an endpoint that took both would be one somebody could ask the
wrong question of.
"""

from __future__ import annotations

from datetime import date as Date

from django.http import HttpResponse
from rest_framework import status as http
from rest_framework.response import Response
from rest_framework.views import APIView

from audit import trail
from audit.models import Event
from lifepilot import currencies, db, periods, services, statements
from lifepilot_api import documents

from .errors import detail
from .ledger import ledger
from .negotiation import IgnoreTheFormatQuery
from .positions import _today
from .serializers import SavedStatementSerializer, validated

#: What the audit trail calls a statement.
TARGET = "statement"


# --- shaping the answer ---------------------------------------------------


def _money(minor: int, code: str) -> dict:
    """Rule 2's shape, as every amount on this wire takes it."""
    currency = currencies.get(code)
    return {
        "amount_minor": int(minor),
        "currency": currency.code,
        "currency_digits": currency.decimal_digits,
    }


def _section_payload(section, code: str, tongue: str, *, of_kind: str) -> dict:
    """One section and the lines under it.

    A line carries its `ledger_account_id` because §3 asks for categories
    to be expandable down to the transactions beneath them, and that id
    is what `/statements/lines/{id}/` takes. It is an id rather than a
    name for the reason every id in this product is: a name is a label,
    and labels are per reader.
    """
    from lifepilot import categories

    return {
        "key": section.key,
        "label": statements.label_for(section.key, tongue),
        "total": _money(section.minor, code),
        "lines": [
            {
                "key": line.key,
                "label": categories.label_for(line.key, of_kind),
                "amount": _money(line.minor, code),
                "count": line.count,
                "ledger_account_id": line.ledger_account_id,
            }
            for line in section.lines
        ],
    }


def _position_section_payload(section, code: str, tongue: str) -> dict:
    """A section of a statement of financial position.

    Its lines are **records**, not categories, so they carry no category
    label — the section's own name is what a reader needs, and the
    drill-through is where the records are listed.
    """
    return {
        "key": section.key,
        "label": statements.label_for(section.key, tongue),
        "total": _money(section.minor, code),
        "lines": [
            {
                "amount": _money(line.minor, code),
                "ledger_account_id": line.ledger_account_id,
            }
            for line in section.lines
        ],
    }


def _disclosures_payload(found, tongue: str) -> list[dict]:
    """§10's notes, worded for the reader.

    The kind travels beside the sentence for `errors.detail`'s reason: a
    client that wants to do something *different* about one — offer to
    open the unfiled transactions, say — needs the stable value, and
    matching on a sentence in two languages is the second copy of a
    catalogue this project refuses.
    """
    return [
        {
            "kind": one.kind,
            "count": one.count,
            "code": one.code,
            "note": statements.label_for(
                one.kind, tongue, count=one.count, code=one.code
            ),
        }
        for one in found
    ]


def _reporting_payload(reporting: dict | None) -> dict | None:
    if reporting is None:
        return None

    code = reporting["currency"]
    return {
        "currency": code,
        "currency_digits": currencies.get(code).decimal_digits,
        "converted": reporting["converted"],
        "combined": reporting["combined"],
        "unconvertible": reporting["unconvertible"],
    }


def _period_from(request) -> periods.Period:
    """The window a request is asking for.

    `kind` plus either an anchor or a pair of dates, which is
    `periods.resolve`'s own contract — so the eight kinds §5 lists are
    served by one parameter rather than by eight endpoints, and a ninth
    added later needs no change here.
    """
    params = request.query_params
    kind = params.get("period") or periods.MONTH

    return periods.resolve(
        kind,
        anchor=_date_param(params.get("anchor")),
        start=_date_param(params.get("from")),
        end=_date_param(params.get("to")),
        today=_today(request),
    )


def _date_param(value: str | None) -> Date | None:
    if not value:
        return None
    try:
        return Date.fromisoformat(value)
    except ValueError as wrong:
        raise periods.InvalidPeriod("from", "period.date.invalid") from wrong


# --- the statements -------------------------------------------------------


class IncomeStatementView(APIView):
    """`GET /api/v1/statements/income/`.

    §3. What was earned and spent over a period, by category.

    Built from the **income and expense ledger accounts**, which is what
    makes §3's three exclusions structural: a transfer, a loan and a
    principal repayment never post to one. Only the interest part of a
    repayment does — which is the same sentence §3 asks for under *loan
    interest*.
    """

    def get(self, request):
        from .language import requested

        tongue = requested(request)
        window = _period_from(request)

        with ledger() as conn:
            found = services.income_statement(
                conn,
                owner_id=request.user.pk,
                period=window,
                currency=request.query_params.get("currency") or None,
                today=_today(request),
            )

        return Response(_income_payload(found, tongue))


def _income_payload(found: dict, tongue: str) -> dict:
    return {
        "period": found["period"].as_dict(),
        "statements": [
            {
                "currency": one.currency,
                "currency_digits": currencies.get(one.currency).decimal_digits,
                "income": [
                    _section_payload(section, one.currency, tongue, of_kind="income")
                    for section in one.income
                ],
                "expenses": [
                    _section_payload(section, one.currency, tongue, of_kind="expense")
                    for section in one.expenses
                ],
                "total_income": _money(one.total_income, one.currency),
                "total_expenses": _money(one.total_expenses, one.currency),
                # §3's formula. `is_surplus` travels because *surplus*
                # and *deficit* are two words for one signed figure and
                # a client should not have to rediscover which.
                "net": _money(one.net_minor, one.currency),
                "is_surplus": one.is_surplus,
            }
            for one in found["statements"]
        ],
        "disclosures": _disclosures_payload(found["disclosures"], tongue),
        "is_reliable": statements.is_reliable(found["disclosures"]),
        "reporting": _reporting_payload(found["reporting"]),
    }


class PositionStatementView(APIView):
    """`GET /api/v1/statements/position/`.

    §4. What was held and owed on one date.

    Every figure is **cumulative** — the opening balance, every posting
    since, every dated valuation — which is §4's own warning honoured:
    *do not calculate asset and liability balances by simply summing
    transactions inside the selected reporting period*.

    `as_of` defaults to the device's date rather than the server's, which
    is what makes *today* mean today for a reader in another time zone.
    """

    def get(self, request):
        from .language import requested

        tongue = requested(request)
        asked = _date_param(request.query_params.get("as_of")) or _today(request)

        with ledger() as conn:
            found = services.position_statement(
                conn,
                owner_id=request.user.pk,
                as_of=asked,
                currency=request.query_params.get("currency") or None,
                today=_today(request),
            )

        return Response(_position_payload(found, tongue))


def _position_payload(found: dict, tongue: str) -> dict:
    return {
        "as_of": found["as_of"].isoformat(),
        "statements": [
            {
                "currency": one.currency,
                "currency_digits": currencies.get(one.currency).decimal_digits,
                "assets": [
                    _position_section_payload(section, one.currency, tongue)
                    for section in one.assets
                ],
                "liabilities": [
                    _position_section_payload(section, one.currency, tongue)
                    for section in one.liabilities
                ],
                "total_assets": _money(one.total_assets, one.currency),
                "total_liabilities": _money(one.total_liabilities, one.currency),
                "net_worth": _money(one.net_worth_minor, one.currency),
                # §4's *total assets = total liabilities + net worth*,
                # checked against the ledger's own equity and result
                # accounts rather than restated from the two sums.
                "balances": one.balances(
                    equity_minor=found["results"]
                    .get(one.currency, {})
                    .get("equity", 0),
                    income_minor=found["results"]
                    .get(one.currency, {})
                    .get("income", 0),
                    expense_minor=found["results"]
                    .get(one.currency, {})
                    .get("expense", 0),
                ),
            }
            for one in found["statements"]
        ],
        "disclosures": _disclosures_payload(found["disclosures"], tongue),
        "is_reliable": statements.is_reliable(found["disclosures"]),
        "reporting": _reporting_payload(found["reporting"]),
    }


class ComparativeStatementView(APIView):
    """`GET /api/v1/statements/comparative/`.

    §6. Two periods, and what the later has to say about the earlier.

    The comparison window defaults to `periods.previous` — the same
    calendar unit one step back, and for a span of whole months the same
    number of whole months immediately before — which is the comparison
    people mean by *versus last time*. `against_from` and `against_to`
    override it for the arbitrary pairings §6 also lists.

    **A percentage is null where the baseline is zero.** §6 asks to avoid
    misleading percentages, and all three available lies are worse than
    silence: 0% says nothing changed, and 100% or infinity say something
    a reader takes as measured. The absolute difference is always there
    and always true.
    """

    def get(self, request):
        from .language import requested

        tongue = requested(request)
        window = _period_from(request)

        params = request.query_params
        earlier = None
        if params.get("against_from") and params.get("against_to"):
            earlier = periods.resolve(
                window.kind if window.kind == periods.MONTHS else periods.CUSTOM,
                start=_date_param(params.get("against_from")),
                end=_date_param(params.get("against_to")),
                today=_today(request),
            )

        with ledger() as conn:
            found = services.comparative_statement(
                conn,
                owner_id=request.user.pk,
                period=window,
                against=earlier,
                currency=params.get("currency") or None,
                today=_today(request),
            )

        return Response(
            {
                "period": found["period"].as_dict(),
                "against": found["against"].as_dict(),
                "now": _income_payload(found["now"], tongue),
                "was": _income_payload(found["was"], tongue),
                "now_position": _position_payload(found["now_position"], tongue),
                "was_position": _position_payload(found["was_position"], tongue),
                "changes": [
                    {
                        "currency": row["currency"],
                        "currency_digits": currencies.get(
                            row["currency"]
                        ).decimal_digits,
                        **{
                            name: _change_payload(row[name], row["currency"])
                            for name in (
                                "income",
                                "expenses",
                                "net",
                                "assets",
                                "liabilities",
                                "net_worth",
                            )
                        },
                        "income_sections": _sections_changed(
                            row["income_sections"], row["currency"], tongue
                        ),
                        "expense_sections": _sections_changed(
                            row["expense_sections"], row["currency"], tongue
                        ),
                    }
                    for row in found["changes"]
                ],
            }
        )


def _change_payload(change, code: str) -> dict:
    return {
        "was": _money(change.was_minor, code),
        "now": _money(change.now_minor, code),
        "difference": _money(change.difference_minor, code),
        # Null, not zero and not infinity -- see the view's docstring.
        "percent": change.percent,
    }


def _sections_changed(rows, code: str, tongue: str) -> list[dict]:
    return [
        {
            "key": key,
            "label": statements.label_for(key, tongue),
            **_change_payload(change, code),
        }
        for key, change in rows
    ]


class StatementLinesView(APIView):
    """`GET /api/v1/statements/lines/{ledger_account_id}/`.

    §3's *"expand categories and inspect the underlying transactions"*.

    Returns the **postings** to one ledger account in a window, each with
    the reference its entry carries — `transaction:42` — which is what a
    client turns back into a transaction it can open. That string is the
    one `services._reference_for` writes, so the two cannot drift.
    """

    PAGE = 200

    def get(self, request, pk: int):
        params = request.query_params

        with ledger() as conn:
            chart = {
                row["id"]: row
                for row in db.list_ledger_accounts(conn, owner_id=request.user.pk)
            }
            if pk not in chart:
                return detail(request, "not_found", http.HTTP_404_NOT_FOUND)

            found = db.lines_in_account(
                conn,
                pk,
                owner_id=request.user.pk,
                since=_date_param(params.get("from")),
                as_of=_date_param(params.get("to")),
                limit=self.PAGE,
            )

        account = chart[pk]
        return Response(
            {
                "ledger_account_id": pk,
                "classification": account["classification"],
                "currency": account["currency"],
                "count": len(found),
                "results": [
                    {
                        "entry_id": row["entry_id"],
                        "entry_date": row["entry_date"],
                        "source": row["source"],
                        "reference": row["reference"],
                        "memo": row["memo"],
                        "debit": _money(row["debit_minor"], row["currency"]),
                        "credit": _money(row["credit_minor"], row["currency"]),
                        "reverses_id": row["reverses_id"] or None,
                    }
                    for row in found
                ],
            }
        )


# --- exporting one (§8) ---------------------------------------------------


def _rendered(found: dict, *, kind: str, tongue: str, reader: str, on: Date,
              caveat: str = "") -> documents.Document:
    """A statement as a document, with every field §8 asks for.

    The **first** currency only. A statement is a document about one
    reporting currency — §8 lists it among the things an export must
    carry — and a PDF holding two of them side by side is not a statement
    anybody would recognise. Where a reporting currency was asked for and
    everything converted, that is the one used; otherwise it is the
    account's own.
    """
    reporting = found.get("reporting")
    combined = reporting["combined"] if reporting else None

    if kind == services.INCOME_STATEMENT:
        title = statements.label_for("income_statement", tongue)
        period = _spoken_period(found["period"])
    else:
        title = statements.label_for("position_statement", tongue)
        period = statements.label_for(
            "as_at", tongue, date=found["as_of"].isoformat()
        )

    rows: list[documents.Row] = []
    code = ""

    for one in found["statements"]:
        code = code or one.currency
        if one.currency != code:
            continue

        if kind == services.INCOME_STATEMENT:
            rows += _income_rows(one, tongue)
        else:
            rows += _position_rows(one, tongue)

    # A period with nothing in it is a **statement that says nothing
    # happened**, not an error and not a page of zeros. §10 forbids
    # fabricating balances, and printing every category at nil for
    # somebody who recorded nothing would be inventing the shape of a
    # year they did not have.
    if not rows:
        rows = [documents.Row(label=statements.label_for("nothing_recorded", tongue))]

    notes = [
        statements.label_for(d.kind, tongue, count=d.count, code=d.code)
        for d in found["disclosures"]
    ]
    if combined is not None and reporting:
        notes.append(
            statements.label_for("converted_note", tongue, code=reporting["currency"])
        )

    shown = code or (reporting["currency"] if reporting else "")

    return documents.Document(
        title=title,
        reader=reader,
        period=period,
        currency=shown,
        # The workbook writes integers and needs to know how to display
        # them; a shilling has no decimals and a dollar has two.
        currency_digits=currencies.get(shown).decimal_digits if shown else 0,
        rows=rows,
        notes=notes,
        generated_on=on,
        caveat=caveat,
    )


def _spoken_period(window) -> str:
    return f"{window.start.isoformat()} – {window.end.isoformat()}"


def _figure(minor: int, code: str) -> str:
    """A figure as it reads on paper.

    Grouped by thousands, with the currency's own number of decimals —
    which is `currencies` saying how many, not this file guessing two.
    """
    currency = currencies.get(code)
    digits = currency.decimal_digits
    sign = "-" if minor < 0 else ""
    units = abs(minor)

    if digits:
        scale = 10 ** digits
        whole, part = divmod(units, scale)
        return f"{sign}{whole:,}.{part:0{digits}d}"
    return f"{sign}{units:,}"


def _income_rows(one, tongue: str) -> list[documents.Row]:
    from lifepilot import categories

    rows: list[documents.Row] = []
    for heading, sections, of_kind in (
        ("income_heading", one.income, "income"),
        ("expenses_heading", one.expenses, "expense"),
    ):
        rows.append(documents.Row(label=statements.label_for(heading, tongue)))
        for section in sections:
            rows.append(
                documents.Row(
                    label=statements.label_for(section.key, tongue),
                    amount=_figure(section.minor, one.currency),
                    minor=section.minor,
                    depth=1,
                )
            )
            for line in section.lines:
                rows.append(
                    documents.Row(
                        label=categories.label_for(line.key, of_kind),
                        amount=_figure(line.minor, one.currency),
                        minor=line.minor,
                        depth=2,
                    )
                )

    rows.append(
        documents.Row(
            label=statements.label_for("total_income", tongue),
            amount=_figure(one.total_income, one.currency),
            minor=one.total_income,
            is_total=True,
        )
    )
    rows.append(
        documents.Row(
            label=statements.label_for("total_expenses", tongue),
            amount=_figure(one.total_expenses, one.currency),
            minor=one.total_expenses,
            is_total=True,
        )
    )
    rows.append(
        documents.Row(
            label=statements.label_for(
                "surplus" if one.is_surplus else "deficit", tongue
            ),
            amount=_figure(one.net_minor, one.currency),
            minor=one.net_minor,
            is_total=True,
        )
    )
    return rows


def _position_rows(one, tongue: str) -> list[documents.Row]:
    rows: list[documents.Row] = []

    rows.append(documents.Row(label=statements.label_for("assets_heading", tongue)))
    for section in one.assets:
        rows.append(
            documents.Row(
                label=statements.label_for(section.key, tongue),
                amount=_figure(section.minor, one.currency),
                minor=section.minor,
                depth=1,
            )
        )
    rows.append(
        documents.Row(
            label=statements.label_for("total_assets", tongue),
            amount=_figure(one.total_assets, one.currency),
            minor=one.total_assets,
            is_total=True,
        )
    )

    rows.append(
        documents.Row(label=statements.label_for("liabilities_heading", tongue))
    )
    for section in one.liabilities:
        rows.append(
            documents.Row(
                label=statements.label_for(section.key, tongue),
                amount=_figure(section.minor, one.currency),
                minor=section.minor,
                depth=1,
            )
        )
    rows.append(
        documents.Row(
            label=statements.label_for("total_liabilities", tongue),
            amount=_figure(one.total_liabilities, one.currency),
            minor=one.total_liabilities,
            is_total=True,
        )
    )

    rows.append(
        documents.Row(
            label=statements.label_for("net_worth", tongue),
            amount=_figure(one.net_worth_minor, one.currency),
            minor=one.net_worth_minor,
            is_total=True,
        )
    )
    return rows


class StatementExportView(APIView):
    """`GET /api/v1/statements/{kind}/export/?format=pdf|xlsx`.

    §8. The same figures the JSON endpoint returns, rendered as a
    document — *the same figures* literally: both call the same
    `services` function with the same parameters, so "exported figures
    match the backend report calculations" is a property of the code
    path rather than a thing to be checked by eye.

    A missing writer is a **refusal with a sentence**, not a 500: the
    figures are fine and what is absent is a package, so the answer says
    so and names the format.
    """

    #: `?format=` is this endpoint's parameter, not DRF's. Without this
    #: every export answered **404** before the view ran, because DRF
    #: reads that query parameter for its own renderer selection — see
    #: `negotiation.py`, where the minutes export found the same thing a
    #: phase earlier.
    content_negotiation_class = IgnoreTheFormatQuery

    def get(self, request, kind: str):
        from .language import requested

        tongue = requested(request)
        fmt = (request.query_params.get("format") or documents.PDF).lower()

        if fmt not in documents.FORMATS:
            return detail(
                request,
                "statement.format.unknown",
                http.HTTP_400_BAD_REQUEST,
                code=fmt,
            )
        if kind not in (services.INCOME_STATEMENT, services.POSITION_STATEMENT):
            return detail(request, "not_found", http.HTTP_404_NOT_FOUND)

        on = _today(request)

        with ledger() as conn:
            if kind == services.INCOME_STATEMENT:
                found = services.income_statement(
                    conn,
                    owner_id=request.user.pk,
                    period=_period_from(request),
                    currency=request.query_params.get("currency") or None,
                    today=on,
                )
            else:
                found = services.position_statement(
                    conn,
                    owner_id=request.user.pk,
                    as_of=_date_param(request.query_params.get("as_of")) or on,
                    currency=request.query_params.get("currency") or None,
                    today=on,
                )

        document = _rendered(
            found,
            kind=kind,
            tongue=tongue,
            # The reader's own name, which §8 asks the export to carry.
            # Their display name, never their email: a statement is a
            # document people hand to other people.
            reader=getattr(request.user, "display_name", "") or "",
            on=on,
        )
        body = documents.render(document, fmt=fmt)

        trail.record(
            Event.STATEMENT_EXPORTED,
            user_id=request.user.pk,
            target_kind=TARGET,
            request=request,
        )

        answer = HttpResponse(body, content_type=documents.CONTENT_TYPES[fmt])
        # `attachment` and a name built from the kind and the date, never
        # from anything the user typed: a header is not the place to find
        # out what is in a title.
        stamp = (
            found["as_of"].isoformat()
            if kind == services.POSITION_STATEMENT
            else found["period"].end.isoformat()
        )
        answer["Content-Disposition"] = (
            f'attachment; filename="lifepilot-{kind}-{stamp}.{fmt}"'
        )
        return answer


class StatementFormatsView(APIView):
    """`GET /api/v1/statements/formats/`.

    Which formats this server can actually write, so a client does not
    offer a button that will refuse. It asks by importing, which is the
    only honest answer: a list of package names can be right about the
    name and wrong about the install.
    """

    def get(self, request):
        return Response(
            {
                "formats": [
                    {"id": fmt, "available": documents.available(fmt)}
                    for fmt in documents.FORMATS
                ]
            }
        )


# --- the filing cabinet (§9) ----------------------------------------------


class SavedStatements(APIView):
    """`GET` and `POST` on `/api/v1/statements/saved/`.

    §9. A statement somebody issued, kept with the figures it said at the
    time and the parameters that made it.

    **Appended, never updated.** There is no `PATCH` here and there must
    not be: §9 exists to stop an issued report changing, and an endpoint
    that edited one would be the hole in it.
    """

    def get(self, request):
        with ledger() as conn:
            found = services.list_statements(conn, owner_id=request.user.pk)
        return Response({"count": len(found), "results": found})

    def post(self, request):
        data = validated(SavedStatementSerializer, request)
        kind = data.get("kind", "")
        on = _today(request)

        with ledger() as conn:
            window = None
            as_of = None
            if kind == services.POSITION_STATEMENT:
                as_of = data.get("as_of") or on
                found = services.position_statement(
                    conn,
                    owner_id=request.user.pk,
                    as_of=as_of,
                    currency=data.get("currency") or None,
                    today=on,
                )
                figures = {
                    one.currency: {
                        "total_assets_minor": one.total_assets,
                        "total_liabilities_minor": one.total_liabilities,
                        "net_worth_minor": one.net_worth_minor,
                    }
                    for one in found["statements"]
                }
            else:
                window = periods.resolve(
                    data.get("period") or periods.MONTH,
                    anchor=data.get("anchor"),
                    start=data.get("from"),
                    end=data.get("to"),
                    today=on,
                )
                found = services.income_statement(
                    conn,
                    owner_id=request.user.pk,
                    period=window,
                    currency=data.get("currency") or None,
                    today=on,
                )
                figures = {
                    one.currency: {
                        "total_income_minor": one.total_income,
                        "total_expenses_minor": one.total_expenses,
                        "net_minor": one.net_minor,
                    }
                    for one in found["statements"]
                }

            made = services.save_statement(
                conn,
                owner_id=request.user.pk,
                kind=kind,
                title=data.get("title", ""),
                period=window,
                as_of=as_of,
                currency=data.get("currency") or None,
                figures=figures,
            )

        trail.record(
            Event.STATEMENT_SAVED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=made["id"],
            request=request,
        )
        return Response(made, status=http.HTTP_201_CREATED)


class SavedStatementDetail(APIView):
    """`GET` and `DELETE` on `/api/v1/statements/saved/{id}/`.

    The `GET` is §9's whole point: it returns the copy **as it was
    issued** beside what the same parameters say **now**, and `differs`
    when the two disagree. A correction posted after the fact is the
    ordinary reason they would — a reversal is dated at the original
    entry's date, so putting a March mistake right in July genuinely
    changes what a March statement says. Nothing is frozen and nothing is
    hidden.
    """

    def get(self, request, pk: int):
        with ledger() as conn:
            found = services.restated(
                conn, pk, owner_id=request.user.pk, today=_today(request)
            )
        if found is None:
            return detail(request, "not_found", http.HTTP_404_NOT_FOUND)
        return Response(found)

    def delete(self, request, pk: int):
        with ledger() as conn:
            if not services.forget_statement(conn, pk, owner_id=request.user.pk):
                return detail(request, "not_found", http.HTTP_404_NOT_FOUND)

        trail.record(
            Event.STATEMENT_REMOVED,
            user_id=request.user.pk,
            target_kind=TARGET,
            target_id=pk,
            request=request,
        )
        return Response(status=http.HTTP_204_NO_CONTENT)

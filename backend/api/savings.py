"""Savings goals.

Thin, like the rest: parse, call `lifepilot.services`, shape the answer.

## Nothing here stores a balance

A goal is a name and a target. What has been put aside is the sum of its
movements, measured on every read, so the figure on a card and the
history behind it cannot disagree and a correction needs no bookkeeping
anywhere else.

## Nothing here touches transactions

A contribution is not an expense and a withdrawal is not income. Money
set aside was already the user's; moving it does not spend or earn
anything. So a movement is recorded in `goal_movements` and nowhere
else — it never reaches the ledger, never moves the month's net, and
never fills a budget bar. If someone separately records the matching
transaction, that record stands on its own, because they said so.

Nor is a goal balance a cash or bank balance. This service has no idea
where the money physically is; "saved" means what the user says they
have set aside toward this. No field here is ever labelled otherwise.
"""

from __future__ import annotations

from datetime import date as Date

from rest_framework import status as http
from rest_framework.response import Response
from rest_framework.views import APIView

from lifepilot import currencies, db, services
from lifepilot import savings as goals
from lifepilot.money import percent

from .ledger import ledger
from .views import DEFAULT_LIMIT, MAX_LIMIT, BadRequest, _date_param, _int_param

#: Statuses a client may filter by. Both are derived from the balance:
#: there is no stored state to get out of step with the movements.
STATUSES = (goals.ACTIVE, goals.COMPLETED)


def _today(params) -> Date:
    """The device's date, so "a date in the future" means the user's future."""
    sent = _date_param(params, "today")
    if sent:
        return Date.fromisoformat(sent)

    from django.utils import timezone

    return timezone.localdate()


def _currency_param(params) -> str | None:
    code = (params.get("currency") or "").strip().upper() or None
    if code is not None and not currencies.is_supported(code):
        raise BadRequest("currency", f"Unsupported currency: {code}.")
    return code


def _amount(data, key: str):
    """An amount, as integer minor units.

    Not a decimal string and not a float: a JSON number is a double in
    most parsers, and 0.1 + 0.2 is not 0.3 in any of them. Integer minor
    units cross every boundary in this system.
    """
    value = data.get(key)
    if value is None:
        return None
    if isinstance(value, bool) or isinstance(value, float):
        raise BadRequest(key, "An amount must be a whole number of minor units.")
    if isinstance(value, str):
        try:
            return int(value)
        except ValueError:
            raise BadRequest(key, "An amount must be a number.") from None
    return value


def _progress(progress) -> dict:
    """One goal, with how far along it is.

    `progress` is the share of the target reached, 0..1 and **uncapped**:
    someone who saved past their own target has done better than
    planned, and rounding 1.3 down to 1.0 would hide that.
    `remaining_minor` is floored at zero instead, because "you need
    −120,000 more" is not a sentence anyone should read.
    """
    goal = progress.goal
    currency = currencies.get(goal.currency)

    return {
        "id": goal.id,
        "name": goal.name,
        "description": goal.description,
        "icon": goal.icon,
        "target_minor": goal.target,
        "saved_minor": progress.saved,
        "remaining_minor": progress.remaining,
        "contributed_minor": progress.contributed,
        "withdrawn_minor": progress.withdrawn,
        "progress": progress.ratio,
        "progress_percent": percent(progress.ratio),
        "status": progress.status,
        "is_complete": progress.is_complete,
        "currency": currency.code,
        "currency_digits": currency.decimal_digits,
        "target_date": goal.target_date,
        "completed_on": progress.completed_on,
        "movement_count": progress.movement_count,
        "last_movement_on": progress.last_movement,
        "created_at": goal.created_at,
        "updated_at": goal.updated_at,
    }


def _movement(movement) -> dict:
    currency = currencies.get(movement.currency)

    return {
        "id": movement.id,
        "goal_id": movement.goal_id,
        "movement_type": movement.kind,
        # A positive magnitude; `movement_type` carries the direction. A
        # savings goal has no ledger sign: putting 50,000 aside and
        # taking 50,000 back are the same quantity moving opposite ways.
        "amount_minor": movement.amount,
        "currency": currency.code,
        "currency_digits": currency.decimal_digits,
        "date": movement.date,
        "note": movement.note,
        "created_at": movement.created_at,
    }


def _board_payload(board, *, counts: dict | None = None) -> dict:
    currency = currencies.get(board.currency)

    active = [_progress(p) for p in board.active]
    completed = [_progress(p) for p in board.completed]

    payload = {
        "currency": currency.code,
        "currency_digits": currency.decimal_digits,
        "active": active,
        "completed": completed,
        "results": [*active, *completed],
        # Across the active goals only. Rolling the finished ones in
        # makes the headline climb every time one completes, which reads
        # as progress on what is left when it is the opposite.
        "total_target_minor": board.total_target,
        "total_saved_minor": board.total_saved,
        "total_remaining_minor": board.total_remaining,
        "progress": board.ratio,
        "progress_percent": percent(board.ratio),
        "active_count": board.active_count,
        "completed_count": board.completed_count,
        "goal_count": board.active_count + board.completed_count,
        # Goals held in another currency, named but never added in.
        # There are no exchange rates in LifePilot, and a total that
        # mixed shillings with dollars would be a number about nothing.
        "other_currencies": [
            {"currency": code, "goal_count": count}
            for code, count in sorted(board.other_currencies.items())
        ],
    }

    if counts is not None:
        payload["counts"] = counts

    return payload


def _goal_fields(request) -> dict:
    """What a client may send for a goal. Nothing is coerced silently."""
    data = request.data if isinstance(request.data, dict) else {}

    return {
        "name": data.get("name"),
        "target_minor": _amount(data, "target_minor"),
        "currency": data.get("currency"),
        "icon": data.get("icon"),
        "description": data.get("description"),
        "target_date": data.get("target_date"),
        "initial_minor": _amount(data, "initial_minor"),
    }


class GoalList(APIView):
    """`GET /api/v1/savings-goals/` and `POST /api/v1/savings-goals/`."""

    def get(self, request):
        params = request.query_params

        try:
            currency = _currency_param(params)
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=http.HTTP_400_BAD_REQUEST
            )

        wanted = (params.get("status") or "").strip().lower() or None
        if wanted is not None and wanted not in STATUSES:
            return Response(
                {"status": [f"Unknown status: {wanted}."]},
                status=http.HTTP_400_BAD_REQUEST,
            )

        due_before = _date_param(params, "due_before")

        with ledger() as conn:
            board = services.savings_board(conn, currency=currency)
            payload = _board_payload(board)

        results = payload["results"]
        if wanted is not None:
            results = [row for row in results if row["status"] == wanted]
        if due_before:
            # A goal with no date is not "due" at all, so it is not in an
            # answer about what is coming up.
            results = [
                row
                for row in results
                if row["target_date"] and row["target_date"] <= due_before
            ]

        payload["results"] = results
        payload["goal_count"] = len(results)
        return Response(payload)

    def post(self, request):
        try:
            fields = _goal_fields(request)
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=http.HTTP_400_BAD_REQUEST
            )

        with ledger() as conn:
            # services raises InvalidGoal for anything it refuses; the
            # project exception handler turns that into the same
            # field-keyed 400 a serializer would produce.
            progress = services.create_goal(
                conn, today=_today(request.query_params), **fields
            )
            body = _progress(progress)

        return Response(body, status=http.HTTP_201_CREATED)


class GoalDetail(APIView):
    """`GET`, `PATCH` and `DELETE` on `/api/v1/savings-goals/{id}/`."""

    def get(self, request, pk: int):
        with ledger() as conn:
            progress = services.goal_progress(conn, pk)
            if progress is None:
                return Response(
                    {"detail": "Not found."}, status=http.HTTP_404_NOT_FOUND
                )
            return Response(_progress(progress))

    def patch(self, request, pk: int):
        sent = request.data if isinstance(request.data, dict) else {}
        if not sent:
            return Response(
                {"non_field_errors": ["Nothing to change."]},
                status=http.HTTP_400_BAD_REQUEST,
            )

        try:
            fields = _goal_fields(request)
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=http.HTTP_400_BAD_REQUEST
            )

        with ledger() as conn:
            progress = services.replace_goal(
                conn,
                pk,
                name=fields["name"] if "name" in sent else None,
                target_minor=fields["target_minor"] if "target_minor" in sent else None,
                currency=fields["currency"] if "currency" in sent else None,
                icon=fields["icon"] if "icon" in sent else None,
                description=fields["description"] if "description" in sent else None,
                target_date=fields["target_date"] if sent.get("target_date") else None,
                # An explicit null means "this goal no longer has a
                # date", which is different from not mentioning it.
                clear_target_date="target_date" in sent
                and sent.get("target_date") in (None, ""),
                today=_today(request.query_params),
            )
            if progress is None:
                return Response(
                    {"detail": "Not found."}, status=http.HTTP_404_NOT_FOUND
                )
            return Response(_progress(progress))

    def delete(self, request, pk: int):
        with ledger() as conn:
            if not services.remove_goal(conn, pk):
                return Response(
                    {"detail": "Not found."}, status=http.HTTP_404_NOT_FOUND
                )
        return Response(status=http.HTTP_204_NO_CONTENT)


class _MovementWrite(APIView):
    """Shared by the two movement endpoints, which differ only in direction.

    Separate URLs rather than one with a `movement_type` in the body:
    "add money" and "take money out" are different actions to the person
    doing them, and a typo in a body field should not be able to turn
    one into the other.
    """

    kind: str = goals.CONTRIBUTION

    def post(self, request, pk: int):
        data = request.data if isinstance(request.data, dict) else {}

        try:
            amount = _amount(data, "amount_minor")
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=http.HTTP_400_BAD_REQUEST
            )

        with ledger() as conn:
            result = services.record_movement(
                conn,
                pk,
                kind=self.kind,
                amount_minor=amount,
                date=data.get("date"),
                note=data.get("note"),
                today=_today(request.query_params),
            )
            if result is None:
                return Response(
                    {"detail": "Not found."}, status=http.HTTP_404_NOT_FOUND
                )

            movement, progress = result
            body = {"movement": _movement(movement), "goal": _progress(progress)}

        # The goal comes back with the movement so a client gets the new
        # balance from the same response, rather than asking again and
        # risking a figure from between the two calls.
        return Response(body, status=http.HTTP_201_CREATED)


class GoalContributions(_MovementWrite):
    """`POST /api/v1/savings-goals/{id}/contributions/`."""

    kind = goals.CONTRIBUTION


class GoalWithdrawals(_MovementWrite):
    """`POST /api/v1/savings-goals/{id}/withdrawals/`.

    Refused with a 400 naming `amount_minor` when it is more than the
    goal holds. The check and the insert are one transaction, so two
    withdrawals arriving at once cannot both pass.
    """

    kind = goals.WITHDRAWAL


class GoalMovements(APIView):
    """`GET /api/v1/savings-goals/{id}/movements/` — the history, newest first.

    Read-only, and there is no endpoint to edit or delete one. A
    contribution that happened, happened; a ledger that can be quietly
    rewritten is not a record of anything. A mistake is corrected by a
    movement the other way, which leaves both facts visible.
    """

    def get(self, request, pk: int):
        params = request.query_params

        try:
            limit = _int_param(
                params, "limit", DEFAULT_LIMIT, minimum=1, maximum=MAX_LIMIT
            )
            offset = _int_param(params, "offset", 0, minimum=0, maximum=10**9)
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=http.HTTP_400_BAD_REQUEST
            )

        kind = (params.get("movement_type") or "").strip().lower() or None
        if kind is not None and kind not in goals.KINDS:
            return Response(
                {"movement_type": [f"Unknown movement type: {kind}."]},
                status=http.HTTP_400_BAD_REQUEST,
            )

        with ledger() as conn:
            if db.get_savings_goal(conn, pk) is None:
                return Response(
                    {"detail": "Not found."}, status=http.HTTP_404_NOT_FOUND
                )

            total = db.count_goal_movements(conn, pk, kind=kind)
            rows = db.list_goal_movements(
                conn, pk, kind=kind, limit=limit, offset=offset
            )

            return Response(
                {
                    "count": total,
                    "limit": limit,
                    "offset": offset,
                    "next_offset": offset + limit if offset + limit < total else None,
                    "results": [_movement(row) for row in rows],
                }
            )


class SavingsSummary(APIView):
    """`GET /api/v1/savings-goals/summary/` — the board, counted.

    What the Goals screen and the dashboard card both read.
    """

    def get(self, request):
        try:
            currency = _currency_param(request.query_params)
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=http.HTTP_400_BAD_REQUEST
            )

        with ledger() as conn:
            summary = services.savings_summary(conn, currency=currency)
            return Response(
                _board_payload(summary["board"], counts=summary["counts"])
            )

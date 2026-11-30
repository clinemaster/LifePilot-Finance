"""The assistant over HTTP: ask, and look back at what was asked.

Thin, like the rest: parse, call `api.assistant`, shape the answer.

Three things this will not do. It will not answer without a verified
figure behind every amount. It will not store the figures it quoted —
a conversation redisplaying last week's totals as current would be the
stale-context trap this feature exists to avoid. And it will not let a
client name whose finances to read: there is one account, decided at the
door.
"""

from __future__ import annotations

from datetime import date as Date
from datetime import datetime, timezone

from rest_framework import status as http
from rest_framework.response import Response
from rest_framework.throttling import UserRateThrottle
from rest_framework.views import APIView

from lifepilot import assistant as brain
from lifepilot import currencies, db

from . import language
from .assistant import (
    ProviderUnavailable,
    account_key,
    provider,
    respond,
    usage,
)
from .ledger import ledger
from .views import BadRequest, _date_param, _int_param

#: How many of a conversation's own messages are carried back into a
#: follow-up. Enough for "and last month?" to make sense, short enough
#: that a long thread cannot grow a request without bound.
HISTORY_TURNS = 6


class AssistantThrottle(UserRateThrottle):
    """A ceiling on how often the assistant can be asked.

    Keyed by the account rather than by `user.pk`, because this service
    has no ORM and `AccountOwner` has no primary key.
    """

    scope = "assistant"

    def get_cache_key(self, request, view):
        ident = account_key(request) or self.get_ident(request)
        return self.cache_format % {"scope": self.scope, "ident": ident}


def _today(params, data) -> Date:
    """The device's date, so "this month" means the user's month."""
    sent = _date_param(params, "today") or (data or {}).get("today")
    if sent:
        try:
            return Date.fromisoformat(str(sent))
        except (ValueError, TypeError):
            raise BadRequest("today", "A date looks like 2026-11-29.") from None

    from django.utils import timezone as django_timezone

    return django_timezone.localdate()


def _insight(insight) -> dict:
    currency = currencies.get(insight.currency) if insight.currency else None

    return {
        "title": insight.title,
        "amount_minor": insight.amount,
        "currency": currency.code if currency else None,
        "currency_digits": currency.decimal_digits if currency else None,
        "caption": insight.caption,
        "ratio": insight.ratio,
        "tone": insight.tone,
        "rows": [
            {"label": row.label, "value": row.value, "share": row.share}
            for row in insight.rows
        ],
    }


def _answer_payload(answer, *, engine, conversation_id, message_id, at) -> dict:
    return {
        "conversation_id": conversation_id,
        "message_id": message_id,
        "response": answer.text,
        "created_at": at,
        "insights": [_insight(insight) for insight in answer.insights],
        "suggested_questions": list(answer.follow_ups),
        # True when the answer came from the ledger; false for the help
        # text and for "nothing is recorded yet".
        "used_financial_data": answer.used_financial_data,
        # Which question was read and which tools answered it, so a
        # client — and a reviewer — can see the answer came from the
        # ledger rather than from a model's memory.
        "topic": answer.intent,
        "tools_used": list(answer.tools),
        "engine": engine.name,
        "data_left_server": engine.sends_data_offsite,
    }


def _conversation(row, *, messages=None) -> dict:
    payload = {
        "id": row["id"],
        "title": row["title"],
        "created_at": row["created_at"],
        "updated_at": row["updated_at"],
        "message_count": row.get("message_count", 0),
    }
    if messages is not None:
        payload["messages"] = [
            {
                "id": message["id"],
                "role": message["role"],
                "content": message["content"],
                "created_at": message["created_at"],
            }
            for message in messages
        ]
    return payload


class AssistantChat(APIView):
    """`POST /api/v1/assistant/chat/`.

    Asks a question and records the exchange. Creates nothing else: the
    assistant reads the ledger and never writes to it.
    """

    throttle_classes = [AssistantThrottle]

    def post(self, request):
        data = request.data if isinstance(request.data, dict) else {}

        try:
            today = _today(request.query_params, data)
            question = brain.validate_question(data.get("message"))
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=http.HTTP_400_BAD_REQUEST
            )
        except brain.InvalidQuestion as refusal:
            return Response(
                {refusal.field: [refusal.message]},
                status=http.HTTP_400_BAD_REQUEST,
            )

        requested_currency = data.get("currency")
        if requested_currency is not None and not currencies.is_supported(
            str(requested_currency)
        ):
            return Response(
                {"currency": [f"Unsupported currency: {requested_currency}."]},
                status=http.HTTP_400_BAD_REQUEST,
            )

        conversation_id = data.get("conversation_id")
        if conversation_id is not None:
            try:
                conversation_id = int(conversation_id)
            except (TypeError, ValueError):
                return Response(
                    {"conversation_id": ["That is not a conversation."]},
                    status=http.HTTP_400_BAD_REQUEST,
                )

        now = datetime.now(timezone.utc)

        with ledger() as conn:
            allowance = usage(conn, now=now)
            if allowance["remaining"] <= 0:
                return Response(
                    {
                        "detail": "You have reached today's limit for "
                        "questions. It resets tomorrow.",
                        "usage": allowance,
                    },
                    status=http.HTTP_429_TOO_MANY_REQUESTS,
                )

            if conversation_id is not None:
                if db.get_conversation(conn, conversation_id) is None:
                    return Response(
                        {"detail": "Not found."}, status=http.HTTP_404_NOT_FOUND
                    )
            else:
                conversation_id = db.add_conversation(
                    conn, title=brain.title_from(question)
                )

            history = db.list_messages(conn, conversation_id)[-HISTORY_TURNS:]

            try:
                answer = respond(
                    conn,
                    question,
                    today=today,
                    currency=str(requested_currency)
                    if requested_currency
                    else None,
                    history=history,
                    language=language.requested(request),
                )
                engine = provider()
            except ProviderUnavailable as unavailable:
                return Response(
                    {"detail": unavailable.message},
                    status=http.HTTP_503_SERVICE_UNAVAILABLE,
                )
            except Exception:
                # A failure inside the engine must not become a stack
                # trace on someone's phone.
                from .assistant import log

                log.warning("assistant failed while answering", exc_info=False)
                return Response(
                    {
                        "detail": "I couldn't analyse your finances just now. "
                        "Please try again in a moment."
                    },
                    status=http.HTTP_503_SERVICE_UNAVAILABLE,
                )

            db.add_message(
                conn,
                conversation_id=conversation_id,
                role="user",
                content=question,
                intent=answer.intent,
            )
            message_id = db.add_message(
                conn,
                conversation_id=conversation_id,
                role="assistant",
                # The words only. The figures behind them are not stored:
                # they were true at this moment, and a later reading must
                # ask the ledger again.
                content=answer.text,
                intent=answer.intent,
            )
            db.touch_conversation(conn, conversation_id)

            stored = db.get_conversation(conn, conversation_id)
            allowance = usage(conn, now=now)

        payload = _answer_payload(
            answer,
            engine=engine,
            conversation_id=conversation_id,
            message_id=message_id,
            at=stored["updated_at"],
        )
        payload["title"] = stored["title"]
        payload["usage"] = allowance
        return Response(payload)


class AssistantConversations(APIView):
    """`GET /api/v1/assistant/conversations/` — the history, newest first."""

    def get(self, request):
        try:
            limit = _int_param(
                request.query_params, "limit", 50, minimum=1, maximum=200
            )
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=http.HTTP_400_BAD_REQUEST
            )

        with ledger() as conn:
            rows = db.list_conversations(conn, limit=limit)
            return Response(
                {
                    "count": len(rows),
                    "results": [_conversation(row) for row in rows],
                }
            )


class AssistantConversationDetail(APIView):
    """`GET` and `DELETE` on `/api/v1/assistant/conversations/{id}/`."""

    def get(self, request, pk: int):
        with ledger() as conn:
            row = db.get_conversation(conn, pk)
            if row is None:
                return Response(
                    {"detail": "Not found."}, status=http.HTTP_404_NOT_FOUND
                )
            messages = db.list_messages(conn, pk)
            return Response(_conversation(row, messages=messages))

    def delete(self, request, pk: int):
        with ledger() as conn:
            if not db.delete_conversation(conn, pk):
                return Response(
                    {"detail": "Not found."}, status=http.HTTP_404_NOT_FOUND
                )
        return Response(status=http.HTTP_204_NO_CONTENT)


class AssistantUsage(APIView):
    """`GET /api/v1/assistant/usage/` — today's allowance.

    A cost ceiling, not a product tier. Nothing here bills.
    """

    def get(self, request):
        with ledger() as conn:
            allowance = usage(conn, now=datetime.now(timezone.utc))

        try:
            engine = provider()
            configured = True
        except ProviderUnavailable:
            engine = None
            configured = False

        # The query parameter still works — it is how the web dashboard
        # asks — but the app sends a header on every request and should
        # not have to repeat itself in a URL.
        asked = (request.query_params.get("language") or "").strip().lower()
        chosen = (
            language.requested(request)
            if not asked
            else brain.SWAHILI
            if asked.startswith("sw")
            else brain.ENGLISH
        )

        return Response(
            {
                **allowance,
                "suggested_questions": list(brain.OPENING_QUESTIONS[chosen]),
                "engine": engine.name if engine else None,
                "data_left_server": engine.sends_data_offsite if engine else False,
                "is_configured": configured,
            }
        )

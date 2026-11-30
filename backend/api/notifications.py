"""The inbox, and what the user wants to hear about.

## No push, by design

There is no Firebase project, no service-account key and no
`google-services.json` in the APK. The server works out what is worth
saying and keeps it here; the app collects it on sync and raises a local
notification for anything new.

For a single-user product on a home server that is the whole of what
push would buy, minus a Google dependency, a credential to protect and
an APK that cannot be built without one. The cost is honest and stated
in `NOTIFICATIONS.md`: a notice written while the app has been closed
for days is read when it next opens, not before.

## Nothing is scheduled here either

`sync` runs when the app asks. A home server with one account does not
need a scheduler to notice that a budget crossed 90% — and a cron job
firing at 3am to tell someone about their shopping is worse than one
that does not fire at all.

## What is logged

That a sync happened and how many notices it wrote. Never a title,
never a body, never a figure: the point of the quiet-content setting is
that these strings are sensitive, and a log is not exempt.
"""

from __future__ import annotations

import logging
from datetime import date as Date

from rest_framework import status as http
from rest_framework.response import Response
from rest_framework.views import APIView

from lifepilot import currencies, db, notifications, services

from .ledger import ledger
from .views import DEFAULT_LIMIT, MAX_LIMIT, BadRequest, _date_param, _int_param

log = logging.getLogger(__name__)


def _today(params, data) -> Date:
    """The device's date, so "this month" means the user's month."""
    sent = _date_param(params, "today") or (data or {}).get("today")
    if sent:
        try:
            return Date.fromisoformat(str(sent))
        except (ValueError, TypeError):
            raise BadRequest("today", "A date looks like 2026-11-29.") from None

    from django.utils import timezone

    return timezone.localdate()


def _notice(row: dict) -> dict:
    return {
        "id": row["id"],
        "kind": row["kind"],
        "title": row["title"],
        "body": row["body"],
        # The same message with the figures taken out. Sent alongside
        # rather than instead, because the inbox shows the real wording
        # and only the lock screen needs the quiet one.
        "quiet_title": row["quiet_title"],
        "quiet_body": row["quiet_body"],
        "target": row["target"],
        "target_id": row["target_id"],
        # The sentence's shape and its parts. The app writes the words
        # from these, in whichever language the reader is in today —
        # `title` above is the English form, for a client with no
        # translations of its own.
        "template": row["template"],
        "params": row["params"],
        "is_read": row["is_read"],
        "created_at": row["created_at"],
    }


def _preferences(preferences) -> dict:
    return {
        "enabled": preferences.enabled,
        "channels": preferences.channels,
        "quiet_content": preferences.quiet_content,
        # Minutes past midnight in the user's own time. The device turns
        # it into an alarm, because a server cannot.
        "reminder_minute": preferences.reminder_minute,
        "reminder_days": list(preferences.reminder_days),
    }


class NotificationList(APIView):
    """`GET /api/v1/notifications/` — the inbox, newest first."""

    def get(self, request):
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

        unread_only = (params.get("unread") or "").strip().lower() in (
            "1",
            "true",
            "yes",
        )

        with ledger() as conn:
            rows = db.list_notifications(
                conn, unread_only=unread_only, limit=limit, offset=offset
            )
            total = db.count_notifications(conn, unread_only=unread_only)
            unread = db.count_notifications(conn, unread_only=True)

            return Response(
                {
                    "count": total,
                    "unread_count": unread,
                    "limit": limit,
                    "offset": offset,
                    "next_offset": offset + limit if offset + limit < total else None,
                    "results": [_notice(row) for row in rows],
                }
            )

    def delete(self, request):
        """Clears the inbox. The app asks first."""
        with ledger() as conn:
            removed = db.clear_notifications(conn)
        return Response({"deleted": removed})


class NotificationDetail(APIView):
    """`PATCH` and `DELETE` on `/api/v1/notifications/{id}/`."""

    def patch(self, request, pk: int):
        data = request.data if isinstance(request.data, dict) else {}
        is_read = data.get("is_read", True)

        if not isinstance(is_read, bool):
            return Response(
                {"is_read": ["Read is either true or false."]},
                status=http.HTTP_400_BAD_REQUEST,
            )

        with ledger() as conn:
            if not db.mark_notification_read(conn, pk, is_read=is_read):
                return Response(
                    {"detail": "Not found."}, status=http.HTTP_404_NOT_FOUND
                )
            return Response(_notice(db.get_notification(conn, pk)))

    def delete(self, request, pk: int):
        with ledger() as conn:
            if not db.delete_notification(conn, pk):
                return Response(
                    {"detail": "Not found."}, status=http.HTTP_404_NOT_FOUND
                )
        return Response(status=http.HTTP_204_NO_CONTENT)


class NotificationReadAll(APIView):
    """`POST /api/v1/notifications/read-all/`."""

    def post(self, request):
        with ledger() as conn:
            marked = db.mark_all_notifications_read(conn)
            unread = db.count_notifications(conn, unread_only=True)
        return Response({"marked": marked, "unread_count": unread})


class NotificationSync(APIView):
    """`POST /api/v1/notifications/sync/`.

    Looks at the account's figures and writes whatever is newly true.
    Returns only what it wrote — usually nothing, because most of what
    it finds has already been said. The app raises a local notification
    for each one returned; the rest are already in the inbox.
    """

    def post(self, request):
        data = request.data if isinstance(request.data, dict) else {}

        try:
            today = _today(request.query_params, data)
        except BadRequest as error:
            return Response(
                {error.field: [error.message]}, status=http.HTTP_400_BAD_REQUEST
            )

        requested_currency = data.get("currency")
        if requested_currency is not None and not currencies.is_supported(
            str(requested_currency)
        ):
            return Response(
                {"currency": [f"Unsupported currency: {requested_currency}."]},
                status=http.HTTP_400_BAD_REQUEST,
            )

        with ledger() as conn:
            written = services.sync_notifications(
                conn,
                today=today,
                currency=str(requested_currency) if requested_currency else None,
            )
            unread = db.count_notifications(conn, unread_only=True)
            preferences = services.notification_preferences(conn)

        # Counts only. A title says what someone spent money on.
        log.info("notification sync: new=%d", len(written))

        return Response(
            {
                "new": [_notice(row) for row in written],
                "new_count": len(written),
                "unread_count": unread,
                "preferences": _preferences(preferences),
            }
        )


class NotificationPreferences(APIView):
    """`GET` and `PATCH` on `/api/v1/notifications/preferences/`.

    Stored on the server so the choice follows the account to a second
    device. The *scheduling* of a device alarm stays on the device that
    fires it — a phone cannot set an alarm on another phone — but what
    time the user chose travels, so a new device starts where they left
    off.
    """

    def get(self, request):
        with ledger() as conn:
            return Response(_preferences(services.notification_preferences(conn)))

    def patch(self, request):
        data = request.data if isinstance(request.data, dict) else {}
        if not data:
            return Response(
                {"non_field_errors": ["Nothing to change."]},
                status=http.HTTP_400_BAD_REQUEST,
            )

        with ledger() as conn:
            # services raises InvalidPreference for anything it refuses;
            # the project exception handler turns that into a field-keyed
            # 400 like every other refusal in this API.
            updated = services.save_notification_preferences(
                conn,
                channels=data.get("channels"),
                quiet_content=data.get("quiet_content"),
                reminder_minute=data.get("reminder_minute"),
                reminder_days=data.get("reminder_days"),
                enabled=data.get("enabled"),
            )
            return Response(_preferences(updated))

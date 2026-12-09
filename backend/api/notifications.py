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
from lifepilot_api import sweeps

from .errors import detail, refusal, refused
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
            raise BadRequest("today", "date.format", example="2026-11-29") from None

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
            return refused(request, error)

        unread_only = (params.get("unread") or "").strip().lower() in (
            "1",
            "true",
            "yes",
        )

        with ledger() as conn:
            rows = db.list_notifications(conn, unread_only=unread_only, limit=limit, offset=offset,
                                         owner_id=request.user.pk)
            total = db.count_notifications(conn, unread_only=unread_only,
                                           owner_id=request.user.pk)
            unread = db.count_notifications(conn, unread_only=True,
                                            owner_id=request.user.pk)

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
        """Clears the inbox.

        Served but not yet called: the app offers "mark all read" and no
        "clear", so nothing reaches this. The docstring used to say "the
        app asks first", which described a confirmation dialog that was
        never written — see `docs/NOTIFICATIONS.md` §11.
        """
        with ledger() as conn:
            removed = db.clear_notifications(conn, owner_id=request.user.pk)
        return Response({"deleted": removed})


class NotificationDetail(APIView):
    """`PATCH` and `DELETE` on `/api/v1/notifications/{id}/`."""

    def patch(self, request, pk: int):
        data = request.data if isinstance(request.data, dict) else {}
        is_read = data.get("is_read", True)

        if not isinstance(is_read, bool):
            return refusal(request, "is_read", "preference.is_read.invalid")

        with ledger() as conn:
            if not db.mark_notification_read(conn, pk, is_read=is_read,
                                             owner_id=request.user.pk):
                return detail(request, "not_found", http.HTTP_404_NOT_FOUND)
            return Response(_notice(db.get_notification(conn, pk,
                                                        owner_id=request.user.pk)))

    def delete(self, request, pk: int):
        with ledger() as conn:
            if not db.delete_notification(conn, pk, owner_id=request.user.pk):
                return detail(request, "not_found", http.HTTP_404_NOT_FOUND)
        return Response(status=http.HTTP_204_NO_CONTENT)


class NotificationReadAll(APIView):
    """`POST /api/v1/notifications/read-all/`."""

    def post(self, request):
        with ledger() as conn:
            marked = db.mark_all_notifications_read(conn, owner_id=request.user.pk)
            unread = db.count_notifications(conn, unread_only=True,
                                            owner_id=request.user.pk)
        return Response({"marked": marked, "unread_count": unread})


class NotificationSync(APIView):
    """`POST /api/v1/notifications/sync/`.

    Looks at the account's figures and writes whatever is newly true.
    Returns only what it wrote — usually nothing, because most of what
    it finds has already been said. The app raises a local notification
    for each one returned; the rest are already in the inbox.

    Since Phase 2 Stage 8 it looks at two more things that are not
    figures: a document running out of time and a reminder somebody set
    on a note (`lifepilot_api.sweeps`). They are here rather than in the
    engine's own sweep because they live in Django's tables, and they are
    here *at all* because this endpoint is the only thing that reliably
    runs — the scheduled job added in the same stage is an option, not a
    requirement. One of the two returned kinds the app does **not** ring
    for: a note reminder has already rung as a local alarm, so the sync
    hands back the record and the app files it silently.
    """

    def post(self, request):
        data = request.data if isinstance(request.data, dict) else {}

        try:
            today = _today(request.query_params, data)
        except BadRequest as error:
            return refused(request, error)

        requested_currency = data.get("currency")
        if requested_currency is not None and not currencies.is_supported(
            str(requested_currency)
        ):
            return refusal(
                request, "currency", "currency.unsupported", code=requested_currency
            )

        with ledger() as conn:
            written = services.sync_notifications(conn,
                today=today,
                currency=str(requested_currency) if requested_currency else None, owner_id=request.user.pk)
            # The wallet and the notepad, in the same pass and through the
            # same writer. [today] may have been pinned by the caller and
            # is honoured for expiry dates; a note's reminder is a *moment*
            # and is compared against the real clock, because a reminder
            # that has arrived cannot be told it has not.
            written.extend(sweeps.run(conn, request.user, today=today))
            unread = db.count_notifications(conn, unread_only=True,
                                            owner_id=request.user.pk)
            preferences = services.notification_preferences(conn, owner_id=request.user.pk)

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
            return Response(_preferences(services.notification_preferences(conn,
                                                                           owner_id=request.user.pk)))

    def patch(self, request):
        data = request.data if isinstance(request.data, dict) else {}
        if not data:
            return refusal(request, "non_field_errors", "nothing_to_change")

        with ledger() as conn:
            # services raises InvalidPreference for anything it refuses;
            # the project exception handler turns that into a field-keyed
            # 400 like every other refusal in this API.
            updated = services.save_notification_preferences(conn,
                channels=data.get("channels"),
                quiet_content=data.get("quiet_content"),
                reminder_minute=data.get("reminder_minute"),
                reminder_days=data.get("reminder_days"),
                enabled=data.get("enabled"), owner_id=request.user.pk)
            return Response(_preferences(updated))
